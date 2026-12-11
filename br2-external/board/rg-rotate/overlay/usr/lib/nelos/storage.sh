#!/bin/sh
# ROMs/saves live on a separate FAT32 partition named ROMS on the SD card.
ROMS_TYPE=EBD0A0A2-B9E5-4433-87C0-68B6B72699C7
LOG=/tmp/nelos-boot.log

log() { echo "NELOS: $*" | tee -a "$LOG" >/dev/console 2>/dev/null || echo "NELOS: $*" >> "$LOG"; }

# The NELOS FAT partition is the boot partition. Mount it separately so
# diagnostics survive even when the ROMS partition cannot be mounted.
BOOTLOG=/boot/nelos-logs
mount_boot_logs() {
	mkdir -p /boot
	if ! mountpoint -q /boot; then
		bootdev=""
		for u in /sys/class/block/mmcblk*p[0-9]*/uevent; do
			[ -e "$u" ] || continue
			if grep -qx "PARTNAME=NELOS" "$u"; then
				bootdev="/dev/$(basename "$(dirname "$u")")"
				break
			fi
		done
		if [ -n "$bootdev" ]; then
			mount -t vfat -o rw,noatime "$bootdev" /boot >> "$LOG" 2>&1 ||
				log "could not mount boot partition $bootdev for diagnostics"
		fi
	fi
	if mountpoint -q /boot; then
		mkdir -p "$BOOTLOG"
		# Keep a simple latest-boot snapshot plus a timestamped kernel log.
		date > "$BOOTLOG/last-boot.txt"
		dmesg > "$BOOTLOG/dmesg-boot.txt" 2>&1
		cp "$LOG" "$BOOTLOG/nelos-boot.txt" 2>/dev/null
		# Keep diagnostics fresh while the frontend is running, so a hang
		# still leaves recent kernel and UART data on the boot partition.
		if [ ! -f /run/nelos-diag.pid ] || ! kill -0 "$(cat /run/nelos-diag.pid 2>/dev/null)" 2>/dev/null; then
			(
				while :; do
					dmesg > "$BOOTLOG/dmesg-latest.txt" 2>&1
					cp /tmp/serialpad-raw.log "$BOOTLOG/serialpad-raw.txt" 2>/dev/null
					cp /tmp/serialpad.log "$BOOTLOG/serialpad.txt" 2>/dev/null
					cp "$LOG" "$BOOTLOG/nelos-boot.txt" 2>/dev/null
					sleep 30
				done
			) >/dev/null 2>&1 &
			echo $! > /run/nelos-diag.pid
		fi
	fi
}
save_diagnostics() {
	if mountpoint -q /boot; then
		dmesg > "$BOOTLOG/dmesg-latest.txt" 2>&1
		cp "$LOG" "$BOOTLOG/nelos-boot.txt" 2>/dev/null
		cp /tmp/serialpad.log "$BOOTLOG/serialpad.txt" 2>/dev/null
		cp /tmp/es-stdout.log "$BOOTLOG/es-stdout.txt" 2>/dev/null
		cp /root/.emulationstation/es_log.txt "$BOOTLOG/es-log.txt" 2>/dev/null
		[ ! -f /tmp/serialpad-raw.log ] || cp /tmp/serialpad-raw.log "$BOOTLOG/serialpad-raw.txt"
		sync
	fi
}

# Print the kernel name (e.g. mmcblk0p3) of the GPT partition called $1.
part_named() {
	for u in /sys/class/block/mmcblk*p[0-9]*/uevent; do
		[ -e "$u" ] || continue
		if grep -qx "PARTNAME=$1" "$u"; then
			basename "$(dirname "$u")"
			return 0
		fi
	done
	return 1
}

# Format $1 (kernel name, e.g. mmcblk0p3) as FAT32, printing a heartbeat so a
# slow card is distinguishable from a hang.
format_roms() {
	log "Formatting /dev/$1 as FAT32 (a big card can take a few minutes)"
	mkfs.vfat -F 32 -n ROMS "/dev/$1" >> "$LOG" 2>&1 &
	pid=$!
	t=0
	while kill -0 "$pid" 2>/dev/null; do
		sleep 5
		t=$((t + 5))
		log "  still formatting... ${t}s"
	done
	wait "$pid" || return 1
	touch /tmp/roms-formatted
}

# The SD card is probed asynchronously: when this script starts, mmcblk1 and
# its partitions may not exist yet. Without this wait, part_named NELOS fails,
# create_roms_partition silently gives up and nothing is ever mounted/created.
wait_for_part() {
	n=0
	while ! part_named "$1" >/dev/null; do
		n=$((n + 1))
		[ "$n" -gt "${2:-150}" ] && return 1
		sleep 0.1
	done
}

