# Buildroot's git helper needs a commit hash or tag; a branch name fails with
# "Commit 'master' does not exist".
LIBRETRO_GAMBATTE_VERSION = b14881d382d251c75dcf465ccc9e0f1e1bb39ca9
LIBRETRO_GAMBATTE_SITE = https://github.com/libretro/gambatte-libretro.git
LIBRETRO_GAMBATTE_SITE_METHOD = git
LIBRETRO_GAMBATTE_LICENSE = GPL-2.0
LIBRETRO_GAMBATTE_LICENSE_FILES = COPYING

# Pass the cross toolchain flags through the *environment*, not as make
# command-line variables. Command-line CFLAGS/CXXFLAGS override the
# Makefile's own "+=" additions, which dropped every -I (and -D) flag and
# caused "gambatte.h: No such file or directory".
define LIBRETRO_GAMBATTE_BUILD_CMDS
	$(TARGET_MAKE_ENV) $(TARGET_CONFIGURE_OPTS) $(MAKE) -C $(@D) \
		-f Makefile.libretro platform=unix \
		CC="$(TARGET_CC)" CXX="$(TARGET_CXX)" AR="$(TARGET_AR)"
endef

define LIBRETRO_GAMBATTE_INSTALL_TARGET_CMDS
	$(INSTALL) -D -m 0755 $(@D)/gambatte_libretro.so \
		$(TARGET_DIR)/usr/lib/libretro/gambatte_libretro.so
endef

$(eval $(generic-package))
