#!/usr/bin/env bash
# 构建单个变体并打包
#
#   ./scripts/build_variant.sh rootless     # deb  iphoneos-arm64
#   ./scripts/build_variant.sh roothide     # deb  iphoneos-arm64e
#   ./scripts/build_variant.sh rootful      # deb  iphoneos-arm (arm64, iOS 12+)
#   ./scripts/build_variant.sh trollstore   # ipa
#   ./scripts/build_variant.sh wq           # ipa
#   ./scripts/build_variant.sh aio          # ipa  AIO：worse_query + geod + hotd0g + 沙盒 自动选择
#   ./scripts/build_variant.sh hotdog       # ipa  hotd0g 专用（不需要 App Group）
#   ./scripts/build_variant.sh sandbox      # ipa
#
# 环境变量：THEOS（必填）、SDK、IOS_MIN、LDI、OUTDIR
set -euo pipefail

VARIANT="${1:?用法: $0 <rootless|roothide|rootful|trollstore|aio|wq|hotdog|sandbox>}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

: "${THEOS:?请先 export THEOS=<theos 路径>}"
pick_sdk() {
  if [ -d "$THEOS/sdks/iPhoneOS16.5.sdk" ]; then
    echo "$THEOS/sdks/iPhoneOS16.5.sdk"
  else
    ls -d "$THEOS"/sdks/iPhoneOS*.sdk 2>/dev/null | sort -V | tail -1
  fi
}
SDK="${SDK:-$(pick_sdk)}"
IOS_MIN="${IOS_MIN:-15.0}"
[ "$VARIANT" = "rootful" ] && IOS_MIN="${ROOTFUL_MIN:-12.0}"
OUTDIR="${OUTDIR:-$ROOT/packages}"
LDI="${LDI:-}"
if [ -z "$LDI" ]; then
  # 注意：$THEOS/toolchain/.../ldid 是指向 ldid-procursus 的软链，它签出来的 rootless 包
  # 在 iOS 16 上会被 amfid 直接拒掉（表现就是双击图标秒退、连 dyld 构造器都不跑）。
  # 这里优先用 ldid-proc，只有找不到才退回 theos 自带的那份。
  for c in /home/user/ios-toolchain/ldid-proc "$THEOS/bin/ldid" "$(command -v ldid || true)" \
           "$THEOS/toolchain/linux/iphone/bin/ldid"; do
    [ -n "$c" ] && [ -x "$c" ] && LDI="$c" && break
  done
fi
: "${LDI:?找不到 ldid，请设置 LDI=<ldid 路径>}"
echo "==> ldid: $LDI"
CC="${CC_IOS:-$THEOS/toolchain/linux/iphone/bin/clang}"

VER=$(awk '/^Version:/{print $2}' control)
PKG=$(awk '/^Package:/{print $2}' control)
NAME=$(awk '/^Name:/{print $0}' control | sed 's/^Name:[[:space:]]*//')

mkdir -p "$OUTDIR"

case "$VARIANT" in
  rootless)    ARCH=arm64;  SCHEME=rootless; JB=rootless;    FORM=deb;  DEBARCH=iphoneos-arm64;  DEST=var/jb/Applications ;;
  roothide)    ARCH=arm64;  SCHEME="";       JB=roothide;    FORM=deb;  DEBARCH=iphoneos-arm64e; DEST=Applications ;;
  rootful)     ARCH=arm64;  SCHEME="";  JB=rootful;     FORM=deb;  DEBARCH=iphoneos-arm;    DEST=Applications ;;
  trollstore)  ARCH=arm64;  SCHEME=rootless; JB=trollstore;  FORM=ipa ;;
  wq)          ARCH=arm64;  SCHEME=rootless; JB=wq;          FORM=ipa ;;
  aio)         ARCH=arm64;  SCHEME=rootless; JB=wq;          FORM=ipa ;;
  hotdog)      ARCH=arm64;  SCHEME=rootless; JB=hotdog;      FORM=ipa ;;
  sandbox)     ARCH=arm64;  SCHEME=rootless; JB=sandbox;     FORM=ipa ;;
  *) echo "未知变体: $VARIANT" >&2; exit 1 ;;
esac

WQ_FLAG=0
[ "$JB" = "wq" ] && WQ_FLAG=1
HOTDOG_FLAG=0
[ "$JB" = "hotdog" ] && HOTDOG_FLAG=1

