[中文](/README.zh_CN.md) | [English](/README.en_US.md) | [فارسی](/README.fa_IR.md) | [العربية](/README.ar_EG.md) | [Español](/README.es_ES.md) | [Русский](/README.ru_RU.md)

<p align="center">
  <img alt="huzf" src="./web/assets/logo.png" width="150">
</p>

<h1 align="center">huzf · Xray 多协议节点管理面板</h1>

<p align="center">基于 Go + Xray-core 的 Web 控制面板，用于配置入站、管理客户端、分发订阅与查看流量。</p>

[![Release](https://img.shields.io/github/v/release/Mr-huzhifei/vpn?style=flat-square&logo=github)](https://github.com/Mr-huzhifei/vpn/releases)
[![Build](https://img.shields.io/github/actions/workflow/status/Mr-huzhifei/vpn/release.yml?style=flat-square&logo=githubactions&label=release)](https://github.com/Mr-huzhifei/vpn/actions)
[![Docker](https://img.shields.io/github/actions/workflow/status/Mr-huzhifei/vpn/docker.yml?style=flat-square&logo=docker&label=docker)](https://github.com/Mr-huzhifei/vpn/actions/workflows/docker.yml)
[![Go Version](https://img.shields.io/github/go-mod/go-version/Mr-huzhifei/vpn?style=flat-square&logo=go)](#)
[![License](https://img.shields.io/badge/license-GPLv3-blue?style=flat-square)](https://www.gnu.org/licenses/gpl-3.0.en.html)

> [!IMPORTANT]
> 本项目仅用于个人学习、组网与合法合规场景，请遵守所在地法律法规，并自行评估部署安全。

---

## ✨ 项目介绍

huzf 是面向 Xray-core 的 Web 管理面板。后端使用 Go（Gin + GORM + SQLite），前端模板通过 `go:embed` 内嵌进单一可执行文件，所以部署只需要一个二进制程序加一个数据库文件。

面板把网页上配置的入站、客户端、路由与出站翻译成 Xray 配置，启动并托管 Xray 进程，再通过 gRPC 拉取流量统计、在线客户端与运行日志。订阅服务（通用链接 / JSON / Clash）与面板同进程运行，按客户端生成订阅内容。

### 核心能力

- **入站协议**：VLESS、VMess、Trojan、Shadowsocks、SOCKS、HTTP、Dokodemo-door、WireGuard、Hysteria2、TUN
- **传输层**：TCP、mKCP、WebSocket、HTTPUpgrade、XHTTP、gRPC，支持 TLS、REALITY、ECH 与外部代理（External Proxy）
- **客户端管理**：多客户端、流量配额、到期时间、周期性流量重置、在线状态、单客户端 IP 数限制与 Fail2ban 联动封禁
- **订阅服务**：独立订阅端口，支持通用链接、JSON、Clash 与自定义订阅页
- **分流与出站**：路由规则、DNS / FakeDNS、负载均衡；内置 Cloudflare WARP 与 NordVPN 出站配置
- **Geo 数据**：`geoip.dat` / `geosite.dat` 一键更新，支持自定义 Geo 资源（`ext:` 别名）
- **面板安全**：TOTP 两步验证、LDAP 认证、登录通知、自定义面板根路径
- **Telegram Bot**：状态查询、流量提醒、登录通知、数据库定时备份
- **界面**：13 种语言，亮色 / 暗色主题

---

## 🔑 默认信息

| 配置项 | 默认值 | 说明 |
| :--- | :--- | :--- |
| 面板地址 | `http://<服务器IP>:2053/` | 端口与根路径可在面板设置中修改 |
| 订阅端口 | `2096` | 路径 `/sub/`、`/json/`、`/clash/` |
| 默认账号 | `huzf` | 仅全新数据库使用；首次登录后立即修改 |
| 默认密码 | `huzf` | 仅全新数据库使用；首次登录后立即修改 |
| 数据库文件 | `huzf.db` | 新数据库默认账号/密码 `huzf` / `huzf`；旧库启动时自动迁移，原文件保留 |
| 默认界面语言 | `en-US` | 登录页可切换 13 种语言 |

> 通过 `install.sh` 安装时，脚本会自动生成随机用户名、随机密码和随机面板路径，并引导配置 SSL，最终凭据以安装结束时的输出为准。

---

## 📦 部署方式

### 一、Alpine / Debian 13 原生全自动安装（不使用 Docker）

```sh
curl -fLsS https://raw.githubusercontent.com/Mr-huzhifei/vpn/main/setup-alpine-debian13.sh | sh
```

脚本自动探测公网 IPv4、生成 IP SAN 自签证书、设置上海时区和 root `@hzf` 提示符，并完成原生面板安装。也可指定登录 IP / 面板端口：

```sh
curl -fLsS https://raw.githubusercontent.com/Mr-huzhifei/vpn/main/setup-alpine-debian13.sh | sh -s -- 203.0.113.10 20000
```

自签证书需在客户端接受告警或导入 `/root/cert/<主机>/fullchain.pem`。脚本仅支持全新 Alpine Linux / Debian 13，不安装 Docker；交互式 SSH 安装完成后会进入 root BusyBox `ash` 登录 shell，输入 `exit` 返回。

### 二、通用 Linux 原生安装

```bash
bash <(curl -Ls https://raw.githubusercontent.com/Mr-huzhifei/vpn/main/install.sh)
```

指定版本：

```bash
bash <(curl -Ls https://raw.githubusercontent.com/Mr-huzhifei/vpn/main/install.sh) v1.0.0
```

脚本会安装 Xray 内核、注册服务并引导配置 SSL。安装目录 `/usr/local/huzf`，数据库 `/etc/huzf/huzf.db`，日志 `/var/log/huzf/`。从旧安装升级时，首次启动会优先把 `/etc/x-ui/huzf.db`（或旧 `x-ui.db`）一致性复制到新目录，原库保留。

支持 Debian / Ubuntu、RHEL 系（CentOS / AlmaLinux / Rocky Linux / Fedora）、Arch 系（Arch / Manjaro / Parabola）、openSUSE 与 Alpine。安装脚本依赖对应发行版的包管理器及 systemd（Alpine 使用 OpenRC）；OpenWRT 不在当前原生安装支持范围内。

### 三、Docker 一键部署

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/Mr-huzhifei/vpn/main/deploy/docker/install.sh)
```

可选参数：

```bash
HUZF_DIR=/opt/huzf HUZF_TAG=latest TZ=Asia/Shanghai \
  bash <(curl -fsSL https://raw.githubusercontent.com/Mr-huzhifei/vpn/main/deploy/docker/install.sh)
```

脚本自动安装 Docker 与 Compose 插件、生成 compose 并拉取镜像。启动面板前，会为新数据库或仍使用默认凭据的数据库生成随机账号、密码和根路径，并在终端打印一次；已设置安全凭据的数据库保持不变。健康检查按实际端口、路径和 HTTP/TLS 状态执行。

手动方式：

```bash
git clone https://github.com/Mr-huzhifei/vpn.git
cd vpn
docker compose pull && docker compose up -d --no-build  # 拉取并运行 GHCR 镜像
docker compose up -d --build                           # 从本地源码构建
```

`docker run` 方式：

```bash
mkdir -p db cert
docker run -d \
  --name huzf \
  --network host \
  --restart unless-stopped \
  -e TZ=Asia/Shanghai \
  -e XRAY_VMESS_AEAD_FORCED=false \
  -e HUZF_ENABLE_FAIL2BAN=false \
  -v "$PWD/db/:/etc/huzf/" \
  -v "$PWD/cert/:/root/cert/" \
  ghcr.io/mr-huzhifei/vpn:latest
```

> 此 `docker run` 示例默认关闭容器内 Fail2ban；若启用且需要修改宿主机防火墙规则，容器需要 `NET_ADMIN`，不要在不了解影响时直接授予该能力。容器内 Xray 配置目录默认为可执行文件同级的 `bin/`（即 `/app/bin`），`XRAY_LOCATION_ASSET=/app/bin`；Geo 数据位于该目录。旧 Docker 匿名卷升级前，先备份并迁移旧容器数据库，步骤见[部署文档](docs/wiki/安装部署.md)。

### 三、宝塔面板 + 反代部署

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/Mr-huzhifei/vpn/main/deploy/baota/install.sh)
```

完整图文步骤见 [deploy/baota/README.md](deploy/baota/README.md)。要点：容器使用 host 网络；宝塔 Nginx 反代 `127.0.0.1:2053`；入站节点端口直连，不经过反代。

### 四、Nginx / Caddy 反代

- Nginx（域名 + Let's Encrypt + WebSocket）：[deploy/nginx](deploy/nginx/README.md)
- Caddy（自动 HTTPS，配置最短）：[deploy/caddy](deploy/caddy/README.md)

反代只作用于面板端口 2053 与订阅端口 2096，**节点端口不要走反代**。

---

## 🐳 环境变量

| 变量名 | 默认值 | 说明 |
| :--- | :--- | :--- |
| `TZ` | `Asia/Shanghai`（compose 中设置） | 容器时区 |
| `HUZF_ENABLE_FAIL2BAN` | 默认 `false`；镜像入口、Compose / 一键脚本均关闭 | 只启动 Fail2ban daemon；镜像不包含 `3x-ipl` jail，需自行配置 jail/filter/action；兼容旧变量 `XUI_ENABLE_FAIL2BAN` |
| `HUZF_DB_FOLDER` | `/etc/huzf` | 数据库目录，文件名为 `huzf.db`；旧变量 `XUI_DB_FOLDER` 仍兼容 |
| `HUZF_LOG_FOLDER` | `/var/log/huzf` | 日志目录；旧变量 `XUI_LOG_FOLDER` 仍兼容 |
| `HUZF_BIN_FOLDER` | 可执行文件同级 `bin/`；Docker 为 `/app/bin` | Xray 配置与 Geo 数据目录；旧变量 `XUI_BIN_FOLDER` 仍兼容 |
| `XRAY_BINARY_PATH` | `/usr/local/huzf/bin/xray` | Xray 可执行文件路径 |
| `XRAY_LOCATION_ASSET` | `/app/bin` | Xray 查找 `geoip.dat` / `geosite.dat` 的目录 |
| `HUZF_LOG_LEVEL` | `info` | `debug` / `info` / `notice` / `warning` / `error`；旧变量 `XUI_LOG_LEVEL` 仍兼容 |
| `HUZF_DEBUG` | `false` | 调试模式，从磁盘读取模板与静态资源；旧变量 `XUI_DEBUG` 仍兼容 |
| `XRAY_VMESS_AEAD_FORCED` | `false` | 是否强制 VMess AEAD |

---

## 🛠️ 命令行管理（`huzf`）

| 命令 | 作用 |
| :--- | :--- |
| `huzf` | 交互式管理菜单 |
| `huzf start` / `stop` / `restart` | 启动 / 停止 / 重启面板 |
| `huzf restart-xray` | 只重启 Xray |
| `huzf status` | 运行状态 |
| `huzf settings` | 当前端口、路径等设置 |
| `huzf enable` / `disable` | 开机自启开关 |
| `huzf log` / `banlog` | 面板日志 / Fail2ban 日志 |
| `huzf update` / `legacy` | 升级 / 切换历史版本 |
| `huzf update-all-geofiles` | 更新全部 Geo 数据，成功后只重载 Xray、不重启面板；Xray 连接可能短暂中断 |
| `huzf update-all-geofiles --no-restart` | 更新但不重载服务；可稍后手动运行 `huzf restart-xray` |
| `huzf install` / `uninstall` | 重装 / 卸载 |

---

## 🔐 安全建议

1. 首次登录后立即修改账号密码，并开启 TOTP 两步验证。
2. 面板端口不要直接暴露公网，使用域名 + HTTPS 反代。
3. 防火墙只放行 80/443 与业务节点端口，订阅端口按需收口。
4. 定期备份 `/etc/huzf/huzf.db`（Docker 为 `./db/huzf.db`）。
5. 只在可信网络中使用 `HUZF_DEBUG=true`（旧变量 `XUI_DEBUG` 仍兼容）。

---

## 🧱 从源码构建

需要 Go 1.26.2 或兼容版本，以及 CGO 构建工具链：

```bash
go test ./...
go build -o huzf main.go
```

本地调试：

```bash
mkdir -p tmp/bin tmp/data tmp/log
HUZF_DEBUG=true HUZF_BIN_FOLDER=tmp/bin HUZF_DB_FOLDER=tmp/data HUZF_LOG_FOLDER=tmp/log ./huzf
```

### 目录结构

```text
├── config/        # 版本、路径与环境变量
├── database/      # SQLite 初始化、GORM 模型、旧库迁移
├── logger/        # 日志缓冲与输出
├── sub/           # 订阅服务（通用 / JSON / Clash）
├── util/          # 加密、系统指标、LDAP、通用工具
├── web/           # 面板服务
│   ├── controller/  service/  job/  middleware/
│   ├── html/        # 页面模板
│   ├── assets/      # 静态资源
│   └── translation/ # 13 种语言
└── xray/          # Xray 进程与 gRPC API
```

---

## 📚 文档

- [部署与反代文档](docs/deployment.md)
- [Wiki 页面发布脚本说明](docs/wiki/push-wiki.md)
- [发布流程](docs/release-process.md)
- [变更记录](CHANGELOG.md)

---

## 👤 作者与致谢

- 维护者：**huzf** — [@Mr-huzhifei](https://github.com/Mr-huzhifei)
- 上游项目：[3x-ui](https://github.com/MHSanaei/3x-ui) / [X-UI](https://github.com/vaxilu/x-ui)
- [Iran v2ray rules](https://github.com/chocolate4u/Iran-v2ray-rules)（GPL-3.0）
- [Russia v2ray rules](https://github.com/runetfreedom/russia-v2ray-rules-dat)（GPL-3.0）

本项目基于上游开源项目定制，保留上游及第三方组件的版权与许可要求，详见 [LICENSE](LICENSE)。
