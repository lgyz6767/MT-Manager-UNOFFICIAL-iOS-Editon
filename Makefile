SDK_VER ?= 16.5
IOS_MIN ?= 15.0
TARGET := iphone:clang:$(SDK_VER):$(IOS_MIN)
ARCHS = arm64
SCHEME ?= rootless
export THEOS_PACKAGE_SCHEME = $(SCHEME)

include $(THEOS)/makefiles/common.mk

TOOL_NAME = MTFile

MTFile_FILES = main.m mtavailshim.m MTCompat.m MTCrashLog.m AppDelegate.m MTDylibDisasm.m MTShell.m MTFilzaScripts.m MTZipEdit.m MTColorAdjust.m MTExtensionsHubController.m MTSideFeatures.m MTStyleGuard.m MTiPadCompat.m MTFileViewController.m MTFilePaneView.m MTFileItem.m MTFileVectorIcon.m MTTerminalController.m MTExtensionManagerController.m MTExtensionMarketController.m MTThemeCustomizeController.m MTFileStore.m MTTextViewerController.m MTPlistViewerController.m MTImageViewerController.m MTIconEditorController.m MTVideoEditorController.m MTInfoController.m MTTheme.m MTSettingsController.m MTHaptic.m MTIconScale.m MTLanguage.m MTCloudTask.m MTPropsPanel.m MTToolsPanel.m MTApkTools.m LGLiquidAssAdapter.m MTOpenWithController.m MTAudioPlayerController.m MTWebViewController.m MTAlertCenter.m MTMaterialAlert.m MTJBPath.m MTAndroidBackLink.m MTAndroidBack.m MTPreferenceLoader.m MTTutorial.m MTExtV2.m MTExtSafety.m MTLuaRuntime.m MTRootFS.m MTRemoteServer.m MTRemoteController.m MTMaterialRipple.m MTM3Controls.m MTIPATools.m MTCompress.m MTArchive.m MTArchiveLA.m MTProgressHUD.m MTNet.m MTMCPServer.m MTMCPController.m MTDebPackage.m MTDebEditorController.m MTWQAccess.m Hotd0gShim.m MTHotd0g.m MTEnv.m MTVTTerminalCore.m newterm/VT100.m newterm/VT100Screen.m newterm/VT100Terminal.m newterm/VT100Token.m newterm/VT100StringSupplier.m newterm/VT100ColorMap.m newterm/ScreenChar.m newterm/FontMetrics.m newterm/NSStringITerm.m newterm/NSCharacterSet+iTerm.m third_party/TOCropViewController/TOCropViewController.m third_party/TOCropViewController/Categories/UIImage+CropRotate.m third_party/TOCropViewController/Models/TOActivityCroppedImageProvider.m third_party/TOCropViewController/Models/TOCroppedImageAttributes.m third_party/TOCropViewController/Models/TOCropViewControllerAspectRatioPreset.m third_party/TOCropViewController/Models/TOCropViewControllerTransitioning.m third_party/TOCropViewController/Views/TOCropOverlayView.m third_party/TOCropViewController/Views/TOCropScrollView.m third_party/TOCropViewController/Views/TOCropToolbar.m third_party/TOCropViewController/Views/TOCropView.m
MTFile_FRAMEWORKS = UIKit Foundation UniformTypeIdentifiers AVFoundation AVKit WebKit QuickLook MobileCoreServices FileProvider ImageIO CoreImage CoreGraphics QuartzCore
LIBARCHIVE_OBJS ?= $(wildcard third_party/libarchive/obj/$(ARCHS)/*.o)
SEVENZIP_OBJS ?= $(wildcard third_party/7z/obj/$(ARCHS)/*.o)
LIBARCHIVE_W_OBJS ?= $(wildcard third_party/libarchive/wobj/$(ARCHS)/*.o)
LUA_OBJS ?= $(wildcard third_party/lua/obj/$(ARCHS)/*.o)
MTFile_LDFLAGS = $(LUA_OBJS) -lz -lbz2 -llzma $(LIBARCHIVE_OBJS) $(LIBARCHIVE_W_OBJS) -Wl,-platform_version,ios,$(IOS_MIN),$(IOS_MIN) $(SEVENZIP_OBJS)
JB_KIND ?= rootless
# 漏洞版（WQ 文件）：加 MT_WQ_BUILD，包名/显示名由 scripts/build_variant.sh 改写
WQ_BUILD ?= 0
# Hotd0g 版：加 MT_HOTDOG_BUILD，包名/显示名同样由 build_variant.sh 改写
HOTDOG_BUILD ?= 0
MTFile_CFLAGS = -fobjc-arc -Wno-error -Ithird_party/7z -Ithird_party/lua/include -Ithird_party/libarchive -Ithird_party/lzma_include -Ithird_party/TOCropViewController -Ithird_party/TOCropViewController/Views -Ithird_party/TOCropViewController/Models -Ithird_party/TOCropViewController/Categories -Ithird_party/TOCropViewController/Constants -DTARGET_OS_VISION=0 -DMT_JB_KIND=\"$(JB_KIND)\" $(if $(filter 1,$(WQ_BUILD)),-DMT_WQ_BUILD=1,) $(if $(filter 1,$(HOTDOG_BUILD)),-DMT_HOTDOG_BUILD=1,)
MTFile_CODESIGN_FLAGS = -S$(THEOS_PROJECT_DIR)/ent.plist
MTFile_INSTALL_PATH = /Applications/MTFile.app

include $(THEOS)/makefiles/tool.mk
