# root 提权助手（setuid）：`make package` 自动装到 /usr/bin/mtroothelper（rootless 为 /var/jb/usr/bin）
TARGET = iphone:clang:16.5:15.0
ARCHS ?= arm64
include $(THEOS)/makefiles/common.mk

TOOL_NAME = mtroothelper
mtroothelper_FILES = ../mtroothelper.c ../mtfsops.c
mtroothelper_INSTALL_PATH = /usr/bin
mtroothelper_CODESIGN_FLAGS = -S$(THEOS_PROJECT_DIR)/ent_root.plist

include $(THEOS)/makefiles/tool.mk
