#!/usr/bin/env bash
#
# arunofhyd · OpenWrt 25.12+ Wireless WDS Extender Provisioner (JIDU6101 / JIDU6411)
# Turns a freshly flashed OpenWrt router into a seamless WDS Wireless Extender
# (same Wi-Fi names, single subnet, optional RGB Placement + Status LED beacon).
#
# Usage:
#   chmod +x setup_jio_extender.sh
#   ./setup_jio_extender.sh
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
    printf '\033[1;35m── %s %s\033[0m\n' "$title" "$bar" >&2
}
info()    { printf '\033[36m[INFO]\033[0m %s\n' "$*"; }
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

prompt_required() {
    local prompt_text="$1"
    local val
    while true; do
        printf '  %s: ' "$prompt_text" >&2
        read -r val
        if [ -n "$val" ]; then
            printf '%s' "$val"
            return 0
        fi
        warn "This field cannot be empty."
    done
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
    local default_ans="$2"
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

sh_sq() {
    printf "'%s'" "$(printf '%s' "$1" | sed "s/'/'\\\\''/g")"
}

CTRL_SOCK=""
ACTIVE_IP=""
cleanup_ssh() {
    if [ -n "$CTRL_SOCK" ] && [ -S "$CTRL_SOCK" ]; then
        ssh -S "$CTRL_SOCK" -O exit "root@${ACTIVE_IP}" >/dev/null 2>&1 || true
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
    CTRL_SOCK="/tmp/openwrt_ext_mux_$$"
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
printf '\033[1;35m╔══════════════════════════════════════════════════════════════╗\033[0m\n'
printf '\033[1;35m║\033[0m  \033[1marunofhyd · OpenWrt Wireless WDS Extender Setup\033[0m             \033[1;35m║\033[0m\n'
printf '\033[1;35m║\033[0m  \033[2mJIDU6101 / JIDU6411 · Seamless WDS Mesh + RGB LED Beacon\033[0m    \033[1;35m║\033[0m\n'
printf '\033[1;35m╚══════════════════════════════════════════════════════════════╝\033[0m\n'
echo ""
echo "Prerequisites:"
echo "  1. Extender router is freshly flashed to OpenWrt 25.12+ (default 192.168.1.1)."
echo "  2. Plug Mac/PC Ethernet into a YELLOW LAN port on the extender (Wi-Fi OFF on Mac)."
echo "  3. Keep the BLUE WAN port UNPLUGGED."
echo ""

section "1/3" "Extender Connection & IP"
TARGET_IP=$(prompt_default "Current extender SSH IP" "192.168.1.1")
MAIN_ROUTER_IP=$(prompt_default "Main router LAN IP (e.g. 192.168.2.1 or 192.168.3.1)" "192.168.2.1")
MAIN_PFX=$(printf '%s' "$MAIN_ROUTER_IP" | cut -d. -f1-3)
EXT_IP=$(prompt_default "Static IP for this extender" "${MAIN_PFX}.2")
EXT_HOSTNAME=$(prompt_default "Extender hostname" "OpenWrt-Extender")
COUNTRY_CODE=$(prompt_default "Wi-Fi Country Code (2-letter)" "IN")

section "2/3" "Main Router Wi-Fi Details (Case Sensitive!)"
printf '  \033[1;33m⚠️  Must match your main router EXACTLY\033[0m \033[2m(case, spaces, symbols).\033[0m\n'
echo ""

SSID_5G=$(prompt_required "Main router 5 GHz Wi-Fi Name (exact)")
PASS_5G=$(prompt_secret "Main router 5 GHz Wi-Fi Password (exact)" 8)
CH_5G=$(prompt_default "Main router 5 GHz Channel (must match main router)" "36")
STA_ENC=$(prompt_default "Main router 5 GHz encryption (sae-mixed or psk2)" "sae-mixed")

echo ""
SSID_2G=$(prompt_required "Main router 2.4 GHz Wi-Fi Name (exact)")
PASS_2G="$PASS_5G"
if ! prompt_yes_no "Use the same password for 2.4 GHz?" "y"; then
    PASS_2G=$(prompt_secret "Main router 2.4 GHz Wi-Fi Password (exact)" 8)
fi

echo ""
ENC_2G="psk2"
if prompt_yes_no "Is your main 2.4 GHz using WPA2/WPA3 Mixed? (No = standard WPA2-PSK)" "n"; then
    ENC_2G="sae-mixed"
fi

section "3/3" "Placement LED & Review"
INSTALL_LED_BEACON="y"
hint "Shows link quality via LED color (Blue = strong, Yellow = move closer, Red = disconnected)."
if ! prompt_yes_no "Install RGB LED Beacon (5m Placement Finder + Status colors)?" "y"; then
    INSTALL_LED_BEACON="n"
fi

echo ""
bold "── Extender Summary ───────────────────────────────────────────"
echo "  Main Router  : ${MAIN_ROUTER_IP}"
echo "  Extender IP  : ${EXT_IP}"
echo "  5 GHz Extend : ${SSID_5G} (Ch ${CH_5G}, ${STA_ENC})"
echo "  2.4 GHz AP   : ${SSID_2G} (${ENC_2G})"
echo "  LED Beacon   : ${INSTALL_LED_BEACON}"
echo ""
if ! prompt_yes_no "Proceed and configure extender now?" "y"; then
    echo "Cancelled."
    exit 0
fi

open_ssh_mux "$TARGET_IP"

info "Copying SSH key if present..."
if [ -f "$HOME/.ssh/id_ed25519.pub" ]; then
    PUBKEY_DATA=$(cat "$HOME/.ssh/id_ed25519.pub")
    run_ssh "mkdir -p /etc/dropbear && chmod 700 /etc/dropbear && (grep -qxF $(sh_sq "$PUBKEY_DATA") /etc/dropbear/authorized_keys 2>/dev/null || echo $(sh_sq "$PUBKEY_DATA") >> /etc/dropbear/authorized_keys) && chmod 600 /etc/dropbear/authorized_keys"
elif [ -f "$HOME/.ssh/id_rsa.pub" ]; then
    PUBKEY_DATA=$(cat "$HOME/.ssh/id_rsa.pub")
    run_ssh "mkdir -p /etc/dropbear && chmod 700 /etc/dropbear && (grep -qxF $(sh_sq "$PUBKEY_DATA") /etc/dropbear/authorized_keys 2>/dev/null || echo $(sh_sq "$PUBKEY_DATA") >> /etc/dropbear/authorized_keys) && chmod 600 /etc/dropbear/authorized_keys"
fi

info "Configuring WDS bridge, static LAN (${EXT_IP}), and disabling DHCP/firewall..."
run_ssh "sh -s" <<EOF
set -e
uci set system.@system[0].hostname=$(sh_sq "$EXT_HOSTNAME")
uci set system.@system[0].zonename='Asia/Kolkata'
uci set system.@system[0].timezone='IST-5:30'
uci commit system

# Disable DHCP server on extender (main router handles DHCP & DNS)
uci set dhcp.lan.ignore='1'
uci commit dhcp
/etc/init.d/dnsmasq disable || true
/etc/init.d/dnsmasq stop || true
/etc/init.d/odhcpd disable || true
/etc/init.d/odhcpd stop || true
/etc/init.d/firewall disable || true
/etc/init.d/firewall stop || true

# Wireless WDS setup: 5GHz STA (WDS) + 5GHz AP (WDS) + 2.4GHz AP
[ -s /etc/config/wireless ] || wifi config
RADIO_2G=""
RADIO_5G=""
for radio in \$(uci show wireless | grep "=wifi-device" | cut -d. -f2 | cut -d= -f1); do
    band=\$(uci -q get wireless.\${radio}.band || echo "")
    uci set wireless.\${radio}.country=$(sh_sq "$COUNTRY_CODE")
    uci set wireless.\${radio}.disabled='0'
    if [ "\$band" = "2g" ]; then
        RADIO_2G="\$radio"
        uci set wireless.\${radio}.channel='1'
        uci set wireless.\${radio}.htmode='HE20'
    elif [ "\$band" = "5g" ]; then
        RADIO_5G="\$radio"
        uci set wireless.\${radio}.channel=$(sh_sq "$CH_5G")
        uci set wireless.\${radio}.htmode='HE80'
    fi
done

while uci -q delete wireless.@wifi-iface[0]; do :; done

if [ -n "\$RADIO_5G" ]; then
    # 5GHz WDS backhaul client
    uci set wireless.wds_sta=wifi-iface
    uci set wireless.wds_sta.device="\$RADIO_5G"
    uci set wireless.wds_sta.network='lan'
    uci set wireless.wds_sta.mode='sta'
    uci set wireless.wds_sta.wds='1'
    uci set wireless.wds_sta.ssid=$(sh_sq "$SSID_5G")
    uci set wireless.wds_sta.encryption=$(sh_sq "$STA_ENC")
    uci set wireless.wds_sta.key=$(sh_sq "$PASS_5G")
    uci set wireless.wds_sta.disabled='0'

    # 5GHz AP for clients
    uci set wireless.ap_5g=wifi-iface
    uci set wireless.ap_5g.device="\$RADIO_5G"
    uci set wireless.ap_5g.network='lan'
    uci set wireless.ap_5g.mode='ap'
    uci set wireless.ap_5g.wds='1'
    uci set wireless.ap_5g.ssid=$(sh_sq "$SSID_5G")
    uci set wireless.ap_5g.encryption=$(sh_sq "$STA_ENC")
    uci set wireless.ap_5g.key=$(sh_sq "$PASS_5G")
    uci set wireless.ap_5g.disabled='0'
fi

if [ -n "\$RADIO_2G" ]; then
    uci set wireless.ap_2g=wifi-iface
    uci set wireless.ap_2g.device="\$RADIO_2G"
    uci set wireless.ap_2g.network='lan'
    uci set wireless.ap_2g.mode='ap'
    uci set wireless.ap_2g.wds='1'
    uci set wireless.ap_2g.ssid=$(sh_sq "$SSID_2G")
    uci set wireless.ap_2g.encryption=$(sh_sq "$ENC_2G")
    uci set wireless.ap_2g.key=$(sh_sq "$PASS_2G")
    uci set wireless.ap_2g.disabled='0'
fi

uci commit wireless
wifi reload
EOF

if [ "$INSTALL_LED_BEACON" = "y" ]; then
    info "Installing RGB LED Beacon service (5m Placement Finder + Purple/Blue/Hourly Morse)..."
    run_ssh "sh -s" <<'LEDEOF'
cat << 'EOF' > /usr/bin/extender_led_beacon.sh
#!/bin/sh
LED_R="/sys/class/leds/red:status/brightness"
LED_G="/sys/class/leds/green:status/brightness"
LED_B="/sys/class/leds/blue:status/brightness"

set_rgb() {
  echo "$1" > "$LED_R" 2>/dev/null || true
  echo "$2" > "$LED_G" 2>/dev/null || true
  echo "$3" > "$LED_B" 2>/dev/null || true
}
msleep() { /bin/sleep "$(awk "BEGIN {printf \"%.3f\", $1/1000}")"; }

rainbow_boot() {
  for c in "1 0 0" "1 1 0" "0 1 0" "0 1 1" "0 0 1" "1 0 1" "1 1 1"; do
    set -- $c; set_rgb "$1" "$2" "$3"; msleep 320
  done
  set_rgb 0 0 0; msleep 250
}

morse_digit() {
  case "$1" in
    0) code="-----" ;; 1) code=".----" ;; 2) code="..---" ;; 3) code="...--" ;; 4) code="....-" ;;
    5) code="....." ;; 6) code="-...." ;; 7) code="--..." ;; 8) code="---.." ;; 9) code="----." ;; *) code="" ;;
  esac
  i=1; len=${#code}
  while [ "$i" -le "$len" ]; do
    sym=$(printf "%s" "$code" | cut -c "$i")
    set_rgb 1 1 1
    if [ "$sym" = "-" ]; then msleep 450; else msleep 150; fi
    set_rgb 0 0 0; msleep 150; i=$((i + 1))
  done
}