# First boot: use all free space after the NELOS partition for a new ROMS
# partition. If a ROMS partition exists but holds no filesystem (e.g. power
# was lost during the first boot), format it. Failure is not fatal.
create_roms_partition() {
	if part="$(part_named ROMS)"; then
		command -v blkid >/dev/null 2>&1 || return 0
		blkid "/dev/$part" >/dev/null 2>&1 && return 0
		log "ROMS partition has no filesystem"
		format_roms "$part"
		return
	fi
	if ! wait_for_part NELOS 150; then
		log "NELOS partition not found after 15s (no SD card?)"
		return 0
	fi
	boot="$(part_named NELOS)"
	disk="${boot%p*}"
	dev="/dev/$disk"
	log "first boot: creating ROMS partition on $dev (do not power off)"

	# Fail with an explicit diagnostic rather than silently skipping setup
	# when a required partitioning utility was omitted from the image.
	if ! command -v sfdisk >/dev/null 2>&1; then
		log "ERROR: sfdisk is missing; enable BR2_PACKAGE_UTIL_LINUX_SFDISK"
		return 1
	fi
	if ! command -v mkfs.vfat >/dev/null 2>&1; then
		log "ERROR: mkfs.vfat is missing; enable BR2_PACKAGE_DOSFSTOOLS_MKFS_FAT"
		return 1
	fi

	# Read the existing table before changing it. The NELOS/boot partition
	# is mounted at /boot for persistent diagnostics, so it MUST be cleanly
	# unmounted before sfdisk can safely rewrite the GPT.
	if ! sfdisk -d "$dev" 2>>"$LOG" | grep -v '^last-lba:' > /tmp/layout; then
		log "ERROR: could not read the existing partition table from $dev"
		return 1
	fi
	if [ ! -s /tmp/layout ]; then
		log "ERROR: sfdisk returned an empty partition table for $dev"
		return 1
	fi
	echo "type=$ROMS_TYPE, name=\"ROMS\"" >> /tmp/layout
	# /boot is the NELOS partition and must not remain mounted while GPT is rewritten.
	if mountpoint -q /boot; then
		# Stop the periodic writer while the filesystem is unmounted.
		if [ -f /run/nelos-diag.pid ]; then
			kill "$(cat /run/nelos-diag.pid)" 2>/dev/null || true
			rm -f /run/nelos-diag.pid
		fi
		sync
		if ! umount /boot >> "$LOG" 2>&1; then
			log "ERROR: cannot unmount /boot; refusing to repartition a mounted disk"
			return 1
		fi
	fi
	if ! sfdisk "$dev" < /tmp/layout >> "$LOG" 2>&1; then
		log "ERROR: sfdisk failed to add the ROMS partition; see partition output above"
		mount_boot_logs
		return 1
	fi

	# sfdisk asks the kernel to re-read the table itself; repeat it
	# explicitly in case that was skipped (otherwise /dev/mmcblk0p3 never
	# appears and the loop below just times out).
	blockdev --rereadpt "$dev" 2>/dev/null
	command -v partx >/dev/null 2>&1 && partx -a "$dev" 2>/dev/null
	command -v partx >/dev/null 2>&1 && partx -u "$dev" 2>/dev/null
	# Restore persistent diagnostics after the partition table is updated.
	mount_boot_logs

	n=0
	while ! part="$(part_named ROMS)" || [ ! -b "/dev/$part" ]; do
		n=$((n + 1))
		[ "$n" -gt 100 ] && return 1
		sleep 0.1
	done
	format_roms "$part"
}

mount_boot_logs

if create_roms_partition; then
	if [ -f /tmp/roms-formatted ]; then
		log "format finished; rebooting"
		sync
		sleep 2
		reboot -f 2>/dev/null || echo b > /proc/sysrq-trigger
		sleep 30
	fi
else
	log "could not create ROMS partition; continuing without it"
fi

mkdir -p /mnt/sd

# Mount the ROMS partition (retry: the node can show up a moment after
# the partition table is applied).
mount_roms() {
	mountpoint -q /mnt/sd && return 0
	n=0
	while [ "$n" -lt 20 ]; do
		part="$(part_named ROMS)" && [ -b "/dev/$part" ] && \
			mount -t vfat -o rw,noatime "/dev/$part" /mnt/sd >> "$LOG" 2>&1 && return 0
		n=$((n + 1))
		sleep 0.25
	done
	return 1
}

if mount_roms; then
	# Create the folder tree one directory at a time so a failure is logged
	# instead of silently skipping the rest.
	: > /mnt/sd/.nelos-roms 2>/dev/null
	for d in roms roms/gb roms/gbc roms/gba saves states system system/emulationstation; do
		mkdir -p "/mnt/sd/$d" >> "$LOG" 2>&1 || log "could not create /mnt/sd/$d"
	done
	sync
	# Keep ES settings, input mapping and es_log.txt across reboots (the
	# rootfs is RAM-only) so a failure can be read from the card on a PC.
	rm -rf /root/.emulationstation
	ln -s /mnt/sd/system/emulationstation /root/.emulationstation
else
	log "ROMS partition not mounted; ES settings will not persist"
	mkdir -p /root/.emulationstation
fi

