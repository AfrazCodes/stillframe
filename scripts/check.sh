#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/checks
swiftc Sources/Stillframe/RecordingOptions.swift Tests/ResolutionChecks.swift -o build/checks/resolution-checks
build/checks/resolution-checks
plutil -lint Sources/Stillframe/Info.plist Sources/Stillframe/Stillframe.entitlements Stillframe.xcodeproj/project.pbxproj
