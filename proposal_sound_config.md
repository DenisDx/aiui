# Sound configuration: device selection + test

Status: completed (T59, 2026-12-12)
Approval: user instruction 2026-12-12 (gear icon on the mic panel + a Sound tab in Settings; device lists for playback/recording; test buttons "если несложно")

## Scope and requirements

Add device selection and a live test for the microphone/speaker, surfaced in two places with the
SAME content: a gear icon on the microphone panel, and a "Sound" tab in Settings at the first level
(basic mode). This also addresses "the microphone stopped working" (the user can pick the right
device and verify it) by exposing every capture/playback device and a test.

- A **sound-config surface** lists all playback devices and all recording devices, lets the user
  select one of each (persisted), and offers a **test** for each: play a short tone to the selected
  speaker, and show a live microphone level (reusing the existing `audio_level`/`live_audio_analysis`).
- Content is identical whether opened from the mic-panel gear icon or the Settings "Sound" tab.

## Design

- **Device enumeration** — add `Future<List<AudioDevice>> enumerateDevices()` to
  `PlatformAudioBackend` (`AudioDevice {id, label, kind: capture|playback, isDefault}`). Web:
  `navigator.mediaDevices.enumerateDevices()` (+ optional `ondevicechange` to refresh); native/stub
  return an empty list (unavailable). Add `deviceId` to `AudioCaptureRequest` (optional; empty = the
  platform default) so `getUserMedia` can use an `exact` device constraint, and a playback device id
  the Web backend applies via `AudioContext.setSinkId` (fallback to the default destination).
- **Persistence** — two `audio` config fields `capture_device_id` / `playback_device_id` (string,
  empty = default), read by `NodeSoundDevice` when opening capture/playback.
- **UI** — a shared `SoundConfigView` (playback list, recording list, test buttons) embedded in
  (a) a dialog opened from a gear icon on the recording panel, and (b) a Settings "Sound" tab at the
  basic level. The test buttons: "Test speaker" plays a short beep; "Test microphone" shows the live
  level meter while held/open.

## Implementation plan

- [x] `PlatformAudioBackend.enumerateDevices` + `AudioDevice`; capture `deviceId`; playback device id (`setPlaybackDevice`).
- [x] Web backend: `enumerateDevices`, `getUserMedia` `deviceId` constraint, `setSinkId`; stub: empty.
- [x] `audio.capture_device_id` / `audio.playback_device_id` config + `NodeSoundDevice` wiring.
- [x] `SoundConfigView` + gear icon on the recording panel + Settings "Sound" tab (basic mode).
- [x] l10n (5 locales) + tests (fake-backend enumeration, selection persistence, the two entry points).

## Acceptance and verification

- `flutter analyze` clean; `flutter test` green; `flutter build web --debug` OK.
- The device lists render from the backend; selecting persists; the test buttons work (tone + level).