echo "==> $VARIANT ($ARCH / $SCHEME)"
make clean ARCHS="$ARCH" >/dev/null 2>&1 || true
SCHEME_ARG=()
[ -n "$SCHEME" ] && SCHEME_ARG=(SCHEME="$SCHEME")
# ipa 变体：关掉 Theos 链接后的 ldid 签名，产物保持裸 Mach-O（交给侧载工具签）
SIGN_ARG=()
[ "$FORM" = "ipa" ] && SIGN_ARG=(TARGET_CODESIGN=)
make ARCHS="$ARCH" JB_KIND="$JB" IOS_MIN="$IOS_MIN" "${SCHEME_ARG[@]}" "${SIGN_ARG[@]}" WQ_BUILD="$WQ_FLAG" HOTDOG_BUILD="$HOTDOG_FLAG" \
  -j"$(nproc)" > "/tmp/build_${VARIANT}.log" 2>&1 \
  || { tail -40 "/tmp/build_${VARIANT}.log"; exit 1; }

BIN=$(find .theos/obj/debug -maxdepth 3 -type f -name MTFile -print -quit)
[ -n "$BIN" ] || { echo "没找到编译产物" >&2; exit 1; }

ENT=ent.plist
[ "$JB" = "wq" ] && ENT=ent_wq.plist
cp "$BIN" "/tmp/MTFile_${VARIANT}"
# ipa 变体不预签名：留给 AltStore / SideStore / TrollStore / 全能签 等侧载工具签，
# 预签名带私有 entitlement 会被重签工具误判（曾出现主程序被写成 0 字节）
if [ "$FORM" = "deb" ]; then
  "$LDI" -S"$ROOT/$ENT" "/tmp/MTFile_${VARIANT}"
elif [ "$JB" = "trollstore" ]; then
  # TrollStore 重签时沿用二进制里已有的 entitlements；不给就等于没有 no-sandbox，
  # 装上去会变成普通沙盒 App（只有 / 能看、别的目录全空）
  "$LDI" -S"$ROOT/$ENT" "/tmp/MTFile_${VARIANT}"
else
  : # 侧载 ipa（AltStore / SideStore / 全能签）：保持裸 Mach-O，交给工具自己签
fi
chmod 755 "/tmp/MTFile_${VARIANT}"

# 主程序完整性兜底：小于 100KB 一定是链接/拷贝出了问题
BINSZ=$(wc -c < "/tmp/MTFile_${VARIANT}")
if [ "$BINSZ" -lt 102400 ]; then
  echo "主程序异常：只有 $BINSZ 字节（$VARIANT），中止打包" >&2
  exit 1
fi

stage_app() {
  local out="$1" bin="$2"
  rm -rf "$out"
  mkdir -p "$out"
  cp -R layout/Applications/MTFile.app/. "$out/"
  cp "$bin" "$out/MTFile"
  chmod 755 "$out/MTFile"
  # 分享扩展暂停：PlugInKit 在 rootless 下不扫描 /var/jb/Applications，
  # appex 装上去也不会被注册，反而让分享面板出现点不动的死条目。
  # 分享统一走「打开方式 / 拷贝到 MT 管理器」的老路（1.2.1-5 状态）。
  rm -rf "$out/PlugIns"
}

# 分享扩展：编不出来就不装，避免安装器报错
build_appex() {
  local out="$1" appex="$out/PlugIns/MTShare.appex"
  local log="/tmp/appex_${VARIANT}.log"
  (
    cd "$ROOT/shareext" || exit 1
    LD_LIBRARY_PATH=/home/user/ios-toolchain/plist/lib
    # 扩展必须是 bundle（入口 _NSExtensionMain），不能是普通可执行文件，否则 PlugInKit 拒绝加载
    "$CC" -fobjc-arc -fapplication-extension -target "${ARCH}-apple-ios${IOS_MIN}" -isysroot "$SDK" \
        -miphoneos-version-min=${IOS_MIN} -I. -c ShareViewController.m -o ShareViewController.o &&
    "$CC" -bundle -target "${ARCH}-apple-ios${IOS_MIN}" -isysroot "$SDK" \
        -miphoneos-version-min=${IOS_MIN} -Wl,-platform_version,ios,${IOS_MIN},${IOS_MIN} \
        -Wl,-e,_NSExtensionMain \
        ShareViewController.o -framework UIKit -framework Foundation -framework UniformTypeIdentifiers -o MTShare
  ) > "$log" 2>&1
  if [ ! -f "$ROOT/shareext/MTShare" ]; then
    echo "==> 分享扩展编译失败，本次不带（$log）"
    return 0
  fi
  mkdir -p "$appex"
  cp "$ROOT/shareext/MTShare" "$appex/MTShare"
  cp "$ROOT/layout/Applications/MTFile.app/PlugIns/MTShare.appex/Info.plist" "$appex/Info.plist"
  "$LDI" -S"$ROOT/shareext/ent.plist" "$appex/MTShare" || { echo "==> 分享扩展签名失败，跳过"; rm -rf "$out/PlugIns"; return 0; }
  chmod 755 "$appex/MTShare"
  echo "==> 分享扩展已打入: $appex"
}

