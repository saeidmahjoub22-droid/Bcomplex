#!/usr/bin/env bash
#============================================#
#  Xray Auto-Installer (UUID Fix)            #
#============================================#

set -euo pipefail

#--- Colors ---
readonly RED='\033[1;31m'
readonly GRN='\033[1;32m'
readonly YLW='\033[1;33m'
readonly BLU='\033[1;34m'
readonly NC='\033[0m'

#--- Paths ---
readonly XRAY_BIN="/usr/local/bin/xray"
readonly XRAY_CONF="/etc/xray/config.json"
readonly XRAY_TLS_DIR="/etc/xray/tls"
readonly SYSTEMD_SERVICE="/etc/systemd/system/xray.service"

#============================================#
#  Helper Functions                          #
#============================================#

log_info()  { echo -e "${GRN}[INFO]${NC} $*"; }
log_warn()  { echo -e "${YLW}[WARN]${NC} $*"; }
log_error() { echo -e "${RED}[ERROR]${NC} $*" >&2; }

die()       { log_error "$*"; exit 1; }

is_root()   { [[ "${EUID}" -eq 0 ]] || die "This script must be run as root"; }

has()       { command -v "$1" >/dev/null 2>&1; }

is_valid_port() {
    [[ "$1" =~ ^[0-9]+$ ]] && (( $1 >= 1 && $1 <= 65535 ))
}

#============================================#
#  UUID Generation (Robust)                  #
#============================================#

generate_uuid() {
    local uuid=""

    # Method 1: uuidgen (best)
    if has uuidgen; then
        uuid=$(uuidgen 2>/dev/null) && {
            echo "$uuid" | tr '[:upper:]' '[:lower:]' | tr -d '[:space:]'
            return 0
        }
    fi

    # Method 2: /proc/sys/kernel/random/uuid
    if [[ -r /proc/sys/kernel/random/uuid ]]; then
        uuid=$(cat /proc/sys/kernel/random/uuid 2>/dev/null) && {
            echo "$uuid" | tr -d '[:space:]'
            return 0
        }
    fi

    # Method 3: uuid package (Node.js style)
    if has node; then
        uuid=$(node -e "
            const crypto = require('crypto');
            const uuid = crypto.randomUUID();
            console.log(uuid);
        " 2>/dev/null) && {
            echo "$uuid" | tr -d '[:space:]'
            return 0
        }
    fi

    # Method 4: Python
    if has python3; then
        uuid=$(python3 -c "import uuid; print(uuid.uuid4())" 2>/dev/null) && {
            echo "$uuid" | tr -d '[:space:]'
            return 0
        }
    fi

    # Method 5: OpenSSL (fixed sed pattern)
    if has openssl; then
        uuid=$(openssl rand -hex 16 2>/dev/null | sed 's/\(..\)\(..\)\(..\)\(..\)\(..\)\(..\)\(..\)\(..\)/\1\2\3\4-\5\6-\7\8-/') && {
            # Remove trailing dash
            uuid=$(echo "$uuid" | sed 's/-$//')
            echo "$uuid" | tr -d '[:space:]'
            return 0
        }
    fi

    # Method 6: /dev/urandom + od
    if [[ -r /dev/urandom ]]; then
        uuid=$(od -An -tx1 /dev/urandom | tr -d ' \n' | sed 's/\(..\)\(..\)\(..\)\(..\)\(..\)\(..\)\(..\)\(..\)/\1\2\3\4-\5\6-\7\8-/') && {
            uuid=$(echo "$uuid" | sed 's/-$//')
            echo "$uuid" | tr -d '[:space:]'
            return 0
        }
    fi

    return 1
}

#============================================#
#  User Input Functions                      #
#============================================#

