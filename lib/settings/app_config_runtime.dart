/// The single main `AppConfig` runtime and its save/load controller (SPEC §10).
///
/// The runtime owns exactly one aiset document. It is the only persistent
/// settings store; plugin settings live at `plugins.<id>.settings` of this
/// document. The controller implements the §10.3 logical operations (export,
/// import review, revision-checked commit) without any UI, so the save/load
/// menu, dialogs and confirmation are wired in step 8b over these calls.
library;

// The private runtime constructor mirrors public field names without exposing
// mutable public fields; the initializing-formal lint does not apply.
// ignore_for_file: prefer_initializing_formals

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_flutter/aiset_flutter.dart';
import 'package:aiui_sdk/aiui_sdk.dart';

import '../server/server_config_sync.dart';
import '../tools/platform_capabilities.dart';
import '../tools/secrets.dart';
import 'app_config_import_safety.dart';
import 'app_config_schema.dart';
import 'app_config_storage.dart';
import 'app_config_validation.dart';
import 'debug_config.dart';
import 'settings_file_picker.dart';

/// An editor controller that normalizes server graph node voices when staged.
///
/// `server_config.nodes.<id>.voice` is optional and an empty value falls back
/// to the account's `selection.voice`: non-empty values are trimmed and an
/// empty/whitespace value omits the field instead of writing `""`.
final class _NormalizedAisetEditorController extends AisetEditorController {
  /// Creates the controller over an open bootstrap [session].
  _NormalizedAisetEditorController.fromBootstrap(super.session)
    : super.fromBootstrap();

  @override
  Future<void> stageOperations(Iterable<AisetOperation> operations) {
    final normalized = <AisetOperation>[
      for (final operation in operations) ..._normalizeOperation(operation),
    ];
    return super.stageOperations(normalized);
  }

  /// Normalizes a staged server-node voice edit or a whole `server_config`
  /// branch write; every other operation is returned unchanged.
  List<AisetOperation> _normalizeOperation(AisetOperation operation) {
    if (operation.kind != AisetOperationKind.set &&
        operation.kind != AisetOperationKind.add) {
      return <AisetOperation>[operation];
    }
    if (operation.path == '/server_config') {
      final valueText = operation.valueText;
      if (valueText == null) return <AisetOperation>[operation];
      Object? decoded;
      try {
        decoded = jsonDecode(valueText);
      } on FormatException {
        return <AisetOperation>[operation];
      }
      if (decoded is! Map) return <AisetOperation>[operation];
      final content = <String, Object?>{
        for (final entry in decoded.entries) '${entry.key}': entry.value,
      };
      final normalized = normalizeServerConfigNodeVoices(content);
      if (identical(normalized, content)) return <AisetOperation>[operation];
      return <AisetOperation>[
        AisetOperation(
          kind: operation.kind,
          path: operation.path,
          valueText: jsonEncode(normalized),
        ),
      ];
    }
    if (!_isServerNodeVoicePath(operation.path)) {
      return <AisetOperation>[operation];
    }
    final valueText = operation.valueText;
    if (valueText == null) return <AisetOperation>[operation];
    final String? voice = _operationString(valueText);
    if (voice == null) return <AisetOperation>[operation];
    final trimmed = voice.trim();
    if (trimmed.isNotEmpty) {
      if (trimmed == voice) return <AisetOperation>[operation];
      return <AisetOperation>[
        AisetOperation(
          kind: operation.kind,
          path: operation.path,
          valueText: jsonEncode(trimmed),
        ),
      ];
    }
    if (operation.kind == AisetOperationKind.add) {
      return const <AisetOperation>[];
    }
    final current = snapshot?.storedAt(operation.path) ?? resolverMissing;
    if (isMissing(current)) return const <AisetOperation>[];
    return <AisetOperation>[
      AisetOperation(kind: AisetOperationKind.remove, path: operation.path),
    ];
  }

  /// Whether [path] addresses `server_config.nodes.<id>.voice`.
  bool _isServerNodeVoicePath(String path) {
    const prefix = '/server_config/nodes/';
    const suffix = '/voice';
    if (!path.startsWith(prefix) || !path.endsWith(suffix)) return false;
    final node = path.substring(
      prefix.length,
      path.length - suffix.length,
    );
    return node.isNotEmpty && !node.contains('/');
  }

  /// Decodes the submitted JSON5 string of a scalar string operation.
  ///
  /// Returns `null` when the value is not a string (validation reports it).
  /// Raw unquoted text is treated as the string itself.
  String? _operationString(String valueText) {
    try {
      final decoded = jsonDecode(valueText);
      return decoded is String ? decoded : null;
    } on FormatException {
      return valueText;
    }
  }
}

/// The active working mode detected from the authored `nodes` graph.
enum AiuiWorkingMode {
  /// No server model and no server loop: local processing only.
  offline,

  /// A local model plus aiui.services tools/balance (mixed mode).
  localModelServer,

  /// All processing on the server.
  serverFull,
}

/// Detects the active mode from the authored `nodes` graph.
///
/// Mirrors the Settings "Set mode" highlight (`settings_page.dart`):
/// `serverFull` needs the three-node server loop; otherwise `localModelServer`
/// needs a live server model reachable from the sound device; everything else
/// is `offline`. An absent `nodes` branch means the shipped default
/// (`serverFull`).
AiuiWorkingMode detectAiuiWorkingMode(Map<String, Object?> nodes) {
  if (nodes.isEmpty) return AiuiWorkingMode.serverFull;
  final graph = _workingModeNode(nodes, 'aiui_graph');
  if (graph != null &&
      _workingModeEnabled(graph) &&
      _workingModeSetEquals(_workingModeOutputs(graph).toSet(), const <String>{
        'sound_device',
        'screen_chat',
      }) &&
      _workingModeSetEquals(
        _workingModeOutputTargets(nodes, 'sound_device'),
        const <String>{'aiui_graph'},
      ) &&
      _workingModeSetEquals(
        _workingModeOutputTargets(nodes, 'screen_chat'),
        const <String>{'aiui_graph'},
      )) {
    return AiuiWorkingMode.serverFull;
  }
  final local = _workingModeNode(nodes, 'aiui_live_sound_llm');
  if (local != null &&
      _workingModeEnabled(local) &&
      _workingModeOutputs(local).isNotEmpty &&
      _workingModeReaches(
        nodes,
        from: 'sound_device',
        to: 'aiui_live_sound_llm',
      )) {
    return AiuiWorkingMode.localModelServer;
  }
  return AiuiWorkingMode.offline;
}

/// One node's settings, or `null` when absent or not an object.
Map<String, Object?>? _workingModeNode(Map<String, Object?> nodes, String id) {
  final value = nodes[id];
  if (value is! Map) return null;
  return <String, Object?>{
    for (final entry in value.entries) '${entry.key}': entry.value,
  };
}

bool _workingModeEnabled(Map<String, Object?> node) => node['enabled'] != false;

List<String> _workingModeOutputs(Map<String, Object?> node) {
  final outputs = node['outputs'];
  if (outputs is! List) return const <String>[];
  final result = <String>[];
  for (final item in outputs) {
    if (item is String && item.isNotEmpty) {
      result.add(item);
    } else if (item is Map) {
      final to = item['to'];
      if (to is String && to.isNotEmpty) result.add(to);
    }
  }
  return result;
}

Set<String> _workingModeOutputTargets(Map<String, Object?> nodes, String id) {
  final node = _workingModeNode(nodes, id);
  return node == null ? const <String>{} : _workingModeOutputs(node).toSet();
}

bool _workingModeSetEquals(Set<String> a, Set<String> b) =>
    a.length == b.length && a.containsAll(b);

bool _workingModeReaches(
  Map<String, Object?> nodes, {
  required String from,
  required String to,
}) {
  if (!nodes.containsKey(from)) return false;
  final visited = <String>{from};
  final queue = <String>[from];
  while (queue.isNotEmpty) {
    final current = queue.removeAt(0);
    for (final next in _workingModeOutputTargets(nodes, current)) {
      if (next == to) return true;
      if (nodes.containsKey(next) && visited.add(next)) queue.add(next);
    }
  }
  return false;
}

/// The storage selection of the main configuration.
enum AppConfigStorageMode {
  /// The platform default: IndexedDB on Web, an app-private file on native.
  platform,

  /// An explicit in-memory document for tests and embedding.
  memory,
}