get_client_count() {
  total=0
  for iface in $(iw dev 2>/dev/null | awk '$1=="Interface"{i=$2} $1=="type" && $2=="AP"{print i}'); do
    c=$(iw dev "$iface" station dump 2>/dev/null | grep -c "^Station" || true)
    total=$((total + c))
  done
  echo "$total"
}

run_hourly_show() {
  hh=$(date +%H)
  set_rgb 0 0 0; msleep 400
  morse_digit "$(printf "%s" "$hh" | cut -c 1)"; msleep 450
  morse_digit "$(printf "%s" "$hh" | cut -c 2)"
  set_rgb 0 0 0; msleep 1500
  cnt=$(get_client_count)
  if [ "$cnt" -le 0 ]; then
    set_rgb 1 0 0; msleep 180; set_rgb 0 0 0; msleep 180
    set_rgb 1 0 0; msleep 180; set_rgb 0 0 0
  else
    k=1; while [ "$k" -le "$cnt" ]; do set_rgb 0 1 0; msleep 260; set_rgb 0 0 0; msleep 260; k=$((k + 1)); done
  fi
  msleep 400
}

apply_health_color() {
  sta_dev=$(iw dev 2>/dev/null | awk '$1=="Interface"{i=$2} $1=="type" && $2=="managed"{print i; exit}')
  sig=""
  [ -n "$sta_dev" ] && sig=$(iw dev "$sta_dev" link 2>/dev/null | awk "/signal:/ {print \$2; exit}")
  cnt=$(get_client_count)
  read -r up_sec _ < /proc/uptime 2>/dev/null || up_sec=999
  up_sec=${up_sec%%.*}
  if [ -z "$sig" ]; then set_rgb 1 0 0; return; fi
  if [ "$up_sec" -lt 300 ]; then
    if [ "$sig" -lt -68 ] 2>/dev/null; then set_rgb 1 1 0; msleep 300; set_rgb 0 0 0
    elif [ "$sig" -le -50 ] 2>/dev/null; then set_rgb 0 1 1; msleep 220; set_rgb 0 0 0; msleep 160; set_rgb 0 1 1; msleep 220; set_rgb 0 0 0
    else set_rgb 0 0 1; fi
    return
  fi
  if [ "$sig" -lt -68 ] 2>/dev/null; then set_rgb 1 1 0
  elif [ "$cnt" -gt 0 ] 2>/dev/null; then set_rgb 1 0 1
  else set_rgb 0 0 1; fi
}

