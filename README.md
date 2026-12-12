# Stillframe

**Zoom for yourself. Keep the whole screen for your viewers.**

Stillframe is a native macOS screen recorder for people who use Accessibility Zoom. Record a clear, full-resolution desktop while zooming in and out to work comfortably. Your video stays at full-screen scale, with an optional visible pointer.

Recordings are saved locally. No account, server, analytics, or upload service is involved.

[Watch the related video on YouTube](https://youtu.be/uKirBJU6UG8).

![Stillframe app showing display, resolution, frame rate, codec, audio, and save-folder controls](docs/images/stillframe.png)

*The screenshot shows standard capture mode. Turn on **Keep the entire screen** to keep Accessibility Zoom out of your recording.*

## Features

- Full-display recording with an option to keep Accessibility Zoom out of the video.
- Native Retina resolution, or aspect-preserving limits of 4K and 1080p.
- 30 or 60 fps capture; HEVC or H.264 encoding.
- Microphone selection and optional Mac system audio, mixed into one audio track.
- Your choice of save folder, remembered between launches.
- MP4 output, recording timer, menu-bar stop control, and Finder reveal.
- Keyboard shortcut: **Command–Shift–R** when Stillframe is active.

## Requirements

- **macOS 15 or later.**
- **Xcode 16 or later** with its command-line tools to build from source.
- Apple Silicon or Intel Mac. The Release build includes both architectures; live Accessibility Zoom validation has been performed on Apple Silicon with macOS 27.2.1. Other versions, display configurations, and Zoom styles need additional testing.

## Build and install

Download the source using GitHub’s **Code → Download ZIP**, or clone this repository, then open Terminal in the project folder:

```sh
./scripts/build.sh --release
open build/Build/Products/Release/Stillframe.app
```

You can copy the built app to Applications. Quit an older copy before opening the new one.

Alternatively, open `Stillframe.xcodeproj`, select the **Stillframe** scheme and **My Mac**, and Run. There are no third-party dependencies or package-install steps.

The script signs the local build ad hoc, so an Apple developer account is not required. This is a source-build installation path; an ad-hoc build is not a notarized public download. Rebuilding or moving the app can cause macOS to request screen-recording permission again. Developers can select their own signing team in Xcode for a more stable development identity.

## How to use Stillframe

1. Choose a save folder and the display to record.
2. Leave **Keep the entire screen** on to keep the saved video unzoomed.
3. Choose resolution, frame rate, codec, microphone, and system audio.
4. Click **Start Recording** and grant the requested macOS permissions.
5. Use Accessibility Zoom normally. Stop from the app or its menu-bar control.
6. Wait for **Recording saved**, then choose **Show saved recording in Finder**.

Screen access is managed in **System Settings → Privacy & Security → Screen & System Audio Recording** (the name varies by macOS version). Microphone access is under **Microphone**. Reopen Stillframe if macOS asks you to.

Use headphones when recording microphone and system audio together to avoid echo. A short test recording is a good way to check your chosen input and Zoom style before a longer session.

## How the Zoom option works

Including the system cursor in a ScreenCaptureKit stream can also include the Accessibility Zoom transform. Stillframe’s full-screen mode disables system cursor capture, records the unzoomed desktop, and draws the pointer separately in desktop coordinates. This uses public macOS APIs and does not change your accessibility settings.

Turning **Keep the entire screen** off selects standard macOS recording. Zoom behavior in that mode depends on macOS and whether pointer capture is enabled; it is not a guaranteed “follow Zoom” mode.

See [capture architecture](docs/ARCHITECTURE.md) for implementation details and the regression test.

## Current limits

- Records one entire display at a time; no region selection, pause/resume, webcam overlay, or editor.
- Frame rates depend on hardware, display activity, and system load. H.264 at very large native resolutions may require choosing 4K or 1080p.
- Dual-source audio is mixed at 50% gain per source to provide headroom. Finishing these recordings takes an additional audio-processing step; the video is not re-encoded.
- Intermediate audio/video files stay beside the destination until finalization succeeds. If finalization fails, they remain available for recovery. Automatic crash recovery is not implemented.
- Test other Zoom styles, external displays, and long recordings on your setup. The pointer falls back to an arrow if macOS does not expose the current cursor image.

## How it is built

Stillframe is written in **Swift**, with a **SwiftUI** interface and **AppKit** integration for macOS windows, folder selection, and cursor access. It uses Apple frameworks only, with no third-party dependencies.

- **ScreenCaptureKit** captures the selected display, system audio, and microphone. Standard recording uses `SCRecordingOutput`; full-screen mode processes the stream directly so Accessibility Zoom can stay out of the recording.
- **AVFoundation** encodes video and audio locally and combines microphone and system audio into the final MP4.
- **Core Image** draws the optional pointer separately onto unzoomed screen frames.
- **App Sandbox** and security-scoped bookmarks provide access to the save folder you select and remember that choice between launches.

The main source files are:

| File | Responsibility |
| --- | --- |
| [`StillframeApp.swift`](Sources/Stillframe/StillframeApp.swift) | App lifecycle, menu-bar controls, and keyboard shortcut |
| [`ContentView.swift`](Sources/Stillframe/ContentView.swift) | Recording settings and status interface |
| [`Recorder.swift`](Sources/Stillframe/Recorder.swift) | Permissions, capture setup, save-folder access, and start/stop lifecycle |
| [`StreamMovieWriter.swift`](Sources/Stillframe/StreamMovieWriter.swift) | Video encoding, audio mixing, timing, and pointer compositing |
| [`RecordingOptions.swift`](Sources/Stillframe/RecordingOptions.swift) | Display choices and output-resolution calculations |

The shared Xcode project builds the app. `scripts/build.sh` invokes `xcodebuild`; its `--release` option produces a universal Apple Silicon/Intel app. See [capture architecture](docs/ARCHITECTURE.md) for the recording pipeline and the reasoning behind the Zoom fix.

## Development and testing

```sh
./scripts/build.sh          # Debug build
./scripts/check.sh          # Resolution and project checks
./scripts/check-media.sh    # Synthetic video, audio, and pointer tests
```

The automated tests generate their own media and do not record your screen or microphone. GitHub Actions runs builds and these tests; interactive Zoom testing remains a separate check.

Read [CONTRIBUTING.md](CONTRIBUTING.md) for development and manual validation, [PRIVACY.md](PRIVACY.md) for local data handling, and [the release guide](docs/RELEASING.md) for publishing source or a signed Mac download.

## License

[MIT](LICENSE) © 2026 Afraz Siddiqui.