/// Bootstrap parameters of the single main `AppConfig`.
///
/// The source is chosen here, before the document is read (SPEC §10.2/§11).
/// On a confirmed first-run absence the schema defaults are written through the
/// adapter's create-if-absent, so the same document is editable, exportable and
/// importable from the first launch. A read error or invalid stored document
/// never authorizes that write.
final class AppConfigBootstrapOptions {
  /// Creates options for the platform storage.
  const AppConfigBootstrapOptions.platform({
    this.filePath,
    this.includeBraveTools,
    this.pluginContributions = const <AppConfigPluginContribution>[],
    this.toolNames = const <String>[],
    this.memoryStorage,
    this.debugMode,
  }) : mode = AppConfigStorageMode.platform;

  /// Creates options over the explicit in-memory store.
  ///
  /// [memoryStorage] lets a host or test supply the storage document (for
  /// example a file being imported into a fresh runtime). When omitted, an
  /// absent in-memory document is used and no default seed is materialized.
  const AppConfigBootstrapOptions.memory({
    this.includeBraveTools,
    this.pluginContributions = const <AppConfigPluginContribution>[],
    this.toolNames = const <String>[],
    this.memoryStorage,
    this.debugMode,
  }) : mode = AppConfigStorageMode.memory,
       filePath = null;

  /// The selected backend.
  final AppConfigStorageMode mode;

  /// Optional native file path; `AIUI_CONFIG_FILE` and the app-private default
  /// follow when absent.
  final String? filePath;

  /// Whether the Brave branches are part of the descriptor; defaults to the
  /// compile-time platform policy.
  final bool? includeBraveTools;

  /// Settings contributions collected from the registered plugins before the
  /// document is opened (descriptor fragments, defaults, migrations).
  final List<AppConfigPluginContribution> pluginContributions;

  /// Tool names registered before the document is opened, so every registered
  /// tool gets a `tools.<name>.enabled` declaration.
  final List<String> toolNames;

  /// Optional in-memory document supplied by a host or test.
  final AisetStorage? memoryStorage;

  /// Overrides the build-level debug switch (tests prove the release behavior).
  ///
  /// `null` follows [debugConfigEnabled]. Debug-only configuration
  /// (`debug_secrets`, `debug.server_base_url`) is read only when this is true.
  final bool? debugMode;

  /// The effective Brave policy.
  bool get braveToolsIncluded => includeBraveTools ?? braveBuiltinsEnabled;

  /// Whether debug-only configuration features are active.
  bool get debugFeaturesEnabled => debugMode ?? debugConfigEnabled;

  /// Returns a copy with plugin-derived settings contributions.
  ///
  /// Host-supplied contributions and tool names are MERGED with the derived
  /// ones, not replaced, so a host that predeclares an extension keeps it.
  /// Contributions are deduplicated by plugin id (the host entry wins) and
  /// tool names are unioned in encounter order.
  AppConfigBootstrapOptions withPlugins({
    required List<AppConfigPluginContribution> contributions,
    required List<String> registeredToolNames,
  }) {
    final byPlugin = <String, AppConfigPluginContribution>{
      for (final contribution in pluginContributions)
        contribution.pluginId: contribution,
    };
    for (final contribution in contributions) {
      byPlugin.putIfAbsent(contribution.pluginId, () => contribution);
    }
    final mergedTools = <String>{...toolNames, ...registeredToolNames}.toList();
    final mergedContributions = byPlugin.values.toList();
    return mode == AppConfigStorageMode.platform
        ? AppConfigBootstrapOptions.platform(
            filePath: filePath,
            includeBraveTools: includeBraveTools,
            pluginContributions: mergedContributions,
            toolNames: mergedTools,
            debugMode: debugMode,
          )
        : AppConfigBootstrapOptions.memory(
            includeBraveTools: includeBraveTools,
            pluginContributions: mergedContributions,
            toolNames: mergedTools,
            memoryStorage: memoryStorage,
            debugMode: debugMode,
          );
  }
}

/// Builds the aiset mount layers for the plugin defaults in [contributions].
List<MountLayer> appConfigPluginLayers(
  Iterable<AppConfigPluginContribution> contributions,
) => <MountLayer>[
  for (final contribution in contributions)
    if (contribution.defaults.isNotEmpty)
      MountLayer(
        owner: contribution.pluginId,
        target: '',
        source: jsonEncode(contribution.defaults),
      ),
];

/// The prefix that marks a non-secret configuration variable (`SPEC.md` §10.4).
const String appConfigEnvPrefix = 'AIUI_';

/// Configuration variables an environment or `.env` may supply.
///
/// Only these names are read from the platform source, and
/// [filterConfigEnvironment] keeps only names carrying [appConfigEnvPrefix].
/// Secret names such as `BRAVE_API_KEY` and `DASHSCOPE_API_KEY` have no prefix,
/// so they stay on the `credential_ref` path and are never reachable through
/// `${...}` substitution.
const List<String> appConfigEnvNames = <String>[
  'AIUI_QWEN_ENABLED',
  'AIUI_QWEN_WORKSPACE_ID',
  'AIUI_QWEN_REGION',
  'AIUI_QWEN_MODEL',
  'AIUI_QWEN_BASE_URL',
  'AIUI_QWEN_VOICE',
  'AIUI_BRAVE_COUNTRY',
  'AIUI_BRAVE_LANGUAGE',
];

/// Keeps only configuration variables, dropping every other name.
Map<String, String> filterConfigEnvironment(Map<String, String> values) {
  final result = <String, String>{};
  values.forEach((name, value) {
    if (name.startsWith(appConfigEnvPrefix)) result[name] = value;
  });
  return result;
}

/// Builds the `${...}` resolver layers for the main configuration.
///
/// Values come from [secrets] — the process environment over `.env` on native,
/// and nothing on Web — matching the credential path's precedence. Only
/// [appConfigEnvNames] are consulted, so an arbitrary environment variable (and
/// in particular a secret) cannot be substituted into the document.
Resolver buildAppConfigResolver([SecretsProvider? secrets]) {
  final source = secrets ?? createPlatformSecretsProvider();
  final values = <String, String>{};
  for (final name in appConfigEnvNames) {
    final value = source.lookup(name);
    if (value != null) values[name] = value;
  }
  return Resolver(environment: filterConfigEnvironment(values));
}

/// Supplies the configuration's `${AIUI_*}` placeholders as a mount layer.
///
/// A placeholder cannot be a descriptor `default`: aiset checks a default
/// against the node constraints (`enum`, lengths, type) before substitution, so
/// `${AIUI_QWEN_REGION:-…}` would fail the `region` enum and
/// `${AIUI_QWEN_ENABLED:-false}` cannot be a bool default. Mount-layer values
/// are ordinary stored values: the resolver substitutes them and the node
/// constraints see the resolved value. The layer only fills a field the
/// document does not set, so a user value still wins (`SPEC.md` §10.1,
/// amendment 7).
///
/// Only variables actually present are mounted, so an unset environment leaves
/// the descriptor defaults and the ordinary editor controls untouched. The
/// Brave entries are omitted on Web, where the descriptor has no Brave branch.
List<MountLayer> appConfigEnvironmentLayers(
  Resolver resolver, {
  required bool includeBraveTools,
}) {
  final env = resolver.environment;
  final qwen = <String, Object?>{
    if (env.containsKey('AIUI_QWEN_ENABLED'))
      'enabled': r'${AIUI_QWEN_ENABLED:-false}',
    if (env.containsKey('AIUI_QWEN_WORKSPACE_ID'))
      'workspace_id': r'${AIUI_QWEN_WORKSPACE_ID}',
    if (env.containsKey('AIUI_QWEN_REGION'))
      'region': r'${AIUI_QWEN_REGION:-ap-southeast-1}',
    if (env.containsKey('AIUI_QWEN_MODEL'))
      'model': r'${AIUI_QWEN_MODEL:-qwen3.8-omni-flash-realtime}',
    if (env.containsKey('AIUI_QWEN_BASE_URL'))
      'base_url': r'${AIUI_QWEN_BASE_URL}',
    if (env.containsKey('AIUI_QWEN_VOICE')) 'voice': r'${AIUI_QWEN_VOICE:-}',
  };
  final brave = <String, Object?>{
    if (includeBraveTools && env.containsKey('AIUI_BRAVE_COUNTRY'))
      'country': r'${AIUI_BRAVE_COUNTRY:-}',
    if (includeBraveTools && env.containsKey('AIUI_BRAVE_LANGUAGE'))
      'language': r'${AIUI_BRAVE_LANGUAGE:-}',
  };
  final root = <String, Object?>{
    if (qwen.isNotEmpty) 'providers': <String, Object?>{'qwen': qwen},
    if (brave.isNotEmpty) 'tools': <String, Object?>{'web_search': brave},
  };
  if (root.isEmpty) return const <MountLayer>[];
  return <MountLayer>[
    MountLayer(owner: 'environment', target: '', source: jsonEncode(root)),
  ];
}

