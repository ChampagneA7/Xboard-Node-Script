#!/usr/bin/env bash
set -uo pipefail

SCRIPT_NAME="Xboard-Node-Script"
SCRIPT_VERSION="1.4.1"
SCRIPT_RAW_BASE="${XBOARD_SCRIPT_RAW_BASE:-https://raw.githubusercontent.com/ChampagneA7/Xboard-Node-Script/main}"
OFFICIAL_INSTALL_URL="${XBOARD_NODE_INSTALL_URL:-https://raw.githubusercontent.com/cedar2025/xboard-node/dev/install.sh}"
SS2022_INSTALL_URL="${XBOARD_SS2022_INSTALL_URL:-https://raw.githubusercontent.com/yahuisme/ss-2022/main/install.sh}"
TCPFIT_URL="${XBOARD_TCPFIT_URL:-https://raw.githubusercontent.com/Kylin010/tcpfit/main/tcpfit.sh}"
SNI_CHECK_URL="${XBOARD_SNI_CHECK_URL:-https://raw.githubusercontent.com/CatEacc/vps-linux-tuning/main/sni-check.sh}"

XBOARD_ROOT="${XBOARD_ROOT:-/etc/xboard-node}"
XBOARD_CONFIG="${XBOARD_CONFIG:-${XBOARD_ROOT}/config.yml}"
XBOARD_IPV4_CONFIG="${XBOARD_ROOT}/singbox-ipv4.json"
XBOARD_NETWORK_POLICY_FILE="${XBOARD_ROOT}/network.conf"
XBOARD_SERVICE="${XBOARD_SERVICE:-xboard-node.service}"
XBOARD_BIN="${XBOARD_BIN:-/usr/local/bin/xboard-node}"
XBCTL_BIN="${XBCTL_BIN:-/usr/local/bin/xbctl}"
RELAY_ROOT="${XBOARD_RELAY_ROOT:-/etc/xboard-node/relay}"
RELAY_LANDING_PROFILE="${RELAY_ROOT}/landing.env"
RELAY_TRANSIT_PROFILE="${RELAY_ROOT}/transit.env"
RELAY_DEFAULT_PORT="8388"
RELAY_DEFAULT_METHOD="2022-blake3-aes-128-gcm"
RELAY_DEFAULT_TAG="landing-ss2022"
RELAY_TCP_ONLY="${XBOARD_RELAY_TCP_ONLY:-1}"
RELAY_IPV4_ONLY="${XBOARD_RELAY_IPV4_ONLY:-1}"
SS2022_SERVICE="${XBOARD_SS2022_SERVICE:-ss-rust}"
SS2022_BIN="${XBOARD_SS2022_BIN:-/usr/local/bin/ss-rust}"
SS2022_CONFIG="${XBOARD_SS2022_CONFIG:-/etc/ss-rust/config.json}"
SS2022_VERSION_FILE="${XBOARD_SS2022_VERSION_FILE:-/etc/ss-rust/ver.txt}"
SS2022_RELEASE_API="${XBOARD_SS2022_RELEASE_API:-https://api.github.com/repos/shadowsocks/shadowsocks-rust/releases/latest}"
FIREWALL_ROOT="${XBOARD_FIREWALL_ROOT:-/etc/xboard-node/firewall}"
FIREWALL_POLICY_FILE="${FIREWALL_ROOT}/policy.conf"
FIREWALL_P2P_POLICY_FILE="${FIREWALL_ROOT}/p2p.conf"
FIREWALL_RELAY_POLICY_FILE="${FIREWALL_ROOT}/relay.conf"
FIREWALL_RULES_FILE="${FIREWALL_ROOT}/rules.nft"
FIREWALL_IPTABLES_HELPER="${FIREWALL_ROOT}/apply-iptables.sh"
FIREWALL_SERVICE="xns-firewall.service"
FIREWALL_SERVICE_FILE="${XBOARD_FIREWALL_SERVICE_FILE:-/etc/systemd/system/${FIREWALL_SERVICE}}"
FIREWALL_TABLE="xns_ports"
UFW_BEFORE_FILE="${XBOARD_UFW_BEFORE_FILE:-/etc/ufw/before.rules}"
UFW_BEFORE6_FILE="${XBOARD_UFW_BEFORE6_FILE:-/etc/ufw/before6.rules}"
UFW_BLOCK_BEGIN="# BEGIN XNS PORT POLICY"
UFW_BLOCK_END="# END XNS PORT POLICY"
UFW_CHAIN_BEGIN="# BEGIN XNS PORT CHAIN"
UFW_CHAIN_END="# END XNS PORT CHAIN"
UFW_CHAIN_NAME="XNS_UFW_PORTS"
UFW_RELAY_BEGIN="# BEGIN XNS RELAY POLICY"
UFW_RELAY_END="# END XNS RELAY POLICY"
UFW_RELAY_CHAIN_NAME="XNS_UFW_RELAY"
UFW_P2P_BEGIN="# BEGIN XNS P2P POLICY"
UFW_P2P_END="# END XNS P2P POLICY"
P2P_CHAIN_NAME="XNS_P2P"
P2P_DEFAULT_PORTS="6881-6999/tcp,6881-6999/udp,51413/tcp,51413/udp"
FIREWALL_SSH_FALLBACK_PORT="22"
FIREWALL_FIREWALLD_ALLOW_PRIORITY="-31999"
FIREWALL_FIREWALLD_DROP_PRIORITY="-31998"
FIREWALL_FIREWALLD_RELAY_PRIORITY="-32000"
FIREWALL_FIREWALLD_RELAY_DROP_PRIORITY="-32001"

if [[ -n ${XBOARD_UPSTREAM_CACHE_ROOT:-} ]]; then
    UPSTREAM_CACHE_ROOT=$XBOARD_UPSTREAM_CACHE_ROOT
elif [[ ${EUID:-$(id -u)} -eq 0 ]]; then
    UPSTREAM_CACHE_ROOT="/var/cache/xboard-node-script/upstream"
else
    UPSTREAM_CACHE_ROOT="${XDG_CACHE_HOME:-${HOME:-/tmp}/.cache}/xboard-node-script/upstream"
fi

if [[ -t 1 ]]; then
    RED='\033[0;31m'
    GREEN='\033[0;32m'
    YELLOW='\033[0;33m'
    BLUE='\033[0;36m'
    PLAIN='\033[0m'
else
    RED=''
    GREEN=''
    YELLOW=''
    BLUE=''
    PLAIN=''
fi

log_info() { printf '%b[INFO]%b %s\n' "$BLUE" "$PLAIN" "$*"; }
log_ok() { printf '%b[OK]%b %s\n' "$GREEN" "$PLAIN" "$*"; }
log_warn() { printf '%b[WARN]%b %s\n' "$YELLOW" "$PLAIN" "$*" >&2; }
log_error() { printf '%b[ERROR]%b %s\n' "$RED" "$PLAIN" "$*" >&2; }

die() {
    log_error "$*"
    exit 1
}

require_root() {
    [[ ${EUID:-$(id -u)} -eq 0 ]] || die "请使用 root 用户运行（sudo xns）。"
}

require_linux_systemd() {
    [[ $(uname -s) == "Linux" ]] || die "当前脚本只支持 Linux。"
    command -v systemctl >/dev/null 2>&1 || die "当前系统没有 systemd，暂不支持。"
}

check_platform() {
    local arch
    arch=$(uname -m 2>/dev/null || true)
    case "$arch" in
        x86_64|amd64|aarch64|arm64) ;;
        *) log_warn "检测到架构 ${arch:-unknown}，请确认 Xboard-Node 官方安装器支持该架构。" ;;
    esac
    if [[ $(getconf LONG_BIT 2>/dev/null || printf '64') == "32" ]]; then
        die "Xboard-Node 不支持 32 位系统。"
    fi
}

read_line() {
    local prompt=$1
    local value=""
    if [[ -r /dev/tty ]]; then
        IFS= read -r -p "$prompt" value </dev/tty
    else
        IFS= read -r -p "$prompt" value
    fi
    printf '%s' "$value"
}

prompt_value() {
    local __result=$1
    local prompt=$2
    local default_value=${3:-}
    local suffix=": "
    local value

    [[ -n $default_value ]] && suffix=" [${default_value}]: "
    value=$(read_line "${prompt}${suffix}")
    [[ -z $value ]] && value=$default_value
    printf -v "$__result" '%s' "$value"
}

confirm() {
    local prompt=$1
    local default_value=${2:-n}
    local hint="[y/N]"
    local value

    [[ $default_value == "y" ]] && hint="[Y/n]"
    value=$(read_line "${prompt} ${hint}: ")
    [[ -z $value ]] && value=$default_value
    [[ $value =~ ^[Yy]([Ee][Ss])?$ ]]
}

normalize_panel_url() {
    local url=$1
    url="${url%/}"
    if [[ $url != http://* && $url != https://* ]]; then
        url="https://${url}"
    fi
    printf '%s' "$url"
}

is_positive_int() {
    [[ ${1:-} =~ ^[1-9][0-9]*$ ]]
}

is_non_negative_int() {
    [[ ${1:-} =~ ^[0-9]+$ ]]
}

is_port() {
    local port=${1:-}
    is_non_negative_int "$port" || return 1
    ((${#port} <= 5)) || return 1
    ((10#$port >= 0 && 10#$port <= 65535))
}

ensure_downloader() {
    if command -v curl >/dev/null 2>&1 || command -v wget >/dev/null 2>&1; then
        return 0
    fi

    log_warn "未检测到 curl/wget，尝试安装 curl..."
    if command -v apt-get >/dev/null 2>&1; then
        apt-get update -qq && DEBIAN_FRONTEND=noninteractive apt-get install -y curl ca-certificates >/dev/null
    elif command -v dnf >/dev/null 2>&1; then
        dnf install -y curl ca-certificates >/dev/null
    elif command -v yum >/dev/null 2>&1; then
        yum install -y curl ca-certificates >/dev/null
    elif command -v apk >/dev/null 2>&1; then
        apk add --no-cache curl ca-certificates >/dev/null
    else
        die "请先安装 curl 或 wget。"
    fi
    command -v curl >/dev/null 2>&1 || command -v wget >/dev/null 2>&1 \
        || die "curl/wget 安装失败。"
}

fetch_file() {
    local url=$1
    local output=$2

    if command -v curl >/dev/null 2>&1; then
        curl -fLsS --retry 3 --connect-timeout 15 --max-time 180 -o "$output" "$url"
        return
    fi
    if command -v wget >/dev/null 2>&1; then
        wget -q -O "$output" "$url"
        return
    fi
    die "未找到 curl 或 wget。"
}

file_sha256() {
    local path=$1

    if command -v sha256sum >/dev/null 2>&1; then
        sha256sum "$path" | awk '{print $1}'
        return
    fi
    if command -v shasum >/dev/null 2>&1; then
        shasum -a 256 "$path" | awk '{print $1}'
        return
    fi
    return 1
}

cache_bust_url() {
    local url=$1
    local separator="?"

    [[ $url == *\?* ]] && separator="&"
    printf '%s%s_ts=%s' "$url" "$separator" "$(date +%s)"
}

service_active() {
    systemctl is-active --quiet "$1"
}

service_enabled() {
    systemctl is-enabled --quiet "$1" >/dev/null 2>&1
}

xboard_installed() {
    [[ -f $XBOARD_CONFIG || -x $XBOARD_BIN ]]
}

xboard_network_policy() {
    if grep -Fq "custom_config: ${XBOARD_IPV4_CONFIG}" "$XBOARD_CONFIG" 2>/dev/null; then
        printf 'ipv4'
    else
        printf 'dual'
    fi
}

xboard_apply_custom_config_path() {
    local source=$1 destination=$2 custom_path=$XBOARD_IPV4_CONFIG

    if grep -Eq '^[[:space:]]*custom_config:' "$source"; then
        if grep -Fq "custom_config: ${custom_path}" "$source"; then
            cp -p "$source" "$destination"
            return
        fi
        log_error "检测到已有其他 custom_config，拒绝覆盖：$(grep -E '^[[:space:]]*custom_config:' "$source" | head -n 1)"
        return 1
    fi
    awk -v path="$custom_path" '
        function indent(line) {
            match(line, /[^ ]/)
            return RSTART ? RSTART - 1 : 0
        }
        function spaces(count, value, i) {
            value = ""
            for (i = 0; i < count; i++) value = value " "
            return value
        }
        BEGIN { in_kernel = 0; inserted = 0; kernel_indent = 0 }
        {
            line = $0
            if (!in_kernel && line ~ /^[ ]*kernel:[ ]*$/) {
                in_kernel = 1
                inserted = 0
                kernel_indent = indent(line)
                print
                next
            }
            if (in_kernel) {
                line_indent = indent(line)
                if (line !~ /^[ ]*$/ && line !~ /^[ ]*#/ && line_indent <= kernel_indent) {
                    if (!inserted) {
                        print spaces(kernel_indent + 2) "custom_config: " path
                        inserted = 1
                    }
                    in_kernel = 0
                }
            }
            print
        }
        END {
            if (in_kernel && !inserted) {
                print spaces(kernel_indent + 2) "custom_config: " path
            }
        }
    ' "$source" >"$destination"
    if ! grep -Fq "custom_config: ${custom_path}" "$destination"; then
        log_error "未找到可写入 custom_config 的 kernel 配置块。"
        return 1
    fi
}

xboard_remove_custom_config_path() {
    local source=$1 destination=$2 custom_path=$XBOARD_IPV4_CONFIG

    awk -v path="$custom_path" '
        $0 !~ /^[ ]*custom_config:[ ]*/ || index($0, path) == 0 { print }
    ' "$source" >"$destination"
}

xboard_write_ipv4_config() {
    local tmp

    mkdir -p "$XBOARD_ROOT" || return 1
    chmod 0700 "$XBOARD_ROOT" 2>/dev/null || true
    tmp=$(mktemp "${XBOARD_IPV4_CONFIG}.XXXXXX") || return 1
    cat >"$tmp" <<'EOF'
{
  "dns": {
    "servers": [
      {
        "type": "https",
        "tag": "dns-ipv4",
        "server": "1.1.1.1",
        "server_port": 443,
        "path": "/dns-query"
      }
    ],
    "final": "dns-ipv4",
    "strategy": "ipv4_only"
  }
}
EOF
    chmod 0600 "$tmp" || {
        rm -f "$tmp"
        return 1
    }
    mv -f "$tmp" "$XBOARD_IPV4_CONFIG"
}

xboard_write_network_policy() {
    local policy=$1 tmp

    tmp=$(mktemp "${XBOARD_NETWORK_POLICY_FILE}.XXXXXX") || return 1
    {
        printf 'XNS_NETWORK_POLICY=%q\n' "$policy"
        printf 'XNS_NETWORK_UPDATED_AT=%q\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    } >"$tmp" || {
        rm -f "$tmp"
        return 1
    }
    chmod 0600 "$tmp" || {
        rm -f "$tmp"
        return 1
    }
    mv -f "$tmp" "$XBOARD_NETWORK_POLICY_FILE"
}

xboard_restore_optional_file() {
    local backup=$1 target=$2 existed=$3

    if ((existed == 1)); then
        cp -p "$backup" "$target"
    else
        rm -f "$target"
    fi
}

xboard_enable_ipv4() {
    local restart=${1:-1} backup timestamp tmp
    local had_ipv4_config=0 had_policy=0 ipv4_backup="" policy_backup=""

    xboard_installed || {
        log_error "Xboard-Node 尚未安装。"
        return 1
    }
    [[ -f $XBOARD_CONFIG ]] || {
        log_error "找不到 ${XBOARD_CONFIG}。"
        return 1
    }
    if ! grep -Eq '^[[:space:]]*type:[[:space:]]*singbox[[:space:]]*$' "$XBOARD_CONFIG"; then
        log_error "IPv4 策略当前只支持 sing-box 内核。"
        return 1
    fi
    if [[ -f $XBOARD_IPV4_CONFIG ]]; then
        had_ipv4_config=1
        ipv4_backup=$(mktemp "${TMPDIR:-/tmp}/xns-ipv4-config.XXXXXX") || return 1
        cp -p "$XBOARD_IPV4_CONFIG" "$ipv4_backup" || {
            rm -f "$ipv4_backup"
            return 1
        }
    fi
    if [[ -f $XBOARD_NETWORK_POLICY_FILE ]]; then
        had_policy=1
        policy_backup=$(mktemp "${TMPDIR:-/tmp}/xns-network-policy.XXXXXX") || {
            rm -f "$ipv4_backup"
            return 1
        }
        cp -p "$XBOARD_NETWORK_POLICY_FILE" "$policy_backup" || {
            rm -f "$ipv4_backup" "$policy_backup"
            return 1
        }
    fi
    timestamp=$(date +%Y%m%d%H%M%S)
    mkdir -p "${XBOARD_ROOT}/backups" || {
        rm -f "$ipv4_backup" "$policy_backup"
        return 1
    }
    backup="${XBOARD_ROOT}/backups/config.yml.ipv4-${timestamp}"
    cp -p "$XBOARD_CONFIG" "$backup" || {
        rm -f "$ipv4_backup" "$policy_backup"
        return 1
    }
    tmp=$(mktemp "${XBOARD_CONFIG}.ipv4.XXXXXX") || {
        rm -f "$ipv4_backup" "$policy_backup"
        return 1
    }
    if ! xboard_write_ipv4_config \
        || ! xboard_apply_custom_config_path "$backup" "$tmp"; then
        rm -f "$tmp"
        xboard_restore_optional_file "$ipv4_backup" "$XBOARD_IPV4_CONFIG" "$had_ipv4_config" || true
        rm -f "$ipv4_backup" "$policy_backup"
        return 1
    fi
    chmod --reference="$XBOARD_CONFIG" "$tmp" 2>/dev/null || chmod 0600 "$tmp"
    if ! mv -f "$tmp" "$XBOARD_CONFIG"; then
        xboard_restore_optional_file "$ipv4_backup" "$XBOARD_IPV4_CONFIG" "$had_ipv4_config" || true
        rm -f "$ipv4_backup" "$policy_backup"
        return 1
    fi
    if ! xboard_write_network_policy ipv4; then
        cp -p "$backup" "$XBOARD_CONFIG"
        xboard_restore_optional_file "$ipv4_backup" "$XBOARD_IPV4_CONFIG" "$had_ipv4_config" || true
        xboard_restore_optional_file "$policy_backup" "$XBOARD_NETWORK_POLICY_FILE" "$had_policy" || true
        rm -f "$ipv4_backup" "$policy_backup"
        return 1
    fi
    if ((restart == 1)); then
        if ! cmd_restart; then
            cp -p "$backup" "$XBOARD_CONFIG"
            xboard_restore_optional_file "$ipv4_backup" "$XBOARD_IPV4_CONFIG" "$had_ipv4_config" || true
            xboard_restore_optional_file "$policy_backup" "$XBOARD_NETWORK_POLICY_FILE" "$had_policy" || true
            log_warn "IPv4 策略启动验证失败，已恢复原配置。"
            cmd_restart >/dev/null 2>&1 || true
            rm -f "$ipv4_backup" "$policy_backup"
            return 1
        fi
    fi
    rm -f "$ipv4_backup" "$policy_backup"
    log_ok "已启用 sing-box IPv4-only DNS 策略。"
}

xboard_disable_ipv4() {
    local restart=${1:-1} backup timestamp tmp
    local had_ipv4_config=0 had_policy=0 ipv4_backup="" policy_backup=""

    xboard_installed || {
        log_error "Xboard-Node 尚未安装。"
        return 1
    }
    [[ -f $XBOARD_CONFIG ]] || return 0
    if [[ -f $XBOARD_IPV4_CONFIG ]]; then
        had_ipv4_config=1
        ipv4_backup=$(mktemp "${TMPDIR:-/tmp}/xns-ipv4-config.XXXXXX") || return 1
        cp -p "$XBOARD_IPV4_CONFIG" "$ipv4_backup" || {
            rm -f "$ipv4_backup"
            return 1
        }
    fi
    if [[ -f $XBOARD_NETWORK_POLICY_FILE ]]; then
        had_policy=1
        policy_backup=$(mktemp "${TMPDIR:-/tmp}/xns-network-policy.XXXXXX") || {
            rm -f "$ipv4_backup"
            return 1
        }
        cp -p "$XBOARD_NETWORK_POLICY_FILE" "$policy_backup" || {
            rm -f "$ipv4_backup" "$policy_backup"
            return 1
        }
    fi
    timestamp=$(date +%Y%m%d%H%M%S)
    mkdir -p "${XBOARD_ROOT}/backups" || {
        rm -f "$ipv4_backup" "$policy_backup"
        return 1
    }
    backup="${XBOARD_ROOT}/backups/config.yml-dual-${timestamp}"
    cp -p "$XBOARD_CONFIG" "$backup" || {
        rm -f "$ipv4_backup" "$policy_backup"
        return 1
    }
    tmp=$(mktemp "${XBOARD_CONFIG}.dual.XXXXXX") || {
        rm -f "$ipv4_backup" "$policy_backup"
        return 1
    }
    if ! xboard_remove_custom_config_path "$XBOARD_CONFIG" "$tmp"; then
        rm -f "$tmp"
        rm -f "$ipv4_backup" "$policy_backup"
        return 1
    fi
    chmod --reference="$XBOARD_CONFIG" "$tmp" 2>/dev/null || chmod 0600 "$tmp"
    if ! mv -f "$tmp" "$XBOARD_CONFIG"; then
        rm -f "$ipv4_backup" "$policy_backup"
        return 1
    fi
    rm -f "$XBOARD_IPV4_CONFIG" "$XBOARD_NETWORK_POLICY_FILE"
    if ((restart == 1)); then
        if ! cmd_restart; then
            cp -p "$backup" "$XBOARD_CONFIG"
            xboard_restore_optional_file "$ipv4_backup" "$XBOARD_IPV4_CONFIG" "$had_ipv4_config" || true
            xboard_restore_optional_file "$policy_backup" "$XBOARD_NETWORK_POLICY_FILE" "$had_policy" || true
            log_warn "双栈策略启动验证失败，已恢复原配置。"
            cmd_restart >/dev/null 2>&1 || true
            rm -f "$ipv4_backup" "$policy_backup"
            return 1
        fi
    fi
    rm -f "$ipv4_backup" "$policy_backup"
    log_ok "已恢复 IPv4 + IPv6 双栈策略。"
}

xboard_show_ipv4_status() {
    local policy

    policy=$(xboard_network_policy)
    printf '网络出站策略: %s\n' "$policy"
    if [[ $policy == "ipv4" ]]; then
        printf 'DNS: ipv4_only（AAAA 不参与连接）\n'
        printf '配置: %s\n' "$XBOARD_IPV4_CONFIG"
    else
        printf 'DNS: 双栈（由上游解析决定）\n'
    fi
    [[ -f $XBOARD_NETWORK_POLICY_FILE ]] && grep -E '^XNS_NETWORK_' "$XBOARD_NETWORK_POLICY_FILE"
}

run_official_installer() {
    local tmp
    local result

    ensure_downloader
    tmp=$(mktemp "${TMPDIR:-/tmp}/xboard-node-install.XXXXXX") || return 1

    log_info "下载 Xboard-Node 官方安装器..."
    if ! fetch_file "$OFFICIAL_INSTALL_URL" "$tmp"; then
        rm -f "$tmp"
        return 1
    fi
    if ! bash -n "$tmp"; then
        rm -f "$tmp"
        log_error "官方安装器语法校验失败，未执行安装。"
        return 1
    fi

    bash "$tmp" "$@"
    result=$?
    rm -f "$tmp"
    return "$result"
}

current_health_port() {
    local port=""
    if [[ -x $XBCTL_BIN ]]; then
        port=$("$XBCTL_BIN" config health-port --config "$XBOARD_CONFIG" 2>/dev/null || true)
        if [[ $port =~ ^[0-9]+$ ]]; then
            printf '%s' "$port"
            return 0
        fi
    fi
    port=$(awk '
        /health_port:[[:space:]]*[0-9]+/ {
            value=$0
            sub(/^.*health_port:[[:space:]]*/, "", value)
            sub(/[^0-9].*$/, "", value)
            print value
            exit
        }
    ' "$XBOARD_CONFIG" 2>/dev/null)
    printf '%s' "${port:-65530}"
}

wait_for_health() {
    local port
    local deadline=$((SECONDS + 45))

    service_active "$XBOARD_SERVICE" || return 1
    port=$(current_health_port)
    if [[ -z $port || $port -eq 0 ]] || ! command -v curl >/dev/null 2>&1; then
        sleep 3
        service_active "$XBOARD_SERVICE"
        return
    fi

    log_info "等待健康检查：http://127.0.0.1:${port}/healthz"
    while ((SECONDS < deadline)); do
        if curl -fsS --max-time 2 "http://127.0.0.1:${port}/healthz" >/dev/null 2>&1; then
            sleep 3
            service_active "$XBOARD_SERVICE"
            return
        fi
        sleep 1
    done
    return 1
}

runtime_log_has_fatal_error() {
    grep -Eq 'machine instance exited with error|machine nodes status (401|403)|Machine not found or disabled'
}

extract_node_summaries() {
    LC_ALL=C sed -n 's/.*machine: starting node \([0-9][0-9]*\) (\([[:alnum:]_-]*\)\/.*/node_id=\1 protocol=\2/p' \
        | sort -u
}

extract_listener_summaries() {
    LC_ALL=C sed -n 's/.*\[\([a-z0-9][a-z0-9-]*:[0-9][0-9]*\)\] started.*/\1/p' \
        | sort -u
}

show_runtime_summary() {
    local remaining=5 recent_log nodes listeners

    while ((remaining > 0)); do
        recent_log=$(journalctl -u "$XBOARD_SERVICE" --since "5 minutes ago" --no-pager 2>/dev/null || true)
        nodes=$(printf '%s\n' "$recent_log" | extract_node_summaries | paste -sd ',' -)
        listeners=$(printf '%s\n' "$recent_log" | extract_listener_summaries | paste -sd ',' -)
        if [[ -n $nodes || -n $listeners ]]; then
            break
        fi
        remaining=$((remaining - 1))
        sleep 1
    done

    if [[ -n $nodes ]]; then
        log_info "当前 Machine 节点：${nodes}"
    fi
    if [[ -n $listeners ]]; then
        log_info "当前监听端口：${listeners}"
    fi
}

start_xboard() {
    local discovered started_at

    systemctl daemon-reload
    if ! systemctl enable "$XBOARD_SERVICE" >/dev/null 2>&1; then
        log_error "Xboard-Node 开机自启设置失败。"
        return 1
    fi
    if ! systemctl is-enabled --quiet "$XBOARD_SERVICE"; then
        log_error "Xboard-Node 开机自启状态验证失败。"
        return 1
    fi
    log_ok "Xboard-Node 已设置开机自启。"
    started_at=$(date +%s)
    if ! systemctl restart "$XBOARD_SERVICE"; then
        log_error "Xboard-Node 重启失败。"
        return 1
    fi
    if ! wait_for_health; then
        log_error "Xboard-Node 健康检查失败。"
        return 1
    fi
    if journalctl -u "$XBOARD_SERVICE" --since "@${started_at}" --no-pager 2>/dev/null | runtime_log_has_fatal_error; then
        log_error "Xboard-Node 已启动但运行时报错，最近日志："
        journalctl -u "$XBOARD_SERVICE" --since "@${started_at}" -n 30 --no-pager -l || true
        return 1
    fi
    log_ok "Xboard-Node 已启动，开机自启已启用。"
    discovered=$(journalctl -u "$XBOARD_SERVICE" --since "2 minutes ago" --no-pager 2>/dev/null \
        | sed -n 's/.*discovered \([0-9][0-9]*\) nodes.*/\1/p' \
        | tail -n 1)
    if [[ -n $discovered && $discovered -eq 0 ]]; then
        log_warn "当前没有发现节点，请确认面板已完成节点绑定。"
    elif [[ -n $discovered ]]; then
        log_ok "当前发现 ${discovered} 个节点。"
    fi
    show_runtime_summary
}

choose_mode() {
    local __result=$1
    local choice
    printf '%s\n' "请选择运行模式：" >&2
    printf '%s\n' "  1. Machine mode（推荐，可查看机器状态）" >&2
    printf '%s\n' "  2. Node mode" >&2
    prompt_value choice "请输入选择" "1"
    case "$choice" in
        1|machine|MACHINE) printf -v "$__result" '%s' "machine" ;;
        2|node|NODE) printf -v "$__result" '%s' "node" ;;
        *) die "无效选择：${choice}" ;;
    esac
}

cmd_install() {
    local panel="" token="" mode="" machine_id="" node_id="" node_type=""
    local kernel="singbox" health_port=65530 force=0 network_policy=""

    require_root
    require_linux_systemd
    check_platform

    while (($# > 0)); do
        case "$1" in
            --ipv4|--ipv4-only)
                network_policy="ipv4"
                shift
                ;;
            --dual|--ipv4-ipv6)
                network_policy="dual"
                shift
                ;;
            *)
                die "未知安装参数：$1"
                ;;
        esac
    done

    prompt_value panel "面板地址" ""
    [[ -n $panel ]] || die "面板地址不能为空。"
    panel=$(normalize_panel_url "$panel")
    choose_mode mode

    if [[ $mode == "machine" ]]; then
        prompt_value machine_id "Machine ID" ""
        is_positive_int "$machine_id" || die "Machine ID 必须是正整数。"
        prompt_value token "Machine Token" ""
    else
        prompt_value node_id "Node ID" ""
        is_positive_int "$node_id" || die "Node ID 必须是正整数。"
        prompt_value node_type "节点协议（可留空）" ""
        prompt_value token "服务器 Token" ""
    fi
    [[ -n $token ]] || die "Token 不能为空。"
    prompt_value kernel "内核 (singbox/xray)" "$kernel"
    case "$kernel" in
        singbox|xray) ;;
        *) die "内核仅支持 singbox 或 xray。" ;;
    esac
    prompt_value health_port "健康检查端口" "$health_port"
    is_port "$health_port" || die "健康检查端口必须在 0-65535 之间。"
    if [[ -z $network_policy ]]; then
        printf '%s\n' "网络出站策略：" >&2
        printf '%s\n' "  1. 仅 IPv4（推荐，避免不可用 IPv6 导致延迟测试超时）" >&2
        printf '%s\n' "  2. IPv4 + IPv6 双栈" >&2
        prompt_value network_policy "网络策略" "1"
        case "$network_policy" in
            1|ipv4|IPV4) network_policy="ipv4" ;;
            2|dual|DUAL) network_policy="dual" ;;
            *) die "网络策略无效：${network_policy}" ;;
        esac
    fi
    if [[ $network_policy == "ipv4" && $kernel != "singbox" ]]; then
        log_warn "IPv4-only 策略当前只支持 sing-box，xray 将使用双栈。"
        network_policy="dual"
    fi
    xboard_installed && force=1
    local args=(install --mode "$mode" --panel "$panel" --token "$token" --kernel "$kernel" --health-port "$health_port" --yes)
    [[ $force -eq 1 ]] && args+=(--force-reconfigure)
    if [[ $mode == "machine" ]]; then
        args+=(--machine-id "$machine_id")
    else
        args+=(--node-id "$node_id")
        [[ -n $node_type ]] && args+=(--node-type "$node_type")
    fi
    run_official_installer "${args[@]}" || die "安装失败。"
    if [[ $network_policy == "ipv4" ]]; then
        xboard_enable_ipv4 1 || die "写入 IPv4-only 策略失败。"
    else
        xboard_disable_ipv4 1 || die "清理旧 IPv4-only 策略失败。"
    fi
    start_xboard || die "安装完成，但开机自启或启动验证失败。"
    log_ok "Xboard-Node 安装完成，开机自启和启动验证已通过。"
}

