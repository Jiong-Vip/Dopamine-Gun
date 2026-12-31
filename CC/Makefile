TARGET := iphone:clang:16.5:16.0
ARCHS = arm64 arm64e
THEOS_PACKAGE_SCHEME = rootless

include $(THEOS)/makefiles/common.mk

BUNDLE_NAME := GunCC
GunCC_FILES := GunCC.m
GunCC_CFLAGS := -fobjc-arc
GunCC_FRAMEWORKS := UIKit
GunCC_PRIVATE_FRAMEWORKS := ControlCenterUIKit
GunCC_INSTALL_PATH := /Library/ControlCenter/Bundles
GunCC_PLIST := Info.plist

include $(THEOS_MAKE_PATH)/bundle.mk
GunCC_LDFLAGS += -Wl,-install_name,/var/jb/Library/ControlCenter/Bundles/GunCC.bundle/GunCC