/// The `SettingsBranch` of the main configuration.
///
/// Exactly one instance is registered in the application registry. Plugins add
/// settings under this document and never create a second persistent store.
final class AppConfigSettingsBranch implements SettingsBranch {
  /// Creates the branch.
  const AppConfigSettingsBranch({
    required this.documentId,
    required this.descriptorSource,
    required this.available,
  });

  /// The main document id.
  final String documentId;

  /// The descriptor the document is edited against.
  final String descriptorSource;

  /// Whether a usable session was opened.
  final bool available;

  @override
  String get path => documentId;
}

/// How an `exportTo` dialog ended.
enum AppConfigSaveOutcome {
  /// No save dialog was requested (`export`).
  notRequested,

  /// The platform wrote the file.
  saved,

  /// The user cancelled the dialog; this is not an error.
  cancelled,

  /// The platform dialog is missing or failed; nothing was written.
  failed,
}

/// A read-only description of an export.
final class AppConfigExport {
  const AppConfigExport._({
    required this.sourceText,
    required this.secretStripped,
    required this.failureCode,
    required this.failureMessage,
    this.saveOutcome = AppConfigSaveOutcome.notRequested,
    this.saveFailureCode,
    this.saveFailureMessage,
  });

  /// A successful copy.
  const AppConfigExport.success({
    required String sourceText,
    required bool secretStripped,
  }) : this._(
         sourceText: sourceText,
         secretStripped: secretStripped,
         failureCode: null,
         failureMessage: null,
       );

  /// A refusal; no text is produced.
  const AppConfigExport.refused(String code, String message)
    : this._(
        sourceText: null,
        secretStripped: false,
        failureCode: code,
        failureMessage: message,
      );

  /// The exported JSON5 text, or `null` on refusal.
  final String? sourceText;

  /// Whether at least one declared secret was omitted.
  final bool secretStripped;

  /// Stable refusal code, or `null`.
  final String? failureCode;

  /// English refusal message, or `null`.
  final String? failureMessage;

  /// How the save dialog ended.
  final AppConfigSaveOutcome saveOutcome;

  /// Stable platform save failure code, or `null`.
  final String? saveFailureCode;

  /// English platform save failure message, or `null`.
  final String? saveFailureMessage;

  /// Whether the export produced text.
  bool get exported => sourceText != null;

  /// Whether the user cancelled the save dialog (not an error).
  bool get saveCancelled => saveOutcome == AppConfigSaveOutcome.cancelled;

  /// Whether the text was written by the platform dialog.
  bool get saved => saveOutcome == AppConfigSaveOutcome.saved;

  /// Whether the platform save dialog failed.
  bool get saveFailed => saveOutcome == AppConfigSaveOutcome.failed;

  /// The label the UI must show: a secret-stripped copy is never presented as
  /// the complete configuration.
  String get label =>
      secretStripped ? 'Secret-stripped configuration copy' : 'Configuration';

  /// Returns a copy with the save outcome of a picker call.
  AppConfigExport withSaveOutcome(
    AppConfigSaveOutcome outcome, {
    String? failureCode,
    String? failureMessage,
  }) => AppConfigExport._(
    sourceText: sourceText,
    secretStripped: secretStripped,
    failureCode: failureCode ?? this.failureCode,
    failureMessage: failureMessage ?? this.failureMessage,
    saveOutcome: outcome,
    saveFailureCode: failureCode,
    saveFailureMessage: failureMessage,
  );
}

/// A reviewed import candidate; [commit] is a separate, explicit call.
final class AppConfigImportPreview {
  const AppConfigImportPreview._({
    required this.sourceText,
    required this.incomingText,
    required this.candidateText,
    required this.review,
    required this.diff,
    required this.failureCode,
    required this.failureMessage,
    required this.issues,
    required this.validationIssues,
    required this.migrated,
    required this.baseRevision,
    this.keptPointers = const <String>[],
  });

  /// A valid candidate ready for confirmation.
  const AppConfigImportPreview.ready({
    required String sourceText,
    required String incomingText,
    required String candidateText,
    required AisetImportReview review,
    required AisetImportDiff diff,
    required bool migrated,
    required String baseRevision,
    List<AppConfigIssue> issues = const <AppConfigIssue>[],
    List<String> keptPointers = const <String>[],
  }) : this._(
         sourceText: sourceText,
         incomingText: incomingText,
         candidateText: candidateText,
         review: review,
         diff: diff,
         failureCode: null,
         failureMessage: null,
         issues: issues,
         validationIssues: const <AisetIssue>[],
         migrated: migrated,
         baseRevision: baseRevision,
         keptPointers: keptPointers,
       );

  /// A refused candidate; nothing can be committed.
  const AppConfigImportPreview.refused(
    String code,
    String message, {
    List<AppConfigIssue> issues = const <AppConfigIssue>[],
    List<AisetIssue> validationIssues = const <AisetIssue>[],
  }) : this._(
         sourceText: null,
         incomingText: null,
         candidateText: null,
         review: null,
         diff: null,
         failureCode: code,
         failureMessage: message,
         issues: issues,
         validationIssues: validationIssues,
         migrated: false,
         baseRevision: '',
       );

  /// The bytes exactly as selected/loaded.
  final String? sourceText;

  /// The source after an optional migration, before validation.
  final String? incomingText;

  /// The exact candidate text the review committed to.
  final String? candidateText;

  /// The review token binding the candidate to the base revision.
  final AisetImportReview? review;

  /// Pointers added/changed/removed, never values.
  final AisetImportDiff? diff;

  /// Stable refusal code, or `null`.
  final String? failureCode;

  /// English refusal message, or `null`.
  final String? failureMessage;

  /// Semantic (cross-field/platform) issues.
  final List<AppConfigIssue> issues;

  /// Descriptor/pipeline validation issues.
  final List<AisetIssue> validationIssues;

  /// Whether the source was migrated before review.
  final bool migrated;

  /// The source revision the review read.
  final String baseRevision;

  /// Undeclared pointers preserved as inert extensions (`ImportUnknownNodes.keep`),
  /// pointers only, never values.
  final List<String> keptPointers;

  /// Whether the candidate may be committed.
  bool get ready => review != null && candidateText != null;
}

/// How a stored configuration change becomes effective.
///
/// `live` is applied immediately, `turnBoundary` is applied between utterances
/// (the library reports this as `reload_required`), and `restartRequired`
/// re-creates the affected subsystem.
enum AppConfigApplyPolicy {
  /// Applied immediately.
  live,

  /// Applied at the next turn boundary / host reload.
  turnBoundary,

  /// Requires a subsystem or process restart.
  restartRequired,

  /// Stored, but the application handler failed.
  applyFailed,
}

/// A committed (or refused) import.
final class AppConfigImportResult {
  const AppConfigImportResult({
    required this.stored,
    required this.applicationState,
    required this.failureCode,
    required this.failureMessage,
    required this.diff,
    this.refreshed = true,
    this.refreshFailureCode,
    this.refreshFailureMessage,
    this.keptPointers = const <String>[],
  });

  /// Whether the candidate reached storage.
  final bool stored;

  /// The library's application state after a stored commit.
  final ApplicationState? applicationState;

  /// Stable refusal code, or `null`.
  final String? failureCode;

  /// English refusal message, or `null`.
  final String? failureMessage;

  /// The diff of the applied candidate.
  final AisetImportDiff? diff;

  /// Whether the editor re-read the stored document after a successful
  /// commit. `false` reports a stored-but-stale editor explicitly (R8A-08).
  final bool refreshed;

  /// Stable post-commit refresh failure code, or `null`.
  final String? refreshFailureCode;

  /// English post-commit refresh failure message, or `null`.
  final String? refreshFailureMessage;

  /// Undeclared pointers preserved in the committed document, pointers only.
  final List<String> keptPointers;

  /// Whether the write was stored but the editor could not refresh.
  bool get refreshFailed => stored && !refreshed;

  /// The apply policy named by the library's application state.
  AppConfigApplyPolicy? get applyPolicy => switch (applicationState) {
    ApplicationState.applied => AppConfigApplyPolicy.live,
    ApplicationState.reloadRequired => AppConfigApplyPolicy.turnBoundary,
    ApplicationState.restartRequired => AppConfigApplyPolicy.restartRequired,
    ApplicationState.applyFailed => AppConfigApplyPolicy.applyFailed,
    null => null,
  };

  /// Whether the import may be applied live without a reload/restart.
  bool get live => applicationState == ApplicationState.applied;

  /// Whether the host must reload configuration.
  bool get reloadRequired =>
      applicationState == ApplicationState.reloadRequired;

