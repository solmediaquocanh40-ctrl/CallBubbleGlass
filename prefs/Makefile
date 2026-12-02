TARGET := iphone:clang:latest:14.0
ARCHS = arm64 arm64e

include $(THEOS)/makefiles/common.mk

BUNDLE_NAME = CallBubbleGlassPrefs
CallBubbleGlassPrefs_FILES = CBGPrefs.m
CallBubbleGlassPrefs_FRAMEWORKS = UIKit
CallBubbleGlassPrefs_LDFLAGS = -undefined dynamic_lookup
CallBubbleGlassPrefs_INSTALL_PATH = /Library/PreferenceBundles
CallBubbleGlassPrefs_CFLAGS = -fobjc-arc

include $(THEOS_MAKE_PATH)/bundle.mk

# Lop 2 cua entry PreferenceLoader (lop 1 la layout/ o goc du an):
# ban sao tu prefs/entry.plist vao staging — dam bao muc Cai dat luon xuat hien.
after-stage::
	@mkdir -p $(THEOS_STAGING_DIR)/Library/PreferenceLoader/Preferences
	@cp entry.plist $(THEOS_STAGING_DIR)/Library/PreferenceLoader/Preferences/CallBubbleGlassPrefs.plist && echo "CBG: entry PreferenceLoader da dong goi (lop 2 OK)" || echo "CBG: CANH BAO - copy entry PreferenceLoader THAT BAI"
