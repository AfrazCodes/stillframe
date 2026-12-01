# Releasing Stillframe

## Publish the source

1. Run the build and automated checks in `CONTRIBUTING.md`; perform the live Zoom/audio checks on the release build.
2. Update `CFBundleShortVersionString` and increment `CFBundleVersion` in `Sources/Stillframe/Info.plist`. The UI reads the version from the bundle. Update `CHANGELOG.md`.
3. Review `git status --short` and the diff. Include source, shared Xcode project files, scripts, tests, documentation, and `.github`. Exclude `build`, `dist`, recordings, diagnostic images, local Xcode state, and signing material.
4. Push to your GitHub repository and confirm the build workflow passes. Create a release tag matching the app version, such as `v1.0.0`.
5. GitHub generates source archives for tags. To create a local source-only ZIP before uploading, run `./scripts/package-source.py`. It uses an explicit file allowlist and preserves script executable permissions. Inspect the resulting ZIP before publishing.

The repository is self-contained and does not require account credentials or a configured remote to build.

## Distribute a downloadable app

`./scripts/build.sh --release` produces a universal Apple Silicon/Intel local build with ad-hoc signing. **Do not describe this as a Developer ID-signed or notarized download.**

For a public app download, select your developer team in Xcode, archive the Release scheme, and distribute with Developer ID signing and notarization. Keep signing certificates and authentication material out of the repository. Review the notary result, staple the ticket, and test the exported app on a separate Mac before attaching it to a GitHub Release.

Apple’s current distribution instructions:

- [Signing Mac Software with Developer ID](https://developer.apple.com/developer-id/)
- [Notarizing macOS software before distribution](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution)

The repository does not automatically publish releases, upload to Apple, or submit to the Mac App Store. Store distribution additionally needs its own signing, listing assets, and review process.
