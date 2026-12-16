/// Supporting contracts of the aiui plugin SDK (SPEC 11.6–11.9).
///
/// These types are deliberately independent of Flutter: `aiui_sdk` is imported
/// by the pure-Dart `aiui_core`, so it must stay Flutter-free. UI-facing
/// contracts therefore carry opaque content values ([Object]) and typed
/// metadata; the application layer supplies Flutter `Widget`s as that content.
library;

import 'dart:async';

import 'generated/packets.g.dart' show EventPacket;
import 'node.dart';

/// Sentinel for an omitted `copyWith` parameter.
///
/// A private class cannot be constructed by callers, so unlike
/// `const Object()` its canonical instance can never collide with a value a
/// plugin passes explicitly (N3-03).
final class _Unset {
  const _Unset();
}

/// Execution mode of a tool (SPEC 7.3).
enum ToolMode {
  /// A call that can be cancelled without consequences.
  request('request'),

  /// A call that changes something; it is not cancelled on barge-in.
  execute('execute'),

  /// A long-running task that only the user can cancel.
  task('task');

  const ToolMode(this.wireName);

  /// Name used in the tool registry and in serialized settings.
  final String wireName;
}

/// Confirmation policy of a tool (SPEC 7.8).
enum ToolConfirmationPolicy {
  /// The tool is executed without a confirmation dialog.
  none,

  /// The router asks the user before executing the call.
  required,
}

/// Computes the human-visible target of a dangerous tool call for the
/// `confirmation.required` dialog (SPEC 7.10, step4a-review R4-08).
///
/// The extractor receives the exact frozen argument snapshot and returns a
/// short description of what will be acted on (for example a URL, path or
/// message recipient). Returning `null` or an empty string falls back to the
/// runtime default: the tool name plus an obvious key argument (`url`, `path`,
/// `file`, `target` or `destination`) when presented.
typedef ToolTargetExtractor = String? Function(Map<String, Object?> arguments);

/// Declaration of one tool in the registry (SPEC 7.2).
///
/// The shape matches the MCP tool description: `name`, `description`,
/// JSON-Schema [parameters], [mode], a [confirmation] policy and an [enabled]
/// flag (default `true`, SPEC 7.7).
final class ToolSpec {
  /// Creates a tool declaration.
  const ToolSpec({
    required this.name,
    required this.description,
    this.parameters = const <String, Object?>{},
    this.mode = ToolMode.request,
    this.confirmation = ToolConfirmationPolicy.none,
    this.enabled = true,
    this.target,
  });

  /// Unique tool name.
  final String name;

  /// Human-readable and model-facing description.
  final String description;

  /// JSON Schema of the tool arguments (SPEC 7.2).
  final Map<String, Object?> parameters;

  /// Cancellation semantics (SPEC 7.3).
  final ToolMode mode;

  /// Whether the user must confirm the call (SPEC 7.8).
  final ToolConfirmationPolicy confirmation;

  /// Whether the tool is offered at all; disabled tools are not registered
  /// and are absent from the initial request (SPEC 7.7).
  final bool enabled;

  /// Optional target extractor used by the confirmation dialog (SPEC 7.10).
  ///
  /// The dialog always carries the complete, frozen arguments as well; this
  /// only improves the human-readable `target` field. See
  /// [ToolTargetExtractor].
  final ToolTargetExtractor? target;
}

/// One tool invocation passed to a [ToolHandler].
final class ToolCall {
  /// Creates a tool call.
  const ToolCall({
    required this.name,
    this.arguments = const <String, Object?>{},
    this.callId,
    this.sessionId,
    this.epoch,
    this.cancellation,
  });

  /// Tool name.
  final String name;

  /// Parsed arguments.
  final Map<String, Object?> arguments;

  /// Provider call id, when the model supplies one.
  final String? callId;

  /// Session that requested the call.
  final String? sessionId;

  /// Session epoch the call was requested in (SPEC 7.3, 7.9).
  ///
  /// The runtime uses it to mark results that arrive after barge-in: they are
  /// still written to the context but never start a generation for a stale
  /// epoch.
  final int? epoch;

