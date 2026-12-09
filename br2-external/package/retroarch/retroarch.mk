RETROARCH_VERSION = v1.20.0
RETROARCH_SITE = https://github.com/libretro/RetroArch.git
RETROARCH_SITE_METHOD = git
RETROARCH_LICENSE = GPL-3.0+
RETROARCH_LICENSE_FILES = COPYING
RETROARCH_DEPENDENCIES = host-pkgconf mesa3d libdrm eudev alsa-lib zlib

RETROARCH_CONF_OPTS = \
	--prefix=/usr \
	--enable-kms --enable-egl --enable-opengles --enable-opengles3 \
	--enable-udev --enable-alsa --enable-threads --enable-rgui \
	--disable-x11 --disable-wayland --disable-pulse --disable-oss \
	--disable-jack --disable-tinyalsa --disable-qt --disable-ffmpeg \
	--disable-sdl --disable-sdl2 --disable-vulkan --disable-opengl \
	--disable-opengl1 --disable-opengl_core --disable-networking \
	--disable-ssl --disable-systemd --disable-v4l2 --disable-libusb \
	--disable-freetype --disable-cdrom --disable-discord --disable-cheevos \
	--disable-materialui --disable-ozone --disable-xmb \
	--disable-online_updater --disable-update_assets --disable-update_cores

# RetroArch's configure is hand-written, not autotools. With --host it only
# looks for $(GNU_TARGET_NAME)-pkg-config, which Buildroot does not provide,
# so PKG_CONF_PATH must point at Buildroot's pkg-config wrapper. Without it,
# configure fails with "Forced to build with library -lasound".
define RETROARCH_CONFIGURE_CMDS
	cd $(@D) && $(TARGET_MAKE_ENV) $(TARGET_CONFIGURE_OPTS) \
		PKG_CONF_PATH="$(PKG_CONFIG_HOST_BINARY)" \
		./configure --host=$(GNU_TARGET_NAME) $(RETROARCH_CONF_OPTS)
endef

# Toolchain flags go in the environment. As make command-line variables,
# CFLAGS/CXXFLAGS/LDFLAGS would override the Makefile's own "+=" additions.
define RETROARCH_BUILD_CMDS
	$(TARGET_MAKE_ENV) $(TARGET_CONFIGURE_OPTS) $(MAKE) -C $(@D)
endef

define RETROARCH_INSTALL_TARGET_CMDS
	$(INSTALL) -D -m 0755 $(@D)/retroarch $(TARGET_DIR)/usr/bin/retroarch
endef

$(eval $(generic-package))
