#!/bin/zsh
# Builds Tidy and installs it in ~/Applications.
set -e
cd "${0:a:h}"
swift build -c release
A=dist/Tidy.app
mkdir -p $A/Contents/MacOS ~/Applications
cp .build/release/Tidy $A/Contents/MacOS/Tidy
cat > $A/Contents/Info.plist <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.tidy.mac</string>
<key>CFBundleName</key><string>Tidy</string>
<key>CFBundleExecutable</key><string>Tidy</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.1</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><true/>
</dict></plist>
P
codesign --force -s - $A
ditto $A ~/Applications/Tidy.app
echo "Installed ~/Applications/Tidy.app"
