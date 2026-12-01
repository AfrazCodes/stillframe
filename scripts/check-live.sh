#!/bin/bash
# Opt-in live capture only. Never run from CI.
set -euo pipefail
cd "$(dirname "$0")/.."
printf 'This test records your main display for 15 seconds (no microphone).\nUse non-sensitive screen content and zoom in/out during capture.\n'
mkdir -p build/diagnostics
swiftc -swift-version 5 -parse-as-library -target "$(uname -m)-apple-macos15.0" \
  Sources/Stillframe/RecordingOptions.swift Sources/Stillframe/StreamMovieWriter.swift \
  Sources/Stillframe/Recorder.swift Tests/LiveZoomCheck.swift -o build/diagnostics/live-zoom-check
build/diagnostics/live-zoom-check
