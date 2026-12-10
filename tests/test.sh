#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
SCRIPT="${ROOT_DIR}/Xboard-Node-Script.sh"
INSTALL_SCRIPT="${ROOT_DIR}/install.sh"
TEST_ROOT=$(mktemp -d "${TMPDIR:-/tmp}/xboard-node-script-test.XXXXXX")
SYSTEMCTL_RESULT=0
SYSTEMCTL_LOG="${TEST_ROOT}/systemctl.log"

cleanup() {
    rm -rf "$TEST_ROOT"
}
trap cleanup EXIT

fail() {
    printf '[FAIL] %s\n' "$*" >&2
    exit 1
}

bash -n "$SCRIPT" || fail "Xboard-Node-Script.sh syntax"
bash -n "$INSTALL_SCRIPT" || fail "install.sh syntax"

export XBOARD_ROOT="${TEST_ROOT}/xboard"
export XBOARD_CONFIG="${XBOARD_ROOT}/config.yml"
export XBOARD_SERVICE="xboard-node.service"
export XBOARD_RELAY_ROOT="${TEST_ROOT}/relay"
export XBOARD_SS2022_VERSION_FILE="${TEST_ROOT}/ss-rust-version"
export XBOARD_SS2022_CONFIG="${TEST_ROOT}/ss-rust/config.json"
export XBOARD_FIREWALL_ROOT="${TEST_ROOT}/firewall"
export XBOARD_FIREWALL_SERVICE_FILE="${TEST_ROOT}/xns-firewall.service"
export XBOARD_UPSTREAM_CACHE_ROOT="${TEST_ROOT}/upstream"

# shellcheck disable=SC1090
source "$SCRIPT"

require_root() { :; }
require_linux_systemd() { :; }
check_platform() { :; }
# shellcheck disable=SC2317 # Invoked indirectly by the sourced script.
xboard_installed() { return 0; }

systemctl() {
    printf '%s\n' "$*" >>"$SYSTEMCTL_LOG"
    return "$SYSTEMCTL_RESULT"
}

[[ $(normalize_panel_url import.example.com/) == "https://import.example.com" ]] || fail "panel URL normalization"
is_positive_int 4 || fail "positive integer"
if is_positive_int 0; then fail "zero should not be a positive integer"; fi
is_port 65535 || fail "max port"
is_port 0 || fail "zero port"
if is_port 65536; then fail "port above max"; fi
if is_port abc; then fail "non-numeric port"; fi
if is_port 999999999999999999999999; then fail "oversized port"; fi
is_ipv4 203.0.113.10 || fail "valid IPv4"
if is_ipv4 203.0.113.256; then fail "IPv4 octet above 255"; fi
if is_ipv4 203.0.113; then fail "incomplete IPv4"; fi
is_service_port 1 || fail "port 1"
if is_service_port 0; then fail "port 0 should not be accepted"; fi
[[ $(normalize_port_specs '80,443/tcp,53/udp') == "80/tcp,80/udp,443/tcp,53/udp" ]] \
    || fail "normalize port specs"
[[ $(normalize_port_specs '80 80') == "80/tcp,80/udp" ]] \
    || fail "deduplicate port specs"
[[ $(normalize_port_specs '1000-2000/tcp') == "1000-2000/tcp" ]] \
    || fail "port range normalization"
[[ $(merge_port_specs '22/tcp,80/tcp' '22/tcp,80/udp') == "22/tcp,80/tcp,80/udp" ]] \
    || fail "merge port specs"
if normalize_port_specs '0'; then fail "zero port spec accepted"; fi
if normalize_port_specs '2000-1000/tcp'; then fail "reverse port range accepted"; fi
if normalize_port_specs '80/icmp'; then fail "invalid port protocol accepted"; fi
port_specs_overlap '20-30/tcp' '22/tcp' || fail "overlapping TCP port range"
if port_specs_overlap '20-30/tcp' '22/udp'; then fail "protocol mismatch counted as overlap"; fi
ssh_specs=$(SSH_CONNECTION='198.51.100.10 40000 203.0.113.10 2222' \
    detect_ssh_port_specs)
grep -q '2222/tcp' <<<"$ssh_specs" || fail "SSH connection port detection"
grep -q '22/tcp' <<<"$ssh_specs" || fail "port 22 SSH protection"
port_specs_overlap "$(normalize_port_specs '22')" "$ssh_specs" \
    || fail "blacklist port 22 should overlap SSH protection"