cmd_ipv4() {
    local action=${1:-menu} choice

    require_root
    require_linux_systemd
    [[ $# -gt 0 ]] && shift
    case "$action" in
        status|show)
            require_root
            xboard_show_ipv4_status
            ;;
        on|enable|ipv4)
            xboard_enable_ipv4 1
            ;;
        off|disable|dual)
            xboard_disable_ipv4 1
            ;;
        help|--help|-h)
            cat <<'EOF'
用法:
  xns ipv4 status             查看当前出站网络策略
  xns ipv4 on                 仅使用 IPv4（ipv4_only DNS）
  xns ipv4 off                恢复 IPv4 + IPv6 双栈
EOF
            ;;
        menu)
            while true; do
                xboard_show_ipv4_status
                printf '\n%s\n' '网络出站策略：'
                printf '%s\n' '  1. 仅使用 IPv4（推荐）'
                printf '%s\n' '  2. 恢复 IPv4 + IPv6 双栈'
                printf '%s\n' '  0. 返回主菜单'
                choice=$(read_line "请输入选择 [0-2]: ")
                case "$choice" in
                    1) xboard_enable_ipv4 1 ;;
                    2) xboard_disable_ipv4 1 ;;
                    0|q|Q|exit|quit) return 0 ;;
                    *) log_warn "请输入正确的数字 [0-2]。" ;;
                esac
                read_line "按回车返回 IPv4 设置菜单..." >/dev/null
            done
            ;;
        *)
            die "未知 IPv4 操作：${action}"
            ;;
    esac
}

cmd_start() {
    require_root
    require_linux_systemd
    xboard_installed || die "Xboard-Node 尚未安装。"
    if ! systemctl start "$XBOARD_SERVICE"; then
        log_error "Xboard-Node 启动失败。"
        return 1
    fi
    if ! wait_for_health; then
        log_error "Xboard-Node 启动后健康检查失败。"
        return 1
    fi
    log_ok "Xboard-Node 已启动。"
    show_runtime_summary
}

cmd_stop() {
    require_root
    require_linux_systemd
    xboard_installed || die "Xboard-Node 尚未安装。"
    if ! systemctl stop "$XBOARD_SERVICE"; then
        log_error "Xboard-Node 停止失败。"
        return 1
    fi
    if service_active "$XBOARD_SERVICE"; then
        log_error "Xboard-Node 停止命令完成，但服务仍在运行。"
        return 1
    fi
    log_ok "Xboard-Node 已停止。"
}

cmd_restart() {
    require_root
    require_linux_systemd
    xboard_installed || die "Xboard-Node 尚未安装。"
    if ! systemctl restart "$XBOARD_SERVICE"; then
        log_error "Xboard-Node 重启命令失败。"
        return 1
    fi
    if wait_for_health; then
        log_ok "Xboard-Node 重启成功。"
        show_runtime_summary
    else
        log_error "Xboard-Node 重启后健康检查失败。"
        return 1
    fi
}

cmd_status() {
    require_linux_systemd
    xboard_installed || {
        log_warn "Xboard-Node 尚未安装。"
        return 1
    }
    systemctl status "$XBOARD_SERVICE" --no-pager -l || true
    if [[ -x $XBCTL_BIN ]]; then
        "$XBCTL_BIN" list || true
    fi
}

cmd_log() {
    require_linux_systemd
    journalctl -u "$XBOARD_SERVICE" -n 200 --no-pager -l -f
}

cmd_enable() {
    require_root
    require_linux_systemd
    xboard_installed || die "Xboard-Node 尚未安装。"
    if ! systemctl enable "$XBOARD_SERVICE"; then
        log_error "设置开机自启失败。"
        return 1
    fi
    log_ok "已设置开机自启。"
}

cmd_disable() {
    require_root
    require_linux_systemd
    xboard_installed || die "Xboard-Node 尚未安装。"
    if ! systemctl disable "$XBOARD_SERVICE"; then
        log_error "取消开机自启失败。"
        return 1
    fi
    log_ok "已取消开机自启。"
}

cmd_update() {
    require_root
    require_linux_systemd
    xboard_installed || die "Xboard-Node 尚未安装。"
    run_official_installer upgrade || die "升级失败。"
    wait_for_health || die "升级完成，但健康检查失败，请查看：xns log"
    log_ok "Xboard-Node 升级完成。"
}

cmd_uninstall() {
    local args=(uninstall --yes)

    require_root
    require_linux_systemd
    xboard_installed || die "Xboard-Node 尚未安装。"
    confirm "确认卸载 Xboard-Node（默认保留配置）" "n" || return 0
    if confirm "是否同时删除 /etc/xboard-node 配置" "n"; then
        args+=(--purge)
    fi
    run_official_installer "${args[@]}" || die "卸载失败。"
    log_ok "Xboard-Node 已卸载。"
}

cmd_version() {
    if [[ -x $XBOARD_BIN ]]; then
        "$XBOARD_BIN" -v || true
    fi
    if [[ -x $XBCTL_BIN ]]; then
        "$XBCTL_BIN" version || true
    fi
    if [[ ! -x $XBOARD_BIN && ! -x $XBCTL_BIN ]]; then
        log_warn "Xboard-Node 尚未安装。"
        return 1
    fi
}

cmd_health() {
    local port
    require_linux_systemd
    xboard_installed || die "Xboard-Node 尚未安装。"
    command -v curl >/dev/null 2>&1 || die "未找到 curl。"
    port=$(current_health_port)
    if [[ -z $port || $port -eq 0 ]]; then
        if systemctl is-active "$XBOARD_SERVICE"; then
            log_ok "服务正在运行，健康检查端口已禁用。"
            return 0
        fi
        log_error "服务未运行。"
        return 1
    fi
    if ! curl -fsS "http://127.0.0.1:${port}/healthz"; then
        log_error "健康检查失败。"
        return 1
    fi
    printf '\n'
    log_ok "健康检查通过。"
}

cmd_list() {
    [[ -x $XBCTL_BIN ]] || die "未找到 xbctl。"
    "$XBCTL_BIN" list "$@"
}

is_ipv4() {
    local ip=${1:-} octet
    local -a octets

    [[ $ip =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ ]] || return 1
    IFS=. read -r -a octets <<<"$ip"
    for octet in "${octets[@]}"; do
        ((10#$octet <= 255)) || return 1
    done
}

is_service_port() {
    local port=${1:-}
    is_port "$port" || return 1
    ((10#$port >= 1))
}

parse_port_spec() {
    local spec=${1:-}

    PORT_SPEC_START=""
    PORT_SPEC_END=""
    PORT_SPEC_PROTOCOL=""
    PORT_SPEC_RANGE=""
    [[ $spec =~ ^([0-9]{1,5})(-([0-9]{1,5}))?/(tcp|udp)$ ]] || return 1
    PORT_SPEC_START=${BASH_REMATCH[1]}
    PORT_SPEC_END=${BASH_REMATCH[3]:-${BASH_REMATCH[1]}}
    PORT_SPEC_PROTOCOL=${BASH_REMATCH[4]}
    is_service_port "$PORT_SPEC_START" || return 1
    is_service_port "$PORT_SPEC_END" || return 1
    ((10#$PORT_SPEC_START <= 10#$PORT_SPEC_END)) || return 1
    if [[ $PORT_SPEC_START == "$PORT_SPEC_END" ]]; then
        PORT_SPEC_RANGE=$PORT_SPEC_START
    else
        PORT_SPEC_RANGE="${PORT_SPEC_START}-${PORT_SPEC_END}"
    fi
}

normalize_port_specs() {
    local input=${1:-} token start end protocol spec result="" seen=" "
    local -a tokens=() specs=()

    input=${input//,/ }
    [[ -n ${input//[[:space:]]/} ]] || return 1
    read -r -a tokens <<<"$input"
    for token in "${tokens[@]}"; do
        [[ $token =~ ^([0-9]{1,5})(-([0-9]{1,5}))?(/(tcp|udp|both))?$ ]] || return 1
        start=${BASH_REMATCH[1]}
        end=${BASH_REMATCH[3]:-$start}
        protocol=${BASH_REMATCH[5]:-both}
        protocol=${protocol,,}
        is_service_port "$start" || return 1
        is_service_port "$end" || return 1
        ((10#$start <= 10#$end)) || return 1
        if [[ $start == "$end" ]]; then
            spec=$start
        else
            spec="${start}-${end}"
        fi
        case "$protocol" in
            tcp|udp)
                specs+=("${spec}/${protocol}")
                ;;
            both)
                specs+=("${spec}/tcp" "${spec}/udp")
                ;;
            *)
                return 1
                ;;
        esac
    done
    ((${#specs[@]} > 0)) || return 1
    for spec in "${specs[@]}"; do
        [[ $seen == *" $spec "* ]] && continue
        seen+="$spec "
        result+="${result:+,}${spec}"
    done
    printf '%s' "$result"
}

merge_port_specs() {
    local input spec result="" seen=" "
    local -a specs=()

    for input in "$@"; do
        input=${input//,/ }
        [[ -n ${input//[[:space:]]/} ]] || continue
        read -r -a specs <<<"$input"
        for spec in "${specs[@]}"; do
            parse_port_spec "$spec" || return 1
            [[ $seen == *" $spec "* ]] && continue
            seen+="$spec "
            result+="${result:+,}${spec}"
        done
    done
    printf '%s' "$result"
}

port_specs_overlap() {
    local left=${1:-} right=${2:-} spec
    local -a left_specs=() right_specs=()
    local -a left_start=() left_end=() left_protocol=()
    local -a right_start=() right_end=() right_protocol=()
    local i j

    left=${left//,/ }
    right=${right//,/ }
    read -r -a left_specs <<<"$left"
    read -r -a right_specs <<<"$right"
    for spec in "${left_specs[@]}"; do
        parse_port_spec "$spec" || return 1
        left_start+=("$PORT_SPEC_START")
        left_end+=("$PORT_SPEC_END")
        left_protocol+=("$PORT_SPEC_PROTOCOL")
    done
    for spec in "${right_specs[@]}"; do
        parse_port_spec "$spec" || return 1
        right_start+=("$PORT_SPEC_START")
        right_end+=("$PORT_SPEC_END")
        right_protocol+=("$PORT_SPEC_PROTOCOL")
    done
    for ((i = 0; i < ${#left_specs[@]}; i++)); do
        for ((j = 0; j < ${#right_specs[@]}; j++)); do
            [[ ${left_protocol[i]} == "${right_protocol[j]}" ]] || continue
            if ((10#${left_start[i]} <= 10#${right_end[j]} \
                && 10#${right_start[j]} <= 10#${left_end[i]})); then
                return 0
            fi
        done
    done
    return 1
}

detect_ssh_port_specs() {
    local ssh_server_port="" result="" spec
    local -a candidates=("$FIREWALL_SSH_FALLBACK_PORT")

    if [[ -n ${SSH_CONNECTION:-} ]]; then
        read -r _ _ _ ssh_server_port <<<"$SSH_CONNECTION"
        is_service_port "$ssh_server_port" && candidates+=("$ssh_server_port")
    fi
    if command -v sshd >/dev/null 2>&1; then
        while IFS= read -r ssh_server_port; do
            is_service_port "$ssh_server_port" && candidates+=("$ssh_server_port")
        done < <(sshd -T 2>/dev/null | awk '$1 == "port" { print $2 }')
    fi
    for ssh_server_port in "${candidates[@]}"; do
        spec="${ssh_server_port}/tcp"
        case ",$result," in
            *",$spec,"*) continue ;;
        esac
        result+="${result:+,}${spec}"
    done
    printf '%s' "$result"
}

firewall_load_policy() {
    XNS_FIREWALL_BACKEND=""
    XNS_FIREWALL_MODE=""
    XNS_FIREWALL_PORTS=""
    XNS_FIREWALL_SSH_PORTS=""
    XNS_FIREWALL_UPDATED_AT=""
    [[ -f $FIREWALL_POLICY_FILE ]] || return 1
    # The policy is a root-managed file generated by this script.
    # shellcheck disable=SC1090
    source "$FIREWALL_POLICY_FILE" || return 1
    case "$XNS_FIREWALL_MODE" in
        whitelist|blacklist) ;;
        *) return 1 ;;
    esac
    case "$XNS_FIREWALL_BACKEND" in
        ufw|firewalld|nftables|iptables) ;;
        *) return 1 ;;
    esac
    normalize_port_specs "$XNS_FIREWALL_PORTS" >/dev/null || return 1
}

firewall_load_p2p_policy() {
    XNS_P2P_ENABLED=0
    XNS_P2P_BACKEND=""
    XNS_P2P_PORTS=""
    XNS_P2P_UPDATED_AT=""
    [[ -f $FIREWALL_P2P_POLICY_FILE ]] || return 1
    # The policy is a root-managed file generated by this script.
    # shellcheck disable=SC1090
    source "$FIREWALL_P2P_POLICY_FILE" || return 1
    [[ ${XNS_P2P_ENABLED:-0} == "1" ]] || return 1
    case "$XNS_P2P_BACKEND" in
        ufw|firewalld|nftables|iptables) ;;
        *) return 1 ;;
    esac
    normalize_port_specs "$XNS_P2P_PORTS" >/dev/null || return 1
}

firewall_load_relay_policy() {
    XNS_RELAY_FIREWALL_ENABLED=0
    XNS_RELAY_FIREWALL_BACKEND=""
    XNS_RELAY_FIREWALL_TRANSIT_IP=""
    XNS_RELAY_FIREWALL_PORT=""
    XNS_RELAY_FIREWALL_PROTOCOLS=""
    XNS_RELAY_FIREWALL_SSH_PORTS=""
    XNS_RELAY_FIREWALL_UPDATED_AT=""
    [[ -f $FIREWALL_RELAY_POLICY_FILE ]] || return 1
    # The policy is a root-managed file generated by this script.
    # shellcheck disable=SC1090
    source "$FIREWALL_RELAY_POLICY_FILE" || return 1
    [[ ${XNS_RELAY_FIREWALL_ENABLED:-0} == "1" ]] || return 1
    case "$XNS_RELAY_FIREWALL_BACKEND" in
        ufw|firewalld) ;;
        *) return 1 ;;
    esac
    is_ipv4 "$XNS_RELAY_FIREWALL_TRANSIT_IP" || return 1
    is_service_port "$XNS_RELAY_FIREWALL_PORT" || return 1
    case "$XNS_RELAY_FIREWALL_PROTOCOLS" in
        tcp|udp|tcp,udp) ;;
        *) return 1 ;;
    esac
    normalize_port_specs "$XNS_RELAY_FIREWALL_SSH_PORTS" >/dev/null || return 1
}

firewall_write_relay_policy() {
    local backend=$1 transit_ip=$2 port=$3 protocols=$4 ssh_specs=$5 tmp

    mkdir -p "$FIREWALL_ROOT" || return 1
    chmod 0700 "$FIREWALL_ROOT" || return 1
    tmp=$(mktemp "${FIREWALL_RELAY_POLICY_FILE}.XXXXXX") || return 1
    {
        printf 'XNS_RELAY_FIREWALL_ENABLED=1\n'
        printf 'XNS_RELAY_FIREWALL_BACKEND=%q\n' "$backend"
        printf 'XNS_RELAY_FIREWALL_TRANSIT_IP=%q\n' "$transit_ip"
        printf 'XNS_RELAY_FIREWALL_PORT=%q\n' "$port"
        printf 'XNS_RELAY_FIREWALL_PROTOCOLS=%q\n' "$protocols"
        printf 'XNS_RELAY_FIREWALL_SSH_PORTS=%q\n' "$ssh_specs"
        printf 'XNS_RELAY_FIREWALL_UPDATED_AT=%q\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    } >"$tmp" || {
        rm -f "$tmp"
        return 1
    }
    chmod 0600 "$tmp" || {
        rm -f "$tmp"
        return 1
    }
    mv -f "$tmp" "$FIREWALL_RELAY_POLICY_FILE"
}

firewall_detect_relay_backend() {
    local policy_backend="" p2p_backend=""

    if firewall_load_policy && firewall_backend_active "$XNS_FIREWALL_BACKEND"; then
        policy_backend=$XNS_FIREWALL_BACKEND
    fi
    if firewall_load_p2p_policy && firewall_p2p_backend_active "$XNS_P2P_BACKEND"; then
        p2p_backend=$XNS_P2P_BACKEND
    fi
    if [[ -n $policy_backend ]]; then
        case "$policy_backend" in
            ufw|firewalld)
                printf '%s' "$policy_backend"
                return 0
                ;;
            *)
                # An active nftables/iptables inbound policy can bypass a
                # separate UFW/firewalld relay chain. Refuse rather than
                # creating a source restriction that is not actually effective.
                printf '%s' "$policy_backend"
                return 0
                ;;
        esac
    fi
    if firewall_ufw_enabled; then
        printf 'ufw'
        return 0
    fi
    if command -v firewall-cmd >/dev/null 2>&1 \
        && firewall-cmd --state >/dev/null 2>&1 \
        && firewall_firewalld_priority_supported; then
        printf 'firewalld'
        return 0
    fi
    if [[ -n $p2p_backend ]]; then
        printf '%s' "$p2p_backend"
        return 0
    fi
    return 1
}

firewall_nft_table_active() {
    command -v nft >/dev/null 2>&1 || return 1
    nft list table inet "$FIREWALL_TABLE" >/dev/null 2>&1
}

detect_firewall_backends() {
    local result=""

    if command -v ufw >/dev/null 2>&1 \
        && ufw status 2>/dev/null | grep -q '^Status: active'; then
        result+="${result:+, }UFW"
    fi
    if command -v firewall-cmd >/dev/null 2>&1 \
        && firewall-cmd --state >/dev/null 2>&1; then
        result+="${result:+, }firewalld"
    fi
    if command -v nft >/dev/null 2>&1; then
        result+="${result:+, }nftables"
    fi
    printf '%s' "${result:-none}"
}

firewall_firewalld_priority_supported() {
    local version major minor

    command -v firewall-cmd >/dev/null 2>&1 || return 1
    version=$(firewall-cmd --version 2>/dev/null) || return 1
    [[ $version =~ ^([0-9]+)\.([0-9]+) ]] || return 1
    major=${BASH_REMATCH[1]}
    minor=${BASH_REMATCH[2]}
    ((major > 0 || minor >= 9))
}

firewall_detect_backend() {
    local requested=${1:-auto}

    case "$requested" in
        auto)
            if command -v ufw >/dev/null 2>&1 \
                && ufw status 2>/dev/null | grep -q '^Status: active'; then
                printf 'ufw'
                return 0
            fi
            if command -v firewall-cmd >/dev/null 2>&1 \
                && firewall-cmd --state >/dev/null 2>&1 \
                && firewall_firewalld_priority_supported; then
                printf 'firewalld'
                return 0
            fi
            if command -v firewall-cmd >/dev/null 2>&1 \
                && firewall-cmd --state >/dev/null 2>&1; then
                if command -v nft >/dev/null 2>&1; then
                    printf 'nftables'
                    return 0
                fi
                if command -v iptables >/dev/null 2>&1; then
                    printf 'iptables'
                    return 0
                fi
                return 1
            fi
            if command -v ufw >/dev/null 2>&1; then
                printf 'ufw'
                return 0
            fi
            if command -v firewall-cmd >/dev/null 2>&1 \
                && firewall_firewalld_priority_supported; then
                printf 'firewalld'
                return 0
            fi
            if command -v nft >/dev/null 2>&1; then
                printf 'nftables'
                return 0
            fi
            if command -v iptables >/dev/null 2>&1; then
                printf 'iptables'
                return 0
            fi
            return 1
            ;;
        ufw)
            command -v ufw >/dev/null 2>&1 || return 1
            ;;
        firewalld)
            command -v firewall-cmd >/dev/null 2>&1 || return 1
            ;;
        nftables)
            command -v nft >/dev/null 2>&1 || return 1
            ;;
        iptables)
            command -v iptables >/dev/null 2>&1 || return 1
            ;;
        *)
            return 1
            ;;
    esac
    printf '%s' "$requested"
}

firewall_ufw_enabled() {
    command -v ufw >/dev/null 2>&1 || return 1
    ufw status 2>/dev/null | grep -q '^Status: active' || return 1
    if [[ -f /etc/ufw/ufw.conf ]] \
        && ! grep -q '^ENABLED=yes' /etc/ufw/ufw.conf; then
        return 1
    fi
}

firewall_ufw_ipv6_enabled() {
    [[ ! -f /etc/default/ufw ]] \
        || grep -Eq '^IPV6=yes' /etc/default/ufw
}

firewall_ufw_active() {
    firewall_ufw_enabled || return 1
    command -v iptables >/dev/null 2>&1 || return 1
    iptables -w -C ufw-before-input -j "$UFW_CHAIN_NAME" >/dev/null 2>&1 \
        && iptables -w -S "$UFW_CHAIN_NAME" 2>/dev/null \
            | grep -q "^-A ${UFW_CHAIN_NAME} "
}

firewall_firewalld_active() {
    local zone

    command -v firewall-cmd >/dev/null 2>&1 || return 1
    zone=$(firewall-cmd --get-default-zone 2>/dev/null) || return 1
    firewall-cmd --zone="$zone" --list-rich-rules 2>/dev/null \
        | grep -Eq 'priority="-(3199[89]|19[89])"'
}

firewall_iptables_active() {
    command -v iptables >/dev/null 2>&1 || return 1
    iptables -w -C INPUT -j XNS_PORTS >/dev/null 2>&1
}

firewall_iptables_chain_has_drop() {
    local cmd=$1 chain=$2

    "$cmd" -w -S "$chain" 2>/dev/null | grep -q -- ' -j DROP'
}

firewall_ufw_p2p_active() {
    firewall_ufw_enabled || return 1
    command -v iptables >/dev/null 2>&1 || return 1
    iptables -w -C ufw-before-output -j "$P2P_CHAIN_NAME" >/dev/null 2>&1 \
        && iptables -w -C ufw-before-forward -j "$P2P_CHAIN_NAME" >/dev/null 2>&1 \
        && firewall_iptables_chain_has_drop iptables "$P2P_CHAIN_NAME" \
        || return 1
    if firewall_ufw_ipv6_enabled \
        && command -v ip6tables >/dev/null 2>&1 \
        && ip6tables -w -S >/dev/null 2>&1; then
        ip6tables -w -C ufw6-before-output -j "$P2P_CHAIN_NAME" >/dev/null 2>&1 \
            && ip6tables -w -C ufw6-before-forward -j "$P2P_CHAIN_NAME" >/dev/null 2>&1 \
            && firewall_iptables_chain_has_drop ip6tables "$P2P_CHAIN_NAME" \
            || return 1
    fi
    return 0
}

firewall_firewalld_p2p_active() {
    local rules

    command -v firewall-cmd >/dev/null 2>&1 || return 1
    rules=$(firewall-cmd --direct --get-all-rules 2>/dev/null) || return 1
    grep -Eq "^ipv4 filter OUTPUT 0 -j ${P2P_CHAIN_NAME}$" <<<"$rules" \
        && grep -Eq "^ipv4 filter FORWARD 0 -j ${P2P_CHAIN_NAME}$" <<<"$rules" \
        && grep -Eq "^ipv6 filter OUTPUT 0 -j ${P2P_CHAIN_NAME}$" <<<"$rules" \
        && grep -Eq "^ipv6 filter FORWARD 0 -j ${P2P_CHAIN_NAME}$" <<<"$rules" \
        && grep -Eq "^ipv4 filter ${P2P_CHAIN_NAME} 0 .* -j DROP$" <<<"$rules" \
        && grep -Eq "^ipv6 filter ${P2P_CHAIN_NAME} 0 .* -j DROP$" <<<"$rules"
}

firewall_nft_p2p_active() {
    command -v nft >/dev/null 2>&1 || return 1
    nft list chain inet "$FIREWALL_TABLE" output 2>/dev/null \
        | grep -Eq 'counter .*drop' \
        && nft list chain inet "$FIREWALL_TABLE" forward 2>/dev/null \
            | grep -Eq 'counter .*drop'
}

firewall_iptables_p2p_active() {
    command -v iptables >/dev/null 2>&1 || return 1
    iptables -w -C OUTPUT -j "$P2P_CHAIN_NAME" >/dev/null 2>&1 \
        && iptables -w -C FORWARD -j "$P2P_CHAIN_NAME" >/dev/null 2>&1 \
        && firewall_iptables_chain_has_drop iptables "$P2P_CHAIN_NAME" \
        || return 1
    if command -v ip6tables >/dev/null 2>&1 \
        && ip6tables -w -S >/dev/null 2>&1; then
        ip6tables -w -C OUTPUT -j "$P2P_CHAIN_NAME" >/dev/null 2>&1 \
            && ip6tables -w -C FORWARD -j "$P2P_CHAIN_NAME" >/dev/null 2>&1 \
            && firewall_iptables_chain_has_drop ip6tables "$P2P_CHAIN_NAME" \
            || return 1
    fi
    return 0
}

firewall_backend_active() {
    case "${1:-}" in
        ufw) firewall_ufw_active ;;
        firewalld) firewall_firewalld_active ;;
        nftables) firewall_nft_table_active ;;
        iptables) firewall_iptables_active ;;
        *) return 1 ;;
    esac
}

firewall_p2p_backend_active() {
    case "${1:-}" in
        ufw) firewall_ufw_p2p_active ;;
        firewalld) firewall_firewalld_p2p_active ;;
        nftables) firewall_nft_p2p_active ;;
        iptables) firewall_iptables_p2p_active ;;
        *) return 1 ;;
    esac
}