  /// Cooperative cancellation signal of a `request`-mode call (SPEC 7.3).
  ///
  /// The future completes on barge-in, cancel or session close. A handler
  /// should stop its work and return or throw; the runtime discards the result
  /// regardless. `execute` and `task` calls have no signal because they are
  /// never cancelled.
  final Future<void>? cancellation;

  /// Returns a copy with selected fields replaced.
  ///
  /// Pass `callId: null`, `sessionId: null`, `epoch: null` or
  /// `cancellation: null` to clear the field.
  ToolCall copyWith({
    String? name,
    Map<String, Object?>? arguments,
    Object? callId = _unset,
    Object? sessionId = _unset,
    Object? epoch = _unset,
    Object? cancellation = _unset,
  }) => ToolCall(
    name: name ?? this.name,
    arguments: arguments ?? this.arguments,
    callId: identical(callId, _unset) ? this.callId : callId as String?,
    sessionId: identical(sessionId, _unset)
        ? this.sessionId
        : sessionId as String?,
    epoch: identical(epoch, _unset) ? this.epoch : epoch as int?,
    cancellation: identical(cancellation, _unset)
        ? this.cancellation
        : cancellation as Future<void>?,
  );

  static const _Unset _unset = _Unset();
}

/// Executes a tool call and returns its JSON-compatible result.
typedef ToolHandler = Future<Object?> Function(ToolCall call);

/// Creates a node of one kind for the graph (SPEC 11.7 `NodeFactory`).
typedef NodeFactoryFn = Node Function(String nodeId);

/// A settings branch contributed to the settings UI (SPEC 11.9).
///
/// The contract is opaque in the SDK: the aiset-flutter adapter defines the
/// concrete descriptor type without adding an aiset dependency to this
/// package. A plugin that also contributes a descriptor fragment, default
/// values or migrations registers a [SettingsContribution].
abstract interface class SettingsBranch {
  /// Configuration path of the branch, for example `plugins.demo.settings`.
  String get path;
}

/// One descriptor fragment contributed by a plugin (SPEC §10.1, §11.9).
///
/// [source] is a descriptor document with a `root` node; [mount] is the
/// descriptor pointer where the root is attached (the aiset-flutter
/// `DescriptorFragment` contract, kept dependency-free here).
final class SettingsFragment {
  /// Creates a fragment.
  const SettingsFragment({required this.source, required this.mount});

  /// The descriptor document text.
  final String source;

  /// Descriptor pointer where the root node mounts.
  final String mount;
}

/// One schema migration step contributed by a plugin (SPEC §10.4).
///
/// [fromVersion] is the source version; [step] returns the document text of
/// `fromVersion + 1`. The host applies version gate and mandatory backup
/// exactly as it does for its own steps.
final class SettingsMigration {
  /// Creates a migration step.
  const SettingsMigration({required this.fromVersion, required this.step});

  /// Source version this step migrates from.
  final int fromVersion;

  /// Produces the next version's document text.
  final String Function(String sourceText) step;
}

/// A settings contribution of one plugin (SPEC §10.1, §11.9).
///
/// The plugin registers this through `AiuiRegistry.registerSettings`. The
/// registry supplies the owner id, so a contribution carries only its branch
/// path and data. [defaults] is a branch-shaped map applied as an update layer:
/// the main document and user values win (the main configuration is the base).
/// Nothing in [defaults] is materialized into the stored document.
final class SettingsContribution implements SettingsBranch {
  /// Creates a contribution.
  const SettingsContribution({
    required this.path,
    this.fragments = const <SettingsFragment>[],
    this.defaults = const <String, Object?>{},
    this.migrations = const <SettingsMigration>[],
  });

  @override
  final String path;

  /// Descriptor fragments declared by the plugin.
  final List<SettingsFragment> fragments;

  /// Branch-shaped defaults; the update layer below user values.
  final Map<String, Object?> defaults;

