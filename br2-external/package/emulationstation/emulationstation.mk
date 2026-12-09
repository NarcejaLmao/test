# Download a pinned NELOS EmulationStation commit archive directly from GitHub.
EMULATIONSTATION_VERSION = 8bd0619c7bff5a2574083fed0127f36fdcf70d80
EMULATIONSTATION_SOURCE = 8bd0619c7bff5a2574083fed0127f36fdcf70d80.tar.gz
EMULATIONSTATION_SITE = https://github.com/NotEnoughLinuxOS/NELOS-EmulationStation/archive
EMULATIONSTATION_SITE_METHOD = wget
EMULATIONSTATION_LICENSE = MIT
EMULATIONSTATION_LICENSE_FILES = LICENSE.md

EMULATIONSTATION_DEPENDENCIES = sdl2 boost eigen freetype libfreeimage \
	libcurl alsa-lib mesa3d

# Mesa provides GLES1 (ES uses fixed-function GL), so use the OpenGL ES path.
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

# With no LANG set, boost::locale::generator().generate("") asks for the ASCII
# charset (ANSI_X3.4-1968), which this Boost build has no backend for, and ES
# aborts at startup with invalid_charset_error. Fall back to the classic
# locale instead. Fail the build loudly if upstream changes this line.
define EMULATIONSTATION_FIX_LOCALE
	grep -q 'std::locale::global(boost::locale::generator().generate(""));' \
		$(@D)/es-app/src/main.cpp
	sed -i 's|std::locale::global(boost::locale::generator().generate(""));|try { std::locale::global(boost::locale::generator().generate("")); } catch(...) { std::locale::global(std::locale::classic()); }|' \
		$(@D)/es-app/src/main.cpp
endef
EMULATIONSTATION_POST_PATCH_HOOKS += EMULATIONSTATION_FIX_LOCALE

$(eval $(cmake-package))
