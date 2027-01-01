#!/bin/sh
set -eu
cd "$(dirname "$0")"
version=1.0.0
build=.blood/build
mkdir -p "$build"
export TMPDIR="$PWD/$build"
blood build --offline -o "$build/BloodPad"
stage=$(mktemp -d "$build/package.XXXXXX")
app="$stage/BloodPad.app"
resources="$app/Contents/Resources"
mkdir -p "$resources" "$app/Contents/MacOS"
install -m 755 "$build/BloodPad" "$app/Contents/MacOS/BloodPad"
for name in ruby classic ruby-solid classic-solid; do
    src="Assets/$name.png"
    cp "$src" "$resources/$name.png"
    setdir="$stage/$name.iconset"
    mkdir "$setdir"
    for size in 16 32 128 256 512; do
        sips -z "$size" "$size" "$src" --out "$setdir/icon_${size}x${size}.png" >/dev/null
        double=$((size * 2))
        sips -z "$double" "$double" "$src" --out "$setdir/icon_${size}x${size}@2x.png" >/dev/null
    done
    iconutil -c icns "$setdir" -o "$resources/$name.icns"
done
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleDevelopmentRegion</key><string>de</string>
<key>CFBundleLocalizations</key><array><string>de</string><string>en</string></array>
<key>CFBundleName</key><string>BloodPad</string>
<key>CFBundleExecutable</key><string>BloodPad</string>
<key>CFBundleIdentifier</key><string>local.bloodpad.launcher</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleIconFile</key><string>ruby.icns</string>
<key>CFBundleShortVersionString</key><string>$version</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMultipleInstancesProhibited</key><true/>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
plutil -lint "$app/Contents/Info.plist"
codesign --force --sign - --timestamp=none "$app"
codesign --verify --strict --verbose "$app"
if [ -e "$build/BloodPad.app" ]; then
    mv "$build/BloodPad.app" "$stage/previous.app"
fi
mv "$app" "$build/BloodPad.app"
printf '%s\n' "$build/BloodPad.app"
