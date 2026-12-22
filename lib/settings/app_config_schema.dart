/// The aiui `AppConfig` schema: branch layout, defaults, descriptor,
/// semantic validation and the Stage 1 migration contract (SPEC §10).
///
/// One `AppConfig` document holds every persistent setting. Its descriptor is
/// English-only in Stage 1 and describes the branches fixed by SPEC §10.4:
/// `application`, `execution`, `providers`, `server`, `ui`, `audio`,
/// `nodes` (the graph), `barge_in`, `diarization`, `activation` (reserved),
/// `codices`, `dialogue`, `speech_output`, `tools`, `policies`, `diagnostics`,
/// `sync`, `plugins` and `server_config` (the config sent to the account
/// server).
/// `schema_version` is the whole-document version used by the migration hook.
///
/// The Brave `web_search`/`web_fetch` branches are present on native platforms
/// only. On Web they are omitted from the descriptor and the defaults, matching
/// the approved platform policy in `SPEC_.md`; an imported document that still
/// carries them is rejected instead of silently ignored.
///
/// Secrets are never part of this schema as values: the branches store
/// `credential_ref` names resolved through the injected `SecretsProvider`.
library;

import 'dart:convert';
import 'dart:typed_data';

import '../nodes/qwen/qwen_config.dart' show qwenDefaultModel;
import '../tools/secrets.dart';
import 'debug_config.dart';

/// The registered document id of the single main configuration.
const String appConfigDocumentId = 'aiui.config';

/// The storage namespace used by the Web adapter.
const String appConfigNamespace = 'aiui';

/// The Stage 1 schema version written as `schema_version`.
const int appConfigSchemaVersion = 1;

/// The branch names of the main `AppConfig`, in descriptor order.
const List<String> appConfigBranches = <String>[
  'application',
  'execution',
  'providers',
  'nodes',
  'server',
  'ui',
  'audio',
  'barge_in',
  'diarization',
  'activation',
  'codices',
  'dialogue',
  'speech_output',
  'tools',
  'policies',
  'diagnostics',
  'sync',
  'plugins',
  'server_config',
];

/// Debug-only root branches (SPEC_.md debug amendments).
///
/// They are part of the descriptor in every build but are not part of the
/// ordinary user branch set: `debug_secrets` is absent from the defaults (a
/// first-run document must not carry a secret section) and is ignored/stripped
/// in release builds.
const List<String> appConfigDebugBranches = <String>['debug', 'debug_secrets'];

/// One semantic validation problem.
///
/// [path] is a JSON Pointer; [code] is a stable, value-free identifier. The
/// message names the rule and never a secret value.
final class AppConfigIssue {
  /// Creates an issue.
  const AppConfigIssue({
    required this.path,
    required this.code,
    required this.message,
  });

  /// JSON Pointer of the offending setting.
  final String path;

  /// Stable issue code.
  final String code;

  /// English description of the violated rule.
  final String message;

  @override
  String toString() => 'AppConfigIssue($path, $code: $message)';
}

/// One descriptor fragment contributed by a registered plugin.
final class AppConfigPluginFragment {
  /// Creates a fragment.
  const AppConfigPluginFragment({required this.source, required this.mount});

  /// Descriptor document text with a `root` node.
  final String source;

  /// Descriptor pointer where the root mounts.
  final String mount;
}

/// One migration step contributed by a registered plugin.
final class AppConfigPluginMigration {
  /// Creates a step.
  const AppConfigPluginMigration({
    required this.fromVersion,
    required this.step,
  });

  /// Source version this step migrates from.
  final int fromVersion;

  /// Produces the next version's document text.
  final String Function(String sourceText) step;
}

/// The settings contribution of one registered plugin (SPEC §10.1, §11.9).
///
/// Contributions are collected from the plugin registry **before** the main
/// `AppConfig` is opened. [defaults] is a branch-shaped update layer: built-in
/// schema defaults are the base, plugin defaults fill absent values, and the
/// user's stored document wins every conflict. Defaults are never
/// materialized into the stored source.
final class AppConfigPluginContribution {
  /// Creates a contribution.
  const AppConfigPluginContribution({
    required this.pluginId,
    required this.path,
    this.fragments = const <AppConfigPluginFragment>[],
    this.defaults = const <String, Object?>{},
    this.migrations = const <AppConfigPluginMigration>[],
  });

  /// Stable plugin id; also the `plugins.<id>` branch owner.
  final String pluginId;

  /// Registered branch path, for example `plugins.demo.settings`.
  final String path;

  /// Descriptor fragments declared by the plugin.
  final List<AppConfigPluginFragment> fragments;

  /// Branch-shaped defaults (the update layer below user values).
  final Map<String, Object?> defaults;

  /// Plugin migration steps.
  final List<AppConfigPluginMigration> migrations;
}

/// How one raw `diarization.voices[].embeddings` entry is interpreted.
enum SpeakerEmbeddingKind {
  /// A base64-encoded little-endian `Float32List` stored inline in the config.
  base64,

  /// A `storage:<filename>` reference to a server asset holding embeddings.
  storageReference,
}

/// The typed view of one `diarization.voices[]` entry.
///
/// [embeddings] keeps the raw config entries as strings (base64 vectors or
/// `storage:<filename>` references) so both round-trip unchanged. Use
/// [localEmbeddings] for the locally-decodable inline vectors and
/// [storageAssetNames] for the referenced asset filenames.
final class SpeakerVoice {
  /// Creates a speaker voice.
  const SpeakerVoice({
    required this.speakerId,
    required this.name,
    this.storage = 'both',
    this.embeddings = const <String>[],
  });

  /// Prefix of an embeddings entry that references a server asset file.
  static const String storagePrefix = 'storage:';

  /// Stable voice identity shared by the server asset and local copy.
  final String speakerId;

  /// User-facing voice name.
  final String name;

  /// Storage selection: `server`, `local` or `both`.
  final String storage;

  /// Raw config entries: base64 embeddings or `storage:<filename>` references.
  final List<String> embeddings;

  /// Whether the server copy exists according to [storage].
  bool get hasServerCopy => storage == 'server' || storage == 'both';

  /// Whether the local copy exists according to [storage].
  bool get hasLocalCopy => storage == 'local' || storage == 'both';

  /// Number of locally stored (inline base64) embedding entries.
  ///
  /// Server-copy vectors live in the referenced asset and are counted from
  /// there by the speaker-recognition screen.
  int get sampleCount => base64EmbeddingEntries.length;

  /// Raw base64 entries (not `storage:` references).
  List<String> get base64EmbeddingEntries => <String>[
    for (final entry in embeddings)
      if (!isStorageReference(entry)) entry,
  ];

  /// Raw `storage:<filename>` entries.
  List<String> get storageReferenceEntries => <String>[
    for (final entry in embeddings)
      if (isStorageReference(entry)) entry,
  ];

  /// Referenced server asset filenames (the `storage:` prefix removed).
  List<String> get storageAssetNames => <String>[
    for (final entry in embeddings) ?storageReferenceFilename(entry),
  ];

  /// Locally-decodable embeddings (malformed base64 entries and storage
  /// references are skipped).
  List<Float32List> get localEmbeddings => <Float32List>[
    for (final entry in base64EmbeddingEntries) ?decodeEmbedding(entry),
  ];

  /// Returns a copy with the given fields replaced.
  SpeakerVoice copyWith({
    String? speakerId,
    String? name,
    String? storage,
    List<String>? embeddings,
  }) => SpeakerVoice(
    speakerId: speakerId ?? this.speakerId,
    name: name ?? this.name,
    storage: storage ?? this.storage,
    embeddings: embeddings ?? this.embeddings,
  );

  /// The config JSON object for this voice, preserving raw entry strings.
  Map<String, Object?> toMap() => <String, Object?>{
    'speaker_id': speakerId,
    'name': name,
    'storage': storage,
    'embeddings': <Object?>[...embeddings],
  };

  /// Classifies one raw embeddings entry.
  static SpeakerEmbeddingKind classifyEmbedding(String entry) =>
      entry.startsWith(storagePrefix)
      ? SpeakerEmbeddingKind.storageReference
      : SpeakerEmbeddingKind.base64;

  /// Whether [entry] is a `storage:<filename>` reference.
  static bool isStorageReference(String entry) =>
      classifyEmbedding(entry) == SpeakerEmbeddingKind.storageReference;

  /// The asset filename referenced by a `storage:<filename>` entry, or `null`
  /// when [entry] is not a reference or names no file.
  static String? storageReferenceFilename(String entry) {
    if (!isStorageReference(entry)) return null;
    final filename = entry.substring(storagePrefix.length);
    return filename.isEmpty ? null : filename;
  }

  /// Builds a `storage:<filename>` config entry.
  static String storageReferenceFor(String filename) =>
      '$storagePrefix$filename';

  /// Decodes a base64-encoded little-endian `Float32List`, or `null` when the
  /// value is not valid base64 or not a whole number of float32 words.
  static Float32List? decodeEmbedding(String encoded) {
    final List<int> bytes;
    try {
      bytes = base64Decode(encoded);
    } on FormatException {
      return null;
    }
    if (bytes.isEmpty || bytes.length % 4 != 0) return null;
    final data = ByteData.sublistView(Uint8List.fromList(bytes));
    final result = Float32List(bytes.length ~/ 4);
    for (var index = 0; index < result.length; index++) {
      result[index] = data.getFloat32(index * 4, Endian.little);
    }
    return result;
  }

  /// Encodes a `Float32List` as base64 of little-endian float32 words.
  static String encodeEmbedding(Float32List embedding) {
    final data = ByteData(embedding.length * 4);
    for (var index = 0; index < embedding.length; index++) {
      data.setFloat32(index * 4, embedding[index], Endian.little);
    }
    return base64Encode(data.buffer.asUint8List());
  }
}

/// The typed view of the `tools.mcp.servers[]` entry.
final class McpServerSettings {
  /// Creates a server setting.
  const McpServerSettings({
    required this.id,
    required this.enabled,
    required this.approved,
    required this.host,
    required this.port,
    required this.path,
    required this.tls,
    required this.timeoutMs,
    required this.allowedTools,
    required this.tokenCredentialRef,
  });

  /// Server id; also the tool namespace.
  final String id;

  /// Whether the server is used at all (default `true`).
  final bool enabled;

  /// Whether the user approved this server for connection (default `false`).
  ///
  /// A new or imported server starts unapproved so an import can never grant
  /// MCP permissions by itself (SPEC §7.6 import safety).
  final bool approved;

  /// Host name or address.
  final String host;

  /// Port; `0` means the scheme default.
  final int port;

  /// MCP endpoint path.
  final String path;

  /// Whether `https` is used.
  final bool tls;

  /// Per-request timeout.
  final int timeoutMs;

  /// Allowed remote tool names; empty means all.
  final List<String> allowedTools;

  /// Credential reference name, never the token value.
  final String? tokenCredentialRef;
}

/// Per-tool rate/volume budget (SPEC §7.10).
///
/// A zero limit means "not configured" for the call/duration/volume caps; the
/// concurrency and result-size caps always have a value.
final class ToolBudgetSettings {
  /// Creates a budget.
  const ToolBudgetSettings({
    this.maxCallsPerMinute = 0,
    this.maxCallsPerSession = 0,
    this.maxDurationMs = 0,
    this.maxVolumeBytes = 0,
    this.maxConcurrentCalls = 1,
    this.timeoutMs = 30000,
    this.maxResultBytes = 1048576,
  });

  /// Calls allowed in any rolling minute; `0` means unlimited.
  final int maxCallsPerMinute;

  /// Calls allowed in one session; `0` means unlimited.
  final int maxCallsPerSession;

  /// Total execution time allowed in one session; `0` means unlimited.
  final int maxDurationMs;

  /// Total argument/result volume allowed in one session; `0` means unlimited.
  final int maxVolumeBytes;

  /// Concurrent calls for this tool.
  final int maxConcurrentCalls;

  /// One-call timeout.
  final int timeoutMs;

  /// Maximum serialized result size.
  final int maxResultBytes;

  /// The budget as a plain map.
  Map<String, Object?> toMap() => <String, Object?>{
    'max_calls_per_minute': maxCallsPerMinute,
    'max_calls_per_session': maxCallsPerSession,
    'max_duration_ms': maxDurationMs,
    'max_volume_bytes': maxVolumeBytes,
    'max_concurrent_calls': maxConcurrentCalls,
    'timeout_ms': timeoutMs,
    'max_result_bytes': maxResultBytes,
  };
}

/// The typed view of the Qwen Audio Live provider branch.
final class QwenProviderSettings {
  /// Creates provider settings.
  const QwenProviderSettings({
    required this.enabled,
    required this.credentialRef,
    required this.workspaceId,
    required this.region,
    required this.model,
    required this.baseUrl,
    required this.voice,
    required this.conversationTerminationDelay,
  });

  /// Whether the provider may be used.
  final bool enabled;

  /// Secret reference for the DashScope key.
  final String credentialRef;

  /// DashScope workspace (not a secret).
  ///
  /// Required by both dialects: it is the host-name prefix of the endpoint.
  final String workspaceId;

  /// Region id.
  final String region;

  /// Frontend realtime model id.
  final String model;

  /// Optional explicit Live WebSocket base (bare host or `wss://` URL).
  ///
  /// When set it replaces the `{workspace}.{region}.maas.aliyuncs.com` host;
  /// the fixed Live path and service model query still apply.
  final String? baseUrl;

  /// Optional voice.
  final String? voice;

  /// Seconds to wait after `end_call` for the model's farewell before the
  /// call disconnects on its own (default 10).
  final int conversationTerminationDelay;
}

