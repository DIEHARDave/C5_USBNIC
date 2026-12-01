#!/bin/sh
# Set the USB Ethernet adapter to DHCP or a static address (USBNIC_SET macro of the
# c5_usbnic Zmod plugin), save it in /usr/data/r8152/eth0.conf and apply it now.
#
# Usage: config.sh dhcp
#        config.sh static ADDRESS[/PREFIX] [GATEWAY|-] [DNS[,DNS...]|-]
# PREFIX defaults to 24. "-" leaves GATEWAY or DNS out.

DIR=/usr/data/r8152
CONF=$DIR/eth0.conf

fail() { echo "Error: $*"; exit 1; }

valid_ip()
{
	echo "$1" | grep -qE '^([0-9]{1,3}\.){3}[0-9]{1,3}$' || return 1
	old_ifs=$IFS
	IFS=.
	set -- $1
	IFS=$old_ifs
	for octet; do [ "$octet" -le 255 ] || return 1; done
	return 0
}

[ -f $DIR/eth-up.sh ] || fail "not installed: run ENABLE_PLUGIN name=c5_usbnic"

case "${1:-}" in
	dhcp)
		new="MODE=dhcp"
		desc="DHCP"
		;;
	static)
		address=${2:-}
		gateway=${3:--}
		dns=${4:--}
		[ -n "$address" ] || fail "static needs ADDRESS, e.g. USBNIC_SET MODE=static ADDRESS=10.0.1.50/24 GATEWAY=10.0.1.1 DNS=10.0.1.1"
		case "$address" in */*) ;; *) address=$address/24 ;; esac
		valid_ip "${address%/*}" || fail "ADDRESS '${address%/*}' is not an IPv4 address"
		prefix=${address#*/}
		echo "$prefix" | grep -qE '^[0-9]{1,2}$' && [ "$prefix" -ge 1 ] && [ "$prefix" -le 32 ] ||
			fail "prefix '/$prefix' must be 1-32"
		[ "$gateway" = - ] && gateway=
		[ -z "$gateway" ] || valid_ip "$gateway" || fail "GATEWAY '$gateway' is not an IPv4 address"
		[ "$dns" = - ] && dns=
		dns=$(echo "$dns" | tr ',' ' ')
		for ns in $dns; do valid_ip "$ns" || fail "DNS '$ns' is not an IPv4 address"; done
		new="MODE=static
ADDRESS=$address
GATEWAY=$gateway
DNS=\"$(echo $dns)\""
		desc="static $address${gateway:+, gateway $gateway}${dns:+, DNS $(echo $dns)}"
		;;
	*)
		fail "use USBNIC_SET MODE=dhcp or USBNIC_SET MODE=static ADDRESS=a.b.c.d/nn [GATEWAY=a.b.c.d] [DNS=a.b.c.d,...]"
		;;
esac

printf '# Written by USBNIC_SET (printer/config.sh)\n%s\n' "$new" > "$CONF.tmp" && mv "$CONF.tmp" "$CONF" ||
	fail "cannot write $CONF"
sync
echo "Ethernet set to $desc. Reconnecting eth0; if you are connected through it, the page may drop."

# Restart: stop the startup script and DHCP client (-R releases the lease), clear what is
# left on eth0, then start the startup script again with the new settings.
pids=$(pidof eth-up.sh)
[ -n "$pids" ] && kill $pids 2>/dev/null
[ -f /var/run/udhcpc.eth0.pid ] && kill "$(cat /var/run/udhcpc.eth0.pid)" 2>/dev/null
sleep 1
while ip route del default dev eth0 2>/dev/null; do :; done
interface=eth0 "$DIR/udhcpc-eth0.sh" deconfig
"$DIR/eth-up.sh" </dev/null >/dev/null 2>&1 &

i=0
while ! ip -4 addr show dev eth0 2>/dev/null | grep -q ' inet ' && [ $i -lt 15 ]; do
	sleep 1
	i=$((i + 1))
done
sh "$(dirname "$0")/status.sh"
