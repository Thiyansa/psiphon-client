#!/bin/bash

# --- Colors for beautiful UI ---
RED='\033[1;31m'
GREEN='\033[1;32m'
YELLOW='\033[1;33m'
BLUE='\033[1;34m'
CYAN='\033[1;36m'
PURPLE='\033[1;35m'
WHITE='\033[1;37m'
GRAY='\033[0;90m'
NC='\033[0m' # No Color
BOLD='\033[1m'

# --- Configuration ---
BASE_DIR="/root/psiphon"
CONFIG_TEMPLATE="$BASE_DIR/psiphon.config"
STATE_FILE="$BASE_DIR/enabled_services.state"
RESTORE_SCRIPT="/usr/local/bin/multi-proxy-restore.sh"
SERVICE_FILE="/etc/systemd/system/multi-proxy-autostart.service"

OPERA_BINARY="/usr/local/bin/opera-proxy"
OPERA_DOWNLOAD_URL="https://github.com/Thiyansa/Opera-Proxy/releases/latest/download/opera-proxy.linux-amd64"

START_PORT=1081
TOR_PORT=9050

# Supported Psiphon regions (Ports 1081 - 1103)
REGIONS=("AT" "BE" "CA" "CH" "CZ" "DE" "DK" "ES" "FI" "FR" "GB" "IE" "IN" "IT" "JP" "NL" "NO" "PL" "RO" "RS" "SE" "SG" "US")

# Supported Opera regions (Ports 1104 - 1106 - SOCKS5)
OPERA_REGIONS=("opera-eu:EU:1104:Europe (EU)" "opera-as:AS:1105:Asia (AS)" "opera-am:AM:1106:Americas (AM)")

# --- Helper: Prevent Duplicate / Multi Screens ---
kill_screen_session() {
    local session_name="$1"
    local pids
    pids=$(screen -ls 2>/dev/null | grep -E "[[:space:]][0-9]+\.${session_name}[[:space:]]" | awk '{print $1}')
    for p in $pids; do
        screen -S "$p" -X quit >/dev/null 2>&1 || true
    done
    screen -wipe >/dev/null 2>&1 || true
}

# --- Helper: State File Management (For Auto-Start on Reboot) ---
init_state_file() {
    mkdir -p "$BASE_DIR"
    touch "$STATE_FILE"
}

add_state() {
    local entry="$1"
    init_state_file
    if ! grep -qxF "$entry" "$STATE_FILE"; then
        echo "$entry" >> "$STATE_FILE"
    fi
}

remove_state() {
    local entry="$1"
    if [ -f "$STATE_FILE" ]; then
        grep -vxF "$entry" "$STATE_FILE" > "${STATE_FILE}.tmp" && mv "${STATE_FILE}.tmp" "$STATE_FILE"
    fi
}