/// The effective `AppConfig` values used by the runtime and the save/load
/// controller.
///
/// Construction is tolerant: a malformed value falls back to the schema default
/// and is reported by [AppConfigSchema.validateMap], never by throwing inside
/// bootstrap.
final class AppConfigValues {
  AppConfigValues._({
    required this.root,
    required this.rawTools,
    required this.rawPolicies,
    required this.rawUi,
    required this.bravePresent,
  });

  /// Reads [root], filling absent branches from [AppConfigSchema.defaults].
  ///
  /// Plugin defaults reach this view only through their mounted layers: the
  /// caller passes the tree already merged by `applyMountLayers`, so the main
  /// document and user values win (SPEC §10.1, amendment 7).
  factory AppConfigValues.fromRoot(
    Object? root, {
    bool includeBraveTools = true,
  }) {
    final defaults = AppConfigSchema.defaults(
      includeBraveTools: includeBraveTools,
    );
    final map = _migrateModelEventsLog(_asMap(root) ?? <String, Object?>{});
    final merged = _deepMerge(defaults, map);
    final tools = _asMap(merged['tools']) ?? <String, Object?>{};
    final policies = _asMap(merged['policies']) ?? <String, Object?>{};
    final bravePresent =
        tools.containsKey('web_search') || tools.containsKey('web_fetch');
    return AppConfigValues._(
      root: merged,
      rawTools: tools,
      rawPolicies: policies,
      rawUi: _asMap(merged['ui']) ?? <String, Object?>{},
      bravePresent: bravePresent,
    );
  }

  /// Effective root map with defaults applied.
  final Map<String, Object?> root;

  final Map<String, Object?> rawTools;
  final Map<String, Object?> rawPolicies;
  final Map<String, Object?> rawUi;

  /// Whether a Brave branch is present in the effective document.
  final bool bravePresent;

  /// The effective `ui` branch (appearance, layout and localization).
  Map<String, Object?> get ui => rawUi;

  /// `ui.theme_mode`: `system`, `light` or `dark`.
  String get uiThemeMode => _asString(rawUi['theme_mode']) ?? 'system';

  /// `ui.theme_preset`: the selected built-in or plugin preset id.
  String get uiThemePreset => _asString(rawUi['theme_preset']) ?? 'default';

  /// `ui.density`: `comfortable`, `standard` or `compact`.
  String get uiDensity => _asString(rawUi['density']) ?? 'standard';

  /// `ui.settings_mode`: `basic`, `advanced` or `full`.
  String get uiSettingsMode => _asString(rawUi['settings_mode']) ?? 'basic';

  /// `ui.localization.mode`: `system` or `manual`.
  String get uiLocalizationMode =>
      _asString(_asMap(rawUi['localization'])?['mode']) ?? 'system';

  /// `ui.localization.selected_locale`, when a manual choice is configured.
  String? get uiSelectedLocale =>
      _asStringOrNull(_asMap(rawUi['localization'])?['selected_locale']);

  /// `ui.localization.fallback_locale` (BCP-47; defaults to English).
  String get uiFallbackLocale =>
      _asString(_asMap(rawUi['localization'])?['fallback_locale']) ?? 'en';

  /// `ui.localization.follow_system_changes`.
  bool get uiFollowSystemChanges =>
      _asBool(_asMap(rawUi['localization'])?['follow_system_changes']) ?? true;

  /// `ui.layout` values with the schema defaults applied.
  Map<String, Object?> get uiLayout =>
      _asMap(rawUi['layout']) ?? const <String, Object?>{};

  /// `ui.panels` with defaults applied.
  Map<String, Object?> get uiPanels =>
      _asMap(rawUi['panels']) ?? const <String, Object?>{};

  /// `ui.panels.order`: standard panel ids in display order.
  ///
  /// An absent or empty list is resolved by the panel host into the default
  /// order based on the registered standard panels.
  List<String> get uiPanelOrder => _stringList(uiPanels['order']);

  /// `ui.panels.hidden`: currently hidden panel ids.
  List<String> get uiHiddenPanels => _stringList(uiPanels['hidden']);

  /// `ui.panels.seen`: panel ids that have been visible at least once.
  List<String> get uiSeenPanels => _stringList(uiPanels['seen']);

  /// `ui.panels.top_height`: user-resized top large-panel height, or `null`.
  double? get uiPanelTopHeight => _asDouble(uiPanels['top_height']);

  /// `ui.panels.bottom_height`: user-resized bottom large-panel height.
  double? get uiPanelBottomHeight => _asDouble(uiPanels['bottom_height']);

  /// `ui.conversation` display flags.
  Map<String, Object?> get uiConversation =>
      _asMap(rawUi['conversation']) ?? const <String, Object?>{};

  /// `audio` branch with schema defaults applied.
  Map<String, Object?> get audio =>
      _asMap(root['audio']) ?? const <String, Object?>{};

  /// `audio.capture_device_id`; empty means the platform default.
  String get audioCaptureDeviceId =>
      _asString(audio['capture_device_id']) ?? '';

  /// `audio.playback_device_id`; empty means the platform default.
  String get audioPlaybackDeviceId =>
      _asString(audio['playback_device_id']) ?? '';

  /// `audio.vad` branch with schema defaults applied.
  Map<String, Object?> get audioVad =>
      _asMap(audio['vad']) ?? const <String, Object?>{};

  /// `audio.vad.min_speech_ms`: minimum speech duration in milliseconds.
  ///
  /// Schema range 20–5000, default 200. A missing or out-of-range stored value
  /// falls back to the schema default so the sound node always gets a valid
  /// duration.
  int get vadMinSpeechMs {
    final value = _asInt(audioVad['min_speech_ms']);
    return value == null || value < 20 || value > 5000 ? 200 : value;
  }

  /// `audio.vad.silence_ms`: silence duration in milliseconds.
  ///
  /// Schema range 50–10000, default 600. A missing or out-of-range stored
  /// value falls back to the schema default.
  int get vadSilenceMs {
    final value = _asInt(audioVad['silence_ms']);
    return value == null || value < 50 || value > 10000 ? 600 : value;
  }

  /// `diarization` branch with schema defaults applied.
  Map<String, Object?> get diarization =>
      _asMap(root['diarization']) ?? const <String, Object?>{};

  /// `diarization.enabled`: local speaker recognition in the client graph.
  ///
  /// Defaults to `false`; independent of the server `voice_recognition`
  /// toggle.
  bool get diarizationEnabled => _asBool(diarization['enabled']) ?? false;

  /// `diarization.threshold`: cosine-similarity match threshold.
  ///
  /// Valid range is 0–1 (exclusive), default `0.65`. A missing or
  /// out-of-range stored value falls back to the default.
  double get diarizationThreshold {
    final value = _asDouble(diarization['threshold']);
    return value == null || !value.isFinite || value <= 0 || value >= 1
        ? 0.65
        : value;
  }

  /// `diarization.min_audio_seconds`: minimum speech before a decision.
  ///
  /// Must be positive, default `2.5` seconds. A missing or out-of-range stored
  /// value falls back to the default.
  double get diarizationMinAudioSeconds {
    final value = _asDouble(diarization['min_audio_seconds']);
    return value == null || !value.isFinite || value <= 0 ? 2.5 : value;
  }

  /// `diarization.max_audio_seconds`: cap on buffered recognition speech.
  ///
  /// Must be positive, default `10` seconds. A missing or out-of-range stored
  /// value falls back to the default.
  double get diarizationMaxAudioSeconds {
    final value = _asDouble(diarization['max_audio_seconds']);
    return value == null || !value.isFinite || value <= 0 ? 10.0 : value;
  }

  /// Decoded `diarization.voices` entries.
  ///
  /// Malformed entries are skipped or fall back to safe defaults: a voice
  /// needs a non-empty `speaker_id`, a missing `name` falls back to the id,
  /// an invalid `storage` defaults to `both` when a server is configured (or
  /// `local` otherwise), and raw embedding strings (base64 vectors and
  /// `storage:<filename>` references) are preserved unchanged.
  List<SpeakerVoice> get diarizationVoices {
    final raw = _asList(diarization['voices']);
    final defaultStorage = serverEndpoint != null ? 'both' : 'local';
    final result = <SpeakerVoice>[];
    for (final item in raw) {
      final map = _asMap(item);
      if (map == null) continue;
      final speakerId = _asString(map['speaker_id'])?.trim();
      if (speakerId == null || speakerId.isEmpty) continue;
      final name = _asString(map['name'])?.trim();
      final storageValue = _asString(map['storage']);
      final storage =
          storageValue == 'server' ||
              storageValue == 'local' ||
              storageValue == 'both'
          ? storageValue!
          : defaultStorage;
      final embeddings = <String>[
        for (final entry in _asList(map['embeddings']))
          if (entry is String && entry.isNotEmpty) entry,
      ];
      result.add(
        SpeakerVoice(
          speakerId: speakerId,
          name: name == null || name.isEmpty ? speakerId : name,
          storage: storage,
          embeddings: embeddings,
        ),
      );
    }
    return List<SpeakerVoice>.unmodifiable(result);
  }

  /// Schema version from the effective document.
  int get schemaVersion =>
      _asInt(root['schema_version']) ?? appConfigSchemaVersion;

  /// Monotonic store/restore revision of this configuration.
  ///
  /// Absent or malformed values are treated as `0`, so a legacy config without
  /// the field compares as the oldest version.
  int get configRevision {
    final value = _asInt(root['revision']);
    return value == null || value < 0 ? 0 : value;
  }

  /// Epoch milliseconds when this configuration revision was stored.
  ///
  /// Absent or malformed values are treated as `0`.
  int get configTimestamp {
    final value = _asInt(root['timestamp']);
    return value == null || value < 0 ? 0 : value;
  }

  /// Maximum accepted import size in bytes.
  int get maxImportBytes =>
      _asInt(_asMap(root['application'])?['max_import_bytes']) ?? 1048576;

  /// `application.name`, the display name shown in the main title.
  ///
  /// Missing or blank values fall back to the default `Aiui`.
  String get applicationName {
    final value = _asString(_asMap(root['application'])?['name'])?.trim();
    return value == null || value.isEmpty ? 'Aiui' : value;
  }

  /// `application.timezone` (IANA time zone name), or empty when unset.
  String get timezone =>
      _asString(_asMap(root['application'])?['timezone']) ?? '';

  /// `application.location` (free-form), or empty when unset.
  String get location =>
      _asString(_asMap(root['application'])?['location']) ?? '';

  /// Whether `policies.export_secrets` allows an explicit secret export.
  bool get exportSecretsAllowed =>
      _asBool(rawPolicies['export_secrets']) ?? false;

  /// Whether side-effecting tools require confirmation.
  bool get confirmSideEffects =>
      _asBool(rawPolicies['confirm_side_effects']) ?? true;

  /// Whether raw audio may be recorded.
  bool get recordRawAudio => _asBool(rawPolicies['record_raw_audio']) ?? false;

  /// Raw debug secrets (`debug_secrets`), restricted to the supported names.
  ///
  /// This is a DEBUG-only path (SPEC_.md debug-secrets amendment). A release
  /// build returns no values even when a stored document carries the section;
  /// the section is also removed on a release import. The values are never
  /// logged, exported or echoed through [toString].
  Map<String, String> get debugSecrets {
    if (!debugConfigEnabled) return const <String, String>{};
    final map = _asMap(root['debug_secrets']);
    if (map == null) return const <String, String>{};
    final result = <String, String>{};
    for (final name in SecretNames.all) {
      final value = map[name];
      if (value is String && value.isNotEmpty) result[name] = value;
    }
    return Map<String, String>.unmodifiable(result);
  }

  /// `debug.server_base_url`, or `null` when unset.
  ///
  /// The value is a debug-only local server origin; [parseDebugServerOrigin]
  /// rejects a malformed value so the same-origin behavior stays in force.
  String? get debugServerBaseUrl =>
      _asNonEmptyStringOrNull(_asMap(root['debug'])?['server_base_url']);

  /// `debug.server_api_token_ref`, or `AIUI_SERVER_API_TOKEN` when unset.
  ///
  /// The value names the secret holding the stable per-account aiui server
  /// token the Web Qwen proxy sends in its WebSocket subprotocols.
  String get serverApiTokenRef =>
      _asString(_asMap(root['debug'])?['server_api_token_ref']) ??
      SecretNames.serverApiToken;

  /// `server.endpoint`, trimmed, or `null` when unset or empty.
  ///
  /// The value is the aiui.services origin used for account auth and server
  /// stats. Empty means "use the origin the app was loaded from";
  /// [parseServerEndpoint] rejects a malformed value so that fallback stays in
  /// force.
  String? get serverEndpoint {
    final value = _asNonEmptyStringOrNull(_asMap(root['server'])?['endpoint']);
    return value?.trim();
  }

  /// `server.low_balance_threshold_micro`, or `null` when unset.
  ///
  /// Client override for the server-published low-balance threshold
  /// (micro-points). `null` means "use the server's `/info` value".
  int? get lowBalanceThresholdMicro =>
      _asInt(_asMap(root['server'])?['low_balance_threshold_micro']);

  /// `sync.check_interval_ms`: periodic background re-sync interval.
  ///
  /// Defaults to one hour. `0` disables the periodic check; explicit
  /// screen-open syncs are unaffected. Missing or negative values fall back to
  /// the default.
  int get syncCheckIntervalMs {
    final value = _asInt(_asMap(root['sync'])?['check_interval_ms']);
    return value == null || value < 0 ? 3600000 : value;
  }

