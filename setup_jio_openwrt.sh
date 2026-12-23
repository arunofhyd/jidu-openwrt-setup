#!/usr/bin/env bash
#
# arunofhyd · OpenWrt 25.12+ & EasyWRT Provisioner (JIDU6101 / JIDU6411)
# Run from your Mac/Linux terminal after flashing OpenWrt (via wpfyorg/idu-unlock).
# Includes offline package bundle for mediatek/filogic 25.12.6 (no WAN internet needed).
#
# Usage:
#   chmod +x setup_jio_openwrt.sh
#   ./setup_jio_openwrt.sh
#
set -euo pipefail

bold()    { printf '\033[1m%s\033[0m\n' "$*"; }
hint()    { printf '  \033[2m%s\033[0m\n' "$*" >&2; }
section() {
    local title="[${1}] ${2}"
    local pad_len=$(( 62 - ${#title} ))
    local bar="──"
    if [ "$pad_len" -gt 2 ]; then
        bar=$(printf '%*s' "$pad_len" '' | tr ' ' '─')
    fi
    echo "" >&2
    printf '\033[1;36m── %s %s\033[0m\n' "$title" "$bar" >&2
}
info()    { printf '\033[36m[INFO]\033[0m %s\n' "$*"; }
ok()      { printf '\033[32m[ OK ]\033[0m %s\n' "$*"; }
warn()    { printf '\033[33m[WARN]\033[0m %s\n' "$*" >&2; }
err()     { printf '\033[31m[ERR ]\033[0m %s\n' "$*" >&2; }

prompt_default() {
    local prompt_text="$1"
    local default_val="$2"
    local input_val
    printf '  %s \033[2m[%s]\033[0m: ' "$prompt_text" "$default_val" >&2
    read -r input_val
    printf '%s' "${input_val:-$default_val}"
}

prompt_secret() {
    local prompt_text="$1"
    local min_len="$2"
    local val1 val2
    while true; do
        printf '  %s: ' "$prompt_text" >&2
        read -r -s val1
        printf '\n' >&2
        if [ "${#val1}" -lt "$min_len" ]; then
            warn "Must be at least ${min_len} characters."
            continue
        fi
        printf '  Confirm %s: ' "$prompt_text" >&2
        read -r -s val2
        printf '\n' >&2
        if [ "$val1" != "$val2" ]; then
            warn "Passwords do not match. Try again."
            continue
        fi
        printf '  \033[32m✓\033[0m Password saved (%d chars)\n' "${#val1}" >&2
        printf '%s' "$val1"
        return 0
    done
}

prompt_yes_no() {
    local prompt_text="$1"
    local default_ans="$2" # y or n
    local ans
    while true; do
        if [ "$default_ans" = "y" ]; then
            printf '  %s \033[1m[Y/n]\033[0m: ' "$prompt_text" >&2
            read -r ans
            ans="${ans:-y}"
        else
            printf '  %s \033[1m[y/N]\033[0m: ' "$prompt_text" >&2
            read -r ans
            ans="${ans:-n}"
        fi
        case "$ans" in
            [Yy]|[Yy][Ee][Ss]) return 0 ;;
            [Nn]|[Nn][Oo])     return 1 ;;
            *) warn "Please enter y or n." ;;
        esac
    done
}

validate_ipv4() {
    local ip="$1"
    python3 -c '
import ipaddress, sys
ip = ipaddress.IPv4Address(sys.argv[1])
assert ip.is_private, "Not a private IPv4 address"
assert str(ip).endswith(".1"), "Recommended router IP ends with .1 (e.g. 192.168.2.1)"
' "$ip" 2>/dev/null
}

reverse_24_arpa() {
    local ip="$1"
    IFS='.' read -r o1 o2 o3 _ <<< "$ip"
    printf '%s.%s.%s.in-addr.arpa' "$o3" "$o2" "$o1"
}

subnet_24_cidr() {
    local ip="$1"
    IFS='.' read -r o1 o2 o3 _ <<< "$ip"
    printf '%s.%s.%s.0/24' "$o1" "$o2" "$o3"
}

sh_sq() {
    # Safely single-quote arbitrary strings (passwords with quotes/spaces/$) for POSIX sh
    printf "'%s'" "$(printf '%s' "$1" | sed "s/'/'\\\\''/g")"
}

CTRL_SOCK=""
ACTIVE_IP=""
cleanup_ssh() {
    if [ -n "$CTRL_SOCK" ] && [ -n "$ACTIVE_IP" ]; then
        ssh -S "$CTRL_SOCK" -O exit "root@${ACTIVE_IP}" 2>/dev/null || true
    fi
    if [ -n "$CTRL_SOCK" ]; then
        rm -f "$CTRL_SOCK"
    fi
    CTRL_SOCK=""
}
trap cleanup_ssh EXIT

open_ssh_mux() {
    local ip="$1"
    cleanup_ssh
    CTRL_SOCK="/tmp/openwrt_setup_mux_$$"
    ACTIVE_IP="$ip"
    info "Connecting to root@${ip} via SSH (enter router password if prompted)..."
    ssh -M -S "$CTRL_SOCK" -f -N \
        -o StrictHostKeyChecking=no \
        -o UserKnownHostsFile=/dev/null \
        -o ConnectTimeout=8 \
        "root@${ip}"
}

run_ssh() {
    ssh -S "$CTRL_SOCK" "root@${ACTIVE_IP}" "$@"
}

echo ""
printf '\033[1;36m╔══════════════════════════════════════════════════════════════╗\033[0m\n'
printf '\033[1;36m║\033[0m  \033[1marunofhyd · OpenWrt + EasyWRT + Lookout Setup\033[0m               \033[1;36m║\033[0m\n'
printf '\033[1;36m║\033[0m  \033[2mOffline Ready · SQM CAKE · EasyWRT · AdGuard · Tailscale\033[0m    \033[1;36m║\033[0m\n'
printf '\033[1;36m╚══════════════════════════════════════════════════════════════╝\033[0m\n'
echo ""
echo "Prerequisites:"
echo "  1. Router is freshly flashed to OpenWrt 25.12+ (via idu-unlock)."
echo "  2. Plug Mac/PC Ethernet (set to 'Using DHCP') into a YELLOW LAN port."
echo "  3. Turn Wi-Fi OFF on your Mac during setup so 192.168.x traffic stays on Ethernet."
echo "  4. Keep the BLUE WAN port unplugged during setup — offline APKs are bundled"
echo "     for JIDU6101/6201/6401/6601/6701 (25.12.6) so NO internet is required!"
echo ""

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OFFLINE_DIR="${SCRIPT_DIR}/offline_pkgs/mediatek-filogic-25.12.6"
EASYWRT_CUSTOM_SRC="${SCRIPT_DIR}/easywrt_custom"
LOOKOUT_SRC="${SCRIPT_DIR}/lookout_openwrt"
CH_5G="${CH_5G:-149}"
CH_2G="${CH_2G:-11}"

