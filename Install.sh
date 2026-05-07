#!/bin/bash

# ==============================================================================
# Fully Automatic X-UI Installer (Bypasses Iran Firewall)
# ==============================================================================

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

echo -e "${BLUE}================================================${NC}"
echo -e "${BLUE}   Fully Automatic X-UI Installer              ${NC}"
echo -e "${BLUE}================================================${NC}"

# 1. Fix DNS to bypass filtering (CRITICAL STEP)
echo -e "${GREEN}[1/7] Fixing DNS to bypass firewall...${NC}"
echo "nameserver 8.8.8.8" > /etc/resolv.conf
echo "nameserver 1.1.1.1" >> /etc/resolv.conf
echo "nameserver 4.2.2.4" >> /etc/resolv.conf
echo -e "${GREEN}DNS fixed.${NC}"

# 2. Update System
echo -e "${GREEN}[2/7] Updating system...${NC}"
apt-get update -y
apt-get upgrade -y
apt-get install -y curl wget unzip socat jq net-tools

# 3. Download X-UI Binary
echo -e "${GREEN}[3/7] Downloading X-UI binary...${NC}"
cd /tmp

# Try main GitHub link first
if curl -L -o x-ui.zip https://github.com/mhsanaei/panel/releases/latest/download/x-ui-linux-amd64.zip 2>/dev/null; then
    echo -e "${GREEN}Downloaded from GitHub.${NC}"
else
    # Try alternative mirror
    echo -e "${YELLOW}GitHub failed. Trying alternative...${NC}"
    curl -L -o x-ui.zip https://ghproxy.com/https://github.com/mhsanaei/panel/releases/latest/download/x-ui-linux-amd64.zip 2>/dev/null
fi

# Check if download succeeded
if [ ! -s x-ui.zip ]; then
    echo -e "${RED}Download failed. Trying another method...${NC}"
    wget -O x-ui.zip https://github.com/mhsanaei/panel/releases/latest/download/x-ui-linux-amd64.zip 2>/dev/null
fi

# 4. Remove Old Installation
echo -e "${GREEN}[4/7] Removing old installation...${NC}"
pkill -9 x-ui 2>/dev/null
pkill -9 xray 2>/dev/null
rm -rf /usr/local/x-ui 2>/dev/null
rm -f /etc/systemd/system/x-ui.service 2>/dev/null
systemctl daemon-reload

# 5. Install X-UI
echo -e "${GREEN}[5/7] Installing X-UI...${NC}"
mkdir -p /usr/local/x-ui
mkdir -p /etc/x-ui
unzip -o x-ui.zip -d /usr/local/x-ui/
chmod +x /usr/local/x-ui/x-ui

# Create systemd service
cat > /etc/systemd/system/x-ui.service <<EOF
[Unit]
Description=X-UI Panel
After=network.target
[Service]
LimitNOFILE=65535
ExecStart=/usr/local/x-ui/x-ui
Restart=on-failure
RestartSec=5
[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable x-ui
systemctl start x-ui

# 6. Configure Inbound
echo -e "${GREEN}[6/7] Configuring inbound (VLESS on 0.0.0.0:10808)...${NC}"
UUID=$(cat /proc/sys/kernel/random/uuid)

cat > /etc/x-ui/x-ui.json <<EOF
{
  "log": {"loglevel": "warning"},
  "inbounds": [
    {
      "port": 10808,
      "listen": "0.0.0.0",
      "protocol": "vless",
      "settings": {
        "clients": [{"id": "${UUID}", "level": 0, "flow": ""}],
        "decryption": "none",
        "fallbacks": []
      },
      "streamSettings": {
        "network": "tcp",
        "tcpSettings": {"header": {"type": "none"}}
      },
      "tag": "vless-inbound"
    }
  ],
  "outbounds": [
    {"protocol": "freedom", "settings": {}},
    {"protocol": "blackhole", "settings": {}, "tag": "blocked"}
  ]
}
EOF

systemctl restart x-ui
sleep 3

# 7. Verify
echo -e "${GREEN}[7/7] Verifying installation...${NC}"
echo -e "${BLUE}================================================${NC}"

if systemctl is-active --quiet x-ui; then
    echo -e "${GREEN}X-UI is running!${NC}"
    
    if ss -ltnp | grep -q ':10808'; then
        echo -e "${GREEN}Port 10808 is open on 0.0.0.0${NC}"
    fi

    SERVER_IP=$(curl -s ifconfig.me 2>/dev/null || echo "YOUR_IP")
    echo -e "${BLUE}================================================${NC}"
    echo -e "${GREEN}Installation Complete!${NC}"
    echo -e "Protocol: VLESS"
    echo -e "Address: $SERVER_IP"
    echo -e "Port: 10808"
    echo -e "ID: $UUID"
    echo -e "Network: TCP"
    echo -e "${BLUE}================================================${NC}"
else
    echo -e "${RED}Installation failed. Check: journalctl -u x-ui -n 20${NC}"
fi

exit 0