  /// `diagnostics.model_events_log`, default `false`.
  ///
  /// Shows a live log of every inbound model event in the voice panel. It works
  /// in release builds and never affects the wire protocol; audio bodies and
  /// secrets stay elided/redacted.
  ///
  /// A document written before the move to `diagnostics` is still honoured
  /// through its legacy `debug.model_events_log` value until it is saved again.
  bool get modelEventsLog {
    final diagnostics = _asMap(root['diagnostics']);
    final current = diagnostics?['model_events_log'];
    if (current is bool) return current;
    return _asBool(_asMap(root['debug'])?['model_events_log']) ?? false;
  }

  /// The configured Qwen provider settings.
  QwenProviderSettings get qwen => QwenProviderSettings(
    enabled:
        _asBool(_asMap(_asMap(root['providers'])?['qwen'])?['enabled']) ??
        false,
    credentialRef:
        _asString(
          _asMap(_asMap(root['providers'])?['qwen'])?['credential_ref'],
        ) ??
        'DASHSCOPE_API_KEY',
    workspaceId:
        _asString(
          _asMap(_asMap(root['providers'])?['qwen'])?['workspace_id'],
        ) ??
        '',
    region:
        _asString(_asMap(_asMap(root['providers'])?['qwen'])?['region']) ??
        'ap-southeast-1',
    model:
        _asString(_asMap(_asMap(root['providers'])?['qwen'])?['model']) ??
        qwenDefaultModel,
    baseUrl: _asNonEmptyStringOrNull(
      _asMap(_asMap(root['providers'])?['qwen'])?['base_url'],
    ),
    voice: _asNonEmptyStringOrNull(
      _asMap(_asMap(root['providers'])?['qwen'])?['voice'],
    ),
    conversationTerminationDelay:
        _asInt(
          _asMap(
            _asMap(root['providers'])?['qwen'],
          )?['conversation_termination_delay'],
        ) ??
        10,
  );

  /// Every tool enable flag (`tools.<name>.enabled`), including plugin tools.
  ///
  /// MCP per-tool overrides are included by their override name. The mapping
  /// is passed to the core tool registry, so disabling a tool by any of these
  /// names removes it from the model request (SPEC §7.7, TOOL-01).
  Map<String, bool> get toolEnabled {
    final result = <String, bool>{};
    for (final entry in rawTools.entries) {
      if (entry.key == 'mcp' || entry.key == 'budgets') continue;
      final enabled = _asBool(_asMap(entry.value)?['enabled']);
      if (enabled != null) result[entry.key] = enabled;
    }
    result.addAll(mcpToolEnabled);
    return result;
  }

  /// Built-in tool enable flags (`tools.<name>.enabled`, default `true`).
  Map<String, bool> get builtinEnabled {
    final all = toolEnabled;
    return <String, bool>{
      if (rawTools['web_search'] is Map)
        'web_search': all['web_search'] ?? true,
      if (rawTools['web_fetch'] is Map) 'web_fetch': all['web_fetch'] ?? true,
      if (rawTools['memory_read'] is Map)
        'memory_read': all['memory_read'] ?? true,
      if (rawTools['memory_write'] is Map)
        'memory_write': all['memory_write'] ?? true,
    };
  }

  /// MCP per-tool overrides (`tools.mcp.tool_overrides.<name>.enabled`).
  Map<String, bool> get mcpToolEnabled {
    final overrides = _asMap(_asMap(rawTools['mcp'])?['tool_overrides']);
    if (overrides == null) return const <String, bool>{};
    final result = <String, bool>{};
    for (final entry in overrides.entries) {
      final value = _asMap(entry.value);
      final enabled = _asBool(value?['enabled']);
      if (enabled != null) result[entry.key] = enabled;
    }
    return result;
  }

  /// The Brave credential reference, or the default name.
  String get braveCredentialRef =>
      _asString(_asMap(rawTools['web_search'])?['credential_ref']) ??
      'BRAVE_API_KEY';

  /// Default Brave search country (`''` means unset).
  String? get braveCountry {
    final value = _asString(_asMap(rawTools['web_search'])?['country']);
    return value == null || value.isEmpty ? null : value;
  }

  /// Default Brave search language (`''` means auto/unset).
  String? get braveLanguage {
    final value = _asString(_asMap(rawTools['web_search'])?['language']);
    return value == null || value.isEmpty ? null : value;
  }

  /// Maximum `web_search` results.
  int get maxSearchResults =>
      _asInt(_asMap(rawTools['web_search'])?['max_results']) ?? 5;

  /// Maximum URLs returned by `web_fetch`.
  int get maxFetchUrls =>
      _asInt(_asMap(rawTools['web_fetch'])?['max_urls']) ?? 3;

  /// Token budget of one `web_fetch` call.
  int get maxFetchTokens =>
      _asInt(_asMap(rawTools['web_fetch'])?['max_tokens']) ?? 8192;

  /// Token budget per URL of one `web_fetch` call.
  int get maxFetchTokensPerUrl =>
      _asInt(_asMap(rawTools['web_fetch'])?['max_tokens_per_url']) ?? 2048;

  /// Maximum extracted snippets of one `web_fetch` call.
  int get maxFetchSnippets =>
      _asInt(_asMap(rawTools['web_fetch'])?['max_snippets']) ?? 20;

  /// Whether `memory_write` requires confirmation.
  bool get memoryWriteConfirmation =>
      _asBool(_asMap(rawTools['memory_write'])?['confirmation']) ?? true;

  /// `tools.mcp.use_aiui`: whether MCP tools come from the AIUI server.
  ///
  /// It is the "use MCP from the AIUI server" flag toggled by the working-mode
  /// presets in Settings; the detailed MCP servers list is the local fallback.
  bool get useAiuiMcp => _asBool(_asMap(rawTools['mcp'])?['use_aiui']) ?? false;

  /// The `tools.mcp.servers[]` entries (empty on Web).
  List<McpServerSettings> get mcpServers {
    final servers = _asList(_asMap(rawTools['mcp'])?['servers']);
    final result = <McpServerSettings>[];
    for (final item in servers) {
      final map = _asMap(item);
      if (map == null) continue;
      final id = _asString(map['id']);
      final host = _asString(map['host']);
      if (id == null || id.isEmpty || host == null || host.isEmpty) continue;
      result.add(
        McpServerSettings(
          id: id,
          enabled: _asBool(map['enabled']) ?? true,
          approved: _asBool(map['approved']) ?? false,
          host: host,
          port: _asInt(map['port']) ?? 0,
          path: _asString(map['path']) ?? '/mcp',
          tls: _asBool(map['tls']) ?? false,
          timeoutMs: _asInt(map['timeout_ms']) ?? 20000,
          allowedTools: <String>[
            for (final tool in _asList(map['allowed_tools']))
              if (tool is String && tool.isNotEmpty) tool,
          ],
          tokenCredentialRef: _asStringOrNull(map['token_credential_ref']),
        ),
      );
    }
    return result;
  }

  /// The budget configured for tool [name], falling back to `defaults`.
  ToolBudgetSettings budgetFor(String name) {
    final budgets = _asMap(rawTools['budgets']);
    final perTool = _asMap(budgets?['per_tool']);
    final selected = _asMap(perTool?[name]) ?? _asMap(budgets?['defaults']);
    return _budgetFromMap(selected);
  }

  /// Credential references for the built-in secret names.
  ///
  /// A value different from the canonical name is an alias resolved by the
  /// credential-ref secret provider.
  Map<String, String> get credentialRefs => <String, String>{
    'DASHSCOPE_API_KEY': qwen.credentialRef,
    'AIUI_SERVER_API_TOKEN': serverApiTokenRef,
    if (bravePresent) 'BRAVE_API_KEY': braveCredentialRef,
  };
}

/// The aiui `AppConfig` schema.
final class AppConfigSchema {
  const AppConfigSchema._();

  /// The descriptor text for the platform policy and registered extensions.
  ///
  /// [includeBraveTools] is `true` on native and `false` on Web.
  /// [pluginIds] predeclares each registered plugin's `plugins.<id>` container
  /// so its descriptor fragments can mount under
  /// `plugins.<id>.settings`. [toolNames] adds `tools.<name>.enabled`
  /// declarations for every registered tool (built-in, MCP or plugin).
  ///
  /// Unknown object members are preserved as inert extensions: the descriptor
  /// declares `additional_children: { type: 'any' }` on every object node that
  /// does not declare its own extension shape. Known settings keep their type,
  /// range and cross-field validation, while an imported future field survives
  /// later loads and ordinary commits instead of invalidating the document
  /// (SPEC §10.4 "preservation of unsupported extensions").
  static String descriptorSource({
    required bool includeBraveTools,
    Iterable<String> pluginIds = const <String>[],
    Iterable<String> toolNames = const <String>[],
  }) => const JsonEncoder.withIndent('  ').convert(
    _descriptorMap(
      includeBraveTools: includeBraveTools,
      pluginIds: pluginIds,
      toolNames: toolNames,
    ),
  );

  /// The empty first-run document: containers only, never default values.
  ///
  /// A confirmed first run stores this structure so the revision-checked
  /// editor can address any declared branch, while every scalar default stays
  /// a descriptor default and remains distinguishable from a user override.
  /// Plugin and tool containers are included for the registered extensions.
  /// Static skeleton source for the first-run document.
  static String skeletonSource({
    required bool includeBraveTools,
    Iterable<String> pluginIds = const <String>[],
    Iterable<String> toolNames = const <String>[],
    String? initialTimezone,
  }) {
    final skeleton = _skeleton(
      _defaultsMap(includeBraveTools: includeBraveTools),
    );
    final map = skeleton is Map<String, Object?>
        ? skeleton
        : <String, Object?>{};
    // The graph branch is NOT seeded: the descriptor default is the bundled
    // graph, and seeding an empty-output copy on first run would replace the
    // bundled-asset fallback with a connectionless graph. A document without
    // `nodes` keeps using the asset; an authored branch is stored when edited.
    map.remove('nodes');
    if (initialTimezone != null && initialTimezone.isNotEmpty) {
      final application = _asMap(map['application']) ?? <String, Object?>{};
      application['timezone'] = initialTimezone;
      map['application'] = application;
    }
    final plugins = _asMap(map['plugins']);
    if (plugins != null) {
      for (final id in pluginIds) {
        plugins[id] = <String, Object?>{'settings': <String, Object?>{}};
      }
    }
    final tools = _asMap(map['tools']);
    if (tools != null) {
      for (final name in toolNames) {
        if (name.isEmpty) continue;
        tools.putIfAbsent(name, () => <String, Object?>{});
      }
    }
    return const JsonEncoder.withIndent('  ').convert(map);
  }

  /// The defaults for every branch, with Brave omitted when asked.
  static Map<String, Object?> defaults({required bool includeBraveTools}) =>
      _defaultsMap(includeBraveTools: includeBraveTools);

