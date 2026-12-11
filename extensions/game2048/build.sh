#!/bin/bash
set -e
SDK=/home/user/theos/sdks/iPhoneOS16.5.sdk
CLANG=/home/user/theos/toolchain/linux/iphone/bin/clang
cd "$(dirname "$0")"
"$CLANG" -arch arm64 -dynamiclib -fobjc-arc -target arm64-apple-ios15.0 -Wl,-platform_version,ios,15.0,15.0 \
  -isysroot "$SDK" -framework UIKit -framework Foundation -framework CoreGraphics \
  -undefined dynamic_lookup -Os -o MT2048Ext.dylib MT2048Ext.m
LDID=${LDID:-/home/user/ios-toolchain/ldid}
[ -x "$LDID" ] && "$LDID" -S MT2048Ext.dylib || true
rm -f MT2048Ext.zip
zip -q -r MT2048Ext.zip manifest.json MT2048Ext.dylib
ls -l MT2048Ext.dylib MT2048Ext.zip
