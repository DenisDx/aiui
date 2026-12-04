/// Web audio backend selection.
library;

import 'platform_audio_backend.dart';
import 'platform_audio_backend_web.dart' as web;

/// Creates the browser capture/playback backend.
PlatformAudioBackend createPlatformAudioBackend() =>
    web.createPlatformAudioBackend();