# --- Setup Systemd Auto-Start on VPS Reboot ---
setup_autostart() {
    init_state_file

    cat << 'EOF' > "$RESTORE_SCRIPT"
#!/bin/bash

BASE_DIR="/root/psiphon"
CONFIG_TEMPLATE="$BASE_DIR/psiphon.config"
STATE_FILE="$BASE_DIR/enabled_services.state"
OPERA_BINARY="/usr/local/bin/opera-proxy"
START_PORT=1081
REGIONS=("AT" "BE" "CA" "CH" "CZ" "DE" "DK" "ES" "FI" "FR" "GB" "IE" "IN" "IT" "JP" "NL" "NO" "PL" "RO" "RS" "SE" "SG" "US")

kill_screen_session() {
    local session_name="$1"
    local pids
    pids=$(screen -ls 2>/dev/null | grep -E "[[:space:]][0-9]+\.${session_name}[[:space:]]" | awk '{print $1}')
    for p in $pids; do
        screen -S "$p" -X quit >/dev/null 2>&1 || true
    done
    screen -wipe >/dev/null 2>&1 || true
}

get_region_port() {
    local target_r="$1"
    local idx=0
    for r in "${REGIONS[@]}"; do
        if [ "$r" == "$target_r" ]; then
            echo $((START_PORT + idx))
            return
        fi
        ((idx++))
    done
    echo 0
}

if [ ! -f "$STATE_FILE" ]; then
    exit 0
fi

while IFS= read -r line; do
    [ -z "$line" ] && continue
    type="${line%%:*}"
    val="${line#*:}"

    if [ "$type" == "psiphon" ] && [ -x "$BASE_DIR/psiphon" ] && [ -f "$CONFIG_TEMPLATE" ]; then
        port=$(get_region_port "$val")
        if [ "$port" -ne 0 ]; then
            r_dir="$BASE_DIR/$val"
            mkdir -p "$r_dir"
            conf_file="$r_dir/psiphon.config"
            cp "$CONFIG_TEMPLATE" "$conf_file"
            sed -i "s/\"EgressRegion\":[[:space:]]*\"[^\"]*\"/\"EgressRegion\": \"$val\"/" "$conf_file"
            sed -i "s/\"LocalSocksProxyPort\":[[:space:]]*[0-9]*/\"LocalSocksProxyPort\": $port/" "$conf_file"
            kill_screen_session "psiphon_$val"
            screen -dmS "psiphon_$val" bash -c "cd $r_dir && exec $BASE_DIR/psiphon -config $conf_file"
            sleep 0.5
        fi
    elif [ "$type" == "opera" ] && [ -x "$OPERA_BINARY" ]; then
        case "$val" in
            EU)
                kill_screen_session "opera-eu"
                screen -dmS opera-eu "$OPERA_BINARY" -country EU -bind-address 127.0.0.1:1104 -socks-mode
                ;;
            AS)
                kill_screen_session "opera-as"
                screen -dmS opera-as "$OPERA_BINARY" -country AS -bind-address 127.0.0.1:1105 -socks-mode
                ;;
            AM)
                kill_screen_session "opera-am"
                screen -dmS opera-am "$OPERA_BINARY" -country AM -bind-address 127.0.0.1:1106 -socks-mode
                ;;
        esac
        sleep 0.5
    fi
done < "$STATE_FILE"
EOF

    chmod +x "$RESTORE_SCRIPT"

    cat << EOF > "$SERVICE_FILE"
[Unit]
Description=Auto-Start Psiphon & Opera Multi-Proxy Screen Sessions
After=network-online.target
Wants=network-online.target

[Service]
Type=oneshot
ExecStart=$RESTORE_SCRIPT
RemainAfterExit=yes

[Install]
WantedBy=multi-user.target
EOF

    systemctl daemon-reload >/dev/null 2>&1
    systemctl enable multi-proxy-autostart.service >/dev/null 2>&1
}

# Function to calculate port for a given Psiphon region
get_region_port() {
    local target_r="$1"
    local idx=0
    for r in "${REGIONS[@]}"; do
        if [ "$r" == "$target_r" ]; then
            echo $((START_PORT + idx))
            return
        fi
        ((idx++))
    done
    echo 0
}

show_header() {
    clear
    echo -e "${CYAN}==================================================================${NC}"
    echo -e "${BOLD}${PURPLE}      Psiphon, Opera & Tor Multi-Proxy Manager (SOCKS5)           ${NC}"
    echo -e "${CYAN}==================================================================${NC}"
}

show_menu() {
    show_header
    echo -e "   ${BOLD}${YELLOW}MAIN MENU:${NC}"
    echo -e "   ${BLUE}1)${NC} Install Psiphon, Opera Proxy, Tor & Auto-Start"
    echo -e "   ${BLUE}2)${NC} Enable ${GREEN}${BOLD}ALL SERVICES${NC} (Psiphon + Opera + Tor)"
    echo -e "   ${CYAN}--------------------------------------------------------------${NC}"
    echo -e "   ${BLUE}3)${NC} Enable ${GREEN}${BOLD}ALL${NC} Psiphon Regions (SOCKS5: 1081-1103)"
    echo -e "   ${BLUE}4)${NC} Enable ${GREEN}SPECIFIC / MULTIPLE${NC} Psiphon Regions"
    echo -e "   ${BLUE}5)${NC} Disable ${RED}${BOLD}ALL${NC} Psiphon Regions"
    echo -e "   ${BLUE}6)${NC} Disable ${RED}SPECIFIC / MULTIPLE${NC} Psiphon Regions"
    echo -e "   ${CYAN}--------------------------------------------------------------${NC}"
    echo -e "   ${BLUE}7)${NC} Enable / Restart ${GREEN}${BOLD}Opera Proxy${NC} (SOCKS5: 1104-1106)"
    echo -e "   ${BLUE}8)${NC} Disable ${RED}${BOLD}Opera Proxy${NC}"
    echo -e "   ${CYAN}--------------------------------------------------------------${NC}"
    echo -e "   ${BLUE}9)${NC} Enable ${GREEN}${BOLD}Tor Proxy${NC} (SOCKS5: $TOR_PORT)"
    echo -e "   ${BLUE}10)${NC} Disable ${RED}${BOLD}Tor Proxy${NC}"
    echo -e "   ${CYAN}--------------------------------------------------------------${NC}"
    echo -e "   ${BLUE}11)${NC} ${BOLD}Live Status Dashboard${NC}"
    echo -e "   ${BLUE}12)${NC} ${RED}${BOLD}Uninstall Everything (100% Clean Cleanup)${NC}"
    echo -e "   ${BLUE}0)${NC} Exit"
    echo -e "${CYAN}==================================================================${NC}"
}

