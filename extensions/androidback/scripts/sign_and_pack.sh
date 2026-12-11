#!/usr/bin/env bash
# 手动签名 + 重打包（Theos make 的 Signing 步骤在部分环境下静默失败，此脚本兜底）
# 用法: bash scripts/sign_and_pack.sh   （在工程根目录运行）
set -euo pipefail
cd "$(dirname "$0")/.."
export LD_LIBRARY_PATH=/home/user/toolkit/ios-jailbreak-tweak-builder/tools/ios-toolchain/plist/lib:/home/user/toolkit/ios-jailbreak-tweak-builder/tools/ios-toolchain/usr/lib/llvm-15/lib
LD=/home/user/toolkit/ios-jailbreak-tweak-builder/tools/ios-toolchain/ldid-proc
"$LD" -S$(pwd)/empty-ent.plist .theos/obj/arm64/AndroidBack.dylib
"$LD" -S$(pwd)/empty-ent.plist .theos/obj/arm64/AndroidBackPrefs.bundle/AndroidBackPrefs
cp .theos/obj/arm64/AndroidBack.dylib .theos/_/var/jb/Library/MobileSubstrate/DynamicLibraries/AndroidBack.dylib
cp .theos/obj/arm64/AndroidBackPrefs.bundle/AndroidBackPrefs .theos/_/var/jb/Library/PreferenceBundles/AndroidBackPrefs.bundle/AndroidBackPrefs
DEB=$(ls packages/*.deb | tail -1)
dpkg-deb -b .theos/_ "$DEB"
python3 /home/user/toolkit/ios-jailbreak-tweak-builder/scripts/checkhash.py .theos/obj/arm64/AndroidBack.dylib | tail -1
echo "repacked: $DEB"