# root 提权助手：rootless / roothide 的 deb 才会装
build_helpers() {
  local kind="$1"
  "$CC" -target "${ARCH}-apple-ios${IOS_MIN}" -isysroot "$SDK" -O2 \
      -Wl,-platform_version,ios,${IOS_MIN},${IOS_MIN} mtroothelper.c mtfsops.c \
      -o "/tmp/mtroothelper_${kind}" > "/tmp/roothelper_${kind}.log" 2>&1 \
      || { tail -20 "/tmp/roothelper_${kind}.log"; exit 1; }
  "$CC" -target "${ARCH}-apple-ios${IOS_MIN}" -isysroot "$SDK" -O2 \
      -Wl,-platform_version,ios,${IOS_MIN},${IOS_MIN} mtrootd.c mtfsops.c \
      -o "/tmp/mtrootd_${kind}" > "/tmp/rootd_${kind}.log" 2>&1 \
      || { tail -20 "/tmp/rootd_${kind}.log"; exit 1; }
  "$LDI" -S"$ROOT/ent_root.plist" "/tmp/mtroothelper_${kind}"
  "$LDI" -S"$ROOT/ent_root.plist" "/tmp/mtrootd_${kind}"
  chmod 755 "/tmp/mtroothelper_${kind}" "/tmp/mtrootd_${kind}"
}

if [ "$FORM" = "deb" ]; then
  STAGE="/tmp/stage_${VARIANT}"
  stage_app "$STAGE" "/tmp/MTFile_${VARIANT}"

  if [ "$VARIANT" = "rootless" ] || [ "$VARIANT" = "roothide" ]; then
    build_helpers "$VARIANT"
  fi

  PKGDIR="/tmp/pkg_${VARIANT}"
  rm -rf "$PKGDIR"
  mkdir -p "$PKGDIR/DEBIAN" "$PKGDIR/$DEST"
  cp -R "$STAGE" "$PKGDIR/$DEST/MTFile.app"

  cat > "$PKGDIR/DEBIAN/control" <<CTL
Package: $PKG
Name: $NAME
Version: $VER
Architecture: $DEBARCH
Description: 双栏深色文件管理器，交互参考 MT 管理器。
Depends: firmware (>= ${IOS_MIN}), dpkg
Maintainer: lgyz
Author: lgyz
Section: Applications
CTL

  if [ -f "/tmp/mtroothelper_${VARIANT}" ]; then
    case "$VARIANT" in
      rootless) BINPREFIX="/var/jb" ;;
      roothide) BINPREFIX="" ;;
    esac
    mkdir -p "$PKGDIR$BINPREFIX/usr/bin" "$PKGDIR$BINPREFIX/usr/libexec" \
             "$PKGDIR$BINPREFIX/Library/LaunchDaemons"
    cp "/tmp/mtroothelper_${VARIANT}" "$PKGDIR$BINPREFIX/usr/bin/mtroothelper"
    cp "/tmp/mtrootd_${VARIANT}" "$PKGDIR$BINPREFIX/usr/libexec/mtrootd"
    chmod 4755 "$PKGDIR$BINPREFIX/usr/bin/mtroothelper"
    chmod 755 "$PKGDIR$BINPREFIX/usr/libexec/mtrootd"

    cat > "$PKGDIR$BINPREFIX/Library/LaunchDaemons/com.lgyz.mtfile.rootd.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key><string>com.lgyz.mtfile.rootd</string>
    <key>ProgramArguments</key>
    <array><string>$BINPREFIX/usr/libexec/mtrootd</string></array>
    <key>RunAtLoad</key><true/>
    <key>KeepAlive</key><true/>
    <key>UserName</key><string>root</string>
    <key>ProcessType</key><string>Interactive</string>