rainbow_boot
last_hour=""
prev_cnt=$(get_client_count)
while true; do
  set -- $(date '+%H %M')
  cur_h="$1"; cur_m="$2"
  if [ "$cur_m" = "00" ] && [ "$cur_h" != "$last_hour" ]; then last_hour="$cur_h"; run_hourly_show; fi
  cur_cnt=$(get_client_count)
  if [ "$cur_cnt" -gt "$prev_cnt" ]; then
    set_rgb 1 1 1; msleep 180; set_rgb 0 0 0; msleep 150
    set_rgb 1 1 1; msleep 180; set_rgb 0 0 0; msleep 150
  fi
  prev_cnt="$cur_cnt"
  apply_health_color
  sleep 2
done
EOF
chmod +x /usr/bin/extender_led_beacon.sh

cat << 'EOF' > /etc/init.d/extender_led
#!/bin/sh /etc/rc.common
START=96
USE_PROCD=1
start_service() {
    procd_open_instance
    procd_set_param command /usr/bin/extender_led_beacon.sh
    procd_set_param respawn
    procd_close_instance
}
EOF
chmod +x /etc/init.d/extender_led
/etc/init.d/extender_led enable
/etc/init.d/extender_led restart
LEDEOF
fi

info "Setting static LAN IP (${EXT_IP}) with gateway/DNS -> ${MAIN_ROUTER_IP}..."
run_ssh "sh -s" <<EOF || true
uci set network.lan.ipaddr='${EXT_IP}'
uci set network.lan.netmask='255.255.255.0'
uci set network.lan.gateway='${MAIN_ROUTER_IP}'
uci set network.lan.dns='${MAIN_ROUTER_IP}'
uci -q delete network.wan || true
uci -q delete network.wan6 || true
uci commit network
(sleep 1 && /etc/init.d/network restart) >/dev/null 2>&1 &
EOF
cleanup_ssh

echo ""
printf '\033[1;32m╔══════════════════════════════════════════════════════════════╗\033[0m\n'
printf '\033[1;32m║\033[0m  \033[1marunofhyd · EXTENDER READY!\033[0m                                \033[1;32m║\033[0m\n'
printf '\033[1;32m╚══════════════════════════════════════════════════════════════╝\033[0m\n'
  echo "  Extender LuCI : http://${EXT_IP}"
  echo "  Extending     : ${SSID_5G} (Ch ${CH_5G}) + ${SSID_2G}"
  echo "  Support       : arunthomashyd@gmail.com"
  echo "  Next Step     : Unplug Ethernet, place the extender halfway toward the weak-signal"
  echo "                  area, plug into power, and watch for the Cyan double-blink!"
echo ""