firewall_detect_p2p_backend() {
    local requested=${1:-auto}

    if [[ $requested != "auto" ]]; then
        firewall_detect_backend "$requested"
        return
    fi
    if firewall_ufw_enabled; then
        printf 'ufw'
        return 0
    fi
    if command -v firewall-cmd >/dev/null 2>&1 \
        && firewall-cmd --state >/dev/null 2>&1 \
        && firewall_firewalld_priority_supported; then
        printf 'firewalld'
        return 0
    fi
    if command -v nft >/dev/null 2>&1; then
        printf 'nftables'
        return 0
    fi
    if command -v iptables >/dev/null 2>&1; then
        printf 'iptables'
        return 0
    fi
    return 1
}

firewall_ufw_block_text() {
    local mode=$1 port_specs=$2 input_chain=$3 action spec dport
    local -a spec_list=()

    case "$mode" in
        whitelist) action="ACCEPT" ;;
        blacklist) action="DROP" ;;
        *) return 1 ;;
    esac
    printf '%s\n' "$UFW_BLOCK_BEGIN"
    printf -- '-A %s -j %s\n' "$input_chain" "$UFW_CHAIN_NAME"
    if [[ $mode == "whitelist" ]]; then
        printf -- '-A %s -i lo -j RETURN\n' "$UFW_CHAIN_NAME"
        printf -- '-A %s -m conntrack --ctstate RELATED,ESTABLISHED -j RETURN\n' "$UFW_CHAIN_NAME"
    fi
    port_specs=${port_specs//,/ }
    read -r -a spec_list <<<"$port_specs"
    for spec in "${spec_list[@]}"; do
        parse_port_spec "$spec" || return 1
        dport=$PORT_SPEC_START
        [[ $PORT_SPEC_START != "$PORT_SPEC_END" ]] \
            && dport="${PORT_SPEC_START}:${PORT_SPEC_END}"
        printf -- '-A %s -p %s --dport %s -j %s\n' \
            "$UFW_CHAIN_NAME" "$PORT_SPEC_PROTOCOL" "$dport" "$action"
    done
    if [[ $mode == "whitelist" ]]; then
        printf -- '-A %s -j DROP\n' "$UFW_CHAIN_NAME"
    fi
    printf '%s\n' "$UFW_BLOCK_END"
}

firewall_ufw_relay_text() {
    local transit_ip=$1 port=$2 protocols=$3 ssh_specs=$4 input_chain=${5:-ufw-before-input}
    local include_relay=${6:-1} spec dport proto
    local -a spec_list=()

    printf '%s\n' "$UFW_RELAY_BEGIN"
    printf ':%s - [0:0]\n' "$UFW_RELAY_CHAIN_NAME"
    printf -- '-A %s -j %s\n' "$input_chain" "$UFW_RELAY_CHAIN_NAME"
    ssh_specs=${ssh_specs//,/ }
    read -r -a spec_list <<<"$ssh_specs"
    for spec in "${spec_list[@]}"; do
        parse_port_spec "$spec" || return 1
        dport=$PORT_SPEC_START
        [[ $PORT_SPEC_START != "$PORT_SPEC_END" ]] \
            && dport="${PORT_SPEC_START}:${PORT_SPEC_END}"
        printf -- '-A %s -p %s --dport %s -j ACCEPT\n' \
            "$UFW_RELAY_CHAIN_NAME" "$PORT_SPEC_PROTOCOL" "$dport"
    done
    if ((include_relay == 1)); then
        for proto in tcp udp; do
            case ",${protocols}," in
                *",${proto},"*)
                    printf -- '-A %s -s %s -p %s --dport %s -j ACCEPT\n' \
                        "$UFW_RELAY_CHAIN_NAME" "$transit_ip" "$proto" "$port"
                    ;;
            esac
        done
        for proto in tcp udp; do
            case ",${protocols}," in
                *",${proto},"*)
                    printf -- '-A %s -p %s --dport %s -j DROP\n' \
                        "$UFW_RELAY_CHAIN_NAME" "$proto" "$port"
                    ;;
            esac
        done
    fi
    printf '%s\n' "$UFW_RELAY_END"
}

firewall_ufw_p2p_text() {
    local port_specs=$1 output_chain=${2:-ufw-before-output}
    local forward_chain=${3:-ufw-before-forward} spec dport
    local -a spec_list=()

    port_specs=${port_specs//,/ }
    [[ -n ${port_specs//[[:space:]]/} ]] || return 1
    read -r -a spec_list <<<"$port_specs"
    printf '%s\n' "$UFW_P2P_BEGIN"
    printf ':%s - [0:0]\n' "$P2P_CHAIN_NAME"
    printf -- '-A %s -j %s\n' "$output_chain" "$P2P_CHAIN_NAME"
    printf -- '-A %s -j %s\n' "$forward_chain" "$P2P_CHAIN_NAME"
    printf -- '-A %s -o lo -j RETURN\n' "$P2P_CHAIN_NAME"
    for spec in "${spec_list[@]}"; do
        parse_port_spec "$spec" || return 1
        dport=$PORT_SPEC_START
        [[ $PORT_SPEC_START != "$PORT_SPEC_END" ]] \
            && dport="${PORT_SPEC_START}:${PORT_SPEC_END}"
        printf -- '-A %s -p %s --dport %s -j DROP\n' \
            "$P2P_CHAIN_NAME" "$PORT_SPEC_PROTOCOL" "$dport"
    done
    printf '%s\n' "$UFW_P2P_END"
}

firewall_firewalld_rich_rules_text() {
    local mode=$1 port_specs=$2 family action prefix spec
    local -a spec_list=()

    case "$mode" in
        whitelist) action="accept" ;;
        blacklist) action="drop" ;;
        *) return 1 ;;
    esac
    port_specs=${port_specs//,/ }
    read -r -a spec_list <<<"$port_specs"
    for family in ipv4 ipv6; do
        for spec in "${spec_list[@]}"; do
            parse_port_spec "$spec" || return 1
            if [[ $mode == "whitelist" ]]; then
                printf 'rule priority="%s" family="%s" port port="%s" protocol="%s" accept\n' \
                    "$FIREWALL_FIREWALLD_ALLOW_PRIORITY" "$family" "$PORT_SPEC_RANGE" "$PORT_SPEC_PROTOCOL"
            else
                printf 'rule priority="%s" family="%s" port port="%s" protocol="%s" drop\n' \
                    "$FIREWALL_FIREWALLD_DROP_PRIORITY" "$family" "$PORT_SPEC_RANGE" "$PORT_SPEC_PROTOCOL"
            fi
        done
        if [[ $mode == "whitelist" ]]; then
            if [[ $family == "ipv4" ]]; then
                prefix="0.0.0.0/0"
            else
                prefix="::/0"
            fi
            printf 'rule priority="%s" family="%s" source address="%s" drop\n' \
                "$FIREWALL_FIREWALLD_DROP_PRIORITY" "$family" "$prefix"
        fi
    done
}

firewall_iptables_rule_lines() {
    local mode=$1 port_specs=$2 action spec dport
    local -a spec_list=()

    case "$mode" in
        whitelist) action="ACCEPT" ;;
        blacklist) action="DROP" ;;
        *) return 1 ;;
    esac
    port_specs=${port_specs//,/ }
    read -r -a spec_list <<<"$port_specs"
    for spec in "${spec_list[@]}"; do
        parse_port_spec "$spec" || return 1
        dport=$PORT_SPEC_START
        [[ $PORT_SPEC_START != "$PORT_SPEC_END" ]] \
            && dport="${PORT_SPEC_START}:${PORT_SPEC_END}"
        printf -- '-A XNS_PORTS -p %s --dport %s -j %s\n' \
            "$PORT_SPEC_PROTOCOL" "$dport" "$action"
    done
    [[ $mode == "whitelist" ]] && printf '%s\n' '-A XNS_PORTS -j DROP'
}

