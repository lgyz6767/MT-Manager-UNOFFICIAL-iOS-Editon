#!/bin/bash
set -e
export LD_LIBRARY_PATH=/home/user/ios-toolchain/plist/lib
SDK=/home/user/theos/sdks/iPhoneOS15.6.sdk
CC=/home/user/ios-toolchain/usr/bin/clang-15
$CC -fobjc-arc -target arm64-apple-ios15.0 -isysroot $SDK -miphoneos-version-min=15.0 \
    -framework UIKit -framework Foundation -framework UniformTypeIdentifiers -I. -c ShareViewController.m -o ShareViewController.o
$CC -fobjc-arc -target arm64-apple-ios15.0 -isysroot $SDK -miphoneos-version-min=15.0 \
    -framework UIKit -framework Foundation -I. -c main.m -o main.o
$CC -target arm64-apple-ios15.0 -isysroot $SDK -miphoneos-version-min=15.0 \
    -fuse-ld=/home/user/ios-toolchain/usr/bin/ld64.lld-15 -Wl,-platform_version,ios,15.0,15.0 \
    ShareViewController.o main.o -framework UIKit -framework Foundation -framework UniformTypeIdentifiers -o MTShare
/home/user/theos/toolchain/linux/iphone/bin/ldid -Sent.plist MTShare
echo "MTShare built"
