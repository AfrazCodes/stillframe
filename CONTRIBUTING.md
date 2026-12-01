# Contributing to Stillframe

Bug reports, accessibility feedback, and focused pull requests are welcome.

## Local setup

Use macOS 15+ with Xcode 16+. Open `Stillframe.xcodeproj`, or run:

```sh
./scripts/build.sh
./scripts/check.sh
./scripts/check-media.sh
```

No dependency installation is required. The scripts use the Xcode selected by `xcode-select`; choose the full Xcode installation if command-line tools alone are selected.

## Making changes

- Keep the interface simple, keyboard-accessible, and readable with large text and Accessibility Zoom.
- Preserve the App Sandbox and user-selected folder access.
- Keep capture processing on the writer queue and UI state on the main actor.
- Do not enable ScreenCaptureKit’s built-in cursor capture in full-screen mode. It reproduced unwanted magnification on the validated system.
- Include tests that exercise changed media behavior, and describe manual checks in your pull request.
- Keep recordings, personal screenshots, signing identities, credentials, and local build products out of commits and issue attachments.

## Manual recording checks

For capture changes, verify both Zoom modes and both pointer settings. Test zooming in, panning, zooming out, app switching, and pointer movement on a static desktop. Confirm that full-screen mode retains all four screen corners and that the pointer has the correct size and location.

Check no audio, microphone only, system audio only, and both sources. Play the delivered MP4 and check audio synchronization. Test folder selection, remembered-folder access after relaunch, denied permissions, display or microphone disconnection, stop/save behavior, and a longer recording. Record the macOS version, architecture, display scaling, and Zoom style in the PR.

An optional live test uses the actual recorder implementation:

```sh
./scripts/check-live.sh
```

**This explicitly records your main display for 15 seconds**, with a software pointer and no microphone. It requires existing Screen Recording permission and writes the MP4 and sampled frames under `build/diagnostics`. Use a desktop with non-sensitive content. It is never run by CI. Inspect the video while using Accessibility Zoom; successful encoding alone does not establish Zoom independence.

## Reporting issues

Use the bug-report template. Include reproduction steps and configuration details. Prefer a sample with a blank document or test desktop rather than private screen contents.

Contributions are made under the repository’s MIT license.