whitelist_rules=$(firewall_rules_text whitelist '22/tcp,80/tcp,80/udp') \
    || fail "generate whitelist rules"
grep -q 'priority -250' <<<"$whitelist_rules" || fail "whitelist priority"
grep -q 'tcp dport 80 accept' <<<"$whitelist_rules" || fail "whitelist TCP rule"
grep -q 'udp dport 80 accept' <<<"$whitelist_rules" || fail "whitelist UDP rule"
grep -q 'counter drop' <<<"$whitelist_rules" || fail "whitelist default deny"
blacklist_rules=$(firewall_rules_text blacklist '52/tcp,52/udp') \
    || fail "generate blacklist rules"
grep -q 'tcp dport 52 drop' <<<"$blacklist_rules" || fail "blacklist TCP rule"
grep -q 'udp dport 52 drop' <<<"$blacklist_rules" || fail "blacklist UDP rule"
ufw_block=$(firewall_ufw_block_text whitelist '22/tcp,80/tcp' ufw-before-input) \
    || fail "generate UFW block"
grep -q -- "-A ufw-before-input -j ${UFW_CHAIN_NAME}" <<<"$ufw_block" || fail "UFW input jump"
grep -q -- "-A ${UFW_CHAIN_NAME} -p tcp --dport 80 -j ACCEPT" <<<"$ufw_block" \
    || fail "UFW whitelist rule"
grep -q -- "-A ${UFW_CHAIN_NAME} -j DROP" <<<"$ufw_block" || fail "UFW default drop"
ufw_source="${TEST_ROOT}/ufw-before.rules"
ufw_candidate="${TEST_ROOT}/ufw-before.candidate"
ufw_rules_file="${TEST_ROOT}/ufw-block.txt"
cat >"$ufw_source" <<'EOF'
*filter
:ufw-before-input - [0:0]
# End required lines
COMMIT
EOF
printf '%s\n' "$ufw_block" >"$ufw_rules_file"
firewall_insert_ufw_block "$ufw_source" "$ufw_rules_file" "$ufw_candidate" \
    || fail "insert UFW managed block"
grep -A2 '^# End required lines$' "$ufw_candidate" | grep -q "^:${UFW_CHAIN_NAME}" \
    || fail "UFW chain declaration position"
grep -q -- "-A ufw-before-input -j ${UFW_CHAIN_NAME}" "$ufw_candidate" \
    || fail "UFW jump insertion"
firewall_remove_ufw_block "$ufw_candidate" "${TEST_ROOT}/ufw-before.cleared"
if grep -q 'XNS_PORT' "${TEST_ROOT}/ufw-before.cleared"; then
    fail "UFW managed block cleanup"
fi
ufw_relay=$(firewall_ufw_relay_text 198.51.100.20 8388 tcp '22/tcp,861/tcp' ufw-before-input 1) \
    || fail "generate UFW relay block"
grep -q -- ":${UFW_RELAY_CHAIN_NAME} - \[0:0\]" <<<"$ufw_relay" \
    || fail "UFW relay chain declaration"
grep -q -- "-A ${UFW_RELAY_CHAIN_NAME} -s 198.51.100.20 -p tcp --dport 8388 -j ACCEPT" <<<"$ufw_relay" \
    || fail "UFW relay source rule"
grep -q -- "-A ${UFW_RELAY_CHAIN_NAME} -p tcp --dport 861 -j ACCEPT" <<<"$ufw_relay" \
    || fail "UFW relay SSH rule"
grep -q -- "-A ${UFW_RELAY_CHAIN_NAME} -p tcp --dport 8388 -j DROP" <<<"$ufw_relay" \
    || fail "UFW relay source fallback drop"
printf '%s\n' "$ufw_relay" >"${TEST_ROOT}/ufw-relay-block.txt"
firewall_insert_ufw_relay_block "$ufw_source" "${TEST_ROOT}/ufw-relay-block.txt" \
    "${TEST_ROOT}/ufw-relay.candidate" || fail "insert UFW relay block"
grep -A2 '^# End required lines$' "${TEST_ROOT}/ufw-relay.candidate" \
    | grep -q "^:${UFW_RELAY_CHAIN_NAME}" || fail "UFW relay chain position"
firewall_remove_ufw_relay_block "${TEST_ROOT}/ufw-relay.candidate" \
    "${TEST_ROOT}/ufw-relay.cleared"
if grep -q 'XNS RELAY' "${TEST_ROOT}/ufw-relay.cleared"; then
    fail "UFW relay block cleanup"
