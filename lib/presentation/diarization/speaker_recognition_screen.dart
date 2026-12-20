/// Speaker-recognition voice list, voice configuration and sample enrollment.
///
/// Voices live in `diarization.voices` of the one client `AppConfig`; every
/// edit is written through the `AppConfig` apply pipeline. Server copies are
/// listed in the synced `server_config` branch under
/// `voice_recognition.speakers.<speaker_id> = {name}` (display name only), with
/// their embedding vectors in the universal `/api/v1/assets` store at
/// `speakers.<speaker_id>` (JSON `{name, embeddings}`).
///
/// "Add sample" records a 16 kHz mono sample through [PlatformAudioBackend],
/// extracts its 192-dim embedding with [SpeakerEmbeddingService] and stores it
/// by the embeddings double standard: inline base64 in the config without a
/// server, or the `storage:speakers.<speaker_id>` reference with the vectors
/// uploaded through `/api/v1/assets` when a server client is available.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

// aiset_flutter uses the same Material library; keep type compatibility.
// ignore: deprecated_member_use
import 'package:aiset_core/aiset_core.dart'
    show AisetOperation, AisetOperationKind;
import 'package:aiset_flutter/aiset_flutter.dart' show AisetApplyStatus;
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../../audio/pcm_converter.dart';
import '../../audio/platform_audio_backend.dart';
import '../../diarization/speaker_embedding_service.dart';
import '../../diarization/speaker_voice_embeddings.dart';
import '../../server/aiui_server_client.dart';
import '../../server/server_config_sync.dart';
import '../../server/server_models.dart';
import '../../settings/app_config_runtime.dart';
import '../../settings/app_config_schema.dart';
import '../../settings/config_sync_state.dart';
import '../../settings/config_sync_store.dart';
import '../l10n/l10n.dart';
import '../theme/aiui_tokens.dart';
import 'sample_recording_dialog.dart';
import 'voice_recognition_test_dialog.dart';

/// The speaker-recognition screen.
class SpeakerRecognitionScreen extends StatefulWidget {
  /// Creates the screen.
  const SpeakerRecognitionScreen({
    super.key,
    required this.appConfig,
    this.serverClient,
    this.serverConfigSync,
    this.configSyncState,
    this.audioBackend,
    this.embeddingServiceLoader,
    this.idGenerator,
  });

  /// The main configuration runtime.
  final AppConfigRuntime appConfig;

  /// Account server client used by the "save config to server" action
  /// (`/api/v1/files/app_settings`); `null` hides that action.
  final AiuiServerClient? serverClient;

  /// Syncs server-side voice copies through `server_config`; `null` makes
  /// voice server-sync a local-only no-op (no error).
  final ServerConfigSync? serverConfigSync;

  /// Whole-config sync state used by the save-config action; `null` falls back
  /// to a screen-local state over the injected [serverClient].
  final ConfigSyncState? configSyncState;

  /// Platform capture backend for "add sample"; `null` disables recording with
  /// a message.
  final PlatformAudioBackend? audioBackend;

  /// Loads an initialized [SpeakerEmbeddingService] when the first sample is
  /// recorded; `null` makes sample analysis unavailable.
  final Future<SpeakerEmbeddingService> Function()? embeddingServiceLoader;

  /// Optional speaker-id generator (tests); defaults to a random UUID v4.
  final String Function()? idGenerator;

  @override
  State<SpeakerRecognitionScreen> createState() =>
      _SpeakerRecognitionScreenState();
}

class _SpeakerRecognitionScreenState extends State<SpeakerRecognitionScreen> {
  static const Duration _configAutoSaveDelay = Duration(seconds: 3);

  bool _busy = false;
  bool _syncingVoices = false;
  final Map<String, int> _sampleCounts = <String, int>{};
  bool _countsResolved = false;
  NavigatorState? _processingNavigator;
  Route<void>? _processingRoute;
  ConfigSyncState? _fallbackConfigSyncState;
  Timer? _configAutoSaveTimer;

  AppConfigController? get _controller => widget.appConfig.controller;

  ConfigSyncState? _configSyncState() {
    final provided = widget.configSyncState;
    if (provided != null) return provided;
    if (_controller == null || widget.serverClient == null) return null;
    return _fallbackConfigSyncState ??= ConfigSyncState(
      resolveController: () => _controller,
      resolveClient: () => widget.serverClient,
      store: ConfigSyncStore(InMemoryConfigSyncBackend()),
    );
  }

  @override
  void initState() {
    super.initState();
    _controller?.editor.addListener(_onChanged);
    unawaited(_resolveSampleCounts());
    unawaited(_syncServerVoices());
  }

