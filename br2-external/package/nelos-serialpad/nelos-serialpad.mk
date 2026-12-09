NELOS_SERIALPAD_VERSION = 1.0
NELOS_SERIALPAD_SITE = $(BR2_EXTERNAL_NELOS_PATH)/package/nelos-serialpad/src
NELOS_SERIALPAD_SITE_METHOD = local

define NELOS_SERIALPAD_BUILD_CMDS
	$(TARGET_CC) $(TARGET_CFLAGS) -O2 -Wall $(TARGET_LDFLAGS) \
		-o $(@D)/nelos-serialpad $(@D)/nelos-serialpad.c
endef

define NELOS_SERIALPAD_INSTALL_TARGET_CMDS
	$(INSTALL) -D -m 0755 $(@D)/nelos-serialpad $(TARGET_DIR)/usr/bin/nelos-serialpad
endef

$(eval $(generic-package))
