#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
configuration=Debug
build_options=()
case "${1:-}" in
  "") ;;
  --release) configuration=Release; build_options+=("ARCHS=arm64 x86_64" "ONLY_ACTIVE_ARCH=NO") ;;
  *) printf 'Usage: %s [--release]\n' "$0" >&2; exit 2 ;;
esac
if [ "$#" -gt 1 ]; then printf 'Usage: %s [--release]\n' "$0" >&2; exit 2; fi
xcodebuild -project Stillframe.xcodeproj -scheme Stillframe -configuration "$configuration" \
  -derivedDataPath build CODE_SIGN_IDENTITY=- CODE_SIGNING_ALLOWED=YES \
  "${build_options[@]+${build_options[@]}}" build
printf '\nApp: %s/build/Build/Products/%s/Stillframe.app\n' "$PWD" "$configuration"