  @override
  void dispose() {
    _hideProcessingDialog();
    _configAutoSaveTimer?.cancel();
    _configAutoSaveTimer = null;
    _fallbackConfigSyncState?.dispose();
    _controller?.editor.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  /// Debounces a whole-config save after a voice mutation.
  ///
  /// Only schedules when the config was stored on the server at least once
  /// (`configStored`); local-only users are never prompted or uploaded to.
  void _scheduleConfigAutoSave() {
    final state = _configSyncState();
    if (state == null || !state.configStored) return;
    _configAutoSaveTimer?.cancel();
    _configAutoSaveTimer = Timer(_configAutoSaveDelay, () {
      _configAutoSaveTimer = null;
      if (!mounted) return;
      unawaited(state.saveNow());
    });
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)
        ?.showSnackBar(SnackBar(content: Text(message)));
  }

  /// Shows the modal, non-dismissible analysis progress dialog.
  void _showProcessingDialog() {
    if (!mounted || _processingRoute != null) return;
    final navigator = Navigator.of(context, rootNavigator: true);
    final route = DialogRoute<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        final l10n = aiuiL10n(dialogContext);
        return Dialog(
          key: const Key('speaker-sample-processing'),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                const SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(strokeWidth: 3),
                ),
                const SizedBox(width: 16),
                Flexible(child: Text(l10n.speakerSampleProcessing)),
              ],
            ),
          ),
        );
      },
    );
    _processingNavigator = navigator;
    _processingRoute = route;
    unawaited(navigator.push(route));
  }

  /// Removes the analysis progress dialog if it is still shown.
  void _hideProcessingDialog() {
    final route = _processingRoute;
    final navigator = _processingNavigator;
    _processingRoute = null;
    _processingNavigator = null;
    if (route == null || navigator == null) return;
    if (route.isActive && navigator.mounted) {
      navigator.removeRoute(route);
    }
  }

  Future<void> _saveConfigToServer() async {
    if (_busy) return;
    final state = _configSyncState();
    if (state == null) return;
    final l10n = aiuiL10n(context);
    setState(() => _busy = true);
    try {
      final stored = await state.saveNow();
      if (!mounted) return;
      if (stored) {
        _showMessage(l10n.settingsStoredOnServer);
        return;
      }
      final result = state.lastResult;
      if (result?.status == ConfigSyncStatus.conflict) return;
      final error = result?.error;
      _showMessage(
        error != null
            ? '${l10n.settingsStoreFailed} ${error.message}'
            : result?.message ?? l10n.settingsStoreFailed,
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  List<SpeakerVoice> _voices() =>
      List<SpeakerVoice>.of(widget.appConfig.values.diarizationVoices);

  /// Resolves each voice's sample count from its storage references (server
  /// assets) or inline base64 entries (or both).
  Future<void> _resolveSampleCounts() async {
    await Future<void>.value();
    final client = widget.serverClient;
    final counts = <String, int>{};
    for (final voice in _voices()) {
      if (client != null && voice.storageAssetNames.isNotEmpty) {
        var total = 0;
        for (final assetName in voice.storageAssetNames) {
          total += (await fetchSpeakerAssetEmbeddings(
            client,
            assetName,
          )).length;
        }
        counts[voice.speakerId] = total;
      } else {
        counts[voice.speakerId] = voice.base64EmbeddingEntries.length;
      }
    }
    if (!mounted) return;
    setState(() {
      _sampleCounts
        ..clear()
        ..addAll(counts);
      _countsResolved = true;
    });
  }

  /// Merges [speakers] into [content]'s `voice_recognition` branch.
  ///
  /// Other `voice_recognition` keys and other server-config keys are preserved.
  Map<String, Object?> _serverConfigWithSpeakers(
    Map<String, Object?> content,
    Map<String, Object?> speakers,
  ) {
    final existing = content['voice_recognition'];
    final branch = <String, Object?>{
      if (existing is Map)
        for (final entry in existing.entries) '${entry.key}': entry.value,
      'speakers': speakers,
    };
    return <String, Object?>{...content, 'voice_recognition': branch};
  }

  /// Reconciles local voices with the synced `server_config` speaker list.
  ///
  /// Reads `voice_recognition.speakers` (keyed by speaker id, each entry
  /// `{name}`): adds a `server` voice referencing the vectors stored in the
  /// asset `speakers.<id>` for every speaker missing from local
  /// `diarization.voices`, and removes `server`/`both` voices whose id is no
  /// longer in the list (a voice deleted on another device). Local-only voices
  /// are never touched, and the list is committed only when it changed.
  Future<void> _syncServerVoices() async {
    await Future<void>.value();
    if (_syncingVoices || _busy || !mounted) return;
    _syncingVoices = true;
    try {
      final speakers = serverConfigSpeakers(
        widget.appConfig.serverConfigContent,
      );
      final current = _voices();
      final known = <String>{for (final voice in current) voice.speakerId};
      final next = <SpeakerVoice>[];
      var changed = false;
      for (final voice in current) {
        if (voice.hasServerCopy && !speakers.containsKey(voice.speakerId)) {
          changed = true;
          continue;
        }
        next.add(voice);
      }
      for (final entry in speakers.entries) {
        final id = entry.key;
        if (id.isEmpty || known.contains(id)) continue;
        final raw = entry.value;
        if (raw is! Map) continue;
        final rawName = raw['name'];
        final voiceName = rawName is String && rawName.trim().isNotEmpty
            ? rawName.trim()
            : id;
        next.add(
          SpeakerVoice(
            speakerId: id,
            name: voiceName,
            storage: 'server',
            embeddings: <String>[
              SpeakerVoice.storageReferenceFor('speakers.$id'),
            ],
          ),
        );
        known.add(id);
        changed = true;
      }
      if (!changed || !mounted) return;
      final applied = await _commitVoices(next);
      if (!applied) return;
      await _resolveSampleCounts();
    } finally {
      _syncingVoices = false;
    }
  }

  String _newSpeakerId() {
    final custom = widget.idGenerator;
    if (custom != null) return custom();
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes
        .map((value) => value.toRadixString(16).padLeft(2, '0'))
        .join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-${hex.substring(16, 20)}-'
        '${hex.substring(20)}';
  }

  /// Writes the complete voice list through the `AppConfig` apply pipeline.
  Future<bool> _applyVoices(List<SpeakerVoice> voices) async {
    final controller = _controller;
    if (controller == null || _busy) return false;
    setState(() => _busy = true);
    try {
      return await _commitVoices(voices);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Writes [voices] while the caller already owns the busy flag.
  Future<bool> _commitVoices(List<SpeakerVoice> voices) async {
    final controller = _controller;
    if (controller == null) return false;
    final l10n = aiuiL10n(context);
    try {
      final operations = <AisetOperation>[];
      final stored = controller.editor.snapshot?.storedTree;
      if (stored is! Map || stored['diarization'] is! Map) {
        operations.add(
          const AisetOperation(
            kind: AisetOperationKind.set,
            path: '/diarization',
            valueText: '{}',
          ),
        );
      }
      operations.add(
        AisetOperation(
          kind: AisetOperationKind.set,
          path: '/diarization/voices',
          valueText: jsonEncode(<Object?>[
            for (final voice in voices) voice.toMap(),
          ]),
        ),
      );
      await controller.editor.stageOperations(operations);
      final outcome = await controller.editor.applyPending();
      if (!mounted) return false;
      if (outcome.status != AisetApplyStatus.applied) {
        _showMessage(
          l10n.settingsChangeNotStored(
            outcome.failure?.message ?? '${outcome.status}',
          ),
        );
        return false;
      }
      setState(() {});
      return true;
    } on Object catch (error) {
      if (mounted) {
        _showMessage(l10n.settingsChangeNotStored('${error.runtimeType}'));
      }
      return false;
    }
  }

  /// Deletes the server copy for [voice].
  ///
  /// Removes `voice_recognition.speakers.<speaker_id>` from `server_config`
  /// (through [ServerConfigSync]) and deletes the embedding asset
  /// `speakers.<speaker_id>`. Returns `true` when both are removed or skipped
  /// (no server client/sync, no server copy); handles a failure with a snackbar
  /// and returns `false` so the local config is not changed silently.
  Future<bool> _deleteServerCopy(SpeakerVoice voice) async {
    final l10n = aiuiL10n(context);
    final content = widget.appConfig.serverConfigContent;
    final speakers = serverConfigSpeakers(content);
    final inConfig = speakers.containsKey(voice.speakerId);
    final assetName = 'speakers.${voice.speakerId}';
    final hasAsset =
        voice.hasServerCopy || voice.storageAssetNames.contains(assetName);
    if (!inConfig && !hasAsset) return true;
    final client = widget.serverClient;
    if (hasAsset && client != null) {
      try {
        await client.deleteAsset(assetName);
      } on AiuiServerException catch (error) {
        if (error.code != 'ASSET_NOT_FOUND' && error.statusCode != 404) {
          if (mounted) {
            _showMessage(
              l10n.speakerServerDeleteFailed(
                error.message.isEmpty ? error.code : error.message,
              ),
            );
          }
          return false;
        }
      } on Object catch (error) {
        if (mounted) {
          _showMessage(l10n.speakerServerDeleteFailed('${error.runtimeType}'));
        }
        return false;
      }
    }
    final sync = widget.serverConfigSync;
    if (sync == null || !inConfig) return true;
    final updated = <String, Object?>{
      for (final entry in speakers.entries)
        if (entry.key != voice.speakerId) entry.key: entry.value,
    };
    final merged = _serverConfigWithSpeakers(content, updated);
    try {
      final result = await sync.save(merged);
      switch (result) {
        case ServerConfigSyncUploaded():
        case ServerConfigSyncAdopted():
        case ServerConfigSyncSkipped():
          return true;
        case ServerConfigSyncFailed(:final error, :final message):
          if (mounted) {
            _showMessage(
              l10n.speakerServerDeleteFailed(
                error?.message.isNotEmpty == true ? error!.message : message,
              ),
            );
          }
          return false;
        case ServerConfigSyncConflict():
          return false;
      }
    } on Object catch (error) {
      if (mounted) {
        _showMessage(l10n.speakerServerDeleteFailed('${error.runtimeType}'));
      }
      return false;
    }
  }

  /// Uploads [voice]'s embedding vectors to the asset store and lists it in
  /// `server_config`.
  ///
  /// Resolves the current base64 entries and `storage:` references from the
  /// asset store (reusing an existing `speakers.<id>` reference), appends
  /// [extraEmbeddings], uploads `{name, embeddings}` to
  /// `PUT /api/v1/assets/speakers.<speaker_id>`, and writes
  /// `voice_recognition.speakers.<speaker_id> = {name}` through
  /// [ServerConfigSync]. Returns `true` on success; [onUploaded] receives the
  /// uploaded vector count. Failures are reported through a snackbar.
  Future<bool> _uploadServerCopy(
    SpeakerVoice voice, {
    List<Float32List> extraEmbeddings = const <Float32List>[],
    ValueChanged<int>? onUploaded,
  }) async {
    if (!voice.hasServerCopy) return false;
    final client = widget.serverClient;
    final sync = widget.serverConfigSync;
    if (client == null || sync == null) return false;
    final assetName = 'speakers.${voice.speakerId}';
    final content = widget.appConfig.serverConfigContent;
    final speakers = serverConfigSpeakers(content);
    final vectors = <Float32List>[
      ...await resolveSpeakerVoiceEmbeddings(voice, client),
    ];
    if (!voice.storageAssetNames.contains(assetName)) {
      vectors.addAll(await fetchSpeakerAssetEmbeddings(client, assetName));
    }
    vectors.addAll(extraEmbeddings);
    final payload = utf8.encode(
      jsonEncode(<String, Object?>{
        'name': voice.name,
        'embeddings': <Object?>[
          for (final vector in vectors)
            <double>[for (final value in vector) value],
        ],
      }),
    );
    if (!mounted) return false;
    final l10n = aiuiL10n(context);
    try {
      await client.putAsset(assetName, Uint8List.fromList(payload));
    } on AiuiServerException catch (error) {
      if (mounted) {
        _showMessage(
          l10n.speakerSampleUploadFailed(
            error.message.isEmpty ? error.code : error.message,
          ),
        );
      }
      return false;
    } on Object catch (error) {
      if (mounted) {
        _showMessage(l10n.speakerSampleUploadFailed('${error.runtimeType}'));
      }
      return false;
    }
    speakers[voice.speakerId] = <String, Object?>{'name': voice.name};
    final merged = _serverConfigWithSpeakers(content, speakers);
    try {
      final result = await sync.save(merged);
      switch (result) {
        case ServerConfigSyncUploaded():
        case ServerConfigSyncAdopted():
          onUploaded?.call(vectors.length);
          return true;
        case ServerConfigSyncFailed(:final error, :final message):
          if (mounted) {
            _showMessage(
              l10n.speakerSampleUploadFailed(
                error?.message.isNotEmpty == true ? error!.message : message,
              ),
            );
          }
          return false;
        case ServerConfigSyncConflict():
        case ServerConfigSyncSkipped():
          return false;
      }
    } on Object catch (error) {
      if (mounted) {
        _showMessage(l10n.speakerSampleUploadFailed('${error.runtimeType}'));
      }
      return false;
    }
  }

  Future<void> _addVoice() async {
    if (_busy) return;
    final l10n = aiuiL10n(context);
    final name = await showDialog<String>(
      context: context,
      builder: (context) => _VoiceNameDialog(title: l10n.speakerAddVoiceTitle),
    );
    if (name == null || !mounted) return;
    final voices = _voices();
    final existingIds = <String>{for (final voice in voices) voice.speakerId};
    var speakerId = _newSpeakerId();
    var attempts = 0;
    while (existingIds.contains(speakerId) && attempts < 16) {
      speakerId = _newSpeakerId();
      attempts++;
    }
    if (existingIds.contains(speakerId)) return;
    final storage = widget.appConfig.values.serverEndpoint != null
        ? 'both'
        : 'local';
    final voice = SpeakerVoice(
      speakerId: speakerId,
      name: name,
      storage: storage,
    );
    final applied = await _applyVoices(<SpeakerVoice>[...voices, voice]);
    if (!applied || !mounted) return;
    setState(() => _sampleCounts[speakerId] = 0);
    if (voice.hasServerCopy) {
      await _uploadServerCopy(voice);
    }
    if (mounted) _scheduleConfigAutoSave();
  }

  Future<void> _renameVoice(SpeakerVoice voice) async {
    if (_busy) return;
    final l10n = aiuiL10n(context);
    final name = await showDialog<String>(
      context: context,
      builder: (context) =>
          _VoiceNameDialog(title: l10n.speakerRenameTitle, initial: voice.name),
    );
    if (name == null || !mounted) return;
    SpeakerVoice? renamed;
    final updated = <SpeakerVoice>[];
    for (final item in _voices()) {
      if (item.speakerId == voice.speakerId) {
        renamed = item.copyWith(name: name);
        updated.add(renamed);
      } else {
        updated.add(item);
      }
    }
    final applied = await _applyVoices(updated);
    if (!applied || !mounted) return;
    if (renamed != null && renamed.hasServerCopy) {
      await _uploadServerCopy(renamed);
    }
    if (mounted) _scheduleConfigAutoSave();
  }

  Future<void> _applyStorage(SpeakerVoice voice, String storage) async {
    if (_busy || storage == voice.storage) return;
    final hadServerCopy = voice.hasServerCopy;
    if (hadServerCopy && storage == 'local') {
      if (!await _deleteServerCopy(voice)) return;
      if (!mounted) return;
    }
    final embeddings = storage == 'server'
        ? const <String>[]
        : voice.embeddings;
    SpeakerVoice? changed;
    final updated = <SpeakerVoice>[];
    for (final item in _voices()) {
      if (item.speakerId == voice.speakerId) {
        changed = item.copyWith(storage: storage, embeddings: embeddings);
        updated.add(changed);
      } else {
        updated.add(item);
      }
    }
    if (await _applyVoices(updated)) {
      if (changed != null && changed.hasServerCopy) {
        await _uploadServerCopy(changed);
      }
      await _resolveSampleCounts();
      if (mounted) _scheduleConfigAutoSave();
    }
  }

  Future<void> _eraseSamples(SpeakerVoice voice) async {
    if (_busy) return;
    if (!await _deleteServerCopy(voice)) return;
    if (!mounted) return;
    final updated = <SpeakerVoice>[
      for (final item in _voices())
        item.speakerId == voice.speakerId
            ? item.copyWith(embeddings: const <String>[])
            : item,
    ];
    final applied = await _applyVoices(updated);
    if (applied && mounted) {
      setState(() => _sampleCounts[voice.speakerId] = 0);
      _scheduleConfigAutoSave();
    }
  }

  Future<void> _deleteVoice(SpeakerVoice voice) async {
    if (_busy) return;
    if (!await _deleteServerCopy(voice)) return;
    if (!mounted) return;
    final updated = _voices()
      ..removeWhere((item) => item.speakerId == voice.speakerId);
    final applied = await _applyVoices(updated);
    if (applied && mounted) {
      setState(() => _sampleCounts.remove(voice.speakerId));
      _scheduleConfigAutoSave();
    }
  }

  Future<void> _addSample(SpeakerVoice voice) async {
    if (_busy) return;
    final backend = widget.audioBackend;
    final loader = widget.embeddingServiceLoader;
    final l10n = aiuiL10n(context);
    if (backend == null) {
      _showMessage(l10n.chatMicrophoneUnavailable);
      return;
    }
    if (loader == null) {
      _showMessage(l10n.speakerSampleAnalysisFailed);
      return;
    }
    final minSeconds = widget.appConfig.values.diarizationMinAudioSeconds;
    final deviceId = widget.appConfig.values.audioCaptureDeviceId;
    final recording = await showDialog<SampleRecording>(
      context: context,
      barrierDismissible: false,
      builder: (context) => SampleRecordingDialog(
        backend: backend,
        voiceName: voice.name,
        minDuration: Duration(
          microseconds: max(1, (minSeconds * 1000000).round()),
        ),
        deviceId: deviceId.isEmpty ? null : deviceId,
      ),
    );
    if (recording == null || !mounted || _busy) return;
    setState(() => _busy = true);
    _showProcessingDialog();
    try {
      final samples = recording.sampleRate == SpeakerEmbeddingService.sampleRate
          ? recording.samples
          : resampleNormalizedSamples(
              recording.samples,
              inputSampleRate: recording.sampleRate,
              outputSampleRate: SpeakerEmbeddingService.sampleRate,
            );
      final Float32List embedding;
      try {
        final service = await loader();
        embedding = service.extract(samples);
      } on Object {
        if (mounted) _showMessage(l10n.speakerSampleAnalysisFailed);
        return;
      }
      if (embedding.length != SpeakerEmbeddingService.embeddingDim) {
        if (mounted) _showMessage(l10n.speakerSampleAnalysisFailed);
        return;
      }
      final voices = _voices();
      SpeakerVoice? current;
      for (final item in voices) {
        if (item.speakerId == voice.speakerId) {
          current = item;
          break;
        }
      }
      if (current == null) return;
      final client = widget.serverClient;
      final sync = widget.serverConfigSync;
      final List<SpeakerVoice> updated;
      final int newCount;
      if (client == null || sync == null || !current.hasServerCopy) {
        final entry = SpeakerVoice.encodeEmbedding(embedding);
        updated = <SpeakerVoice>[
          for (final item in voices)
            item.speakerId == voice.speakerId
                ? item.copyWith(embeddings: <String>[...item.embeddings, entry])
                : item,
        ];
        newCount = current.base64EmbeddingEntries.length + 1;
      } else {
        final serverName = 'speakers.${voice.speakerId}';
        var uploadedCount = 0;
        final uploaded = await _uploadServerCopy(
          current,
          extraEmbeddings: <Float32List>[embedding],
          onUploaded: (count) => uploadedCount = count,
        );
        if (!uploaded) return;
        final reference = SpeakerVoice.storageReferenceFor(serverName);
        updated = <SpeakerVoice>[
          for (final item in voices)
            item.speakerId == voice.speakerId
                ? item.copyWith(embeddings: <String>[reference])
                : item,
        ];
        newCount = uploadedCount;
      }
      final committed = await _commitVoices(updated);
      if (committed && mounted) {
        setState(() => _sampleCounts[voice.speakerId] = newCount);
        _scheduleConfigAutoSave();
      }
    } on Object {
      if (mounted) _showMessage(l10n.speakerSampleAnalysisFailed);
    } finally {
      _hideProcessingDialog();
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _testRecognition() async {
    if (_busy) return;
    final backend = widget.audioBackend;
    final loader = widget.embeddingServiceLoader;
    if (backend == null || loader == null) return;
    final l10n = aiuiL10n(context);
    final resolved = <String, List<Float32List>>{};
    for (final voice in _voices()) {
      final embeddings = await resolveSpeakerVoiceEmbeddings(
        voice,
        widget.serverClient,
      );
      if (embeddings.isEmpty) continue;
      resolved
          .putIfAbsent(voice.name, () => <Float32List>[])
          .addAll(embeddings);
    }
    if (!mounted) return;
    if (resolved.isEmpty) {
      _showMessage(l10n.speakerTestNoVoices);
      return;
    }
    final values = widget.appConfig.values;
    final deviceId = values.audioCaptureDeviceId;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (context) => VoiceRecognitionTestDialog(
        backend: backend,
        embeddingServiceLoader: loader,
        voices: resolved,
        threshold: values.diarizationThreshold,
        minAudioSeconds: values.diarizationMinAudioSeconds,
        deviceId: deviceId.isEmpty ? null : deviceId,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = aiuiL10n(context);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.speakerTitle)),
      body: _buildBody(context),
    );
  }

  Widget _buildBody(BuildContext context) {
    final l10n = aiuiL10n(context);
    final tokens = AiuiTokens.of(context);
    if (!widget.appConfig.available) {
      return Center(
        child: Padding(
          padding: EdgeInsets.all(tokens.spacing.large),
          child: Text(
            widget.appConfig.failureMessage ?? l10n.speakerConfigUnavailable,
          ),
        ),
      );
    }
    final voices = widget.appConfig.values.diarizationVoices;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Padding(
          padding: EdgeInsets.fromLTRB(
            tokens.spacing.medium,
            tokens.spacing.small,
            tokens.spacing.medium,
            tokens.spacing.extraSmall,
          ),
          child: Wrap(
            spacing: tokens.spacing.small,
            runSpacing: tokens.spacing.extraSmall,
            children: <Widget>[
              FilledButton.icon(
                key: const Key('speaker-add-voice'),
                onPressed: _busy ? null : () => unawaited(_addVoice()),
                icon: const Icon(Icons.add),
                label: Text(l10n.speakerAddVoice),
              ),
              OutlinedButton.icon(
                key: const Key('speaker-test-button'),
                onPressed:
                    !_busy &&
                        widget.audioBackend != null &&
                        widget.embeddingServiceLoader != null
                    ? () => unawaited(_testRecognition())
                    : null,
                icon: const Icon(Icons.fact_check_outlined),
                label: Text(l10n.speakerTestButton),
              ),
              OutlinedButton.icon(
                key: const Key('speaker-save-config-server'),
                onPressed: widget.serverClient != null && !_busy
                    ? () => unawaited(_saveConfigToServer())
                    : null,
                icon: const Icon(Icons.cloud_upload_outlined),
                label: Text(l10n.speakerSaveConfigToServer),
              ),
            ],
          ),
        ),
        Expanded(
          child: voices.isEmpty
              ? Center(
                  child: Padding(
                    padding: EdgeInsets.all(tokens.spacing.large),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Icon(
                          Icons.record_voice_over_outlined,
                          size: tokens.spacing.extraLarge * 2,
                          color: tokens.palette.onSurfaceVariant.withValues(
                            alpha: 0.7,
                          ),
                        ),
                        SizedBox(height: tokens.spacing.small),
                        Text(
                          l10n.speakerEmpty,
                          style: Theme.of(context).textTheme.titleMedium,
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
                )
              : ListView.builder(
                  padding: EdgeInsets.fromLTRB(
                    tokens.spacing.medium,
                    0,
                    tokens.spacing.medium,
                    tokens.spacing.medium,
                  ),
                  itemCount: voices.length,
                  itemBuilder: (context, index) {
                    final voice = voices[index];
                    final sampleCount = _countsResolved
                        ? (_sampleCounts[voice.speakerId] ?? voice.sampleCount)
                        : voice.sampleCount;
                    return _SpeakerVoiceTile(
                      key: ValueKey<String>(voice.speakerId),
                      voice: voice,
                      sampleCount: sampleCount,
                      busy: _busy,
                      onRename: () => unawaited(_renameVoice(voice)),
                      onStorage: (storage) =>
                          unawaited(_applyStorage(voice, storage)),
                      onAddSample: () => unawaited(_addSample(voice)),
                      onErase: () => unawaited(_eraseSamples(voice)),
                      onDelete: () => unawaited(_deleteVoice(voice)),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

/// Minimum sample count before a voice becomes active in recognition.
///
/// Must match the server's `ACTIVE_MIN_EMBEDDINGS` activation minimum.
// ignore: constant_identifier_names
const int ACTIVE_MIN_EMBEDDINGS = 3;

class _SpeakerVoiceTile extends StatelessWidget {
  const _SpeakerVoiceTile({
    super.key,
    required this.voice,
    required this.sampleCount,
    required this.busy,
    required this.onRename,
    required this.onStorage,
    required this.onAddSample,
    required this.onErase,
    required this.onDelete,
  });

  final SpeakerVoice voice;
  final int sampleCount;
  final bool busy;
  final VoidCallback onRename;
  final ValueChanged<String> onStorage;
  final VoidCallback onAddSample;
  final VoidCallback onErase;
  final VoidCallback onDelete;

  PopupMenuItem<String> _storageItem(
    BuildContext context, {
    required String value,
    required String label,
    required IconData icon,
  }) {
    final tokens = AiuiTokens.of(context);
    final selected = voice.storage == value;
    return PopupMenuItem<String>(
      key: Key('speaker-storage-option-$value'),
      value: value,
      child: Row(
        children: <Widget>[
          Icon(
            selected
                ? Icons.radio_button_checked
                : Icons.radio_button_unchecked,
            size: 20,
          ),
          SizedBox(width: tokens.spacing.small),
          Expanded(child: Text(label)),
          SizedBox(width: tokens.spacing.small),
          Icon(icon, size: 20),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = aiuiL10n(context);
    final tokens = AiuiTokens.of(context);
    final inactive = sampleCount < ACTIVE_MIN_EMBEDDINGS;
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: EdgeInsets.symmetric(vertical: tokens.spacing.extraSmall),
      child: Material(
        color: inactive
            ? scheme.errorContainer.withValues(alpha: 0.12)
            : tokens.palette.surface,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(tokens.geometry.radiusMedium),
          side: BorderSide(
            color: inactive
                ? scheme.error.withValues(alpha: 0.6)
                : tokens.palette.outline.withValues(alpha: 0.4),
            width: tokens.geometry.borderWidth,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            ListTile(
              key: Key('speaker-voice-${voice.speakerId}'),
              leading: const Icon(Icons.record_voice_over_outlined),
              title: Text(voice.name),
              subtitle: Wrap(
                spacing: tokens.spacing.small,
                runSpacing: tokens.spacing.extraSmall,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: <Widget>[
                  PopupMenuButton<String>(
                    key: Key('speaker-storage-menu-${voice.speakerId}'),
                    enabled: !busy,
                    onSelected: onStorage,
                    itemBuilder: (context) => <PopupMenuEntry<String>>[
                      _storageItem(
                        context,
                        value: 'server',
                        label: l10n.speakerStorageServer,
                        icon: Icons.cloud_outlined,
                      ),
                      _storageItem(
                        context,
                        value: 'local',
                        label: l10n.speakerStorageLocal,
                        icon: Icons.phone_android_outlined,
                      ),
                      _storageItem(
                        context,
                        value: 'both',
                        label: l10n.speakerStorageBoth,
                        icon: Icons.cloud_sync_outlined,
                      ),
                    ],
                    child: Chip(
                      key: Key('speaker-storage-chip-${voice.speakerId}'),
                      label: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Text(_storageLabel(l10n, voice.storage)),
                          SizedBox(width: tokens.spacing.extraSmall),
                          const Icon(Icons.arrow_drop_down, size: 18),
                        ],
                      ),
                      visualDensity: VisualDensity.compact,
                    ),
                  ),
                  Text(l10n.speakerSampleCount(sampleCount)),
                ],
              ),
            ),
            if (inactive)
              Padding(
                padding: EdgeInsets.fromLTRB(
                  tokens.spacing.medium,
                  0,
                  tokens.spacing.medium,
                  tokens.spacing.small,
                ),
                child: Text(
                  l10n.speakerMinSamplesNote,
                  key: Key('speaker-min-samples-${voice.speakerId}'),
                  style: Theme.of(context).textTheme.labelSmall
                      ?.copyWith(color: scheme.error),
                ),
              ),
            Divider(
              height: 1,
              color: tokens.palette.outline.withValues(alpha: 0.4),
            ),
            Padding(
              padding: EdgeInsets.all(tokens.spacing.small),
              child: Row(
                spacing: tokens.spacing.extraSmall,
                children: <Widget>[
                  Expanded(
                    child: OutlinedButton.icon(
                      key: Key('speaker-rename-${voice.speakerId}'),
                      style: _voiceActionStyle,
                      onPressed: busy ? null : onRename,
                      icon: const Icon(Icons.edit_outlined, size: 18),
                      label: Text(
                        l10n.speakerRename,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                  Expanded(
                    child: OutlinedButton.icon(
                      key: Key('speaker-add-sample-${voice.speakerId}'),
                      style: _voiceActionStyle,
                      onPressed: busy ? null : onAddSample,
                      icon: const Icon(Icons.mic_none_outlined, size: 18),
                      label: Text(
                        l10n.speakerAddSample,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                  Expanded(
                    child: OutlinedButton.icon(
                      key: Key('speaker-erase-${voice.speakerId}'),
                      style: _voiceActionStyle,
                      onPressed: busy ? null : onErase,
                      icon: const Icon(Icons.clear_all, size: 18),
                      label: Text(
                        l10n.speakerEraseSamples,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                  Expanded(
                    child: OutlinedButton.icon(
                      key: Key('speaker-delete-${voice.speakerId}'),
                      style: _voiceActionStyle,
                      onPressed: busy ? null : onDelete,
                      icon: const Icon(Icons.delete_outline, size: 18),
                      label: Text(
                        l10n.speakerDelete,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

String _storageLabel(AppLocalizations l10n, String storage) =>
    switch (storage) {
      'server' => l10n.speakerStorageServer,
      'local' => l10n.speakerStorageLocal,
      _ => l10n.speakerStorageBoth,
    };

const ButtonStyle _voiceActionStyle = ButtonStyle(
  minimumSize: WidgetStatePropertyAll<Size>(Size(0, 40)),
  padding: WidgetStatePropertyAll<EdgeInsetsGeometry>(
    EdgeInsets.symmetric(horizontal: 4),
  ),
  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
);

class _VoiceNameDialog extends StatefulWidget {
  const _VoiceNameDialog({required this.title, this.initial});

  final String title;
  final String? initial;

  @override
  State<_VoiceNameDialog> createState() => _VoiceNameDialogState();
}

class _VoiceNameDialogState extends State<_VoiceNameDialog> {
  late final TextEditingController _name = TextEditingController(
    text: widget.initial ?? '',
  );
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _save() {
    final l10n = aiuiL10n(context);
    final value = _name.text.trim();
    if (value.isEmpty) {
      setState(() => _error = l10n.speakerNameRequired);
      return;
    }
    Navigator.of(context).pop(value);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = aiuiL10n(context);
    return AlertDialog(
      key: const Key('speaker-name-dialog'),
      title: Text(widget.title),
      content: TextField(
        key: const Key('speaker-name-input'),
        controller: _name,
        autofocus: true,
        textInputAction: TextInputAction.done,
        onSubmitted: (_) => _save(),
        onChanged: (_) {
          if (_error != null) setState(() => _error = null);
        },
        decoration: InputDecoration(
          labelText: l10n.speakerNameLabel,
          errorText: _error,
        ),
      ),
      actions: <Widget>[
        TextButton(
          key: const Key('speaker-name-cancel'),
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.actionCancel),
        ),
        FilledButton(
          key: const Key('speaker-name-save'),
          onPressed: _save,
          child: Text(l10n.actionSave),
        ),
      ],
    );
  }
}