  /// Whether the host must restart the affected subsystem.
  bool get restartRequired =>
      applicationState == ApplicationState.restartRequired;

  /// Whether the write succeeded but application failed.
  bool get applyFailed => applicationState == ApplicationState.applyFailed;
}

/// The headless save/load controller of the main `AppConfig`.
final class AppConfigController {
  /// Creates a controller over an open session.
  AppConfigController({
    required this.service,
    required this.documentId,
    required this.principal,
    required this.editor,
    required this.includeBraveTools,
    this.debugFeaturesEnabled = false,
    this.migrator = const AppConfigMigrator(),
    this.backupBeforeMigration,
    this.reloadEditor,
    this.effectiveValidator,
  });

  /// The pipeline service holding the document.
  final AisetService service;

  /// The registered main document id.
  final String documentId;

  /// The local host principal.
  final Principal principal;

  /// The headless editor over the same session.
  final AisetEditorController editor;

  /// Whether Brave branches are part of the schema.
  final bool includeBraveTools;

  /// Whether a release build must strip `debug_secrets` on import/repair.
  ///
  /// Debug builds keep the raw values so the runtime can seed its
  /// `SecretsProvider`; a release import removes them before storing.
  final bool debugFeaturesEnabled;

  /// The migration hook.
  final AppConfigMigrator migrator;

  /// Optional backup callback used before a schema migration.
  final Future<void> Function()? backupBeforeMigration;

  /// Optional editor reload seam; defaults to [editor.reload]. Tests use it to
  /// prove a post-commit reread failure is reported instead of hidden.
  final Future<AisetReloadResult> Function()? reloadEditor;

  /// The one effective-candidate validator shared with startup and import.
  final AppConfigEffectiveValidator? effectiveValidator;

  /// Effective values of the current snapshot, with defaults applied.
  AppConfigValues get values => AppConfigValues.fromRoot(
    editor.snapshot?.effectiveTree,
    includeBraveTools: includeBraveTools,
  );

  /// The current stored source revision.
  String get revision => editor.snapshot?.sourceRevision ?? '';

  /// Exports the configuration without changing the revision or active state.
  ///
  /// Secrets are excluded by default. `includeSecrets: true` is refused unless
  /// `policies.export_secrets` is enabled; that is the explicit secret policy
  /// SPEC §10.3 requires.
  Future<AppConfigExport> export({bool includeSecrets = false}) async {
    if (includeSecrets && !values.exportSecretsAllowed) {
      return const AppConfigExport.refused(
        'export_secrets_disabled',
        'Exporting secrets requires policies.export_secrets to be enabled.',
      );
    }
    final AisetExportResult result;
    try {
      result = await service.exportDocument(
        documentId,
        principal: principal,
        exportSecrets: includeSecrets,
      );
    } on AisetFailure catch (error) {
      return AppConfigExport.refused(error.code, error.message);
    }
    final failure = result.failure;
    if (failure != null || result.sourceText == null) {
      return AppConfigExport.refused(
        failure?.code ?? 'export_failed',
        failure?.message ?? 'The configuration could not be exported.',
      );
    }
    var sourceText = result.sourceText!;
    var secretStripped = result.secretStripped;
    // Raw debug secrets are ALWAYS stripped, even on the explicit
    // `includeSecrets` path: the debug section must never reach a file
    // (SPEC_.md debug-secrets amendment). The default path already omits it
    // because the descriptor marks the section secret.
    final exportedRoot = parse(sourceText).storedValue();
    if (stripDebugSecrets(exportedRoot)) {
      sourceText = encodeAppConfigStoredTree(exportedRoot);
      secretStripped = true;
    }
    return AppConfigExport.success(
      sourceText: sourceText,
      secretStripped: secretStripped,
    );
  }

  /// Exports through [picker]; a cancelled dialog is not an error.
  ///
  /// The export itself is completed before the picker is asked, so a cancel
  /// changes neither the revision nor the active settings (SPEC §10.3).
  Future<AppConfigExport> exportTo(
    AppConfigFilePicker picker, {
    bool includeSecrets = false,
    String suggestedName = 'aiui-settings.json5',
  }) async {
    final result = await export(includeSecrets: includeSecrets);
    final text = result.sourceText;
    if (text == null) return result;
    if (!picker.available) {
      return result.withSaveOutcome(
        AppConfigSaveOutcome.failed,
        failureCode: 'picker_unavailable',
        failureMessage:
            'No platform save dialog is available; nothing was '
            'written.',
      );
    }
    try {
      final saved = await picker.saveText(
        suggestedName: suggestedName,
        text: text,
      );
      return result.withSaveOutcome(
        saved ? AppConfigSaveOutcome.saved : AppConfigSaveOutcome.cancelled,
      );
    } on Object catch (error) {
      return result.withSaveOutcome(
        AppConfigSaveOutcome.failed,
        failureCode: 'save_failed',
        failureMessage:
            'The platform save dialog failed (${error.runtimeType}); nothing '
            'was written.',
      );
    }
  }

  /// Reads, parses, migrates and reviews [bytes] as a whole-document
  /// replacement. Nothing is written.
  ///
  /// The order is SPEC §10.3: size/encoding → JSON5 → version → descriptor and
  /// semantic validation → candidate diff/review. Invalid or unsupported input
  /// returns [AppConfigImportPreview.refused] and leaves the working
  /// configuration untouched.
  Future<AppConfigImportPreview> previewBytes(Uint8List bytes) async {
    final limit = values.maxImportBytes;
    if (bytes.length > limit) {
      return const AppConfigImportPreview.refused(
        'payload_too_large',
        'The selected file exceeds the configured import size limit.',
      );
    }
    final String text;
    try {
      text = utf8.decode(bytes, allowMalformed: false);
    } on FormatException {
      return const AppConfigImportPreview.refused(
        'invalid_encoding',
        'The selected file is not valid UTF-8.',
      );
    }
    return previewText(text);
  }

  /// Reviews a file chosen through the picker seam.
  ///
  /// The picker already enforced [maxImportBytes] before reading the whole
  /// file; [PickedConfigFile.oversized] carries that refusal without
  /// allocating the payload.
  Future<AppConfigImportPreview> previewPicked(PickedConfigFile file) async {
    if (file.oversized) {
      return const AppConfigImportPreview.refused(
        'payload_too_large',
        'The selected file exceeds the configured import size limit.',
      );
    }
    final String text;
    try {
      text = utf8.decode(file.bytes, allowMalformed: false);
    } on FormatException {
      return const AppConfigImportPreview.refused(
        'invalid_encoding',
        'The selected file is not valid UTF-8.',
      );
    }
    return previewText(text);
  }

