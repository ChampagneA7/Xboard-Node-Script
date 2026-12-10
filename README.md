# Xboard-Node-Script

`Xboard-Node-Script` 是一个专注于 Xboard-Node 日常管理的菜单式命令脚本，主命令为 `xns`。

命名含义：

```text
x = Xboard
n = Node
s = Script
```

脚本负责 Xboard-Node 的安装、升级、服务控制和状态检查，并提供 TCP 调优、REALITY 域名检测、防火墙/P2P 防护和可选的 SS2022 中转流程。

## 安装

```bash
curl -fsSL https://raw.githubusercontent.com/ChampagneA7/Xboard-Node-Script/main/install.sh | sudo bash
```

安装后运行：

```bash
xns
```

也可以使用完整名称：

```bash
Xboard-Node-Script
```

## 菜单

```text
1.  启动 Xboard-Node        xns start
2.  停止 Xboard-Node        xns stop
3.  重启 Xboard-Node        xns restart
4.  查看状态                xns status
5.  查看日志                xns log
6.  安装/重新配置           xns install
7.  升级 Xboard-Node        xns update
8.  卸载 Xboard-Node        xns uninstall
9.  设置开机自启            xns enable
10. 取消开机自启            xns disable
11. 查看版本                xns version
12. 健康检查                xns health
13. 实例列表                xns list
14. 搭建 SS2022 落地       xns relay landing
15. 验证中转并生成配置     xns relay transit
16. 更新 SS2022            xns relay update
17. 更新管理脚本            xns update-script
18. TCP 调优               xns tcp
19. 防火墙 / P2P 防护       xns firewall
20. REALITY 域名检测       xns sni
21. IPv4 / 网络出站策略    xns ipv4
22. 退出
```

菜单编号也可以直接作为命令使用，例如 `xns 18`、`xns 19`、`xns 20`、`xns 21`。

## IPv4 出站策略

安装时会询问使用仅 IPv4 还是 IPv4 + IPv6 双栈，默认选择仅 IPv4。脚本会为 sing-box 写入本地 DNS 配置：

```text
/etc/xboard-node/singbox-ipv4.json
```

该配置使用 `ipv4_only` DNS 策略，避免 VPS 没有可用 IPv6 时仍尝试 AAAA 连接，导致延迟测试或应用连接超时。

安装后可以随时通过菜单 `21` 或命令切换：

```bash
xns ipv4 status
xns ipv4 on
xns ipv4 off
```

`xns ipv4 on` 只影响 sing-box 内核；如果检测到现有 `custom_config` 指向其他文件，脚本会拒绝覆盖。

## TCP 调优

```bash
xns tcp
```

脚本会下载并校验 `Kylin010/tcpfit` 的 `tcpfit.sh`，随后进入其交互式调优菜单。上游脚本可执行检测、调优、限速、状态查看和回滚；TCP 参数修改前，请先确认机器用途和现有网络策略。

上游地址可通过环境变量覆盖：

```bash
export XBOARD_TCPFIT_URL="https://example.com/tcpfit.sh"
```

## REALITY 域名检测

```bash
xns sni
```

菜单提供地区池测速、自定义域名四重体检，以及只输出最低延迟域名的模式。脚本每次运行都会从 `CatEacc/vps-linux-tuning` 获取最新版本，先执行语法和接口检查，再运行。

```bash
# 直接体检，0 通过，1 告警，2 下载或依赖错误
xns sni addons.mozilla.org
xns sni check addons.mozilla.org

# 只输出域名，适合脚本赋值
BEST_SNI=$(xns sni --best)
```

`--best` 的下载和缓存提示全部写入 stderr，stdout 只保留域名。最近一次通过校验的版本缓存在：

```text
/var/cache/xboard-node-script/upstream/vps-linux-tuning/sni-check.sh
```

上游暂时不可用时会回退到该缓存。可通过环境变量覆盖来源：