prompt() {
    local prompt_text="$1"
    local default="${2:-}"
    local value=""

    if [[ -n "$default" ]]; then
        read -rp "$(echo -e "${BLU}${prompt_text}${NC} [${default}]: ")" value || true
        value="${value:-$default}"
    else
        read -rp "$(echo -e "${BLU}${prompt_text}${NC}: ")" value || true
    fi

    # Trim whitespace
    value=$(echo "$value" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
    echo "$value"
}

prompt_uuid() {
    local value=""
    echo ""
    echo -e "${BLU}=== UUID Configuration ===${NC}"
    echo "Press ENTER to auto-generate a valid UUID"
    echo ""
    read -rp "$(echo -e "${BLU}UUID${NC}: ")" value || true

    # Trim whitespace
    value=$(echo "$value" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')

    if [[ -z "$value" ]]; then
        log_info "Generating UUID..."
        value="$(generate_uuid)" || die "Failed to generate UUID"
        log_info "Generated UUID: ${value}"
    fi

    echo "$value"
}

prompt_yesno() {
    local prompt_text="$1"
    local default="${2:-yes}"
    local value=""

    while true; do
        read -rp "$(echo -e "${BLU}${prompt_text}${NC} (yes/no) [${default}]: ")" value || true
        value="${value:-$default}"

        case "${value,,}" in
            yes|y) return 0 ;;
            no|n)  return 1 ;;
            *)     log_warn "Please enter 'yes' or 'no'." ;;
        esac
    done
}

#============================================#
#  Installation Functions                   #
#============================================#

install_dependencies() {
    log_info "Installing dependencies..."

    export DEBIAN_FRONTEND=noninteractive

    local pkgs=(
        curl wget jq unzip ufw ca-certificates
        openssl systemd certbot python3-minimal uuid-runtime
        nodejs npm
    )

    apt-get update -y
    apt-get upgrade -y
    apt-get install -y --no-install-recommends "${pkgs[@]}"

    log_info "Dependencies installed."
}

install_xray() {
    if has xray; then
        local installed_version
        installed_version="$(xray version 2>/dev/null | head -1 || echo "unknown")"
        log_info "Xray already installed: ${installed_version}"

        if prompt_yesno "Reinstall Xray?" "no"; then
            log_info "Reinstalling Xray..."
        else
            return 0
        fi
    fi

    log_info "Downloading Xray..."

    local latest_tag
    latest_tag="$(curl -sS https://api.github.com/repos/xtls/xray-core/releases/latest | jq -r '.tag_name')"

    [[ -z "$latest_tag" || "$latest_tag" == "null" ]] && \
        die "Failed to fetch latest Xray version from GitHub."

    local download_url="https://github.com/xtls/xray-core/releases/download/${latest_tag}/xray-linux-64.zip"
    local zip_file="/tmp/xray-linux-64.zip"

    curl -fSL "$download_url" -o "$zip_file" || die "Download failed"

    mkdir -p /etc/xray
    unzip -o "$zip_file" -d /etc/xray >/dev/null
    install -m 0755 /etc/xray/xray "$XRAY_BIN"
    rm -f "$zip_file"

    log_info "Xray ${latest_tag} installed."
}

#============================================#
#  Firewall Setup                           #
#============================================#

setup_firewall() {
    log_info "Configuring firewall..."

    local ports=(22 80 443 8080 7443 4443 8443)

    ufw --force reset
    ufw default deny incoming
    ufw default allow outgoing

    for port in "${ports[@]}"; do
        ufw allow "${port}/tcp" 2>/dev/null || true
        [[ "$port" == "8080" ]] && ufw allow "${port}/udp" 2>/dev/null || true
    done

    ufw --force enable 2>/dev/null || true
    ufw status numbered || true

    log_info "Firewall configured."
}

#============================================#
#  TLS Certificate Setup                    #
#============================================#

generate_selfsigned_cert() {
    local domain="$1"
    local cert_file="${XRAY_TLS_DIR}/fullchain.pem"
    local key_file="${XRAY_TLS_DIR}/privkey.pem"

    if [[ -s "$cert_file" && -s "$key_file" ]]; then
        log_info "Self-signed certificate already exists."
        echo "${cert_file}|${key_file}"
        return 0
    fi

    log_info "Generating self-signed certificate for: ${domain}"

    mkdir -p "$XRAY_TLS_DIR"

    openssl req -x509 -newkey rsa:2048 \
        -keyout "$key_file" \
        -out "$cert_file" \
        -days 3650 -nodes \
        -subj "/CN=${domain}" \
        -addext "subjectAltName=DNS:${domain},IP:${domain}" \
        2>/dev/null || \
    openssl req -x509 -newkey rsa:2048 \
        -keyout "$key_file" \
        -out "$cert_file" \
        -days 3650 -nodes \
        -subj "/CN=${domain}" \
        2>/dev/null

    echo "${cert_file}|${key_file}"
}

