#!/usr/bin/env bash
#
# arunofhyd · Automated JIDU6101 / JIDU6411 Unlock & OpenWrt Flasher
# Wraps wpfyorg/idu-unlock (supports both MediaTek JIDU6101 and Qualcomm JIDU6411).
#
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
IDU_DIR="${HERE}/idu-unlock"

if [ ! -f "${IDU_DIR}/flash.sh" ]; then
    echo "Error: idu-unlock not found at ${IDU_DIR}" >&2
    exit 1
fi

echo ""
printf '\033[1;33m╔══════════════════════════════════════════════════════════════╗\033[0m\n'
printf '\033[1;33m║\033[0m  \033[1marunofhyd · JIDU6101 / JIDU6411 Unlock + OpenWrt Flasher\033[0m    \033[1;33m║\033[0m\n'
printf '\033[1;33m╚══════════════════════════════════════════════════════════════╝\033[0m\n'
echo ""
echo "Before running:"
echo "  1. Plug Mac Ethernet directly into a YELLOW LAN port on the stock Jio router."
echo "  2. Turn Wi-Fi OFF on your Mac."
echo "  3. Complete the stock router web setup wizard first (sets admin password)."
echo "  4. Note: macOS needs sudo so the unlock callback can listen on port 80."
echo ""

read -r -p "Stock router URL [https://192.168.31.1]: " ROUTER_URL
ROUTER_URL="${ROUTER_URL:-https://192.168.31.1}"

read -r -s -p "Stock router admin password: " ADMIN_PASS
echo ""
if [ -z "$ADMIN_PASS" ]; then
    echo "Admin password cannot be empty." >&2
    exit 1
fi

cd "$IDU_DIR"
echo ""
echo "[1/3] Detecting router model (JIDU6101 vs JIDU6411)..."
./flash.sh detect --router "$ROUTER_URL" --password "$ADMIN_PASS"

echo ""
echo "[2/3] Checking unlock compatibility..."
./flash.sh check --router "$ROUTER_URL" --password "$ADMIN_PASS"

echo ""
read -r -p "Proceed with unlock, stock backup, and OpenWrt flash? [y/N]: " GO
case "$GO" in
    [Yy]|[Yy][Ee][Ss]) ;;
    *) echo "Cancelled."; exit 0 ;;
esac

echo ""
echo "[3/3] Running sudo ./flash.sh flash (unlock -> backup -> download -> flash OpenWrt)..."

# Detect which Ethernet interface reaches the stock router so macOS auto-renews
# DHCP to 192.168.1.x right after the router reboots into OpenWrt (no manual ipconfig!).
ROUTER_HOST="$(printf '%s' "$ROUTER_URL" | sed -E 's|^https?://||; s|[:/].*$||')"
ETH_IF="$(route -n get "$ROUTER_HOST" 2>/dev/null | awk '/interface:/ {print $2; exit}')"
DHCP_WATCH_PID=""
cleanup_dhcp_watch() {
    if [ -n "$DHCP_WATCH_PID" ]; then
        kill "$DHCP_WATCH_PID" 2>/dev/null || true
    fi
}
trap cleanup_dhcp_watch EXIT

if [ -n "$ETH_IF" ] && [ "$(uname)" = "Darwin" ]; then
    sudo -v
    (
        while true; do
            sleep 8
            cur_ip="$(ipconfig getifaddr "$ETH_IF" 2>/dev/null || true)"
            if [ "${cur_ip#192.168.1.}" != "$cur_ip" ]; then
                continue
            fi
            # Only kick DHCP once the stock router stops answering (i.e. it rebooted into OpenWrt)
            if ! ping -c 1 -W 1000 "$ROUTER_HOST" >/dev/null 2>&1; then
                sudo -n ipconfig set "$ETH_IF" DHCP >/dev/null 2>&1 || true
            fi
        done
    ) &
    DHCP_WATCH_PID=$!
fi

sudo ./flash.sh flash --router "$ROUTER_URL" --password "$ADMIN_PASS"
cleanup_dhcp_watch

echo ""
echo "✅ Done! Once the router finishes rebooting into OpenWrt (192.168.1.1),"
echo "   run ./setup_jio_openwrt.sh (main router) or ./setup_jio_extender.sh (extender)."