  /// Validates [root] semantically after descriptor validation.
  ///
  /// Returns every violation; an empty list means the cross-field and platform
  /// rules hold. Descriptor-level type/range checks are performed by
  /// `aiset_core.validateDocument`; this method adds rules a descriptor cannot
  /// express.
  static List<AppConfigIssue> validateMap(
    Object? root, {
    required bool includeBraveTools,
  }) {
    final issues = <AppConfigIssue>[];
    final map = _asMap(root);
    if (map == null) {
      return const <AppConfigIssue>[
        AppConfigIssue(
          path: '',
          code: 'invalid_root',
          message: 'The configuration root must be an object.',
        ),
      ];
    }
    final tools = _asMap(map['tools']) ?? <String, Object?>{};

    if (!includeBraveTools &&
        (tools.containsKey('web_search') || tools.containsKey('web_fetch'))) {
      issues.add(
        const AppConfigIssue(
          path: '/tools',
          code: 'platform_policy',
          message:
              'The Brave web tools are native-only; their settings are omitted '
              'on Web and must not be imported there.',
        ),
      );
    }

    final execution = _asMap(map['execution']);
    final mode = _asString(execution?['mode']);
    if (mode != null && mode != 'standalone') {
      issues.add(
        AppConfigIssue(
          path: '/execution/mode',
          code: 'unsupported_capability',
          message: 'Execution mode "$mode" is not implemented in Stage 1.',
        ),
      );
    }

    final activation = _asMap(map['activation']);
    final activationMode = _asString(activation?['mode']) ?? 'open_mic';
    if (activationMode != 'open_mic') {
      issues.add(
        AppConfigIssue(
          path: '/activation/mode',
          code: 'unsupported_capability',
          message:
              'Activation mode "$activationMode" is reserved and not '
              'implemented in Stage 1.',
        ),
      );
    }
    if (activationMode == 'wake_phrase') {
      final phrases = _asList(activation?['phrases']);
      if (phrases.isEmpty) {
        issues.add(
          const AppConfigIssue(
            path: '/activation/phrases',
            code: 'invalid_setting',
            message: 'The wake_phrase mode requires at least one phrase.',
          ),
        );
      }
      if (_asBool(activation?['continuous_listening']) == false) {
        issues.add(
          const AppConfigIssue(
            path: '/activation/continuous_listening',
            code: 'invalid_setting',
            message: 'The wake_phrase mode requires continuous listening.',
          ),
        );
      }
    }

    final bargeIn = _asMap(map['barge_in']);
    final trigger = _asString(bargeIn?['trigger']);
    if (trigger == 'wake_phrase') {
      issues.add(
        const AppConfigIssue(
          path: '/barge_in/trigger',
          code: 'unsupported_capability',
          message: 'wake_phrase barge-in is reserved and not implemented.',
        ),
      );
    }
    final audioEnabled = _asBool(_asMap(map['audio'])?['enabled']);
    if ((_asBool(bargeIn?['enabled']) ?? true) && audioEnabled == false) {
      issues.add(
        const AppConfigIssue(
          path: '/barge_in/enabled',
          code: 'invalid_setting',
          message: 'Barge-in cannot be enabled while audio is disabled.',
        ),
      );
    }

    final ui = _asMap(map['ui']);
    final layout = _asMap(ui?['layout']);
    final medium = _asInt(layout?['medium_min_width']);
    final expanded = _asInt(layout?['expanded_min_width']);
    final content = _asInt(layout?['content_max_width']);
    final conversation = _asInt(layout?['conversation_max_width']);
    if (medium != null && expanded != null && medium >= expanded) {
      issues.add(
        const AppConfigIssue(
          path: '/ui/layout',
          code: 'invalid_setting',
          message:
              'The medium breakpoint must be smaller than the expanded '
              'breakpoint.',
        ),
      );
    }
    if (content != null && conversation != null && conversation > content) {
      issues.add(
        const AppConfigIssue(
          path: '/ui/layout',
          code: 'invalid_setting',
          message: 'The conversation width cannot exceed the content width.',
        ),
      );
    }
    // The spacing scale must stay monotonic; a larger step can never be
    // smaller than the previous one (SPEC §16.4 "validation of ranges").
    final spacing = _asMap(ui?['spacing']);
    const spacingSteps = <String>[
      'none',
      'extra_small',
      'small',
      'medium',
      'large',
      'extra_large',
    ];
    num? previous;
    for (final step in spacingSteps) {
      final value = _asNum(spacing?[step]);
      if (value == null) continue;
      if (previous != null && value < previous) {
        issues.add(
          const AppConfigIssue(
            path: '/ui/spacing',
            code: 'invalid_setting',
            message: 'The spacing scale must be non-decreasing.',
          ),
        );
        break;
      }
      previous = value;
    }

    final qwen = _asMap(_asMap(map['providers'])?['qwen']);
    if (_asBool(qwen?['enabled']) == true) {
      if ((_asString(qwen?['credential_ref']) ?? '').trim().isEmpty) {
        issues.add(
          const AppConfigIssue(
            path: '/providers/qwen/credential_ref',
            code: 'invalid_setting',
            message: 'An enabled provider requires a credential reference.',
          ),
        );
      }
      // Both dialects embed the workspace in the host name
      // (`{workspaceId}.{region}.maas.aliyuncs.com`), so it is always required.
      if ((_asString(qwen?['workspace_id']) ?? '').trim().isEmpty) {
        issues.add(
          const AppConfigIssue(
            path: '/providers/qwen/workspace_id',
            code: 'invalid_setting',
            message: 'An enabled Qwen provider requires a workspace id.',
          ),
        );
      }
    }

    if (includeBraveTools) {
      for (final name in const <String>['web_search', 'web_fetch']) {
        final tool = _asMap(tools[name]);
        if (_asBool(tool?['enabled']) == true &&
            (_asString(tool?['credential_ref']) ?? '').trim().isEmpty) {
          issues.add(
            AppConfigIssue(
              path: '/tools/$name/credential_ref',
              code: 'invalid_setting',
              message: 'An enabled web tool requires a credential reference.',
            ),
          );
        }
      }
    }

    final mcp = _asMap(tools['mcp']);
    final servers = _asList(mcp?['servers']);
    final seenIds = <String>{};
    for (var index = 0; index < servers.length; index++) {
      final server = _asMap(servers[index]);
      if (server == null) continue;
      final id = _asString(server['id']);
      if (id != null && id.isNotEmpty && !seenIds.add(id)) {
        issues.add(
          AppConfigIssue(
            path: '/tools/mcp/servers/$index/id',
            code: 'invalid_setting',
            message: 'MCP server ids must be unique.',
          ),
        );
      }
      if ((_asBool(server['enabled']) ?? true) &&
          (_asString(server['host']) ?? '').trim().isEmpty) {
        issues.add(
          AppConfigIssue(
            path: '/tools/mcp/servers/$index/host',
            code: 'invalid_setting',
            message: 'An enabled MCP server requires a host.',
          ),
        );
      }
    }

    final diarization = _asMap(map['diarization']);
    final voices = _asList(diarization?['voices']);
    final seenSpeakerIds = <String>{};
    for (var index = 0; index < voices.length; index++) {
      final voice = _asMap(voices[index]);
      if (voice == null) continue;
      final speakerId = _asString(voice['speaker_id']);
      if (speakerId != null &&
          speakerId.isNotEmpty &&
          !seenSpeakerIds.add(speakerId)) {
        issues.add(
          AppConfigIssue(
            path: '/diarization/voices/$index/speaker_id',
            code: 'invalid_setting',
            message: 'Speaker voice ids must be unique.',
          ),
        );
      }
    }

    final budgets = _asMap(tools['budgets']);
    final perTool = _asMap(budgets?['per_tool']);
    if (perTool != null) {
      for (final entry in perTool.entries) {
        _validateBudget(
          issues,
          entry.value,
          '/tools/budgets/per_tool/${_escape(entry.key)}',
        );
      }
    }
    _validateBudget(issues, budgets?['defaults'], '/tools/budgets/defaults');

    final app = _asMap(map['application']);
    final maxImport = _asInt(app?['max_import_bytes']);
    if (maxImport != null && maxImport <= 0) {
      issues.add(
        const AppConfigIssue(
          path: '/application/max_import_bytes',
          code: 'invalid_setting',
          message: 'The import size limit must be positive.',
        ),
      );
    }

    return List<AppConfigIssue>.unmodifiable(issues);
  }

  static void _validateBudget(
    List<AppConfigIssue> issues,
    Object? value,
    String path,
  ) {
    final map = _asMap(value);
    if (map == null) return;
    final duration = _asInt(map['max_duration_ms']);
    final timeout = _asInt(map['timeout_ms']);
    final volume = _asInt(map['max_volume_bytes']);
    final result = _asInt(map['max_result_bytes']);
    if (duration != null &&
        duration > 0 &&
        timeout != null &&
        timeout > duration) {
      issues.add(
        AppConfigIssue(
          path: path,
          code: 'invalid_setting',
          message:
              'The per-call timeout cannot exceed the session duration budget.',
        ),
      );
    }
    if (volume != null && volume > 0 && result != null && result > volume) {
      issues.add(
        AppConfigIssue(
          path: path,
          code: 'invalid_setting',
          message:
              'The result size cap cannot exceed the session volume budget.',
        ),
      );
    }
  }
}

/// A migration step from one schema version to the next.
typedef AppConfigMigrationStep = String Function(String sourceText);

/// The Stage 1 migration hook.
///
/// The contract is: version gate → backup → migrate → validate/import. A
/// migration is refused when the source is newer than this build or when no
/// step reaches it. [migrate] calls [backup] exactly once before the first
/// step; a storage adapter that cannot provide a backup must not migrate
/// silently. Stage 1 ships version 1, so no step runs.
final class AppConfigMigrator {
  /// Creates a migrator.
  const AppConfigMigrator({
    this.currentVersion = appConfigSchemaVersion,
    this.steps = const <int, AppConfigMigrationStep>{},
  });

  /// The newest version this build understands.
  final int currentVersion;

  /// Step keyed by its source version; a step produces `fromVersion + 1`.
  final Map<int, AppConfigMigrationStep> steps;

  /// Migrates [sourceText] from [fromVersion] to [currentVersion].
  ///
  /// Throws [AppConfigMigrationException] when the version is unsupported or a
  /// step is missing. [backup] is awaited before the first step and is not
  /// called when no migration is needed.
  Future<String> migrate(
    String sourceText, {
    required int fromVersion,
    required Future<void> Function() backup,
  }) async {
    if (fromVersion > currentVersion) {
      throw AppConfigMigrationException(
        'unsupported_schema_version',
        'The configuration schema version $fromVersion is newer than this '
            'build ($currentVersion).',
      );
    }
    if (fromVersion == currentVersion) return sourceText;
    var text = sourceText;
    var version = fromVersion;
    await backup();
    while (version < currentVersion) {
      final step = steps[version];
      if (step == null) {
        throw AppConfigMigrationException(
          'migration_unavailable',
          'No migration step from schema version $version is available.',
        );
      }
      text = step(text);
      version++;
    }
    return text;
  }
}

/// A refusal from [AppConfigMigrator].
final class AppConfigMigrationException implements Exception {
  /// Creates a refusal with a stable [code].
  const AppConfigMigrationException(this.code, this.message);

  /// Stable refusal code.
  final String code;

  /// English explanation.
  final String message;

  @override
  String toString() => 'AppConfigMigrationException($code: $message)';
}

// -- descriptor construction -------------------------------------------------

