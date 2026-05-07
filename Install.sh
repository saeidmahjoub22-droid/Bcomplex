#!/bin/bash



# ==============================================================================

# X-UI Installer Script with Default VLESS Inbound

# Author: Your Name

# Description: Installs X-UI and configures a default working inbound on port 10808

# ==============================================================================



# Color codes for better readability

RED='\033[0;31m'

GREEN='\033[0;32m'

YELLOW='\033[1;33m'

BLUE='\033[0;34m'

NC='\033[0m' # No Color



echo -e "${BLUE}================================================${NC}"

echo -e "${BLUE}   X-UI Installation & Configuration Script     ${NC}"

echo -e "${BLUE}================================================${NC}"



# 1. Update System

echo -e "${GREEN}[1/5] Updating system packages...${NC}"

apt-get update -y

apt-get upgrade -y

apt-get install -y curl wget unzip socat



# 2. Install X-UI using official script

echo -e "${GREEN}[2/5] Installing X-UI...${NC}"

bash <(curl -Ls https://raw.githubusercontent.com/mhsanaei/panel/master/install.sh)



# Wait for installation to complete

sleep 5



# 3. Stop Xray service to modify configuration

echo -e "${GREEN}[3/5] Stopping Xray service to apply configuration...${NC}"

systemctl stop xray



# 4. Configure Default Inbound

echo -e "${GREEN}[4/5] Configuring default inbound (VLESS on 10808)...${NC}"



# Determine the config path (usually /etc/x-ui/x-ui.json)

CONFIG_FILE="/etc/x-ui/x-ui.json"



# If the file doesn't exist, try to find it

if [ ! -f "$CONFIG_FILE" ]; then

    CONFIG_FILE=$(find / -name "x-ui.json" -type f 2>/dev/null | head -n 1)

fi



if [ -z "$CONFIG_FILE" ]; then

    echo -e "${RED}Error: Could not find x-ui.json configuration file.${NC}"

    exit 1

fi



# Generate a random UUID for VLESS

UUID=$(cat /proc/sys/kernel/random/uuid)



# Generate the configuration JSON

# Note: We use 0.0.0.0 to ensure it listens on all interfaces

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



# 5. Restart Xray Service

echo -e "${GREEN}[5/5] Restarting Xray service...${NC}"

systemctl restart xray



# Check status

if systemctl is-active --quiet xray; then

    echo -e "${GREEN}Xray service is running successfully.${NC}"

else

    echo -e "${RED}Xray service failed to start. Check logs with: journalctl -u xray -n 20${NC}"

    exit 1

fi



# 6. Display Connection Details

echo -e "${BLUE}================================================${NC}"

echo -e "${GREEN}Installation Complete!${NC}"

echo -e "${BLUE}================================================${NC}"



# Get Server IP

SERVER_IP=$(curl -s ifconfig.me)



echo -e "${YELLOW}Your VLESS Connection Details:${NC}"

echo -e "Protocol: VLESS"

echo -e "Address: ${SERVER_IP}"

echo -e "Port: 10808"

echo -e "ID: ${UUID}"

echo -e "Encryption: none"

echo -e "Network: TCP"



echo -e "\n${YELLOW}To test connection:${NC}"

echo -e "curl --socks5 127.0.0.1:10808 https://ipinfo.io"



echo -e "\n${YELLOW}To change settings later, edit: ${CONFIG_FILE}${NC}"

echo -e "${YELLOW}Or use the web panel at: http://${SERVER_IP}:54321 (Default password is in /etc/x-ui/x-ui.db or check logs)${NC}"



exit 0
