# Privacy

Stillframe processes screen and audio capture locally on your Mac.

- No accounts, analytics, telemetry, advertising, cloud uploads, or application network requests.
- Screen Recording permission is used to capture the display you select and optional system audio.
- Microphone permission is requested only when you select a microphone and start recording.
- Videos are written to the folder you choose. That folder may be synchronized by another service you configured; Stillframe itself does not upload files.
- The app stores a security-scoped bookmark in its local preferences so it can reopen your chosen folder.
- When both audio sources are enabled in full-screen mode, temporary MOV and M4A files are created in that folder. They are removed after successful finalization and retained if finalization fails.
- The pointer’s image and position are sampled during recording for the optional pointer overlay; no separate pointer history is persisted.

You control the saved files and can delete them using Finder. Revoke screen or microphone access in macOS System Settings → Privacy & Security.

The optional developer live test records screen content to the ignored local build directory. Automated synthetic tests do not access the screen or microphone.