  /// Reviews [text] as a candidate; nothing is written.
  Future<AppConfigImportPreview> previewText(String text) async {
    var source = text;
    final Json5Document parsed;
    final Object? root;
    try {
      parsed = parse(source);
      root = parsed.storedValue();
    } on Json5ParseException catch (error) {
      return AppConfigImportPreview.refused(
        'parse_error',
        'The selected file is not valid JSON5: ${error.message}',
      );
    }
    final map = root is Map ? root : null;
    if (map == null) {
      return const AppConfigImportPreview.refused(
        'invalid_root',
        'The configuration root must be an object.',
      );
    }
    final version = _readVersion(map);
    if (version == null) {
      return const AppConfigImportPreview.refused(
        'invalid_schema_version',
        'schema_version must be a positive integer.',
      );
    }
    var migrated = false;
    if (version != migrator.currentVersion) {
      try {
        if (version < migrator.currentVersion) {
          final backup = backupBeforeMigration;
          if (backup == null) {
            return const AppConfigImportPreview.refused(
              'migration_backup_unavailable',
              'This storage cannot create the backup required before a schema '
                  'migration.',
            );
          }
          source = await migrator.migrate(
            source,
            fromVersion: version,
            backup: backup,
          );
          migrated = true;
          final reparsed = parse(source).storedValue();
          if (reparsed is! Map) {
            return const AppConfigImportPreview.refused(
              'invalid_root',
              'The migrated configuration root must be an object.',
            );
          }
        } else {
          return AppConfigImportPreview.refused(
            'unsupported_schema_version',
            'The configuration schema version $version is newer than this '
                'build (${migrator.currentVersion}).',
          );
        }
      } on AppConfigMigrationException catch (error) {
        return AppConfigImportPreview.refused(error.code, error.message);
      } on Json5ParseException catch (error) {
        return AppConfigImportPreview.refused(
          'parse_error',
          'The migrated file is not valid JSON5: ${error.message}',
        );
      }
    }
    var migratedRoot = parse(source).storedValue();
    // Import safety (SPEC §7.6): a whole-document import never carries an MCP
    // approval from another installation. Only an explicit `approved: true`
    // requires rewriting the candidate. A release build also removes raw debug
    // secrets before they are stored; a debug build keeps them for seeding.
    var rewritten = resetImportedMcpApprovals(migratedRoot);
    if (!debugFeaturesEnabled && stripDebugSecrets(migratedRoot)) {
      rewritten = true;
    }
    if (rewritten) {
      source = encodeAppConfigStoredTree(migratedRoot);
      migratedRoot = parse(source).storedValue();
    }
    final validator =
        effectiveValidator ??
        AppConfigEffectiveValidator(
          registration: service.registrationOf(documentId),
          includeBraveTools: includeBraveTools,
        );
    final validation = validator.validateStored(migratedRoot);
    if (!validation.valid) {
      return AppConfigImportPreview.refused(
        'invalid_setting',
        'The configuration violates ${validation.issues.length} validity '
            'rule(s).',
        issues: validation.issues,
      );
    }
    final AisetImportResult result;
    try {
      result = await service.importDocument(
        documentId,
        source,
        principal: principal,
        mode: ImportMode.replaceDocument,
        dryRun: true,
        unknownNodes: ImportUnknownNodes.keep,
      );
    } on AisetFailure catch (error) {
      return AppConfigImportPreview.refused(error.code, error.message);
    }
    final failure = result.failure;
    if (failure != null) {
      return AppConfigImportPreview.refused(
        failure.code,
        failure.message,
        validationIssues: result.validation?.issues ?? const <AisetIssue>[],
      );
    }
    final review = result.review;
    final candidate = result.candidateText;
    if (review == null || candidate == null) {
      return AppConfigImportPreview.refused(
        'review_unavailable',
        'The candidate could not be reviewed.',
        validationIssues: result.validation?.issues ?? const <AisetIssue>[],
      );
    }
    final kept = <String>{
      ...result.keptUndeclared,
      ...appConfigExtensionPointers(
        service.descriptorOf(documentId),
        migratedRoot,
      ),
    }.toList()..sort();
    return AppConfigImportPreview.ready(
      sourceText: text,
      incomingText: source,
      candidateText: candidate,
      review: review,
      diff: result.diff,
      migrated: migrated,
      baseRevision: review.base.source ?? '',
      issues: const <AppConfigIssue>[],
      keptPointers: kept,
    );
  }

  /// Commits a reviewed candidate with the revision check.
  ///
  /// A stale review or a failed write leaves the working configuration as it
  /// was; the candidate can be reviewed again. A stored-but-apply-failed result
  /// is reported honestly (stored true, applyFailed true).
  Future<AppConfigImportResult> commit(AppConfigImportPreview preview) async {
    final review = preview.review;
    final incoming = preview.incomingText;
    if (review == null || incoming == null) {
      return AppConfigImportResult(
        stored: false,
        applicationState: null,
        failureCode: preview.failureCode ?? 'not_reviewed',
        failureMessage:
            preview.failureMessage ?? 'The candidate was not reviewed.',
        diff: null,
      );
    }
    final AisetImportResult result;
    try {
      result = await service.importDocument(
        documentId,
        incoming,
        principal: principal,
        mode: ImportMode.replaceDocument,
        review: review,
        unknownNodes: ImportUnknownNodes.keep,
      );
    } on AisetFailure catch (error) {
      return AppConfigImportResult(
        stored: false,
        applicationState: null,
        failureCode: error.code,
        failureMessage: error.message,
        diff: null,
      );
    }
    if (!result.stored) {
      final failure = result.failure;
      return AppConfigImportResult(
        stored: false,
        applicationState: result.write?.applicationState,
        failureCode: failure?.code ?? 'import_failed',
        failureMessage: failure?.message ?? 'The configuration was not stored.',
        diff: result.diff,
      );
    }
    var refreshed = true;
    String? refreshCode;
    String? refreshMessage;
    try {
      final reload = await (reloadEditor ?? editor.reload)();
      if (reload.snapshot == null) {
        refreshed = false;
        refreshCode = reload.failure?.code ?? 'reload_failed';
        refreshMessage =
            reload.failure?.message ??
            'The committed configuration could not be re-read.';
      }
    } on Object catch (error) {
      refreshed = false;
      refreshCode = 'reload_failed';
      refreshMessage =
          'The committed configuration could not be re-read '
          '(${error.runtimeType}).';
    }
    return AppConfigImportResult(
      stored: true,
      applicationState: result.write?.applicationState,
      failureCode: null,
      failureMessage: null,
      diff: result.diff,
      refreshed: refreshed,
      refreshFailureCode: refreshCode,
      refreshFailureMessage: refreshMessage,
      keptPointers: preview.keptPointers,
    );
  }

  /// Reviews then commits [text] in one call (for tests and embedding).
  Future<AppConfigImportResult> loadText(String text) async {
    final preview = await previewText(text);
    return commit(preview);
  }

  static int? _readVersion(Map<dynamic, dynamic> root) {
    if (!root.containsKey('schema_version')) return appConfigSchemaVersion;
    final value = root['schema_version'];
    if (value is int && value > 0) return value;
    return null;
  }
}

/// The outcome of repairing an unavailable stored configuration.
final class AppConfigRepairResult {
  /// Creates a repair result.
  const AppConfigRepairResult({
    required this.stored,
    required this.repaired,
    required this.failureCode,
    required this.failureMessage,
    this.issues = const <AppConfigIssue>[],
  });

  /// Whether the candidate reached storage.
  final bool stored;

  /// Whether the runtime became usable after the repair.
  final bool repaired;

  /// Stable refusal code, or `null`.
  final String? failureCode;

  /// English refusal message, or `null`.
  final String? failureMessage;

  /// Validity rules the candidate violated.
  final List<AppConfigIssue> issues;
}

/// The opened runtime of the main configuration.
final class AppConfigRuntime {
  AppConfigRuntime._({
    required this.options,
    required this.documentId,
    required this.descriptorSource,
    required this.storageLabel,
    required AppConfigController? controller,
    required String? failureCode,
    required String? failureMessage,
    required AppConfigValues fallbackValues,
    List<AppConfigIssue> issues = const <AppConfigIssue>[],
    AppConfigStorageChoice? storage,
    AppConfigEffectiveValidator? repairValidator,
    String? repairRevision,
    AppConfigMigrator migrator = const AppConfigMigrator(),
    Future<void> Function()? backupBeforeMigration,
  }) : _controller = controller,
       _failureCode = failureCode,
       _failureMessage = failureMessage,
       fallbackValues = fallbackValues,
       _issues = List<AppConfigIssue>.unmodifiable(issues),
       _storage = storage,
       _repairValidator = repairValidator,
       _repairRevision = repairRevision,
       _migrator = migrator,
       _backupBeforeMigration = backupBeforeMigration;

  /// Creates an unavailable runtime that keeps the descriptor branch visible.
  factory AppConfigRuntime.unavailable({
    required AppConfigBootstrapOptions options,
    required String documentId,
    required String descriptorSource,
    required String storageLabel,
    required String failureCode,
    required String failureMessage,
    List<AppConfigIssue> issues = const <AppConfigIssue>[],
  }) => AppConfigRuntime._(
    options: options,
    documentId: documentId,
    descriptorSource: descriptorSource,
    storageLabel: storageLabel,
    controller: null,
    failureCode: failureCode,
    failureMessage: failureMessage,
    issues: issues,
    fallbackValues: _fallbackValues(options),
  );

  /// The options used for the open attempt.
  final AppConfigBootstrapOptions options;

  /// The main document id.
  final String documentId;

  /// The descriptor text in force.
  final String descriptorSource;

  /// Stable storage label (`web_indexed_db`, `native_file`, `memory`).
  final String storageLabel;

  AppConfigController? _controller;

  /// The headless controller, or `null` when no session could be opened.
  AppConfigController? get controller => _controller;

  String? _failureCode;

  /// Stable failure code, or `null`.
  String? get failureCode => _failureCode;

  String? _failureMessage;

  /// English failure message, or `null`.
  String? get failureMessage => _failureMessage;

  List<AppConfigIssue> _issues;

  /// Validity rules that made the stored document unusable.
  ///
  /// Empty unless [failureCode] is `invalid_setting_config`; the UI shows
  /// them and offers [repairText]/[repairBytes] instead of asking the user to
  /// delete the stored file (step 8b F-1).
  List<AppConfigIssue> get issues => _issues;

  /// Values shown when no session is available (descriptor defaults plus any
  /// plugin mount layers).
  final AppConfigValues fallbackValues;