  /// Plugin migration steps, applied when their version is reached.
  final List<SettingsMigration> migrations;
}

/// Read/write access to the main configuration's plugin settings branch
/// (SPEC §10.1, §10.4, §11.9).
///
/// The host registers the standard implementation as an application-scope
/// service before the registry freezes (SPEC §11.3). A plugin resolves it in
/// `AiuiPlugin.start` and uses it from a hook or a contributed screen; the
/// plugin never holds a second settings store (SPEC §10.4).
///
/// Reads return the effective values of [branchPath] (main document over plugin
/// defaults). Writes go through the same validation/apply pipeline as the
/// generated settings tree, so an invalid candidate changes nothing.
abstract interface class PluginSettingsAccess {
  /// Effective values of the dot-separated [branchPath], for example
  /// `plugins.demo.settings`.
  ///
  /// Returns an empty map when the branch is absent or the configuration is
  /// unavailable; never throws for missing data.
  Map<String, Object?> readBranch(String branchPath);

  /// Stages [values] as set operations under [branchPath] and applies them.
  ///
  /// Field names are relative to the branch. The write is atomic through the
  /// one `AppConfig` pipeline (SPEC §10.4).
  Future<PluginSettingsWriteResult> writeBranch(
    String branchPath,
    Map<String, Object?> values,
  );
}

/// Outcome of [PluginSettingsAccess.writeBranch].
final class PluginSettingsWriteResult {
  /// Creates a write outcome.
  const PluginSettingsWriteResult({required this.applied, this.message});

  /// Whether the candidate passed validation and was applied.
  final bool applied;

  /// English failure detail when [applied] is `false`; `null` on success.
  final String? message;
}

/// Context passed to a registered screen builder.
final class ScreenContext {
  /// Creates a screen context.
  const ScreenContext({
    required this.route,
    this.arguments = const <String, Object?>{},
  });

  /// Route that opened the screen.
  final String route;

  /// Route arguments.
  final Map<String, Object?> arguments;
}

/// Builds a screen contributed by a plugin (SPEC 11.9 `registerScreen`).
///
/// The returned content is opaque to the SDK; the application layer expects a
/// Flutter `Widget` there.
typedef ScreenBuilder = Object Function(ScreenContext context);

/// An item added to the application menu (SPEC 11.9 `addMenuItem`).
final class MenuItem {
  /// Creates a menu item.
  const MenuItem({
    required this.id,
    required this.labelKey,
    required this.route,
    this.icon,
    this.order = 0,
  });

  /// Stable item id.
  final String id;

  /// ARB key of the localized label, not the label text itself (SPEC 16.5).
  final String labelKey;

  /// Route the item opens.
  final String route;

  /// Optional icon identifier interpreted by the presentation layer.
  final String? icon;

  /// Relative order within the menu.
  final int order;
}

/// A slot build context.
final class SlotBuildContext {
  /// Creates a slot build context.
  const SlotBuildContext({
    required this.slot,
    this.arguments = const <String, Object?>{},
    this.sessionId,
    this.locale,
  });

  /// Stable slot name, one of [SlotNames].
  final String slot;

  /// Slot-specific arguments supplied by the core.
  final Map<String, Object?> arguments;

  /// Session the slot is rendered for, when applicable.
  final String? sessionId;

  /// Current UI locale.
  final String? locale;
}

/// Builds the content of a UI slot (SPEC 11.6 `overrideWidget`).
///
/// [base] is the content built by the next lower-priority builder, or the
/// core default. The returned content is opaque to the SDK; the application
/// layer expects a Flutter `Widget` there.
typedef SlotBuilder = Object? Function(SlotBuildContext context, Object? base);

/// Stable UI slot names (SPEC 11.8).
abstract final class SlotNames {
  /// The application shell.
  static const String appShell = 'app.shell';

  /// The main menu.
  static const String appMenu = 'app.menu';

  /// The chat window.
  static const String chatWindow = 'chat.window';

