NELOS_SCREEN_VERSION = 1.0
NELOS_SCREEN_SITE = $(BR2_EXTERNAL_NELOS_PATH)/package/nelos-screen/src
NELOS_SCREEN_SITE_METHOD = local

define NELOS_SCREEN_BUILD_CMDS
	$(TARGET_CC) $(TARGET_CFLAGS) -O2 $(TARGET_LDFLAGS) -o $(@D)/nelos-screen $(@D)/nelos-screen.c
endef

define NELOS_SCREEN_INSTALL_TARGET_CMDS
	$(INSTALL) -D -m 0755 $(@D)/nelos-screen $(TARGET_DIR)/usr/bin/nelos-screen
endef

$(eval $(generic-package))