fi
ufw_legacy_log="${TEST_ROOT}/ufw-legacy.log"
ufw() { printf '%s\n' "$*" >>"$ufw_legacy_log"; }
firewall_remove_legacy_ufw_relay_rules 198.51.100.20 8388 '22/tcp,861/tcp' \
    || fail "remove legacy UFW relay rules"
grep -q 'from 198.51.100.20.*8388.*tcp' "$ufw_legacy_log" \
    || fail "legacy UFW relay source cleanup"
grep -q 'delete allow 861/tcp' "$ufw_legacy_log" \
    || fail "legacy UFW SSH cleanup"
unset -f ufw
ufw_preserve_log="${TEST_ROOT}/ufw-preserve.log"
ufw() { printf '%s\n' "$*" >>"$ufw_preserve_log"; }
firewall_preserve_ufw_ssh_rules '22/tcp,861/tcp' \
    || fail "preserve UFW SSH rules"
grep -q 'allow 22/tcp' "$ufw_preserve_log" \
    || fail "UFW SSH preserve port 22"
grep -q 'allow 861/tcp' "$ufw_preserve_log" \
    || fail "UFW SSH preserve current port"
unset -f ufw
firewalld_rules=$(firewall_firewalld_rich_rules_text whitelist '22/tcp,80/tcp') \
    || fail "generate firewalld rules"
grep -q 'priority="-31999".*port port="80".*protocol="tcp" accept' <<<"$firewalld_rules" \
    || fail "firewalld whitelist rule"
grep -q 'priority="-31998".*family="ipv6".*drop' <<<"$firewalld_rules" \
    || fail "firewalld default drop"
firewalld_relay_rule=$(firewall_firewalld_relay_rule_text 198.51.100.20 8388 tcp) \
    || fail "generate firewalld relay rule"
grep -q 'priority="-32000".*source address="198.51.100.20".*port="8388".*tcp.*accept' \
    <<<"$firewalld_relay_rule" || fail "firewalld relay rule"
firewalld_relay_drop=$(firewall_firewalld_relay_drop_rule_text 198.51.100.20 8388 tcp) \
    || fail "generate firewalld relay drop rule"
grep -q 'priority="-32001".*port="8388".*tcp.*drop' \
    <<<"$firewalld_relay_drop" || fail "firewalld relay fallback drop"
firewalld_legacy_log="${TEST_ROOT}/firewalld-legacy.log"
firewall-cmd() {
    case "$*" in
        "--get-default-zone") printf '%s\n' "public" ;;
        "--permanent --zone=public --list-rich-rules")
            printf '%s\n' \
                'rule family=ipv4 source address=198.51.100.20 port port=8388 protocol=tcp accept'
            ;;
        "--permanent --zone=public --remove-rich-rule="*)
            printf '%s\n' "$*" >>"$firewalld_legacy_log"
            ;;
        "--reload") return 0 ;;
        *) return 1 ;;
    esac
}
firewall_remove_firewalld_relay_rules 198.51.100.20 8388 1 \
    || fail "remove legacy firewalld relay rule"
grep -q 'source address=198.51.100.20.*port port=8388.*protocol=tcp' \
    "$firewalld_legacy_log" || fail "legacy firewalld relay cleanup"
unset -f firewall-cmd
mkdir -p "${TEST_ROOT}/fakebin"
cat >"${TEST_ROOT}/fakebin/firewall-cmd" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "${FAKE_FIREWALLD_VERSION:-2.1.1}"
EOF
cat >"${TEST_ROOT}/fakebin/ufw" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF
chmod 0755 "${TEST_ROOT}/fakebin/firewall-cmd"
chmod 0755 "${TEST_ROOT}/fakebin/ufw"
PATH="${TEST_ROOT}/fakebin:${PATH}" firewall_firewalld_priority_supported \
    || fail "modern firewalld priority support"
FAKE_FIREWALLD_VERSION="0.8.2" PATH="${TEST_ROOT}/fakebin:${PATH}" \
    firewall_firewalld_priority_supported \
    && fail "legacy firewalld priority should be rejected"
if (
    PATH="${TEST_ROOT}/fakebin:${PATH}"
    firewall_apply_policy blacklist '22' "" 1 ufw
) >/dev/null 2>&1; then
    fail "blacklist accepted protected port 22"
fi
iptables_helper=$(firewall_iptables_helper_text whitelist '22/tcp,80/tcp') \
    || fail "generate iptables helper"
bash -n <<<"$iptables_helper" || fail "iptables helper syntax"
grep -q -- '-I INPUT 1 -j XNS_PORTS' <<<"$iptables_helper" \
    || fail "iptables input jump"
