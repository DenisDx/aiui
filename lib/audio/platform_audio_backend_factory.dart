/// Platform selection for the real `sound_device` audio backend (step 7b-2).
///
/// Web builds use browser media capture and WebAudio; other targets use an
/// explicit unavailable stub. The choice is made at compile time through
/// conditional imports, so `dart:js_interop` never enters a native build. An
/// injected backend always wins at the composition root.
library;

import 'platform_audio_backend.dart';
import 'platform_audio_backend_factory_stub.dart'
    if (dart.library.js_interop) 'platform_audio_backend_factory_web.dart'
    as platform;

/// Creates the platform backend, or returns [override] when one is supplied.
PlatformAudioBackend createPlatformAudioBackend({
  PlatformAudioBackend? override,
}) => override ?? platform.createPlatformAudioBackend();