if [ -n "${PRESET_FILE:-}" ] && [ -f "$PRESET_FILE" ]; then
    # shellcheck disable=SC1090
    . "$PRESET_FILE"
    info "Loaded preset: ${PRESET_NAME:-$(basename "$PRESET_FILE")}"
    TARGET_IP=$(prompt_default "Current router SSH IP" "${TARGET_IP:-192.168.1.1}")
    NEW_LAN_IP=$(prompt_default "New LAN IP for this router" "${NEW_LAN_IP:-192.168.2.1}")
    if [ "${SET_ADMIN_PASS:-n}" = "y" ] && [ -z "${ROOT_PASS:-}" ]; then
        ROOT_PASS=$(prompt_secret "Router admin (root) password (min 8 chars)" 8)
    fi
    if [ "${ENABLE_ADGUARD:-n}" = "y" ] && [ -z "${ADG_PASS:-}" ]; then
        ADG_PASS=$(prompt_secret "AdGuard Home admin password (min 8 chars)" 8)
    fi
    if [ "${INSTALL_SSH_KEY:-n}" = "y" ] && [ -z "${PUBKEY_DATA:-}" ]; then
        for kp in "$HOME/.ssh/id_ed25519.pub" "$HOME/.ssh/id_rsa.pub"; do
            if [ -f "$kp" ]; then PUBKEY_DATA=$(cat "$kp"); break; fi
        done
        [ -n "${PUBKEY_DATA:-}" ] || INSTALL_SSH_KEY="n"
    fi
    [ -d "$LOOKOUT_SRC" ] || INSTALL_LOOKOUT="n"
else
section "1/5" "Router Connection & Network"
TARGET_IP=$(prompt_default "Current router SSH IP" "192.168.1.1")

# Optional pre-check: if WAN is already plugged in, detect its subnet so we never clash
WAN_SUBNET=""
WAN_CHECK=$(ssh -o BatchMode=yes -o ConnectTimeout=3 -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR "root@${TARGET_IP}" "ip -4 -o addr show dev wan 2>/dev/null | awk '{print \$4}' | head -n1" 2>/dev/null || true)
if [ -n "$WAN_CHECK" ]; then
    WAN_SUBNET=$(printf '%s' "$WAN_CHECK" | cut -d. -f1-3)
    info "Detected active WAN network on ${WAN_SUBNET}.0/24 — will avoid this subnet."
fi

DEFAULT_LAN_IP="192.168.2.1"
for cand in "192.168.2.1" "192.168.10.1" "192.168.50.1" "192.168.3.1"; do
    cand_pfx=$(printf '%s' "$cand" | cut -d. -f1-3)
    if [ "$cand_pfx" != "$WAN_SUBNET" ]; then
        DEFAULT_LAN_IP="$cand"
        break
    fi
done

echo ""
bold "  Safe & Easy LAN IP Options:"
echo "    • 192.168.2.1   (Standard default — safe for Excitel/Airtel/Jio/ACT)"
echo "    • 192.168.3.1   (Clean alternate — ideal for a second home or VPN network)"
echo "    • 192.168.10.1  (Extra safe — avoids almost all ISP ONTs & home subnets)"
echo "    • 192.168.50.1  (Alternative clean subnet)"
NEW_LAN_IP=$(prompt_default "New LAN IP for this router" "$DEFAULT_LAN_IP")
while true; do
    if ! validate_ipv4 "$NEW_LAN_IP"; then
        warn "Invalid private .1 IPv4 (example: 192.168.2.1, 192.168.3.1, or 192.168.10.1)."
        NEW_LAN_IP=$(prompt_default "New LAN IP for this router" "$DEFAULT_LAN_IP")
        continue
    fi
    LAN_PFX=$(printf '%s' "$NEW_LAN_IP" | cut -d. -f1-3)
    if [ -n "$WAN_SUBNET" ] && [ "$LAN_PFX" = "$WAN_SUBNET" ]; then
        warn "Chosen LAN (${LAN_PFX}.0/24) clashes with the detected WAN (${WAN_SUBNET}.0/24)!"
        NEW_LAN_IP=$(prompt_default "Pick a different LAN IP" "$DEFAULT_LAN_IP")
        continue
    fi
    break
done

echo ""
HOSTNAME_VAL=$(prompt_default "Router hostname" "OpenWrt")
TIMEZONE_ZONE=$(prompt_default "Timezone name" "Asia/Kolkata")
TIMEZONE_POSIX=$(prompt_default "POSIX timezone string" "IST-5:30")
COUNTRY_CODE=$(prompt_default "Wi-Fi Country Code (2-letter)" "IN")

section "2/5" "Wi-Fi Networks (5 GHz & 2.4 GHz)"
SSID_5G=$(prompt_default "5 GHz Wi-Fi Name (SSID)" "Home_5G")
WIFI_PASS_5G=$(prompt_secret "5 GHz Wi-Fi Password (8-63 chars)" 8)

echo ""
SSID_2G=$(prompt_default "2.4 GHz Wi-Fi Name (SSID)" "Home_2.4G")
WIFI_PASS_2G="$WIFI_PASS_5G"
if ! prompt_yes_no "Use the same Wi-Fi password for 2.4 GHz?" "y"; then
    WIFI_PASS_2G=$(prompt_secret "2.4 GHz Wi-Fi Password (8-63 chars)" 8)
fi

echo ""
WIFI_2G_ENC="psk2"
hint "WPA2-PSK works with all smart bulbs, older phones & IoT devices."
if prompt_yes_no "Use WPA2/WPA3 Mixed on 2.4 GHz too? (No = WPA2-PSK)" "n"; then
    WIFI_2G_ENC="sae-mixed"
fi

section "3/5" "Security & DHCP Settings"
SET_ADMIN_PASS="n"
ROOT_PASS=""
hint "Sets a login password for the router admin page & SSH (important for shared/cafe Wi-Fi)."
if prompt_yes_no "Set a router admin (root) password now?" "y"; then
    SET_ADMIN_PASS="y"
    ROOT_PASS=$(prompt_secret "Router admin password (min 8 chars)" 8)
fi

INSTALL_SSH_KEY="n"
PUBKEY_DATA=""
if [ -f "$HOME/.ssh/id_ed25519.pub" ]; then
    PUBKEY_PATH="$HOME/.ssh/id_ed25519.pub"
elif [ -f "$HOME/.ssh/id_rsa.pub" ]; then
    PUBKEY_PATH="$HOME/.ssh/id_rsa.pub"
else
    PUBKEY_PATH=""
fi
if [ -n "$PUBKEY_PATH" ]; then
    echo ""
    hint "Lets this Mac SSH in without typing a password (choose No if setting up for a cafe/friend)."
    if prompt_yes_no "Install your Mac SSH key ($PUBKEY_PATH)?" "n"; then
        INSTALL_SSH_KEY="y"
        PUBKEY_DATA=$(cat "$PUBKEY_PATH")
    fi
