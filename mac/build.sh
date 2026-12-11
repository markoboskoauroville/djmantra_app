#!/bin/sh
# DJ Mantra: built ONLY by GitHub Actions (.github/workflows/mac.yml, MANTRA_MANIFEST compile-on-github.md).
# Never run on the Mac. The Mac installs the release (TAKEOVER.md, Install).
set -e
cd "$(dirname "$0")"
V=$(sed -n 's/^let VERSION = \([0-9]*\)/\1/p' app/App.swift)
APP="build/DJ Mantra.app"
rm -rf build
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" build/AppIcon.iconset
./tools/check_one_title.sh
swiftc -O -swift-version 5 -parse-as-library -o "$APP/Contents/MacOS/DJ Mantra" app/*.swift \
  -framework AppKit -framework SwiftUI -framework AVFoundation -framework CoreMIDI
# the icon is FIXED (Marko, 11.12.2026): the turntable as it looked on 11.12.2026, icon/icon_1024.png, a picture, never drawn
# from the interface again; the skin may change, the icon stays (made once by icon/make_icon.py)
cp icon/icon_1024.png build/icon_1024.png
for s in 16 32 128 256 512; do
  sips -z $s $s build/icon_1024.png --out "build/AppIcon.iconset/icon_${s}x${s}.png" >/dev/null
  d=$((s * 2)); sips -z $d $d build/icon_1024.png --out "build/AppIcon.iconset/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns build/AppIcon.iconset -o "$APP/Contents/Resources/AppIcon.icns"
cp build/icon_1024.png "$APP/Contents/Resources/six_1024.png"
sed "s/__VERSION__/$V/g" Info.plist > "$APP/Contents/Info.plist"
codesign --force -s "${SIGN:-Mantra Apps}" "$APP"
echo "built $APP (v$V)"
if [ "${NO_INSTALL:-0}" = "1" ]; then echo "not installed (NO_INSTALL=1)"; exit 0; fi
echo "This script does not install: the Mac installs the GitHub release (TAKEOVER.md, Install)."