  /// One chat message.
  static const String chatMessage = 'chat.message';

  /// The settings page.
  static const String settingsPage = 'settings.page';

  /// The dangerous-tool confirmation dialog.
  static const String confirmationDialog = 'confirmation.dialog';
}

/// A theme preset contributed by a plugin (SPEC 11.9, 16.3).
final class ThemePreset {
  /// Creates a theme preset.
  const ThemePreset({
    required this.id,
    required this.labelKey,
    this.defaults = const <String, Object?>{},
  });

  /// Preset id stored in `ui.theme_preset`.
  final String id;

  /// ARB key of the localized preset name.
  final String labelKey;

  /// Design-token defaults supplied by this preset. Plugin defaults are the
  /// update layer below user values (SPEC 16.3).
  final Map<String, Object?> defaults;
}

/// An ARB localization bundle contributed by a plugin (SPEC 11.9, 16.5).
final class ArbBundle {
  /// Creates an ARB bundle.
  const ArbBundle({
    required this.locale,
    required this.entries,
    this.namespace,
  });

  /// BCP-47 locale of the bundle.
  final String locale;

  /// Message key to message text.
  final Map<String, String> entries;

  /// Optional namespace used to prefix keys and detect conflicts.
  final String? namespace;
}

/// Handles an event routed to a plugin (`plugin.event`, SPEC 11.1).
typedef EventHandlerFn = FutureOr<void> Function(EventPacket event);

/// Creates a provider adapter (STT/TTS/LLM/analyzer, SPEC 11.9).
///
/// Providers are added in later steps; the skeleton only stores and resolves
/// the factory by kind.
typedef ProviderFactoryFn = Object Function();

/// The two codex kinds of SPEC 8.
///
/// [wireName] carries the specification spelling (`assistant_codex`,
/// `analysis_codex`); the Dart member names stay short. [assistantCodex] and
/// [analysisCodex] are provided as spelling aliases for new code.
enum CodexKind {
  /// System instructions for the main assistant model.
  assistant('assistant_codex'),

  /// Instructions for an audio/omni analysis model.
  analysis('analysis_codex');

  const CodexKind(this.wireName);

  /// Name used in settings, serialized configuration and documentation.
  final String wireName;

  /// Specification spelling of [assistant].
  static const CodexKind assistantCodex = assistant;

  /// Specification spelling of [analysis].
  static const CodexKind analysisCodex = analysis;
}

/// A codex contributed by a plugin (SPEC 8, 11.9 `registerCodex`).
///
/// The field set mirrors the codex structure of SPEC 8: identity, version,
/// system instructions, role, response style, language policy and references
/// to the tool and context policies. [toolPolicyRef] and [contextPolicyRef] are
/// opaque references resolved by the policies layer; Stage 1 does not interpret
/// them.
final class CodexSpec {
  /// Creates a codex.
  const CodexSpec({
    required this.id,
    required this.systemInstructions,
    this.labelKey,
    this.version = '1',
    this.role = '',
    this.responseStyle = '',
    this.languagePolicy = '',
    this.toolPolicyRef,
    this.contextPolicyRef,
    this.kind = CodexKind.assistant,
  });

  /// Stable codex id.
  final String id;

  /// System instructions sent to the model.
  final String systemInstructions;

  /// ARB key of the localized display name.
  final String? labelKey;

  /// Codex version used for cache and migration decisions.
  final String version;

  /// Role description passed to the model (SPEC 8).
  final String role;

  /// Response-style description passed to the model (SPEC 8).
  final String responseStyle;

  /// Language policy description passed to the model (SPEC 8).
  final String languagePolicy;

  /// Reference to the tool policy applied with this codex (SPEC 8).
  final String? toolPolicyRef;

  /// Reference to the context policy applied with this codex (SPEC 8).
  final String? contextPolicyRef;

  /// Whether this is an assistant or an analysis codex.
  final CodexKind kind;

  static const _Unset _unset = _Unset();

