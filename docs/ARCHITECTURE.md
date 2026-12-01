# Capture architecture

`Recorder` owns UI-facing state, permission requests, source selection, security-scoped folder access, and the capture lifecycle. `ContentView` and the menu-bar controls share that recorder.

## Full-screen mode

`SCStream` uses a full-display `SCContentFilter`. Its system cursor option is always disabled. Video, system audio, and microphone buffers are delivered on the serial `StreamMovieWriter.queue`.

`StreamMovieWriter` anchors the file timeline to the first complete video sample. It drops pre-roll audio and rejects non-monotonic timestamps. HEVC/H.264 video and AAC audio are encoded locally with `AVAssetWriter`. A final repeated frame preserves the duration of static or silent recordings.

When the pointer is enabled, a main-actor task samples `NSCursor.currentSystem` and the logical pointer location. `PointerRenderer` uses Core Image to composite it into the clean screen frame, accounting for hotspot, display origin, and output resolution. Pointer-only movement recomposes the last clean screen frame, avoiding stale cursor trails. The timer stops before finalization and on cleanup.

For two audio sources, the writer first creates a MOV with separate source tracks, mixes them into one M4A, then combines the encoded video and mixed audio into the final MP4 with passthrough video. Temporary files are deleted only after successful final export.

## Standard mode

`SCRecordingOutput` handles direct MP4 recording. The user’s pointer setting is passed through to ScreenCaptureKit. This mode follows the OS capture behavior; its Zoom behavior is not normalized by Stillframe.

## Accessibility Zoom regression

On the validated Apple Silicon / macOS 27.2.1 setup, a live comparison while Accessibility Zoom was active found:

| Capture configuration | Observed output |
| --- | --- |
| System cursor disabled | Full unzoomed desktop |
| System cursor enabled | Magnified/panned desktop |
| Different capture-resolution modes with cursor enabled | Magnification remained |

Switching the encoder did not solve the issue; disabling system cursor capture and compositing the pointer separately did. The corrected recorder was validated in a coordinated 15-second live capture and subsequently confirmed working in the app. This finding is an observed platform interaction, not an Apple guarantee across every OS version or Zoom style.

Do not use a successful build or synthetic media test as proof that a change preserves Zoom independence. Follow the manual checks in [CONTRIBUTING.md](../CONTRIBUTING.md).

## Tests

- `ResolutionChecks.swift`: aspect ratio, Retina dimensions, encoder-compatible sizes, and no upscaling.
- `StreamMovieWriterChecks.swift`: silent and microphone recording, mixed audio tones in one decoded track, timestamps, static-frame duration, codec and dimensions, pointer placement and movement, finalization, and empty capture rejection.
- `LiveZoomCheck.swift`: opt-in screen capture through the actual Recorder implementation; requires permission and manual visual inspection.
