/// Speaker-recognition voice list, voice configuration and sample enrollment.
///
/// Voices live in `diarization.voices` of the one client `AppConfig`; every
/// edit is written through the `AppConfig` apply pipeline. Server copies use
/// the universal `/api/v1/assets` store at `speakers.<speaker_id>` and are
/// deleted whenever the storage selection removes the server copy.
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
import '../../server/server_models.dart';
import '../../settings/app_config_runtime.dart';
import '../../settings/app_config_schema.dart';
import '../l10n/l10n.dart';
import '../theme/aiui_tokens.dart';
import 'sample_recording_dialog.dart';

/// The speaker-recognition screen.
class SpeakerRecognitionScreen extends StatefulWidget {
  /// Creates the screen.
  const SpeakerRecognitionScreen({
    super.key,
    required this.appConfig,
    this.serverClient,
    this.audioBackend,
    this.embeddingServiceLoader,
    this.idGenerator,
  });

  /// The main configuration runtime.
  final AppConfigRuntime appConfig;

  /// Account server client used to delete and update server copies; `null` in
  /// local-only mode (no origin or token) where the config stores embeddings
  /// inline and server deletes are skipped silently.
  final AiuiServerClient? serverClient;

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
  bool _busy = false;

  AppConfigController? get _controller => widget.appConfig.controller;

  @override
  void initState() {
    super.initState();
    _controller?.editor.addListener(_onChanged);
  }

