NELOS_WATCHDOG_VERSION = 1.0
NELOS_WATCHDOG_SITE = $(BR2_EXTERNAL_NELOS_PATH)/package/nelos-watchdog/src
NELOS_WATCHDOG_SITE_METHOD = local

# Feed both hardware watchdogs without taking ownership of the display.
define NELOS_WATCHDOG_BUILD_CMDS
	$(TARGET_CC) $(TARGET_CFLAGS) -O2 $(TARGET_LDFLAGS) -o $(@D)/nelos-watchdog $(@D)/nelos-watchdog.c
endef

define NELOS_WATCHDOG_INSTALL_TARGET_CMDS
	$(INSTALL) -D -m 0755 $(@D)/nelos-watchdog $(TARGET_DIR)/usr/bin/nelos-watchdog
endef

$(eval $(generic-package))