install_all() {
    show_header
    echo -e "${YELLOW}[1/4] Preparing system packages (screen, procps, tor, wget)...${NC}"
    apt-get update -y && apt-get install -y screen procps tor wget

    # Disable Tor auto-start until user explicitly enables it
    systemctl stop tor >/dev/null 2>&1
    systemctl disable tor >/dev/null 2>&1

    echo -e "\n${YELLOW}[2/4] Setting up Psiphon Client...${NC}"
    mkdir -p "$BASE_DIR"
    if [ ! -f "$BASE_DIR/psiphon" ]; then
        if [[ "$(uname -m)" == "x86_64" ]]; then
            wget -4 -q --show-progress -O "$BASE_DIR/psiphon" 'https://raw.githubusercontent.com/Thiyansa/psiphon-client/main/psiphon-x86_64'
        else
            wget -4 -q --show-progress -O "$BASE_DIR/psiphon" 'https://raw.githubusercontent.com/Thiyansa/psiphon-client/main/psiphon-aarch64'
        fi
        chmod +x "$BASE_DIR/psiphon"
    else
        echo -e "${GREEN}[✓] Psiphon binary already exists.${NC}"
    fi

    if [ ! -f "$CONFIG_TEMPLATE" ]; then
        wget -4 -q --show-progress -O "$CONFIG_TEMPLATE" 'https://raw.githubusercontent.com/Thiyansa/psiphon-client/main/psiphon.config'
    fi

    echo -e "\n${YELLOW}[3/4] Downloading Opera Proxy...${NC}"
    if wget -q --show-progress -O "$OPERA_BINARY" "$OPERA_DOWNLOAD_URL"; then
        chmod +x "$OPERA_BINARY"
        echo -e "${GREEN}[✓] Opera Proxy installed successfully!${NC}"
    else
        echo -e "${RED}[✘] Opera Proxy download failed! Please check network.${NC}"
    fi

    echo -e "\n${YELLOW}[4/4] Configuring Auto-Start on VPS Reboot...${NC}"
    setup_autostart
    echo -e "${GREEN}[✓] Auto-Start service enabled (multi-proxy-autostart.service).${NC}"

    echo -e "\n${GREEN}[✓] All components installed and ready!${NC}"
}