firewall_iptables_p2p_rule_lines() {
    local port_specs=$1 spec dport
    local -a spec_list=()

    port_specs=$(normalize_port_specs "$port_specs") || return 1
    port_specs=${port_specs//,/ }
    [[ -n ${port_specs//[[:space:]]/} ]] || return 1
    read -r -a spec_list <<<"$port_specs"
    for spec in "${spec_list[@]}"; do
        parse_port_spec "$spec" || return 1
        dport=$PORT_SPEC_START
        [[ $PORT_SPEC_START != "$PORT_SPEC_END" ]] \
            && dport="${PORT_SPEC_START}:${PORT_SPEC_END}"
        printf -- '-A XNS_P2P -p %s --dport %s -j DROP\n' \
            "$PORT_SPEC_PROTOCOL" "$dport"
    done
}

firewall_iptables_helper_text() {
    local mode=${1:-} port_specs=${2:-} p2p_specs=${3:-}
    local has_input=0 has_p2p=0 action="" spec dport cmd
    local -a spec_list=()

    if [[ -n $mode ]]; then
        case "$mode" in
            whitelist) action="ACCEPT" ;;
            blacklist) action="DROP" ;;
            *) return 1 ;;
        esac
        port_specs=${port_specs//,/ }
        [[ -n ${port_specs//[[:space:]]/} ]] || return 1
        has_input=1
    fi
    if [[ -n $p2p_specs ]]; then
        p2p_specs=$(normalize_port_specs "$p2p_specs") || return 1
        p2p_specs=${p2p_specs//,/ }
        [[ -n ${p2p_specs//[[:space:]]/} ]] || return 1
        has_p2p=1
    fi
    ((has_input || has_p2p)) || return 1

    cat <<'EOF'
#!/usr/bin/env bash
set -euo pipefail

apply_family() {
    local cmd=$1

    while "$cmd" -w -C INPUT -j XNS_PORTS >/dev/null 2>&1; do
        "$cmd" -w -D INPUT -j XNS_PORTS
    done
    "$cmd" -w -F XNS_PORTS >/dev/null 2>&1 || true
    "$cmd" -w -X XNS_PORTS >/dev/null 2>&1 || true

    while "$cmd" -w -C OUTPUT -j XNS_P2P >/dev/null 2>&1; do
        "$cmd" -w -D OUTPUT -j XNS_P2P
    done
    while "$cmd" -w -C FORWARD -j XNS_P2P >/dev/null 2>&1; do
        "$cmd" -w -D FORWARD -j XNS_P2P
    done
    "$cmd" -w -F XNS_P2P >/dev/null 2>&1 || true
    "$cmd" -w -X XNS_P2P >/dev/null 2>&1 || true
EOF
    if ((has_input == 1)); then
        cat <<'EOF'

    "$cmd" -w -N XNS_PORTS
    "$cmd" -w -I INPUT 1 -j XNS_PORTS
EOF
        if [[ $mode == "whitelist" ]]; then
            cat <<'EOF'
    "$cmd" -w -A XNS_PORTS -i lo -j ACCEPT
    "$cmd" -w -A XNS_PORTS -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT
EOF
        fi
        read -r -a spec_list <<<"$port_specs"
        for spec in "${spec_list[@]}"; do
            parse_port_spec "$spec" || return 1
            dport=$PORT_SPEC_START
            [[ $PORT_SPEC_START != "$PORT_SPEC_END" ]] \
                && dport="${PORT_SPEC_START}:${PORT_SPEC_END}"
            printf '    "$cmd" -w -A XNS_PORTS -p %s --dport %s -j %s\n' \
                "$PORT_SPEC_PROTOCOL" "$dport" "$action"
        done
        if [[ $mode == "whitelist" ]]; then
            printf '%s\n' '    "$cmd" -w -A XNS_PORTS -j DROP'
        fi
    fi
    if ((has_p2p == 1)); then
        cat <<'EOF'

    "$cmd" -w -N XNS_P2P
    "$cmd" -w -I OUTPUT 1 -j XNS_P2P
    "$cmd" -w -I FORWARD 1 -j XNS_P2P
    "$cmd" -w -A XNS_P2P -o lo -j RETURN
EOF
        read -r -a spec_list <<<"$p2p_specs"
        for spec in "${spec_list[@]}"; do
            parse_port_spec "$spec" || return 1
            dport=$PORT_SPEC_START
            [[ $PORT_SPEC_START != "$PORT_SPEC_END" ]] \
                && dport="${PORT_SPEC_START}:${PORT_SPEC_END}"
            printf '    "$cmd" -w -A XNS_P2P -p %s --dport %s -j DROP\n' \
                "$PORT_SPEC_PROTOCOL" "$dport"
        done
    fi
    cat <<'EOF'
}

apply_family iptables
if command -v ip6tables >/dev/null 2>&1 \
    && ip6tables -w -S >/dev/null 2>&1; then
    apply_family ip6tables
fi
EOF
}

firewall_rules_text() {
    local mode=${1:-} port_specs=${2:-} p2p_specs=${3:-}
    local input_action="" has_input=0 has_p2p=0 chain spec
    local -a spec_list=()

    if [[ -n $mode ]]; then
        case "$mode" in
            whitelist) input_action="accept" ;;
            blacklist) input_action="drop" ;;
            *) return 1 ;;
        esac
        port_specs=${port_specs//,/ }
        [[ -n ${port_specs//[[:space:]]/} ]] || return 1
        has_input=1
    fi
    if [[ -n $p2p_specs ]]; then
        p2p_specs=$(normalize_port_specs "$p2p_specs") || return 1
        p2p_specs=${p2p_specs//,/ }
        [[ -n ${p2p_specs//[[:space:]]/} ]] || return 1
        has_p2p=1
    fi
    ((has_input || has_p2p)) || return 1

    cat <<EOF
# Generated by ${SCRIPT_NAME} ${SCRIPT_VERSION}; do not edit manually.
table inet ${FIREWALL_TABLE} {
EOF
    if ((has_input == 1)); then
        cat <<'EOF'
    chain input {
        type filter hook input priority -250; policy accept;
EOF
        if [[ $mode == "whitelist" ]]; then
            cat <<'EOF'
        iifname "lo" accept
        ct state established,related accept
        ct state invalid drop
EOF
        fi
        read -r -a spec_list <<<"$port_specs"
        for spec in "${spec_list[@]}"; do
            parse_port_spec "$spec" || return 1
            printf '        %s dport %s %s\n' \
                "$PORT_SPEC_PROTOCOL" "$PORT_SPEC_RANGE" "$input_action"
        done
        if [[ $mode == "whitelist" ]]; then
            printf '%s\n' '        counter drop'
        fi
        printf '%s\n' '    }'
    fi
    if ((has_p2p == 1)); then
        read -r -a spec_list <<<"$p2p_specs"
        for chain in output forward; do
            printf '    chain %s {\n' "$chain"
            printf '        type filter hook %s priority -250; policy accept;\n' "$chain"
            [[ $chain == "output" ]] \
                && printf '%s\n' '        oifname "lo" accept'
            for spec in "${spec_list[@]}"; do
                parse_port_spec "$spec" || return 1
                printf '        %s dport %s counter drop\n' \
                    "$PORT_SPEC_PROTOCOL" "$PORT_SPEC_RANGE"
            done
            printf '%s\n' '    }'
        done
    fi
    printf '%s\n' '}'
}

install_nft_firewall_service() {
    local nft_bin=$1 tmp

    tmp=$(mktemp "${FIREWALL_SERVICE_FILE}.tmp.XXXXXX") || return 1
    if ! cat >"$tmp" <<EOF
[Unit]
Description=XNS persistent firewall policy
Documentation=man:nft(8)
DefaultDependencies=no
After=local-fs.target
Before=network-pre.target ufw.service firewalld.service
Wants=network-pre.target
ConditionPathExists=${FIREWALL_RULES_FILE}

[Service]
Type=oneshot
ExecStartPre=-${nft_bin} delete table inet ${FIREWALL_TABLE}
ExecStart=${nft_bin} -f ${FIREWALL_RULES_FILE}
RemainAfterExit=yes

[Install]
WantedBy=multi-user.target
EOF
    then
        rm -f "$tmp"
        return 1
    fi
    if ! chmod 0644 "$tmp" || ! mv -f "$tmp" "$FIREWALL_SERVICE_FILE"; then
        rm -f "$tmp"
        return 1
    fi
    systemctl daemon-reload || return 1
    systemctl enable "$FIREWALL_SERVICE" >/dev/null 2>&1 || return 1
    systemctl restart "$FIREWALL_SERVICE" || return 1
    systemctl is-active --quiet "$FIREWALL_SERVICE"
}

install_iptables_firewall_service() {
    local tmp

    tmp=$(mktemp "${FIREWALL_SERVICE_FILE}.tmp.XXXXXX") || return 1
    if ! cat >"$tmp" <<EOF
[Unit]
Description=XNS persistent firewall policy
Documentation=man:iptables(8)
DefaultDependencies=no
After=local-fs.target
Before=network-pre.target ufw.service firewalld.service
Wants=network-pre.target
ConditionPathExists=${FIREWALL_IPTABLES_HELPER}

[Service]
Type=oneshot
ExecStart=/bin/bash ${FIREWALL_IPTABLES_HELPER}
RemainAfterExit=yes

[Install]
WantedBy=multi-user.target
EOF
    then
        rm -f "$tmp"
        return 1
    fi
    if ! chmod 0644 "$tmp" || ! mv -f "$tmp" "$FIREWALL_SERVICE_FILE"; then
        rm -f "$tmp"
        return 1
    fi
    systemctl daemon-reload || return 1
    systemctl enable "$FIREWALL_SERVICE" >/dev/null 2>&1 || return 1
    systemctl restart "$FIREWALL_SERVICE" || return 1
    systemctl is-active --quiet "$FIREWALL_SERVICE"
}

remove_firewall_service() {
    systemctl disable --now "$FIREWALL_SERVICE" >/dev/null 2>&1 || true
    rm -f "$FIREWALL_SERVICE_FILE"
    systemctl daemon-reload >/dev/null 2>&1 || true
}

firewall_insert_ufw_block() {
    local source=$1 block=$2 destination=$3
    local stage

    awk -v begin="$UFW_BLOCK_BEGIN" -v end="$UFW_BLOCK_END" -v blockfile="$block" '
        BEGIN { skip = 0; inserted = 0 }
        $0 == begin { skip = 1; next }
        $0 == end { skip = 0; next }
        skip { next }
        $0 == "COMMIT" && !inserted {
            while ((getline line < blockfile) > 0) {
                print line
            }
            close(blockfile)
            inserted = 1
        }
        { print }
        END { if (!inserted) exit 2 }
    ' "$source" >"${destination}.stage" || {
        rm -f "${destination}.stage"
        return 1
    }
    stage="${destination}.stage"
    awk -v begin="$UFW_CHAIN_BEGIN" -v end="$UFW_CHAIN_END" -v chain="$UFW_CHAIN_NAME" '
        BEGIN { skip = 0; inserted = 0 }
        $0 == begin { skip = 1; next }
        $0 == end { skip = 0; next }
        skip { next }
        $0 == (":" chain " - [0:0]") { next }
        $0 == ":XNS_PORTS - [0:0]" { next }
        $0 == "# End required lines" && !inserted {
            print
            print begin
            print ":" chain " - [0:0]"
            print end
            inserted = 1
            next
        }
        { print }
        END { if (!inserted) exit 2 }
    ' "$stage" >"$destination"
    local result=$?
    rm -f "$stage"
    return "$result"
}

firewall_remove_ufw_block() {
    local source=$1 destination=$2

    awk -v policy_begin="$UFW_BLOCK_BEGIN" -v policy_end="$UFW_BLOCK_END" \
        -v chain_begin="$UFW_CHAIN_BEGIN" -v chain_end="$UFW_CHAIN_END" \
        -v chain="$UFW_CHAIN_NAME" '
        $0 == policy_begin { skip_policy = 1; next }
        $0 == policy_end { skip_policy = 0; next }
        $0 == chain_begin { skip_chain = 1; next }
        $0 == chain_end { skip_chain = 0; next }
        skip_policy || skip_chain { next }
        $0 == (":" chain " - [0:0]") { next }
        $0 == ":XNS_PORTS - [0:0]" { next }
        { print }
    ' "$source" >"$destination"
}

firewall_insert_ufw_relay_block() {
    local source=$1 block=$2 destination=$3

    awk -v begin="$UFW_RELAY_BEGIN" -v end="$UFW_RELAY_END" -v blockfile="$block" '
        BEGIN { skip = 0; inserted = 0 }
        $0 == begin { skip = 1; next }
        $0 == end { skip = 0; next }
        skip { next }
        $0 == "# End required lines" && !inserted {
            print
            while ((getline line < blockfile) > 0) {
                print line
            }
            close(blockfile)
            inserted = 1
            next
        }
        { print }
        END { if (!inserted) exit 2 }
    ' "$source" >"$destination"
}

firewall_remove_ufw_relay_block() {
    local source=$1 destination=$2

    awk -v begin="$UFW_RELAY_BEGIN" -v end="$UFW_RELAY_END" '
        $0 == begin { skip = 1; next }
        $0 == end { skip = 0; next }
        skip { next }
        { print }
    ' "$source" >"$destination"
}

firewall_insert_ufw_p2p_block() {
    local source=$1 block=$2 destination=$3

    awk -v begin="$UFW_P2P_BEGIN" -v end="$UFW_P2P_END" -v blockfile="$block" '
        BEGIN { skip = 0; inserted = 0 }
        $0 == begin { skip = 1; next }
        $0 == end { skip = 0; next }
        skip { next }
        $0 == "COMMIT" && !inserted {
            while ((getline line < blockfile) > 0) {
                print line
            }
            close(blockfile)
            inserted = 1
        }
        { print }
        END { if (!inserted) exit 2 }
    ' "$source" >"$destination"
}

firewall_remove_ufw_p2p_block() {
    local source=$1 destination=$2

    awk -v begin="$UFW_P2P_BEGIN" -v end="$UFW_P2P_END" '
        $0 == begin { skip = 1; next }
        $0 == end { skip = 0; next }
        skip { next }
        { print }
    ' "$source" >"$destination"
}

firewall_reload_ufw() {
    if firewall_ufw_enabled; then
        ufw reload
    else
        ufw --force enable
    fi
    firewall_ufw_enabled
}

firewall_delete_ufw_runtime_chain() {
    local cmd

    for cmd in iptables ip6tables; do
        command -v "$cmd" >/dev/null 2>&1 || continue
        while "$cmd" -w -C ufw-before-input -j "$UFW_CHAIN_NAME" >/dev/null 2>&1; do
            "$cmd" -w -D ufw-before-input -j "$UFW_CHAIN_NAME" || return 1
        done
        "$cmd" -w -F "$UFW_CHAIN_NAME" >/dev/null 2>&1 || true
        "$cmd" -w -X "$UFW_CHAIN_NAME" >/dev/null 2>&1 || true
        if "$cmd" -w -S "$UFW_CHAIN_NAME" >/dev/null 2>&1; then
            return 1
        fi
    done
    return 0
}

firewall_delete_ufw_p2p_runtime_chain() {
    local cmd jump_out jump_forward

    for cmd in iptables ip6tables; do
        command -v "$cmd" >/dev/null 2>&1 || continue
        if [[ $cmd == "ip6tables" ]]; then
            jump_out="ufw6-before-output"
            jump_forward="ufw6-before-forward"
        else
            jump_out="ufw-before-output"
            jump_forward="ufw-before-forward"
        fi
        while "$cmd" -w -C "$jump_out" -j "$P2P_CHAIN_NAME" >/dev/null 2>&1; do
            "$cmd" -w -D "$jump_out" -j "$P2P_CHAIN_NAME" || return 1
        done
        while "$cmd" -w -C "$jump_forward" -j "$P2P_CHAIN_NAME" >/dev/null 2>&1; do
            "$cmd" -w -D "$jump_forward" -j "$P2P_CHAIN_NAME" || return 1
        done
        "$cmd" -w -F "$P2P_CHAIN_NAME" >/dev/null 2>&1 || true
        "$cmd" -w -X "$P2P_CHAIN_NAME" >/dev/null 2>&1 || true
        if "$cmd" -w -S "$P2P_CHAIN_NAME" >/dev/null 2>&1; then
            return 1
        fi
    done
    return 0
}

firewall_apply_ufw_rules() {
    local mode=$1 port_specs=$2 block4 block6 candidate4 candidate6 backup4 backup6
    local restore4 restore6

    command -v ufw >/dev/null 2>&1 || return 1
    command -v iptables-restore >/dev/null 2>&1 || return 1
    [[ -f $UFW_BEFORE_FILE ]] || return 1
    mkdir -p "$FIREWALL_ROOT" || return 1
    chmod 0700 "$FIREWALL_ROOT" || return 1
    block4=$(mktemp "${FIREWALL_ROOT}/.ufw-before.XXXXXX") || return 1
    block6=$(mktemp "${FIREWALL_ROOT}/.ufw-before6.XXXXXX") || {
        rm -f "$block4"
        return 1
    }
    candidate4=$(mktemp "${UFW_BEFORE_FILE}.xns.XXXXXX") || {
        rm -f "$block4" "$block6"
        return 1
    }
    candidate6=""
    if [[ -f $UFW_BEFORE6_FILE ]]; then
        candidate6=$(mktemp "${UFW_BEFORE6_FILE}.xns.XXXXXX") || {
            rm -f "$block4" "$block6" "$candidate4"
            return 1
        }
    fi
    if ! chmod --reference="$UFW_BEFORE_FILE" "$candidate4" 2>/dev/null; then
        chmod 0640 "$candidate4" || {
            rm -f "$block4" "$block6" "$candidate4" "$candidate6"
            return 1
        }
    fi
    if [[ -n $candidate6 ]] \
        && ! chmod --reference="$UFW_BEFORE6_FILE" "$candidate6" 2>/dev/null; then
        chmod 0640 "$candidate6" || {
            rm -f "$block4" "$block6" "$candidate4" "$candidate6"
            return 1
        }
    fi
    if ! firewall_ufw_block_text "$mode" "$port_specs" ufw-before-input >"$block4" \
        || ! firewall_insert_ufw_block "$UFW_BEFORE_FILE" "$block4" "$candidate4"; then
        rm -f "$block4" "$block6" "$candidate4" "$candidate6"
        return 1
    fi
    if [[ -n $candidate6 ]]; then
        if ! firewall_ufw_block_text "$mode" "$port_specs" ufw6-before-input >"$block6" \
            || ! firewall_insert_ufw_block "$UFW_BEFORE6_FILE" "$block6" "$candidate6"; then
            rm -f "$block4" "$block6" "$candidate4" "$candidate6"
            return 1
        fi
    fi
    restore4=$(command -v iptables-restore)
    if "$restore4" --help 2>&1 | grep -q -- '--test' \
        && ! "$restore4" --test <"$candidate4"; then
        rm -f "$block4" "$block6" "$candidate4" "$candidate6"
        return 1
    fi
    restore6=$(command -v ip6tables-restore 2>/dev/null || true)
    if [[ -n $candidate6 && -n $restore6 ]] \
        && command -v ip6tables >/dev/null 2>&1 \
        && ip6tables -w -S >/dev/null 2>&1 \
        && "$restore6" --help 2>&1 | grep -q -- '--test' \
        && ! "$restore6" --test <"$candidate6"; then
        rm -f "$block4" "$block6" "$candidate4" "$candidate6"
        return 1
    fi
    backup4="${FIREWALL_ROOT}/ufw-before.rules.backup"
    backup6="${FIREWALL_ROOT}/ufw-before6.rules.backup"
    cp -p "$UFW_BEFORE_FILE" "$backup4" || {
        rm -f "$block4" "$block6" "$candidate4" "$candidate6"
        return 1
    }
    if [[ -n $candidate6 ]]; then
        cp -p "$UFW_BEFORE6_FILE" "$backup6" || {
            rm -f "$block4" "$block6" "$candidate4" "$candidate6" "$backup4"
            return 1
        }
    fi
    if ! mv -f "$candidate4" "$UFW_BEFORE_FILE" \
        || { [[ -n $candidate6 ]] && ! mv -f "$candidate6" "$UFW_BEFORE6_FILE"; }; then
        cp -p "$backup4" "$UFW_BEFORE_FILE" >/dev/null 2>&1 || true
        [[ -f $backup6 ]] && cp -p "$backup6" "$UFW_BEFORE6_FILE" >/dev/null 2>&1 || true
        rm -f "$block4" "$block6" "$candidate4" "$candidate6"
        return 1
    fi
    rm -f "$block4" "$block6"
    if ! firewall_reload_ufw || ! firewall_ufw_active; then
        cp -p "$backup4" "$UFW_BEFORE_FILE" >/dev/null 2>&1 || true
        [[ -f $backup6 ]] && cp -p "$backup6" "$UFW_BEFORE6_FILE" >/dev/null 2>&1 || true
        firewall_reload_ufw >/dev/null 2>&1 || true
        return 1
    fi
}

firewall_ufw_relay_active() {
    local source=${1:-${XNS_RELAY_FIREWALL_TRANSIT_IP:-}}
    local port=${2:-${XNS_RELAY_FIREWALL_PORT:-}}
    local rules

    firewall_ufw_enabled || return 1
    command -v iptables >/dev/null 2>&1 || return 1
    iptables -w -C ufw-before-input -j "$UFW_RELAY_CHAIN_NAME" >/dev/null 2>&1 || return 1
    rules=$(iptables -w -S "$UFW_RELAY_CHAIN_NAME" 2>/dev/null) || return 1
    if [[ -n $source && -n $port ]]; then
        grep -F -- "-s ${source}" <<<"$rules" | grep -Fq -- "--dport ${port}" || return 1
        grep -F -- "--dport ${port}" <<<"$rules" | grep -Fq -- '-j DROP' || return 1
    else
        grep -q -- '--dport' <<<"$rules"
    fi
}

firewall_apply_ufw_relay_rules() {
    local transit_ip=$1 port=$2 protocols=$3 ssh_specs=$4
    local block4 block6 candidate4 candidate6 backup4 backup6 restore4 restore6

    command -v ufw >/dev/null 2>&1 || return 1
    command -v iptables-restore >/dev/null 2>&1 || return 1
    [[ -f $UFW_BEFORE_FILE ]] || return 1
    mkdir -p "$FIREWALL_ROOT" || return 1
    chmod 0700 "$FIREWALL_ROOT" || return 1
    block4=$(mktemp "${FIREWALL_ROOT}/.ufw-relay-before.XXXXXX") || return 1
    block6=$(mktemp "${FIREWALL_ROOT}/.ufw-relay-before6.XXXXXX") || {
        rm -f "$block4"
        return 1
    }
    candidate4=$(mktemp "${UFW_BEFORE_FILE}.xns-relay.XXXXXX") || {
        rm -f "$block4" "$block6"
        return 1
    }
    candidate6=""
    if [[ -f $UFW_BEFORE6_FILE ]]; then
        candidate6=$(mktemp "${UFW_BEFORE6_FILE}.xns-relay.XXXXXX") || {
            rm -f "$block4" "$block6" "$candidate4"
            return 1
        }
    fi
    if ! chmod --reference="$UFW_BEFORE_FILE" "$candidate4" 2>/dev/null; then
        chmod 0640 "$candidate4" || {
            rm -f "$block4" "$block6" "$candidate4" "$candidate6"
            return 1
        }
    fi
    if [[ -n $candidate6 ]] \
        && ! chmod --reference="$UFW_BEFORE6_FILE" "$candidate6" 2>/dev/null; then
        chmod 0640 "$candidate6" || {
            rm -f "$block4" "$block6" "$candidate4" "$candidate6"
            return 1
        }
    fi
    if ! firewall_ufw_relay_text "$transit_ip" "$port" "$protocols" "$ssh_specs" ufw-before-input 1 >"$block4" \
        || ! firewall_insert_ufw_relay_block "$UFW_BEFORE_FILE" "$block4" "$candidate4"; then
        rm -f "$block4" "$block6" "$candidate4" "$candidate6"
        return 1
    fi
    if [[ -n $candidate6 ]]; then
        if ! firewall_ufw_relay_text "$transit_ip" "$port" "$protocols" "$ssh_specs" ufw6-before-input 0 >"$block6" \
            || ! firewall_insert_ufw_relay_block "$UFW_BEFORE6_FILE" "$block6" "$candidate6"; then
            rm -f "$block4" "$block6" "$candidate4" "$candidate6"
            return 1
        fi
    fi
    restore4=$(command -v iptables-restore)
    if "$restore4" --help 2>&1 | grep -q -- '--test' \
        && ! "$restore4" --test <"$candidate4"; then
        rm -f "$block4" "$block6" "$candidate4" "$candidate6"
        return 1
    fi
    restore6=$(command -v ip6tables-restore 2>/dev/null || true)
    if [[ -n $candidate6 && -n $restore6 ]] \
        && command -v ip6tables >/dev/null 2>&1 \
        && ip6tables -w -S >/dev/null 2>&1 \
        && "$restore6" --help 2>&1 | grep -q -- '--test' \
        && ! "$restore6" --test <"$candidate6"; then
        rm -f "$block4" "$block6" "$candidate4" "$candidate6"
        return 1
    fi
    backup4="${FIREWALL_ROOT}/ufw-relay-before.rules.backup"
    backup6="${FIREWALL_ROOT}/ufw-relay-before6.rules.backup"
    cp -p "$UFW_BEFORE_FILE" "$backup4" || {
        rm -f "$block4" "$block6" "$candidate4" "$candidate6"
        return 1
    }
    if [[ -n $candidate6 ]]; then
        cp -p "$UFW_BEFORE6_FILE" "$backup6" || {
            rm -f "$block4" "$block6" "$candidate4" "$candidate6" "$backup4"
            return 1
        }
    fi
    if ! mv -f "$candidate4" "$UFW_BEFORE_FILE" \
        || { [[ -n $candidate6 ]] && ! mv -f "$candidate6" "$UFW_BEFORE6_FILE"; }; then
        cp -p "$backup4" "$UFW_BEFORE_FILE" >/dev/null 2>&1 || true
        [[ -f $backup6 ]] && cp -p "$backup6" "$UFW_BEFORE6_FILE" >/dev/null 2>&1 || true
        rm -f "$block4" "$block6" "$candidate4" "$candidate6"
        return 1
    fi
    rm -f "$block4" "$block6"
    if ! firewall_reload_ufw || ! firewall_ufw_relay_active "$transit_ip" "$port"; then
        cp -p "$backup4" "$UFW_BEFORE_FILE" >/dev/null 2>&1 || true
        [[ -f $backup6 ]] && cp -p "$backup6" "$UFW_BEFORE6_FILE" >/dev/null 2>&1 || true
        firewall_reload_ufw >/dev/null 2>&1 || true
        return 1
    fi
}

firewall_remove_ufw_relay_rules() {
    local changed=0 source candidate cmd

    for source in "$UFW_BEFORE_FILE" "$UFW_BEFORE6_FILE"; do
        [[ -f $source ]] || continue
        grep -qF "$UFW_RELAY_BEGIN" "$source" || continue
        candidate=$(mktemp "${source}.xns-relay.XXXXXX") || return 1
        if ! chmod --reference="$source" "$candidate" 2>/dev/null; then
            chmod 0640 "$candidate" || {
                rm -f "$candidate"
                return 1
            }
        fi
        if ! firewall_remove_ufw_relay_block "$source" "$candidate"; then
            rm -f "$candidate"
            return 1
        fi
        mv -f "$candidate" "$source" || {
            rm -f "$candidate"
            return 1
        }
        changed=1
    done
    if ((changed == 1)) && firewall_ufw_enabled; then
        firewall_reload_ufw || return 1
    fi
    for cmd in iptables ip6tables; do
        command -v "$cmd" >/dev/null 2>&1 || continue
        while "$cmd" -w -C ufw-before-input -j "$UFW_RELAY_CHAIN_NAME" >/dev/null 2>&1; do
            "$cmd" -w -D ufw-before-input -j "$UFW_RELAY_CHAIN_NAME" || break
        done
        "$cmd" -w -F "$UFW_RELAY_CHAIN_NAME" >/dev/null 2>&1 || true
        "$cmd" -w -X "$UFW_RELAY_CHAIN_NAME" >/dev/null 2>&1 || true
    done
}

firewall_remove_legacy_ufw_relay_rules() {
    local transit_ip=${1:-} port=${2:-} ssh_specs=${3:-} spec dport
    local -a spec_list=()

    [[ -n $transit_ip && -n $port ]] || return 0
    command -v ufw >/dev/null 2>&1 || return 0
    ufw delete allow proto tcp from "$transit_ip" to any port "$port" \
        >/dev/null 2>&1 || true
    ufw delete allow from "$transit_ip" to any port "$port" proto tcp \
        >/dev/null 2>&1 || true
    ufw delete allow proto udp from "$transit_ip" to any port "$port" \
        >/dev/null 2>&1 || true
    ufw delete allow from "$transit_ip" to any port "$port" proto udp \
        >/dev/null 2>&1 || true
    if [[ -n $ssh_specs ]]; then
        ssh_specs=${ssh_specs//,/ }
        read -r -a spec_list <<<"$ssh_specs"
        for spec in "${spec_list[@]}"; do
            parse_port_spec "$spec" || continue
            dport=$PORT_SPEC_START
            [[ $PORT_SPEC_START != "$PORT_SPEC_END" ]] \
                && dport="${PORT_SPEC_START}:${PORT_SPEC_END}"
            ufw delete allow "${dport}/${PORT_SPEC_PROTOCOL}" >/dev/null 2>&1 || true
        done
    fi
}

firewall_preserve_ufw_ssh_rules() {
    local ssh_specs=${1:-} spec dport
    local -a spec_list=()

    [[ -n $ssh_specs ]] || return 0
    command -v ufw >/dev/null 2>&1 || return 0
    ssh_specs=${ssh_specs//,/ }
    read -r -a spec_list <<<"$ssh_specs"
    for spec in "${spec_list[@]}"; do
        parse_port_spec "$spec" || continue
        dport=$PORT_SPEC_START
        [[ $PORT_SPEC_START != "$PORT_SPEC_END" ]] \
            && dport="${PORT_SPEC_START}:${PORT_SPEC_END}"
        ufw allow "${dport}/${PORT_SPEC_PROTOCOL}" >/dev/null || return 1
    done
}

firewall_apply_ufw_p2p_rules() {
    local port_specs=$1 block4 block6 candidate4 candidate6 backup4 backup6
    local restore4 restore6

    command -v ufw >/dev/null 2>&1 || return 1
    command -v iptables >/dev/null 2>&1 || return 1
    command -v iptables-restore >/dev/null 2>&1 || return 1
    ufw status 2>/dev/null | grep -q '^Status: active' || return 1
    [[ -f $UFW_BEFORE_FILE ]] || return 1
    mkdir -p "$FIREWALL_ROOT" || return 1
    chmod 0700 "$FIREWALL_ROOT" || return 1
    block4=$(mktemp "${FIREWALL_ROOT}/.ufw-p2p-before.XXXXXX") || return 1
    block6=$(mktemp "${FIREWALL_ROOT}/.ufw-p2p-before6.XXXXXX") || {
        rm -f "$block4"
        return 1
    }
    candidate4=$(mktemp "${UFW_BEFORE_FILE}.xns-p2p.XXXXXX") || {
        rm -f "$block4" "$block6"
        return 1
    }
    candidate6=""
    if [[ -f $UFW_BEFORE6_FILE ]]; then
        candidate6=$(mktemp "${UFW_BEFORE6_FILE}.xns-p2p.XXXXXX") || {
            rm -f "$block4" "$block6" "$candidate4"
            return 1
        }
    fi
    if ! firewall_ufw_p2p_text "$port_specs" ufw-before-output ufw-before-forward \
        >"$block4" \
        || ! firewall_insert_ufw_p2p_block "$UFW_BEFORE_FILE" "$block4" "$candidate4"; then
        rm -f "$block4" "$block6" "$candidate4" "$candidate6"
        return 1
    fi
    if [[ -n $candidate6 ]]; then
        if ! firewall_ufw_p2p_text \
            "$port_specs" ufw6-before-output ufw6-before-forward >"$block6" \
            || ! firewall_insert_ufw_p2p_block "$UFW_BEFORE6_FILE" "$block6" "$candidate6"; then
            rm -f "$block4" "$block6" "$candidate4" "$candidate6"
            return 1
        fi
    fi
    if ! chmod --reference="$UFW_BEFORE_FILE" "$candidate4" 2>/dev/null; then
        chmod 0640 "$candidate4" || {
            rm -f "$block4" "$block6" "$candidate4" "$candidate6"
            return 1
        }
    fi
    if [[ -n $candidate6 ]] \
        && ! chmod --reference="$UFW_BEFORE6_FILE" "$candidate6" 2>/dev/null; then
        chmod 0640 "$candidate6" || {
            rm -f "$block4" "$block6" "$candidate4" "$candidate6"
            return 1
        }
    fi
    restore4=$(command -v iptables-restore)
    if "$restore4" --help 2>&1 | grep -q -- '--test' \
        && ! "$restore4" --test <"$candidate4"; then
        rm -f "$block4" "$block6" "$candidate4" "$candidate6"
        return 1
    fi
    restore6=$(command -v ip6tables-restore 2>/dev/null || true)
    if [[ -n $candidate6 && -n $restore6 ]] \
        && command -v ip6tables >/dev/null 2>&1 \
        && ip6tables -w -S >/dev/null 2>&1 \
        && "$restore6" --help 2>&1 | grep -q -- '--test' \
        && ! "$restore6" --test <"$candidate6"; then
        rm -f "$block4" "$block6" "$candidate4" "$candidate6"
        return 1
    fi
    backup4="${FIREWALL_ROOT}/ufw-p2p-before.rules.backup"
    backup6="${FIREWALL_ROOT}/ufw-p2p-before6.rules.backup"
    cp -p "$UFW_BEFORE_FILE" "$backup4" || {
        rm -f "$block4" "$block6" "$candidate4" "$candidate6"
        return 1
    }
    if [[ -n $candidate6 ]]; then
        cp -p "$UFW_BEFORE6_FILE" "$backup6" || {
            rm -f "$block4" "$block6" "$candidate4" "$candidate6" "$backup4"
            return 1
        }
    fi
    if ! mv -f "$candidate4" "$UFW_BEFORE_FILE" \
        || { [[ -n $candidate6 ]] && ! mv -f "$candidate6" "$UFW_BEFORE6_FILE"; }; then
        cp -p "$backup4" "$UFW_BEFORE_FILE" >/dev/null 2>&1 || true
        [[ -f $backup6 ]] && cp -p "$backup6" "$UFW_BEFORE6_FILE" >/dev/null 2>&1 || true
        rm -f "$block4" "$block6" "$candidate4" "$candidate6"
        return 1
    fi
    rm -f "$block4" "$block6"
    if ! firewall_reload_ufw || ! firewall_ufw_p2p_active; then
        cp -p "$backup4" "$UFW_BEFORE_FILE" >/dev/null 2>&1 || true
        [[ -f $backup6 ]] && cp -p "$backup6" "$UFW_BEFORE6_FILE" >/dev/null 2>&1 || true
        firewall_reload_ufw >/dev/null 2>&1 || true
        return 1
    fi
}

firewall_remove_ufw_rules() {
    local changed=0 source candidate

    for source in "$UFW_BEFORE_FILE" "$UFW_BEFORE6_FILE"; do
        [[ -f $source ]] || continue
        grep -qF "$UFW_BLOCK_BEGIN" "$source" \
            || grep -qF "$UFW_CHAIN_BEGIN" "$source" \
            || continue
        candidate=$(mktemp "${source}.xns.XXXXXX") || return 1
        if ! chmod --reference="$source" "$candidate" 2>/dev/null; then
            chmod 0640 "$candidate" || {
                rm -f "$candidate"
                return 1
            }
        fi
        if ! firewall_remove_ufw_block "$source" "$candidate"; then
            rm -f "$candidate"
            return 1
        fi
        mv -f "$candidate" "$source" || {
            rm -f "$candidate"
            return 1
        }
        changed=1
    done
    if ((changed == 1)) && firewall_ufw_enabled; then
        firewall_reload_ufw || return 1
    fi
    firewall_delete_ufw_runtime_chain
}

firewall_remove_ufw_p2p_rules() {
    local changed=0 source candidate restore4 restore6

    for source in "$UFW_BEFORE_FILE" "$UFW_BEFORE6_FILE"; do
        [[ -f $source ]] || continue
        grep -qF "$UFW_P2P_BEGIN" "$source" || continue
        candidate=$(mktemp "${source}.xns-p2p.XXXXXX") || return 1
        if ! chmod --reference="$source" "$candidate" 2>/dev/null; then
            chmod 0640 "$candidate" || {
                rm -f "$candidate"
                return 1
            }
        fi
        if ! firewall_remove_ufw_p2p_block "$source" "$candidate"; then
            rm -f "$candidate"
            return 1
        fi
        if [[ $source == "$UFW_BEFORE_FILE" ]]; then
            restore4=$(command -v iptables-restore 2>/dev/null || true)
            if [[ -n $restore4 ]] \
                && "$restore4" --help 2>&1 | grep -q -- '--test' \
                && ! "$restore4" --test <"$candidate"; then
                rm -f "$candidate"
                return 1
            fi
        else
            restore6=$(command -v ip6tables-restore 2>/dev/null || true)
            if [[ -n $restore6 ]] \
                && "$restore6" --help 2>&1 | grep -q -- '--test' \
                && ! "$restore6" --test <"$candidate"; then
                rm -f "$candidate"
                return 1
            fi
        fi
        mv -f "$candidate" "$source" || {
            rm -f "$candidate"
            return 1
        }
        changed=1
    done
    if ((changed == 1)) && firewall_ufw_enabled; then
        firewall_reload_ufw || return 1
    fi
    firewall_delete_ufw_p2p_runtime_chain
}

firewall_remove_firewalld_managed_rules() {
    local reload=${1:-1} zone rule removed=0

    command -v firewall-cmd >/dev/null 2>&1 || return 1
    zone=$(firewall-cmd --get-default-zone 2>/dev/null) || return 1
    while IFS= read -r rule; do
        case "$rule" in
            *priority=\"${FIREWALL_FIREWALLD_ALLOW_PRIORITY}\"*|\
            *priority=\"${FIREWALL_FIREWALLD_DROP_PRIORITY}\"*|\
            *priority=\"-199\"*|*priority=\"-198\"*)
                ;;
            *) continue ;;
        esac
        firewall-cmd --permanent --zone="$zone" --remove-rich-rule="$rule" \
            >/dev/null 2>&1 || return 1
        removed=1
    done < <(firewall-cmd --permanent --zone="$zone" --list-rich-rules 2>/dev/null)
    if ((removed == 1 && reload == 1)); then
        firewall-cmd --reload >/dev/null || return 1
    fi
}

firewall_apply_firewalld_rules() {
    local mode=$1 port_specs=$2 zone rule
    local -a rules=() old_rules=()

    command -v firewall-cmd >/dev/null 2>&1 || return 1
    if ! firewall_firewalld_priority_supported; then
        log_error "当前 firewalld 版本不支持 rich rule priority，请升级到 0.9 或使用 --backend nftables/iptables。"
        return 1
    fi
    zone=$(firewall-cmd --get-default-zone 2>/dev/null) || return 1
    mapfile -t old_rules < <(
        firewall-cmd --permanent --zone="$zone" --list-rich-rules 2>/dev/null \
            | awk '/priority="-(31999|31998|199|198)"/'
    )
    if ! firewall_remove_firewalld_managed_rules 0; then
        for old_rule in "${old_rules[@]}"; do
            firewall-cmd --permanent --zone="$zone" --add-rich-rule="$old_rule" \
                >/dev/null 2>&1 || true
        done
        return 1
    fi
    mapfile -t rules < <(firewall_firewalld_rich_rules_text "$mode" "$port_specs")
    if ((${#rules[@]} == 0)); then
        for old_rule in "${old_rules[@]}"; do
            firewall-cmd --permanent --zone="$zone" --add-rich-rule="$old_rule" \
                >/dev/null 2>&1 || true
        done
        return 1
    fi
    for rule in "${rules[@]}"; do
        if ! firewall-cmd --permanent --zone="$zone" --add-rich-rule="$rule" \
            >/dev/null; then
            firewall_remove_firewalld_managed_rules 0 >/dev/null 2>&1 || true
            for old_rule in "${old_rules[@]}"; do
                firewall-cmd --permanent --zone="$zone" --add-rich-rule="$old_rule" \
                    >/dev/null 2>&1 || true
            done
            return 1
        fi
    done
    if ! firewall-cmd --reload >/dev/null; then
        firewall_remove_firewalld_managed_rules 0 >/dev/null 2>&1 || true
        for old_rule in "${old_rules[@]}"; do
            firewall-cmd --permanent --zone="$zone" --add-rich-rule="$old_rule" \
                >/dev/null 2>&1 || true
        done
        firewall-cmd --reload >/dev/null 2>&1 || true
        return 1
    fi
    firewall_firewalld_active
}

firewall_firewalld_relay_rule_text() {
    local transit_ip=$1 port=$2 proto=$3

    printf 'rule priority="%s" family="ipv4" source address="%s" port port="%s" protocol="%s" accept\n' \
        "$FIREWALL_FIREWALLD_RELAY_PRIORITY" "$transit_ip" "$port" "$proto"
}

firewall_firewalld_relay_drop_rule_text() {
    local transit_ip=$1 port=$2 proto=$3

    printf 'rule priority="%s" family="ipv4" port port="%s" protocol="%s" drop\n' \
        "$FIREWALL_FIREWALLD_RELAY_DROP_PRIORITY" "$port" "$proto"
}

firewall_remove_firewalld_relay_rules() {
    local transit_ip=${1:-} port=${2:-} reload=${3:-1}
    local zone proto rule removed=0

    [[ -n $transit_ip && -n $port ]] || return 0
    command -v firewall-cmd >/dev/null 2>&1 || return 1
    zone=$(firewall-cmd --get-default-zone 2>/dev/null) || return 1
    for proto in tcp udp; do
        while IFS= read -r rule; do
            case "$rule" in
                *source\ address=\"${transit_ip}\"*port=\"${port}\"*protocol=\"${proto}\"*accept*|\
                *source\ address=\"${transit_ip}\"*port=\"${port}\"*protocol=\"${proto}\"*drop*|\
                *source\ address=${transit_ip}*port=${port}*protocol=${proto}*accept*|\
                *source\ address=${transit_ip}*port=${port}*protocol=${proto}*drop*)
                    ;;
                *) continue ;;
            esac
            firewall-cmd --permanent --zone="$zone" --remove-rich-rule="$rule" \
                >/dev/null || return 1
            removed=1
        done < <(firewall-cmd --permanent --zone="$zone" --list-rich-rules 2>/dev/null)
    done
    if ((removed == 1 && reload == 1)); then
        firewall-cmd --reload >/dev/null || return 1
    fi
}

firewall_firewalld_relay_active() {
    local transit_ip=${1:-$XNS_RELAY_FIREWALL_TRANSIT_IP}
    local port=${2:-$XNS_RELAY_FIREWALL_PORT}
    local protocols=${3:-$XNS_RELAY_FIREWALL_PROTOCOLS}
    local zone proto rule

    command -v firewall-cmd >/dev/null 2>&1 || return 1
    firewall-cmd --state >/dev/null 2>&1 || return 1
    zone=$(firewall-cmd --get-default-zone 2>/dev/null) || return 1
    for proto in tcp udp; do
        case ",${protocols}," in
            *",${proto},"*)
                rule=$(firewall_firewalld_relay_rule_text "$transit_ip" "$port" "$proto")
                firewall-cmd --permanent --zone="$zone" --list-rich-rules 2>/dev/null \
                    | grep -Fqx "$rule" || return 1
                rule=$(firewall_firewalld_relay_drop_rule_text "$transit_ip" "$port" "$proto")
                firewall-cmd --permanent --zone="$zone" --list-rich-rules 2>/dev/null \
                    | grep -Fqx "$rule" || return 1
                ;;
        esac
    done
}

firewall_apply_firewalld_relay_rules() {
    local transit_ip=$1 port=$2 protocols=$3 old_ip=${4:-} old_port=${5:-}
    local zone proto rule

    command -v firewall-cmd >/dev/null 2>&1 || return 1
    firewall-cmd --state >/dev/null 2>&1 || return 1
    firewall_firewalld_priority_supported || return 1
    zone=$(firewall-cmd --get-default-zone 2>/dev/null) || return 1
    if [[ -n $old_ip && -n $old_port ]]; then
        firewall_remove_firewalld_relay_rules "$old_ip" "$old_port" 0 || return 1
    fi
    firewall-cmd --permanent --add-service=ssh >/dev/null || return 1
    for proto in tcp udp; do
        case ",${protocols}," in
            *",${proto},"*)
                rule=$(firewall_firewalld_relay_drop_rule_text "$transit_ip" "$port" "$proto")
                firewall-cmd --permanent --zone="$zone" --add-rich-rule="$rule" \
                    >/dev/null || return 1
                rule=$(firewall_firewalld_relay_rule_text "$transit_ip" "$port" "$proto")
                firewall-cmd --permanent --zone="$zone" --add-rich-rule="$rule" \
                    >/dev/null || return 1
                ;;
        esac
    done
    firewall-cmd --reload >/dev/null || return 1
    firewall_firewalld_relay_active "$transit_ip" "$port" "$protocols"
}

firewall_remove_firewalld_rules() {
    firewall_remove_firewalld_managed_rules 1
}

firewall_remove_firewalld_p2p_rules() {
    local reload=${1:-1}
    local family table chain priority rest removed=0

    command -v firewall-cmd >/dev/null 2>&1 || return 1
    while read -r family table chain priority rest; do
        [[ $family == "ipv4" || $family == "ipv6" ]] || continue
        [[ $table == "filter" ]] || continue
        [[ $chain == "$P2P_CHAIN_NAME" || $rest == "-j $P2P_CHAIN_NAME" ]] \
            || continue
        firewall-cmd --permanent --direct --remove-rule \
            "$family" "$table" "$chain" "$priority" $rest >/dev/null 2>&1 || true
        removed=1
    done < <(firewall-cmd --permanent --direct --get-all-rules 2>/dev/null)
    for family in ipv4 ipv6; do
        firewall-cmd --permanent --direct --get-all-chains 2>/dev/null \
            | grep -qx "${family} filter ${P2P_CHAIN_NAME}" || continue
        firewall-cmd --permanent --direct --remove-chain \
            "$family" filter "$P2P_CHAIN_NAME" >/dev/null 2>&1 || true
        removed=1
    done
    if ((removed == 1 && reload == 1)); then
        firewall-cmd --reload >/dev/null || return 1
    fi
    return 0
}

firewall_apply_firewalld_p2p_rules() {
    local port_specs=$1 family spec dport
    local -a spec_list=()

    command -v firewall-cmd >/dev/null 2>&1 || return 1
    port_specs=$(normalize_port_specs "$port_specs") || return 1
    port_specs=${port_specs//,/ }
    [[ -n ${port_specs//[[:space:]]/} ]] || return 1
    read -r -a spec_list <<<"$port_specs"
    firewall_remove_firewalld_p2p_rules 0 || return 1
    for family in ipv4 ipv6; do
        if ! firewall-cmd --permanent --direct --add-chain \
            "$family" filter "$P2P_CHAIN_NAME" >/dev/null; then
            firewall_remove_firewalld_p2p_rules 0 >/dev/null 2>&1 || true
            return 1
        fi
        if ! firewall-cmd --permanent --direct --add-rule \
            "$family" filter "$P2P_CHAIN_NAME" 0 -o lo -j RETURN >/dev/null; then
            firewall_remove_firewalld_p2p_rules 0 >/dev/null 2>&1 || true
            return 1
        fi
        for spec in "${spec_list[@]}"; do
            parse_port_spec "$spec" || return 1
            dport=$PORT_SPEC_START
            [[ $PORT_SPEC_START != "$PORT_SPEC_END" ]] \
                && dport="${PORT_SPEC_START}:${PORT_SPEC_END}"
            if ! firewall-cmd --permanent --direct --add-rule \
                "$family" filter "$P2P_CHAIN_NAME" 0 \
                -p "$PORT_SPEC_PROTOCOL" --dport "$dport" -j DROP >/dev/null; then
                firewall_remove_firewalld_p2p_rules 0 >/dev/null 2>&1 || true
                return 1
            fi
        done
        if ! firewall-cmd --permanent --direct --add-rule \
            "$family" filter OUTPUT 0 -j "$P2P_CHAIN_NAME" >/dev/null \
            || ! firewall-cmd --permanent --direct --add-rule \
                "$family" filter FORWARD 0 -j "$P2P_CHAIN_NAME" >/dev/null; then
            firewall_remove_firewalld_p2p_rules 0 >/dev/null 2>&1 || true
            return 1
        fi
    done
    if ! firewall-cmd --reload >/dev/null \
        || ! firewall_firewalld_p2p_active; then
        firewall_remove_firewalld_p2p_rules 1 >/dev/null 2>&1 || true
        return 1
    fi
}

firewall_apply_nft_rules() {
    local mode=${1:-} port_specs=${2:-} p2p_specs=${3:-}
    local rules_tmp runtime_tmp nft_bin

    command -v nft >/dev/null 2>&1 || return 1
    mkdir -p "$FIREWALL_ROOT" || return 1
    chmod 0700 "$FIREWALL_ROOT" || return 1
    rules_tmp=$(mktemp "${FIREWALL_ROOT}/.rules.XXXXXX") || return 1
    runtime_tmp=$(mktemp "${FIREWALL_ROOT}/.runtime.XXXXXX") || {
        rm -f "$rules_tmp"
        return 1
    }
    if ! firewall_rules_text "$mode" "$port_specs" "$p2p_specs" >"$rules_tmp" \
        || ! nft -c -f "$rules_tmp"; then
        rm -f "$rules_tmp" "$runtime_tmp"
        return 1
    fi
    if firewall_nft_table_active; then
        printf 'delete table inet %s\n' "$FIREWALL_TABLE" >"$runtime_tmp"
    else
        : >"$runtime_tmp"
    fi
    cat "$rules_tmp" >>"$runtime_tmp"
    if ! nft -f "$runtime_tmp"; then
        rm -f "$rules_tmp" "$runtime_tmp"
        return 1
    fi
    chmod 0600 "$rules_tmp" || {
        rm -f "$rules_tmp" "$runtime_tmp"
        return 1
    }
    mv -f "$rules_tmp" "$FIREWALL_RULES_FILE" || {
        rm -f "$rules_tmp" "$runtime_tmp"
        return 1
    }
    rm -f "$runtime_tmp"
    nft_bin=$(command -v nft)
    install_nft_firewall_service "$nft_bin" && firewall_nft_table_active
}

firewall_remove_nft_rules() {
    if firewall_nft_table_active; then
        nft delete table inet "$FIREWALL_TABLE" || return 1
    fi
}

firewall_apply_iptables_rules() {
    local mode=${1:-} port_specs=${2:-} p2p_specs=${3:-}
    local helper_tmp restore_file
    local cmd restore

    command -v iptables >/dev/null 2>&1 || return 1
    mkdir -p "$FIREWALL_ROOT" || return 1
    chmod 0700 "$FIREWALL_ROOT" || return 1
    helper_tmp=$(mktemp "${FIREWALL_ROOT}/.iptables-helper.XXXXXX") || return 1
    if ! firewall_iptables_helper_text "$mode" "$port_specs" "$p2p_specs" >"$helper_tmp" \
        || ! bash -n "$helper_tmp"; then
        rm -f "$helper_tmp"
        return 1
    fi
    for cmd in iptables ip6tables; do
        command -v "$cmd" >/dev/null 2>&1 || continue
        if [[ $cmd == "ip6tables" ]] && ! "$cmd" -w -S >/dev/null 2>&1; then
            continue
        fi
        restore="${cmd}-restore"
        command -v "$restore" >/dev/null 2>&1 || continue
        restore_file=$(mktemp "${FIREWALL_ROOT}/.iptables-check.XXXXXX") || {
            rm -f "$helper_tmp"
            return 1
        }
        {
            printf '%s\n' '*filter'
            if [[ -n $mode ]]; then
                printf '%s\n' ':XNS_PORTS - [0:0]'
                firewall_iptables_rule_lines "$mode" "$port_specs"
            fi
            if [[ -n $p2p_specs ]]; then
                printf '%s\n' ":${P2P_CHAIN_NAME} - [0:0]"
                firewall_iptables_p2p_rule_lines "$p2p_specs"
            fi
            printf '%s\n' 'COMMIT'
        } >"$restore_file" || {
            rm -f "$helper_tmp" "$restore_file"
            return 1
        }
        if "$restore" --help 2>&1 | grep -q -- '--test' \
            && ! "$restore" --test <"$restore_file"; then
            rm -f "$helper_tmp" "$restore_file"
            return 1
        fi
        rm -f "$restore_file"
    done
    if ! bash "$helper_tmp"; then
        rm -f "$helper_tmp"
        return 1
    fi
    chmod 0700 "$helper_tmp" || {
        rm -f "$helper_tmp"
        return 1
    }
    mv -f "$helper_tmp" "$FIREWALL_IPTABLES_HELPER" || {
        rm -f "$helper_tmp"
        return 1
    }
    install_iptables_firewall_service || return 1
    if [[ -n $mode ]]; then
        firewall_iptables_active || return 1
    fi
    if [[ -n $p2p_specs ]]; then
        firewall_iptables_p2p_active || return 1
    fi
}

firewall_remove_iptables_rules() {
    local cmd remove_p2p

    for cmd in iptables ip6tables; do
        command -v "$cmd" >/dev/null 2>&1 || continue
        remove_p2p=1
        if "$cmd" -w -C ufw-before-output -j "$P2P_CHAIN_NAME" >/dev/null 2>&1 \
            || "$cmd" -w -C ufw6-before-output -j "$P2P_CHAIN_NAME" >/dev/null 2>&1; then
            remove_p2p=0
        fi
        while "$cmd" -w -C INPUT -j XNS_PORTS >/dev/null 2>&1; do
            "$cmd" -w -D INPUT -j XNS_PORTS || return 1
        done
        "$cmd" -w -F XNS_PORTS >/dev/null 2>&1 || true
        "$cmd" -w -X XNS_PORTS >/dev/null 2>&1 || true
        if "$cmd" -w -S XNS_PORTS >/dev/null 2>&1; then
            return 1
        fi
        ((remove_p2p == 1)) || continue
        while "$cmd" -w -C OUTPUT -j "$P2P_CHAIN_NAME" >/dev/null 2>&1; do
            "$cmd" -w -D OUTPUT -j "$P2P_CHAIN_NAME" || return 1
        done
        while "$cmd" -w -C FORWARD -j "$P2P_CHAIN_NAME" >/dev/null 2>&1; do
            "$cmd" -w -D FORWARD -j "$P2P_CHAIN_NAME" || return 1
        done
        "$cmd" -w -F "$P2P_CHAIN_NAME" >/dev/null 2>&1 || true
        "$cmd" -w -X "$P2P_CHAIN_NAME" >/dev/null 2>&1 || true
        if "$cmd" -w -S "$P2P_CHAIN_NAME" >/dev/null 2>&1; then
            return 1
        fi
    done
    return 0
}

firewall_cleanup_other_backends() {
    local keep=$1

    if [[ $keep != "ufw" ]]; then
        if grep -qsF "$UFW_BLOCK_BEGIN" "$UFW_BEFORE_FILE" "$UFW_BEFORE6_FILE" \
            || grep -qsF "$UFW_CHAIN_BEGIN" "$UFW_BEFORE_FILE" "$UFW_BEFORE6_FILE" \
            || grep -qsF "$UFW_P2P_BEGIN" "$UFW_BEFORE_FILE" "$UFW_BEFORE6_FILE"; then
            firewall_remove_ufw_rules || log_warn "清理旧 UFW 端口策略失败。"
            firewall_remove_ufw_p2p_rules \
                || log_warn "清理旧 UFW P2P 策略失败。"
        fi
    fi
    if [[ $keep != "firewalld" ]]; then
        if firewall_firewalld_active || firewall_firewalld_p2p_active; then
            firewall_remove_firewalld_rules \
                || log_warn "清理旧 firewalld 端口策略失败。"
            firewall_remove_firewalld_p2p_rules \
                || log_warn "清理旧 firewalld P2P 策略失败。"
        fi
    fi
    if [[ $keep != "nftables" ]]; then
        firewall_remove_nft_rules || log_warn "清理旧 nftables 端口策略失败。"
        rm -f "$FIREWALL_RULES_FILE"
    fi
    if [[ $keep != "iptables" ]]; then
        firewall_remove_iptables_rules || log_warn "清理旧 iptables 端口策略失败。"
        rm -f "$FIREWALL_IPTABLES_HELPER"
    fi
    case "$keep" in
        nftables|iptables) ;;
        *) remove_firewall_service ;;
    esac
}

firewall_restore_p2p_after_policy() {
    local backend=$1 port_specs=$2

    [[ -n $port_specs ]] || return 0
    if firewall_p2p_backend_active "$backend"; then
        return 0
    fi
    case "$backend" in
        ufw)
            firewall_apply_ufw_p2p_rules "$port_specs" || return 1
            ;;
        firewalld)
            firewall_apply_firewalld_p2p_rules "$port_specs" || return 1
            ;;
        nftables|iptables)
            return 1
            ;;
        *)
            return 1
            ;;
    esac
    firewall_p2p_backend_active "$backend"
}

firewall_apply_policy() {
    local mode=$1 input_ports=$2 extra_ssh=$3 assume_yes=${4:-0}
    local requested_backend=${5:-auto}
    local backend="$requested_backend" normalized ssh_specs effective policy_tmp
    local p2p_specs="" p2p_backend=""

    require_root
    require_linux_systemd
    if firewall_load_p2p_policy; then
        p2p_backend=$XNS_P2P_BACKEND
        if [[ $requested_backend != "auto" && $p2p_backend != "$requested_backend" ]]; then
            die "P2P 封禁当前使用 ${p2p_backend}。请先执行 xns firewall p2p disable，再切换防火墙后端。"
        fi
        backend=$p2p_backend
        p2p_specs=$XNS_P2P_PORTS
    else
        backend=$(firewall_detect_backend "$requested_backend") \
            || die "未找到可用的防火墙后端：${requested_backend}"
    fi
    normalized=$(normalize_port_specs "$input_ports") \
        || die "端口格式无效。示例：80,443 或 443/tcp,53/udp。"
    ssh_specs=$(detect_ssh_port_specs)
    if [[ -n $extra_ssh ]]; then
        ssh_specs=$(merge_port_specs "$ssh_specs" "$extra_ssh") \
            || die "SSH 端口格式无效。"
    fi

    if [[ $mode == "whitelist" ]]; then
        effective=$(merge_port_specs "$normalized" "$ssh_specs") \
            || die "生成白名单端口失败。"
        log_warn "白名单会拒绝未列出的所有新入站端口；已自动保留 SSH 保护端口 ${ssh_specs}（含 22/TCP）。"
        if ((assume_yes == 0)); then
            confirm "确认通过 ${backend} 启用白名单：${effective}" "n" || return 0
        fi
    elif [[ $mode == "blacklist" ]]; then
        if port_specs_overlap "$normalized" "$ssh_specs"; then
            die "黑名单不能包含 SSH 保护端口（${ssh_specs}），22/TCP 始终受保护。"
        fi
        effective=$normalized
        if ((assume_yes == 0)); then
            confirm "确认通过 ${backend} 启用黑名单：${effective}" "n" || return 0
        fi
    else
        die "端口策略只支持 whitelist 或 blacklist。"
    fi

    mkdir -p "$FIREWALL_ROOT" || die "创建防火墙配置目录失败。"
    chmod 0700 "$FIREWALL_ROOT" || die "设置防火墙配置目录权限失败。"
    policy_tmp=$(mktemp "${FIREWALL_ROOT}/.policy.XXXXXX") || die "创建端口策略临时文件失败。"
    if ! {
        printf 'XNS_FIREWALL_BACKEND=%q\n' "$backend"
        printf 'XNS_FIREWALL_MODE=%q\n' "$mode"
        printf 'XNS_FIREWALL_PORTS=%q\n' "$effective"
        printf 'XNS_FIREWALL_SSH_PORTS=%q\n' "$ssh_specs"
        printf 'XNS_FIREWALL_UPDATED_AT=%q\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    } >"$policy_tmp"; then
        rm -f "$policy_tmp"
        die "写入端口策略失败。"
    fi
    chmod 0600 "$policy_tmp" || {
        rm -f "$policy_tmp"
        die "设置端口策略文件权限失败。"
    }
    log_info "应用端口策略：${backend}, ${mode}"
    case "$backend" in
        ufw) firewall_apply_ufw_rules "$mode" "$effective" ;;
        firewalld) firewall_apply_firewalld_rules "$mode" "$effective" ;;
        nftables) firewall_apply_nft_rules "$mode" "$effective" "$p2p_specs" ;;
        iptables) firewall_apply_iptables_rules "$mode" "$effective" "$p2p_specs" ;;
        *) false ;;
    esac || {
        rm -f "$policy_tmp"
        die "${backend} 端口策略应用失败，请检查防火墙状态。"
    }
    if ! firewall_restore_p2p_after_policy "$backend" "$p2p_specs"; then
        rm -f "$policy_tmp"
        die "入站策略已应用，但 P2P 规则未恢复，请重新执行 xns firewall p2p enable。"
    fi
    if ! mv -f "$policy_tmp" "$FIREWALL_POLICY_FILE"; then
        rm -f "$policy_tmp"
        die "保存端口策略失败。"
    fi
    firewall_cleanup_other_backends "$backend" \
        || log_warn "新策略已生效，但旧防火墙规则未完全清理。"
    if [[ $mode == "whitelist" ]]; then
        log_ok "白名单已通过 ${backend} 生效：${effective}"
    else
        log_ok "黑名单已通过 ${backend} 生效：${effective}"
    fi
    log_info "现有规则未被删除；使用 xns firewall clear 可移除本策略。"
}

firewall_clear_policy() {
    local assume_yes=${1:-0}
    local saved_backend="" p2p_enabled=0 p2p_backend="" p2p_ports=""
    local has_policy=0

    require_root
    require_linux_systemd
    if firewall_load_policy; then
        saved_backend=$XNS_FIREWALL_BACKEND
        has_policy=1
    fi
    if firewall_load_p2p_policy; then
        p2p_enabled=1
        p2p_backend=$XNS_P2P_BACKEND
        p2p_ports=$XNS_P2P_PORTS
    fi
    if ((has_policy == 0)); then
        log_info "当前未设置入站白名单或黑名单。"
        return 0
    fi
    if ((assume_yes == 0)); then
        if ((p2p_enabled == 1)); then
            confirm "清除入站端口白/黑名单，并保留 BT/P2P 封禁" "n" || return 0
        else
            confirm "清除端口白/黑名单并恢复原有防火墙规则" "n" || return 0
        fi
    fi
    case "$saved_backend" in
        ufw)
            firewall_remove_ufw_rules \
                || die "删除 UFW 端口策略失败，请检查 $UFW_BEFORE_FILE。"
            ;;
        firewalld)
            firewall_remove_firewalld_rules \
                || die "删除 firewalld 端口策略失败，请确认 firewalld 正在运行。"
            ;;
        nftables)
            if ((p2p_enabled == 1)) && [[ $p2p_backend == "nftables" ]]; then
                firewall_apply_nft_rules "" "" "$p2p_ports" \
                    || die "保留 nftables P2P 规则失败。"
            else
                firewall_remove_nft_rules \
                    || die "删除 nftables 端口策略失败。"
                rm -f "$FIREWALL_RULES_FILE"
            fi
            ;;
        iptables)
            if ((p2p_enabled == 1)) && [[ $p2p_backend == "iptables" ]]; then
                firewall_apply_iptables_rules "" "" "$p2p_ports" \
                    || die "保留 iptables P2P 规则失败。"
            else
                firewall_remove_iptables_rules \
                    || die "删除 iptables 端口策略失败。"
                rm -f "$FIREWALL_IPTABLES_HELPER"
            fi
            ;;
    esac
    if ((p2p_enabled == 0)) \
        || [[ $p2p_backend != "nftables" && $p2p_backend != "iptables" ]]; then
        remove_firewall_service
    fi
    rm -f "$FIREWALL_POLICY_FILE" \
        "${FIREWALL_ROOT}/ufw-before.rules.backup" \
        "${FIREWALL_ROOT}/ufw-before6.rules.backup"
    rmdir "$FIREWALL_ROOT" >/dev/null 2>&1 || true
    if ((p2p_enabled == 1)); then
        log_ok "入站端口白/黑名单已清除，BT/P2P 封禁保持不变。"
    else
        log_ok "端口白/黑名单已清除，原系统防火墙规则已恢复。"
    fi
}

firewall_p2p_select_backend() {
    local requested=${1:-auto}
    local backend

    if firewall_load_policy; then
        if [[ $requested != "auto" && $requested != "$XNS_FIREWALL_BACKEND" ]]; then
            die "入站策略当前使用 ${XNS_FIREWALL_BACKEND}。P2P 必须使用同一后端，或先清除入站策略。"
        fi
        backend=$XNS_FIREWALL_BACKEND
    else
        backend=$(firewall_detect_p2p_backend "$requested") \
            || die "未找到可用于 P2P 封禁的防火墙后端。"
    fi
    case "$backend" in
        ufw)
            firewall_ufw_enabled \
                || die "UFW 当前未启用。请使用默认 nftables/iptables 后端，或先启用 UFW。"
            ;;
        firewalld)
            firewall-cmd --state >/dev/null 2>&1 \
                || die "firewalld 未运行。"
            ;;
    esac
    printf '%s' "$backend"
}

firewall_write_p2p_policy() {
    local backend=$1 ports=$2 tmp

    mkdir -p "$FIREWALL_ROOT" || return 1
    chmod 0700 "$FIREWALL_ROOT" || return 1
    tmp=$(mktemp "${FIREWALL_ROOT}/.p2p.XXXXXX") || return 1
    if ! {
        printf 'XNS_P2P_ENABLED=1\n'
        printf 'XNS_P2P_BACKEND=%q\n' "$backend"
        printf 'XNS_P2P_PORTS=%q\n' "$ports"
        printf 'XNS_P2P_UPDATED_AT=%q\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    } >"$tmp"; then
        rm -f "$tmp"
        return 1
    fi
    chmod 0600 "$tmp" || {
        rm -f "$tmp"
        return 1
    }
    mv -f "$tmp" "$FIREWALL_P2P_POLICY_FILE"
}

firewall_apply_p2p_policy() {
    local assume_yes=${1:-0} requested_backend=${2:-auto}
    local ports=${3:-$P2P_DEFAULT_PORTS}
    local backend p2p_was_enabled=0 p2p_backend="" policy_ports=""
    local policy_mode="" normalized

    require_root
    require_linux_systemd
    if firewall_load_p2p_policy; then
        p2p_was_enabled=1
        p2p_backend=$XNS_P2P_BACKEND
    fi
    if firewall_load_policy; then
        policy_mode=$XNS_FIREWALL_MODE
        policy_ports=$XNS_FIREWALL_PORTS
    fi
    normalized=$(normalize_port_specs "$ports") \
        || die "P2P 端口格式无效。示例：6881-6999/tcp,51413/udp。"
    if ((p2p_was_enabled == 1)) && [[ $requested_backend == "auto" ]]; then
        backend=$(firewall_p2p_select_backend "$p2p_backend") || return 1
    else
        backend=$(firewall_p2p_select_backend "$requested_backend") || return 1
    fi
    if ((p2p_was_enabled == 1)) && [[ $p2p_backend != "$backend" ]]; then
        die "P2P 封禁当前使用 ${p2p_backend}。请先执行 xns firewall p2p disable。"
    fi
    if ((assume_yes == 0)); then
        confirm "通过 ${backend} 在 OUTPUT 和 FORWARD 链封禁 P2P 端口：${normalized}" "n" \
            || return 0
    fi
    log_info "应用 BT/P2P 封禁：${backend}, ${normalized}"
    case "$backend" in
        ufw)
            firewall_apply_ufw_p2p_rules "$normalized" \
                || die "UFW P2P 规则应用失败，请确认 UFW 已启用。"
            ;;
        firewalld)
            firewall_apply_firewalld_p2p_rules "$normalized" \
                || die "firewalld P2P 规则应用失败。"
            ;;
        nftables)
            if [[ -n $policy_mode ]]; then
                firewall_apply_nft_rules "$policy_mode" "$policy_ports" "$normalized" \
                    || die "nftables P2P 规则应用失败。"
            else
                firewall_apply_nft_rules "" "" "$normalized" \
                    || die "nftables P2P 规则应用失败。"
            fi
            ;;
        iptables)
            if [[ -n $policy_mode ]]; then
                firewall_apply_iptables_rules \
                    "$policy_mode" "$policy_ports" "$normalized" \
                    || die "iptables P2P 规则应用失败。"
            else
                firewall_apply_iptables_rules "" "" "$normalized" \
                    || die "iptables P2P 规则应用失败。"
            fi
            ;;
    esac
    if ! firewall_write_p2p_policy "$backend" "$normalized"; then
        firewall_remove_p2p_runtime "$backend" "$policy_mode" "$policy_ports"
        die "保存 P2P 策略失败，已尝试回退规则。"
    fi
    if ! firewall_p2p_backend_active "$backend"; then
        rm -f "$FIREWALL_P2P_POLICY_FILE"
        firewall_remove_p2p_runtime "$backend" "$policy_mode" "$policy_ports"
        die "P2P 规则已写入但未生效，已回退。"
    fi
    firewall_cleanup_other_backends "$backend" \
        || log_warn "P2P 已生效，但旧防火墙规则未完全清理。"
    log_ok "BT/P2P 封禁已通过 ${backend} 生效：${normalized}"
    log_warn "该策略只覆盖常见 P2P 端口；加密或隧道内 P2P 仍需配合 sing-box/Xray 路由规则。"
}

firewall_remove_p2p_runtime() {
    local backend=$1 policy_mode=${2:-} policy_ports=${3:-}

    case "$backend" in
        ufw)
            firewall_remove_ufw_p2p_rules
            ;;
        firewalld)
            firewall_remove_firewalld_p2p_rules
            ;;
        nftables)
            if [[ -n $policy_mode ]]; then
                firewall_apply_nft_rules "$policy_mode" "$policy_ports" ""
            else
                firewall_remove_nft_rules
                remove_firewall_service
                rm -f "$FIREWALL_RULES_FILE"
            fi
            ;;
        iptables)
            if [[ -n $policy_mode ]]; then
                firewall_apply_iptables_rules "$policy_mode" "$policy_ports" ""
            else
                firewall_remove_iptables_rules
                remove_firewall_service
                rm -f "$FIREWALL_IPTABLES_HELPER"
            fi
            ;;
    esac
}

