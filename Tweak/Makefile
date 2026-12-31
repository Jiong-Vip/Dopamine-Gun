TARGET := iphone:clang:16.5:16.0
ARCHS = arm64 arm64e
THEOS_PACKAGE_SCHEME = rootless
INSTALL_TARGET_PROCESSES = SpringBoard

include $(THEOS)/makefiles/common.mk

TWEAK_NAME := Gun
Gun_FILES := Tweak.m
Gun_CFLAGS := -fobjc-arc -Wno-deprecated-declarations
Gun_FRAMEWORKS := UIKit Foundation CoreGraphics
Gun_PLIST := Gun.plist

include $(THEOS_MAKE_PATH)/tweak.mk
Gun_LDFLAGS += -Wl,-install_name,/var/jb/Library/MobileSubstrate/DynamicLibraries/Gun.dylib