  @override
  void dispose() {
    _controller?.editor.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)
        ?.showSnackBar(SnackBar(content: Text(message)));
  }

  List<SpeakerVoice> _voices() =>
      List<SpeakerVoice>.of(widget.appConfig.values.diarizationVoices);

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

  /// Asset filenames whose server copies belong to [voice].
  ///
  /// Covers the legacy server-copy rule from [SpeakerVoice.storage] and every
  /// `storage:<filename>` reference in the raw embeddings entries.
  Set<String> _serverAssetNames(SpeakerVoice voice) => <String>{
    if (voice.hasServerCopy) 'speakers.${voice.speakerId}',
    ...voice.storageAssetNames,
  };

  /// Deletes the server assets for [voice] when a client is available.
  ///
  /// Returns `true` when every delete succeeded (or was skipped because no
  /// server copy/client exists); a real server failure is reported and returns
  /// `false` so the local config is not changed silently.
  Future<bool> _deleteServerCopy(SpeakerVoice voice) async {
    final assetNames = _serverAssetNames(voice);
    if (assetNames.isEmpty) return true;
    final client = widget.serverClient;
    if (client == null) return true;
    final l10n = aiuiL10n(context);
    for (final assetName in assetNames) {
      try {
        await client.deleteAsset(assetName);
      } on AiuiServerException catch (error) {
        if (error.code == 'ASSET_NOT_FOUND' || error.statusCode == 404) {
          continue;
        }
        if (mounted) {
          _showMessage(
            l10n.speakerServerDeleteFailed(
              error.message.isEmpty ? error.code : error.message,
            ),
          );
        }
        return false;
      } on Object catch (error) {
        if (mounted) {
          _showMessage(l10n.speakerServerDeleteFailed('${error.runtimeType}'));
        }
        return false;
      }
    }
    return true;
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
    await _applyVoices(<SpeakerVoice>[...voices, voice]);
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
    final updated = <SpeakerVoice>[
      for (final item in _voices())
        item.speakerId == voice.speakerId ? item.copyWith(name: name) : item,
    ];
    await _applyVoices(updated);
  }

  Future<void> _setStorage(SpeakerVoice voice) async {
    if (_busy) return;
    final storage = await showDialog<String>(
      context: context,
      builder: (context) =>
          _VoiceStorageDialog(name: voice.name, initial: voice.storage),
    );
    if (storage == null || storage == voice.storage || !mounted) return;
    if (voice.hasServerCopy && storage == 'local') {
      if (!await _deleteServerCopy(voice)) return;
      if (!mounted) return;
    }
    final embeddings = storage == 'server'
        ? const <String>[]
        : voice.embeddings;
    final updated = <SpeakerVoice>[
      for (final item in _voices())
        item.speakerId == voice.speakerId
            ? item.copyWith(storage: storage, embeddings: embeddings)
            : item,
    ];
    await _applyVoices(updated);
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
    await _applyVoices(updated);
  }

  Future<void> _deleteVoice(SpeakerVoice voice) async {
    if (_busy) return;
    if (!await _deleteServerCopy(voice)) return;
    if (!mounted) return;
    final updated = _voices()
      ..removeWhere((item) => item.speakerId == voice.speakerId);
    await _applyVoices(updated);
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
      final List<SpeakerVoice> updated;
      if (client == null) {
        final entry = SpeakerVoice.encodeEmbedding(embedding);
        updated = <SpeakerVoice>[
          for (final item in voices)
            item.speakerId == voice.speakerId
                ? item.copyWith(embeddings: <String>[...item.embeddings, entry])
                : item,
        ];
      } else {
        final assetName = 'speakers.${voice.speakerId}';
        final vectors = <Float32List>[
          ...await resolveSpeakerVoiceEmbeddings(current, client),
        ];
        if (!current.storageAssetNames.contains(assetName)) {
          vectors.addAll(await fetchSpeakerAssetEmbeddings(client, assetName));
        }
        vectors.add(embedding);
        final payload = utf8.encode(
          jsonEncode(<String, Object?>{
            'name': current.name,
            'storage': current.storage,
            'embeddings': <Object?>[
              for (final vector in vectors)
                <double>[for (final value in vector) value],
            ],
          }),
        );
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
          return;
        } on Object catch (error) {
          if (mounted) {
            _showMessage(
              l10n.speakerSampleUploadFailed('${error.runtimeType}'),
            );
          }
          return;
        }
        final reference = SpeakerVoice.storageReferenceFor(assetName);
        updated = <SpeakerVoice>[
          for (final item in voices)
            item.speakerId == voice.speakerId
                ? item.copyWith(embeddings: <String>[reference])
                : item,
        ];
      }
      await _commitVoices(updated);
    } on Object {
      if (mounted) _showMessage(l10n.speakerSampleAnalysisFailed);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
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
          child: FilledButton.icon(
            key: const Key('speaker-add-voice'),
            onPressed: _busy ? null : () => unawaited(_addVoice()),
            icon: const Icon(Icons.add),
            label: Text(l10n.speakerAddVoice),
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
                    return _SpeakerVoiceTile(
                      key: ValueKey<String>(voice.speakerId),
                      voice: voice,
                      busy: _busy,
                      onRename: () => unawaited(_renameVoice(voice)),
                      onStorage: () => unawaited(_setStorage(voice)),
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

class _SpeakerVoiceTile extends StatelessWidget {
  const _SpeakerVoiceTile({
    super.key,
    required this.voice,
    required this.busy,
    required this.onRename,
    required this.onStorage,
    required this.onAddSample,
    required this.onErase,
    required this.onDelete,
  });

  final SpeakerVoice voice;
  final bool busy;
  final VoidCallback onRename;
  final VoidCallback onStorage;
  final VoidCallback onAddSample;
  final VoidCallback onErase;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final l10n = aiuiL10n(context);
    final tokens = AiuiTokens.of(context);
    return Padding(
      padding: EdgeInsets.symmetric(vertical: tokens.spacing.extraSmall),
      child: Material(
        color: tokens.palette.surface,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(tokens.geometry.radiusMedium),
          side: BorderSide(
            color: tokens.palette.outline.withValues(alpha: 0.4),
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
                  Chip(
                    key: Key('speaker-storage-chip-${voice.speakerId}'),
                    label: Text(_storageLabel(l10n, voice.storage)),
                    visualDensity: VisualDensity.compact,
                  ),
                  Text(l10n.speakerSampleCount(voice.sampleCount)),
                ],
              ),
            ),
            Divider(
              height: 1,
              color: tokens.palette.outline.withValues(alpha: 0.4),
            ),
            Padding(
              padding: EdgeInsets.all(tokens.spacing.small),
              child: Wrap(
                spacing: tokens.spacing.small,
                runSpacing: tokens.spacing.extraSmall,
                children: <Widget>[
                  OutlinedButton.icon(
                    key: Key('speaker-rename-${voice.speakerId}'),
                    onPressed: busy ? null : onRename,
                    icon: const Icon(Icons.edit_outlined),
                    label: Text(l10n.speakerRename),
                  ),
                  OutlinedButton.icon(
                    key: Key('speaker-storage-${voice.speakerId}'),
                    onPressed: busy ? null : onStorage,
                    icon: const Icon(Icons.storage_outlined),
                    label: Text(l10n.speakerStorage),
                  ),
                  OutlinedButton.icon(
                    key: Key('speaker-add-sample-${voice.speakerId}'),
                    onPressed: busy ? null : onAddSample,
                    icon: const Icon(Icons.mic_none_outlined),
                    label: Text(l10n.speakerAddSample),
                  ),
                  OutlinedButton.icon(
                    key: Key('speaker-erase-${voice.speakerId}'),
                    onPressed: busy ? null : onErase,
                    icon: const Icon(Icons.clear_all),
                    label: Text(l10n.speakerEraseSamples),
                  ),
                  OutlinedButton.icon(
                    key: Key('speaker-delete-${voice.speakerId}'),
                    onPressed: busy ? null : onDelete,
                    icon: const Icon(Icons.delete_outline),
                    label: Text(l10n.speakerDelete),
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

class _VoiceStorageDialog extends StatefulWidget {
  const _VoiceStorageDialog({required this.name, required this.initial});

  final String name;
  final String initial;

  @override
  State<_VoiceStorageDialog> createState() => _VoiceStorageDialogState();
}

class _VoiceStorageDialogState extends State<_VoiceStorageDialog> {
  late String _selected =
      const <String>{'server', 'local', 'both'}.contains(widget.initial)
      ? widget.initial
      : 'both';

  Widget _option(
    BuildContext context,
    String value,
    String label,
    IconData icon,
  ) {
    final selected = _selected == value;
    return ListTile(
      key: Key('speaker-storage-option-$value'),
      leading: Icon(
        selected ? Icons.radio_button_checked : Icons.radio_button_unchecked,
      ),
      title: Text(label),
      trailing: Icon(icon),
      selected: selected,
      onTap: () => setState(() => _selected = value),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = aiuiL10n(context);
    final tokens = AiuiTokens.of(context);
    return AlertDialog(
      key: const Key('speaker-storage-dialog'),
      title: Text(l10n.speakerStorageTitle(widget.name)),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(l10n.speakerStorageHint),
            SizedBox(height: tokens.spacing.small),
            _option(
              context,
              'server',
              l10n.speakerStorageServer,
              Icons.cloud_outlined,
            ),
            _option(
              context,
              'local',
              l10n.speakerStorageLocal,
              Icons.phone_android_outlined,
            ),
            _option(
              context,
              'both',
              l10n.speakerStorageBoth,
              Icons.cloud_sync_outlined,
            ),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          key: const Key('speaker-storage-cancel'),
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.actionCancel),
        ),
        FilledButton(
          key: const Key('speaker-storage-save'),
          onPressed: () => Navigator.of(context).pop(_selected),
          child: Text(l10n.actionSave),
        ),
      ],
    );
  }
}