firewall_disable_p2p_policy() {
    local assume_yes=${1:-0}
    local backend policy_mode="" policy_ports=""

    require_root
    require_linux_systemd
    if ! firewall_load_p2p_policy; then
        log_info "当前未启用 BT/P2P 封禁。"
        return 0
    fi
    backend=$XNS_P2P_BACKEND
    if firewall_load_policy; then
        policy_mode=$XNS_FIREWALL_MODE
        policy_ports=$XNS_FIREWALL_PORTS
        if [[ $XNS_FIREWALL_BACKEND != "$backend" ]]; then
            die "入站策略与 P2P 策略后端不一致，请先检查 xns firewall status。"
        fi
    fi
    if ((assume_yes == 0)); then
        confirm "关闭 BT/P2P 封禁并保留其他防火墙规则" "n" || return 0
    fi
    firewall_remove_p2p_runtime "$backend" "$policy_mode" "$policy_ports" \
        || die "删除 ${backend} P2P 规则失败。"
    if firewall_p2p_backend_active "$backend"; then
        die "${backend} P2P 规则仍在生效，请检查防火墙状态。"
    fi
    rm -f "$FIREWALL_P2P_POLICY_FILE"
    rmdir "$FIREWALL_ROOT" >/dev/null 2>&1 || true
    log_ok "BT/P2P 封禁已关闭，其他防火墙规则保持不变。"
}