  final AppConfigStorageChoice? _storage;
  final AppConfigEffectiveValidator? _repairValidator;
  final String? _repairRevision;
  final AppConfigMigrator _migrator;
  final Future<void> Function()? _backupBeforeMigration;

  /// Whether the document is usable.
  bool get available => _controller != null;

  /// Whether [repairText]/[repairBytes] can write a replacement document.
  bool get canRepair =>
      _storage != null && _repairValidator != null && _repairRevision != null;

  /// The effective values, or defaults when unavailable.
  AppConfigValues get values => _controller?.values ?? fallbackValues;

  /// Display name from `application.name` (default `Aiui`).
  String get applicationName => values.applicationName;

  /// IANA time zone from `application.timezone`, or empty when unset.
  String get timezone => values.timezone;

  /// Free-form location from `application.location`, or empty when unset.
  String get location => values.location;

  /// VAD minimum speech duration (`audio.vad.min_speech_ms`), default 200 ms.
  int get vadMinSpeechMs => values.vadMinSpeechMs;

  /// VAD silence duration (`audio.vad.silence_ms`), default 600 ms.
  int get vadSilenceMs => values.vadSilenceMs;

  /// Selected recording device id (`audio.capture_device_id`).
  String get captureDeviceId => values.audioCaptureDeviceId;

  /// Selected playback device id (`audio.playback_device_id`).
  String get playbackDeviceId => values.audioPlaybackDeviceId;

  /// The graph `nodes` branch of the STORED document (empty when absent).
  ///
  /// It is read from the stored tree rather than the effective tree: descriptor
  /// defaults carry the bundled default graph, so the effective tree always
  /// has `nodes`. Bootstrap must distinguish an authored `nodes` branch (build
  /// the graph from it) from the default (fall back to the bundled asset), so
  /// this getter exposes only what the document itself declares.
  Map<String, Object?> get nodes {
    final stored = _controller?.editor.snapshot?.storedTree;
    if (stored is! Map) return const <String, Object?>{};
    final branch = stored['nodes'];
    if (branch is! Map) return const <String, Object?>{};
    return <String, Object?>{
      for (final entry in branch.entries) '${entry.key}': entry.value,
    };
  }

  /// Whether the STORED document already carries a persisted panel layout.
  ///
  /// The first-run skeleton materialises empty `ui.panels.order`/`hidden`
  /// lists while the descriptor defaults supply the actual default order, so a
  /// persisted layout requires at least one stored id in either list.
  bool get hasPersistedPanelLayout {
    final stored = _controller?.editor.snapshot?.storedTree;
    if (stored is! Map) return false;
    final ui = stored['ui'];
    if (ui is! Map) return false;
    final panels = ui['panels'];
    if (panels is! Map) return false;
    final order = panels['order'];
    final hidden = panels['hidden'];
    return (order is List && order.isNotEmpty) ||
        (hidden is List && hidden.isNotEmpty);
  }

  /// The root `server_config` branch of the STORED document (empty when absent).
  ///
  /// It holds the config sent to the account server plus client metadata
  /// (`revision`, `saved_at`, `dirty`). It is read from the stored tree rather
  /// than the effective tree so descriptor defaults never look like a synced
  /// config.
  Map<String, Object?> get serverConfig {
    final stored = _controller?.editor.snapshot?.storedTree;
    if (stored is! Map) return const <String, Object?>{};
    final branch = stored['server_config'];
    if (branch is! Map) return const <String, Object?>{};
    return <String, Object?>{
      for (final entry in branch.entries) '${entry.key}': entry.value,
    };
  }

  /// The server layer revision stored in `server_config`, or `null`.
  String? get serverConfigRevision => _serverConfigString('revision');

  /// The server's last-modified time (ms) stored as `saved_at`, or `null`.
  ///
  /// The sync layer stores the server's `updated_at` here, falling back to the
  /// client clock only when the server reports none.
  int? get serverConfigSavedAt {
    final value = serverConfig['saved_at'];
    return value is int ? value : null;
  }

  /// Whether `server_config` has unsynced local edits.
  bool get serverConfigDirty => serverConfig['dirty'] == true;

  /// The server config content, excluding [serverConfigMetadataKeys].
  Map<String, Object?> get serverConfigContent =>
      ServerConfigLocalState.contentOf(serverConfig);

  /// The local sync state of `server_config`.
  ServerConfigLocalState get serverConfigState => ServerConfigLocalState(
    content: serverConfigContent,
    revision: serverConfigRevision,
    savedAt: serverConfigSavedAt,
    dirty: serverConfigDirty,
  );

  /// The local `server_config` storage used by [ServerConfigSync].
  ServerConfigStore get serverConfigStore => _AppConfigServerConfigStore(this);

  String? _serverConfigString(String key) {
    final value = serverConfig[key];
    if (value is! String) return null;
    final text = value.trim();
    return text.isEmpty ? null : text;
  }

  /// Replaces the whole `server_config` branch through the config pipeline.
  ///
  /// Reserved metadata is written last so a content key with the same name
  /// cannot shadow it. A refused write leaves the stored branch unchanged.
  Future<bool> writeServerConfigState(ServerConfigLocalState state) async {
    final controller = _controller;
    if (controller == null) return false;
    final branch = <String, Object?>{
      ...state.content,
      if (state.revision != null) 'revision': state.revision,
      if (state.savedAt != null) 'saved_at': state.savedAt,
      'dirty': state.dirty,
    };
    try {
      await controller.editor.stageOperations(<AisetOperation>[
        AisetOperation(
          kind: AisetOperationKind.set,
          path: '/server_config',
          valueText: jsonEncode(branch),
        ),
      ]);
      final outcome = await controller.editor.applyPending();
      return outcome.status == AisetApplyStatus.applied;
    } on Object {
      return false;
    }
  }

  /// `tools.mcp.use_aiui`: whether MCP tools come from the AIUI server.
  ///
  /// The working-mode presets in Settings write this flag; the graph
  /// (`[nodes]`) decides which processing mode is active.
  bool get useAiuiMcp => values.useAiuiMcp;

  static AppConfigValues _fallbackValues(AppConfigBootstrapOptions options) {
    final layers = appConfigPluginLayers(options.pluginContributions);
    final tree = layers.isEmpty
        ? null
        : applyMountLayers(const <String, Object?>{}, layers).tree;
    return AppConfigValues.fromRoot(
      tree,
      includeBraveTools: options.braveToolsIncluded,
    );
  }

  /// Repairs an unusable stored document from [bytes] (step 8b F-1).
  Future<AppConfigRepairResult> repairBytes(Uint8List bytes) async {
    if (bytes.length > values.maxImportBytes) {
      return const AppConfigRepairResult(
        stored: false,
        repaired: false,
        failureCode: 'payload_too_large',
        failureMessage:
            'The selected file exceeds the configured import size limit.',
      );
    }
    try {
      return await repairText(utf8.decode(bytes, allowMalformed: false));
    } on FormatException {
      return const AppConfigRepairResult(
        stored: false,
        repaired: false,
        failureCode: 'invalid_encoding',
        failureMessage: 'The selected file is not valid UTF-8.',
      );
    }
  }