obtain_letsencrypt_cert() {
    local domain="$1"
    local cert_dir="/etc/letsencrypt/live/${domain}"
    local cert_file="${cert_dir}/fullchain.pem"
    local key_file="${cert_dir}/privkey.pem"

    if [[ -s "$cert_file" && -s "$key_file" ]]; then
        log_info "Let's Encrypt certificate already exists."
        echo "${cert_file}|${key_file}"
        return 0
    fi

    log_info "Obtaining Let's Encrypt certificate for: ${domain}"

    if ! prompt_yesno "This requires port 80 to be open. Continue?" "yes"; then
        die "Let's Encrypt requires port 80 to be open."
    fi

    certbot certonly --standalone \
        --preferred-challenges http-01 \
        -d "$domain" \
        --agree-tos \
        -m "admin@${domain}" \
        --non-interactive || \
    die "Failed to obtain Let's Encrypt certificate."

    [[ -s "$cert_file" && -s "$key_file" ]] || die "Certificate files not found."

    echo "${cert_file}|${key_file}"
}

#============================================#
#  Xray Configuration                       #
#============================================#

write_xray_config() {
    local port="$1"
    local ws_path="$2"
    local uuid="$3"
    local listen_addr="$4"
    local cert_file="$5"
    local key_file="$6"

    log_info "Writing Xray configuration..."

    mkdir -p /etc/xray

    cat > "$XRAY_CONF" <<EOF
{
  "log": {
    "loglevel": "warning"
  },
  "inbounds": [
    {
      "tag": "vless-ws-tls",
      "port": ${port},
      "listen": "${listen_addr}",
      "protocol": "vless",
      "settings": {
        "clients": [
          {
            "id": "${uuid}",
            "level": 0
          }
        ],
        "decryption": "none"
      },
      "streamSettings": {
        "network": "ws",
        "security": "tls",
        "tlsSettings": {
          "certificates": [
            {
              "certificateFile": "${cert_file}",
              "keyFile": "${key_file}"
            }
          ],
          "alpn": ["h2", "http/1.1"]
        },
        "wsSettings": {
          "path": "${ws_path}",
          "headers": {
            "Host": "${listen_addr}"
          }
        }
      }
    }
  ],
  "outbounds": [
    {
      "protocol": "freedom",
      "tag": "direct"
    },
    {
      "protocol": "blackhole",
      "tag": "block"
    }
  ]
}
EOF

    log_info "Configuration written to ${XRAY_CONF}"
}

#============================================#
#  Systemd Service Setup                     #
#============================================#

setup_systemd_service() {
    log_info "Setting up systemd service..."

    cat > "$SYSTEMD_SERVICE" <<'EOF'
[Unit]
Description=Xray Service
Documentation=https://github.com/xtls/xray-core
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
ExecStart=/usr/local/bin/xray run -c /etc/xray/config.json
Restart=on-failure
RestartSec=3
StandardOutput=journal
StandardError=journal
User=root
LimitNOFILE=1048576

[Install]
WantedBy=multi-user.target
EOF

    systemctl daemon-reload
    systemctl enable xray
    systemctl restart xray

    sleep 2

    if systemctl is-active --quiet xray; then
        log_info "Xray service started successfully."
    else
        log_error "Xray service failed to start. Check logs with: journalctl -u xray -n 50"
        exit 1
    fi
}

#============================================#
#  Status & Output                          #
#============================================#