firewall_force_cleanup_all() {
    firewall_remove_ufw_p2p_rules >/dev/null 2>&1 \
        || log_warn "清理 UFW P2P 规则失败。"
    if firewall_load_relay_policy && [[ $XNS_RELAY_FIREWALL_BACKEND == "ufw" ]]; then
        firewall_preserve_ufw_ssh_rules "$XNS_RELAY_FIREWALL_SSH_PORTS" \
            || log_warn "保留 UFW SSH 放行失败。"
    fi
    firewall_remove_ufw_relay_rules >/dev/null 2>&1 \
        || log_warn "清理 UFW 中转规则失败。"
    firewall_remove_ufw_rules >/dev/null 2>&1 \
        || log_warn "清理 UFW 入站规则失败。"
    if command -v firewall-cmd >/dev/null 2>&1; then
        if firewall_load_relay_policy; then
            firewall_remove_firewalld_relay_rules \
                "$XNS_RELAY_FIREWALL_TRANSIT_IP" "$XNS_RELAY_FIREWALL_PORT" 1 \
                >/dev/null 2>&1 \
                || log_warn "清理 firewalld 中转规则失败。"
        fi
        firewall_remove_firewalld_p2p_rules >/dev/null 2>&1 \
            || log_warn "清理 firewalld P2P 规则失败。"
        firewall_remove_firewalld_rules >/dev/null 2>&1 \
            || log_warn "清理 firewalld 入站规则失败。"
    fi
    firewall_remove_nft_rules >/dev/null 2>&1 \
        || log_warn "清理 nftables 规则失败。"
    firewall_remove_iptables_rules >/dev/null 2>&1 \
        || log_warn "清理 iptables 规则失败。"
    remove_firewall_service
    rm -f "$FIREWALL_POLICY_FILE" "$FIREWALL_P2P_POLICY_FILE" "$FIREWALL_RELAY_POLICY_FILE" \
        "$FIREWALL_RULES_FILE" "$FIREWALL_IPTABLES_HELPER" \
        "${FIREWALL_ROOT}/ufw-before.rules.backup" \
        "${FIREWALL_ROOT}/ufw-before6.rules.backup" \
        "${FIREWALL_ROOT}/ufw-relay-before.rules.backup" \
        "${FIREWALL_ROOT}/ufw-relay-before6.rules.backup" \
        "${FIREWALL_ROOT}/ufw-p2p-before.rules.backup" \
        "${FIREWALL_ROOT}/ufw-p2p-before6.rules.backup"
    rmdir "$FIREWALL_ROOT" >/dev/null 2>&1 || true
}

firewall_reset_all() {
    local assume_yes=${1:-0}

    require_root
    require_linux_systemd
    if ((assume_yes == 0)); then
        confirm "清除本脚本创建的全部入站端口策略和 BT/P2P 封禁" "n" || return 0
    fi
    firewall_disable_p2p_policy 1
    firewall_clear_relay_policy 1
    firewall_clear_policy 1
    firewall_force_cleanup_all
    log_ok "本脚本创建的防火墙策略已全部清除。"
}

firewall_print_port_entries() {
    local mode=$1 ports=$2 protected_ports=${3:-} spec label
    local -a spec_list=()

    ports=${ports//,/ }
    read -r -a spec_list <<<"$ports"
    for spec in "${spec_list[@]}"; do
        label=""
        if [[ $mode == "whitelist" && -n $protected_ports ]] \
            && port_specs_overlap "$spec" "$protected_ports"; then
            label="  [SSH 保护]"
        fi
        printf '  - %s%s\n' "$spec" "$label"
    done
}

firewall_show_policy_list() {
    local backend="" active="否"

    if ! firewall_load_policy; then
        printf '端口列表: 未设置白名单或黑名单\n'
        return 0
    fi
    backend=$XNS_FIREWALL_BACKEND
    if firewall_backend_active "$backend"; then
        active="是"
    fi
    printf '策略后端: %s\n' "$backend"
    printf '规则生效: %s\n' "$active"
    case "$XNS_FIREWALL_MODE" in
        whitelist)
            printf '白名单端口（仅放行下列端口）:\n'
            firewall_print_port_entries whitelist "$XNS_FIREWALL_PORTS" \
                "$XNS_FIREWALL_SSH_PORTS"
            ;;
        blacklist)
            printf '黑名单端口（禁止下列端口）:\n'
            firewall_print_port_entries blacklist "$XNS_FIREWALL_PORTS"
            ;;
    esac
    printf 'SSH 保护端口: %s\n' "${XNS_FIREWALL_SSH_PORTS:-22/tcp}"
    [[ -n $XNS_FIREWALL_UPDATED_AT ]] \
        && printf '更新时间: %s\n' "$XNS_FIREWALL_UPDATED_AT"
}

firewall_show_p2p_status() {
    local active="否"

    if ! firewall_load_p2p_policy; then
        printf 'BT/P2P 封禁: 未启用\n'
        return 0
    fi
    if firewall_p2p_backend_active "$XNS_P2P_BACKEND"; then
        active="是"
    fi
    printf 'BT/P2P 封禁: 已启用\n'
    printf 'P2P 后端: %s\n' "$XNS_P2P_BACKEND"
    printf 'P2P 规则生效: %s\n' "$active"
    printf 'P2P 端口（OUTPUT/FORWARD）:\n'
    firewall_print_port_entries blacklist "$XNS_P2P_PORTS"
    [[ -n $XNS_P2P_UPDATED_AT ]] \
        && printf 'P2P 更新时间: %s\n' "$XNS_P2P_UPDATED_AT"
    if [[ $active == "否" ]]; then
        log_warn "已保存 P2P 策略但当前未生效，请重新执行开启命令。"
    fi
}

firewall_show_relay_status() {
    local active="否" transport

    if ! firewall_load_relay_policy; then
        printf 'SS2022 中转来源限制: 未设置\n'
        return 0
    fi
    case "$XNS_RELAY_FIREWALL_PROTOCOLS" in
        tcp) transport="TCP" ;;
        udp) transport="UDP" ;;
        *) transport="TCP+UDP" ;;
    esac
    case "$XNS_RELAY_FIREWALL_BACKEND" in
        ufw) firewall_ufw_relay_active && active="是" ;;
        firewalld) firewall_firewalld_relay_active && active="是" ;;
    esac
    printf 'SS2022 中转来源限制: 已启用\n'
    printf '中转防火墙后端: %s\n' "$XNS_RELAY_FIREWALL_BACKEND"
    printf '中转规则生效: %s\n' "$active"
    printf '中转端口: %s/%s <- %s\n' \
        "$XNS_RELAY_FIREWALL_PORT" "$transport" "$XNS_RELAY_FIREWALL_TRANSIT_IP"
    printf '中转 SSH 保护端口: %s\n' "$XNS_RELAY_FIREWALL_SSH_PORTS"
    [[ -n $XNS_RELAY_FIREWALL_UPDATED_AT ]] \
        && printf '中转规则更新时间: %s\n' "$XNS_RELAY_FIREWALL_UPDATED_AT"
    if [[ $active == "否" ]]; then
        log_warn "已保存中转防火墙策略但当前未生效，请重新执行 xns relay landing。"
    fi
}

firewall_show_status() {
    local backend="" active="未设置"
    local loaded=0

    if firewall_load_policy; then
        backend=$XNS_FIREWALL_BACKEND
        loaded=1
    else
        backend=$(firewall_detect_backend auto 2>/dev/null || true)
    fi
    if ((loaded == 1)); then
        active="否"
        if [[ -n $backend ]] && firewall_backend_active "$backend"; then
            active="是"
        fi
    fi
    printf '系统防火墙: %s\n' "$(detect_firewall_backends)"
    printf '策略后端: %s\n' "${backend:-未检测到}"
    printf '策略规则: %s\n' "$active"
    if ((loaded == 1)); then
        case "$XNS_FIREWALL_MODE" in
            whitelist)
                printf '端口策略: 白名单（仅放行下列端口）\n'
                firewall_print_port_entries whitelist "$XNS_FIREWALL_PORTS" \
                    "$XNS_FIREWALL_SSH_PORTS"
                ;;
            blacklist)
                printf '端口策略: 黑名单（禁止下列端口）\n'
                firewall_print_port_entries blacklist "$XNS_FIREWALL_PORTS"
                ;;
        esac
        printf 'SSH 保护端口: %s\n' "${XNS_FIREWALL_SSH_PORTS:-22/tcp}"
        [[ -n $XNS_FIREWALL_UPDATED_AT ]] \
            && printf '更新时间: %s\n' "$XNS_FIREWALL_UPDATED_AT"
    else
        printf '端口策略: 未设置\n'
    fi
    firewall_show_relay_status
    firewall_show_p2p_status
    if ((loaded == 1)) && [[ $active == "否" ]]; then
        log_warn "已保存策略规则但当前未生效，请重新执行设置命令。"
    fi
}

firewall_prompt_apply() {
    local mode=$1 ports="" scope

    case "$mode" in
        whitelist) scope="白名单（仅允许指定端口）" ;;
        blacklist) scope="黑名单（禁止指定端口）" ;;
        *) return 1 ;;
    esac
    printf '\n端口写法：80,443 或 443/tcp,53/udp；未写协议时 TCP+UDP 均生效。\n'
    [[ $mode == "whitelist" ]] \
        && printf '白名单会自动加入 22/TCP 和当前 SSH 端口，其他未列端口将被拒绝。\n'
    [[ $mode == "blacklist" ]] \
        && printf '22/TCP 和当前 SSH 端口不会被加入黑名单。\n'
    prompt_value ports "请输入${scope}端口" ""
    [[ -n $ports ]] || {
        log_warn "端口不能为空，未做任何改动。"
        return 1
    }
    firewall_apply_policy "$mode" "$ports" "" 0
}

firewall_prompt_p2p() {
    local ports

    printf '\n默认端口：%s\n' "$P2P_DEFAULT_PORTS"
    printf '这些规则会作用于 OUTPUT 和 FORWARD，并跳过本机回环流量。\n'
    prompt_value ports "P2P 端口（回车使用默认值）" "$P2P_DEFAULT_PORTS"
    firewall_apply_p2p_policy 0 auto "$ports"
}

firewall_p2p_command() {
    local action=${1:-status}
    local ports=$P2P_DEFAULT_PORTS backend="auto" assume_yes=0

    [[ $# -gt 0 ]] && shift
    while (($# > 0)); do
        case "$1" in
            --ports|-p)
                ports=${2:-}
                shift 2
                ;;
            --backend)
                backend=${2:-}
                case "$backend" in
                    auto|ufw|firewalld|nftables|iptables) ;;
                    *) die "--backend 仅支持 auto/ufw/firewalld/nftables/iptables。" ;;
                esac
                shift 2
                ;;
            --yes|-y)
                assume_yes=1
                shift
                ;;
            --help|-h)
                action=help
                shift
                ;;
            *) die "未知参数：$1" ;;
        esac
    done
    case "$action" in
        status|show|list) firewall_show_p2p_status ;;
        enable|on|apply) firewall_apply_p2p_policy "$assume_yes" "$backend" "$ports" ;;
        disable|off|remove) firewall_disable_p2p_policy "$assume_yes" ;;
        help|--help|-h)
            cat <<EOF
用法:
  xns firewall p2p status                 查看 BT/P2P 封禁状态
  xns firewall p2p enable [--yes]         在 OUTPUT/FORWARD 开启端口封禁
  xns firewall p2p disable [--yes]        关闭 BT/P2P 封禁

参数:
  --ports PORTS      自定义端口，默认 ${P2P_DEFAULT_PORTS}
  --backend BACKEND  auto/ufw/firewalld/nftables/iptables
  --yes              非交互确认
EOF
            ;;
        *) die "P2P 操作仅支持 status/enable/disable。" ;;
    esac
}

firewall_p2p_menu() {
    local choice

    require_root
    require_linux_systemd
    while true; do
        firewall_show_p2p_status
        printf '\n%s\n' 'BT / P2P 宿主机封禁：'
        printf '%s\n' '  1. 开启或同步 P2P 端口封禁'
        printf '%s\n' '  2. 查看状态和端口'
        printf '%s\n' '  3. 关闭 P2P 封禁'
        printf '%s\n' '  0. 返回防火墙菜单'
        choice=$(read_line "请输入选择 [0-3]: ")
        case "$choice" in
            1) firewall_prompt_p2p ;;
            2) firewall_show_p2p_status ;;
            3) firewall_disable_p2p_policy 0 ;;
            0|q|Q|exit|quit) return 0 ;;
            *) log_warn "请输入正确的数字 [0-3]。" ;;
        esac
        read_line "按回车返回 P2P 菜单..." >/dev/null
    done
}

cmd_bt() {
    if (($# == 0)); then
        firewall_p2p_menu
    else
        firewall_p2p_command "$@"
    fi
}

firewall_clear_relay_policy() {
    local assume_yes=${1:-0}

    require_root
    if ! firewall_load_relay_policy; then
        log_info "当前未设置 SS2022 中转来源限制。"
        return 0
    fi
    if ((assume_yes == 0)); then
        confirm "清除 SS2022 中转来源限制规则" "n" || return 0
    fi
    if [[ $XNS_RELAY_FIREWALL_BACKEND == "ufw" ]]; then
        firewall_preserve_ufw_ssh_rules "$XNS_RELAY_FIREWALL_SSH_PORTS" \
            || die "保留 UFW SSH 放行失败，未清除中转规则。"
    fi
    firewall_remove_relay_backend_rules "$XNS_RELAY_FIREWALL_BACKEND" \
        "$XNS_RELAY_FIREWALL_TRANSIT_IP" "$XNS_RELAY_FIREWALL_PORT" \
        || die "清除中转防火墙规则失败。"
    rm -f "$FIREWALL_RELAY_POLICY_FILE"
    log_ok "SS2022 中转来源限制已清除。"
}

firewall_relay_command() {
    local action=${1:-status}
    local assume_yes=0 source_ip="" port="" protocols=""
    [[ $# -gt 0 ]] && shift

    case "$action" in
        status|show|list)
            firewall_show_relay_status
            ;;
        clear|remove|disable)
            while (($# > 0)); do
                case "$1" in
                    --yes|-y) assume_yes=1; shift ;;
                    --help|-h)
                        printf '%s\n' "用法: xns firewall relay clear [--yes]"
                        return 0
                        ;;
                    *) die "未知参数：$1" ;;
                esac
            done
            firewall_clear_relay_policy "$assume_yes"
            ;;
        apply|enable|on)
            if load_relay_profile "$RELAY_LANDING_PROFILE"; then
                source_ip=${XNS_RELAY_TRANSIT_IP:-}
                port=${XNS_RELAY_SS_PORT:-}
            fi
            while (($# > 0)); do
                case "$1" in
                    --source|--transit-ip)
                        source_ip=${2:-}
                        shift 2
                        ;;
                    --port)
                        port=${2:-}
                        shift 2
                        ;;
                    --protocols)
                        protocols=${2:-}
                        shift 2
                        ;;
                    --tcp-only)
                        set_relay_tcp_only 1
                        protocols="tcp"
                        shift
                        ;;
                    --udp|--tcp-and-udp)
                        set_relay_tcp_only 0
                        protocols="tcp,udp"
                        shift
                        ;;
                    --yes|-y)
                        assume_yes=1
                        shift
                        ;;
                    --help|-h)
                        cat <<'EOF'
用法: xns firewall relay apply --source TRANSIT_IP --port 8388 [--protocols tcp|tcp,udp] [--yes]
      xns firewall relay status
      xns firewall relay clear [--yes]
EOF
                        return 0
                        ;;
                    *) die "未知参数：$1" ;;
                esac
            done
            is_ipv4 "$source_ip" || die "中转机来源 IPv4 无效：${source_ip}"
            is_service_port "$port" || die "中转端口无效：${port}"
            if [[ -n $protocols ]]; then
                case "$protocols" in
                    tcp) set_relay_tcp_only 1 ;;
                    tcp,udp|udp) set_relay_tcp_only 0 ;;
                    *) die "--protocols 仅支持 tcp 或 tcp,udp。" ;;
                esac
            fi
            if ((assume_yes == 0)); then
                confirm "应用脚本管理的 SS2022 中转来源限制" "y" || return 0
            fi
            configure_relay_firewall "$source_ip" "$port"
            ;;
        help|--help|-h)
            cat <<'EOF'
用法:
  xns firewall relay status
  xns firewall relay apply --source TRANSIT_IP --port 8388 [--protocols tcp|tcp,udp] [--yes]
  xns firewall relay clear [--yes]
EOF
            ;;
        *)
            die "未知中转防火墙操作：${action}"
            ;;
    esac
}

firewall_mode_command() {
    local mode=$1
    local ports="" assume_yes=0 ssh_port="" backend="auto" value

    shift
    while (($# > 0)); do
        case "$1" in
            --ports|--port|-p)
                ports=${2:-}
                shift 2
                ;;
            --ssh-port)
                ssh_port=${2:-}
                is_service_port "$ssh_port" \
                    || die "--ssh-port 必须是 1-65535 的端口号。"
                shift 2
                ;;
            --yes|-y)
                assume_yes=1
                shift
                ;;
            --backend|--firewall)
                backend=${2:-}
                case "$backend" in
                    auto|ufw|firewalld|nftables|iptables) ;;
                    *) die "--backend 仅支持 auto/ufw/firewalld/nftables/iptables。" ;;
                esac
                shift 2
                ;;
            --help|-h)
                if [[ $mode == "whitelist" ]]; then
                    printf '%s\n' "用法: xns firewall whitelist --ports 80,443 [--backend auto|ufw|firewalld|nftables|iptables] [--ssh-port 22] [--yes]"
                else
                    printf '%s\n' "用法: xns firewall blacklist --ports 52 [--backend auto|ufw|firewalld|nftables|iptables] [--yes]"
                fi
                return 0
                ;;
            *)
                die "未知参数：$1"
                ;;
        esac
    done
    if [[ -z $ports ]]; then
        if [[ ! -r /dev/tty ]]; then
            die "非交互模式请使用 --ports 指定端口。"
        fi
        value=$(read_line "请输入端口（示例 80,443 或 443/tcp,53/udp）: ")
        ports=$value
    fi
    [[ -n $ports ]] || die "端口不能为空。"
    if [[ -n $ssh_port ]]; then
        firewall_apply_policy "$mode" "$ports" "${ssh_port}/tcp" "$assume_yes" "$backend"
    else
        firewall_apply_policy "$mode" "$ports" "" "$assume_yes" "$backend"
    fi
}

firewall_menu() {
    local choice

    require_root
    require_linux_systemd
    while true; do
        firewall_show_status
        log_info "自动优先使用活动的 UFW/firewalld；22/TCP 和当前 SSH 端口始终受保护。"
        printf '\n%s\n' '防火墙与 P2P 防护：'
        printf '%s\n' '  1. 查看入站白名单/黑名单'
        printf '%s\n' '  2. 设置白名单（仅允许指定端口）'
        printf '%s\n' '  3. 设置黑名单（禁止指定端口）'
        printf '%s\n' '  4. 清除入站策略（保留 P2P）'
        printf '%s\n' '  5. BT / P2P 宿主机封禁'
        printf '%s\n' '  6. 清除全部 XNS 防火墙策略'
        printf '%s\n' '  7. 清除 SS2022 中转来源限制'
        printf '%s\n' '  0. 返回主菜单'
        choice=$(read_line "请输入选择 [0-7]: ")
        case "$choice" in
            1) firewall_show_policy_list ;;
            2) firewall_prompt_apply whitelist ;;
            3) firewall_prompt_apply blacklist ;;
            4) firewall_clear_policy 0 ;;
            5) firewall_p2p_menu ;;
            6) firewall_reset_all 0 ;;
            7) firewall_clear_relay_policy 0 ;;
            0|q|Q|exit|quit) return 0 ;;
            *)
                log_warn "请输入正确的数字 [0-7]。"
                continue
                ;;
        esac
        read_line "按回车返回端口策略菜单..." >/dev/null
    done
}

cmd_firewall() {
    local action=${1:-menu}
    local clear_yes=0 reset_all=0
    [[ $# -gt 0 ]] && shift
    case "$action" in
        menu) firewall_menu ;;
        status|show) firewall_show_status ;;
        list|ls) firewall_show_policy_list ;;
        relay|ss2022) firewall_relay_command "$@" ;;
        p2p|bt) firewall_p2p_command "$@" ;;
        whitelist|white|allow-only) firewall_mode_command whitelist "$@" ;;
        blacklist|black|block|deny) firewall_mode_command blacklist "$@" ;;
        clear|restore)
            while (($# > 0)); do
                case "$1" in
                    --yes|-y) clear_yes=1; shift ;;
                    --help|-h)
                        printf '%s\n' "用法: xns firewall clear [--yes]"
                        return 0
                        ;;
                    *) die "未知参数：$1" ;;
                esac
            done
            firewall_clear_policy "$clear_yes"
            ;;
        reset)
            while (($# > 0)); do
                case "$1" in
                    --yes|-y) clear_yes=1; shift ;;
                    --all|-a) reset_all=1; shift ;;
                    --help|-h)
                        printf '%s\n' "用法: xns firewall reset [--all] [--yes]"
                        return 0
                        ;;
                    *) die "未知参数：$1" ;;
                esac
            done
            if ((reset_all == 1)); then
                firewall_reset_all "$clear_yes"
            else
                firewall_clear_policy "$clear_yes"
            fi
            ;;
        help|--help|-h)
            cat <<EOF