grep -q -- '-A XNS_PORTS -p tcp --dport 80 -j ACCEPT' <<<"$iptables_helper" \
    || fail "iptables whitelist rule"
is_outbound_tag landing-ss2022 || fail "valid outbound tag"
if is_outbound_tag 'landing ss2022'; then fail "outbound tag with space"; fi
is_ss2022_method 2022-blake3-aes-128-gcm || fail "AES-128 method"
is_ss2022_password 'Q2XjcK9PCzYTNZ2hTTPiEQ==' 2022-blake3-aes-128-gcm \
    || fail "valid AES-128 key"
is_ss2022_password 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=' 2022-blake3-chacha20-poly1305 \
    || fail "valid ChaCha key"
if is_ss2022_password 'bad-key' 2022-blake3-aes-128-gcm; then
    fail "invalid key should be rejected"
fi
is_ss2022_method "$(auto_ss2022_method)" || fail "automatic SS2022 method"

write_ss2022_config 8388 'Q2XjcK9PCzYTNZ2hTTPiEQ==' 2022-blake3-aes-128-gcm \
    || fail "write SS2022 config"
python3 - "$XBOARD_SS2022_CONFIG" <<'PY' || fail "SS2022 config JSON"
import json
import sys

with open(sys.argv[1], encoding="utf-8") as handle:
    config = json.load(handle)
assert config["server_port"] == 8388
assert config["server"] == "0.0.0.0"
assert config["method"] == "2022-blake3-aes-128-gcm"
assert config["mode"] == "tcp_only"
assert config["ipv6_first"] is False
PY
set_relay_tcp_only 0
set_relay_ipv4_only 0
write_ss2022_config 8388 'Q2XjcK9PCzYTNZ2hTTPiEQ==' 2022-blake3-aes-128-gcm \
    || fail "write dual-stack UDP SS2022 config"
python3 - "$XBOARD_SS2022_CONFIG" <<'PY' || fail "SS2022 dual-stack config JSON"
import json
import sys

with open(sys.argv[1], encoding="utf-8") as handle:
    config = json.load(handle)
assert config["server"] == "::"
assert config["mode"] == "tcp_and_udp"
PY
set_relay_tcp_only 1
set_relay_ipv4_only 1

relay_outbounds=$(relay_outbounds_json landing-ss2022 203.0.113.10 8388 \
    2022-blake3-aes-128-gcm 'Q2XjcK9PCzYTNZ2hTTPiEQ==')
grep -q '"tag": "landing-ss2022"' <<<"$relay_outbounds" || fail "relay outbound tag"
grep -q '"server_port": 8388' <<<"$relay_outbounds" || fail "relay outbound port"
grep -q '"network": "tcp"' <<<"$relay_outbounds" || fail "relay outbound TCP-only"
relay_routes=$(relay_routes_json landing-ss2022)
grep -q '"outbound": "landing-ss2022"' <<<"$relay_routes" || fail "relay route"
pair_code=$(make_relay_pair_code 203.0.113.10 8388 \
    2022-blake3-aes-128-gcm 'Q2XjcK9PCzYTNZ2hTTPiEQ==' landing-ss2022)
[[ $pair_code == XNS1:* ]] || fail "relay pair prefix"
decode_relay_pair_code "$pair_code" || fail "decode relay pair"
[[ $RELAY_PAIR_LANDING_IP == "203.0.113.10" ]] || fail "relay pair IP"
[[ $RELAY_PAIR_PORT == "8388" ]] || fail "relay pair port"
[[ $RELAY_PAIR_TAG == "landing-ss2022" ]] || fail "relay pair tag"
pair_code_tcp=$(make_relay_pair_code 203.0.113.10 8388 \
    2022-blake3-aes-128-gcm 'Q2XjcK9PCzYTNZ2hTTPiEQ==' landing-ss2022 1)
decode_relay_pair_code "$pair_code_tcp" || fail "decode TCP-only relay pair"
[[ $RELAY_PAIR_TCP_ONLY == "1" ]] || fail "relay pair TCP-only flag"
pair_tcp_fields=$(python3 - "$pair_code_tcp" <<'PY'
import base64
import sys

payload = sys.argv[1].split(":", 1)[1]
payload += "=" * (-len(payload) % 4)
print(len(base64.urlsafe_b64decode(payload).decode().split("|")))
PY
)
[[ $pair_tcp_fields == "5" ]] || fail "TCP pair code should remain five fields"
if decode_relay_pair_code 'XNS1:not-valid'; then fail "invalid relay pair accepted"; fi

