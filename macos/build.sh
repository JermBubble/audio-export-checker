#!/bin/bash
set -euo pipefail
project_dir="$(cd "$(dirname "$0")/.." && pwd)"
build_dir="${TMPDIR:-/tmp}/audio-export-checker-build"
mkdir -p "$build_dir/module-cache"
app_path="$project_dir/Audio Export Checker.app"
mkdir -p "$app_path/Contents/MacOS" "$app_path/Contents/Resources"
for architecture in arm64 x86_64; do
  xcrun swiftc -swift-version 5 -O -target "${architecture}-apple-macosx12.0" \
    -module-cache-path "$build_dir/module-cache" \
    "$project_dir/macos/AudioInspector.swift" "$project_dir/macos/App.swift" \
    -o "$build_dir/AudioExportChecker-$architecture"
done
lipo -create "$build_dir/AudioExportChecker-arm64" "$build_dir/AudioExportChecker-x86_64" \
  -output "$app_path/Contents/MacOS/AudioExportChecker"
cp "$project_dir/macos/Info.plist" "$app_path/Contents/Info.plist"
cp "$project_dir/examples/demo_48k_24bit_stereo.wav" "$app_path/Contents/Resources/"
xcrun swift -module-cache-path "$build_dir/module-cache" "$project_dir/macos/Icon.swift" "$build_dir/AppIcon.iconset"
cp "$build_dir/AppIcon.icns" "$app_path/Contents/Resources/AppIcon.icns"
codesign --force --sign - "$app_path"
printf 'Built: %s\n' "$app_path"
