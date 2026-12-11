<img src="https://raw.githubusercontent.com/NotEnoughLinuxOS/NELOS/main/distributions/NELOS/nelos-logo.png" width=192>

---

Minimal Buildroot Linux for the Anbernic RG Rotate (Unisoc UMS512/T618). It boots directly into EmulationStation from the NELOS-maintained fork. No orange fallback screen or display splash is used.
It uses GallaCFW's boot approach unchanged:

- Kernel: `beebono/linux-mainline-sprd`, branch `rg-rotate`, `ums512_defconfig`, DTB `sprd/ums512-rg-rotate`
- Whole OS is an initramfs embedded in the kernel `Image` (`BR2_TARGET_ROOTFS_INITRAMFS`), booted with `rdinit=/init`
- SD card: GPT, p1 = raw `uboot` slot, p2 = FAT32 (`NELOS`) with `/Image`, the DTB and `/extlinux/extlinux.conf`
  (U-Boot scans `mmc 1:2`, so the boot partition must stay partition 2)
- There is no ROMS partition in the image. On first boot `start-es` creates one (FAT32, label `ROMS`) from all remaining free space on the card, then mounts it for ROMs (`roms/gb`, `roms/gbc`, `roms/gba`), saves, states and BIOS files. This needs `sfdisk` and `mkfs.fat` in the initramfs (util-linux and dosfstools).
- Same prerequisite: a custom SPL on the eMMC and a DHTB-wrapped U-Boot (`UBOOT_IMG`)

EmulationStation (`br2-external/package/emulationstation`) is downloaded from https://github.com/NotEnoughLinuxOS/NELOS-EmulationStation (branch `master`; pin via `EMULATIONSTATION_VERSION`) and compiled by Buildroot on every build, on SDL2 KMSDRM + Mesa Panfrost (GLES1). `/etc/inittab` starts `/usr/bin/start-es`; config lives in `/root/.emulationstation`.

`nelos-watchdog` runs as a background service and feeds `/dev/watchdog0` and `/dev/watchdog1` while EmulationStation owns the display. The launcher waits for `/dev/dri/card0` and then starts EmulationStation directly; if EmulationStation exits, init restarts it.

## Build natively on Linux PC

The repository includes `build.sh`, which downloads Buildroot, configures NELOS, and compiles the kernel, initramfs, EmulationStation, RetroArch and the selected cores on your Linux computer. The first build downloads several gigabytes of sources/toolchains and can take a while.

On Debian/Ubuntu, install the host dependencies:

```bash
sudo apt update
sudo apt install build-essential gcc g++ make patch perl python3 rsync cpio \
  unzip file bc bison flex wget git libncurses-dev libssl-dev libelf-dev \
  device-tree-compiler mtools dosfstools fdisk
```

Then build:

```bash
chmod +x build.sh   # only needed once
./build.sh
```

Build outputs are placed in `out/images/` (`Image`, the RG Rotate DTB and `rootfs.cpio.gz`). Downloads are cached in `dl/` and Buildroot sources in `.build/`, so later builds reuse them.

To also create a bootable SD-card image, provide the DHTB-wrapped U-Boot image:

```bash
UBOOT_IMG=/path/to/uboot_dhtb.img ./build.sh
```

This creates `nelos-sdcard.img` in the repository root. To customize the build, set environment variables, for example:

```bash
JOBS=4 BUILDROOT_VERSION=2025.02.12 ./build.sh
```

Supported overrides: `JOBS`, `BUILDROOT_VERSION`, `BUILDROOT_DIR`, `BUILD_DIR`, `DL_DIR`, `KERNEL_REPO`, `KERNEL_REF`, `UBOOT_IMG`, and `IMAGE_OUT`. The script does not flash an SD card; use `dd` only after carefully identifying the correct device.

Buildroot needs a Linux host and internet access. A full build has not yet been verified on hardware.

CI: `.github/workflows/build.yml` builds on push/PR/tag (or manually via Actions > Build NELOS) and uploads `nelos-sdcard.img.gz`, `Image`, the DTB and `rootfs.cpio.gz`; `v*` tags publish a release.

Untested on hardware. Needs a normal Linux host with internet access (kernel clone + Bootlin toolchain download).


## Controller and boot diagnostics

The boot partition is mounted at `/boot` during startup. NELOS writes persistent
diagnostics to `/boot/nelos-logs/`:

- `dmesg-boot.txt` — kernel messages captured during early boot.
- `dmesg-latest.txt` — refreshed while EmulationStation is running.
- `nelos-boot.txt` — input-device and udev discovery details.
- `serialpad.txt` and `serialpad-raw.txt` — serial-pad decoder status and raw UART bytes.
- `es-log.txt` and `es-stdout.txt` — EmulationStation logs.

The serial-pad protocol settings in `/etc/nelos/serialpad.conf` are hardware
firmware-specific. If the virtual `nelos-serialpad` device does not appear,
the raw UART capture can be used to determine the actual frame format and
button-bit mapping; do not assume the placeholder frame definition is correct.
