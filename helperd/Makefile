# root 后台守护进程：`make package` 自动装到 /usr/libexec/mtrootd
TARGET = iphone:clang:16.5:15.0
ARCHS ?= arm64
include $(THEOS)/makefiles/common.mk

TOOL_NAME = mtrootd
mtrootd_FILES = ../mtrootd.c ../mtfsops.c
mtrootd_INSTALL_PATH = /usr/libexec
mtrootd_CODESIGN_FLAGS = -S$(THEOS_PROJECT_DIR)/ent_root.plist

include $(THEOS)/makefiles/tool.mk
