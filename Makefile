TARGET := iphone:clang:latest:14.0
ARCHS = arm64 arm64e
INSTALL_TARGET_PROCESSES = SpringBoard

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = CallBubbleGlass
CallBubbleGlass_FILES = Tweak.x src/CBGLog.m src/CBGManager.m src/CBGViews.m src/CBGInApp.m src/CBGStock.m src/CBGData.m
CallBubbleGlass_FRAMEWORKS = UIKit CallKit Contacts UserNotifications CoreImage
CallBubbleGlass_LIBRARIES = sqlite3
CallBubbleGlass_CFLAGS = -fobjc-arc

include $(THEOS_MAKE_PATH)/tweak.mk

SUBPROJECTS += prefs
include $(THEOS_MAKE_PATH)/aggregate.mk