用法:
  xns firewall                         打开端口策略菜单
  xns firewall status                  查看当前策略和系统防火墙
  xns firewall list                    只查看白名单/黑名单端口列表
  xns firewall relay status            查看 SS2022 中转来源限制
  xns firewall relay clear [--yes]     清除 SS2022 中转来源限制
  xns firewall relay apply --source IP --port 8388
  xns firewall p2p status              查看 BT/P2P 端口封禁
  xns firewall p2p enable --yes        开启 BT/P2P 端口封禁
  xns firewall p2p disable --yes       关闭 BT/P2P 端口封禁
  xns firewall whitelist --ports PORTS 仅允许指定入站端口
  xns firewall blacklist --ports PORTS 禁止指定入站端口
  xns firewall clear                   清除入站策略并保留 P2P
  xns firewall reset --all             清除本脚本全部防火墙策略

可选参数:
  --backend auto|ufw|firewalld|nftables|iptables
  --yes                               跳过交互确认

端口写法:
  80,443          TCP+UDP 均生效
  80/tcp,53/udp   指定协议
  1000-2000/tcp   指定端口范围

白名单自动保护 22/TCP 和当前 SSH 端口；黑名单不允许包含这些端口。
P2P 默认封禁 ${P2P_DEFAULT_PORTS} 的 OUTPUT/FORWARD 流量。
auto 会优先选择活动的 UFW/firewalld；P2P 在两者未启用时优先使用 nftables。
EOF
            ;;
        *)
            log_error "未知操作：${action}"
            cmd_firewall help
            return 2
            ;;
    esac
}

is_outbound_tag() {
    [[ ${1:-} =~ ^[A-Za-z0-9._-]+$ ]]
}

is_ss2022_method() {
    case "${1:-}" in
        2022-blake3-aes-128-gcm|2022-blake3-aes-256-gcm|2022-blake3-chacha20-poly1305)
            return 0
            ;;
        *) return 1 ;;
    esac
}

ss2022_key_bytes() {
    case "${1:-}" in
        2022-blake3-aes-128-gcm) printf '16' ;;
        2022-blake3-aes-256-gcm|2022-blake3-chacha20-poly1305) printf '32' ;;
        *) return 1 ;;
    esac
}

is_ss2022_password() {
    local password=${1:-} method=${2:-} expected decoded

    expected=$(ss2022_key_bytes "$method") || return 1
    [[ $password =~ ^[A-Za-z0-9+/]+={0,2}$ ]] || return 1
    decoded=$(printf '%s' "$password" | base64 -d 2>/dev/null | wc -c | tr -d ' ')
    [[ $decoded == "$expected" ]]
}

generate_ss2022_password() {
    local method=${1:-$RELAY_DEFAULT_METHOD} bytes

    bytes=$(ss2022_key_bytes "$method") || return 1
    if command -v openssl >/dev/null 2>&1; then
        openssl rand -base64 "$bytes" | tr -d '\r\n'
    else
        head -c "$bytes" /dev/urandom | base64 | tr -d '\r\n'
    fi
}

prompt_secret_value() {
    local __result=$1
    local prompt=$2
    local default_value=${3:-}
    local suffix=": "
    local value=""

    [[ -n $default_value ]] && suffix=" [留空保留]: "
    if [[ -r /dev/tty ]]; then
        IFS= read -r -s -p "${prompt}${suffix}" value </dev/tty
        printf '\n' >&2
    else
        IFS= read -r -s -p "${prompt}${suffix}" value
        printf '\n' >&2
    fi
    [[ -z $value ]] && value=$default_value
    printf -v "$__result" '%s' "$value"
}

detect_public_ipv4() {
    local ip=""
    if command -v curl >/dev/null 2>&1; then
        ip=$(curl -4 -fsS --max-time 10 https://api.ipify.org 2>/dev/null || true)
    elif command -v wget >/dev/null 2>&1; then
        ip=$(wget -4 -qO- --timeout=10 https://api.ipify.org 2>/dev/null || true)
    fi
    is_ipv4 "$ip" && printf '%s' "$ip"
}

load_relay_profile() {
    local path=$1
    [[ -f $path ]] || return 1
    # Profiles are root-managed files written by this script.
    # shellcheck disable=SC1090
    source "$path"
}

relay_tcp_only() {
    local value=${XNS_RELAY_TCP_ONLY:-$RELAY_TCP_ONLY}
    case "$value" in
        1|true|TRUE|yes|YES|tcp|TCP) return 0 ;;
        *) return 1 ;;
    esac
}

relay_ipv4_only() {
    local value=${XNS_RELAY_IPV4_ONLY:-$RELAY_IPV4_ONLY}
    case "$value" in
        1|true|TRUE|yes|YES|ipv4|IPV4) return 0 ;;
        *) return 1 ;;
    esac
}

set_relay_tcp_only() {
    RELAY_TCP_ONLY=$1
    XNS_RELAY_TCP_ONLY=$1
}

set_relay_ipv4_only() {
    RELAY_IPV4_ONLY=$1
    XNS_RELAY_IPV4_ONLY=$1
}

write_relay_profile() {
    local path=$1 role=$2 transit_ip=$3 landing_ip=$4 port=$5 method=$6 password=$7 tag=$8
    local tmp

    mkdir -p "$RELAY_ROOT" || return 1
    chmod 700 "$RELAY_ROOT" || return 1
    tmp=$(mktemp "${RELAY_ROOT}/.relay-profile.XXXXXX") || return 1
    {
        printf 'XNS_RELAY_ROLE=%q\n' "$role"
        printf 'XNS_RELAY_TRANSIT_IP=%q\n' "$transit_ip"
        printf 'XNS_RELAY_LANDING_IP=%q\n' "$landing_ip"
        printf 'XNS_RELAY_SS_PORT=%q\n' "$port"
        printf 'XNS_RELAY_SS_METHOD=%q\n' "$method"
        printf 'XNS_RELAY_SS_PASSWORD=%q\n' "$password"
        printf 'XNS_RELAY_OUTBOUND_TAG=%q\n' "$tag"
        printf 'XNS_RELAY_TCP_ONLY=%q\n' "$(relay_tcp_only && printf '1' || printf '0')"
        printf 'XNS_RELAY_IPV4_ONLY=%q\n' "$(relay_ipv4_only && printf '1' || printf '0')"
        printf 'XNS_RELAY_UPDATED_AT=%q\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    } >"$tmp" || {
        rm -f "$tmp"
        return 1
    }
    chmod 600 "$tmp" || {
        rm -f "$tmp"
        return 1
    }
    mv -f "$tmp" "$path" || {
        rm -f "$tmp"
        return 1
    }
}

relay_outbounds_json() {
    local tag=$1 landing_ip=$2 port=$3 method=$4 password=$5
    local network_line=""

    relay_tcp_only && network_line=$'      "network": "tcp",\n'
    cat <<EOF
[
  {
    "tag": "${tag}",
    "protocol": "shadowsocks",
    "settings": {
      "server": "${landing_ip}",
      "server_port": ${port},
${network_line}      "method": "${method}",
      "password": "${password}"
    }
  }
]
EOF
}

relay_routes_json() {
    local tag=$1
    cat <<EOF
[
  {
    "outbound": "${tag}"
  }
]
EOF
}

make_relay_pair_code() {
    local landing_ip=$1 port=$2 method=$3 password=$4 tag=$5 tcp_only=${6:-0} payload encoded

    if [[ $tcp_only == "1" ]]; then
        payload=$(printf '%s|%s|%s|%s|%s' "$landing_ip" "$port" "$method" "$password" "$tag")
    else
        payload=$(printf '%s|%s|%s|%s|%s|%s' "$landing_ip" "$port" "$method" "$password" "$tag" "$tcp_only")
    fi
    encoded=$(printf '%s' "$payload" | base64 | tr -d '\r\n' | tr '+/' '-_' | tr -d '=')
    printf 'XNS1:%s' "$encoded"
}

decode_relay_pair_code() {
    local code=${1:-} encoded raw padding

    RELAY_PAIR_LANDING_IP=""
    RELAY_PAIR_PORT=""
    RELAY_PAIR_METHOD=""
    RELAY_PAIR_PASSWORD=""
    RELAY_PAIR_TAG=""
    RELAY_PAIR_TCP_ONLY=""
    [[ $code == XNS1:* ]] || return 1
    encoded=${code#XNS1:}
    [[ $encoded =~ ^[A-Za-z0-9_-]+$ ]] || return 1
    encoded=${encoded//-/+}
    encoded=${encoded//_/\/}
    case $((${#encoded} % 4)) in
        0) padding="" ;;
        2) padding="==" ;;
        3) padding="=" ;;
        *) return 1 ;;
    esac
    raw=$(printf '%s%s' "$encoded" "$padding" | base64 -d 2>/dev/null) || return 1
    IFS='|' read -r RELAY_PAIR_LANDING_IP RELAY_PAIR_PORT RELAY_PAIR_METHOD RELAY_PAIR_PASSWORD RELAY_PAIR_TAG RELAY_PAIR_TCP_ONLY <<<"$raw"
    [[ -n $RELAY_PAIR_TCP_ONLY ]] || RELAY_PAIR_TCP_ONLY=1
    is_ipv4 "$RELAY_PAIR_LANDING_IP" \
        && is_service_port "$RELAY_PAIR_PORT" \
        && is_ss2022_method "$RELAY_PAIR_METHOD" \
        && is_ss2022_password "$RELAY_PAIR_PASSWORD" "$RELAY_PAIR_METHOD" \
        && is_outbound_tag "$RELAY_PAIR_TAG" \
        && [[ -z $RELAY_PAIR_TCP_ONLY || $RELAY_PAIR_TCP_ONLY == "0" || $RELAY_PAIR_TCP_ONLY == "1" ]]
}

auto_ss2022_method() {
    if grep -qw aes /proc/cpuinfo 2>/dev/null; then
        printf '2022-blake3-aes-128-gcm'
    else
        printf '2022-blake3-chacha20-poly1305'
    fi
}

print_relay_panel_config() {
    local tag=$1 landing_ip=$2 port=$3 method=$4 password=$5

    log_info "以下 JSON 适用于 sing-box 内核。"
    log_warn "下面的 JSON 含 SS2022 密钥，请只粘贴到自己的 Xboard 面板。"
    printf '\n%s\n' '=== 自定义 Outbounds (JSON) ==='
    relay_outbounds_json "$tag" "$landing_ip" "$port" "$method" "$password"
    printf '\n%s\n' '=== 自定义 Routes (JSON) ==='
    relay_routes_json "$tag"
    printf '\n'
}

test_tcp_endpoint() {
    local ip=$1 port=$2
    is_ipv4 "$ip" && is_service_port "$port" || return 1
    timeout 5 bash -c "cat < /dev/null > /dev/tcp/${ip}/${port}" 2>/dev/null
}

restart_xboard_for_relay() {
    local restart_at
    restart_at=$(date +%s)
    cmd_restart || return 1
    sleep 3
    if journalctl -u "$XBOARD_SERVICE" --since "@${restart_at}" --no-pager 2>/dev/null \
        | grep -q 'outbound not found'; then
        log_error "节点日志仍提示 Outbound 不存在，请检查面板里的 Outbound tag 和 Routes。"
        return 1
    fi
    log_ok "中转配置已生效。"
}

ss2022_binary_present() {
    [[ -x $SS2022_BIN ]]
}

ss2022_installed() {
    [[ -x $SS2022_BIN && -f $SS2022_CONFIG ]]
}

write_ss2022_config() {
    local port=$1 password=$2 method=$3 tmp config_dir mode="tcp_and_udp" server="::"

    relay_tcp_only && mode="tcp_only"
    relay_ipv4_only && server="0.0.0.0"

    config_dir=$(dirname "$SS2022_CONFIG")
    mkdir -p "$config_dir" || return 1
    tmp=$(mktemp "${SS2022_CONFIG}.tmp.XXXXXX") || return 1
    if ! cat >"$tmp" <<EOF
{
  "server": "${server}",
  "server_port": ${port},
  "password": "${password}",
  "method": "${method}",
  "fast_open": false,
  "mode": "${mode}",
  "timeout": 300,
  "no_delay": true,
  "ipv6_first": false
}
EOF
    then
        rm -f "$tmp"
        return 1
    fi
    chmod 644 "$tmp" || {
        rm -f "$tmp"
        return 1
    }
    mv -f "$tmp" "$SS2022_CONFIG" || {
        rm -f "$tmp"
        return 1
    }
}

configure_ss2022_ipv4_only() {
    local config_file=/etc/sysctl.d/99-xns-ss2022-ipv4.conf path value

    if relay_ipv4_only; then
        value=1
        printf '%s\n' \
            'net.ipv6.conf.all.disable_ipv6 = 1' \
            'net.ipv6.conf.default.disable_ipv6 = 1' >"$config_file" || return 1
        chmod 0644 "$config_file" || return 1
    else
        value=0
        rm -f "$config_file"
    fi
    sysctl -w "net.ipv6.conf.all.disable_ipv6=${value}" >/dev/null 2>&1 || true
    sysctl -w "net.ipv6.conf.default.disable_ipv6=${value}" >/dev/null 2>&1 || true
    for path in /proc/sys/net/ipv6/conf/*/disable_ipv6; do
        [[ -w $path ]] || continue
        printf '%s\n' "$value" >"$path" 2>/dev/null || true
    done
}

run_ss2022_installer() {
    local port=$1 password=$2 method=$3 tmp

    ensure_downloader
    tmp=$(mktemp "${TMPDIR:-/tmp}/ss2022-install.XXXXXX") || return 1
    log_info "下载 SS2022 上游安装器..."
    if ! fetch_file "$SS2022_INSTALL_URL" "$tmp"; then
        rm -f "$tmp"
        log_error "下载 SS2022 安装器失败。"
        return 1
    fi
    if ! bash -n "$tmp"; then
        rm -f "$tmp"
        log_error "SS2022 安装器语法校验失败，未执行。"
        return 1
    fi
    # Run the upstream GPLv3 installer as an external tool instead of
    # embedding its source in this script.
    if ! bash "$tmp" --port "$port" --password "$password" --method "$method"; then
        rm -f "$tmp"
        log_error "SS2022 无交互安装失败。"
        return 1
    fi
    rm -f "$tmp"
}

ensure_ss2022_landing() {
    local port=$1 password=$2 method=$3

    if ss2022_binary_present && ! ss2022_installed; then
        log_error "检测到 ${SS2022_BIN}，但缺少 ${SS2022_CONFIG}。请先清理残留安装后重试。"
        return 1
    fi
    if ! ss2022_binary_present; then
        run_ss2022_installer "$port" "$password" "$method" || return 1
    fi
    ss2022_installed || {
        log_error "SS2022 安装后未找到程序或配置文件。"
        return 1
    }
    configure_ss2022_ipv4_only || {
        log_error "配置 SS2022 IPv4-only 网络策略失败。"
        return 1
    }
    write_ss2022_config "$port" "$password" "$method" || {
        log_error "写入 SS2022 配置失败。"
        return 1
    }
    if ! systemctl cat "$SS2022_SERVICE" >/dev/null 2>&1; then
        log_error "未找到 ${SS2022_SERVICE} 服务。"
        return 1
    fi
    systemctl enable "$SS2022_SERVICE" >/dev/null 2>&1 || return 1
    systemctl restart "$SS2022_SERVICE" || return 1
    sleep 2
    systemctl is-active --quiet "$SS2022_SERVICE"
}

ss2022_arch() {
    case "$(uname -m)" in
        x86_64|amd64) printf 'x86_64-unknown-linux-musl' ;;
        aarch64|arm64) printf 'aarch64-unknown-linux-musl' ;;
        armv7l) printf 'armv7-unknown-linux-musleabihf' ;;
        *) return 1 ;;
    esac
}

current_ss2022_version() {
    local output=""
    if [[ -x $SS2022_BIN ]]; then
        output=$("$SS2022_BIN" --version 2>/dev/null | awk '{print $2}')
    fi
    if [[ -z $output && -f $SS2022_VERSION_FILE ]]; then
        output=$(tr -d '[:space:]' <"$SS2022_VERSION_FILE")
    fi
    printf '%s' "$output"
}

latest_ss2022_version() {
    local json="" version=""

    if command -v curl >/dev/null 2>&1; then
        json=$(curl -fsSL --retry 3 --connect-timeout 15 --max-time 60 "$SS2022_RELEASE_API" 2>/dev/null || true)
    elif command -v wget >/dev/null 2>&1; then
        json=$(wget -qO- --timeout=60 "$SS2022_RELEASE_API" 2>/dev/null || true)
    fi
    version=$(printf '%s' "$json" | tr -d '\n' \
        | sed -n 's/.*"tag_name"[[:space:]]*:[[:space:]]*"v\{0,1\}\([^"]*\)".*/\1/p')
    [[ $version =~ ^[0-9][0-9A-Za-z._-]*$ ]] || return 1
    printf '%s' "$version"
}

prepare_ss2022_update() {
    local version=$1 arch=$2 tmpdir archive checksum_file checksum binary

    SS2022_PREPARED_BINARY=""
    SS2022_UPDATE_TMPDIR=""
    tmpdir=$(mktemp -d "${TMPDIR:-/tmp}/xns-ss2022-update.XXXXXX") || return 1
    archive="${tmpdir}/shadowsocks.tar.xz"
    checksum_file="${archive}.sha256"
    if ! fetch_file "https://github.com/shadowsocks/shadowsocks-rust/releases/download/v${version}/shadowsocks-v${version}.${arch}.tar.xz" "$archive"; then
        rm -rf "$tmpdir"
        return 1
    fi
    if ! fetch_file "https://github.com/shadowsocks/shadowsocks-rust/releases/download/v${version}/shadowsocks-v${version}.${arch}.tar.xz.sha256" "$checksum_file"; then
        rm -rf "$tmpdir"
        return 1
    fi
    read -r checksum _ <"$checksum_file" || {
        rm -rf "$tmpdir"
        return 1
    }
    [[ $checksum =~ ^[0-9A-Fa-f]{64}$ ]] || {
        rm -rf "$tmpdir"
        return 1
    }
    if ! printf '%s  %s\n' "$checksum" "$archive" | sha256sum -c - >/dev/null 2>&1; then
        rm -rf "$tmpdir"
        return 1
    fi
    if ! tar -xJf "$archive" -C "$tmpdir" ssserver; then
        rm -rf "$tmpdir"
        return 1
    fi
    binary="${tmpdir}/ssserver"
    [[ -f $binary && ! -L $binary ]] || {
        rm -rf "$tmpdir"
        return 1
    }
    chmod 0755 "$binary" || {
        rm -rf "$tmpdir"
        return 1
    }
    [[ $("$binary" --version 2>/dev/null) == "shadowsocks ${version}" ]] || {
        rm -rf "$tmpdir"
        return 1
    }
    SS2022_PREPARED_BINARY=$binary
    SS2022_UPDATE_TMPDIR=$tmpdir
}

restore_ss2022_binary() {
    local backup=$1
    if [[ -n $backup && -f $backup ]]; then
        install -m 0755 "$backup" "$SS2022_BIN" || return 1
        systemctl restart "$SS2022_SERVICE" >/dev/null 2>&1 || true
    fi
}

update_ss2022_binary() {
    local force=${1:-0} latest current arch backup staged version_tmp

    ss2022_installed || die "SS2022 尚未安装。"
    ensure_downloader
    arch=$(ss2022_arch) || die "当前 CPU 架构不支持自动更新。"
    latest=$(latest_ss2022_version) || die "获取 shadowsocks-rust 最新版本失败。"
    current=$(current_ss2022_version)
    if [[ $current == "$latest" ]] && ((force == 0)); then
        log_ok "SS2022 已是最新版本：${current}"
        return 0
    fi

    log_info "准备更新 SS2022：${current:-unknown} -> ${latest}"
    prepare_ss2022_update "$latest" "$arch" || die "下载或校验 SS2022 新版本失败。"
    backup=$(mktemp "${SS2022_BIN}.backup.XXXXXX") || die "创建 SS2022 备份失败。"
    cp -p "$SS2022_BIN" "$backup" || die "备份 SS2022 二进制失败。"
    staged=$(mktemp "${SS2022_BIN}.new.XXXXXX") || {
        rm -f "$backup"
        die "创建 SS2022 更新文件失败。"
    }
    if ! install -m 0755 "$SS2022_PREPARED_BINARY" "$staged" \
        || ! mv -f "$staged" "$SS2022_BIN"; then
        rm -f "$staged"
        rm -rf "${SS2022_UPDATE_TMPDIR:-}"
        restore_ss2022_binary "$backup"
        rm -f "$backup"
        die "替换 SS2022 二进制失败，已尝试回滚。"
    fi
    mkdir -p "$(dirname "$SS2022_VERSION_FILE")"
    version_tmp=$(mktemp "${SS2022_VERSION_FILE}.new.XXXXXX") || version_tmp=""
    if [[ -n $version_tmp ]]; then
        printf '%s\n' "$latest" >"$version_tmp"
        chmod 0644 "$version_tmp"
        mv -f "$version_tmp" "$SS2022_VERSION_FILE" || true
    fi
    rm -rf "${SS2022_UPDATE_TMPDIR:-}"

    if ! systemctl restart "$SS2022_SERVICE" || ! sleep 2 \
        || ! systemctl is-active --quiet "$SS2022_SERVICE" \
        || [[ $(current_ss2022_version) != "$latest" ]]; then
        restore_ss2022_binary "$backup"
        rm -f "$backup"
        die "SS2022 新版本启动验证失败，已恢复旧版本。"
    fi
    rm -f "$backup"
    log_ok "SS2022 已更新到 ${latest}，原有端口、密钥和防火墙保持不变。"
}

firewall_remove_relay_backend_rules() {
    local backend=$1 transit_ip=${2:-} port=${3:-}

    case "$backend" in
        ufw)
            firewall_remove_ufw_relay_rules || return 1
            firewall_remove_legacy_ufw_relay_rules "$transit_ip" "$port"
            ;;
        firewalld) firewall_remove_firewalld_relay_rules "$transit_ip" "$port" 1 ;;
        *) return 1 ;;
    esac
}

configure_relay_firewall() {
    local transit_ip=$1 port=$2 old_ip=${3:-} old_port=${4:-}
    local protocols="tcp" transport="TCP" backend ssh_specs
    local previous_backend="" previous_ip="" previous_port=""

    if ! relay_tcp_only; then
        protocols="tcp,udp"
        transport="TCP+UDP"
    fi
    backend=$(firewall_detect_relay_backend) || {
        log_warn "未检测到可用的 UFW/firewalld，无法建立脚本管理的中转来源限制。"
        return 1
    }
    case "$backend" in
        ufw|firewalld) ;;
        *)
            log_warn "当前防火墙后端 ${backend} 暂不支持中转来源限制；请切换到 UFW/firewalld。"
            return 1
            ;;
    esac
    ssh_specs=$(detect_ssh_port_specs) || ssh_specs="22/tcp"

    if firewall_load_relay_policy; then
        previous_backend=$XNS_RELAY_FIREWALL_BACKEND
        previous_ip=$XNS_RELAY_FIREWALL_TRANSIT_IP
        previous_port=$XNS_RELAY_FIREWALL_PORT
    fi
    [[ -n $previous_ip ]] || previous_ip=$old_ip
    [[ -n $previous_port ]] || previous_port=$old_port

    if [[ -n $previous_backend && $previous_backend != "$backend" ]]; then
        firewall_remove_relay_backend_rules "$previous_backend" "$previous_ip" "$previous_port" \
            || { log_warn "清理旧后端 ${previous_backend} 的中转规则失败。"; return 1; }
        previous_ip=""
        previous_port=""
    fi

    case "$backend" in
        ufw)
            firewall_apply_ufw_relay_rules "$transit_ip" "$port" "$protocols" "$ssh_specs" \
                || return 1
            firewall_remove_legacy_ufw_relay_rules "$transit_ip" "$port" "$ssh_specs"
            if [[ -n $previous_ip && -n $previous_port ]]; then
                firewall_remove_legacy_ufw_relay_rules \
                    "$previous_ip" "$previous_port" "$ssh_specs"
            fi
            ;;
        firewalld)
            firewall_apply_firewalld_relay_rules "$transit_ip" "$port" "$protocols" \
                "$previous_ip" "$previous_port" || return 1
            ;;
    esac
    firewall_write_relay_policy "$backend" "$transit_ip" "$port" "$protocols" "$ssh_specs" \
        || return 1
    log_ok "${backend} 已通过 xns firewall 管理中转规则：${port}/${transport} 仅允许 ${transit_ip}；SSH ${ssh_specs}。"
}

