#!/bin/sh
# Off-device test: feeds frames through a FIFO into nelos-serialpad --dry-run and checks the decoded key events.
# usage: tests/run.sh   (needs gcc and a POSIX shell)
set -e
here="$(cd "$(dirname "$0")" && pwd)"
tmp="$(mktemp -d)"; trap 'kill $pid 2>/dev/null || true; rm -rf "$tmp"' EXIT
${CC:-gcc} -Wall -O2 -o "$tmp/nsp" "$here/../src/nelos-serialpad.c"
mkfifo "$tmp/tty"
cat > "$tmp/conf" <<CONF
device=$tmp/tty
sync=0xAA 0x55
frame_len=5
mask_offset=2
mask_bytes=2
checksum=xor8
CONF
"$tmp/nsp" -c "$tmp/conf" --dry-run > "$tmp/out" 2>/dev/null &
pid=$!
exec 3<>"$tmp/tty"
sleep 0.3
# frame = AA 55 lo hi xor. garbage first (resync), then: a(bit1)+up(bit13)=0x2002, then release, then a bad checksum
printf '\001\002' >&3
printf '\252\125\002\040\335' >&3     # AA 55 02 20 xor(AA,55,02,20)=0xDD -> keys b1 (a) and b13 (up)
printf '\252\125\000\000\377' >&3     # all released
printf '\252\125\001\000\000' >&3     # bad checksum: ignored
sleep 0.5
exec 3>&-
kill $pid 2>/dev/null; wait $pid 2>/dev/null || true
cat "$tmp/out"
expect="a down
up down
a up
up up"
[ "$(cat "$tmp/out")" = "$expect" ] && echo "serialpad test: PASS" || { echo "serialpad test: FAIL"; exit 1; }
