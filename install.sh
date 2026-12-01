#!/bin/sh
# c5_usbnic - run on the printer by Zmod's ENABLE_PLUGIN name=c5_usbnic.
# Run it again (ENABLE_PLUGIN again) after updating the plugin to apply the update.
#
# Copies the driver and startup scripts to /usr/data/r8152, downloads the RTL8153B firmware
# patch from linux-firmware, adds the boot hook to mod_data/power_on.sh and (re)starts the
# startup script, so Ethernet comes up without a reboot.
# printer/install.sh does the same from a PC over SSH.

[ -f /usr/data/zmod/zmod/.shell/0.sh ] && . /usr/data/zmod/zmod/.shell/0.sh

set -u

NAME=c5_usbnic
SRC=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd -P)
DEST=/usr/data/r8152
FW=rtl8153b-2.fw
FW_URL=https://git.kernel.org/pub/scm/linux/kernel/git/firmware/linux-firmware.git/plain/rtl_nic/$FW
POWER_ON=/opt/config/mod_data/power_on.sh

fail() { echo "$NAME: $*" >&2; exit 1; }

# insmod needs the host, not Zmod's chroot
[ -f /ZMOD ] && fail "run this on the printer itself, not inside Zmod's chroot"

kver=$(uname -r)
[ "$kver" = "5.10.186+" ] ||
	fail "printer kernel is '$kver'; the bundled modules only fit 5.10.186+ (Creator 5 Pro)"

if command -v sha256sum >/dev/null 2>&1; then
	(cd "$SRC/prebuilt" && sha256sum -c SHA256SUMS >/dev/null) ||
		fail "prebuilt modules do not match prebuilt/SHA256SUMS"
fi

mkdir -p "$DEST/firmware/rtl_nic" || fail "cannot create $DEST"
cp "$SRC/prebuilt/mii.ko" "$SRC/prebuilt/r8152.ko" \
	"$SRC/printer/eth-up.sh" "$SRC/printer/udhcpc-eth0.sh" "$DEST/" || fail "copy failed"
chmod +x "$DEST/eth-up.sh" "$DEST/udhcpc-eth0.sh"

# Firmware patch for the RTL8153B (other chip revisions work without one).
# The host's curl may lack current CA certificates, so fall back to the chroot's.
FWFILE=$DEST/firmware/rtl_nic/$FW
if [ ! -s "$FWFILE" ]; then
	if ! curl -sSfL -o "$FWFILE.tmp" "$FW_URL" 2>/dev/null; then
		rm -f "$FWFILE.tmp"
		if [ -n "${MOD:-}" ] && [ -d "$MOD" ]; then
			(unset LD_LIBRARY_PATH LD_PRELOAD
			 chroot "$MOD" curl -sSfL -o "/tmp/$FW" "$FW_URL") &&
				mv "$MOD/tmp/$FW" "$FWFILE.tmp"
		fi
	fi
	if [ -s "$FWFILE.tmp" ]; then
		mv "$FWFILE.tmp" "$FWFILE"
	else
		rm -f "$FWFILE.tmp"
		echo "$NAME: could not download $FW; RTL8153B adapters may not work until ENABLE_PLUGIN is run again with internet access" >&2
	fi
fi

# Zmod runs mod_data/power_on.sh (outside its chroot) early in every boot
[ -f "$POWER_ON" ] || printf '#!/bin/sh\n' >"$POWER_ON"
chmod +x "$POWER_ON"
grep -q "r8152/eth-up.sh" "$POWER_ON" || echo "$DEST/eth-up.sh &" >>"$POWER_ON"
sync

# Restart the startup script so an update takes effect now. A running DHCP client is kept.
pids=$(pidof eth-up.sh)
[ -n "$pids" ] && kill $pids 2>/dev/null
"$DEST/eth-up.sh" </dev/null >/dev/null 2>&1 &

echo "$NAME installed; Ethernet starts now and on every boot. Log: $DEST/eth-up.log"