fi

echo ""
CAFE_DHCP="n"
hint "Cafe / Guest DHCP mode:"
hint "  • Gives devices 2-hour leases instead of 12 hours (connected users still stay online)"
hint "  • Expands pool to 200 IPs (.50-.249) so busy days never run out of Wi-Fi addresses"
if prompt_yes_no "Use shorter 2-hour Cafe DHCP leases? (No = standard 12h home)" "n"; then
    CAFE_DHCP="y"
fi

echo ""
ISP_HAS_IPV6="n"
hint "Most Indian fiber ISPs like Excitel are IPv4-only -> choose No."
if prompt_yes_no "Does the ISP connection provide native IPv6?" "n"; then
    ISP_HAS_IPV6="y"
fi

section "4/5" "Speed Control · SQM CAKE (Offline Ready)"
ENABLE_SQM="n"
DOWN_KBPS="180000"
UP_KBPS="150000"
hint "Stops lag spikes during calls & gaming even while someone downloads large files."
hint "Automatically disables Hardware Flow Offloading so 100% of traffic is shaped cleanly."
if prompt_yes_no "Configure SQM CAKE speed control?" "y"; then
    ENABLE_SQM="y"
    PLAN_DOWN=$(prompt_default "ISP Download speed (Mbps)" "200")
    PLAN_UP=$(prompt_default "ISP Upload speed (Mbps)" "200")
    DOWN_KBPS=$(( PLAN_DOWN * 920 ))
    UP_KBPS=$(( PLAN_UP * 880 ))
    info "SQM CAKE tuned to ~92% down (${DOWN_KBPS} kbps) / ~88% up (${UP_KBPS} kbps) + overhead 44."
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OFFLINE_DIR="${SCRIPT_DIR}/offline_pkgs/mediatek-filogic-25.12.6"
EASYWRT_CUSTOM_SRC="${SCRIPT_DIR}/easywrt_custom"
LOOKOUT_SRC="${SCRIPT_DIR}/lookout_openwrt"

section "5/5" "EasyWRT UI & Optional Add-ons (Offline Ready)"
ENABLE_EASYWRT="y"
hint "Installs EasyWRT dashboard theme + Live Lookout-style Topology (RAM history, no background bloat)."
hint "All standard LuCI pages (SQM, Network, System, Services) stay 100% intact under 'Advanced (LuCI)'."
if ! prompt_yes_no "Install & configure EasyWRT UI + Live Topology?" "y"; then
    ENABLE_EASYWRT="n"
fi

echo ""
ENABLE_ADGUARD="n"
ADG_USER="admin"
ADG_PASS=""
hint "AdGuard Home adds network-wide DNS ad & tracker blocking (No = standard fast DNS)."
if prompt_yes_no "Install & configure AdGuard Home?" "n"; then
    ENABLE_ADGUARD="y"
    ADG_USER=$(prompt_default "AdGuard Home admin username" "admin")
    ADG_PASS=$(prompt_secret "AdGuard Home admin password (min 8 chars)" 8)
fi

echo ""
INSTALL_MON="n"
hint "Adds LuCI per-device bandwidth usage, history graphs (in RAM), and iperf3 speed server."
if prompt_yes_no "Install Bandwidth & Stats tools (nlbwmon, vnstat2, collectd, iperf3)?" "n"; then
    INSTALL_MON="y"
fi

echo ""
INSTALL_TAILSCALE="n"
UPGRADE_TS_BIN="n"
hint "Tailscale lets you remotely manage this router or route traffic via private VPN."
if prompt_yes_no "Install Tailscale VPN?" "n"; then
    INSTALL_TAILSCALE="y"
    hint "Offline bundle includes Tailscale 1.106.4-r2. Optional upgrade only runs if WAN internet is active."
    if prompt_yes_no "Attempt latest official arm64 Tailscale upgrade (requires WAN)?" "n"; then
        UPGRADE_TS_BIN="y"
    fi
fi

echo ""
INSTALL_LOOKOUT="y"
if [ -d "$LOOKOUT_SRC" ]; then
    hint "Lookout adds a standalone full-page traffic, DNS & map dashboard on port :8080."
    if ! prompt_yes_no "Install standalone Lookout dashboard on :8080?" "y"; then
        INSTALL_LOOKOUT="n"
    fi
else
    INSTALL_LOOKOUT="n"
    warn "Lookout bundle not found at $LOOKOUT_SRC — skipping Lookout install."
fi

fi # end interactive vs preset

echo ""
bold "── Setup Summary ──────────────────────────────────────────────"
echo "  LAN IP         : ${NEW_LAN_IP}/24  (Hostname: ${HOSTNAME_VAL})"
echo "  5 GHz Wi-Fi    : ${SSID_5G}  (WPA2/WPA3 Mixed, Ch ${CH_5G})"
echo "  2.4 GHz Wi-Fi  : ${SSID_2G}  (${WIFI_2G_ENC}, Ch ${CH_2G})"
echo "  Admin Password : $([ "$SET_ADMIN_PASS" = "y" ] && echo "Will be set" || echo "Keep current (unset on fresh flash)")"
echo "  DHCP Lease     : $([ "$CAFE_DHCP" = "y" ] && echo "Cafe mode (2h lease, 200 IPs: .50-.249)" || echo "Standard home (12h lease, 150 IPs)")"
echo "  SQM CAKE       : $([ "$ENABLE_SQM" = "y" ] && echo "${DOWN_KBPS} down / ${UP_KBPS} up kbps (Flow Offloading OFF)" || echo "Off (Flow Offloading ON)")"
echo "  UI / Extras    : EasyWRT=${ENABLE_EASYWRT}  AdGuard=${ENABLE_ADGUARD}  Stats=${INSTALL_MON}  Tailscale=${INSTALL_TAILSCALE}  Lookout=${INSTALL_LOOKOUT}"
if [ -d "${OFFLINE_DIR}/apks" ]; then
    echo "  Offline Cache  : Ready (mediatek/filogic 25.12.6 — no internet needed)"
fi
echo ""
if ! prompt_yes_no "Proceed and apply configuration now?" "y"; then
    echo "Cancelled."
    exit 0
fi

# ================================================================
# STEP 1: Offline Core Setup (SSIDs, Timezone, Offloading, LEDs, LAN IP)
# Moving off 192.168.1.1 FIRST ensures WAN ISP modem never conflicts!
# ================================================================
open_ssh_mux "$TARGET_IP"