Map<String, Object?> _descriptorMap({
  required bool includeBraveTools,
  Iterable<String> pluginIds = const <String>[],
  Iterable<String> toolNames = const <String>[],
}) {
  final tools = <String, Object?>{
    if (includeBraveTools) 'web_search': _braveSearchNode(),
    if (includeBraveTools) 'web_fetch': _braveFetchNode(),
    'memory_read': _object(<String, Object?>{
      'enabled': _boolNode(defaultValue: true, apply: 'restart'),
    }, title: 'Memory read'),
    'memory_write': _object(<String, Object?>{
      'enabled': _boolNode(defaultValue: true, apply: 'restart'),
      'confirmation': _boolNode(defaultValue: true, apply: 'live'),
    }, title: 'Memory write'),
    'mcp': _object(<String, Object?>{
      'servers': _arrayNode(_mcpServerNode(), title: 'MCP servers'),
      'use_aiui': _boolNode(
        defaultValue: false,
        apply: 'restart',
        title: 'Use MCP from the AIUI server',
        description:
            'Whether MCP tools are taken from the AIUI server instead of the '
            'locally configured servers. The working-mode presets set this flag.',
      ),
      'tool_overrides':
          _object(<String, Object?>{}, title: 'MCP tool overrides')
            ..addAll(<String, Object?>{
              'key_pattern': '^[A-Za-z0-9_.:-]+\$',
              'additional_children': _object(<String, Object?>{
                'enabled': _boolNode(defaultValue: true, apply: 'restart'),
              }),
            }),
    }, title: 'MCP'),
    'budgets': _object(<String, Object?>{
      'defaults': _budgetNode(),
      'per_tool': _object(<String, Object?>{}, title: 'Per-tool budgets')
        ..addAll(<String, Object?>{
          'key_pattern': '^[A-Za-z0-9_.:-]+\$',
          'additional_children': _budgetNode(),
        }),
    }, title: 'Tool budgets'),
  };
  // Every registered tool carries an explicit enable declaration
  // (`tools.<name>.enabled`, SPEC §7.7). Built-in names are already declared;
  // plugin and MCP names are added here so the settings tree exposes them.
  for (final name in toolNames) {
    if (name.isEmpty ||
        tools.containsKey(name) ||
        name == 'mcp' ||
        name == 'budgets') {
      continue;
    }
    tools[name] = _object(<String, Object?>{
      'enabled': _boolNode(defaultValue: true, apply: 'restart'),
    }, title: name);
  }

  final pluginChildren = <String, Object?>{
    for (final id in pluginIds) id: _pluginNode(),
  };

  final root = <String, Object?>{
    'descriptor_version': '1.0',
    'project': 'aiui',
    'config_version': '$appConfigSchemaVersion',
    'root': _object(<String, Object?>{
      'schema_version': _intNode(
        defaultValue: appConfigSchemaVersion,
        minimum: 1,
        maximum: appConfigSchemaVersion,
        apply: 'restart',
        title: 'Schema version',
        description: 'Version of this configuration document.',
      ),
      // Client metadata for the server store/restore copy. They ride along in
      // the exported config file and are not part of the server graph document.
      'revision': _intNode(
        defaultValue: 0,
        minimum: 0,
        apply: 'restart',
        title: 'Config revision',
        description:
            'Monotonic revision incremented when the configuration is stored '
            'on the server.',
      ),
      'timestamp': _intNode(
        defaultValue: 0,
        minimum: 0,
        apply: 'restart',
        title: 'Config timestamp',
        description:
            'Epoch milliseconds when the configuration was last stored on the '
            'server.',
      ),
      'application': _object(
        <String, Object?>{
          'language': _stringNode(
            defaultValue: 'en',
            minLength: 2,
            maxLength: 35,
            apply: 'restart',
            title: 'Interface language',
          ),
          'max_import_bytes': _intNode(
            defaultValue: 1048576,
            minimum: 1024,
            maximum: 16777216,
            apply: 'live',
            title: 'Maximum import size (bytes)',
          ),
          'timezone': _stringNode(
            defaultValue: '',
            maxLength: 100,
            apply: 'restart',
            title: 'Timezone',
            description:
                'IANA time zone name or UTC offset, for example '
                'Europe/Moscow or +02:00.',
          ),
          'location': _stringNode(
            defaultValue: '',
            maxLength: 200,
            apply: 'restart',
            title: 'Location',
          ),
          'name': _stringNode(
            defaultValue: 'Aiui',
            minLength: 1,
            maxLength: 100,
            apply: 'live',
            title: 'Display name',
          ),
        },
        title: 'Application',
        apply: 'restart',
      ),
      'execution': _object(
        <String, Object?>{
          'mode': _stringNode(
            defaultValue: 'standalone',
            enumValues: const <String>['standalone', 'aiui_client', 'hybrid'],
            apply: 'restart',
            title: 'Execution mode',
            description:
                'Stage 1 supports standalone only; the other values are '
                'reserved and rejected as unsupported.',
          ),
          'request_timeout_ms': _intNode(
            defaultValue: 120000,
            minimum: 1000,
            maximum: 600000,
            apply: 'restart',
            title: 'Request timeout (ms)',
          ),
          'max_concurrent_requests': _intNode(
            defaultValue: 1,
            minimum: 1,
            maximum: 16,
            apply: 'restart',
            title: 'Concurrent requests',
          ),
        },
        title: 'Execution',
        apply: 'restart',
      ),
      'providers': _object(
        <String, Object?>{
          // The environment values are supplied as `${AIUI_QWEN_*}` placeholders
          // by a low-precedence mount layer (see `AppConfigRuntime`), not as
          // descriptor defaults: aiset checks a default against the node
          // constraints before substitution, so a placeholder default cannot
          // satisfy `enum`/`max_length`, and a bool default cannot be a string.
          // After substitution the resolved value is validated normally, and a
          // value stored in the document still wins (SPEC §10.1).
          'qwen': _object(<String, Object?>{
            'enabled': _boolNode(
              defaultValue: false,
              envConvert: true,
              apply: 'restart',
            ),
            'credential_ref': _stringNode(
              defaultValue: 'DASHSCOPE_API_KEY',
              minLength: 1,
              maxLength: 128,
              apply: 'restart',
              title: 'DashScope credential reference',
              description:
                  'Name of the secret entry; the key value is never stored '
                  'in this document.',
            ),
            'workspace_id': _stringNode(
              defaultValue: '',
              maxLength: 128,
              envAllowed: true,
              apply: 'restart',
              title: 'Workspace id',
              description:
                  'DashScope workspace id. Required by both documented models: '
                  'it is the first label of '
                  '{workspace_id}.{region}.maas.aliyuncs.com.',
            ),
            'region': _stringNode(
              defaultValue: 'ap-southeast-1',
              enumValues: const <String>['ap-southeast-1', 'cn-beijing'],
              envAllowed: true,
              apply: 'restart',
              title: 'Region',
            ),
            'model': _stringNode(
              defaultValue: qwenDefaultModel,
              envAllowed: true,
              apply: 'restart',
              title: 'Realtime model',
              description:
                  'Frontend model id. Known models: '
                  'qwen3.8-omni-flash-realtime (Qwen-Omni-Realtime), '
                  'qwen-audio-4.0-realtime-preview (Qwen-Audio-Live). Other '
                  'ids are accepted but unverified.',
            ),
            // Optional explicit provider base (bare host or wss:// URL). Empty
            // uses the shared dialect host
            // (`{workspace_id}.{region}.maas.aliyuncs.com`). Later passed to the
            // aiui-services proxy as `aiui_base`.
            'base_url': _stringNode(
              defaultValue: '',
              maxLength: 253,
              pattern:
                  r'^$|^(?:(?:wss|https)://)?[A-Za-z0-9][A-Za-z0-9.-]*'
                  r'(?::[0-9]{1,5})?(?:[/?#][^\s]*)?$',
              envAllowed: true,
              apply: 'restart',
              title: 'Base URL',
              description:
                  'Optional WebSocket base (bare host or wss URL). It replaces '
                  'the workspace/region host; the dialect path is unchanged.',
            ),
            'voice': _stringNode(
              nullable: true,
              maxLength: 64,
              envAllowed: true,
              apply: 'restart',
              title: 'Voice',
            ),
            'conversation_termination_delay': _intNode(
              defaultValue: 10,
              minimum: 0,
              apply: 'restart',
              title: 'Call hang-up delay (s)',
              description:
                  'Seconds to wait after end_call for the model to speak its '
                  'farewell before the call disconnects on its own.',
            ),
          }, title: 'Qwen Audio Live'),
        },
        title: 'Providers',
        apply: 'restart',
      ),
      // spec_graph §7: the graph is a keyed map of node settings. A node object
      // carries the common fields and accepts type-specific extras (provider,
      // model, recording, …) as free-form additional children; the graph loader
      // ignores those extras and reads only type/enabled/tags/outputs.
      'nodes': _nodesNode(),
      'server': _object(
        <String, Object?>{
          'endpoint': _stringNode(
            defaultValue: 'https://aiui.services',
            minLength: 0,
            apply: 'restart',
            title: 'Server endpoint',
            description:
                'Origin (scheme://host[:port]) of the aiui.services server. '
                'The default is https://aiui.services; leave empty to use the '
                'origin the app was loaded from.',
          ),
          'low_balance_threshold_micro': _intNode(
            minimum: 0,
            apply: 'live',
            title: 'Low balance threshold (micro-points)',
            description:
                'Client override for the low-balance header tag. Leave unset '
                'to use the threshold published by the server in /info.',
          ),
        },
        title: 'Server',
        apply: 'restart',
      ),
      'ui': _object(
        <String, Object?>{
          'theme_mode': _stringNode(
            defaultValue: 'system',
            enumValues: const <String>['system', 'light', 'dark'],
            apply: 'live',
            title: 'Theme mode',
          ),
          'theme_preset': _stringNode(
            defaultValue: 'default',
            minLength: 1,
            maxLength: 64,
            apply: 'live',
            title: 'Theme preset',
            // The valid ids are discovered from the registry (built-in
            // presets plus plugin contributions) and offered by the Appearance
            // panel; a static enum would reject plugin presets.
            description:
                'Built-in and registered plugin preset id; choose one in the '
                'Appearance panel.',
          ),
          'density': _stringNode(
            defaultValue: 'standard',
            enumValues: const <String>['comfortable', 'standard', 'compact'],
            apply: 'live',
            title: 'Density',
          ),
          'settings_mode': _stringNode(
            defaultValue: 'basic',
            enumValues: const <String>['basic', 'advanced', 'full'],
            apply: 'live',
            title: 'Settings mode',
          ),
          'spacing': _object(
            <String, Object?>{
              'none': _numberNode(
                defaultValue: 0,
                minimum: 0,
                maximum: 96,
                apply: 'live',
                title: 'No spacing',
              ),
              'extra_small': _numberNode(
                defaultValue: 4,
                minimum: 0,
                maximum: 96,
                apply: 'live',
                title: 'Extra small spacing',
              ),
              'small': _numberNode(
                defaultValue: 8,
                minimum: 0,
                maximum: 96,
                apply: 'live',
                title: 'Small spacing',
              ),
              'medium': _numberNode(
                defaultValue: 16,
                minimum: 0,
                maximum: 96,
                apply: 'live',
                title: 'Medium spacing',
              ),
              'large': _numberNode(
                defaultValue: 24,
                minimum: 0,
                maximum: 96,
                apply: 'live',
                title: 'Large spacing',
              ),
              'extra_large': _numberNode(
                defaultValue: 32,
                minimum: 0,
                maximum: 96,
                apply: 'live',
                title: 'Extra large spacing',
              ),
              'panel_gap': _numberNode(
                defaultValue: 8,
                minimum: 0,
                maximum: 96,
                apply: 'live',
                title: 'Panel gap',
              ),
            },
            title: 'Spacing',
            apply: 'live',
          ),
          'palettes': _object(
            <String, Object?>{
              'light': _paletteNode(title: 'Light palette'),
              'dark': _paletteNode(title: 'Dark palette'),
            },
            title: 'Palettes',
            apply: 'live',
          ),
          'geometry': _object(
            <String, Object?>{
              'radius_small': _numberNode(
                defaultValue: 6,
                minimum: 0,
                maximum: 64,
                apply: 'live',
                title: 'Small corner radius',
              ),
              'radius_medium': _numberNode(
                defaultValue: 12,
                minimum: 0,
                maximum: 64,
                apply: 'live',
                title: 'Medium corner radius',
              ),
              'radius_large': _numberNode(
                defaultValue: 20,
                minimum: 0,
                maximum: 64,
                apply: 'live',
                title: 'Large corner radius',
              ),
              'border_width': _numberNode(
                defaultValue: 1,
                minimum: 0,
                maximum: 8,
                apply: 'live',
                title: 'Border width',
              ),
            },
            title: 'Geometry',
            apply: 'live',
          ),
          'typography': _object(<String, Object?>{
            'base_font_size': _numberNode(
              defaultValue: 16,
              minimum: 10,
              maximum: 32,
              apply: 'live',
              title: 'Base font size',
            ),
            'text_scale': _numberNode(
              defaultValue: 1,
              minimum: 0.5,
              maximum: 3,
              apply: 'live',
              title: 'Text scale',
            ),
            'line_height': _numberNode(
              defaultValue: 1.45,
              minimum: 1,
              maximum: 2.5,
              apply: 'live',
              title: 'Line height',
            ),
            'respect_system_text_scaling': _boolNode(
              defaultValue: true,
              apply: 'live',
            ),
          }, title: 'Typography'),
          'layout': _object(<String, Object?>{
            'medium_min_width': _intNode(
              defaultValue: 720,
              minimum: 320,
              maximum: 4096,
              apply: 'live',
              title: 'Medium layout minimum width',
            ),
            'expanded_min_width': _intNode(
              defaultValue: 1200,
              minimum: 480,
              maximum: 8192,
              apply: 'live',
              title: 'Expanded layout minimum width',
            ),
            'max_width_px': _intNode(
              defaultValue: 600,
              minimum: 320,
              maximum: 8192,
              apply: 'live',
              title: 'Working-area pixel threshold',
              description:
                  'Pixel threshold for the central working area. Below this '
                  'viewport width the content always uses the full width; at '
                  'or above it the width is max(threshold, viewport × share).',
            ),
            'width_percent': _intNode(
              defaultValue: 100,
              minimum: 1,
              maximum: 100,
              apply: 'live',
              title: 'Working-area width share (%)',
              description:
                  'Share of the viewport width used by the central working '
                  'area once the viewport reaches the pixel threshold, from 1 '
                  'to 100. A value of 100 always uses the full viewport width.',
            ),
            'content_max_width': _intNode(
              defaultValue: 1440,
              minimum: 320,
              maximum: 8192,
              apply: 'live',
              title: 'Content maximum width',
            ),
            'conversation_max_width': _intNode(
              defaultValue: 800,
              minimum: 240,
              maximum: 4096,
              apply: 'live',
              title: 'Conversation maximum width',
            ),
            'secondary_panel_width': _intNode(
              defaultValue: 320,
              minimum: 160,
              maximum: 2048,
              apply: 'live',
              title: 'Secondary panel width',
            ),
          }, title: 'Layout'),
          // Panel order and visibility (spec_panel_view.md §7). Ids are stable
          // panel ids; unknown ids are dropped and new panels are appended by
          // the panel host. Both are ordinary live settings.
          'panels': _object(
            <String, Object?>{
              'order': _arrayNode(
                _stringNode(minLength: 1, maxLength: 128),
                title: 'Panel order',
              ),
              'hidden': _arrayNode(
                _stringNode(minLength: 1, maxLength: 128),
                title: 'Hidden panels',
              ),
              'seen': _arrayNode(
                _stringNode(minLength: 1, maxLength: 128),
                title: 'Seen panels',
              ),
              'top_height': _numberNode(
                minimum: 0,
                maximum: 2000,
                apply: 'live',
                title: 'Top panel height',
              ),
              'bottom_height': _numberNode(
                minimum: 0,
                maximum: 2000,
                apply: 'live',
                title: 'Bottom panel height',
              ),
            },
            title: 'Panels',
            apply: 'live',
          ),
          'motion': _object(<String, Object?>{
            'enabled': _boolNode(defaultValue: true, apply: 'live'),
            'respect_system_reduced_motion': _boolNode(
              defaultValue: true,
              apply: 'live',
            ),
            'duration_scale': _numberNode(
              defaultValue: 1,
              minimum: 0,
              maximum: 3,
              apply: 'live',
              title: 'Duration scale',
            ),
          }, title: 'Motion'),
          'conversation': _object(<String, Object?>{
            'show_timestamps': _boolNode(defaultValue: false, apply: 'live'),
            'show_speaker_labels': _boolNode(defaultValue: true, apply: 'live'),
            'show_audio_descriptions': _boolNode(
              defaultValue: true,
              apply: 'live',
            ),
            'show_technical_details': _boolNode(
              defaultValue: false,
              apply: 'live',
            ),
          }, title: 'Conversation'),
          'localization': _object(<String, Object?>{
            'mode': _stringNode(
              defaultValue: 'system',
              enumValues: const <String>['system', 'manual'],
              apply: 'live',
              title: 'Localization mode',
            ),
            'selected_locale': _stringNode(
              nullable: true,
              maxLength: 35,
              apply: 'live',
              title: 'Selected locale',
            ),
            'fallback_locale': _stringNode(
              defaultValue: 'en',
              minLength: 2,
              maxLength: 35,
              apply: 'live',
              title: 'Fallback locale',
            ),
            'follow_system_changes': _boolNode(
              defaultValue: true,
              apply: 'live',
            ),
          }, title: 'Localization'),
        },
        title: 'Interface',
        apply: 'live',
      ),
      'audio': _object(
        <String, Object?>{
          'enabled': _boolNode(defaultValue: true, apply: 'restart'),
          // Selected device ids persist separately from the legacy
          // `capture.device` / `playback.device` names so they can be written
          // by the Sound settings surface. Empty means "use the platform
          // default".
          'capture_device_id': _stringNode(
            defaultValue: '',
            maxLength: 256,
            apply: 'restart',
            title: 'Capture device id',
            description:
                'Platform id of the recording device. Empty uses the default.',
          ),
          'playback_device_id': _stringNode(
            defaultValue: '',
            maxLength: 256,
            apply: 'restart',
            title: 'Playback device id',
            description:
                'Platform id of the playback device. Empty uses the default.',
          ),
          'capture': _object(<String, Object?>{
            'device': _stringNode(
              nullable: true,
              maxLength: 256,
              apply: 'restart',
              title: 'Capture device',
            ),
            'sample_rate': _intNode(
              defaultValue: 16000,
              enumValues: const <int>[16000, 24000, 48000],
              apply: 'restart',
              title: 'Capture sample rate',
            ),
            'channels': _intNode(
              defaultValue: 1,
              enumValues: const <int>[1, 2],
              apply: 'restart',
              title: 'Capture channels',
            ),
            'frame_ms': _intNode(
              defaultValue: 20,
              enumValues: const <int>[10, 20, 40, 60],
              apply: 'restart',
              title: 'Capture frame duration (ms)',
            ),
            'echo_cancellation': _boolNode(
              defaultValue: true,
              apply: 'restart',
            ),
            'noise_suppression': _boolNode(
              defaultValue: false,
              apply: 'restart',
            ),
            'auto_gain_control': _boolNode(
              defaultValue: false,
              apply: 'restart',
            ),
          }, title: 'Capture'),
          'playback': _object(<String, Object?>{
            'device': _stringNode(
              nullable: true,
              maxLength: 256,
              apply: 'restart',
              title: 'Playback device',
            ),
            'sample_rate': _intNode(
              defaultValue: 24000,
              enumValues: const <int>[16000, 24000, 48000],
              apply: 'restart',
              title: 'Playback sample rate',
            ),
            'volume': _numberNode(
              defaultValue: 1,
              minimum: 0,
              maximum: 1,
              apply: 'live',
              title: 'Playback volume',
            ),
          }, title: 'Playback'),
          'vad': _object(<String, Object?>{
            'mode': _stringNode(
              defaultValue: 'energy',
              enumValues: const <String>['energy'],
              apply: 'restart',
              title: 'VAD mode',
            ),
            'threshold': _numberNode(
              defaultValue: 0.02,
              minimum: 0,
              maximum: 1,
              apply: 'restart',
              title: 'VAD threshold',
            ),
            'min_speech_ms': _intNode(
              defaultValue: 200,
              minimum: 20,
              maximum: 5000,
              apply: 'restart',
              title: 'Minimum speech duration (ms)',
            ),
            'silence_ms': _intNode(
              defaultValue: 600,
              minimum: 50,
              maximum: 10000,
              apply: 'restart',
              title: 'Silence duration (ms)',
            ),
          }, title: 'Voice activity detection'),
        },
        title: 'Audio',
        apply: 'restart',
      ),
      'barge_in': _object(
        <String, Object?>{
          'enabled': _boolNode(defaultValue: true, apply: 'live'),
          'mode': _stringNode(
            defaultValue: 'full_duplex',
            enumValues: const <String>['full_duplex', 'half_duplex'],
            apply: 'restart',
            title: 'Barge-in mode',
          ),
          'trigger': _stringNode(
            defaultValue: 'any_speech',
            enumValues: const <String>['any_speech', 'wake_phrase'],
            apply: 'restart',
            title: 'Barge-in trigger',
          ),
          'min_speech_ms': _intNode(
            defaultValue: 200,
            minimum: 20,
            maximum: 5000,
            apply: 'restart',
            title: 'Minimum barge-in speech (ms)',
          ),
          'cancel_generation': _boolNode(defaultValue: true, apply: 'live'),
        },
        title: 'Barge-in',
        apply: 'live',
      ),
      'diarization': _object(
        <String, Object?>{
          'enabled': _boolNode(
            defaultValue: false,
            apply: 'live',
            title: 'Local speaker recognition',
            description:
                'Enable speaker recognition in the client graph. Independent '
                'of the server voice_recognition toggle.',
          ),
          'threshold': _numberNode(
            defaultValue: 0.65,
            minimum: 0,
            maximum: 1,
            apply: 'live',
            title: 'Match threshold',
            description:
                'Cosine similarity a voice must reach to count as a match.',
          ),
          'min_audio_seconds': _numberNode(
            defaultValue: 2.5,
            minimum: 0,
            apply: 'live',
            title: 'Minimum audio (s)',
            description: 'Minimum speech audio before a recognition decision.',
          ),
          'max_audio_seconds': _numberNode(
            defaultValue: 10,
            minimum: 0,
            apply: 'live',
            title: 'Maximum audio (s)',
            description:
                'Maximum speech audio buffered before forcing a fallback '
                'decision.',
          ),
          'voices': _arrayNode(
            _object(
              <String, Object?>{
                'speaker_id': _stringNode(
                  minLength: 1,
                  maxLength: 128,
                  apply: 'live',
                  title: 'Speaker id',
                  description:
                      'Stable voice identity shared by the server asset and '
                      'local copy.',
                ),
                'name': _stringNode(
                  minLength: 1,
                  maxLength: 100,
                  apply: 'live',
                  title: 'Voice name',
                ),
                'storage': _stringNode(
                  defaultValue: 'both',
                  enumValues: const <String>['server', 'local', 'both'],
                  apply: 'live',
                  title: 'Storage',
                  description: 'Where the voice samples are stored.',
                ),
                'embeddings': _arrayNode(
                  _stringNode(
                    minLength: 1,
                    maxLength: 8192,
                    apply: 'live',
                    title: 'Embedding (base64)',
                  ),
                  title: 'Local embeddings',
                ),
              },
              title: 'Speaker voice',
              apply: 'live',
            ),
            title: 'Voices',
          ),
        },
        title: 'Speaker recognition',
        apply: 'live',
      ),
      'activation': _object(
        <String, Object?>{
          'mode': _stringNode(
            defaultValue: 'open_mic',
            enumValues: const <String>[
              'open_mic',
              'wake_phrase',
              'push_to_talk',
            ],
            apply: 'restart',
            title: 'Activation mode',
            description:
                'Stage 1 implements open microphone only; wake phrase and '
                'push-to-talk are reserved.',
          ),
          'phrases': _arrayNode(
            _stringNode(maxLength: 200),
            title: 'Wake phrases',
          ),
          'pre_roll_ms': _intNode(
            defaultValue: 0,
            minimum: 0,
            maximum: 5000,
            apply: 'restart',
            title: 'Pre-roll (ms)',
          ),
          'cooldown_ms': _intNode(
            defaultValue: 0,
            minimum: 0,
            maximum: 10000,
            apply: 'restart',
            title: 'Cooldown (ms)',
          ),
          'first_command_timeout_ms': _intNode(
            defaultValue: 0,
            minimum: 0,
            maximum: 60000,
            apply: 'restart',
            title: 'First command timeout (ms)',
          ),
          'follow_up_window_ms': _intNode(
            defaultValue: 0,
            minimum: 0,
            maximum: 60000,
            apply: 'restart',
            title: 'Follow-up window (ms)',
          ),
          'cloud_audio_while_armed': _boolNode(
            defaultValue: false,
            apply: 'restart',
          ),
          'remove_trigger_from_transcript': _boolNode(
            defaultValue: false,
            apply: 'restart',
          ),
          'continuous_listening': _boolNode(
            defaultValue: true,
            apply: 'restart',
          ),
        },
        title: 'Activation (reserved)',
        apply: 'restart',
      ),
      'codices': _object(
        <String, Object?>{
          'default_id': _stringNode(
            defaultValue: 'default',
            minLength: 1,
            maxLength: 64,
            apply: 'restart',
            title: 'Default codex',
          ),
          'definitions': _arrayNode(
            _object(<String, Object?>{
              'id': _stringNode(minLength: 1, maxLength: 64),
              'description': _stringNode(maxLength: 200),
              // Legacy display name; the editor migrates it to `description`.
              'title': _stringNode(maxLength: 200),
              'instructions': _stringNode(maxLength: 100000),
              'enabled': _boolNode(defaultValue: true),
            }),
            title: 'Codex definitions',
          ),
        },
        title: 'Codices',
        apply: 'restart',
      ),
      'dialogue': _object(
        <String, Object?>{
          'max_output_tokens': _intNode(
            defaultValue: 4096,
            minimum: 64,
            maximum: 32768,
            apply: 'restart',
            title: 'Maximum output tokens',
          ),
          'temperature': _numberNode(
            defaultValue: 0.7,
            minimum: 0,
            maximum: 2,
            apply: 'restart',
            title: 'Temperature',
          ),
          'history_limit': _intNode(
            defaultValue: 50,
            minimum: 0,
            maximum: 1000,
            apply: 'restart',
            title: 'History limit',
          ),
        },
        title: 'Dialogue',
        apply: 'restart',
      ),
      'speech_output': _object(
        <String, Object?>{
          'enabled': _boolNode(defaultValue: true, apply: 'restart'),
          'voice': _stringNode(
            nullable: true,
            maxLength: 64,
            apply: 'restart',
            title: 'Voice',
          ),
          'speed': _numberNode(
            defaultValue: 1,
            minimum: 0.5,
            maximum: 2,
            apply: 'restart',
            title: 'Speed',
          ),
          'format': _stringNode(
            defaultValue: 'pcm_s16le',
            enumValues: const <String>['pcm_s16le', 'pcm_f32le'],
            apply: 'restart',
            title: 'Output format',
          ),
        },
        title: 'Speech output',
        apply: 'restart',
      ),
      'tools': _object(tools, title: 'Tools', apply: 'restart'),
      'policies': _object(
        <String, Object?>{
          'confirm_side_effects': _boolNode(defaultValue: true, apply: 'live'),
          'record_raw_audio': _boolNode(defaultValue: false, apply: 'restart'),
          'export_secrets': _boolNode(defaultValue: false, apply: 'live'),
        },
        title: 'Policies',
        apply: 'live',
      ),
      'diagnostics': _object(
        <String, Object?>{
          'enabled': _boolNode(defaultValue: false, apply: 'live'),
          'level': _stringNode(
            defaultValue: 'warning',
            enumValues: const <String>['error', 'warning', 'info', 'debug'],
            apply: 'live',
            title: 'Diagnostic level',
          ),
          'log_audio': _boolNode(defaultValue: false, apply: 'restart'),
          // No descriptor default: an unset value lets the legacy
          // `debug.model_events_log` location still apply after the move.
          'model_events_log': _boolNode(
            apply: 'live',
            title: 'Show model events',
            description:
                'Show a live, capped log of every inbound model event (type '
                'and compact payload) in the voice panel, in debug and release '
                'builds. Audio bodies are replaced by length markers and never '
                'shown; secrets are redacted. Off by default.',
          ),
        },
        title: 'Diagnostics',
        apply: 'live',
      ),
      'sync': _object(
        <String, Object?>{
          'check_interval_ms': _intNode(
            defaultValue: 3600000,
            minimum: 0,
            apply: 'live',
            title: 'Background sync check interval (ms)',
            description:
                'How often the background re-sync checks the server while no '
                'sync is running. 0 disables the periodic check; opening a '
                'server-facing screen still checks immediately.',
          ),
        },
        title: 'Sync',
        apply: 'live',
      ),
      'plugins':
          _object(
            Map<String, Object?>.of(pluginChildren),
            title: 'Plugins',
            apply: 'restart',
          )..addAll(<String, Object?>{
            'key_pattern': '^[a-z][a-z0-9_]*\$',
            'additional_children': _pluginNode(),
          }),
      // The configuration sent to the account server: `revision`/`saved_at`
      // are client metadata, every other member (nodes, codices, selection,
      // future keys) is the server config content preserved verbatim.
      'server_config': _serverConfigNode(),
      // DEBUG-only local server target (SPEC_.md debug-CORS amendment). An empty
      // value keeps the same-origin Web behavior; release builds never read it.
      'debug': _object(
        <String, Object?>{
          'server_base_url': _stringNode(
            defaultValue: '',
            maxLength: 512,
            pattern:
                r'^$|^https?://[A-Za-z0-9](?:[A-Za-z0-9.-]*[A-Za-z0-9])?'
                r'(?::[0-9]{1,5})?$',
            apply: 'restart',
            title: 'Debug server base URL',
            description:
                'DEBUG builds only: origin of a local server on a different port '
                '(for example http://localhost:8081). Empty keeps the same '
                'origin. Ignored in release builds.',
          ),
          'server_api_token_ref': _stringNode(
            defaultValue: 'AIUI_SERVER_API_TOKEN',
            minLength: 1,
            maxLength: 128,
            apply: 'restart',
            title: 'Server API token reference',
            description:
                'Name of the secret entry holding the stable per-account aiui '
                'server API token used by the Web provider proxy; the token '
                'value is never stored in this document.',
          ),
        },
        title: 'Debug (debug builds only)',
        apply: 'restart',
      ),
      // Raw debug secrets (SPEC_.md debug-secrets amendment). The section is a
      // secret subtree: export always omits it, and a release import removes it.
      'debug_secrets': _debugSecretsNode(),
    }, title: 'aiui settings'),
  };
  return _preserveExtensions(root);
}

