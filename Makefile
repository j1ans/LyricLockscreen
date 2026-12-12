TARGET ?= iphone:clang:16.5:17.0
ARCHS = arm64 arm64e
THEOS_PACKAGE_SCHEME ?= rootless
INSTALL_TARGET_PROCESSES = SpringBoard Music

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = LyricLockscreen
TRANSLYRIC_DIR ?= ../TransLyric
LyricLockscreen_FILES = Tweak.xm LLMusicBackdrop.swift LLNowPlaying.m LLAppleLyrics.m LLLockScreenView.m LLSyncedLyricsView.m LLLineLayout.m LLMotion.c LLLyricsSurface.m LLTimeline.c LLTranslation.m
LyricLockscreen_FRAMEWORKS = Foundation UIKit QuartzCore CoreText ImageIO MediaPlayer Metal
LyricLockscreen_PRIVATE_FRAMEWORKS = MediaRemote MediaServices
LyricLockscreen_LIBRARIES = xml2
LyricLockscreen_CFLAGS = -fobjc-arc -I$(TRANSLYRIC_DIR) -isystem $(SYSROOT)/usr/include/libxml2
ifeq ($(LL_DIAGNOSTICS),1)
LyricLockscreen_CFLAGS += -DLL_ANIMATION_DIAGNOSTICS=1
endif

# Type declarations only, for the resilient Swift values exported by iOS.
# The implementation and all artwork processing stay on the phone.
LL_MODULES := $(CURDIR)/.theos/ll-modules
LyricLockscreen_SWIFTFLAGS = -I$(LL_MODULES)/$(THEOS_CURRENT_ARCH) -Xfrontend -disable-concrete-type-metadata-mangled-name-accessors
LyricLockscreen_LDFLAGS = -Wl,-weak_library,$(CURDIR)/Interfaces/MediaCoreUI.tbd

before-all::
	@set -e; for arch in $(ARCHS); do \
		mkdir -p "$(LL_MODULES)/$$arch"; \
		xcrun swiftc -swift-version 5 -target "$$arch-apple-ios17.0" -sdk "$(SYSROOT)" \
			-parse-as-library -enable-library-evolution -module-name MediaCoreUI \
			-emit-module -emit-module-path "$(LL_MODULES)/$$arch/MediaCoreUI.swiftmodule" \
			Interfaces/MediaCoreUI.swift; \
	done

include $(THEOS_MAKE_PATH)/tweak.mk
