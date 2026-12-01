#!/bin/sh
# c5_usbnic - run on the printer by Zmod's DISABLE_PLUGIN name=c5_usbnic.
# Removes the boot hook and /usr/data/r8152. Reboot to unload the driver.

set -u

NAME=c5_usbnic
POWER_ON=/opt/config/mod_data/power_on.sh

[ -f /ZMOD ] && { echo "$NAME: run this on the printer itself, not inside Zmod's chroot" >&2; exit 1; }

[ -f "$POWER_ON" ] && sed -i '/r8152\/eth-up.sh/d' "$POWER_ON"
pids=$(pidof eth-up.sh)
[ -n "$pids" ] && kill $pids 2>/dev/null
[ -f /var/run/udhcpc.eth0.pid ] && kill "$(cat /var/run/udhcpc.eth0.pid)" 2>/dev/null
# socat forwarders for the stock screen's ports
for f in /var/run/eth0-fwd/*; do
	[ -f "$f" ] && read -r pid _ <"$f" && kill "$pid" 2>/dev/null
done
rm -rf /var/run/eth0-fwd
rm -rf /usr/data/r8152
sync

echo "$NAME removed. Reboot the printer to unload the driver and restore the original Wi-Fi routes."