/// The `debug_secrets` node: a name → raw value map for local debugging only.
Map<String, Object?> _debugSecretsNode() => <String, Object?>{
  'type': 'object',
  'apply': 'restart',
  'title': 'Debug secrets',
  'description':
      'DEBUG builds only. Raw API key values injected by '
      'tool/inject_debug_secrets.py; never exported and ignored in release.',
  'secret': true,
  'key_pattern': '^[A-Za-z_][A-Za-z0-9_]*\$',
  'additional_children': _stringNode(maxLength: 4096),
};

/// The `plugins.<id>` node shared by predeclared ids and future plugins.
Map<String, Object?> _pluginNode() => _object(<String, Object?>{
  'enabled': _boolNode(defaultValue: true, apply: 'restart'),
  'settings': _object(<String, Object?>{}, title: 'Plugin settings')
    ..addAll(<String, Object?>{
      'key_pattern': '^[A-Za-z_][A-Za-z0-9_.-]*\$',
      'additional_children': <String, Object?>{'type': 'any'},
    }),
});

/// Adds an inert-extension hole to every object node that does not declare
/// its own additional-children shape.
///
/// Kept extensions are data, never executed: known fields still receive their
/// declared type, range and cross-field checks, while an unknown member is
/// preserved and re-exported (SPEC §10.4). This is what lets an import with
/// `ImportUnknownNodes.keep` stay loadable and editable afterwards.
Map<String, Object?> _preserveExtensions(Object? node) {
  if (node is! Map<String, Object?>) {
    return node is Map
        ? <String, Object?>{
            for (final entry in node.entries) '${entry.key}': entry.value,
          }
        : <String, Object?>{};
  }
  final copy = <String, Object?>{...node};
  if (copy['type'] == 'object' && !copy.containsKey('additional_children')) {
    copy['additional_children'] = <String, Object?>{'type': 'any'};
  }
  if (copy['root'] is Map) {
    copy['root'] = _preserveExtensions(copy['root']);
  }
  final children = copy['children'];
  if (copy['type'] == 'object' && children is Map) {
    copy['children'] = <String, Object?>{
      for (final entry in children.entries)
        '${entry.key}': _preserveExtensions(entry.value),
    };
  } else if (copy['type'] == 'array' && children is Map) {
    // An array's `children` is the single item node.
    copy['children'] = _preserveExtensions(children);
  } else if (children is List) {
    copy['children'] = <Object?>[
      for (final item in children) _preserveExtensions(item),
    ];
  }
  if (copy['additional_children'] is Map &&
      copy['additional_children'] is! Map<String, Object?>) {
    copy['additional_children'] = <String, Object?>{
      for (final entry in (copy['additional_children']! as Map).entries)
        '${entry.key}': entry.value,
    };
  }
  final options = copy['children_options'];
  if (options is List) {
    copy['children_options'] = <Object?>[
      for (final item in options) _preserveExtensions(item),
    ];
  }
  return copy;
}