# --- Enable ALL Services (Psiphon + Opera + Tor) ---
enable_all_services() {
    show_header
    echo -e "${BOLD}${CYAN}[*] Enabling ALL Services (Psiphon + Opera Proxy + Tor)...${NC}\n"
    setup_autostart

    # 1. Start All Psiphon Regions
    echo -e "${YELLOW}[1/3] Starting all ${#REGIONS[@]} Psiphon regions...${NC}"
    if [ -f "$CONFIG_TEMPLATE" ] && [ -x "$BASE_DIR/psiphon" ]; then
        for r in "${REGIONS[@]}"; do
            start_region "$r"
        done
        echo -e "${GREEN}[✓] All Psiphon regions started!${NC}\n"
    else
        echo -e "${RED}[!] Psiphon not installed. Skipping Psiphon (Run Option 1 first).${NC}\n"
    fi

    # 2. Start Opera Proxy (EU, AS, AM) in SOCKS5 Mode
    echo -e "${YELLOW}[2/3] Starting Opera Proxy in SOCKS5 Mode (EU, AS, AM)...${NC}"
    if [ -x "$OPERA_BINARY" ]; then
        kill_screen_session "opera-eu"
        kill_screen_session "opera-as"
        kill_screen_session "opera-am"

        screen -dmS opera-eu "$OPERA_BINARY" -country EU -bind-address 127.0.0.1:1104 -socks-mode
        screen -dmS opera-as "$OPERA_BINARY" -country AS -bind-address 127.0.0.1:1105 -socks-mode
        screen -dmS opera-am "$OPERA_BINARY" -country AM -bind-address 127.0.0.1:1106 -socks-mode

        add_state "opera:EU"
        add_state "opera:AS"
        add_state "opera:AM"

        sleep 1.5
        echo -e "  - Opera ${GREEN}Europe (EU)${NC}   -> ${BOLD}${CYAN}socks5://127.0.0.1:1104${NC}"
        echo -e "  - Opera ${GREEN}Asia (AS)${NC}     -> ${BOLD}${CYAN}socks5://127.0.0.1:1105${NC}"
        echo -e "  - Opera ${GREEN}Americas (AM)${NC} -> ${BOLD}${CYAN}socks5://127.0.0.1:1106${NC}"
        echo -e "${GREEN}[✓] Opera Proxy (SOCKS5) started!${NC}\n"
    else
        echo -e "${RED}[!] Opera Proxy not installed. Skipping Opera (Run Option 1 first).${NC}\n"
    fi

    # 3. Start Tor Proxy
    echo -e "${YELLOW}[3/3] Starting Tor Proxy on 127.0.0.1:$TOR_PORT...${NC}"
    if command -v tor >/dev/null 2>&1; then
        systemctl enable tor >/dev/null 2>&1
        systemctl start tor
        sleep 1.5
        if systemctl is-active --quiet tor; then
            echo -e "${GREEN}[✓] Tor Proxy is RUNNING on Port: ${BOLD}${CYAN}$TOR_PORT${NC}\n"
        else
            echo -e "${RED}[!] Failed to start Tor Proxy.${NC}\n"
        fi
    else
        echo -e "${RED}[!] Tor is not installed. Skipping Tor (Run Option 1 first).${NC}\n"
    fi

    echo -e "${GREEN}${BOLD}[✓] ALL Services enabled & saved for auto-start on VPS reboot!${NC}"
}

# --- Opera Proxy Functions (SOCKS5 Mode) ---
start_opera_proxies() {
    show_header
    if [ ! -f "$OPERA_BINARY" ]; then
        echo -e "${RED}[!] Opera Proxy is not installed. Please run Option 1 first.${NC}"
        return
    fi

    setup_autostart
    echo -e "${YELLOW}[*] Stopping any existing opera-proxy screen sessions (preventing duplicates)...${NC}"
    kill_screen_session "opera-eu"
    kill_screen_session "opera-as"
    kill_screen_session "opera-am"

    echo -e "${CYAN}[*] Starting Opera Proxy in SOCKS5 Mode for all 3 regions...${NC}"
    screen -dmS opera-eu "$OPERA_BINARY" -country EU -bind-address 127.0.0.1:1104 -socks-mode
    screen -dmS opera-as "$OPERA_BINARY" -country AS -bind-address 127.0.0.1:1105 -socks-mode
    screen -dmS opera-am "$OPERA_BINARY" -country AM -bind-address 127.0.0.1:1106 -socks-mode

    add_state "opera:EU"
    add_state "opera:AS"
    add_state "opera:AM"

    sleep 1.5
    echo -e "  - Opera ${GREEN}Europe (EU)${NC}   -> ${BOLD}${CYAN}socks5://127.0.0.1:1104${NC}"
    echo -e "  - Opera ${GREEN}Asia (AS)${NC}     -> ${BOLD}${CYAN}socks5://127.0.0.1:1105${NC}"
    echo -e "  - Opera ${GREEN}Americas (AM)${NC} -> ${BOLD}${CYAN}socks5://127.0.0.1:1106${NC}"
    echo -e "\n${GREEN}[✓] Opera Proxy (SOCKS5) started & saved for auto-start on reboot!${NC}"
}

