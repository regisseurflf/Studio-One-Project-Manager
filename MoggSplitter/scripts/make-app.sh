#!/usr/bin/env bash
# Compile l'app en release et assemble build/MoggSplitter.app (macOS 13+, Xcode ou Command Line Tools).
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release --product MoggSplitter
bin="$(swift build -c release --show-bin-path)/MoggSplitter"
app="build/MoggSplitter.app"
rm -rf "$app"; mkdir -p "$app/Contents/MacOS"
cp "$bin" "$app/Contents/MacOS/MoggSplitter"
cat > "$app/Contents/Info.plist" <<'PL'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>MoggSplitter</string>
  <key>CFBundleDisplayName</key><string>MoggSplitter</string>
  <key>CFBundleIdentifier</key><string>local.moggsplitter</string>
  <key>CFBundleExecutable</key><string>MoggSplitter</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>NSHighResolutionCapable</key><true/>
</dict></plist>
PL
codesign --force --deep --sign - "$app" >/dev/null 2>&1 || echo "avertissement : signature ad hoc impossible"
echo "OK : $app"