  /// Validates [text] and writes it over the unusable stored document.
  ///
  /// The candidate is treated as an import: MCP approvals are reset and the
  /// write is revision-checked, so a concurrent change is never overwritten.
  /// A successful write reopens the document and makes this runtime usable.
  Future<AppConfigRepairResult> repairText(String text) async {
    final storage = _storage;
    final validator = _repairValidator;
    final expectedRevision = _repairRevision;
    if (storage == null || validator == null || expectedRevision == null) {
      return AppConfigRepairResult(
        stored: false,
        repaired: false,
        failureCode: 'repair_unavailable',
        failureMessage:
            _failureMessage ??
            'The stored configuration cannot be repaired from this runtime.',
        issues: _issues,
      );
    }
    var source = text;
    final Json5Document parsed;
    final Object? root;
    try {
      parsed = parse(source);
      root = parsed.storedValue();
    } on Json5ParseException catch (error) {
      return AppConfigRepairResult(
        stored: false,
        repaired: false,
        failureCode: 'parse_error',
        failureMessage:
            'The selected file is not valid JSON5: ${error.message}',
      );
    }
    if (root is! Map) {
      return const AppConfigRepairResult(
        stored: false,
        repaired: false,
        failureCode: 'invalid_root',
        failureMessage: 'The configuration root must be an object.',
      );
    }
    final version = _rootSchemaVersion(root);
    if (version == null) {
      return const AppConfigRepairResult(
        stored: false,
        repaired: false,
        failureCode: 'invalid_schema_version',
        failureMessage: 'schema_version must be a positive integer.',
      );
    }
    if (version != _migrator.currentVersion) {
      if (version > _migrator.currentVersion) {
        return AppConfigRepairResult(
          stored: false,
          repaired: false,
          failureCode: 'unsupported_schema_version',
          failureMessage:
              'The configuration schema version $version is newer than this '
              'build (${_migrator.currentVersion}).',
        );
      }
      final backup = _backupBeforeMigration;
      if (backup == null) {
        return const AppConfigRepairResult(
          stored: false,
          repaired: false,
          failureCode: 'migration_backup_unavailable',
          failureMessage:
              'This storage cannot create the backup required before a schema '
              'migration.',
        );
      }
      try {
        source = await _migrator.migrate(
          source,
          fromVersion: version,
          backup: backup,
        );
      } on AppConfigMigrationException catch (error) {
        return AppConfigRepairResult(
          stored: false,
          repaired: false,
          failureCode: error.code,
          failureMessage: error.message,
        );
      } on Object catch (error) {
        return AppConfigRepairResult(
          stored: false,
          repaired: false,
          failureCode: 'migration_failed',
          failureMessage:
              'The configuration migration could not be completed '
              '(${error.runtimeType}).',
        );
      }
      final reparsed = parse(source).storedValue();
      if (reparsed is! Map) {
        return const AppConfigRepairResult(
          stored: false,
          repaired: false,
          failureCode: 'invalid_root',
          failureMessage: 'The migrated configuration root must be an object.',
        );
      }
    }
    final migratedRoot = parse(source).storedValue();
    var rewritten = resetImportedMcpApprovals(migratedRoot);
    if (!options.debugFeaturesEnabled && stripDebugSecrets(migratedRoot)) {
      rewritten = true;
    }
    if (rewritten) {
      source = encodeAppConfigStoredTree(migratedRoot);
    }
    final validation = validator.validateStored(parse(source).storedValue());
    if (!validation.valid) {
      return AppConfigRepairResult(
        stored: false,
        repaired: false,
        failureCode: 'invalid_setting',
        failureMessage:
            'The configuration violates ${validation.issues.length} validity '
            'rule(s).',
        issues: validation.issues,
      );
    }
    final AisetCommitResult written;
    try {
      written = await storage.storage.compareAndSwap(
        expectedRevision: expectedRevision,
        sourceText: source,
      );
    } on Object catch (error) {
      return AppConfigRepairResult(
        stored: false,
        repaired: false,
        failureCode: 'repair_write_failed',
        failureMessage:
            'The repaired configuration could not be stored '
            '(${error.runtimeType}).',
      );
    }
    if (written.status != AisetCommitStatus.committed) {
      return AppConfigRepairResult(
        stored: false,
        repaired: false,
        failureCode: 'repair_write_failed',
        failureMessage:
            'The repaired configuration was not stored '
            '(${written.status.label}); nothing changed.',
      );
    }
    final reopened = await AppConfigRuntime.open(
      options,
      migrator: _migrator,
      backupBeforeMigration: _backupBeforeMigration,
    );
    _controller = reopened._controller;
    _failureCode = reopened._failureCode;
    _failureMessage = reopened._failureMessage;
    _issues = reopened._issues;
    return AppConfigRepairResult(
      stored: true,
      repaired: reopened.available,
      failureCode: reopened.available ? null : reopened.failureCode,
      failureMessage: reopened.available ? null : reopened.failureMessage,
      issues: reopened.issues,
    );
  }

  /// The registry branch of the main configuration.
  AppConfigSettingsBranch get branch => AppConfigSettingsBranch(
    documentId: documentId,
    descriptorSource: descriptorSource,
    available: available,
  );

  /// Opens the main configuration over [options].
  ///
  /// Initial load failures are reported, not thrown: the application still
  /// starts with descriptor defaults and the diagnostics explain why the
  /// stored configuration was not used. An invalid stored document is never
  /// overwritten (SPEC §10.4).
  ///
  /// [resolver] supplies the `${AIUI_*}` values from the process environment
  /// and `.env` (`SPEC.md` §10.4). Tests and embedding may inject one. Without
  /// one, the platform source is read only for the platform storage mode: an
  /// in-memory document is deterministic and never changes with the developer's
  /// `.env` unless a resolver is passed explicitly.
  static Future<AppConfigRuntime> open(
    AppConfigBootstrapOptions options, {
    AppConfigMigrator migrator = const AppConfigMigrator(),
    Future<void> Function()? backupBeforeMigration,
    Resolver? resolver,
    String? defaultTimezone,
  }) async {
    final descriptor = _descriptorFor(options);
    final fragments = <DescriptorFragment>[
      for (final contribution in options.pluginContributions)
        for (final fragment in contribution.fragments)
          DescriptorFragment(source: fragment.source, mount: fragment.mount),
    ];
    final effectiveResolver =
        resolver ??
        (options.mode == AppConfigStorageMode.platform
            ? buildAppConfigResolver()
            : const Resolver());
    final layers = <MountLayer>[
      ...appConfigPluginLayers(options.pluginContributions),
      ...appConfigEnvironmentLayers(
        effectiveResolver,
        includeBraveTools: options.braveToolsIncluded,
      ),
    ];
    final effectiveMigrator = _withPluginMigrations(migrator, options);
    final choice = switch (options.mode) {
      AppConfigStorageMode.memory => createMemoryAppConfigStorage(
        storage: options.memoryStorage,
      ),
      AppConfigStorageMode.platform => _openPlatform(options),
    };
    if (choice is _OpenFailure) {
      return AppConfigRuntime.unavailable(
        options: options,
        documentId: appConfigDocumentId,
        descriptorSource: descriptor,
        storageLabel: choice.label,
        failureCode: choice.code,
        failureMessage: choice.message,
      );
    }
    final resolved = choice as AppConfigStorageChoice;
    resolved.beginEditingSession?.call();
    // A stored document is version-gated and, when an older schema is found,
    // backed up and migrated BEFORE descriptor acceptance (SPEC §10.4). The
    // backup is mandatory; a backend without one refuses instead of migrating
    // silently.
    final migrationFailure = await _migrateStoredIfNeeded(
      resolved: resolved,
      migrator: effectiveMigrator,
      backup: backupBeforeMigration,
    );
    if (migrationFailure != null) {
      return AppConfigRuntime._(
        options: options,
        documentId: appConfigDocumentId,
        descriptorSource: descriptor,
        storageLabel: resolved.label,
        controller: null,
        failureCode: migrationFailure.code,
        failureMessage: migrationFailure.message,
        fallbackValues: _fallbackValues(options),
        storage: resolved,
        migrator: effectiveMigrator,
        backupBeforeMigration:
            backupBeforeMigration ?? resolved.backupBeforeMigration,
      );
    }
    final AisetBootstrapResult result;
    try {
      result = await AisetBootstrap(
        source: resolved.source,
        documentId: appConfigDocumentId,
        principal: Principal.demo(id: 'aiui-local-host'),
        descriptorSource: descriptor,
        // A confirmed first run stores CONTAINERS only, never a copy of the
        // built-in defaults: defaults stay descriptor defaults and remain
        // distinguishable from user overrides (R8A-01). The containers are
        // what make the revision-checked first edit addressable.
        seedText: AppConfigSchema.skeletonSource(
          includeBraveTools: options.braveToolsIncluded,
          pluginIds: <String>[
            for (final contribution in options.pluginContributions)
              contribution.pluginId,
          ],
          toolNames: options.toolNames,
          initialTimezone: defaultTimezone,
        ),
        fragments: fragments,
        layers: layers,
        resolver: effectiveResolver,
        lastKnownGood: resolved.lastKnownGood,
      ).run();
    } on Object catch (error) {
      return AppConfigRuntime._(
        options: options,
        documentId: appConfigDocumentId,
        descriptorSource: descriptor,
        storageLabel: resolved.label,
        controller: null,
        failureCode: 'bootstrap_error',
        failureMessage:
            'The stored configuration could not be read '
            '(${error.runtimeType}).',
        fallbackValues: _fallbackValues(options),
        storage: resolved,
        migrator: effectiveMigrator,
        backupBeforeMigration:
            backupBeforeMigration ?? resolved.backupBeforeMigration,
      );
    }
    final session = result.session;
    if (session == null) {
      // The document failed descriptor validation before a session opened.
      // A descriptor-invalid document is still repairable (step 8b F-1): the
      // same registration can validate a replacement candidate.
      AppConfigEffectiveValidator? repairValidator;
      String? repairRevision;
      var repairIssues = const <AppConfigIssue>[];
      try {
        final registration = AisetDocumentRegistration(
          documentId: appConfigDocumentId,
          storage: resolved.storage,
          descriptorSource: descriptor,
          fragments: fragments,
          layers: layers,
          resolver: effectiveResolver,
        );
        final validator = AppConfigEffectiveValidator(
          registration: registration,
          includeBraveTools: options.braveToolsIncluded,
        );
        final stored = await resolved.storage.read();
        repairValidator = validator;
        repairRevision = stored.revision;
        final storedRoot = parse(stored.sourceText).storedValue();
        repairIssues = validator.validateStored(storedRoot).issues;
      } on Object {
        repairValidator = null;
        repairRevision = null;
      }
      return AppConfigRuntime._(
        options: options,
        documentId: appConfigDocumentId,
        descriptorSource: descriptor,
        storageLabel: resolved.label,
        controller: null,
        failureCode: result.failure?.code ?? result.outcome.label,
        failureMessage: result.summary,
        fallbackValues: _fallbackValues(options),
        issues: repairIssues,
        storage: resolved,
        repairValidator: repairValidator,
        repairRevision: repairRevision,
        migrator: effectiveMigrator,
        backupBeforeMigration:
            backupBeforeMigration ?? resolved.backupBeforeMigration,
      );
    }
    final validator = AppConfigEffectiveValidator(
      registration: session.registration,
      includeBraveTools: options.braveToolsIncluded,
    );
    final semantic = validator.validateStored(session.snapshot.storedTree);
    if (!semantic.valid) {
      // Descriptor-valid but contradictory settings are refused rather than
      // silently applied. The stored document is not modified; the host can
      // show the issues and offer import/repair (step 8b F-1).
      return AppConfigRuntime._(
        options: options,
        documentId: appConfigDocumentId,
        descriptorSource: descriptor,
        storageLabel: resolved.label,
        controller: null,
        failureCode: 'invalid_setting_config',
        failureMessage:
            'The stored configuration violates ${semantic.issues.length} '
            'validity rule(s); defaults stay active.',
        fallbackValues: _fallbackValues(options),
        issues: semantic.issues,
        storage: resolved,
        repairValidator: validator,
        repairRevision: session.snapshot.sourceRevision,
        migrator: effectiveMigrator,
        backupBeforeMigration:
            backupBeforeMigration ?? resolved.backupBeforeMigration,
      );
    }
    // ONE semantic pre-commit probe: editor applyPending goes through the
    // same effective-candidate rules as startup and import, so an invalid
    // draft writes nothing and the previous values stay in force (R8A-02).
    session.service.onProbeChanges(validator.probe);
    final editor = _NormalizedAisetEditorController.fromBootstrap(session);
    final controller = AppConfigController(
      service: session.service,
      documentId: appConfigDocumentId,
      principal: session.principal,
      editor: editor,
      includeBraveTools: options.braveToolsIncluded,
      debugFeaturesEnabled: options.debugFeaturesEnabled,
      migrator: effectiveMigrator,
      backupBeforeMigration:
          backupBeforeMigration ?? resolved.backupBeforeMigration,
      effectiveValidator: validator,
    );
    return AppConfigRuntime._(
      options: options,
      documentId: appConfigDocumentId,
      descriptorSource: descriptor,
      storageLabel: resolved.label,
      controller: controller,
      failureCode: null,
      failureMessage: null,
      fallbackValues: controller.values,
      storage: resolved,
      repairValidator: validator,
      repairRevision: session.snapshot.sourceRevision,
      migrator: effectiveMigrator,
      backupBeforeMigration:
          backupBeforeMigration ?? resolved.backupBeforeMigration,
    );
  }