write_relay_profile "${XBOARD_RELAY_ROOT}/landing.env" landing \
    198.51.100.20 203.0.113.10 8388 2022-blake3-aes-128-gcm \
    'Q2XjcK9PCzYTNZ2hTTPiEQ==' landing-ss2022 \
    || fail "write relay profile"
[[ $(stat -c '%a' "${XBOARD_RELAY_ROOT}/landing.env") == "600" ]] \
    || fail "relay profile permissions"
relay_show_output=$(cmd_relay_show 2>/dev/null) || fail "relay show"
grep -q '"server": "203.0.113.10"' <<<"$relay_show_output" || fail "relay show server"
relay_help_output=$(cmd_relay help) || fail "relay help"
grep -q 'xns relay update' <<<"$relay_help_output" || fail "relay update help"
[[ -n $(ss2022_arch) ]] || fail "SS2022 architecture mapping"

tcpfit_url_file="${TEST_ROOT}/tcpfit-url"
fetch_file() {
    local url=$1 output=$2
    printf '%s\n' "$url" >"$tcpfit_url_file"
    printf '%s\n' '#!/usr/bin/env bash' 'printf "%s\n" "$1"' >"$output"
}
tcpfit_output=$(cmd_tcp_tune probe) || fail "TCP tuning wrapper"
[[ $(tail -n 1 <<<"$tcpfit_output") == "probe" ]] || fail "TCP tuning arguments"
[[ $(cat "$tcpfit_url_file") == "https://raw.githubusercontent.com/Kylin010/tcpfit/main/tcpfit.sh" ]] \
    || fail "TCP tuning URL"

sni_url_file="${TEST_ROOT}/sni-url"
fetch_file() {
    local url=$1 output=$2
    printf '%s\n' "$url" >"$sni_url_file"
    cat >"$output" <<'EOF'
#!/usr/bin/env bash
case "${1:-}" in
    --help)
        printf '%s\n' 'usage: sni-check.sh <domain>' '  --best'
        ;;
    --best)
        printf '%s\n' 'addons.mozilla.org'
        ;;
    warn.example)
        printf '%s\n' 'WARN|test'
        exit 1
        ;;
    *)
        printf 'checked:%s\n' "${1:-}"
        ;;
esac
EOF
}
sni_best=$(cmd_sni --best 2>"${TEST_ROOT}/sni-stderr") || fail "SNI best"
[[ $sni_best == "addons.mozilla.org" ]] || fail "SNI best output is not clean"
grep -q '^https://raw.githubusercontent.com/CatEacc/vps-linux-tuning/main/sni-check.sh?' \
    "$sni_url_file" || fail "SNI source URL"
[[ -s "${XBOARD_UPSTREAM_CACHE_ROOT}/vps-linux-tuning/sni-check.sh" ]] \
    || fail "SNI script cache"
sni_domain=$(cmd_sni addons.mozilla.org 2>/dev/null) || fail "SNI domain check"
[[ $sni_domain == "checked:addons.mozilla.org" ]] || fail "SNI domain arguments"
if cmd_sni warn.example >/dev/null 2>&1; then
    fail "SNI warning exit code"
fi
fetch_file() {
    printf '%s\n' 'not a valid script' >"$2"
}
sni_cached=$(cmd_sni --best 2>/dev/null) || fail "SNI broken-upstream cache fallback"
[[ $sni_cached == "addons.mozilla.org" ]] || fail "SNI cache fallback output"

ufw_p2p=$(firewall_ufw_p2p_text "$P2P_DEFAULT_PORTS")
grep -q -- "-A ufw-before-output -j XNS_P2P" <<<"$ufw_p2p" \
    || fail "UFW P2P output jump"
grep -q -- "-A ufw-before-forward -j XNS_P2P" <<<"$ufw_p2p" \
    || fail "UFW P2P forward jump"
grep -q -- '-p tcp --dport 6881:6999 -j DROP' <<<"$ufw_p2p" \
    || fail "UFW P2P TCP range"
ufw6_p2p=$(firewall_ufw_p2p_text "$P2P_DEFAULT_PORTS" ufw6-before-output ufw6-before-forward)
grep -q -- "-A ufw6-before-output -j XNS_P2P" <<<"$ufw6_p2p" \
    || fail "UFW IPv6 P2P output jump"