check_status() {
    local port="$1"

    log_info "Checking listener status..."

    if ss -ltnp | grep -q ":${port}"; then
        log_info "Port ${port} is listening."
        ss -ltnp | grep ":${port}"
    else
        log_warn "Port ${port} is NOT listening. Check logs."
    fi

    log_info "Xray service status:"
    systemctl status xray --no-pager || true
}

print_subscription_link() {
    local uuid="$1"
    local domain="$2"
    local port="$3"
    local ws_path="$4"

    local link="vless://${uuid}@${domain}:${port}?type=ws&path=$(echo -n "$ws_path" | jq -sRr @uri)&security=tls&encryption=none&host=${domain}&alpn=h2,http/1.1"

    echo ""
    echo "============================================"
    echo -e "${GRN}  VLESS Link (WS + TLS)${NC}"
    echo "============================================"
    echo ""
    echo "$link"
    echo ""
    echo "============================================"
    echo ""
    echo "Configuration Details:"
    echo "  - Address: ${domain}"
    echo "  - Port:    ${port}"
    echo "  - UUID:    ${uuid}"
    echo "  - Path:    ${ws_path}"
    echo "  - TLS:     enabled"
    echo "  - Protocol: VLESS (WebSocket + TLS)"
    echo ""
    echo "To check logs: journalctl -u xray -f"
    echo "To restart:    systemctl restart xray"
    echo "============================================"
}

#============================================#
#  Main Function                            #
#============================================#

main() {
    echo ""
    echo "============================================"
    echo -e "${GRN}  Xray Auto-Installer${NC}"
    echo "============================================"
    echo ""

    #--- Check root ---
    is_root

    #--- Install dependencies ---
    install_dependencies

    #--- Install Xray ---
    install_xray

    #--- Setup firewall ---
    setup_firewall

    #--- Get user inputs ---
    echo ""
    echo "=== Inbound Configuration ==="

    local inbound_port
    inbound_port="$(prompt "Inbound port (443/4443/8443/...)" "8443")"
    is_valid_port "$inbound_port" || die "Invalid port: ${inbound_port}"

    local ws_path
    ws_path="$(prompt "WebSocket path" "/xui")"
    [[ "${ws_path}" != /* ]] && ws_path="/${ws_path}"

    local uuid
    uuid="$(prompt_uuid)"

    local server_address
    server_address="$(prompt "Server address (domain or IP)" "")"
    [[ -z "$server_address" ]] && die "Server address is required."

    #--- TLS Setup ---
    echo ""
    echo "=== TLS Configuration ==="
    echo "1) Self-signed (fast, no domain required)"
    echo "2) Let's Encrypt (requires real domain + port 80/443 open)"

    local tls_choice
    tls_choice="$(prompt "TLS option (1 or 2)" "1")"

    local listen_addr="0.0.0.0"
    local cert_path key_path

    case "$tls_choice" in
        1)
            local certs
            certs="$(generate_selfsigned_cert "$server_address")"
            cert_path="${certs%%|*}"
            key_path="${certs##|*}"
            ;;
        2)
            if [[ "$server_address" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
                die "Let's Encrypt doesn't work with IP addresses. Use self-signed or provide a domain."
            fi
            local certs
            certs="$(obtain_letsencrypt_cert "$server_address")"
            cert_path="${certs%%|*}"
            key_path="${certs##|*}"
            ;;
        *)
            die "Invalid TLS option: ${tls_choice}"
            ;;
    esac

    #--- Write config ---
    write_xray_config "$inbound_port" "$ws_path" "$uuid" "$listen_addr" "$cert_path" "$key_path"

    #--- Test config ---
    log_info "Testing configuration..."
    if ! "$XRAY_BIN" run -test -config "$XRAY_CONF" 2>&1; then
        log_error "Configuration test failed."
        exit 1
    fi

    #--- Setup systemd ---
    setup_systemd_service

    #--- Check status ---
    check_status "$inbound_port"

    #--- Print link ---
    print_subscription_link "$uuid" "$server_address" "$inbound_port" "$ws_path"

    log_info "Installation completed successfully!"
}

#============================================#
#  Entry Point                              #
#============================================#

main "$@"
