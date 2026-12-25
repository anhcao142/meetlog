#!/bin/bash
set -euo pipefail

version=0.1.0

cd "$(dirname "$0")/.."

swift build -c release
binaries=$(swift build -c release --show-bin-path)
app=build/Meetlog.app

rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$binaries/Meetlog" "$app/Contents/MacOS/Meetlog"
cp assets/Meetlog.icns assets/menubar-*.png "$app/Contents/Resources/"

cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>Meetlog</string>
    <key>CFBundleIconFile</key>
    <string>Meetlog</string>
    <key>CFBundleIdentifier</key>
    <string>io.github.anhcao142.meetlog</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>Meetlog</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>$version</string>
    <key>CFBundleVersion</key>
    <string>$version</string>
    <key>LSMinimumSystemVersion</key>
    <string>26.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSAudioCaptureUsageDescription</key>
    <string>Meetlog records the sound of your meeting app to write down what the other people say. The sound stays on this Mac and is deleted after the text is saved.</string>
    <key>NSCalendarsFullAccessUsageDescription</key>
    <string>Meetlog reads your meetings to name the transcripts, find their company and show the name of a meeting in a notification. It never changes your calendar.</string>
    <key>NSMicrophoneUsageDescription</key>
    <string>Meetlog records your microphone during a meeting to write down what you say. The sound stays on this Mac and is deleted after the text is saved.</string>
</dict>
</plist>
PLIST

certificate=${MEETLOG_CERTIFICATE:-}
if [[ -n "$certificate" ]]; then
    codesign --force --sign "$certificate" "$app"
    echo "Built $app"
else
    codesign --force --sign - "$app"
    echo "Built $app, signed ad hoc. macOS will ask for the permissions again after each build."
fi