```bash
export XBOARD_SNI_CHECK_URL="https://example.com/sni-check.sh"
export XBOARD_UPSTREAM_CACHE_ROOT="/var/cache/xboard-node-script/upstream"
```

## 防火墙与 P2P

```bash
xns firewall
```

防火墙菜单统一管理入站端口白名单、黑名单和 BT/P2P 出站封禁，支持 UFW、firewalld、nftables 和 iptables。P2P 不再使用独立的上游防火墙链，而是与入站策略共用状态、后端和清理流程。

入站策略：

- UFW：写入 `before.rules` / `before6.rules` 的高优先级 `XNS_UFW_PORTS` 链。
- firewalld：使用高优先级 rich rule，需要 firewalld 0.9 及以上。
- nftables：使用 `inet xns_ports` 表的 `input` 链。
- iptables：使用 `XNS_PORTS` 链。

P2P 策略：

- nftables：在同一 `inet xns_ports` 表中增加 `output` 和 `forward` 链。
- iptables：在同一个持久化辅助脚本中增加 `XNS_P2P` 链。
- UFW：在 `before.rules` / `before6.rules` 中增加持久化 `XNS_P2P` 链，UFW reload 后仍然存在。
- firewalld：使用永久 direct rule，作用于 IPv4/IPv6 的 `OUTPUT` 和 `FORWARD`。

默认封禁：

```text
6881-6999/tcp
6881-6999/udp
51413/tcp
51413/udp
```

如果 UFW 和 firewalld 都未启用，P2P 自动优先使用 nftables，不会为了开启 P2P 而顺带启用 UFW。

常用命令：

```bash
xns firewall status
xns firewall list
xns firewall whitelist --ports 80,443
xns firewall blacklist --ports 52
xns firewall p2p status
xns firewall p2p enable --yes
xns firewall p2p disable --yes
xns firewall clear
xns firewall reset --all

# 快捷别名
xns bt
```

`xns firewall clear` 只清除入站白名单/黑名单，并保留 P2P 封禁。`xns firewall reset --all` 清除本脚本创建的全部防火墙策略。

菜单中的 `1` 可以直接查看入站列表，`5` 进入 P2P 菜单，也可以随时运行 `xns firewall list`。

数字操作流程：

```text
xns 19
→ 1 查看入站列表
→ 2 设置白名单
→ 3 设置黑名单
→ 4 清除入站策略
→ 5 BT / P2P 封禁
→ 6 清除全部 XNS 防火墙策略
→ 0 返回主菜单
```

需要强制指定后端时：

```bash
xns firewall whitelist --ports 80,443 --backend ufw --yes
xns firewall blacklist --ports 52 --backend iptables --yes
xns firewall p2p enable --backend nftables --yes
xns firewall p2p enable --ports 6881-6999,51413 --yes
```

可用后端为 `auto`、`ufw`、`firewalld`、`nftables`、`iptables`。

端口写法：

```text
80,443          TCP 和 UDP 都生效
80/tcp,53/udp   指定协议
1000-2000/tcp   端口范围
```

白名单只放行列出的端口，并自动保留 `22/TCP` 和当前 SSH 端口，避免远程连接被锁死。黑名单禁止列出的端口，且不允许包含 `22/TCP` 或当前 SSH 端口。

P2P 封禁作用于 `OUTPUT` 和 `FORWARD`，并跳过本机回环流量。它只能拦截常见 P2P 端口，不能识别加密或隧道内的全部 BitTorrent 流量；严格场景仍需在 sing-box/Xray 路由层配置 `bittorrent` 拦截。

入站策略和 P2P 策略必须使用同一后端。切换后端前需要先执行 `xns firewall p2p disable`。

UFW 和 firewalld 使用其原生持久化机制；nftables 和 iptables 使用同一个 `xns-firewall.service` 在开机时恢复入站与 P2P 规则。

