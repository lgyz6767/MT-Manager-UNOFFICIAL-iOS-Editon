#!/usr/bin/env bash
# 由 Makefile 的 `before-package::` 调用，给 `make package` 出来的 deb 补东西：
#   - usr/bin/mtroothelper（setuid root 助手）
#   - usr/libexec/mtrootd + LaunchDaemon
#   - MTFile.app/PlugIns/MTShare.appex（分享扩展，必须是 bundle）
# 远程构建机（tweak-build.hostish.site）和 GitHub Actions 都走这条路。
#
#   $1 = THEOS_PACKAGE_SCHEME（rootless / roothide / 空）
#   $2 = THEOS_STAGING_DIR
#   $3 = ARCHS（arm64 / arm64e）
set -uo pipefail

SCHEME="${1:-}"
STAGE="${2:?缺少 staging 目录}"
ARCHS_IN="${3:-arm64}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
IOS_MIN="${IOS_MIN:-15.0}"
ARCH="arm64"
case "$ARCHS_IN" in *arm64e*) ARCH="arm64e" ;; esac

: "${THEOS:?需要 THEOS 环境变量}"
CC="${CC_IOS:-$THEOS/toolchain/linux/iphone/bin/clang}"
[ -x "$CC" ] || CC="$(command -v clang)"
SDK=""
for d in "$THEOS/sdks/iPhoneOS16.5.sdk" "$THEOS"/sdks/iPhoneOS*.sdk; do
  [ -d "$d" ] && SDK="$d" && break
done
[ -n "$SDK" ] || { echo "==> 找不到 SDK，跳过附加文件"; exit 0; }

LDI=""
for c in "$THEOS/bin/ldid" "$THEOS/toolchain/linux/iphone/bin/ldid" "$(command -v ldid || true)"; do
  [ -n "$c" ] && [ -x "$c" ] && LDI="$c" && break
done

# staging 里 App 的实际位置决定安装前缀（rootless=/var/jb，roothide=jbroot 内，rootful=/）
APP="$(find "$STAGE" -maxdepth 5 -type d -name MTFile.app -print -quit 2>/dev/null)"
[ -n "$APP" ] || { echo "==> staging 里没有 MTFile.app，跳过附加文件"; exit 0; }
PREFIX="${APP%/Applications/MTFile.app}"
echo "==> staging: $STAGE  前缀: '${PREFIX#$STAGE}'  arch: $ARCH"

sign() {
  [ -n "$LDI" ] || return 0
  "$LDI" -S"$1" "$2" || echo "==> 签名失败（$2），继续"
}

# ---- root 助手 ----
if [ "$SCHEME" = "rootless" ] || [ "$SCHEME" = "roothide" ] || [ -z "$SCHEME" ]; then
  "$CC" -target "${ARCH}-apple-ios${IOS_MIN}" -isysroot "$SDK" -miphoneos-version-min="${IOS_MIN}" -O2 \
      "$ROOT/mtroothelper.c" "$ROOT/mtfsops.c" -o /tmp/mtroothelper_pkg 2>/tmp/h1.log \
    && "$CC" -target "${ARCH}-apple-ios${IOS_MIN}" -isysroot "$SDK" -miphoneos-version-min="${IOS_MIN}" -O2 \
      "$ROOT/mtrootd.c" "$ROOT/mtfsops.c" -o /tmp/mtrootd_pkg 2>/tmp/h2.log
  if [ -f /tmp/mtroothelper_pkg ] && [ -f /tmp/mtrootd_pkg ]; then
    sign "$ROOT/ent_root.plist" /tmp/mtroothelper_pkg
    sign "$ROOT/ent_root.plist" /tmp/mtrootd_pkg
    mkdir -p "$PREFIX/usr/bin" "$PREFIX/usr/libexec" "$PREFIX/Library/LaunchDaemons"
    cp /tmp/mtroothelper_pkg "$PREFIX/usr/bin/mtroothelper"
    cp /tmp/mtrootd_pkg "$PREFIX/usr/libexec/mtrootd"
    chmod 4755 "$PREFIX/usr/bin/mtroothelper"
    chmod 755 "$PREFIX/usr/libexec/mtrootd"
    cat > "$PREFIX/Library/LaunchDaemons/com.lgyz.mtfile.rootd.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key><string>com.lgyz.mtfile.rootd</string>
    <key>ProgramArguments</key>
    <array><string>${PREFIX#$STAGE}/usr/libexec/mtrootd</string></array>
    <key>RunAtLoad</key><true/>
    <key>KeepAlive</key><true/>
    <key>UserName</key><string>root</string>
    <key>ProcessType</key><string>Interactive</string>
</dict>
</plist>
PLIST
    echo "==> 已补 root 助手"
  else
    echo "==> root 助手编译失败，本次不带（/tmp/h1.log /tmp/h2.log）"
    tail -5 /tmp/h1.log 2>/dev/null
  fi
fi

# ---- 分享扩展（默认不打，见 build_variant.sh 说明） ----
if [ "${WITH_APPEX:-0}" = "1" ]; then
APPEX="$APP/PlugIns/MTShare.appex"
rm -rf "$APPEX"
(
  cd "$ROOT/shareext" || exit 1
  "$CC" -fobjc-arc -fapplication-extension -target "${ARCH}-apple-ios${IOS_MIN}" -isysroot "$SDK" \
      -miphoneos-version-min="${IOS_MIN}" -I. -c ShareViewController.m -o ShareViewController.o &&
  "$CC" -bundle -target "${ARCH}-apple-ios${IOS_MIN}" -isysroot "$SDK" \
      -miphoneos-version-min="${IOS_MIN}" -Wl,-e,_NSExtensionMain \
      ShareViewController.o -framework UIKit -framework Foundation -framework UniformTypeIdentifiers -o MTShare
) > /tmp/appex_pkg.log 2>&1
if [ -f "$ROOT/shareext/MTShare" ]; then
  mkdir -p "$APPEX"
  cp "$ROOT/shareext/MTShare" "$APPEX/MTShare"
  cp "$ROOT/layout/Applications/MTFile.app/PlugIns/MTShare.appex/Info.plist" "$APPEX/Info.plist"
  sign "$ROOT/shareext/ent.plist" "$APPEX/MTShare"
  chmod 755 "$APPEX/MTShare"
  echo "==> 已补分享扩展"
else
  echo "==> 分享扩展编译失败，本次不带（/tmp/appex_pkg.log）"
  tail -5 /tmp/appex_pkg.log 2>/dev/null
fi

fi

chmod 755 "$APP/MTFile" 2>/dev/null
exit 0
