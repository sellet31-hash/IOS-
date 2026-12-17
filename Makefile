TARGET := iphone:clang:16.5:15.0
ARCHS := arm64
INSTALL_TARGET_PROCESSES := AppBackup

include $(THEOS)/makefiles/common.mk

APPLICATION_NAME := AppBackup

AppBackup_FILES := \
	src/main.m \
	src/ABAppDelegate.m \
	src/ABModels.m \
	src/ABIcon.m \
	src/ABChrome.m \
	src/ABAppLibrary.m \
	src/ABTarArchive.m \
	src/ABBackupEngine.m \
	src/ABProgressOverlay.m \
	src/ABBackupActions.m \
	src/ABShopeeMarkets.m \
	src/ABAppListViewController.m \
	src/ABAppDetailViewController.m \
	src/ABBackupListViewController.m \
	src/ABDeviceCatalog.m \
	src/ABDeviceStore.m \
	src/ABDeviceViewController.m \
	src/ABTweakInstaller.m \
	src/ABLaunchRepair.m \
	src/abtar.c

AppBackup_FRAMEWORKS := UIKit CoreGraphics QuartzCore Security
AppBackup_LIBRARIES := z
AppBackup_LDFLAGS += -L$(THEOS)/sdks/iPhoneOS16.5.sdk/usr/lib -Wl,-no_objc_relative_method_lists
AppBackup_CFLAGS := -Isrc -I$(THEOS)/sdks/iPhoneOS16.5.sdk/usr/include -Wno-deprecated-declarations -Wno-unused-command-line-argument
AppBackup_OBJCFLAGS := -fobjc-arc
AppBackup_CODESIGN_FLAGS := -Sentitlements.plist
AppBackup_INSTALL_PATH := /Applications

include $(THEOS_MAKE_PATH)/application.mk

after-stage::
	THEOS="$(THEOS)" THEOS_STAGING_DIR="$(THEOS_STAGING_DIR)" bash scripts/embed-devicespoof.sh || echo "DeviceSpoof was not embedded; the app package will still be built."
	THEOS_STAGING_DIR="$(THEOS_STAGING_DIR)" bash scripts/stage-launch-repair-payload.sh
	THEOS_STAGING_DIR="$(THEOS_STAGING_DIR)" bash scripts/make-ipa.sh