if [ "$INSTALL_SSH_KEY" = "y" ] && [ -n "$PUBKEY_DATA" ]; then
    info "Installing SSH public key..."
    run_ssh "mkdir -p /etc/dropbear && chmod 700 /etc/dropbear && (grep -qxF $(sh_sq "$PUBKEY_DATA") /etc/dropbear/authorized_keys 2>/dev/null || echo $(sh_sq "$PUBKEY_DATA") >> /etc/dropbear/authorized_keys) && chmod 600 /etc/dropbear/authorized_keys"
fi

info "Step 1: Configuring hostname, timezone, LEDs, Wi-Fi, and hardware flow offloading..."
run_ssh "sh -s" <<EOF
set -e
uci set system.@system[0].hostname=$(sh_sq "$HOSTNAME_VAL")
uci set system.@system[0].zonename=$(sh_sq "$TIMEZONE_ZONE")
uci set system.@system[0].timezone=$(sh_sq "$TIMEZONE_POSIX")

WAN_DEV=\$(uci -q get network.wan.device || uci -q get network.wan.ifname || echo "wan")
if [ -d /sys/class/leds/green:status ] && [ -d /sys/class/leds/blue:status ] && [ -d /sys/class/leds/red:status ]; then
    while uci -q delete system.@led[0]; do :; done
    uci add system led >/dev/null
    uci set system.@led[-1].name='Power'
    uci set system.@led[-1].sysfs='green:status'
    uci set system.@led[-1].trigger='default-on'

    uci add system led >/dev/null
    uci set system.@led[-1].name='WAN_Link'
    uci set system.@led[-1].sysfs='blue:status'
    uci set system.@led[-1].trigger='netdev'
    uci set system.@led[-1].dev="\${WAN_DEV}"
    uci set system.@led[-1].mode='link'

    uci add system led >/dev/null
    uci set system.@led[-1].name='Red_Off'
    uci set system.@led[-1].sysfs='red:status'
    uci set system.@led[-1].trigger='none'
    uci set system.@led[-1].default='0'
fi
uci commit system
/etc/init.d/system restart

# Hardware & Software Flow Offloading (disable when SQM is enabled so flows don't bypass CAKE/nlbwmon)
if [ '${ENABLE_SQM}' = "y" ]; then
    uci set firewall.@defaults[0].flow_offloading='0'
    uci set firewall.@defaults[0].flow_offloading_hw='0'
else
    uci set firewall.@defaults[0].flow_offloading='1'
    uci set firewall.@defaults[0].flow_offloading_hw='1'
fi
uci commit firewall
/etc/init.d/firewall restart

# Cafe / High-Turnover DHCP & IPv6 RA settings
DHCP_CHANGED="0"
if [ '${CAFE_DHCP}' = "y" ]; then
    uci set dhcp.lan.start='50'
    uci set dhcp.lan.limit='200'
    uci set dhcp.lan.leasetime='2h'
    DHCP_CHANGED="1"
fi
if [ '${ISP_HAS_IPV6}' = "n" ]; then
    uci set dhcp.lan.ra='disabled'
    uci set dhcp.lan.dhcpv6='disabled'
    uci -q delete dhcp.lan.ra_flags || true
    DHCP_CHANGED="1"
fi
if [ "\$DHCP_CHANGED" = "1" ]; then
    uci commit dhcp
    /etc/init.d/dnsmasq restart || true
    /etc/init.d/odhcpd restart || true
fi

# Wireless configuration (generate default config if empty, then apply both radios)
[ -s /etc/config/wireless ] || wifi config
for radio in \$(uci show wireless | grep "=wifi-device" | cut -d. -f2 | cut -d= -f1); do
    band=\$(uci -q get wireless.\${radio}.band || echo "")
    uci set wireless.\${radio}.country=$(sh_sq "$COUNTRY_CODE")
    uci set wireless.\${radio}.disabled='0'
    if [ "\$band" = "2g" ]; then
        uci set wireless.\${radio}.channel='${CH_2G}'
        uci set wireless.\${radio}.htmode='HE20'
    elif [ "\$band" = "5g" ]; then
        uci set wireless.\${radio}.channel='${CH_5G}'
        uci set wireless.\${radio}.htmode='HE80'
    fi
done

for iface in \$(uci show wireless | grep "=wifi-iface" | cut -d. -f2 | cut -d= -f1); do
    dev=\$(uci -q get wireless.\${iface}.device || echo "")
    band=\$(uci -q get wireless.\${dev}.band || echo "")
    uci set wireless.\${iface}.network='lan'
    uci set wireless.\${iface}.mode='ap'
    uci set wireless.\${iface}.disabled='0'
    if [ "\$band" = "2g" ]; then
        uci set wireless.\${iface}.ssid=$(sh_sq "$SSID_2G")
        uci set wireless.\${iface}.encryption='${WIFI_2G_ENC}'
        uci set wireless.\${iface}.key=$(sh_sq "$WIFI_PASS_2G")
    elif [ "\$band" = "5g" ]; then
        uci set wireless.\${iface}.ssid=$(sh_sq "$SSID_5G")
        uci set wireless.\${iface}.encryption='sae-mixed'
        uci set wireless.\${iface}.key=$(sh_sq "$WIFI_PASS_5G")
    fi
done
uci commit wireless
# Defer wifi reload until the end so Wi-Fi clients do not drop SSH mid-transfer
EOF

PKGS=""
OFFLINE_GROUPS=""
if [ "$ENABLE_SQM" = "y" ]; then
    PKGS="$PKGS sqm-scripts luci-app-sqm"
    OFFLINE_GROUPS="$OFFLINE_GROUPS sqm"
fi
if [ "$ENABLE_ADGUARD" = "y" ]; then
    PKGS="$PKGS adguardhome luci-app-adguardhome"
    OFFLINE_GROUPS="$OFFLINE_GROUPS adguard"
fi
if [ "$INSTALL_MON" = "y" ]; then
    PKGS="$PKGS nlbwmon luci-app-nlbwmon vnstat2 vnstati2 luci-app-vnstat2 luci-app-statistics collectd collectd-mod-cpu collectd-mod-memory collectd-mod-thermal collectd-mod-interface collectd-mod-iwinfo collectd-mod-load collectd-mod-network collectd-mod-rrdtool collectd-mod-wireless iperf3"
    OFFLINE_GROUPS="$OFFLINE_GROUPS mon"
fi
if [ "$INSTALL_TAILSCALE" = "y" ]; then
    PKGS="$PKGS tailscale luci-app-tailscale-community"
    OFFLINE_GROUPS="$OFFLINE_GROUPS tailscale"
fi
if [ "$INSTALL_LOOKOUT" = "y" ]; then
    PKGS="$PKGS lua luci-lib-nixio"
    OFFLINE_GROUPS="$OFFLINE_GROUPS lookout"
fi
if [ "$ENABLE_EASYWRT" = "y" ]; then
    PKGS="$PKGS lua luci-lib-jsonc"
    OFFLINE_GROUPS="$OFFLINE_GROUPS easywrt"
fi

SUBNET_CIDR=$(subnet_24_cidr "$NEW_LAN_IP")

