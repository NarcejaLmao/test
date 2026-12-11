#!/bin/sh
/usr/bin/emulationstation --no-splash >> /tmp/es-stdout.log 2>&1
rc=$?
log "EmulationStation exited with status $rc"

# ES died: give the console back and show why, instead of a blank/gray screen.
for b in /sys/class/vtconsole/vtcon*/bind; do echo 1 > "$b" 2>/dev/null; done
{
	echo "=== EmulationStation exited ($rc) ==="
	tail -n 20 /tmp/es-stdout.log
	tail -n 20 /root/.emulationstation/es_log.txt 2>/dev/null
} > /dev/console 2>&1
if mountpoint -q /mnt/sd; then
	cp /tmp/es-stdout.log /mnt/sd/system/es-stdout.log 2>/dev/null
	cp /tmp/serialpad.log /mnt/sd/system/serialpad.log 2>/dev/null
	cp "$LOG" /mnt/sd/system/nelos-boot.log 2>/dev/null
	[ ! -f /tmp/serialpad-raw.log ] || cp /tmp/serialpad-raw.log /mnt/sd/system/serialpad-raw.log 2>/dev/null
	sync
fi
save_diagnostics
# inittab respawns this script; don't spin.
sleep 10
exit "$rc"
