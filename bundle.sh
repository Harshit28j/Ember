#!/bin/sh
set -eu
cd "$(dirname "$0")"
[ -f .runtime/build/bin/libmtmd.dylib ] || sh runtime.sh
sh ember/native/build.sh
(cd ember && ../.blood/bin/blood build --release --opt z --lto full)
stage=$(mktemp -d)
app="$stage/Ember.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp ember/Ember.icns "$app"/Contents/Resources/
cp ember/ember "$app"/Contents/MacOS/Ember.next
mv -f "$app"/Contents/MacOS/Ember.next "$app"/Contents/MacOS/Ember
cat > "$app"/Contents/Info.plist <<'PLIST'
<plist version="1.0"><dict>
<key>CFBundleDocumentTypes</key><array><dict>
<key>CFBundleTypeName</key><string>GGUF model</string>
<key>CFBundleTypeRole</key><string>Viewer</string>
<key>LSHandlerRank</key><string>Alternate</string>
<key>CFBundleTypeExtensions</key><array><string>gguf</string></array>
</dict></array>
<key>CFBundleExecutable</key><string>Ember</string>
<key>CFBundleIdentifier</key><string>local.blood.ember</string>
<key>CFBundleVersion</key><string>3</string>
<key>LSMinimumSystemVersion</key><string>15.0</string>
<key>CFBundleShortVersionString</key><string>1.0.0</string>
<key>CFBundleIconFile</key><string>Ember.icns</string>
<key>CFBundleName</key><string>Ember</string>
<key>CFBundlePackageType</key><string>APPL</string>
</dict></plist>
PLIST
cp LICENSE "$app/Contents/Resources/Ember-LICENSE.txt"
python3 package-runtime.py "$app"
ditto -c -k --norsrc --keepParent "$app" Ember-arm64.zip
mkdir -p "$stage/volume"
ditto "$app" "$stage/volume/Ember.app"
ln -s /Applications "$stage/volume/Applications"
hdiutil create -ov -volname Ember -srcfolder "$stage/volume" -format UDZO Ember-arm64.dmg
shasum -a 256 Ember-arm64.dmg Ember-arm64.zip > SHA256SUMS.txt
if [ -d Ember.app ]; then mv Ember.app "$stage/previous.app"; fi
ditto "$app" Ember.app
touch Ember.app
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$PWD/Ember.app"
if xattr -p com.apple.FinderInfo Ember.app >/dev/null 2>&1; then
    xattr -d com.apple.FinderInfo Ember.app
fi
codesign --verify --deep --strict Ember.app
