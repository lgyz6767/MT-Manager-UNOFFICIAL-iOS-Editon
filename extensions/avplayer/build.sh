#!/bin/bash
set -e
SDK=/home/user/theos/sdks/iPhoneOS16.5.sdk
CLANG=/home/user/theos/toolchain/linux/iphone/bin/clang
cd "$(dirname "$0")"
"$CLANG" -arch arm64 -dynamiclib -fobjc-arc -target arm64-apple-ios15.0 \
  -Wl,-platform_version,ios,15.0,15.0 -isysroot "$SDK" \
  -framework UIKit -framework Foundation -framework CoreGraphics \
  -framework AVFoundation -framework CoreMedia -framework QuartzCore \
  -undefined dynamic_lookup -Os -o MTAVPlayerExt.dylib MTAVPlayerExt.m
LDID=${LDID:-/home/user/ios-toolchain/ldid-proc}
[ -x "$LDID" ] && "$LDID" -S MTAVPlayerExt.dylib || true
rm -f MTAVPlayerExt.mtextra
zip -q -r MTAVPlayerExt.mtextra manifest.json MTAVPlayerExt.dylib
ls -l MTAVPlayerExt.dylib MTAVPlayerExt.mtextra
