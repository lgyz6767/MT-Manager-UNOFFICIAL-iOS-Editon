#!/bin/bash
# 构建 AV 播放器扩展（进程内 libav 版）：dylib 里静态链入 libav*，不再需要 bin/ffmpeg
set -e
cd "$(dirname "$0")"
TC=/home/user/theos/toolchain/linux/iphone/bin
SDK=/home/user/theos/sdks/iPhoneOS16.5.sdk
FFS=/home/user/ffsrc/FFmpeg-n6.1.1
CLANG="$TC/clang"
CFLAGS=(-arch arm64 -fobjc-arc -target arm64-apple-ios15.0 -isysroot "$SDK" -I"$FFS" -O2 -Wno-unused)

echo "== 编译 ObjC =="
"$CLANG" "${CFLAGS[@]}" -c MTAVPlayerExt.m -o /tmp/mtavp.o
"$CLANG" "${CFLAGS[@]}" -c MTAVTranscode.m -o /tmp/mtavt.o

echo "== 收集 libav 目标文件 =="
OBJS=$(find "$FFS/libavcodec" "$FFS/libavformat" "$FFS/libavutil" "$FFS/libswresample" "$FFS/libswscale" \
        -name '*.o' | grep -v -E '/(tests|tools|examples)/' \
        | grep -v -E '/(libavcodec|libswscale)/half2float\.o$' | sort)

echo "== 链接 dylib =="
"$CLANG" -dynamiclib -arch arm64 -target arm64-apple-ios15.0 -isysroot "$SDK" \
  -Wl,-platform_version,ios,15.0,15.0 -Wl,-dead_strip -Wl,-no_implicit_dylibs \
  -o MTAVPlayerExt.dylib /tmp/mtavp.o /tmp/mtavt.o $OBJS \
  -framework UIKit -framework Foundation -framework CoreGraphics -framework AVFoundation \
  -framework CoreMedia -framework CoreVideo -framework CoreFoundation -framework CoreServices \
  -framework QuartzCore -framework VideoToolbox -framework AudioToolbox -framework Security \
  -pthread -lm -undefined dynamic_lookup

export LD_LIBRARY_PATH=/home/user/ios-toolchain/plist/lib
"$TC/../../../../ios-toolchain/ldid-proc" -S MTAVPlayerExt.dylib 2>/dev/null || \
  LD_LIBRARY_PATH=/home/user/ios-toolchain/plist/lib /home/user/ios-toolchain/ldid-proc -S MTAVPlayerExt.dylib
chmod 0755 MTAVPlayerExt.dylib
ls -l MTAVPlayerExt.dylib

echo "== 打包 mtextra（不再含 bin/ffmpeg）=="
rm -f MTAVPlayerExt.mtextra
zip -q -r MTAVPlayerExt.mtextra manifest.json MTAVPlayerExt.dylib icon.png
ls -l MTAVPlayerExt.mtextra