nft_p2p=$(firewall_rules_text "" "" "$P2P_DEFAULT_PORTS") || fail "NFT P2P rules"
grep -q 'chain output' <<<"$nft_p2p" || fail "NFT P2P output chain"
grep -q 'chain forward' <<<"$nft_p2p" || fail "NFT P2P forward chain"
grep -q 'udp dport 51413 counter drop' <<<"$nft_p2p" \
    || fail "NFT P2P port rule"

iptables_p2p=$(firewall_iptables_helper_text "" "" "$P2P_DEFAULT_PORTS") \
    || fail "iptables P2P helper"
bash -n <<<"$iptables_p2p" || fail "iptables P2P helper syntax"
grep -q -- '-I OUTPUT 1 -j XNS_P2P' <<<"$iptables_p2p" \
    || fail "iptables P2P output jump"
grep -q -- '-I FORWARD 1 -j XNS_P2P' <<<"$iptables_p2p" \
    || fail "iptables P2P forward jump"

mkdir -p "$XBOARD_FIREWALL_ROOT"
cat >"${XBOARD_FIREWALL_ROOT}/p2p.conf" <<'EOF'
XNS_P2P_ENABLED=1
XNS_P2P_BACKEND='nftables'
XNS_P2P_PORTS='6881-6999/tcp,51413/udp'
XNS_P2P_UPDATED_AT='2026-12-04T00:00:00Z'
EOF
firewall_load_p2p_policy || fail "load P2P policy"
[[ $XNS_P2P_BACKEND == "nftables" ]] || fail "P2P backend state"
[[ $XNS_P2P_PORTS == "6881-6999/tcp,51413/udp" ]] || fail "P2P ports state"
rm -f "${XBOARD_FIREWALL_ROOT}/p2p.conf"

nft() {
    case "$*" in
        "list chain inet xns_ports output"|"list chain inet xns_ports forward")
            printf '%s\n' 'tcp dport 51413 counter packets 1 bytes 40 drop'
            ;;
        *) return 1 ;;
    esac
}
firewall_nft_p2p_active || fail "nft P2P active detection"
nft() {
    case "$*" in
        "list chain inet xns_ports output"|"list chain inet xns_ports forward")
            printf '%s\n' 'tcp dport 51413 counter packets 0 bytes 0 accept'
            ;;
        *) return 1 ;;
    esac
}
if firewall_nft_p2p_active; then
    fail "nft P2P active without DROP"
fi
unset -f nft

firewall-cmd() {
    if [[ $* == "--direct --get-all-rules" ]]; then
        cat <<'EOF'
ipv4 filter XNS_P2P 0 -p tcp --dport 51413 -j DROP
ipv4 filter OUTPUT 0 -j XNS_P2P
ipv4 filter FORWARD 0 -j XNS_P2P
ipv6 filter XNS_P2P 0 -p tcp --dport 51413 -j DROP
ipv6 filter OUTPUT 0 -j XNS_P2P
ipv6 filter FORWARD 0 -j XNS_P2P
EOF
        return 0
    fi
    return 1
}
firewall_firewalld_p2p_active || fail "firewalld P2P active detection"
unset -f firewall-cmd

firewall_help_output=$(cmd_firewall help) || fail "firewall help"
grep -q 'xns firewall whitelist' <<<"$firewall_help_output" || fail "firewall whitelist help"
grep -q 'xns firewall blacklist' <<<"$firewall_help_output" || fail "firewall blacklist help"
grep -q 'xns firewall list' <<<"$firewall_help_output" || fail "firewall list help"
grep -q 'xns firewall p2p enable' <<<"$firewall_help_output" || fail "firewall P2P help"
grep -q 'xns firewall relay status' <<<"$firewall_help_output" || fail "firewall relay help"
grep -q -- '--backend' <<<"$firewall_help_output" || fail "firewall backend help"
numeric_firewall_help=$(main 19 help) || fail "numeric firewall shortcut"
grep -q 'xns firewall clear' <<<"$numeric_firewall_help" || fail "numeric firewall output"
numeric_sni_help=$(main 20 help) || fail "numeric SNI shortcut"
grep -q 'xns sni --best' <<<"$numeric_sni_help" || fail "numeric SNI output"
numeric_ipv4_help=$(main 21 help) || fail "numeric IPv4 shortcut"
grep -q 'xns ipv4 status' <<<"$numeric_ipv4_help" || fail "numeric IPv4 output"

