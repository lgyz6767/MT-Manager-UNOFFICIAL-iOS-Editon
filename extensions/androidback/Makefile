TARGET := iphone:clang:16.5:15.0
ARCHS := arm64
THEOS_PACKAGE_SCHEME := rootless
DEBUG := 0
FINALPACKAGE := 1

include $(THEOS)/makefiles/common.mk

TARGET_CODESIGN := /home/user/ios-toolchain/ldid-proc
TARGET_CODESIGN_FLAGS := -S$(CURDIR)/empty-ent.plist

TWEAK_NAME := AndroidBack
AndroidBack_FILES := Tweak.x
AndroidBack_CFLAGS := -fobjc-arc -Wno-deprecated-declarations -I$(CURDIR)
AndroidBack_LDFLAGS := -Wl,-undefined,dynamic_lookup -Wl,-platform_version,ios,15.0,15.0
AndroidBack_FRAMEWORKS := UIKit QuartzCore

include $(THEOS_MAKE_PATH)/tweak.mk

BUNDLE_NAME := AndroidBackPrefs
AndroidBackPrefs_FILES := AndroidBackPrefs/ABRootListController.m
AndroidBackPrefs_RESOURCE_DIRS := AndroidBackPrefs/Resources
AndroidBackPrefs_CFLAGS := -fobjc-arc -Wno-deprecated-declarations
AndroidBackPrefs_LDFLAGS := -Wl,-platform_version,ios,15.0,15.0
AndroidBackPrefs_FRAMEWORKS := UIKit Preferences
AndroidBackPrefs_INSTALL_PATH := /Library/PreferenceBundles
include $(THEOS_MAKE_PATH)/bundle.mk