stop_opera_proxies() {
    show_header
    echo -e "${YELLOW}[*] Stopping all Opera Proxy screen sessions...${NC}"
    kill_screen_session "opera-eu"
    kill_screen_session "opera-as"
    kill_screen_session "opera-am"

    remove_state "opera:EU"
    remove_state "opera:AS"
    remove_state "opera:AM"

    echo -e "${GREEN}[✓] Opera Proxy has been STOPPED & removed from auto-start.${NC}"
}

# --- Tor Proxy Functions ---
enable_tor() {
    show_header
    if ! command -v tor >/dev/null 2>&1; then
        echo -e "${RED}[!] Tor is not installed. Please run Option 1 first.${NC}"
        return
    fi

    echo -e "${YELLOW}[*] Enabling Tor Proxy on 127.0.0.1:$TOR_PORT...${NC}"
    systemctl enable tor >/dev/null 2>&1
    systemctl start tor
    sleep 1.5

    if systemctl is-active --quiet tor; then
        echo -e "${GREEN}[✓] Tor Proxy is now RUNNING on Port: ${BOLD}${CYAN}$TOR_PORT${NC} (Auto-Start Enabled)"
    else
        echo -e "${RED}[!] Failed to start Tor Proxy. Please check system logs.${NC}"
    fi
}

disable_tor() {
    show_header
    echo -e "${YELLOW}[*] Disabling Tor Proxy...${NC}"
    systemctl stop tor >/dev/null 2>&1
    systemctl disable tor >/dev/null 2>&1
    echo -e "${GREEN}[✓] Tor Proxy has been STOPPED & DISABLED.${NC}"
}

# --- Psiphon Functions ---
start_region() {
    local r="$1"
    local port
    port=$(get_region_port "$r")

    if [ "$port" -eq 0 ]; then
        echo -e "${RED}[-] Invalid Region: $r${NC}"
        return
    fi

    local r_dir="$BASE_DIR/$r"
    mkdir -p "$r_dir"

    local conf_file="$r_dir/psiphon.config"
    cp "$CONFIG_TEMPLATE" "$conf_file"
    sed -i "s/\"EgressRegion\":[[:space:]]*\"[^\"]*\"/\"EgressRegion\": \"$r\"/" "$conf_file"
    sed -i "s/\"LocalSocksProxyPort\":[[:space:]]*[0-9]*/\"LocalSocksProxyPort\": $port/" "$conf_file"

    # Kill any existing duplicate screens for this region first
    kill_screen_session "psiphon_$r"

    screen -dmS "psiphon_$r" bash -c "cd $r_dir && exec $BASE_DIR/psiphon -config $conf_file"
    add_state "psiphon:$r"

    echo -e "  - Region ${GREEN}$r${NC} enabled on Port: ${BOLD}${CYAN}$port${NC}"
    sleep 0.5
}

start_all_regions() {
    show_header
    if [ ! -f "$CONFIG_TEMPLATE" ]; then
        echo -e "${RED}[!] Error: Template config not found. Please run Option 1 first.${NC}"
        return
    fi

    setup_autostart
    echo -e "${YELLOW}[*] Starting all ${#REGIONS[@]} Psiphon regions safely. Please wait...${NC}"
    for r in "${REGIONS[@]}"; do
        start_region "$r"
    done
    echo -e "\n${GREEN}[✓] All requested regions initiated & saved for auto-start!${NC}"
}