mkdir -p "$XBOARD_FIREWALL_ROOT"
cat >"${XBOARD_FIREWALL_ROOT}/policy.conf" <<'EOF'
XNS_FIREWALL_BACKEND='ufw'
XNS_FIREWALL_MODE='whitelist'
XNS_FIREWALL_PORTS='80/tcp,22/tcp'
XNS_FIREWALL_SSH_PORTS='22/tcp'
XNS_FIREWALL_UPDATED_AT='2026-11-25T00:00:00Z'
EOF
policy_list=$(firewall_show_policy_list) || fail "firewall policy list"
grep -q '80/tcp' <<<"$policy_list" || fail "policy list application port"
grep -q '22/tcp.*SSH 保护' <<<"$policy_list" || fail "policy list SSH protection"
rm -f "${XBOARD_FIREWALL_ROOT}/policy.conf"

cat >"${XBOARD_FIREWALL_ROOT}/relay.conf" <<'EOF'
XNS_RELAY_FIREWALL_ENABLED=1
XNS_RELAY_FIREWALL_BACKEND='ufw'
XNS_RELAY_FIREWALL_TRANSIT_IP='198.51.100.20'
XNS_RELAY_FIREWALL_PORT='8388'
XNS_RELAY_FIREWALL_PROTOCOLS='tcp'
XNS_RELAY_FIREWALL_SSH_PORTS='22/tcp,861/tcp'
XNS_RELAY_FIREWALL_UPDATED_AT='2026-12-09T00:00:00Z'
EOF
firewall_load_relay_policy || fail "load relay firewall policy"
relay_status=$(firewall_show_relay_status) || fail "show relay firewall status"
grep -q '8388/TCP' <<<"$relay_status" || fail "relay firewall status port"
grep -q '861/tcp' <<<"$relay_status" || fail "relay firewall status SSH"
rm -f "${XBOARD_FIREWALL_ROOT}/relay.conf"

mkdir -p "$XBOARD_ROOT"
cat >"$XBOARD_CONFIG" <<'EOF'
instances:
  - id: test
    panel:
      url: https://panel.example.com
    kernel:
      type: singbox
      log_level: warn
EOF
xboard_apply_custom_config_path "$XBOARD_CONFIG" "${TEST_ROOT}/config.ipv4.yml" \
    || fail "apply IPv4 custom config path"
grep -q "custom_config: ${XBOARD_IPV4_CONFIG}" "${TEST_ROOT}/config.ipv4.yml" \
    || fail "IPv4 custom config insertion"
xboard_remove_custom_config_path "${TEST_ROOT}/config.ipv4.yml" \
    "${TEST_ROOT}/config.dual.yml" || fail "remove IPv4 custom config path"
if grep -q "custom_config: ${XBOARD_IPV4_CONFIG}" "${TEST_ROOT}/config.dual.yml"; then
    fail "IPv4 custom config cleanup"
fi
cat >"${TEST_ROOT}/config.no-kernel.yml" <<'EOF'
instances:
  - id: test
    panel:
      url: https://panel.example.com
EOF
if xboard_apply_custom_config_path "${TEST_ROOT}/config.no-kernel.yml" \
    "${TEST_ROOT}/config.no-kernel.out" >/dev/null 2>&1; then
    fail "IPv4 custom config accepted missing kernel block"
fi

node_summary=$(printf '%s\n' \
    'machine: starting node 9 (vless/🇭🇰香港测试)' \
    'machine: starting node 10 (trojan/测试节点)' | extract_node_summaries)
grep -qx 'node_id=9 protocol=vless' <<<"$node_summary" || fail "vless node summary"
grep -qx 'node_id=10 protocol=trojan' <<<"$node_summary" || fail "trojan node summary"

listener_summary=$(printf '%s\n' \
    '[vless:9011] started, 1 users' \
    '[trojan:9443] started, 1 users' | extract_listener_summaries)
grep -qx 'vless:9011' <<<"$listener_summary" || fail "vless listener summary"
grep -qx 'trojan:9443' <<<"$listener_summary" || fail "trojan listener summary"

printf '%s\n' 'ERROR machine instance exited with error' | runtime_log_has_fatal_error \
    || fail "machine fatal runtime error not detected"
printf '%s\n' 'machine nodes status 403' | runtime_log_has_fatal_error \
    || fail "machine 403 error not detected"
if printf '%s\n' 'INFO service started' | runtime_log_has_fatal_error; then
    fail "normal startup log marked fatal"
fi

for command_name in cmd_start cmd_stop cmd_enable cmd_disable; do
    SYSTEMCTL_RESULT=1
    if "$command_name" >/dev/null 2>&1; then
        fail "${command_name} should fail when systemctl fails"
    fi
