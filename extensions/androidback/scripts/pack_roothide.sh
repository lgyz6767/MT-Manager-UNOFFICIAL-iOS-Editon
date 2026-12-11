#!/bin/bash
# roothide 版打包：rootful 布局（无 /var/jb 前缀，roothide dpkg 自动重定向到随机 jbroot）
set -e
cd "$(dirname "$0")/.."
VER=$(grep '^Version:' control | awk '{print $2}')
NAME=$(grep '^Package:' control | awk '{print $2}')

ROOT=/tmp/ab-roothide
rm -rf "$ROOT"
mkdir -p "$ROOT/DEBIAN" \
         "$ROOT/Library/MobileSubstrate/DynamicLibraries" \
         "$ROOT/Library/PreferenceBundles" \
         "$ROOT/Library/PreferenceLoader/Preferences"

SRC=.theos/_/var/jb
[ -d "$SRC/Library/MobileSubstrate/DynamicLibraries" ] || { echo "缺少编译产物，先编译"; exit 1; }

cp "$SRC/Library/MobileSubstrate/DynamicLibraries/AndroidBack.dylib" "$ROOT/Library/MobileSubstrate/DynamicLibraries/"
cp "$SRC/Library/MobileSubstrate/DynamicLibraries/AndroidBack.plist" "$ROOT/Library/MobileSubstrate/DynamicLibraries/"
cp -R "$SRC/Library/PreferenceBundles/AndroidBackPrefs.bundle" "$ROOT/Library/PreferenceBundles/"
cp "$SRC/Library/PreferenceLoader/Preferences/AndroidBack.plist" "$ROOT/Library/PreferenceLoader/Preferences/"

cat > "$ROOT/DEBIAN/control" <<EOF
Package: ${NAME}.roothide
Name: AndroidBack
Version: ${VER}
Architecture: iphoneos-arm64
Description: Android-style edge back indicator with wave + side-swipe back (rootHide build)
Maintainer: lgyz
Author: lgyz
Section: Tweaks
Depends: ellekit, firmware (>= 15.0), firmware (<= 15.9)
TheosPackage-Scheme: roothide
EOF

mkdir -p packages
OUT="packages/${NAME}.roothide_${VER}_iphoneos-arm64.deb"
dpkg-deb -Zgzip -b "$ROOT" "$OUT" >/dev/null
echo "built: $OUT"
