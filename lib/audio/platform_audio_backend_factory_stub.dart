/// Non-Web audio backend selection.
library;

import 'platform_audio_backend.dart';
import 'platform_audio_backend_stub.dart';

/// Creates the explicit unavailable backend.
PlatformAudioBackend createPlatformAudioBackend() =>
    const UnavailablePlatformAudioBackend();
