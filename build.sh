#!/bin/zsh
# Builds Moppy and installs it in ~/Applications, or in the folder given. Extra arguments go to `swift build`.
VERSION=0.1.6
set -e
cd "${0:a:h}"
TO=${1:-~/Applications}
swift build -c release ${@:2}
BIN=$(swift build -c release ${@:2} --show-bin-path)
A=dist/Moppy.app
# Keeps this copy out of Spotlight, so only the installed one is found.
mkdir -p dist; touch dist/.metadata_never_index
mkdir -p $A/Contents/MacOS $A/Contents/Resources $TO
cp $BIN/Moppy $A/Contents/MacOS/Moppy
$BIN/Moppy --iconset dist/Moppy.iconset
iconutil -c icns dist/Moppy.iconset -o $A/Contents/Resources/Moppy.icns
cat > $A/Contents/Info.plist <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.moppy.mac</string>
<key>CFBundleName</key><string>Moppy</string>
<key>CFBundleExecutable</key><string>Moppy</string>
<key>CFBundleIconFile</key><string>Moppy</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$VERSION</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><true/>
<key>UTExportedTypeDeclarations</key><array><dict>
<key>UTTypeIdentifier</key><string>local.moppy.rules</string>
<key>UTTypeDescription</key><string>Moppy rules</string>
<key>UTTypeConformsTo</key><array><string>public.json</string></array>
<key>UTTypeTagSpecification</key><dict><key>public.filename-extension</key><array><string>moppyrules</string></array></dict>
</dict></array>
<key>CFBundleDocumentTypes</key><array><dict>
<key>CFBundleTypeName</key><string>Moppy rules</string>
<key>CFBundleTypeRole</key><string>Editor</string>
<key>LSHandlerRank</key><string>Owner</string>
<key>LSItemContentTypes</key><array><string>local.moppy.rules</string></array>
</dict></array>
<key>NSAppleEventsUsageDescription</key><string>Moppy checks which Chrome tabs you use, and closes old ones when you ask.</string>
</dict></plist>
P
codesign --force -s - $A
ditto $A $TO/Moppy.app
echo "Installed $TO/Moppy.app"
