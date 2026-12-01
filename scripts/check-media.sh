#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/checks
swiftc -swift-version 5 -parse-as-library -target "$(uname -m)-apple-macos15.0" \
  Sources/Stillframe/RecordingOptions.swift Sources/Stillframe/StreamMovieWriter.swift \
  Tests/StreamMovieWriterChecks.swift -o build/checks/writer-checks
build/checks/writer-checks