SS2022 中转来源限制使用独立的 `xns firewall relay` 策略，由脚本写入受管规则：

```bash
xns firewall relay status
xns firewall relay apply --source 74.52.12.239 --port 8388 --protocols tcp
xns firewall relay clear
```

该策略当前支持 UFW 和 firewalld，并要求同时保留 22/TCP 与当前 SSH 端口。

## SS2022 中转

适合“中转机 + 落地机”结构，例如：

```text
客户端 -> 香港中转机（VLESS + Reality） -> 新加坡落地机（SS2022） -> 目标网站
```

落地机负责安装 SS2022、自动生成密钥和限制来源 IP。中转机负责校验落地端口、输出 Xboard 面板 JSON，并在用户确认已保存后重启 Xboard-Node。当前输出面向 sing-box 内核。

SS2022 中转默认使用纯 TCP 和 IPv4-only，避免 UDP 封装超过链路 MTU 后出现 `Message too large`，也避免不可用 IPv6 导致出站超时。需要 UDP 或 IPv6 时显式加 `--udp` 或 `--dual`。

### 落地机

```bash
xns relay landing --tcp-only
```

脚本会：

1. 调用上游 SS2022 安装器的无交互模式，不需要再次进入它的菜单。
2. 只需要输入中转机公网 IPv4，端口自动使用默认值 `8388`。
3. 根据 CPU 自动选择 AES-128-GCM 或 ChaCha20-Poly1305，并自动生成密钥。
4. 首次安装 SS2022；重复执行时自动应用现有配置。
5. 使用 `xns firewall relay` 管理来源限制，不再直接写 `ufw allow`。
6. 默认只监听 IPv4 和 TCP；使用 `--dual` 可恢复 IPv6，使用 `--udp` 可同时管理 TCP+UDP。
7. 输出一个 `XNS1:` 开头的落地配对码，供中转机使用。

交互流程只有：

```text
xns
→ 14
→ 输入中转机公网 IPv4
→ 等待安装完成并复制配对码
```

默认 Outbound tag 为中性的 `landing-ss2022`。

云厂商安全组仍需放行：来源为中转机公网 IP，目标为落地机的 SS2022 TCP 端口。

### 中转机

在中转机运行：

```bash
xns relay transit --tcp-only
```

粘贴落地机输出的 `XNS1:` 配对码后，脚本会：

1. 检查落地机端口是否可达。
2. 保存中转配置。
3. 输出“自定义 Outbounds”和“自定义 Routes”JSON；默认 Outbound tag 为 `landing-ss2022`，并带 `"network": "tcp"`。
4. 询问是否已经在 Xboard 面板保存并提交。
5. 输入 `y` 后自动重启 Xboard-Node，并检查服务健康状态。

也可以直接指定配对码：

```bash
xns relay transit --pair XNS1:...
```

查看之前保存的配置：

```bash
xns relay show
```

### 更新 SS2022

更新 `shadowsocks-rust`，保留端口、密钥和防火墙配置：

```bash
xns relay update
```

更新会从官方 release 下载对应架构的新版本，校验 SHA-256，并在新版本无法启动时自动恢复旧二进制。

配置保存在 `/etc/xboard-node/relay/`，权限为 `600`。面板 JSON 含 SS2022 密钥，不要公开分享。

如需恢复 TCP+UDP：

```bash
xns relay landing --udp
xns relay transit --udp
```

落地防火墙由脚本的 `xns firewall relay` 策略管理。查看或清除：

```bash
xns firewall relay status
xns firewall relay clear
```

SS2022 安装复用上游 GPLv3 项目的无交互安装器，本脚本以外部命令方式调用它，不内嵌其源码。上游地址可通过环境变量覆盖：

```bash
export XBOARD_SS2022_INSTALL_URL="https://example.com/install.sh"
```

## 开发测试

```bash
bash -n Xboard-Node-Script.sh
bash -n install.sh
bash tests/test.sh
```
