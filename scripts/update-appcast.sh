#!/bin/bash
# Adds a release to docs/appcast.xml, or replaces the entry of the same version.
# usage: scripts/update-appcast.sh [--unsigned] <version> <dmg-path>
#   SPARKLE_DIR      unpacked Sparkle with bin/sign_update (default: the copy on Predator)
#   SPARKLE_ACCOUNT  Keychain account of the signing key (default BloodPad)
# The private key stays in the macOS Keychain; this script never reads or prints it. BloodPad refuses
# updates without a valid signature, so an unsigned entry needs --unsigned. Uploads and publishes nothing.
set -euo pipefail
die() { echo "update-appcast: $*" >&2; exit 1; }
unsigned=0
if [[ ${1:-} == --unsigned ]]; then unsigned=1; shift; fi
[[ $# -eq 2 ]] || die "usage: scripts/update-appcast.sh [--unsigned] <version> <dmg-path>"
version=$1
[[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "version must look like 1.2.3, not $version"
[[ -f $2 ]] || die "no file $2"
dmg=$(cd "$(dirname "$2")" && pwd)/$(basename "$2")
[[ $(basename "$dmg") == "BloodPad-$version-macOS.dmg" ]] || die "the release asset must be named BloodPad-$version-macOS.dmg"
cd "$(dirname "${BASH_SOURCE[0]}")/.."
bin=${SPARKLE_DIR:-/Volumes/Predator/Developer/BloodPad/Sparkle/2.11.2}/bin
account=${SPARKLE_ACCOUNT:-BloodPad}

signature=
if ((unsigned)); then
  echo "update-appcast: WARNING unsigned entry, BloodPad will refuse this update" >&2
else
  [[ -x $bin/sign_update && -x $bin/generate_keys ]] || die "no Sparkle tools in $bin, set SPARKLE_DIR or use --unsigned"
  key=$("$bin/generate_keys" --account "$account" -p) || die "no signing key for account $account in the Keychain"
  grep -qF "<key>SUPublicEDKey</key><string>$key</string>" bundle.sh || die "the Keychain key does not match SUPublicEDKey in bundle.sh"
  signature=$("$bin/sign_update" --account "$account" -p "$dmg") || die "signing failed"
  "$bin/sign_update" --account "$account" --verify "$dmg" "$signature" >/dev/null || die "the new signature is not valid"
fi

/usr/bin/python3 -I - docs/appcast.xml "$version" "$(stat -f %z "$dmg")" "$signature" <<'PY'
import os, sys
import xml.etree.ElementTree as ET
from email.utils import formatdate

path, version, length, signature = sys.argv[1:]
ns = "http://www.andymatuschak.org/xml-namespaces/sparkle"
s = "{%s}" % ns
ET.register_namespace("sparkle", ns)
tree = ET.parse(path)
channel = tree.getroot().find("channel")
release = "https://github.com/enrzh/BloodPad/releases"

date = formatdate(usegmt=True)
for old in channel.findall("item"):
    if old.find("enclosure").get(s + "version") == version:
        date = old.findtext("pubDate") or date
        channel.remove(old)

item = ET.Element("item")
def add(tag, text):
    ET.SubElement(item, tag).text = text
add("title", "BloodPad " + version)
add("pubDate", date)
add("link", "%s/tag/v%s" % (release, version))
add("description", '<p><a href="%s/tag/v%s">What\'s new in BloodPad %s</a></p>' % (release, version, version))
add(s + "minimumSystemVersion", "15.0")
add(s + "hardwareRequirements", "arm64")
enclosure = ET.SubElement(item, "enclosure", {
    "url": "%s/download/v%s/BloodPad-%s-macOS.dmg" % (release, version, version),
    s + "version": version,
    s + "shortVersionString": version,
    "length": length,
    "type": "application/octet-stream",
})
if signature:
    enclosure.set(s + "edSignature", signature)

items = channel.findall("item") + [item]
for old in items[:-1]:
    channel.remove(old)
items.sort(key=lambda i: [int(n) for n in i.find("enclosure").get(s + "version").split(".")], reverse=True)
channel.extend(items)
ET.indent(tree, "  ")
tree.write(path + ".new", encoding="utf-8", xml_declaration=True)
with open(path + ".new", "a") as out:
    out.write("\n")
os.replace(path + ".new", path)
PY
echo "update-appcast: $version in docs/appcast.xml"