</dict>
</plist>
PLIST

    cat > "$PKGDIR/DEBIAN/postinst" <<'PI'
#!/bin/bash
# rootless 的 uicache 在 /var/jb/usr/bin，roothide 在 jbroot 里，都不一定在 PATH 中
UIC=""
for c in /var/jb/usr/bin/uicache /usr/bin/uicache /var/jb/usr/bin/uicache_roothide; do
  [ -x "$c" ] && UIC="$c" && break
done
# chown 会清掉 setuid 位，顺序不能反
chown 0:0 /var/jb/usr/bin/mtroothelper 2>/dev/null
chown 0:0 /usr/bin/mtroothelper 2>/dev/null
chmod 4755 /var/jb/usr/bin/mtroothelper 2>/dev/null
chmod 4755 /usr/bin/mtroothelper 2>/dev/null
chmod 755 /var/jb/usr/libexec/mtrootd 2>/dev/null
chmod 755 /usr/libexec/mtrootd 2>/dev/null
for PL in /var/jb/Library/LaunchDaemons/com.lgyz.mtfile.rootd.plist /Library/LaunchDaemons/com.lgyz.mtfile.rootd.plist; do
  [ -f "$PL" ] || continue
  launchctl bootout system/com.lgyz.mtfile.rootd >/dev/null 2>&1
  launchctl bootstrap system "$PL" >/dev/null 2>&1 || launchctl load -w "$PL" >/dev/null 2>&1
done
chmod 755 /var/jb/Applications/MTFile.app/MTFile 2>/dev/null
chmod 755 /Applications/MTFile.app/MTFile 2>/dev/null
[ -n "$UIC" ] && "$UIC" -a >/dev/null 2>&1
exit 0
PI
    chmod 755 "$PKGDIR/DEBIAN/postinst"
  fi

  OUT="$OUTDIR/MTFile_${VER}_${VARIANT}_${DEBARCH}.deb"
  dpkg-deb -Zgzip --root-owner-group -b "$PKGDIR" "$OUT" >/dev/null
  echo "==> $OUT"

else
  case "$VARIANT" in
    trollstore) BUNDLE_ID="com.lgyz.mtfile.trollstore"; DISPLAY_NAME="MT 管理器" ;;
    wq)         BUNDLE_ID="com.lgyz.wqfiles";           DISPLAY_NAME="WQ 文件" ;;
    aio)        BUNDLE_ID="com.lgyz.wqfiles";           DISPLAY_NAME="MT 管理器（AIO）" ;;
    hotdog)     BUNDLE_ID="com.lgyz.mtfile.hotdog";      DISPLAY_NAME="MT 管理器（Hotd0g）" ;;
    sandbox)    BUNDLE_ID="com.lgyz.mtfile.sandbox";    DISPLAY_NAME="MT 管理器（沙盒版）" ;;
  esac

  IPADIR="/tmp/ipa_${VARIANT}"
  rm -rf "$IPADIR"
  mkdir -p "$IPADIR/Payload"
  stage_app "$IPADIR/Payload/MTFile.app" "/tmp/MTFile_${VARIANT}"

  python3 - "$IPADIR/Payload/MTFile.app/Info.plist" "$BUNDLE_ID" "$DISPLAY_NAME" <<'PY'
import plistlib, sys
path, bundle_id, name = sys.argv[1:4]
d = plistlib.load(open(path, 'rb'))
d['CFBundleIdentifier'] = bundle_id
d['CFBundleDisplayName'] = name
d.setdefault('CFBundleSupportedPlatforms', ['iPhoneOS'])
plistlib.dump(d, open(path, 'wb'))
PY

  OUT="$OUTDIR/MTFile_${VER}_${VARIANT}.ipa"
  (cd "$IPADIR" && zip -qryX "$OUT" Payload)

  # 打包后再验一次：ipa 里的主程序必须完整
  IPASZ=$(unzip -l "$OUT" | awk '/Payload\/MTFile.app\/MTFile$/{print $1; exit}')
  if [ -z "${IPASZ:-}" ] || [ "$IPASZ" -lt 102400 ]; then
    echo "ipa 内主程序异常：${IPASZ:-缺失} 字节（$VARIANT），中止" >&2
    rm -f "$OUT"
    exit 1
  fi
  echo "==> $OUT（主程序 $IPASZ 字节）"
fi