  static String _descriptorFor(AppConfigBootstrapOptions options) =>
      AppConfigSchema.descriptorSource(
        includeBraveTools: options.braveToolsIncluded,
        pluginIds: <String>[
          for (final contribution in options.pluginContributions)
            contribution.pluginId,
        ],
        toolNames: options.toolNames,
      );

  static AppConfigMigrator _withPluginMigrations(
    AppConfigMigrator base,
    AppConfigBootstrapOptions options,
  ) {
    final steps = <int, AppConfigMigrationStep>{...base.steps};
    for (final contribution in options.pluginContributions) {
      for (final migration in contribution.migrations) {
        steps.putIfAbsent(migration.fromVersion, () => migration.step);
      }
    }
    return AppConfigMigrator(currentVersion: base.currentVersion, steps: steps);
  }

  /// Version-gates a stored document and migrates it with a mandatory backup.
  ///
  /// Returns `null` when no migration is needed or possible to determine; the
  /// bootstrap then reports an invalid document itself. Every refusal is a
  /// stable, value-free [AppConfigMigrationException]-shaped value.
  static Future<AppConfigMigrationException?> _migrateStoredIfNeeded({
    required AppConfigStorageChoice resolved,
    required AppConfigMigrator migrator,
    required Future<void> Function()? backup,
  }) async {
    final AisetStoredDocument stored;
    try {
      stored = await resolved.storage.read();
    } on AisetFailure {
      return null;
    } on Object {
      return null;
    }
    Object? root;
    try {
      root = parse(stored.sourceText).storedValue();
    } on Object {
      return null;
    }
    if (root is! Map) return null;
    final version = _rootSchemaVersion(root);
    if (version == null) return null;
    if (version > migrator.currentVersion) {
      return AppConfigMigrationException(
        'unsupported_schema_version',
        'The configuration schema version $version is newer than this '
            'build (${migrator.currentVersion}).',
      );
    }
    if (version == migrator.currentVersion) return null;
    final backupCallback = backup ?? resolved.backupBeforeMigration;
    if (backupCallback == null) {
      return const AppConfigMigrationException(
        'migration_backup_unavailable',
        'This storage cannot create the backup required before a schema '
            'migration.',
      );
    }
    var backupFailed = false;
    Future<void> guardedBackup() async {
      try {
        await backupCallback();
      } on Object {
        backupFailed = true;
        rethrow;
      }
    }

    final String migrated;
    try {
      migrated = await migrator.migrate(
        stored.sourceText,
        fromVersion: version,
        backup: guardedBackup,
      );
    } on AppConfigMigrationException catch (error) {
      return error;
    } on Object {
      return AppConfigMigrationException(
        backupFailed ? 'migration_backup_failed' : 'migration_failed',
        backupFailed
            ? 'The backup required before migration could not be created; '
                  'nothing was migrated.'
            : 'The configuration migration could not be completed; nothing '
                  'was stored.',
      );
    }
    final AisetCommitResult written;
    try {
      written = await resolved.storage.compareAndSwap(
        expectedRevision: stored.revision,
        sourceText: migrated,
      );
    } on Object {
      return const AppConfigMigrationException(
        'migration_write_failed',
        'The migrated configuration could not be stored; the previous '
            'document is unchanged.',
      );
    }
    if (written.status != AisetCommitStatus.committed) {
      return AppConfigMigrationException(
        'migration_write_failed',
        'The migrated configuration was not stored '
            '(${written.status.label}); the previous document is unchanged.',
      );
    }
    return null;
  }

  static Object _openPlatform(AppConfigBootstrapOptions options) {
    try {
      return createPlatformAppConfigStorage(
        documentId: appConfigDocumentId,
        namespace: appConfigNamespace,
        filePath: options.filePath,
      );
    } on UnsupportedError catch (error) {
      return _OpenFailure(
        label: 'unavailable',
        code: 'storage_unavailable',
        message: '$error',
      );
    } on Object catch (error) {
      return _OpenFailure(
        label: 'unavailable',
        code: 'storage_error',
        message:
            'The storage backend could not be created '
            '(${error.runtimeType}).',
      );
    }
  }

  /// Disposes the controller. Idempotent.
  Future<void> dispose() async {
    controller?.editor.dispose();
  }
}

/// [ServerConfigStore] over the main `server_config` branch.
final class _AppConfigServerConfigStore implements ServerConfigStore {
  const _AppConfigServerConfigStore(this._runtime);

  final AppConfigRuntime _runtime;

  @override
  ServerConfigLocalState read() => _runtime.serverConfigState;

  @override
  Future<bool> write(ServerConfigLocalState state) =>
      _runtime.writeServerConfigState(state);
}

int? _rootSchemaVersion(Map<dynamic, dynamic> root) {
  if (!root.containsKey('schema_version')) return appConfigSchemaVersion;
  final value = root['schema_version'];
  if (value is int && value >= 0) return value;
  return null;
}

final class _OpenFailure {
  const _OpenFailure({
    required this.label,
    required this.code,
    required this.message,
  });

  final String label;
  final String code;
  final String message;
}
