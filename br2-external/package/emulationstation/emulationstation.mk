# Download the branch archive directly instead of using Buildroot's git
# snapshot fallback. The git downloader cannot resolve a branch name as the
# package version, which makes it fall back to a non-existent sources.buildroot.net
# archive (emulationstation-master-git4.tar.gz).
EMULATIONSTATION_VERSION = master
EMULATIONSTATION_SITE = https://github.com/NotEnoughLinuxOS/NELOS-EmulationStation/archive/refs/heads
EMULATIONSTATION_SITE_METHOD = wget
EMULATIONSTATION_LICENSE = MIT
EMULATIONSTATION_LICENSE_FILES = LICENSE.md

EMULATIONSTATION_DEPENDENCIES = sdl2 boost eigen freetype libfreeimage \\
\tlibcurl alsa-lib mesa3d

# Mesa provides GLES1 (ES uses fixed-function GL), so use the "OpenGL ES" path.
EMULATIONSTATION_CONF_OPTS = \\
\t-DGLSystem="OpenGL ES" \\
\t-DCMAKE_BUILD_TYPE=Release

# Upstream is missing <stack> in a header; modern GCC no longer pulls it in.
define EMULATIONSTATION_FIX_INCLUDES
\tgrep -q '<stack>' $(@D)/es-app/src/views/gamelist/ISimpleGameListView.h || \\
\t\tsed -i '0,/#pragma once/s//#pragma once\\n#include <stack>/' \\
\t\t$(@D)/es-app/src/views/gamelist/ISimpleGameListView.h
endef
EMULATIONSTATION_POST_PATCH_HOOKS += EMULATIONSTATION_FIX_INCLUDES

$(eval $(cmake-package))
