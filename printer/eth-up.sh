#!/bin/sh
# Bring up the RTL8153 USB Ethernet adapter (eth0) alongside Wi-Fi: DHCP, or a static
# address from eth0.conf (written by config.sh, the USBNIC_SET macro).
# Started in the background at boot from /opt/config/mod_data/power_on.sh (Z-Mod user hook).
#
# - Ethernet is preferred while its cable is connected (route metric 10 vs 300 for Wi-Fi).
# - Routes on an interface without link are ignored, so turning Wi-Fi off (or unplugging
#   the cable) falls back to the other interface instead of black-holing traffic.

DIR=/usr/data/r8152
LOG=$DIR/eth-up.log
WLAN_METRIC=300

[ -f "$LOG" ] && [ "$(wc -c < "$LOG")" -gt 65536 ] && mv "$LOG" "$LOG.old"
exec >>"$LOG" 2>&1
echo "=== $(date) eth-up start"

# Firmware patch rtl_nic/rtl8153b-2.fw is kept under $DIR/firmware
printf %s "$DIR/firmware" > /sys/module/firmware_class/parameters/path

grep -q '^mii ' /proc/modules || insmod "$DIR/mii.ko" || exit 1
grep -q '^r8152 ' /proc/modules || insmod "$DIR/r8152.ko" || exit 1

# Multi-homed on one subnet: skip routes without link, keep ARP replies per interface
echo 1 > /proc/sys/net/ipv4/conf/all/ignore_routes_with_linkdown
echo 1 > /proc/sys/net/ipv4/conf/all/arp_ignore
echo 2 > /proc/sys/net/ipv4/conf/all/arp_announce

i=0
while [ ! -e /sys/class/net/eth0 ] && [ $i -lt 30 ]; do sleep 1; i=$((i + 1)); done
if [ ! -e /sys/class/net/eth0 ]; then
	echo "eth0 did not appear (adapter unplugged?)"
	exit 1
fi

ip link set eth0 up
PIDFILE=/var/run/udhcpc.eth0.pid
ROUTERFILE=/var/run/eth0.router		# gateway of the current address, from udhcpc-eth0.sh

# Optional settings: MODE=dhcp|static, ADDRESS=a.b.c.d/nn, GATEWAY=a.b.c.d, DNS="a.b.c.d ..."
MODE=dhcp
[ -f "$DIR/eth0.conf" ] && . "$DIR/eth0.conf"
[ "$MODE" = static ] && [ -n "${ADDRESS:-}" ] || MODE=dhcp
echo "mode: $MODE${ADDRESS:+ $ADDRESS}"

# The stock dhcpcd 8.0.3 segfaults on this interface; busybox udhcpc keeps the lease renewed.
# Flashforge's firmwareExe runs "killall udhcpc" while it manages Wi-Fi, which also killed
# this one and released the Ethernet address. Started as "busybox udhcpc" the process is
# named busybox, so that leaves it alone; the loop below restarts it if it dies anyway.
start_udhcpc()
{
	[ $MODE = dhcp ] || return 0
	[ -f $PIDFILE ] && kill -0 "$(cat $PIDFILE)" 2>/dev/null && return 0
	[ -n "$1" ] && echo "$(date) $1"
	busybox udhcpc -i eth0 -b -R -p $PIDFILE -s "$DIR/udhcpc-eth0.sh" -x hostname:"$(hostname)"
}

# A static address goes through the same event script as a DHCP lease
apply_static()
{
	interface=eth0 ip=${ADDRESS%/*} mask=${ADDRESS#*/} router=${GATEWAY:-} dns=${DNS:-} \
		domain= broadcast= "$DIR/udhcpc-eth0.sh" bound
}

start_udhcpc
[ $MODE = static ] && apply_static

# Wi-Fi routes are added with metric 0 by the stock network setup; move them behind Ethernet.
# Re-checked every 10 seconds in case Wi-Fi is reconnected and its routes are re-added.
deprioritize_wlan()
{
	ip -4 route show dev wlan0 2>/dev/null | grep -v ' metric ' | while read -r route; do
		ip route del $route dev wlan0 && ip route add $route dev wlan0 metric $WLAN_METRIC &&
			echo "$(date) wlan0 route '$route' -> metric $WLAN_METRIC"
	done
}

# Something in the stock system (seen 2026-12-01, probably firmwareExe) can set eth0 down
# after boot. That removes its default route, and sometimes its address, while udhcpc keeps
# running with a lease it thinks is fine. Bring the link back up and renew the lease (or
# re-apply the static address), which re-adds address and route.
carrier() { [ "$(cat /sys/class/net/eth0/carrier 2>/dev/null)" = 1 ]; }
eth0_configured()
{
	ip -4 addr show dev eth0 | grep -q ' inet ' || return 1
	[ -s $ROUTERFILE ] || return 0
	ip -4 route show default dev eth0 | grep -q .
}
REPAIR_LOGGED=
keep_eth0_configured()
{
	if ! ip link show eth0 2>/dev/null | grep -qE '[<,]UP[,>]'; then
		echo "$(date) eth0 was set down; bringing it up"
		ip link set eth0 up
		i=0
		while ! carrier && [ $i -lt 5 ]; do sleep 1; i=$((i + 1)); done
	fi
	carrier || return 0		# no cable: nothing to repair
	if eth0_configured; then
		REPAIR_LOGGED=
		return 0
	fi
	[ -z "$REPAIR_LOGGED" ] && echo "$(date) eth0 has no address or default route; reconfiguring"
	REPAIR_LOGGED=1
	if [ $MODE = static ]; then
		apply_static
	elif [ -f $PIDFILE ]; then
		kill -USR1 "$(cat $PIDFILE)" 2>/dev/null
	fi
}

while true; do
	start_udhcpc "udhcpc for eth0 was not running; restarted"
	keep_eth0_configured
	deprioritize_wlan
	sleep 10
done