Map<String, Object?> _braveSearchNode() => _object(
  <String, Object?>{
    'enabled': _boolNode(defaultValue: true, apply: 'restart'),
    'credential_ref': _stringNode(
      defaultValue: 'BRAVE_API_KEY',
      minLength: 1,
      maxLength: 128,
      apply: 'restart',
      title: 'Brave credential reference',
    ),
    'country': _stringNode(
      defaultValue: '',
      maxLength: 8,
      envAllowed: true,
      apply: 'live',
      title: 'Search country',
    ),
    'language': _stringNode(
      // Empty means "let Brave choose". The environment placeholder supplies
      // `AIUI_BRAVE_LANGUAGE` when it is set; an unset variable stays empty.
      defaultValue: '',
      maxLength: 16,
      envAllowed: true,
      apply: 'live',
      title: 'Search language',
    ),
    'max_results': _intNode(
      defaultValue: 5,
      minimum: 1,
      maximum: 20,
      apply: 'live',
      title: 'Maximum search results',
    ),
  },
  title: 'Web search (native only)',
  apply: 'restart',
);

Map<String, Object?> _braveFetchNode() => _object(
  <String, Object?>{
    'enabled': _boolNode(defaultValue: true, apply: 'restart'),
    'credential_ref': _stringNode(
      defaultValue: 'BRAVE_API_KEY',
      minLength: 1,
      maxLength: 128,
      apply: 'restart',
      title: 'Brave credential reference',
    ),
    'max_urls': _intNode(
      defaultValue: 3,
      minimum: 1,
      maximum: 50,
      apply: 'live',
      title: 'Maximum URLs per fetch',
    ),
    'max_tokens': _intNode(
      defaultValue: 8192,
      minimum: 1024,
      maximum: 32768,
      apply: 'live',
      title: 'Token budget per fetch',
    ),
    'max_tokens_per_url': _intNode(
      defaultValue: 2048,
      minimum: 512,
      maximum: 8192,
      apply: 'live',
      title: 'Token budget per URL',
    ),
    'max_snippets': _intNode(
      defaultValue: 20,
      minimum: 1,
      maximum: 500,
      apply: 'live',
      title: 'Maximum snippets',
    ),
  },
  title: 'Web fetch (native only)',
  apply: 'restart',
);

Map<String, Object?> _mcpServerNode() => _object(<String, Object?>{
  'id': _stringNode(
    minLength: 1,
    maxLength: 64,
    title: 'Server id',
    description: 'Namespaces the server tools.',
  ),
  'enabled': _boolNode(defaultValue: true, apply: 'restart'),
  'approved': _boolNode(defaultValue: false, apply: 'restart'),
  'host': _stringNode(minLength: 1, maxLength: 253, title: 'Host')
    ..['required'] = true,
  'port': _intNode(
    defaultValue: 0,
    minimum: 0,
    maximum: 65535,
    apply: 'restart',
    title: 'Port',
  ),
  'path': _stringNode(
    defaultValue: '/mcp',
    minLength: 1,
    maxLength: 512,
    pattern: '^/',
    apply: 'restart',
    title: 'Endpoint path',
  ),
  'tls': _boolNode(defaultValue: false, apply: 'restart'),
  'timeout_ms': _intNode(
    defaultValue: 20000,
    minimum: 1000,
    maximum: 300000,
    apply: 'restart',
    title: 'Request timeout (ms)',
  ),
  'token_credential_ref': _stringNode(
    nullable: true,
    maxLength: 128,
    apply: 'restart',
    title: 'Token credential reference',
    description: 'Name of the secret entry; the token value is never stored.',
  ),
  'allowed_tools': _arrayNode(
    _stringNode(minLength: 1, maxLength: 128),
    title: 'Allowed tools (empty = all)',
  ),
}, title: 'MCP server');

Map<String, Object?> _budgetNode() => _object(<String, Object?>{
  'max_calls_per_minute': _intNode(
    defaultValue: 0,
    minimum: 0,
    maximum: 100000,
    apply: 'live',
    title: 'Maximum calls per minute (0 = unlimited)',
  ),
  'max_calls_per_session': _intNode(
    defaultValue: 0,
    minimum: 0,
    maximum: 1000000,
    apply: 'live',
    title: 'Maximum calls per session (0 = unlimited)',
  ),
  'max_duration_ms': _intNode(
    defaultValue: 0,
    minimum: 0,
    maximum: 86400000,
    apply: 'live',
    title: 'Maximum session duration (ms, 0 = unlimited)',
  ),
  'max_volume_bytes': _intNode(
    defaultValue: 0,
    minimum: 0,
    maximum: 1073741824,
    apply: 'live',
    title: 'Maximum session volume (bytes, 0 = unlimited)',
  ),
  'max_concurrent_calls': _intNode(
    defaultValue: 1,
    minimum: 1,
    maximum: 64,
    apply: 'live',
    title: 'Maximum concurrent calls',
  ),
  'timeout_ms': _intNode(
    defaultValue: 30000,
    minimum: 100,
    maximum: 600000,
    apply: 'live',
    title: 'Per-call timeout (ms)',
  ),
  'max_result_bytes': _intNode(
    defaultValue: 1048576,
    minimum: 1,
    maximum: 16777216,
    apply: 'live',
    title: 'Maximum result size (bytes)',
  ),
}, title: 'Tool budget');

/// The `server_config` branch: the config sent to the account server.
///
/// `revision` is the server's CAS token and `saved_at` is the client's last
/// sync wall-clock time (ms, display only). `nodes` mirrors the server graph
/// settings (common fields plus `provider`, `model` and `voice`) so the
/// full-mode tree editor exposes them as titled fields; every other member
/// (other node fields, `codices`, `selection`, future keys) is kept as
/// free-form data so it round-trips. The sync layer treats `revision`,
/// `saved_at` and `dirty` as reserved metadata and never uploads them.
Map<String, Object?> _serverConfigNode() =>
    _object(<String, Object?>{
      'revision': _stringNode(
        maxLength: 512,
        apply: 'restart',
        title: 'Server revision',
        description: 'The server layer revision used as the CAS token.',
      ),
      'saved_at': _intNode(
        minimum: 0,
        apply: 'restart',
        title: 'Last synced at (ms)',
        description: 'Server last-modified time (updated_at) of the last successful sync.',
      ),
      'nodes': _serverNodesNode(),
    }, title: 'Server configuration')..addAll(<String, Object?>{
      'additional_children': <String, Object?>{'type': 'any'},
    });

/// The server graph `nodes` branch inside `server_config`.
///
/// Mirrors the server descriptor's node-id map; each node accepts the common
/// fields and the model node settings (`provider`, `model`, `voice`) through
/// [_serverNodeSettingsNode], while other node fields stay free-form.
Map<String, Object?> _serverNodesNode() =>
    _object(<String, Object?>{}, title: 'Nodes')..addAll(<String, Object?>{
      'key_pattern': '^[a-zA-Z][a-zA-Z0-9_-]{0,99}\$',
      'additional_children': _serverNodeSettingsNode(),
    });

/// One server graph node's settings, keyed by node id.
///
/// The common fields and the live-model settings (`provider`, `model`,
/// `voice`) are typed; unknown members are preserved through
/// [additional_children] so a server node's other fields round-trip.
Map<String, Object?> _serverNodeSettingsNode() =>
    _object(<String, Object?>{
      'type': _stringNode(
        minLength: 1,
        maxLength: 128,
        title: 'Type',
        description: 'Node class to instantiate; absent means the node id.',
      ),
      'enabled': _boolNode(
        defaultValue: true,
        apply: 'restart',
        title: 'Enabled',
      ),
      'outputs': _arrayNode(_stringNode(), title: 'Outputs'),
      'tags': _arrayNode(_stringNode(), title: 'Tags'),
      'provider': _stringNode(
        title: 'Provider',
        description: "Provider name from the server's providers.",
      ),
      'model': _stringNode(
        title: 'Model',
        description: 'Model id of the wrapped live model.',
      ),
      'voice': _stringNode(
        title: 'Voice',
        description:
            "Voice for the model's audio output (e.g. Tina, Chelsie); empty "
            "falls back to the account's selection.voice.",
      ),
    }, title: 'Node')..addAll(<String, Object?>{
      'additional_children': <String, Object?>{'type': 'any'},
    });

/// The `nodes` graph branch: node id → node settings (spec_graph §7.1).
///
/// The key is the node id (non-empty, dot-free); each value is the settings of
/// one node. The branch is a map, so an empty or absent `nodes` means "no
/// authored graph" and bootstrap falls back to the bundled asset.
Map<String, Object?> _nodesNode() =>
    _object(<String, Object?>{}, title: 'Nodes')..addAll(<String, Object?>{
      'key_pattern': '^[A-Za-z_][A-Za-z0-9_]*\$',
      'additional_children': _nodeSettingsNode(),
    });

/// One graph node's settings (spec_graph §2.2, §7.2).
///
/// The common fields are typed here. Type-specific settings are additional
/// members of the same object; [additional_children] keeps them as free-form
/// data so a `provider`, `model`, `recording`, … field is preserved and never
/// rejected. `type` has no descriptor default: an absent value means the node
/// id, which the graph loader applies (it cannot depend on the map key here).
Map<String, Object?> _nodeSettingsNode() =>
    _object(<String, Object?>{
      'type': _stringNode(
        minLength: 1,
        maxLength: 128,
        title: 'Type',
        description:
            'Node class to instantiate. Absent means the node id (for example '
            'tool_caller1 has type tool_caller).',
      ),
      'enabled': _boolNode(defaultValue: true, apply: 'restart'),
      'tags': _arrayNode(
        _stringNode(minLength: 1, maxLength: 128),
        title: 'Tags',
      ),
      'outputs': _arrayNode(
        _stringNode(minLength: 1, maxLength: 128),
        title: 'Outputs',
      ),
    }, title: 'Node')..addAll(<String, Object?>{
      'key_pattern': '^[A-Za-z_][A-Za-z0-9_]*\$',
      'additional_children': <String, Object?>{'type': 'any'},
    });

// -- node builders -----------------------------------------------------------

Map<String, Object?> _object(
  Map<String, Object?> children, {
  String? title,
  String apply = 'restart',
}) => <String, Object?>{
  'type': 'object',
  'apply': apply,
  'title': ?title,
  'children': children,
};

Map<String, Object?> _arrayNode(Map<String, Object?> item, {String? title}) =>
    <String, Object?>{'type': 'array', 'title': ?title, 'children': item};

Map<String, Object?> _boolNode({
  bool? defaultValue,
  bool envConvert = false,
  String apply = 'restart',
  String? title,
  String? description,
}) => <String, Object?>{
  'type': 'bool',
  'default': ?defaultValue,
  if (envConvert) 'env': <String, Object?>{'allowed': true, 'convert': 'bool'},
  'apply': apply,
  'title': ?title,
  'description': ?description,
};

Map<String, Object?> _intNode({
  int? defaultValue,
  int? minimum,
  int? maximum,
  List<int>? enumValues,
  String apply = 'restart',
  String? title,
  String? description,
}) => <String, Object?>{
  'type': 'int',
  'default': ?defaultValue,
  'minimum': ?minimum,
  'maximum': ?maximum,
  'enum': ?enumValues,
  'apply': apply,
  'title': ?title,
  'description': ?description,
};

