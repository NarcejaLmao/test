ORANGE_SCREEN_VERSION = 1.0
ORANGE_SCREEN_SITE = $(BR2_EXTERNAL_ORANGE_PATH)/package/orange-screen/src
ORANGE_SCREEN_SITE_METHOD = local

define ORANGE_SCREEN_BUILD_CMDS
	$(TARGET_CC) $(TARGET_CFLAGS) -O2 $(TARGET_LDFLAGS) -o $(@D)/orange-screen $(@D)/orange-screen.c
endef

define ORANGE_SCREEN_INSTALL_TARGET_CMDS
	$(INSTALL) -D -m 0755 $(@D)/orange-screen $(TARGET_DIR)/usr/bin/orange-screen
endef

$(eval $(generic-package))