# Always set root password BEFORE switching LAN IP or closing SSH
if [ "$SET_ADMIN_PASS" = "y" ]; then
    info "Setting router admin (root) password..."
    run_ssh "sh -s" <<EOF
set -e
printf '%s\n%s\n' $(sh_sq "$ROOT_PASS") $(sh_sq "$ROOT_PASS") | passwd root >/dev/null 2>&1
EOF
    ok "Router admin password set."
fi

apply_network_and_wifi() {
    if [ "$TARGET_IP" != "$NEW_LAN_IP" ]; then
        info "Applying Wi-Fi changes and switching LAN IP from ${TARGET_IP} -> ${NEW_LAN_IP}/24 (255.255.255.0)..."
        run_ssh "uci set network.lan.ipaddr='${NEW_LAN_IP}/24' && uci set network.lan.netmask='255.255.255.0' && uci commit network && (sleep 1 && wifi reload && /etc/init.d/network restart && sleep 2 && /etc/init.d/dnsmasq restart) >/dev/null 2>&1 &" || true
        cleanup_ssh
        sleep 3
    else
        info "Applying Wi-Fi changes..."
        run_ssh "(sleep 1 && wifi reload && /etc/init.d/dnsmasq restart) >/dev/null 2>&1 &" || true
        cleanup_ssh
        sleep 2
    fi
}