start_custom_regions() {
    show_header
    if [ ! -f "$CONFIG_TEMPLATE" ]; then
        echo -e "${RED}[!] Error: Template config not found. Please run Option 1 first.${NC}"
        return
    fi

    setup_autostart
    local stopped_regions=()
    for r in "${REGIONS[@]}"; do
        if ! screen -list 2>/dev/null | grep -qE "[[:space:]][0-9]+\.psiphon_${r}[[:space:]]"; then
            stopped_regions+=("$r")
        fi
    done

    if [ ${#stopped_regions[@]} -eq 0 ]; then
        echo -e "${GREEN}[✓] All Psiphon regions are already RUNNING!${NC}"
        return
    fi

    echo -e "${BOLD}${YELLOW}Inactive/Stopped Regions:${NC} ${CYAN}${stopped_regions[*]}${NC}"
    echo -e "------------------------------------------------------------------"
    echo -e "Tips: Enter single region (e.g. ${GREEN}US${NC}) or multiple separated by comma (e.g. ${GREEN}US,GB,JP${NC})"
    echo
    read -rp "Enter region(s) to START: " input

    input=$(echo "$input" | tr '[:lower:]' '[:upper:]' | tr -d ' ')

    if [ -z "$input" ]; then
        echo -e "${RED}[!] No regions specified.${NC}"
        return
    fi

    IFS=',' read -ra selected_arr <<< "$input"

    echo -e "\n${YELLOW}[*] Enabling selected regions...${NC}"
    for r in "${selected_arr[@]}"; do
        if [[ " ${REGIONS[*]} " =~ " ${r} " ]]; then
            start_region "$r"
        else
            echo -e "  - Region ${RED}$r${NC} is invalid or unsupported. ${YELLOW}Skipping...${NC}"
        fi
    done
}

stop_all_regions() {
    show_header
    echo -e "${YELLOW}[*] Disabling all Psiphon clients...${NC}"
    for r in "${REGIONS[@]}"; do
        kill_screen_session "psiphon_$r"
        remove_state "psiphon:$r"
    done
    echo -e "${GREEN}[✓] All Psiphon clients stopped & removed from auto-start.${NC}"
}

stop_specific_region() {
    show_header

    local running_regions=()
    for r in "${REGIONS[@]}"; do
        if screen -list 2>/dev/null | grep -qE "[[:space:]][0-9]+\.psiphon_${r}[[:space:]]"; then
            running_regions+=("$r")
        fi
    done

    if [ ${#running_regions[@]} -eq 0 ]; then
        echo -e "${YELLOW}[!] No Psiphon regions are currently running.${NC}"
        return
    fi

    echo -e "${BOLD}${GREEN}Active/Running Regions:${NC} ${CYAN}${running_regions[*]}${NC}"
    echo -e "------------------------------------------------------------------"
    echo -e "Tips: Enter single region (e.g. ${RED}US${NC}) or multiple separated by comma (e.g. ${RED}US,GB,JP${NC})"
    echo
    read -rp "Enter region(s) to STOP: " input
    input=$(echo "$input" | tr '[:lower:]' '[:upper:]' | tr -d ' ')

    if [ -z "$input" ]; then
        echo -e "${RED}[!] No regions specified.${NC}"
        return
    fi

    IFS=',' read -ra selected_arr <<< "$input"
    echo -e "\n${YELLOW}[*] Disabling selected regions...${NC}"
    for r in "${selected_arr[@]}"; do
        if [[ " ${running_regions[*]} " =~ " ${r} " ]]; then
            kill_screen_session "psiphon_$r"
            remove_state "psiphon:$r"
            echo -e "  - Region ${RED}$r${NC} disabled successfully."
        else
            echo -e "  - Region ${YELLOW}$r${NC} is not running or invalid. ${YELLOW}Skipping...${NC}"
        fi
    done
}

# --- Live Status Dashboard ---
live_status() {
    show_header

    # --- Tor Proxy Status Section ---
    echo -e "${BOLD}${YELLOW}┌────────────────┬──────┬────────────────┬───────────────┬────────────┐${NC}"
    echo -e "${BOLD}${YELLOW}│${NC} ${BOLD}SERVICE        ${NC}${BOLD}${YELLOW}│${NC} ${BOLD}PORT${NC} ${BOLD}${YELLOW}│${NC} ${BOLD}TYPE           ${NC}${BOLD}${YELLOW}│${NC} ${BOLD}    STATUS    ${NC}${BOLD}${YELLOW}│${NC} ${BOLD}   PID     ${NC}${BOLD}${YELLOW}│${NC}"
    echo -e "${BOLD}${YELLOW}├────────────────┼──────┼────────────────┼───────────────┼────────────┤${NC}"

    if systemctl is-active --quiet tor; then
        local tor_pid
        tor_pid=$(pgrep -x tor | head -n 1)
        printf "${BOLD}${YELLOW}│${NC} %-14s ${BOLD}${YELLOW}│${NC} %-4s ${BOLD}${YELLOW}│${NC} %-14s ${BOLD}${YELLOW}│${NC} \033[1;32m● RUNNING\033[0m     ${BOLD}${YELLOW}│${NC} %-10s ${BOLD}${YELLOW}│${NC}\n" "Tor Proxy" "$TOR_PORT" "SOCKS5" "${tor_pid:-Active}"
    else
        printf "${BOLD}${YELLOW}│${NC} %-14s ${BOLD}${YELLOW}│${NC} %-4s ${BOLD}${YELLOW}│${NC} %-14s ${BOLD}${YELLOW}│${NC} \033[1;31m○ STOPPED\033[0m     ${BOLD}${YELLOW}│${NC} %-10s ${BOLD}${YELLOW}│${NC}\n" "Tor Proxy" "$TOR_PORT" "SOCKS5" "N/A"
    fi
    echo -e "${BOLD}${YELLOW}└────────────────┴──────┴────────────────┴───────────────┴────────────┘${NC}\n"

    # --- Opera Proxy Status Section ---
    echo -e "${BOLD}${CYAN}┌────────────────┬──────┬────────────────┬───────────────┬────────────┐${NC}"
    echo -e "${BOLD}${CYAN}│${NC} ${BOLD}OPERA (SOCKS5) ${NC}${BOLD}${CYAN}│${NC} ${BOLD}PORT${NC} ${BOLD}${CYAN}│${NC} ${BOLD}SCREEN SESSION ${NC}${BOLD}${CYAN}│${NC} ${BOLD}    STATUS    ${NC}${BOLD}${CYAN}│${NC} ${BOLD}   PID     ${NC}${BOLD}${CYAN}│${NC}"
    echo -e "${BOLD}${CYAN}├────────────────┼──────┼────────────────┼───────────────┼────────────┤${NC}"

    for entry in "${OPERA_REGIONS[@]}"; do
        IFS=":" read -r sess code port label <<< "$entry"
        local op_pid
        op_pid=$(screen -ls 2>/dev/null | grep -E "[[:space:]][0-9]+\.${sess}[[:space:]]" | awk '{print $1}' | cut -d. -f1 | head -n 1)
        if [ -n "$op_pid" ]; then
            printf "${BOLD}${CYAN}│${NC} %-14s ${BOLD}${CYAN}│${NC} %-4s ${BOLD}${CYAN}│${NC} %-14s ${BOLD}${CYAN}│${NC} \033[1;32m● RUNNING\033[0m     ${BOLD}${CYAN}│${NC} %-10s ${BOLD}${CYAN}│${NC}\n" "$label" "$port" "$sess" "$op_pid"
        else
            printf "${BOLD}${CYAN}│${NC} %-14s ${BOLD}${CYAN}│${NC} %-4s ${BOLD}${CYAN}│${NC} %-14s ${BOLD}${CYAN}│${NC} \033[1;31m○ STOPPED\033[0m     ${BOLD}${CYAN}│${NC} %-10s ${BOLD}${CYAN}│${NC}\n" "$label" "$port" "$sess" "N/A"
        fi
    done
    echo -e "${BOLD}${CYAN}└────────────────┴──────┴────────────────┴───────────────┴────────────┘${NC}\n"

    # --- Psiphon Regions Status Section ---
    echo -e "${BOLD}${YELLOW}┌────────┬──────┬────────────────┬───────────────┬────────────┐${NC}"
    echo -e "${BOLD}${YELLOW}│${NC} ${BOLD}REGION${NC} ${BOLD}${YELLOW}│${NC} ${BOLD}PORT${NC} ${BOLD}${YELLOW}│${NC} ${BOLD}SCREEN SESSION${NC} ${BOLD}${YELLOW}│${NC} ${BOLD}    STATUS    ${NC}${BOLD}${YELLOW}│${NC} ${BOLD}   PID     ${NC}${BOLD}${YELLOW}│${NC}"
    echo -e "${BOLD}${YELLOW}├────────┼──────┼────────────────┼───────────────┼────────────┤${NC}"

    local port=$START_PORT
    for r in "${REGIONS[@]}"; do
        local session_name="psiphon_$r"
        local pid
        pid=$(screen -ls 2>/dev/null | grep -E "[[:space:]][0-9]+\.${session_name}[[:space:]]" | awk '{print $1}' | cut -d. -f1 | head -n 1)

        if [ -n "$pid" ]; then
            printf "${BOLD}${YELLOW}│${NC} %-6s ${BOLD}${YELLOW}│${NC} %-4s ${BOLD}${YELLOW}│${NC} %-14s ${BOLD}${YELLOW}│${NC} \033[1;32m● RUNNING\033[0m     ${BOLD}${YELLOW}│${NC} %-10s ${BOLD}${YELLOW}│${NC}\n" "$r" "$port" "$session_name" "$pid"
        else
            printf "${BOLD}${YELLOW}│${NC} %-6s ${BOLD}${YELLOW}│${NC} %-4s ${BOLD}${YELLOW}│${NC} %-14s ${BOLD}${YELLOW}│${NC} \033[1;31m○ STOPPED\033[0m     ${BOLD}${YELLOW}│${NC} %-10s ${BOLD}${YELLOW}│${NC}\n" "$r" "$port" "$session_name" "N/A"
        fi
        ((port++))
    done

    echo -e "${BOLD}${YELLOW}└────────┴──────┴────────────────┴───────────────┴────────────┘${NC}"
    echo -e "\n${CYAN}All SOCKS5 -> Psiphon: 1081-1103 | Opera Proxy: 1104-1106 | Tor Proxy: $TOR_PORT${NC}"
}

# --- Uninstall Everything ---
uninstall_all() {
    show_header
    echo -e "${RED}${BOLD}[!] WARNING: This will STOP all Psiphon, Opera & Tor proxies and COMPLETELY DELETE all files & auto-start services!${NC}"
    read -rp "Are you absolutely sure you want to uninstall? (y/N): " confirm

    if [[ "$confirm" =~ ^[Yy]$ ]]; then
        echo -e "\n${YELLOW}[*] Step 1: Stopping all Psiphon & Opera screen sessions...${NC}"
        for r in "${REGIONS[@]}"; do
            kill_screen_session "psiphon_$r"
        done
        kill_screen_session "opera-eu"
        kill_screen_session "opera-as"
        kill_screen_session "opera-am"
        sleep 1

        echo -e "${YELLOW}[*] Step 2: Removing Auto-Start systemd service...${NC}"
        systemctl disable multi-proxy-autostart.service >/dev/null 2>&1
        rm -f "$SERVICE_FILE" "$RESTORE_SCRIPT"
        systemctl daemon-reload >/dev/null 2>&1

        echo -e "${YELLOW}[*] Step 3: Stopping & Removing Tor Proxy...${NC}"
        systemctl stop tor >/dev/null 2>&1
        systemctl disable tor >/dev/null 2>&1
        apt-get purge tor -y >/dev/null 2>&1
        apt-get autoremove -y >/dev/null 2>&1

        echo -e "${YELLOW}[*] Step 4: Deleting Psiphon & Opera binaries and directories...${NC}"
        rm -rf "$BASE_DIR"
        rm -f "$OPERA_BINARY"

        screen -wipe >/dev/null 2>&1

        echo -e "\n${GREEN}[✓] Psiphon, Opera Proxy, Tor and Auto-Start components have been uninstalled! (VPS is 100% clean)${NC}"
    else
        echo -e "\n${YELLOW}[*] Uninstallation canceled.${NC}"
    fi
}

# Ensure root access
if [ "$EUID" -ne 0 ]; then
    echo -e "\n${RED}[!] You must run this script as the ROOT user! (Use sudo)${NC}\n"
    exit 1
fi

while true; do
    show_menu
    read -rp "Enter choice [0-12]: " OPTION
    case "$OPTION" in
        1) install_all ;;
        2) enable_all_services ;;
        3) start_all_regions ;;
        4) start_custom_regions ;;
        5) stop_all_regions ;;
        6) stop_specific_region ;;
        7) start_opera_proxies ;;
        8) stop_opera_proxies ;;
        9) enable_tor ;;
        10) disable_tor ;;
        11) live_status ;;
        12) uninstall_all ;;
        0) echo -e "\n${GREEN}Thank you for using Multi-Proxy Manager. Goodbye!${NC}\n"; exit 0 ;;
        *) echo -e "\n${RED}[!] Invalid option. Choose 0-12.${NC}" ;;
    esac
    echo
    read -rp "Press Enter to return to main menu..." _
done