Map<String, Object?> _numberNode({
  num? defaultValue,
  num? minimum,
  num? maximum,
  String apply = 'restart',
  String? title,
  String? description,
}) => <String, Object?>{
  'type': 'number',
  'default': ?defaultValue,
  'minimum': ?minimum,
  'maximum': ?maximum,
  'apply': apply,
  'title': ?title,
  'description': ?description,
};

Map<String, Object?> _stringNode({
  String? defaultValue,
  int? minLength,
  int? maxLength,
  String? pattern,
  List<String>? enumValues,
  bool nullable = false,
  bool envAllowed = false,
  String apply = 'restart',
  String? title,
  String? description,
}) => <String, Object?>{
  'type': 'string',
  'default': ?defaultValue,
  if (nullable) 'nullable': true,
  'min_length': ?minLength,
  'max_length': ?maxLength,
  'pattern': ?pattern,
  'enum': ?enumValues,
  if (envAllowed) 'env': <String, Object?>{'allowed': true},
  'apply': apply,
  'title': ?title,
  'description': ?description,
};

/// A hex colour value (`#RRGGBB` or `#AARRGGBB`) for one palette role.
Map<String, Object?> _colorNode(String title) => _stringNode(
  pattern: r'^#([0-9a-fA-F]{6}|[0-9a-fA-F]{8})$',
  maxLength: 9,
  apply: 'live',
  title: title,
);

/// One theme palette (SPEC §16.2). Missing roles inherit the built-in palette
/// for the same brightness, never the opposite one.
Map<String, Object?> _paletteNode({required String title}) => _object(
  <String, Object?>{
    'primary': _colorNode('Primary'),
    'on_primary': _colorNode('On primary'),
    'secondary': _colorNode('Secondary'),
    'on_secondary': _colorNode('On secondary'),
    'background': _colorNode('Background'),
    'on_background': _colorNode('On background'),
    'surface': _colorNode('Surface'),
    'on_surface': _colorNode('On surface'),
    'surface_variant': _colorNode('Surface variant'),
    'on_surface_variant': _colorNode('On surface variant'),
    'outline': _colorNode('Outline'),
    'info': _colorNode('Info'),
    'success': _colorNode('Success'),
    'warning': _colorNode('Warning'),
    'error': _colorNode('Error'),
  },
  title: title,
  apply: 'live',
);

// -- defaults ----------------------------------------------------------------

Map<String, Object?> _defaultsMap({required bool includeBraveTools}) {
  final tools = <String, Object?>{
    if (includeBraveTools)
      'web_search': <String, Object?>{
        'enabled': true,
        'credential_ref': 'BRAVE_API_KEY',
        'country': '',
        'language': '',
        'max_results': 5,
      },
    if (includeBraveTools)
      'web_fetch': <String, Object?>{
        'enabled': true,
        'credential_ref': 'BRAVE_API_KEY',
        'max_urls': 3,
        'max_tokens': 8192,
        'max_tokens_per_url': 2048,
        'max_snippets': 20,
      },
    'memory_read': <String, Object?>{'enabled': true},
    'memory_write': <String, Object?>{'enabled': true, 'confirmation': true},
    'mcp': <String, Object?>{
      'servers': <Object?>[],
      'use_aiui': false,
      'tool_overrides': <String, Object?>{},
    },
    'budgets': <String, Object?>{
      'defaults': const ToolBudgetSettings().toMap(),
      'per_tool': <String, Object?>{},
    },
  };
  return <String, Object?>{
    'schema_version': appConfigSchemaVersion,
    'revision': 0,
    'timestamp': 0,
    'application': <String, Object?>{
      'language': 'en',
      'max_import_bytes': 1048576,
      'timezone': '',
      'location': '',
      'name': 'Aiui',
    },
    'execution': <String, Object?>{
      'mode': 'standalone',
      'request_timeout_ms': 120000,
      'max_concurrent_requests': 1,
    },
    'providers': <String, Object?>{
      'qwen': <String, Object?>{
        'enabled': false,
        'credential_ref': 'DASHSCOPE_API_KEY',
        'workspace_id': '',
        'region': 'ap-southeast-1',
        'model': qwenDefaultModel,
        'base_url': '',
        'voice': null,
        'conversation_termination_delay': 10,
      },
    },
    'server': <String, Object?>{'endpoint': 'https://aiui.services'},
    // The bundled default graph (mirrors assets/voice_graph.json5, spec_graph
    // §5.1). It is a template/default; bootstrap reads the STORED `nodes`
    // branch and falls back to the asset when the document declares none, so a
    // bare document still gets the shipped graph without a second copy of it.
    'nodes': <String, Object?>{
      'aiui_graph': <String, Object?>{
        'outputs': <Object?>['sound_device', 'screen_chat'],
      },
      'sound_device': <String, Object?>{
        'outputs': <Object?>['aiui_graph'],
      },
      'screen_chat': <String, Object?>{
        'outputs': <Object?>['aiui_graph'],
      },
    },
    'ui': <String, Object?>{
      'theme_mode': 'system',
      'theme_preset': 'default',
      'density': 'standard',
      'settings_mode': 'basic',
      'spacing': <String, Object?>{
        'none': 0.0,
        'extra_small': 4.0,
        'small': 8.0,
        'medium': 16.0,
        'large': 24.0,
        'extra_large': 32.0,
        'panel_gap': 8.0,
      },
      'palettes': <String, Object?>{
        'light': <String, Object?>{
          'primary': '#365FDB',
          'on_primary': '#FFFFFF',
          'secondary': '#526078',
          'on_secondary': '#FFFFFF',
          'background': '#F7F8FA',
          'on_background': '#18202B',
          'surface': '#FFFFFF',
          'on_surface': '#18202B',
          'surface_variant': '#E9EDF3',
          'on_surface_variant': '#465163',
          'outline': '#758195',
          'info': '#2458B8',
          'success': '#237A43',
          'warning': '#8A5800',
          'error': '#B3261E',
        },
        // An empty dark palette inherits the built-in dark theme role by role.
        'dark': <String, Object?>{},
      },
      'geometry': <String, Object?>{
        'radius_small': 6.0,
        'radius_medium': 12.0,
        'radius_large': 20.0,
        'border_width': 1.0,
      },
      'typography': <String, Object?>{
        'base_font_size': 16,
        'text_scale': 1.0,
        'line_height': 1.45,
        'respect_system_text_scaling': true,
      },
      'layout': <String, Object?>{
        'medium_min_width': 720,
        'expanded_min_width': 1200,
        'max_width_px': 600,
        'width_percent': 100,
        'content_max_width': 1440,
        'conversation_max_width': 800,
        'secondary_panel_width': 320,
      },
      'panels': <String, Object?>{
        'order': <Object?>['record', 'tokens_turn', 'tokens_total', 'server'],
        'hidden': <Object?>[],
        'seen': <Object?>[],
      },
      'motion': <String, Object?>{
        'enabled': true,
        'respect_system_reduced_motion': true,
        'duration_scale': 1.0,
      },
      'conversation': <String, Object?>{
        'show_timestamps': false,
        'show_speaker_labels': true,
        'show_audio_descriptions': true,
        'show_technical_details': false,
      },
      'localization': <String, Object?>{
        'mode': 'system',
        'selected_locale': null,
        'fallback_locale': 'en',
        'follow_system_changes': true,
      },
    },
    'audio': <String, Object?>{
      'enabled': true,
      'capture_device_id': '',
      'playback_device_id': '',
      'capture': <String, Object?>{
        'device': null,
        'sample_rate': 16000,
        'channels': 1,
        'frame_ms': 20,
        'echo_cancellation': true,
        'noise_suppression': false,
        'auto_gain_control': false,
      },
      'playback': <String, Object?>{
        'device': null,
        'sample_rate': 24000,
        'volume': 1.0,
      },
      'vad': <String, Object?>{
        'mode': 'energy',
        'threshold': 0.02,
        'min_speech_ms': 200,
        'silence_ms': 600,
      },
    },
    'barge_in': <String, Object?>{
      'enabled': true,
      'mode': 'full_duplex',
      'trigger': 'any_speech',
      'min_speech_ms': 200,
      'cancel_generation': true,
    },
    'diarization': <String, Object?>{
      'enabled': false,
      'threshold': 0.65,
      'min_audio_seconds': 2.5,
      'max_audio_seconds': 10.0,
      'voices': <Object?>[],
    },
    'activation': <String, Object?>{
      'mode': 'open_mic',
      'phrases': <Object?>[],
      'pre_roll_ms': 0,
      'cooldown_ms': 0,
      'first_command_timeout_ms': 0,
      'follow_up_window_ms': 0,
      'cloud_audio_while_armed': false,
      'remove_trigger_from_transcript': false,
      'continuous_listening': true,
    },
    'codices': <String, Object?>{
      'default_id': 'default',
      'definitions': <Object?>[],
    },
    'dialogue': <String, Object?>{
      'max_output_tokens': 4096,
      'temperature': 0.7,
      'history_limit': 50,
    },
    'speech_output': <String, Object?>{
      'enabled': true,
      'voice': null,
      'speed': 1.0,
      'format': 'pcm_s16le',
    },
    'tools': tools,
    'policies': <String, Object?>{
      'confirm_side_effects': true,
      'record_raw_audio': false,
      'export_secrets': false,
    },
    'diagnostics': <String, Object?>{
      'enabled': false,
      'level': 'warning',
      'log_audio': false,
      'model_events_log': false,
    },
    'sync': <String, Object?>{'check_interval_ms': 3600000},
    'plugins': <String, Object?>{},
    // Client-owned server config; an empty object until the first sync.
    'server_config': <String, Object?>{},
    'debug': <String, Object?>{
      'server_base_url': '',
      'server_api_token_ref': 'AIUI_SERVER_API_TOKEN',
    },
  };
}

// -- typed helpers -----------------------------------------------------------

/// Copies a legacy `debug.model_events_log` value into `diagnostics` when the
/// new location is absent, so a document written before the move keeps its
/// setting. An explicit value in the new location always wins.
Map<String, Object?> _migrateModelEventsLog(Map<String, Object?> source) {
  final diagnostics = _asMap(source['diagnostics']);
  if (diagnostics != null && diagnostics.containsKey('model_events_log')) {
    return source;
  }
  final legacy = _asMap(source['debug'])?['model_events_log'];
  if (legacy is! bool) return source;
  return <String, Object?>{
    ...source,
    'diagnostics': <String, Object?>{
      ...?diagnostics,
      'model_events_log': legacy,
    },
  };
}

Map<String, Object?>? _asMap(Object? value) {
  if (value is Map<String, Object?>) return value;
  if (value is Map) {
    return <String, Object?>{
      for (final entry in value.entries) '${entry.key}': entry.value,
    };
  }
  return null;
}

List<Object?> _asList(Object? value) {
  if (value is List) return List<Object?>.from(value);
  return const <Object?>[];
}

String? _asString(Object? value) => value is String ? value : null;

List<String> _stringList(Object? value) {
  if (value is! List) return const <String>[];
  return <String>[
    for (final item in value)
      if (item is String && item.isNotEmpty) item,
  ];
}

String? _asStringOrNull(Object? value) => value is String ? value : null;

/// An optional string where the empty string means "not set".
///
/// Resolved environment placeholders use the empty string for an unset
/// variable; the Qwen service default applies only to a genuinely absent voice.
String? _asNonEmptyStringOrNull(Object? value) =>
    value is String && value.trim().isNotEmpty ? value : null;

num? _asNum(Object? value) => value is num ? value : null;

int? _asInt(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return null;
}

double? _asDouble(Object? value) => value is num ? value.toDouble() : null;

bool? _asBool(Object? value) => value is bool ? value : null;

ToolBudgetSettings _budgetFromMap(Map<String, Object?>? map) {
  if (map == null) return const ToolBudgetSettings();
  return ToolBudgetSettings(
    maxCallsPerMinute: _asInt(map['max_calls_per_minute']) ?? 0,
    maxCallsPerSession: _asInt(map['max_calls_per_session']) ?? 0,
    maxDurationMs: _asInt(map['max_duration_ms']) ?? 0,
    maxVolumeBytes: _asInt(map['max_volume_bytes']) ?? 0,
    maxConcurrentCalls: _asInt(map['max_concurrent_calls']) ?? 1,
    timeoutMs: _asInt(map['timeout_ms']) ?? 30000,
    maxResultBytes: _asInt(map['max_result_bytes']) ?? 1048576,
  );
}

/// Keeps object and array containers, drops every scalar default leaf.
Object? _skeleton(Object? value) {
  if (value is Map) {
    return <String, Object?>{
      for (final entry in value.entries)
        if (entry.value is Map || entry.value is List)
          '${entry.key}': _skeleton(entry.value),
    };
  }
  if (value is List) return <Object?>[];
  return null;
}

Map<String, Object?> _deepMerge(
  Map<String, Object?> base,
  Map<String, Object?> update,
) {
  final result = <String, Object?>{};
  for (final entry in base.entries) {
    result[entry.key] = entry.value;
  }
  for (final entry in update.entries) {
    final existing = result[entry.key];
    final updateMap = _asMap(entry.value);
    final baseMap = _asMap(existing);
    if (updateMap != null && baseMap != null) {
      result[entry.key] = _deepMerge(baseMap, updateMap);
    } else {
      result[entry.key] = entry.value;
    }
  }
  return result;
}

String _escape(String token) =>
    token.replaceAll('~', '~0').replaceAll('/', '~1');
