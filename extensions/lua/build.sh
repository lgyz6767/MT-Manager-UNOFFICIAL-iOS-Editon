#!/bin/bash
set -e
SDK=${THEOS_SDK:-/home/user/theos/sdks/iPhoneOS16.5.sdk}
CLANG=${THEOS_CLANG:-/home/user/theos/toolchain/linux/iphone/bin/clang}
cd "$(dirname "$0")"
"$CLANG" -arch arm64 -dynamiclib -fobjc-arc -target arm64-apple-ios15.0 \
  -Wl,-platform_version,ios,15.0,15.0 -isysroot "$SDK" \
  -Ivendor/include \
  -framework UIKit -framework Foundation -framework CoreGraphics \
  -undefined dynamic_lookup -Os \
  -o MTLuaExt.dylib MTLuaExt.m vendor/obj/*.o -lz
LDID=${LDID:-/home/user/ios-toolchain/ldid}
[ -x "$LDID" ] && "$LDID" -S MTLuaExt.dylib || true
rm -f MTLuaExt.mtextra
zip -q -r MTLuaExt.mtextra manifest.json MTLuaExt.dylib icon.png
ls -l MTLuaExt.dylib MTLuaExt.mtextra
