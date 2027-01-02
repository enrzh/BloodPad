#!/bin/sh
set -eu
cd "$(dirname "$0")"
version=1.3.3
# Sparkle is not in Git, see "Build from source" in the README.
sparkle_version=2.11.2
sparkle=${SPARKLE_DIR:-/Volumes/Predator/Developer/BloodPad/Sparkle/$sparkle_version}
build=.blood/build
found=$(plutil -extract CFBundleShortVersionString raw "$sparkle/Sparkle.framework/Resources/Info.plist" 2>/dev/null) || found=none
if [ "$found" != "$sparkle_version" ]; then
    echo "bundle: needs Sparkle $sparkle_version in $sparkle (found: $found), set SPARKLE_DIR" >&2
    exit 1
fi
mkdir -p "$build"
export TMPDIR="$PWD/$build"
# Optimised for size across the whole program. Measured to be as fast per frame as the default.
blood build --offline --opt s --lto full -o "$build/BloodPad"
stage=$(mktemp -d "$build/package.XXXXXX")
app="$stage/BloodPad.app"
resources="$app/Contents/Resources"
mkdir -p "$resources" "$app/Contents/MacOS"
install -m 755 "$build/BloodPad" "$app/Contents/MacOS/BloodPad"
strip -x "$app/Contents/MacOS/BloodPad"
# BloodPad shows its four icons at 256 pixels at most.
for name in ruby classic ruby-solid classic-solid; do
    sips -z 256 256 "Assets/$name.png" --out "$resources/$name.png" >/dev/null
done
# The Finder needs one icon set. 512 pixels at 2x is the original.
setdir="$stage/ruby.iconset"
mkdir "$setdir"
for size in 16 32 128 256 512; do
    sips -z "$size" "$size" Assets/ruby.png --out "$setdir/icon_${size}x${size}.png" >/dev/null
done
sips -z 64 64 Assets/ruby.png --out "$setdir/icon_32x32@2x.png" >/dev/null
sips -z 1024 1024 Assets/ruby.png --out "$setdir/icon_512x512@2x.png" >/dev/null
iconutil -c icns "$setdir" -o "$resources/ruby.icns"
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleDevelopmentRegion</key><string>en</string>
<key>CFBundleLocalizations</key><array><string>en</string><string>de</string></array>
<key>CFBundleName</key><string>BloodPad</string>
<key>CFBundleExecutable</key><string>BloodPad</string>
<key>CFBundleIdentifier</key><string>local.bloodpad.launcher</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleIconFile</key><string>ruby.icns</string>
<key>CFBundleShortVersionString</key><string>$version</string>
<key>CFBundleVersion</key><string>$version</string>
<key>LSMultipleInstancesProhibited</key><true/>
<key>NSHighResolutionCapable</key><true/>
<key>SUFeedURL</key><string>https://enrzh.github.io/BloodPad/appcast.xml</string>
<key>SUPublicEDKey</key><string>3Qv7rb/RZDv3i0vGSS9mhH4lc1oRxNO78R0putQ5gto=</string>
<key>SUEnableAutomaticChecks</key><true/>
<key>SUAllowsAutomaticUpdates</key><false/>
<key>SUAutomaticallyUpdate</key><false/>
</dict></plist>
PLIST
plutil -lint "$app/Contents/Info.plist"
# The XPC services are only for sandboxed apps, the headers only for building.
framework="$app/Contents/Frameworks/Sparkle.framework"
mkdir "$app/Contents/Frameworks"
ditto "$sparkle/Sparkle.framework" "$framework"
for name in XPCServices Headers PrivateHeaders Modules; do
    rm -rf "$framework/$name" "$framework/Versions/B/$name"
done
# BloodPad speaks English (Base) and German, so Sparkle never shows another language.
for folder in "$framework/Versions/B/Resources"/*.lproj; do
    case "${folder##*/}" in
        Base.lproj|en.lproj|de.lproj) ;;
        *) rm -rf "$folder" ;;
    esac
done
# BloodPad itself runs on Apple silicon only.
for part in Sparkle Autoupdate Updater.app/Contents/MacOS/Updater; do
    file="$framework/Versions/B/$part"
    if [ "$(lipo -archs "$file")" != arm64 ]; then
        lipo -thin arm64 "$file" -output "$stage/thin"
        cat "$stage/thin" > "$file"
    fi
done
cp "$sparkle/LICENSE" "$resources/Sparkle-LICENSE.txt"
# Sign from the inside out.
for part in "$framework/Versions/B/Autoupdate" "$framework/Versions/B/Updater.app" "$framework" "$app"; do
    codesign --force --sign - --timestamp=none "$part"
done
codesign --verify --deep --strict --verbose "$app"
if [ -e "$build/BloodPad.app" ]; then
    mv "$build/BloodPad.app" "$stage/previous.app"
fi
mv "$app" "$build/BloodPad.app"
printf '%s\n' "$build/BloodPad.app"
