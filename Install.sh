#!/bin/bash

# ==============================================================================
# Complete X-UI Installation & Configuration Script
# Author: Automated
# Description: Updates system, installs X-UI, and configures a default VLESS inbound on 0.0.0.0:10808
# ==============================================================================

# Color codes for better readability
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

echo -e "${BLUE}================================================${NC}"
echo -e "${BLUE}   Complete X-UI Installation & Fix Script      ${NC}"
echo -e "${BLUE}================================================${NC}"

# 1. Update System and Install Dependencies
echo -e "${GREEN}[1/6] Updating system and installing dependencies...${NC}"
apt-get update -y
apt-get upgrade -y
apt-get install -y curl wget unzip socat jq net-tools

# 2. Remove Existing X-UI/Xray Installation (Clean Slate)
echo -e "${GREEN}[2/6] Removing any existing X-UI or Xray installations...${NC}"
if command -v x-ui &> /dev/null; then
    bash <(curl -Ls https://raw.githubusercontent.com/mhsanaei/panel/master/install.sh) remove -y
    sleep 2
fi

# 3. Install X-UI
echo -e "${GREEN}[3/6] Installing latest X-UI...${NC}"
bash <(curl -Ls https://raw.githubusercontent.com/mhsanaei/panel/master/install.sh)
sleep 5

# 4. Stop Xray Service
echo -e "${GREEN}[4/6] Stopping Xray service to apply configuration...${NC}"
systemctl stop xray 2>/dev/null
pkill -9 xray 2>/dev/null
sleep 2

# 5. Locate and Configure Xray
echo -e "${GREEN}[5/6] Locating configuration and applying settings...${NC}"

CONFIG_FILE=""

# Try to find the config file
if [ -f "/etc/x-ui/x-ui.json" ]; then
    CONFIG_FILE="/etc/x-ui/x-ui.json"
else
    # Search for it
    CONFIG_FILE=$(find / -name "x-ui.json" -type f 2>/dev/null | head -n 1)
fi

if [ -z "$CONFIG_FILE" ]; then
    echo -e "${RED}Error: Could not find x-ui.json. Creating default location...${NC}"
    mkdir -p /etc/x-ui
    CONFIG_FILE="/etc/x-ui/x-ui.json"
fi

# Generate a random UUID
UUID=$(cat /proc/sys/kernel/random/uuid)

# Write the new configuration
# Key changes: listen: "0.0.0.0", port: 10808, protocol: vless
cat > "$CONFIG_FILE" <<EOF
{
  "log": {
    "loglevel": "warning"
  },
  "inbounds": [
    {
      "port": 10808,
      "listen": "0.0.0.0",
      "protocol": "vless",
      "settings": {
        "clients": [
          {
            "id": "${UUID}",
            "level": 0,
            "flow": ""
          }
        ],
        "decryption": "none",
        "fallbacks": []
      },
      "streamSettings": {
        "network": "tcp",
        "tcpSettings": {
          "header": {
            "type": "none"
          }
        }
      },
      "tag": "vless-inbound"
    }
  ],
  "outbounds": [
    {
      "protocol": "freedom",
      "settings": {}
    },
    {
      "protocol": "blackhole",
      "settings": {},
      "tag": "blocked"
    }
  ]
}
EOF

echo -e "${GREEN}Configuration saved to: $CONFIG_FILE${NC}"

# 6. Restart Xray Service
echo -e "${GREEN}[6/6] Starting Xray service...${NC}"
systemctl start xray
systemctl enable xray

# Wait for service to start
sleep 3

# Verify Status
echo -e "${BLUE}================================================${NC}"
if systemctl is-active --quiet xray; then
    echo -e "${GREEN}Xray service is running successfully.${NC}"
    
    # Check if port is open
    if ss -ltnp | grep -q ':10808'; then
        echo -e "${GREEN}Port 10808 is listening on 0.0.0.0${NC}"
    else
        echo -e "${RED}Warning: Port 10808 might not be open. Check firewall.${NC}"
    fi

    # Display Details
    SERVER_IP=$(curl -s ifconfig.me)
    echo -e "${BLUE}================================================${NC}"
    echo -e "${GREEN}Installation Complete!${NC}"
    echo -e "${BLUE}================================================${NC}"
    echo -e "${YELLOW}Your VLESS Connection Details:${NC}"
    echo -e "Protocol: VLESS"
    echo -e "Address: ${SERVER_IP}"
    echo -e "Port: 10808"
    echo -e "ID: ${UUID}"
    echo -e "Encryption: none"
    echo -e "Network: TCP"
    echo -e "${BLUE}================================================${NC}"
    echo -e "${YELLOW}To change settings later, edit: ${CONFIG_FILE}${NC}"
    echo -e "${YELLOW}Or use the web panel at: http://${SERVER_IP}:54321${NC}"
else
    echo -e "${RED}Xray service failed to start. Check logs with: journalctl -u xray -n 20${NC}"
    exit 1
fi

exit 0
