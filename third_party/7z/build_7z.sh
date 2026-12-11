#!/bin/bash
set -e
CC=${CC:-/home/user/theos/toolchain/linux/iphone/bin/clang}
SDK=${SDK:-/home/user/theos/sdks/iPhoneOS15.6.sdk}
AR=/usr/bin/ar
TARGET_ARCH=${TARGET_ARCH:-arm64-apple-ios15.0}
OBJ=${OBJ:-obj}
mkdir -p "$OBJ"
SRC="7zArcIn.c 7zDec.c 7zBuf.c 7zCrc.c 7zCrcOpt.c 7zStream.c 7zAlloc.c 7zFile.c Alloc.c CpuArch.c LzmaDec.c Lzma2Dec.c Bcj2.c Bra.c Bra86.c BraIA64.c Delta.c Ppmd7.c Ppmd7Dec.c Sha256.c Sha256Opt.c"
for f in $SRC; do
  $CC -target "$TARGET_ARCH" -isysroot $SDK -O2 -w -fno-strict-aliasing -c "$f" -o "$OBJ/${f%.c}.o"
done
$AR rcs "$OBJ/libmt7z.a" "$OBJ"/*.o
echo "ok $(ls -l "$OBJ/libmt7z.a" | awk '{print $5}') bytes"