  /// Returns a copy with selected fields replaced.
  ///
  /// Pass `labelKey: null`, `toolPolicyRef: null` or `contextPolicyRef: null`
  /// to clear the corresponding nullable field.
  CodexSpec copyWith({
    String? id,
    String? systemInstructions,
    Object? labelKey = _unset,
    String? version,
    String? role,
    String? responseStyle,
    String? languagePolicy,
    Object? toolPolicyRef = _unset,
    Object? contextPolicyRef = _unset,
    CodexKind? kind,
  }) => CodexSpec(
    id: id ?? this.id,
    systemInstructions: systemInstructions ?? this.systemInstructions,
    labelKey: identical(labelKey, _unset) ? this.labelKey : labelKey as String?,
    version: version ?? this.version,
    role: role ?? this.role,
    responseStyle: responseStyle ?? this.responseStyle,
    languagePolicy: languagePolicy ?? this.languagePolicy,
    toolPolicyRef: identical(toolPolicyRef, _unset)
        ? this.toolPolicyRef
        : toolPolicyRef as String?,
    contextPolicyRef: identical(contextPolicyRef, _unset)
        ? this.contextPolicyRef
        : contextPolicyRef as String?,
    kind: kind ?? this.kind,
  );
}

/// One successful [ServerAccess.sendJson] response.
final class ServerJsonResponse {
  /// Creates a successful response.
  const ServerJsonResponse({required this.statusCode, required this.body});

  /// HTTP status code of the response.
  final int statusCode;

  /// Decoded JSON object of the `{ok: true, ...}` envelope.
  final Map<String, Object?> body;
}

/// Failure of a [ServerAccess.sendJson] exchange.
///
/// [code] is the server's error code when it supplied one (for example
/// `SKILL_NOT_FOUND`), `network_error` for a transport failure, or an adapter
/// code for a missing origin/token. [statusCode] is the HTTP status when a
/// response was received.
final class ServerAccessException implements Exception {
  /// Creates a server-access failure.
  const ServerAccessException(this.code, this.message, {this.statusCode});

  /// Machine-readable failure code.
  final String code;

  /// Human-readable, secret-free description.
  final String message;

  /// HTTP status of the failed response, or `null` when no response arrived.
  final int? statusCode;

  @override
  String toString() => 'ServerAccessException($code): $message';
}

/// Authenticated server access for plugins (origin + token + JSON requests).
///
/// The host registers the standard implementation as an application-scope
/// service before the registry freezes. A plugin resolves it in
/// `AiuiPlugin.start` and uses it from a contributed screen or hook; the
/// plugin never stores or logs the token itself.
abstract interface class ServerAccess {
  /// Resolved server origin, or `null` when no server is configured.
  Uri? get origin;

  /// Supplies the current account API token, or `null` when signed out.
  ///
  /// Resolved per request so a later sign-in or token change applies without
  /// recreating the access object.
  String? Function() get tokenProvider;

  /// Sends a bearer-authenticated JSON request to [path] on [origin].
  ///
  /// [path] starts with `/` and is appended to [origin]'s path prefix. [body]
  /// is encoded as a JSON object when present. The response must use the
  /// standard `{ok: true, ...}` / `{ok: false, code, message}` envelope: the
  /// decoded object is returned on success. Error envelopes, non-2xx statuses
  /// and transport failures throw [ServerAccessException]. A missing origin or
  /// token fails fast with [ServerAccessException] rather than sending an
  /// unauthenticated request.
  Future<ServerJsonResponse> sendJson(
    String method,
    String path, {
    Map<String, Object?>? body,
  });
}

/// Names of replaceable service types (SPEC 11.6, PLG-08).
///
/// The core must obtain these objects from the registry, never construct them
/// directly. A source-scan test in `aiui_core` enforces this; the list grows
/// when a service implementation lands.
const List<String> replaceableServiceTypeNames = <String>[
  'ContextBuilder',
  'MemoryStore',
  'TaskStore',
  'Router',
  'ToolRegistry',
  'NodeFactory',
  'ThemeProvider',
];
