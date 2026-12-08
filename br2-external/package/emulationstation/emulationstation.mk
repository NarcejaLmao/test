# Cloned straight from GitHub at build time (branch "master" by default).
# Pin a commit/tag by overriding EMULATIONSTATION_VERSION.
EMULATIONSTATION_VERSION = master
EMULATIONSTATION_SITE = https://github.com/NarcejaLmao/EmulationStation
EMULATIONSTATION_SITE_METHOD = git
EMULATIONSTATION_GIT_SUBMODULES = YES
EMULATIONSTATION_LICENSE = MIT
EMULATIONSTATION_LICENSE_FILES = LICENSE.md

EMULATIONSTATION_DEPENDENCIES = sdl2 boost eigen freetype libfreeimage \
	libcurl alsa-lib mesa3d

# Mesa provides GLES1 (ES uses fixed-function GL), so use the "OpenGL ES" path.
EMULATIONSTATION_CONF_OPTS = \
	-DGLSystem="OpenGL ES" \
	-DCMAKE_BUILD_TYPE=Release

# Upstream is missing <stack> in a header; modern GCC no longer pulls it in.
define EMULATIONSTATION_FIX_INCLUDES
	grep -q '<stack>' $(@D)/es-app/src/views/gamelist/ISimpleGameListView.h || \
		sed -i '0,/#pragma once/s//#pragma once\n#include <stack>/' \
		$(@D)/es-app/src/views/gamelist/ISimpleGameListView.h
endef
EMULATIONSTATION_POST_PATCH_HOOKS += EMULATIONSTATION_FIX_INCLUDES

$(eval $(cmake-package))