configure_selected_features() {

    if [ "$ENABLE_SQM" = "y" ]; then
        info "Configuring SQM CAKE..."
        run_ssh "sh -s" <<EOF
set -e
WAN_DEV=\$(uci -q get network.wan.device || uci -q get network.wan.ifname || echo "wan")
uci -q delete sqm.eth1 || true
uci set sqm.eth1=queue
uci set sqm.eth1.interface="\${WAN_DEV}"
uci set sqm.eth1.download='${DOWN_KBPS}'
uci set sqm.eth1.upload='${UP_KBPS}'
uci set sqm.eth1.qdisc='cake'
uci set sqm.eth1.script='piece_of_cake.qos'
uci set sqm.eth1.linklayer='ethernet'
uci set sqm.eth1.overhead='44'
uci set sqm.eth1.enabled='1'
uci commit sqm
/etc/init.d/sqm enable
/etc/init.d/sqm restart || true
EOF
    fi

    if [ "$INSTALL_MON" = "y" ]; then
        info "Configuring nlbwmon, vnstat2, collectd (RAM RRDs), and iperf3 auto-start..."
        run_ssh "sh -s" <<EOF
set -e
uci -q delete nlbwmon.@nlbwmon[0].local_network || true
uci add_list nlbwmon.@nlbwmon[0].local_network='${SUBNET_CIDR}'
uci commit nlbwmon
/etc/init.d/nlbwmon enable && /etc/init.d/nlbwmon restart
/etc/init.d/vnstat enable && /etc/init.d/vnstat start

WAN_DEV=\$(uci -q get network.wan.device || uci -q get network.wan.ifname || echo "wan")
STAT_IFACES="br-lan \${WAN_DEV}"
grep -q "wifi-device" /etc/config/wireless 2>/dev/null && STAT_IFACES="\${STAT_IFACES} phy0-ap0 phy1-ap0"
uci set luci_statistics.collectd.Interval='30'
uci set luci_statistics.collectd_rrdtool.enable='1'
uci set luci_statistics.collectd_rrdtool.DataDir='/tmp/rrd'
uci set luci_statistics.collectd_rrdtool.backup='0'
uci set luci_statistics.collectd_interface.enable='1'
uci set luci_statistics.collectd_interface.IgnoreSelected='0'
uci set luci_statistics.collectd_interface.Interfaces="\${STAT_IFACES}"
uci set luci_statistics.collectd_iwinfo.enable='1'
uci set luci_statistics.collectd_cpu.enable='1'
uci set luci_statistics.collectd_memory.enable='1'
uci set luci_statistics.collectd_load.enable='1'
uci commit luci_statistics
/etc/init.d/luci_statistics enable && /etc/init.d/luci_statistics restart
/etc/init.d/collectd enable

cat << "IPERF_EOF" > /etc/init.d/iperf3
#!/bin/sh /etc/rc.common
START=99
USE_PROCD=1
start_service() {
    procd_open_instance
    procd_set_param command /usr/bin/iperf3 -s
    procd_set_param respawn
    procd_close_instance
}
IPERF_EOF
chmod +x /etc/init.d/iperf3
/etc/init.d/iperf3 enable && /etc/init.d/iperf3 restart
grep -qxF "/etc/init.d/iperf3" /etc/sysupgrade.conf || echo "/etc/init.d/iperf3" >> /etc/sysupgrade.conf
EOF
    fi

    if [ "$ENABLE_ADGUARD" = "y" ]; then
        REV_ARPA=$(reverse_24_arpa "$NEW_LAN_IP")
        info "Running AdGuard Home initial setup..."
        ADG_JSON=$(python3 -c '
import json, sys
print(json.dumps({
    "web": {"ip": "0.0.0.0", "port": 3000, "status": 0, "can_autofix": False},
    "dns": {"ip": "0.0.0.0", "port": 5353, "status": 0, "can_autofix": False},
    "username": sys.argv[1],
    "password": sys.argv[2],
}))
' "$ADG_USER" "$ADG_PASS")

        run_ssh "sh -s" <<EOF
set -e
/etc/init.d/adguardhome enable
/etc/init.d/adguardhome restart
if [ ! -s /etc/adguardhome/adguardhome.yaml ]; then
    i=0
    while [ \$i -lt 15 ]; do
        netstat -tln 2>/dev/null | grep -q ':3000 ' && break
        sleep 1
        i=\$((i + 1))
    done
    wget -q --header="Content-Type: application/json" --post-data=$(sh_sq "$ADG_JSON") -O /dev/null http://127.0.0.1:3000/control/install/configure
    i=0
    while [ \$i -lt 10 ]; do
        [ -s /etc/adguardhome/adguardhome.yaml ] && break
        sleep 1
        i=\$((i + 1))
    done
fi
[ -s /etc/adguardhome/adguardhome.yaml ]
EOF

        info "Configuring AdGuard Home on port 53 (dual DoH, 0 ratelimit, optimistic cache, 1d logs)..."
        TMP_YAML="/tmp/adg_friend_$$.yaml"
        run_ssh "cat /etc/adguardhome/adguardhome.yaml" > "$TMP_YAML"
        python3 - "$TMP_YAML" <<'PYEOF'
import sys

p = sys.argv[1]
with open(p) as f:
    lines = f.read().splitlines()

out = []
section = None
in_upstream = False
in_bootstrap = False
in_ptr = False
for line in lines:
    if line and not line.startswith(" "):
        section = line.split(":", 1)[0]
        in_upstream = in_bootstrap = in_ptr = False

    if section == "dns":
        if line == "  upstream_dns:":
            in_upstream = True
            out.extend([
                "  upstream_dns:",
                "    - https://cloudflare-dns.com/dns-query",
                "    - https://dns.google/dns-query",
                "    - '[/lan/]127.0.0.1:5354'",
                "    - '[//]127.0.0.1:5354'",
            ])
            continue
        if in_upstream:
            if line.startswith("    - "):
                continue
            in_upstream = False

        if line == "  bootstrap_dns:":
            in_bootstrap = True
            out.extend([
                "  bootstrap_dns:",
                "    - 1.1.1.1",
                "    - 8.8.8.8",
                "    - 1.0.0.1",
                "    - 8.8.4.4",
            ])
            continue
        if in_bootstrap:
            if line.startswith("    - "):
                continue
            in_bootstrap = False

        if line == "  local_ptr_upstreams: []" or line == "  local_ptr_upstreams:":
            in_ptr = (line == "  local_ptr_upstreams:")
            out.extend(["  local_ptr_upstreams:", "    - 127.0.0.1:5354"])
            continue
        if in_ptr:
            if line.startswith("    - "):
                continue
            in_ptr = False

        if line.startswith("  port:"):
            line = "  port: 53"
        elif line.startswith("  ratelimit:"):
            line = "  ratelimit: 0"
        elif line.startswith("  cache_optimistic:"):
            line = "  cache_optimistic: true"
        elif line.startswith("  enable_dnssec:"):
            line = "  enable_dnssec: false"
    elif section == "querylog":
        if line.startswith("  interval:"):
            line = "  interval: 1d"

    out.append(line)

with open(p + ".new", "w") as f:
    f.write("\n".join(out) + "\n")
PYEOF

        run_ssh "cat > /tmp/adg.yaml.new" < "${TMP_YAML}.new"
        rm -f "$TMP_YAML" "${TMP_YAML}.new"

        run_ssh "sh -s" <<EOF
set -e
/usr/bin/AdGuardHome --check-config --config /tmp/adg.yaml.new --work-dir /var/lib/adguardhome --no-check-update
cp -f /tmp/adg.yaml.new /etc/adguardhome/adguardhome.yaml
chown adguardhome:adguardhome /etc/adguardhome/adguardhome.yaml
chmod 600 /etc/adguardhome/adguardhome.yaml
rm -f /tmp/adg.yaml.new

uci -q delete adguardhome.config.jail_mount || true
uci add_list adguardhome.config.jail_mount='/tmp/dhcp.leases'
uci commit adguardhome

# Move dnsmasq to 5354 and ALWAYS set DHCP Option 6 (${NEW_LAN_IP})!
uci set dhcp.@dnsmasq[0].port='5354'
uci -q delete dhcp.@dnsmasq[0].server || true
uci add_list dhcp.@dnsmasq[0].server='/${REV_ARPA}/'
uci set dhcp.@dnsmasq[0].noresolv='1'
uci -q delete dhcp.lan.dhcp_option || true
uci add_list dhcp.lan.dhcp_option='6,${NEW_LAN_IP}'
uci commit dhcp

/etc/init.d/dnsmasq restart
sleep 1
/etc/init.d/adguardhome restart
sleep 3
nslookup localhost 127.0.0.1 >/dev/null
if ping -c 1 -W 2 1.1.1.1 >/dev/null 2>&1; then
    nslookup google.com 127.0.0.1 >/dev/null || true
fi
EOF
        info "AdGuard Home verified active on :53 with DHCP Option 6=${NEW_LAN_IP}!"
    fi

    if [ "$INSTALL_TAILSCALE" = "y" ]; then
        info "Configuring Tailscale..."
        if [ "$UPGRADE_TS_BIN" = "y" ]; then
            if run_ssh "ping -c 1 -W 2 1.1.1.1 >/dev/null 2>&1"; then
                info "Fetching latest official arm64 Tailscale binary..."
                run_ssh "sh -s" <<'EOF'
set -e
ARCH=$(uname -m)
if [ "$ARCH" = "aarch64" ]; then
    VER=$(wget -qO- https://pkgs.tailscale.com/stable/?mode=json | sed -n 's/.*"TarballsVersion":"\([^"]*\)".*/\1/p')
    if [ -z "$VER" ]; then
        VER=$(wget -qO- https://pkgs.tailscale.com/stable/ | grep -oE 'tailscale_[0-9]+\.[0-9]+\.[0-9]+_arm64\.tgz' | head -n1 | sed 's/tailscale_//;s/_arm64.tgz//')
    fi
    if [ -n "$VER" ]; then
        cd /tmp
        wget -q -O ts.tgz "https://pkgs.tailscale.com/stable/tailscale_${VER}_arm64.tgz"
        tar -xzf ts.tgz
        /etc/init.d/tailscale stop || true
        cp -f "/tmp/tailscale_${VER}_arm64/tailscale" /usr/sbin/tailscale
        cp -f "/tmp/tailscale_${VER}_arm64/tailscaled" /usr/sbin/tailscaled
        rm -f /usr/bin/tailscale && ln -sf /usr/sbin/tailscale /usr/bin/tailscale
        rm -rf /tmp/ts.tgz "/tmp/tailscale_${VER}_arm64"
    fi
fi
EOF
            else
                info "Router is offline — keeping bundled Tailscale package (v1.106.4-r2)."
            fi
        fi

        run_ssh "sh -s" <<'EOF'
set -e
sed -i '/net.ipv4.ip_forward/d;/net.ipv6.conf.all.forwarding/d' /etc/sysctl.conf
echo "net.ipv4.ip_forward = 1" >> /etc/sysctl.conf
echo "net.ipv6.conf.all.forwarding = 1" >> /etc/sysctl.conf
sysctl -p >/dev/null 2>&1 || true

uci set network.tailscale=interface
uci set network.tailscale.proto='none'
uci set network.tailscale.device='tailscale0'
uci commit network

uci -q delete firewall.tailscale_zone || true
uci set firewall.tailscale_zone=zone
uci set firewall.tailscale_zone.name='tailscale'
uci add_list firewall.tailscale_zone.network='tailscale'
uci set firewall.tailscale_zone.input='ACCEPT'
uci set firewall.tailscale_zone.output='ACCEPT'
uci set firewall.tailscale_zone.forward='ACCEPT'
uci set firewall.tailscale_zone.masq='1'

uci -q delete firewall.tailscale_lan_fwd || true
uci set firewall.tailscale_lan_fwd=forwarding
uci set firewall.tailscale_lan_fwd.src='tailscale'
uci set firewall.tailscale_lan_fwd.dest='lan'

uci -q delete firewall.lan_tailscale_fwd || true
uci set firewall.lan_tailscale_fwd=forwarding
uci set firewall.lan_tailscale_fwd.src='lan'
uci set firewall.lan_tailscale_fwd.dest='tailscale'

uci -q delete firewall.tailscale_wan_fwd || true
uci set firewall.tailscale_wan_fwd=forwarding
uci set firewall.tailscale_wan_fwd.src='tailscale'
uci set firewall.tailscale_wan_fwd.dest='wan'

uci commit firewall
/etc/init.d/firewall restart
/etc/init.d/tailscale enable
/etc/init.d/tailscale restart
EOF
    fi

    if [ "$ENABLE_EASYWRT" = "y" ]; then
        info "Configuring EasyWRT UI + Live Topology (RAM storage, bloated schedules off)..."
        if [ -d "$EASYWRT_CUSTOM_SRC" ]; then
            COPYFILE_DISABLE=1 tar --exclude='.DS_Store' --exclude='._*' -C "$EASYWRT_CUSTOM_SRC" -czf - . | run_ssh "tar -xzf - -C / && chmod +x /www/cgi-bin/ew-topo"
        fi
        if [ -f "${LOOKOUT_SRC}/www/icons.js" ]; then
            run_ssh "mkdir -p /www/luci-static/easywrt && cat > /www/luci-static/easywrt/lookout-icons.js" < "${LOOKOUT_SRC}/www/icons.js"
        fi

        ADG_LINK_JSON=""
        if [ "$ENABLE_ADGUARD" = "y" ]; then
            ADG_LINK_JSON=$(python3 -c '
import json, sys
print(json.dumps({"user": sys.argv[1], "password": sys.argv[2], "host": "127.0.0.1", "port": 3000}))
' "$ADG_USER" "$ADG_PASS")
        fi

        run_ssh "sh -s" <<EOF
set -e
if [ -x /etc/uci-defaults/99-easywrt ]; then
    sh /etc/uci-defaults/99-easywrt >/dev/null 2>&1 || true
    rm -f /etc/uci-defaults/99-easywrt
fi

uci set luci.themes.EasyWRT='/luci-static/easywrt'
uci set luci.main.mediaurlbase='/luci-static/easywrt'
uci set luci.main.easywrt_previous='/luci-static/bootstrap'
uci commit luci

for svc in easywrt-aps easywrt-cloud; do
    if [ -x "/etc/init.d/\${svc}" ]; then
        "/etc/init.d/\${svc}" stop >/dev/null 2>&1 || true
        "/etc/init.d/\${svc}" disable >/dev/null 2>&1 || true
    fi
done
[ -f /etc/config/cortex-chanai ] && { uci set cortex-chanai.settings.enabled='0'; uci commit cortex-chanai; }
[ -f /etc/config/cortex-latency ] && { uci set cortex-latency.settings.enabled='0'; uci commit cortex-latency; }
[ -f /etc/config/cortex-speedtest ] && { uci set cortex-speedtest.schedule.enabled='0'; uci commit cortex-speedtest; }

mkdir -p /etc/cortex && chmod 700 /etc/cortex
printf '1' > /etc/cortex/isp-enabled && chmod 600 /etc/cortex/isp-enabled

mkdir -p /etc/easywrt-activity && chmod 700 /etc/easywrt-activity
RAND_UUID=\$(cat /proc/sys/kernel/random/uuid 2>/dev/null || echo "00000000-0000-4000-8000-000000000001")
printf '{ "mode": "ram", "key": "%s" }\n' "\$RAND_UUID" > /etc/easywrt-activity/storage.json
chmod 600 /etc/easywrt-activity/storage.json

if [ -n $(sh_sq "$ADG_LINK_JSON") ]; then
    mkdir -p /etc/easywrt-protection && chmod 700 /etc/easywrt-protection
    printf '%s\n' $(sh_sq "$ADG_LINK_JSON") > /etc/easywrt-protection/access.json
    chmod 600 /etc/easywrt-protection/access.json
fi

rm -rf /tmp/luci-indexcache* /tmp/luci-modulecache/*
/etc/init.d/uhttpd reload >/dev/null 2>&1 || true
EOF
    fi

    run_ssh "/etc/init.d/rpcd restart"

    if [ "$INSTALL_LOOKOUT" = "y" ]; then
        info "Installing Lookout real-time dashboard on ${NEW_LAN_IP}:8080..."
        COPYFILE_DISABLE=1 tar --exclude='.DS_Store' --exclude='._*' -C "$LOOKOUT_SRC" -czf - . | run_ssh "mkdir -p /opt/lookout/data/days /tmp/netdash && tar -xzf - -C /opt/lookout && chown -R root:root /opt/lookout && chmod +x /opt/lookout/www/api/x /opt/lookout/uninstall.sh /opt/lookout/lookout.init"
        run_ssh "sh -s" <<EOF
set -e
sed -i "s|ND_LAN_IP=[^ ]*|ND_LAN_IP=${NEW_LAN_IP}|g" /opt/lookout/lookout.init
grep -q "ND_LAN_IP=" /opt/lookout/lookout.init || sed -i "s|ND_WAN=wan|ND_WAN=wan ND_LAN_IP=${NEW_LAN_IP}|" /opt/lookout/lookout.init
cp /opt/lookout/lookout.init /etc/init.d/lookout
chmod +x /etc/init.d/lookout
/etc/init.d/lookout enable
/etc/init.d/lookout restart

uci set uhttpd.lookout=uhttpd
uci set uhttpd.lookout.listen_http="0.0.0.0:8080"
uci set uhttpd.lookout.home="/opt/lookout/www"
uci set uhttpd.lookout.cgi_prefix="/api"
uci set uhttpd.lookout.rfc1918_filter="0"
uci set uhttpd.lookout.script_timeout="30"
uci set uhttpd.lookout.network_timeout="30"
uci commit uhttpd
/etc/init.d/uhttpd reload
EOF
        info "Lookout dashboard active on http://${NEW_LAN_IP}:8080 (ISP auto-detection enabled)!"
    fi
}

INSTALL_MODE="none"
if [ -n "$OFFLINE_GROUPS" ]; then
    REL_INFO=$(run_ssh ". /etc/openwrt_release 2>/dev/null || true; printf '%s|%s|%s' \"\${DISTRIB_TARGET:-}\" \"\${DISTRIB_RELEASE:-}\" \"\${DISTRIB_ARCH:-}\"")
    IFS='|' read -r ROUTER_TARGET ROUTER_RELEASE ROUTER_ARCH <<< "$REL_INFO"

    if [ -d "${OFFLINE_DIR}/apks" ] && [ -d "${OFFLINE_DIR}/groups" ] && [ "$ROUTER_TARGET" = "mediatek/filogic" ] && [ "$ROUTER_RELEASE" = "25.12.6" ]; then
        INSTALL_MODE="offline"
        ok "Offline bundle matched (${ROUTER_TARGET} / ${ROUTER_RELEASE}) — no internet required!"

        STAGE_LIST="/tmp/openwrt_offline_list_$$.txt"
        : > "$STAGE_LIST"
        for grp in $OFFLINE_GROUPS; do
            if [ -f "${OFFLINE_DIR}/groups/${grp}.list" ]; then
                cat "${OFFLINE_DIR}/groups/${grp}.list" >> "$STAGE_LIST"
            fi
        done
        sort -u -o "$STAGE_LIST" "$STAGE_LIST"
        APK_COUNT=$(wc -l < "$STAGE_LIST" | tr -d ' ')

        info "Streaming ${APK_COUNT} offline packages (${OFFLINE_GROUPS# }) to router and installing..."
        COPYFILE_DISABLE=1 tar -C "${OFFLINE_DIR}/apks" -T "$STAGE_LIST" -czf - | run_ssh "rm -rf /tmp/offline_apks && mkdir -p /tmp/offline_apks && tar -xzf - -C /tmp/offline_apks"
        rm -f "$STAGE_LIST"

        run_ssh "apk --no-network --allow-untrusted --force-non-repository --repositories-file /dev/null add /tmp/offline_apks/*.apk && rm -rf /tmp/offline_apks"
        configure_selected_features
        apply_network_and_wifi
    else
        INSTALL_MODE="online"
        warn "Router target is ${ROUTER_TARGET:-unknown} (${ROUTER_RELEASE:-unknown}); offline bundle supports mediatek/filogic 25.12.6. Falling back to WAN online install."
        apply_network_and_wifi

        echo ""
        section "Step 2" "Online Package Installation (Plug in WAN)"
        echo "  1. Plug the ISP modem/ONT into the router's BLUE WAN port."
        echo "  2. If your Mac Ethernet hasn't renewed into ${SUBNET_CIDR} yet,"
        echo "     unplug & replug Ethernet (or click Renew DHCP Lease)."
        echo ""
        printf '  Press Enter once WAN is plugged in and Mac is on %s...' "$SUBNET_CIDR" >&2
        read -r _

        info "Waiting for ${NEW_LAN_IP}..."
        for _ in $(seq 1 20); do
            if ping -c 1 -W 1 "$NEW_LAN_IP" >/dev/null 2>&1; then
                break
            fi
            sleep 1
        done

        open_ssh_mux "$NEW_LAN_IP"

        info "Bringing up WAN interface & checking internet connectivity..."
        run_ssh "ifup wan >/dev/null 2>&1 || true"
        for _ in $(seq 1 10); do
            if run_ssh "ping -c 1 -W 2 1.1.1.1 >/dev/null 2>&1"; then
                break
            fi
            sleep 2
        done
        if ! run_ssh "ping -c 1 -W 3 1.1.1.1 >/dev/null 2>&1"; then
            err "Router has no WAN internet yet! Core Wi-Fi + LAN setup succeeded; re-run or connect WAN and check Network -> Interfaces."
            exit 1
        fi

        info "Ensuring WAN DNS is set..."
        run_ssh "printf 'nameserver 1.1.1.1\nnameserver 8.8.8.8\n' > /etc/resolv.conf"

        info "Updating package lists & installing:${PKGS}"
        run_ssh "apk update && apk add ${PKGS}"

        if [ "$ENABLE_EASYWRT" = "y" ]; then
            info "Installing EasyWRT package..."
            if [ -f "${OFFLINE_DIR}/apks/luci-theme-easywrt-1.1.0-r17.apk" ]; then
                run_ssh "cat > /tmp/easywrt.apk" < "${OFFLINE_DIR}/apks/luci-theme-easywrt-1.1.0-r17.apk"
            else
                run_ssh "wget -q -O /tmp/easywrt.apk 'https://github.com/wpfyorg/EasyWRT/releases/download/v1.1.0-r17/luci-theme-easywrt-1.1.0-r17.apk'"
            fi
            run_ssh "apk --no-network --allow-untrusted --force-non-repository --repositories-file /dev/null add /tmp/easywrt.apk && rm -f /tmp/easywrt.apk"
        fi

        configure_selected_features
    fi
else
    apply_network_and_wifi
fi

echo ""
printf '\033[1;32m╔══════════════════════════════════════════════════════════════╗\033[0m\n'
printf '\033[1;32m║\033[0m  \033[1marunofhyd · ROUTER READY!\033[0m                                   \033[1;32m║\033[0m\n'
printf '\033[1;32m╚══════════════════════════════════════════════════════════════╝\033[0m\n'
if [ "$ENABLE_EASYWRT" = "y" ]; then
    echo "  Dashboard UI  : http://${NEW_LAN_IP} (EasyWRT + Advanced LuCI)"
else
    echo "  LuCI Web UI   : http://${NEW_LAN_IP}"
fi
echo "  Admin Login   : root ($([ "$SET_ADMIN_PASS" = "y" ] && echo "Password: ${ROOT_PASS}" || echo "no password set!"))"
echo "  5 GHz Wi-Fi   : ${SSID_5G}  |  Password: ${WIFI_PASS_5G}  (Ch ${CH_5G}, HE80)"
echo "  2.4 GHz Wi-Fi : ${SSID_2G}  |  Password: ${WIFI_PASS_2G}  (Ch ${CH_2G}, HE20)"
echo "  DHCP Pool     : $([ "$CAFE_DHCP" = "y" ] && echo "Cafe mode (2h leases, 200 IPs)" || echo "Standard home (12h leases)")"
[ "$ENABLE_SQM" = "y" ]        && echo "  SQM CAKE      : Enabled (${DOWN_KBPS} down / ${UP_KBPS} up kbps)"
[ "$ENABLE_ADGUARD" = "y" ]    && echo "  AdGuard Home  : http://${NEW_LAN_IP}:3000  (${ADG_USER} / ${ADG_PASS}, DNS verified on :53)"
[ "$INSTALL_MON" = "y" ]       && echo "  Monitoring    : Bandwidth Monitor, vnStat, Statistics Graphs, iperf3 :5201"
[ "$INSTALL_LOOKOUT" = "y" ]   && echo "  Lookout UI    : http://${NEW_LAN_IP}:8080 (auto ISP detection, no key)"
if [ "$INSTALL_TAILSCALE" = "y" ]; then
    echo ""
    echo "  To link Tailscale, SSH into root@${NEW_LAN_IP} and run:"
    echo "    tailscale up --advertise-routes=${SUBNET_CIDR} --advertise-exit-node --accept-dns=false"
fi
if [ "$INSTALL_MODE" = "offline" ]; then
    echo ""
    echo "  Offline setup complete! Plug your ISP modem into the BLUE WAN port whenever ready,"
    echo "  then reconnect Ethernet or join ${SSID_5G} and open http://${NEW_LAN_IP}"
fi
echo "  Support       : arunthomashyd@gmail.com"
echo ""
echo "Reconnect Ethernet or join ${SSID_5G} to verify browsing cleanly."
