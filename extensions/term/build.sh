#!/bin/bash
set -e
SDK=${THEOS_SDK:-/home/user/theos/sdks/iPhoneOS16.5.sdk}
CLANG=${THEOS_CLANG:-/home/user/theos/toolchain/linux/iphone/bin/clang}
cd "$(dirname "$0")"
"$CLANG" -arch arm64 -dynamiclib -fobjc-arc -target arm64-apple-ios15.0 \
  -Wl,-platform_version,ios,15.0,15.0 -isysroot "$SDK" \
  -framework UIKit -framework Foundation -framework CoreGraphics \
  -undefined dynamic_lookup -Os -o MTTermExt.dylib MTTermExt.m
LDID=${LDID:-/home/user/ios-toolchain/ldid}
[ -x "$LDID" ] && "$LDID" -S MTTermExt.dylib || true
rm -f MTTermExt.mtextra
zip -q -r MTTermExt.mtextra manifest.json MTTermExt.dylib icon.png
ls -l MTTermExt.dylib MTTermExt.mtextra
