#!/bin/sh
# Print the USB Ethernet adapter's state (USBNIC macro of the c5_usbnic Zmod plugin).

DIR=/usr/data/r8152

if [ ! -f $DIR/eth-up.sh ]; then
	echo "Not installed: run ENABLE_PLUGIN name=c5_usbnic"
	exit 0
fi
if ! grep -q '^r8152 ' /proc/modules; then
	echo "Driver not loaded yet: reboot the printer"
	exit 0
fi
if [ ! -e /sys/class/net/eth0 ]; then
	echo "No eth0: is the adapter plugged in?"
	exit 0
fi

if [ "$(cat /sys/class/net/eth0/carrier 2>/dev/null)" = 1 ]; then
	link="link up, $(cat /sys/class/net/eth0/speed 2>/dev/null) Mb/s"
else
	link="no link (cable unplugged?)"
fi
addr=$(ip -4 -o addr show dev eth0 | awk '{print $4}')
gw=$(ip -4 route show default dev eth0 | awk '{print $3; exit}')
MODE=dhcp
[ -f $DIR/eth0.conf ] && . $DIR/eth0.conf
echo "eth0: $link, address ${addr:-none}${gw:+, gateway $gw} ($MODE)"
fwd=$(ls /var/run/eth0-fwd 2>/dev/null | tr '\n' ' ')
[ -n "$fwd" ] && echo "Stock screen ports forwarded from eth0 to Wi-Fi: $fwd"
pidof eth-up.sh >/dev/null || echo "eth-up.sh is not running: reboot, or run ENABLE_PLUGIN name=c5_usbnic again"
exit 0
