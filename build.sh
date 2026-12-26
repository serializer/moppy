#!/bin/zsh
# Builds Tidy and installs it in ~/Applications.
set -e
cd "${0:a:h}"
swift build -c release
A=dist/Tidy.app
mkdir -p $A/Contents/MacOS $A/Contents/Resources ~/Applications
cp .build/release/Tidy $A/Contents/MacOS/Tidy
.build/release/Tidy --iconset dist/Tidy.iconset
iconutil -c icns dist/Tidy.iconset -o $A/Contents/Resources/Tidy.icns
cat > $A/Contents/Info.plist <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.tidy.mac</string>
<key>CFBundleName</key><string>Tidy</string>
<key>CFBundleExecutable</key><string>Tidy</string>
<key>CFBundleIconFile</key><string>Tidy</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.1</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><true/>
<key>UTExportedTypeDeclarations</key><array><dict>
<key>UTTypeIdentifier</key><string>local.tidy.rules</string>
<key>UTTypeDescription</key><string>Tidy rules</string>
<key>UTTypeConformsTo</key><array><string>public.json</string></array>
<key>UTTypeTagSpecification</key><dict><key>public.filename-extension</key><array><string>tidyrules</string></array></dict>
</dict></array>
<key>CFBundleDocumentTypes</key><array><dict>
<key>CFBundleTypeName</key><string>Tidy rules</string>
<key>CFBundleTypeRole</key><string>Editor</string>
<key>LSHandlerRank</key><string>Owner</string>
<key>LSItemContentTypes</key><array><string>local.tidy.rules</string></array>
</dict></array>
<key>NSAppleEventsUsageDescription</key><string>Tidy checks which Chrome tabs you use, and closes old ones when you ask.</string>
</dict></plist>
P
codesign --force -s - $A
ditto $A ~/Applications/Tidy.app
echo "Installed ~/Applications/Tidy.app"