cmd_relay_landing() {
    local transit_ip="" landing_ip="" port="" method="" password="" tag="$RELAY_DEFAULT_TAG"
    local update_binary=0 old_transit_ip="" old_port="" pair_code transport="TCP+UDP"

    require_root
    require_linux_systemd
    check_platform
    if load_relay_profile "$RELAY_LANDING_PROFILE"; then
        transit_ip=${XNS_RELAY_TRANSIT_IP:-}
        landing_ip=${XNS_RELAY_LANDING_IP:-}
        port=${XNS_RELAY_SS_PORT:-}
        method=${XNS_RELAY_SS_METHOD:-}
        password=${XNS_RELAY_SS_PASSWORD:-}
        tag=${XNS_RELAY_OUTBOUND_TAG:-$RELAY_DEFAULT_TAG}
    fi
    old_transit_ip=$transit_ip
    old_port=$port

    while (($# > 0)); do
        case "$1" in
            --transit-ip|--allow-from)
                transit_ip=${2:-}
                shift 2
                ;;
            --landing-ip|--server-ip)
                landing_ip=${2:-}
                shift 2
                ;;
            --port)
                port=${2:-}
                shift 2
                ;;
            --method)
                method=${2:-}
                shift 2
                ;;
            --password)
                password=${2:-}
                shift 2
                ;;
            --tag)
                tag=${2:-}
                shift 2
                ;;
            --tcp-only)
                set_relay_tcp_only 1
                shift
                ;;
            --udp|--tcp-and-udp)
                set_relay_tcp_only 0
                shift
                ;;
            --ipv4-only)
                set_relay_ipv4_only 1
                shift
                ;;
            --dual|--ipv6)
                set_relay_ipv4_only 0
                shift
                ;;
            --update)
                update_binary=1
                shift
                ;;
            --help|-h)
                printf '%s\n' "用法: xns relay landing [--transit-ip IP] [--port 8388] [--method METHOD] [--password KEY] [--tcp-only|--udp] [--ipv4-only|--dual] [--update]"
                return 0
                ;;
            *)
                die "未知参数：$1"
                ;;
        esac
    done

    if [[ -z $transit_ip ]]; then
        prompt_value transit_ip "中转机公网 IPv4（只允许它访问落地端口）" "$transit_ip"
    fi
    is_ipv4 "$transit_ip" || die "中转机 IP 无效：${transit_ip}"
    port=${port:-$RELAY_DEFAULT_PORT}
    is_service_port "$port" || die "端口必须在 1-65535 之间。"
    if [[ -z $method ]]; then
        method=$(auto_ss2022_method)
    fi
    is_ss2022_method "$method" || die "不支持的 SS2022 加密方式：${method}"

    if [[ -z $password ]]; then
        password=$(generate_ss2022_password "$method") || die "生成 SS2022 密钥失败。"
    fi
    is_ss2022_password "$password" "$method" || die "SS2022 密钥格式或长度不符合 ${method}。"

    if [[ -z $landing_ip ]]; then
        landing_ip=$(detect_public_ipv4)
    fi
    if [[ -z $landing_ip ]]; then
        prompt_value landing_ip "落地机公网 IPv4" ""
    fi
    is_ipv4 "$landing_ip" || die "落地机 IP 无效：${landing_ip}"
    is_outbound_tag "$tag" || die "Outbound tag 只能包含字母、数字、点、下划线和短横线。"

    relay_tcp_only && transport="TCP"
    log_info "落地配置：${landing_ip}:${port}/${transport}，来源仅允许 ${transit_ip}"

    ensure_ss2022_landing "$port" "$password" "$method" || die "SS2022 落地服务安装失败。"
    if ((update_binary == 1)); then
        update_ss2022_binary 0 || die "SS2022 更新失败。"
    fi
    configure_relay_firewall "$transit_ip" "$port" "$old_transit_ip" "$old_port" \
        || log_warn "本机防火墙未自动配置，请检查云安全组和系统防火墙。"
    write_relay_profile "$RELAY_LANDING_PROFILE" landing "$transit_ip" "$landing_ip" "$port" "$method" "$password" "$tag" \
        || die "保存落地配置失败。"

    log_ok "SS2022 已启动并设置为开机自启。"
    log_info "云厂商安全组仍需放行：来源 ${transit_ip} -> ${transport} ${port}。"
    pair_code=$(make_relay_pair_code "$landing_ip" "$port" "$method" "$password" "$tag" \
        "$(relay_tcp_only && printf '1' || printf '0')")
    log_warn "配对码包含 SS2022 密钥，请只粘贴到自己的中转机，不要公开分享。"
    printf '\n%s\n' '落地配对码（只复制下面一行）：'
    printf '%s\n\n' "$pair_code"
    printf '%s\n' '在中转机运行 xns，选择 15，并粘贴上面的配对码。'
}

cmd_relay_update() {
    local force=0 assume_yes=0

    require_root
    require_linux_systemd
    while (($# > 0)); do
        case "$1" in
            --force)
                force=1
                shift
                ;;
            --yes|-y)
                assume_yes=1
                shift
                ;;
            --help|-h)
                printf '%s\n' "用法: xns relay update [--force] [--yes]"
                return 0
                ;;
            *)
                die "未知参数：$1"
                ;;
        esac
    done
    ss2022_installed || die "SS2022 尚未安装，请先运行 xns relay landing。"
    if ((assume_yes == 0)); then
        confirm "更新 shadowsocks-rust 并重启 SS2022 服务" "y" || return 0
    fi
    update_ss2022_binary "$force"
}

cmd_relay_transit() {
    local transit_ip="" landing_ip="" port="" method="" password="" tag="$RELAY_DEFAULT_TAG"
    local force=0 restart_mode="ask" pair_code="" manual_values=0 tcp_mode_explicit=0

    require_root
    require_linux_systemd
    if load_relay_profile "$RELAY_TRANSIT_PROFILE"; then
        transit_ip=${XNS_RELAY_TRANSIT_IP:-}
        landing_ip=${XNS_RELAY_LANDING_IP:-}
        port=${XNS_RELAY_SS_PORT:-}
        method=${XNS_RELAY_SS_METHOD:-}
        password=${XNS_RELAY_SS_PASSWORD:-}
        tag=${XNS_RELAY_OUTBOUND_TAG:-$RELAY_DEFAULT_TAG}
    fi

    while (($# > 0)); do
        case "$1" in
            --pair)
                pair_code=${2:-}
                shift 2
                ;;
            --landing-ip|--server-ip)
                landing_ip=${2:-}
                manual_values=1
                shift 2
                ;;
            --port)
                port=${2:-}
                manual_values=1
                shift 2
                ;;
            --method)
                method=${2:-}
                manual_values=1
                shift 2
                ;;
            --password)
                password=${2:-}
                manual_values=1
                shift 2
                ;;
            --tag)
                tag=${2:-}
                manual_values=1
                shift 2
                ;;
            --tcp-only)
                set_relay_tcp_only 1
                tcp_mode_explicit=1
                shift
                ;;
            --udp|--tcp-and-udp)
                set_relay_tcp_only 0
                tcp_mode_explicit=1
                shift
                ;;
            --force)
                force=1
                shift
                ;;
            --restart)
                restart_mode="yes"
                shift
                ;;
            --no-restart)
                restart_mode="no"
                shift
                ;;
            --help|-h)
                printf '%s\n' "用法: xns relay transit [--pair CODE] [--landing-ip IP] [--port 8388] [--method METHOD] [--password KEY] [--tag TAG] [--tcp-only|--udp] [--restart|--no-restart]"
                return 0
                ;;
            *)
                die "未知参数：$1"
                ;;
        esac
    done

    if [[ -z $pair_code && $manual_values -eq 0 && -r /dev/tty ]]; then
        prompt_value pair_code "落地配对码（直接粘贴；留空沿用上次配置）" ""
    fi
    if [[ -n $pair_code ]]; then
        decode_relay_pair_code "$pair_code" || die "落地配对码无效。"
        landing_ip=$RELAY_PAIR_LANDING_IP
        port=$RELAY_PAIR_PORT
        method=$RELAY_PAIR_METHOD
        password=$RELAY_PAIR_PASSWORD
        tag=$RELAY_PAIR_TAG
        if ((tcp_mode_explicit == 0)) && [[ -n $RELAY_PAIR_TCP_ONLY ]]; then
            set_relay_tcp_only "$RELAY_PAIR_TCP_ONLY"
        fi
    fi
    if [[ -z $landing_ip ]]; then
        prompt_value landing_ip "落地机公网 IPv4" ""
    fi
    is_ipv4 "$landing_ip" || die "落地机 IP 无效：${landing_ip}"
    if [[ -z $port ]]; then
        prompt_value port "SS2022 端口" "$RELAY_DEFAULT_PORT"
    fi
    is_service_port "$port" || die "端口必须在 1-65535 之间。"
    if [[ -z $method ]]; then
        method=$(auto_ss2022_method)
    fi
    is_ss2022_method "$method" || die "不支持的 SS2022 加密方式：${method}"
    if [[ -z $password ]]; then
        prompt_secret_value password "SS2022 密钥" "$password"
    fi
    is_ss2022_password "$password" "$method" || die "SS2022 密钥格式或长度不符合 ${method}。"
    if [[ -z $tag ]]; then
        prompt_value tag "Outbound tag" "$RELAY_DEFAULT_TAG"
    fi
    is_outbound_tag "$tag" || die "Outbound tag 只能包含字母、数字、点、下划线和短横线。"

    if test_tcp_endpoint "$landing_ip" "$port"; then
        log_ok "落地端口 ${landing_ip}:${port} 可达。"
    else
        log_warn "无法连接落地端口 ${landing_ip}:${port}，请检查云安全组和落地防火墙。"
        if ((force == 0)); then
            confirm "仍然生成面板配置" "n" || return 0
        fi
    fi

    transit_ip=$(detect_public_ipv4)
    write_relay_profile "$RELAY_TRANSIT_PROFILE" transit "$transit_ip" "$landing_ip" "$port" "$method" "$password" "$tag" \
        || die "保存中转配置失败。"
    print_relay_panel_config "$tag" "$landing_ip" "$port" "$method" "$password"

    if xboard_installed; then
        log_warn "sing-box 热更新通常不会重新加载新增 Outbound，需要在面板保存后重启 Xboard-Node。"
        if [[ $restart_mode == "yes" ]]; then
            restart_xboard_for_relay
        elif [[ $restart_mode == "ask" ]] && confirm "已在面板保存并提交，现在重启 Xboard-Node" "y"; then
            restart_xboard_for_relay
        else
            log_info "完成面板保存后运行 xns restart 使配置生效。"
        fi
    fi
}

cmd_relay_show() {
    local role=""

    if load_relay_profile "$RELAY_LANDING_PROFILE"; then
        role=${XNS_RELAY_ROLE:-landing}
    elif load_relay_profile "$RELAY_TRANSIT_PROFILE"; then
        role=${XNS_RELAY_ROLE:-transit}
    else
        log_warn "尚未找到中转配置，请先运行 xns relay landing 或 xns relay transit。"
        return 1
    fi
    is_ipv4 "${XNS_RELAY_LANDING_IP:-}" || die "已保存的落地 IP 无效。"
    is_service_port "${XNS_RELAY_SS_PORT:-}" || die "已保存的端口无效。"
    is_ss2022_method "${XNS_RELAY_SS_METHOD:-}" || die "已保存的加密方式无效。"
    is_ss2022_password "${XNS_RELAY_SS_PASSWORD:-}" "${XNS_RELAY_SS_METHOD:-}" \
        || die "已保存的 SS2022 密钥无效。"
    is_outbound_tag "${XNS_RELAY_OUTBOUND_TAG:-}" || die "已保存的 Outbound tag 无效。"

    log_info "配置角色：${role}，更新时间：${XNS_RELAY_UPDATED_AT:-unknown}"
    print_relay_panel_config "${XNS_RELAY_OUTBOUND_TAG}" "${XNS_RELAY_LANDING_IP}" \
        "${XNS_RELAY_SS_PORT}" "${XNS_RELAY_SS_METHOD}" "${XNS_RELAY_SS_PASSWORD}"
}

cmd_relay() {
    local action=${1:-help}
    [[ $# -gt 0 ]] && shift
    case "$action" in
        landing) cmd_relay_landing "$@" ;;
        update) cmd_relay_update "$@" ;;
        transit) cmd_relay_transit "$@" ;;
        show|json) cmd_relay_show "$@" ;;
        help|--help|-h)
            cat <<EOF
用法:
  xns relay landing [选项]   在落地机安装 SS2022 并输出配对码
  xns relay transit [选项]   在中转机粘贴配对码、检测落地并输出面板 JSON
  xns relay update           更新 shadowsocks-rust，保留现有配置
  xns relay show             查看已保存的 JSON

落地机常用参数:
  --transit-ip IP            允许访问 SS2022 的中转机公网 IP
  --port 8388                SS2022 端口
  --method METHOD            AES-128-GCM 或 ChaCha20-Poly1305
  --password KEY             指定现有 SS2022 密钥
  --tcp-only                 仅 TCP（默认）
  --udp                      开启 TCP+UDP
  --ipv4-only                仅 IPv4（默认，关闭系统 IPv6 出站）
  --dual                     恢复 IPv4 + IPv6
  --update                   同时更新 shadowsocks-rust

中转机常用参数:
  --pair CODE                直接传入落地配对码
  --landing-ip IP            落地机公网 IP
  --port 8388                SS2022 端口
  --password KEY             SS2022 密钥
  --tag landing-ss2022       Outbound tag
  --tcp-only                 面板 outbound 仅启用 TCP（默认）
  --udp                      面板 outbound 启用 TCP+UDP
  --restart                  输出后立即重启 Xboard-Node
  --no-restart               不重启 Xboard-Node
EOF
            ;;
        *)
            show_usage
            return 2
            ;;
    esac
}

prepare_sni_check() {
    local cache_dir cache_file meta_file tmp help_output cached_help remote_hash

    ensure_downloader >&2
    cache_dir="${UPSTREAM_CACHE_ROOT}/vps-linux-tuning"
    cache_file="${cache_dir}/sni-check.sh"
    meta_file="${cache_dir}/sni-check.meta"
    mkdir -p "$cache_dir" || return 2
    chmod 0700 "$UPSTREAM_CACHE_ROOT" "$cache_dir" 2>/dev/null || true
    tmp=$(mktemp "${cache_dir}/.sni-check.XXXXXX") || return 2
    log_info "同步上游 REALITY 检测脚本..." >&2
    if fetch_file "$(cache_bust_url "$SNI_CHECK_URL")" "$tmp"; then
        help_output=$(bash "$tmp" --help 2>&1) || help_output=""
        remote_hash=$(file_sha256 "$tmp" 2>/dev/null || true)
        if bash -n "$tmp" \
            && grep -q -- '--best' <<<"$help_output" \
            && grep -q -- '<domain>' <<<"$help_output" \
            && [[ -n $remote_hash ]] \
            && chmod 0600 "$tmp" \
            && mv -f "$tmp" "$cache_file"; then
            {
                printf 'XNS_SNI_SOURCE=%q\n' "$SNI_CHECK_URL"
                printf 'XNS_SNI_SHA256=%q\n' "$remote_hash"
                printf 'XNS_SNI_FETCHED_AT=%q\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
            } >"$meta_file"
            chmod 0600 "$meta_file" 2>/dev/null || true
            printf '%s' "$cache_file"
            return 0
        fi
        log_warn "上游 REALITY 检测脚本校验失败，尝试使用缓存。" >&2
        rm -f "$tmp"
    fi
    rm -f "$tmp"
    if [[ -s $cache_file ]] && bash -n "$cache_file" >/dev/null 2>&1; then
        cached_help=$(bash "$cache_file" --help 2>&1) || cached_help=""
        if grep -q -- '--best' <<<"$cached_help" \
            && grep -q -- '<domain>' <<<"$cached_help"; then
            log_warn "上游暂时不可用，使用已校验缓存：${cache_file}" >&2
            printf '%s' "$cache_file"
            return 0
        fi
    fi
    log_error "下载或校验 REALITY 检测脚本失败，且没有可用缓存。" >&2
    return 2
}

sni_require_python() {
    command -v python3 >/dev/null 2>&1 || {
        log_error "缺少 python3。Debian/Ubuntu 可执行：apt-get install -y python3 ca-certificates" >&2
        return 2
    }
}

sni_run_domain() {
    local domain=$1 script

    [[ -n $domain ]] || {
        log_error "域名不能为空。" >&2
        return 2
    }
    sni_require_python || return
    script=$(prepare_sni_check) || return
    bash "$script" "$domain"
}

sni_run_best() {
    local script

    sni_require_python || return
    script=$(prepare_sni_check) || return
    bash "$script" --best
}

sni_run_interactive() {
    local script

    sni_require_python || return
    script=$(prepare_sni_check) || return
    bash "$script"
}

cmd_sni_menu() {
    local choice domain

    while true; do
        printf '\n%s\n' 'REALITY 域名检测（只读）：'
        printf '%s\n' '  1. 9 大地区池交互测速'
        printf '%s\n' '  2. 四重体检指定域名'
        printf '%s\n' '  3. 输出当前最低延迟域名'
        printf '%s\n' '  0. 返回主菜单'
        choice=$(read_line "请输入选择 [0-3]: ")
        case "$choice" in
            1) sni_run_interactive ;;
            2)
                domain=$(read_line "请输入要检测的域名: ")
                sni_run_domain "$domain"
                ;;
            3) sni_run_best ;;
            0|q|Q|exit|quit) return 0 ;;
            *) log_warn "请输入正确的数字 [0-3]。" ;;
        esac
        read_line "按回车返回 REALITY 检测菜单..." >/dev/null
    done
}

cmd_sni() {
    local action=${1:-menu} domain

    [[ $# -gt 0 ]] && shift
    case "$action" in
        menu) cmd_sni_menu ;;
        best|--best) sni_run_best ;;
        check|domain)
            domain=${1:-}
            [[ -n $domain ]] || die "请提供要检测的域名。"
            sni_run_domain "$domain"
            ;;
        interactive|run) sni_run_interactive ;;
        help|--help|-h)
            cat <<EOF
用法:
  xns sni                         打开 REALITY 域名检测菜单
  xns sni check DOMAIN            直接执行四重体检
  xns sni --best                  只输出最低延迟域名

退出码:
  0  域名体检通过
  1  上游域名体检返回告警
  2  下载、依赖或接口检查失败
EOF
            ;;
        -*)
            die "未知参数：${action}"
            ;;
        *)
            sni_run_domain "$action"
            ;;
    esac
}

cmd_tcp_tune() {
    local tmp result

    require_root
    require_linux_systemd
    ensure_downloader
    tmp=$(mktemp "${TMPDIR:-/tmp}/xns-tcpfit.XXXXXX") || die "创建 TCP 调优临时文件失败。"
    log_info "下载 TCP 调优脚本：${TCPFIT_URL}"
    if ! fetch_file "$TCPFIT_URL" "$tmp"; then
        rm -f "$tmp"
        die "下载 TCP 调优脚本失败。"
    fi
    if ! bash -n "$tmp"; then
        rm -f "$tmp"
        die "TCP 调优脚本语法校验失败，未执行。"
    fi
    log_info "启动 tcpfit 交互界面..."
    bash "$tmp" "$@"
    result=$?
    rm -f "$tmp"
    return "$result"
}

cmd_update_script() {
    local current pending source_url
    require_root
    ensure_downloader
    current=$(readlink -f "${BASH_SOURCE[0]}")
    pending=$(mktemp "${current}.update.XXXXXX") || return 1
    source_url="${SCRIPT_RAW_BASE}/Xboard-Node-Script.sh?ts=$(date +%s)"

    if ! fetch_file "$source_url" "$pending"; then
        rm -f "$pending"
        die "下载管理脚本失败。"
    fi
    if ! bash -n "$pending"; then
        rm -f "$pending"
        die "新脚本语法校验失败，当前脚本未改动。"
    fi
    if ! chmod 0755 "$pending" || ! mv -f "$pending" "$current"; then
        rm -f "$pending"
        die "替换管理脚本失败。"
    fi
    SCRIPT_RELOAD_PATH=$current
    log_ok "管理脚本已更新。"
}

show_status_line() {
    if ! xboard_installed; then
        printf '状态: %b未安装%b\n' "$RED" "$PLAIN"
        return
    fi
    if service_active "$XBOARD_SERVICE"; then
        printf '状态: %b运行中%b\n' "$GREEN" "$PLAIN"
    else
        printf '状态: %b已停止%b\n' "$YELLOW" "$PLAIN"
    fi
    if service_enabled "$XBOARD_SERVICE"; then
        printf '开机自启: %b是%b\n' "$GREEN" "$PLAIN"
    else
        printf '开机自启: %b否%b\n' "$RED" "$PLAIN"
    fi
}

show_menu() {
    printf '\n'
    printf '  %b%s%b  %bv%s%b\n' "$GREEN" "$SCRIPT_NAME" "$PLAIN" "$YELLOW" "$SCRIPT_VERSION" "$PLAIN"
    printf '%s\n' '------------------------------------------------------------'
    printf '  %b1.%b 启动 Xboard-Node        xns start\n' "$GREEN" "$PLAIN"
    printf '  %b2.%b 停止 Xboard-Node        xns stop\n' "$GREEN" "$PLAIN"
    printf '  %b3.%b 重启 Xboard-Node        xns restart\n' "$GREEN" "$PLAIN"
    printf '  %b4.%b 查看状态                xns status\n' "$GREEN" "$PLAIN"
    printf '  %b5.%b 查看日志                xns log\n' "$GREEN" "$PLAIN"
    printf '%s\n' '------------------------------------------------------------'
    printf '  %b6.%b 安装/重新配置           xns install\n' "$GREEN" "$PLAIN"
    printf '  %b7.%b 升级 Xboard-Node        xns update\n' "$GREEN" "$PLAIN"
    printf '  %b8.%b 卸载 Xboard-Node        xns uninstall\n' "$GREEN" "$PLAIN"
    printf '%s\n' '------------------------------------------------------------'
    printf '  %b9.%b 设置开机自启            xns enable\n' "$GREEN" "$PLAIN"
    printf '  %b10.%b 取消开机自启           xns disable\n' "$GREEN" "$PLAIN"
    printf '  %b11.%b 查看版本               xns version\n' "$GREEN" "$PLAIN"
    printf '  %b12.%b 健康检查               xns health\n' "$GREEN" "$PLAIN"
    printf '  %b13.%b 实例列表               xns list\n' "$GREEN" "$PLAIN"
    printf '%s\n' '------------------------------------------------------------'
    printf '  %b14.%b 搭建 SS2022 落地       xns relay landing\n' "$GREEN" "$PLAIN"
    printf '  %b15.%b 验证中转并生成配置     xns relay transit\n' "$GREEN" "$PLAIN"
    printf '  %b16.%b 更新 SS2022            xns relay update\n' "$GREEN" "$PLAIN"
    printf '  %b17.%b 更新管理脚本           xns update-script\n' "$GREEN" "$PLAIN"
    printf '  %b18.%b TCP 调优               xns tcp\n' "$GREEN" "$PLAIN"
    printf '  %b19.%b 防火墙 / P2P 防护       xns firewall\n' "$GREEN" "$PLAIN"
    printf '  %b20.%b REALITY 域名检测       xns sni\n' "$GREEN" "$PLAIN"
    printf '  %b21.%b IPv4 / 网络出站策略    xns ipv4\n' "$GREEN" "$PLAIN"
    printf '  %b22.%b 退出\n' "$GREEN" "$PLAIN"
    printf '%s\n' '------------------------------------------------------------'
    show_status_line
    printf '\n'
}

menu_loop() {
    local choice
    require_root
    require_linux_systemd

    while true; do
        show_menu
        choice=$(read_line "请输入选择 [1-22]: ")
        case "$choice" in
            1) cmd_start ;;
            2) cmd_stop ;;
            3) cmd_restart ;;
            4) cmd_status ;;
            5) cmd_log ;;
            6) cmd_install ;;
            7) cmd_update ;;
            8) cmd_uninstall ;;
            9) cmd_enable ;;
            10) cmd_disable ;;
            11) cmd_version ;;
            12) cmd_health ;;
            13) cmd_list ;;
            14) cmd_relay_landing ;;
            15) cmd_relay_transit ;;
            16) cmd_relay_update ;;
            17) cmd_update_script ;;
            18) cmd_tcp_tune ;;
            19) cmd_firewall ;;
            20) cmd_sni ;;
            21) cmd_ipv4 ;;
            22|q|Q|exit|quit) exit 0 ;;
            *) log_warn "请输入正确的数字 [1-22]。" ;;
        esac
        if [[ -n ${SCRIPT_RELOAD_PATH:-} ]]; then
            log_info "正在重新载入新版本..."
            exec bash "$SCRIPT_RELOAD_PATH"
        fi
        read_line "按回车返回主菜单..." >/dev/null
    done
}

show_usage() {
    cat <<EOF
${SCRIPT_NAME} v${SCRIPT_VERSION}

用法:
  xns                         打开管理菜单
  xns install                 安装或重新配置
  xns update                  升级 Xboard-Node
  xns uninstall               卸载 Xboard-Node
  xns start|stop|restart|status|log
  xns enable|disable
  xns version                 查看版本
  xns health                  健康检查
  xns list                    查看 xbctl 实例
  xns relay landing           搭建 SS2022 落地
  xns relay transit           检测落地并生成面板配置
  xns relay update            更新 shadowsocks-rust
  xns relay show              查看已保存的配置
  xns tcp                     TCP 调优（tcpfit）
  xns sni                     REALITY 域名检测
  xns sni --best              只输出最低延迟域名
  xns firewall                防火墙、端口策略和 P2P 防护
  xns bt                      快捷进入 BT/P2P 防护
  xns ipv4 status|on|off      查看或切换 IPv4-only 出站策略
  xns update-script           更新管理脚本
EOF
}

main() {
    local action=${1:-menu}
    [[ $# -gt 0 ]] && shift

    case "$action" in
        menu) menu_loop ;;
        install) cmd_install ;;
        update) cmd_update ;;
        uninstall) cmd_uninstall ;;
        start) cmd_start ;;
        stop) cmd_stop ;;
        restart) cmd_restart ;;
        status) cmd_status ;;
        log|logs) cmd_log ;;
        enable) cmd_enable ;;
        disable) cmd_disable ;;
        version|-v|--version) cmd_version ;;
        health) cmd_health ;;
        list) cmd_list "$@" ;;
        relay) cmd_relay "$@" ;;
        tcp) cmd_tcp_tune "$@" ;;
        sni|reality) cmd_sni "$@" ;;
        firewall) cmd_firewall "$@" ;;
        bt|p2p) cmd_bt "$@" ;;
        ipv4|network) cmd_ipv4 "$@" ;;
        1) cmd_start ;;
        2) cmd_stop ;;
        3) cmd_restart ;;
        4) cmd_status ;;
        5) cmd_log ;;
        6) cmd_install ;;
        7) cmd_update ;;
        8) cmd_uninstall ;;
        9) cmd_enable ;;
        10) cmd_disable ;;
        11) cmd_version ;;
        12) cmd_health ;;
        13) cmd_list "$@" ;;
        14) cmd_relay_landing ;;
        15) cmd_relay_transit ;;
        16) cmd_relay_update ;;
        17) cmd_update_script ;;
        18) cmd_tcp_tune "$@" ;;
        19) cmd_firewall "$@" ;;
        20) cmd_sni "$@" ;;
        21) cmd_ipv4 "$@" ;;
        22) exit 0 ;;
        update-script) cmd_update_script ;;
        help|--help|-h) show_usage ;;
        *) show_usage; exit 2 ;;
    esac
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    main "$@"
fi