done

wait_for_health() { return 0; }
SYSTEMCTL_RESULT=1
if cmd_restart >/dev/null 2>&1; then
    fail "cmd_restart should fail when systemctl restart fails"
fi

cat >"$XBOARD_CONFIG" <<EOF
instances:
  - id: test
    kernel:
      type: singbox
      log_level: warn
      custom_config: ${XBOARD_IPV4_CONFIG}
EOF
printf '%s\n' '{"old":true}' >"$XBOARD_IPV4_CONFIG"
printf '%s\n' "XNS_NETWORK_POLICY='ipv4'" >"$XBOARD_NETWORK_POLICY_FILE"
if xboard_enable_ipv4 1 >/dev/null 2>&1; then
    fail "IPv4 re-enable should fail when restart fails"
fi
grep -q "custom_config: ${XBOARD_IPV4_CONFIG}" "$XBOARD_CONFIG" \
    || fail "IPv4 rollback lost custom_config reference"
grep -q '"old":true' "$XBOARD_IPV4_CONFIG" \
    || fail "IPv4 rollback deleted or replaced prior custom config"
grep -q "XNS_NETWORK_POLICY='ipv4'" "$XBOARD_NETWORK_POLICY_FILE" \
    || fail "IPv4 rollback lost prior network policy"

current_health_port() { printf '65530'; }
curl() { return 1; }
if cmd_health >/dev/null 2>&1; then
    fail "cmd_health should fail when curl fails"
fi

# The menu must only expose the commands that still exist.
menu_output=$(show_menu)
grep -q '14.*relay landing' <<<"$menu_output" || fail "relay landing menu item missing"
grep -q '15.*relay transit' <<<"$menu_output" || fail "relay transit menu item missing"
grep -q '16.*relay update' <<<"$menu_output" || fail "relay update menu item missing"
grep -q '17.*update-script' <<<"$menu_output" || fail "update-script menu item missing"
grep -q '18.*TCP 调优' <<<"$menu_output" || fail "TCP menu item missing"
grep -q '19.*firewall' <<<"$menu_output" || fail "firewall menu item missing"
grep -q '20.*sni' <<<"$menu_output" || fail "SNI menu item missing"
grep -q '21.*IPv4' <<<"$menu_output" || fail "IPv4 menu item missing"
grep -q '22.*退出' <<<"$menu_output" || fail "exit menu item missing"

help_output=$(bash "$SCRIPT" help)
grep -q 'update-script' <<<"$help_output" || fail "update-script help entry missing"
grep -q 'xns relay' <<<"$help_output" || fail "relay help entry missing"
grep -q 'xns tcp' <<<"$help_output" || fail "TCP help entry missing"
grep -q 'xns sni' <<<"$help_output" || fail "SNI help entry missing"
grep -q 'xns firewall' <<<"$help_output" || fail "firewall help entry missing"
grep -q 'xns ipv4' <<<"$help_output" || fail "IPv4 help entry missing"

# Installation still invokes the official installer with the selected mode.
install_args=""
prompt_value() {
    case "$2" in
        "面板地址") printf -v "$1" '%s' "import.example.com" ;;
        "Machine ID") printf -v "$1" '%s' "4" ;;
        "Machine Token") printf -v "$1" '%s' "token" ;;
        "内核 (singbox/xray)") printf -v "$1" '%s' "singbox" ;;
        "健康检查端口") printf -v "$1" '%s' "65530" ;;
        "网络策略") printf -v "$1" '%s' "1" ;;
        *) return 1 ;;
    esac
}
choose_mode() { printf -v "$1" '%s' "machine"; }
run_official_installer() { install_args="$*"; return 0; }
start_xboard() { return 0; }
xboard_enable_ipv4() { ipv4_policy_applied=1; ipv4_policy_arg=${1:-}; return 0; }
xboard_disable_ipv4() { return 0; }
xboard_installed() { return 1; }
cmd_install >/dev/null || fail "cmd_install failed with mocked installer"
grep -q -- '--mode machine' <<<"$install_args" || fail "install mode missing"
grep -q -- '--machine-id 4' <<<"$install_args" || fail "machine id missing"
grep -q -- '--health-port 65530' <<<"$install_args" || fail "health port missing"
[[ ${ipv4_policy_applied:-0} == "1" ]] || fail "install did not apply IPv4 policy"
[[ ${ipv4_policy_arg:-} == "1" ]] || fail "install skipped IPv4 restart validation"

printf '[PASS] all tests passed\n'
