ARCHS = arm64
TARGET = iphone:clang:16.5:15.0

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = MTMaterial3
MTMaterial3_FILES = Tweak.x MTM3Controls.m MTMaterialRipple.m MTTheme.m
MTMaterial3_CFLAGS = -fobjc-arc -Wno-error -I$(THEOS_PROJECT_DIR)
MTMaterial3_FRAMEWORKS = UIKit Foundation QuartzCore
MTMaterial3_LDFLAGS = -Wl,-platform_version,ios,15.0,15.0

include $(THEOS)/makefiles/tweak.mk
