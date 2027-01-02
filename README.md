# MT-Manager-UNOFFICIAL-iOS-Editon

一个 iOS 上的双栏文件管理器，交互参考安卓的 MT 管理器：左右两栏并排、跨栏复制移动、双窗口同步与交换、后退/前进历史。

**这是非官方移植项目，与 MT 管理器原作者没有任何关系，也没有获得原作者授权。** 项目里没有 MT 的 APK 素材、图标或代码，界面是照着交互习惯重新写的；文件操作核心用 `NSFileManager` 和 `libarchive`，思路和 Filza 一类工具相同。

- 应用名：MT 管理器（各变体显示名略有差异，见下方变体表）
- 当前版本：1.2.3（build 102300）
- 语言：Objective-C / UIKit，含少量 C（压缩引擎、root 助手）

## 已知问题与反馈

Bug、兼容性问题、崩溃日志都请直接开 [Issue](https://github.com/lgyz6767/MT-Manager-UNOFFICIAL-iOS-Editon/issues)，附上机型、iOS 版本、安装方式和复现步骤，有 `syslog` 或崩溃堆栈更好。

这是个人维护的项目，不保证响应速度，也不承诺修复时间。

## 变体

同一个代码库编译出八种形态，装哪个取决于你的越狱环境：

| 变体 | 产物 | 架构 | 安装位置 | 适用环境 |
| --- | --- | --- | --- | --- |
| roothide | deb | arm64e | `/Applications` | Dopamine 2 / roothide bootstrap |
| rootless | deb | arm64 | `/var/jb/Applications` | Dopamine、palera1n rootless、ElleKit 环境 |
| rootful | deb | arm64 | `/Applications` | 传统 rootful 越狱，iOS 12 及以上 |
| trollstore | ipa | arm64 | 系统应用目录 | TrollStore 直接安装，无需越狱 |
| WQ 漏洞版 | ipa | arm64 | 系统应用目录 | 用 WQ 类漏洞工具安装的独立包（`com.lgyz.wqfiles`） |
| AIO（推荐 ipa） | ipa | arm64 | 系统应用目录 | worse_query / geod / hotd0g / 沙盒 四路线合一，按系统和运行时探针自动选（`com.lgyz.wqfiles`，显示名「MT 管理器（AIO）」） |
| sandbox | ipa | arm64 | 系统应用目录 | 只有沙盒权限的体验版，用来试界面，不能读写系统目录 |
| hotdog | ipa | arm64 | 系统应用目录 | 走 hotd0g 沙盒逃逸，不需要 App Group（`com.lgyz.mtfile.hotdog`） |

roothide 和 rootless 的 deb 会额外安装两个组件：

- `/usr/bin/mtroothelper`（setuid root，rootless 下在 `/var/jb/usr/bin/`）
- `/usr/libexec/mtrootd` 与对应的 LaunchDaemon `com.lgyz.mtfile.rootd`

这两个组件负责越过沙盒做系统目录读写。装完如果权限异常，先看 LaunchDaemon 有没有起来。

rootful 版不含 root 助手，权限就是应用进程本身的权限。sandbox 版按设计拿不到额外权限。

## 编译

需要 [Theos](https://theos.dev)（含 iOS SDK）和 `ldid`。

```bash
export THEOS=~/theos

# 1. 先编第三方静态库（libarchive / 7z / lua），arm64 和 arm64e 各来一次
./scripts/build_thirdparty.sh arm64
./scripts/build_thirdparty.sh arm64e     # 只有编 roothide 才需要

# 2. 再编某个变体并打包
./scripts/build_variant.sh rootless
./scripts/build_variant.sh roothide
./scripts/build_variant.sh rootful
./scripts/build_variant.sh trollstore
./scripts/build_variant.sh wq
./scripts/build_variant.sh aio
./scripts/build_variant.sh hotdog
./scripts/build_variant.sh sandbox
```

产物落在 `packages/`。环境变量可以覆盖默认值：`SDK`（默认 `$THEOS/sdks/iPhoneOS16.5.sdk`）、`IOS_MIN`（默认 15.0，rootful 默认 12.0）、`LDI`、`OUTDIR`。

单独用 make 也行：

```bash
make ARCHS=arm64 SCHEME=rootless JB_KIND=rootless -j$(nproc)
```

`JB_KIND` 会以 `MT_JB_KIND` 宏编进程序，决定运行时走哪套路径规则。

## CI

`.github/workflows/build.yml` 在 push、tag 和手动触发时把七个变体全编一遍，产物作为 Actions artifact 上传。想自己出包也可以本地跑上面的脚本，逻辑和 CI 一致。

## 目录

```
.
├── Makefile                  Theos 工程定义
├── control                   包信息（版本、依赖）
├── ent*.plist                各变体的签名权限
├── layout/                   App 包骨架（Info.plist、图标、内置资源）
├── shareext/                 分享扩展
├── newterm/                  终端模拟核心（VT100）
├── third_party/              libarchive / 7z / lua / LZMA 头文件 / TOCropViewController
├── extensions/               扩展示例（模板、终端、2048、Lua、安卓返回键）
├── docs/EXTENSION_SDK.md     扩展开发文档
└── scripts/
    ├── build_thirdparty.sh   编第三方库
    ├── build_variant.sh      编七个变体并打包
    ├── *_sources.txt         第三方库源码清单
    └── inject_weak_dylibs.py 弱链接注入辅助
```

## 扩展

应用支持第三方扩展：一个 dylib 加一份 `manifest.json`，打包成 zip 由应用安装，宿主 `dlopen` 之后按协议取页面。格式和官方 MT 管理器的扩展不兼容，细节见 `docs/EXTENSION_SDK.md`，`extensions/template` 是可以直接改的起点。

## Fork 与分发

欢迎 fork，也欢迎直接提 PR。规则写在 [LICENSE](LICENSE) 里，几条要点：

1. 禁止商用，包括收费分发、内置广告、捆绑付费服务。
2. fork 之后必须继续开源，不能把代码拿走改成闭源发布。
3. 禁止用这份代码打包成盗版 MT 管理器上架任何应用商店（App Store、各安卓应用商店，以及各类以“MT 管理器破解版/去广告版”名义分发的渠道）。
4. 保留原作者的署名和本文件的声明。

用这份代码编出来的包，自己装、自己用、小范围测试都没问题；对外分发请遵守上面几条。

## 致谢

- 交互设计参考 MT 管理器（安卓），仅参考交互，未使用其任何资源
- [libarchive](https://libarchive.org)、[7-Zip](https://7-zip.org)、[Lua](https://lua.org)、[XZ Utils](https://tukaani.org/xz/)、[TOCropViewController](https://github.com/TimOliver/TOCropViewController)
- [Theos](https://theos.dev) 与 Procursus 工具链

本项目与上述项目的作者无隶属关系。