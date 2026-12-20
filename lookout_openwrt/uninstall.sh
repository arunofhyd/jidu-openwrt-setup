#!/bin/sh
/etc/init.d/lookout stop 2>/dev/null
/etc/init.d/lookout disable 2>/dev/null
rm -f /etc/init.d/lookout
uci -q delete uhttpd.lookout && uci commit uhttpd && /etc/init.d/uhttpd reload
nft delete table inet lookout 2>/dev/null
rm -rf /opt/lookout /tmp/netdash
echo "Lookout uninstalled cleanly."
