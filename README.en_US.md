[中文](/README.zh_CN.md) | [English](/README.en_US.md) | [فارسی](/README.fa_IR.md) | [العربية](/README.ar_EG.md) | [Español](/README.es_ES.md) | [Русский](/README.ru_RU.md)

<p align="center">
  <img alt="huzf" src="./web/assets/logo.png" width="150">
</p>

<h1 align="center">huzf · Xray multi-protocol node panel</h1>

<p align="center">A Go + Xray-core web panel for inbound configuration, client management, subscription delivery and traffic monitoring.</p>

[![Release](https://img.shields.io/github/v/release/Mr-huzhifei/vpn?style=flat-square&logo=github)](https://github.com/Mr-huzhifei/vpn/releases)
[![Build](https://img.shields.io/github/actions/workflow/status/Mr-huzhifei/vpn/release.yml?style=flat-square&logo=githubactions&label=release)](https://github.com/Mr-huzhifei/vpn/actions)
[![Docker](https://img.shields.io/github/actions/workflow/status/Mr-huzhifei/vpn/docker.yml?style=flat-square&logo=docker&label=docker)](https://github.com/Mr-huzhifei/vpn/actions/workflows/docker.yml)
[![Go Version](https://img.shields.io/github/go-mod/go-version/Mr-huzhifei/vpn?style=flat-square&logo=go)](#)
[![License](https://img.shields.io/badge/license-GPLv3-blue?style=flat-square)](https://www.gnu.org/licenses/gpl-3.0.en.html)

> [!IMPORTANT]
> Intended for personal learning, self-hosted networking and lawful use only. Follow local laws and review your deployment security.

---

## Overview

huzf is a web panel for Xray-core. The backend is Go (Gin + GORM + SQLite), and templates are embedded with `go:embed`, so a deployment needs one binary plus one database file.

The panel translates inbound, client, routing and outbound settings into an Xray config, supervises the Xray process, and reads traffic, online clients and logs over gRPC. The subscription service (plain links, JSON, Clash) runs in the same process.

### Features

- **Inbounds**: VLESS, VMess, Trojan, Shadowsocks, SOCKS, HTTP, Dokodemo-door, WireGuard, Hysteria2, TUN
- **Transports**: TCP, mKCP, WebSocket, HTTPUpgrade, XHTTP, gRPC; TLS, REALITY, ECH, external proxy
- **Clients**: multi-client inbounds, traffic quota, expiry, periodic reset, online status, per-client IP limit with Fail2ban
- **Subscriptions**: dedicated port, plain links, JSON, Clash and a custom subscription page
- **Routing**: rules, DNS / FakeDNS, balancers; built-in Cloudflare WARP and NordVPN outbounds
- **Geo data**: one-click `geoip.dat` / `geosite.dat` updates, custom Geo resources (`ext:` alias)
- **Security**: TOTP 2FA, LDAP, login notifications, custom base path
- **Telegram bot**: status, traffic alerts, login notices, scheduled DB backups
- **UI**: 13 languages, light and dark themes

---

## Defaults

| Item | Default |
| :--- | :--- |
| Panel URL | `http://<server-ip>:2053/` |
| Subscription port | `2096` (`/sub/`, `/json/`, `/clash/`) |
| Username / password | `huzf` / `huzf` for a new database — change immediately |
| Database file | `huzf.db`; new databases use `huzf` / `huzf`, legacy databases are migrated and retained |
| UI language | `en-US` (13 languages available) |

> `install.sh` generates a random username, password and panel path, and walks through SSL setup. Use the credentials printed at the end of installation.

---

## Deployment

### 1. Alpine / Debian 13 native one-command install (no Docker)

```sh
curl -fLsS https://raw.githubusercontent.com/Mr-huzhifei/vpn/main/setup-alpine-debian13.sh | sh
```

The script detects the public IPv4 used for access, creates an IP-SAN self-signed certificate, sets the Shanghai timezone and the root `@hzf` prompt, then completes the native panel installation. To specify the public host and panel port:

```sh
curl -fLsS https://raw.githubusercontent.com/Mr-huzhifei/vpn/main/setup-alpine-debian13.sh | sh -s -- 203.0.113.10 20000
```

The certificate is self-signed; trust it manually on clients. This bootstrap supports fresh Alpine Linux / Debian 13 hosts and does not install Docker. From an interactive SSH terminal, it opens a root BusyBox `ash` login shell when installation completes; type `exit` to return.

### 2. General Linux native install

```bash
bash <(curl -Ls https://raw.githubusercontent.com/Mr-huzhifei/vpn/main/install.sh)
```

Pin a version:

```bash
bash <(curl -Ls https://raw.githubusercontent.com/Mr-huzhifei/vpn/main/install.sh) v1.0.0
```

Install dir `/usr/local/huzf`, database `/etc/huzf/huzf.db`, logs `/var/log/huzf/`. On upgrade, the first start snapshots `/etc/x-ui/huzf.db` (or the older `x-ui.db`) into the new folder and retains the source.
Supports Debian/Ubuntu, RHEL-family distributions (CentOS, AlmaLinux, Rocky Linux, Fedora), Arch-family distributions (Arch, Manjaro, Parabola), openSUSE with systemd, and Alpine with OpenRC. OpenWRT is not currently supported by the native installer.

### 3. Docker one-liner

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/Mr-huzhifei/vpn/main/deploy/docker/install.sh)
```

Options:

```bash
HUZF_DIR=/opt/huzf HUZF_TAG=latest TZ=Asia/Shanghai \
  bash <(curl -fsSL https://raw.githubusercontent.com/Mr-huzhifei/vpn/main/deploy/docker/install.sh)
```

The script installs Docker and the Compose plugin, writes the compose file and pulls the image. Before starting the panel, it generates random credentials and a random base path for a new database or one still using default credentials, then prints them once. Existing secured credentials are preserved; health checks use the configured port, path and HTTP/TLS mode.

Manual:

```bash
git clone https://github.com/Mr-huzhifei/vpn.git
cd vpn
docker compose pull && docker compose up -d --no-build  # pull and run GHCR image
docker compose up -d --build                           # build from source
```

`docker run`:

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

> This manual `docker run` example keeps Fail2ban disabled. Enabling it to change host firewall rules requires `NET_ADMIN`, which increases container privileges; grant it only when needed. The binary-folder default resolves to `/app/bin` inside the image, and `XRAY_LOCATION_ASSET=/app/bin`; Geo data lives there. Back up and migrate an old Docker anonymous-volume database before upgrading; see the [deployment guide](docs/wiki/安装部署.md).

### 3. Baota panel + reverse proxy

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/Mr-huzhifei/vpn/main/deploy/baota/install.sh)
```

See [deploy/baota/README.md](deploy/baota/README.md). Host networking, Nginx proxies `127.0.0.1:2053`, node ports connect directly.

### 4. Nginx / Caddy

- Nginx (domain + Let's Encrypt + WebSocket): [deploy/nginx](deploy/nginx/README.md)
- Caddy (automatic HTTPS): [deploy/caddy](deploy/caddy/README.md)

Only ports 2053 and 2096 are proxied. **Never proxy node ports.**

---

## Environment variables

| Variable | Default | Description |
| :--- | :--- | :--- |
| `TZ` | `Asia/Shanghai` | Container timezone |
| `HUZF_ENABLE_FAIL2BAN` | Default `false`; image entrypoint, Compose, and deployment scripts keep it disabled | Starts only the Fail2ban daemon; the image does not define the `3x-ipl` jail, which requires jail/filter/action configuration; legacy `XUI_ENABLE_FAIL2BAN` remains supported |
| `HUZF_DB_FOLDER` | `/etc/huzf` | Database directory, file `huzf.db`; legacy `XUI_DB_FOLDER` is supported |
| `HUZF_LOG_FOLDER` | `/var/log/huzf` | Log directory; legacy `XUI_LOG_FOLDER` is supported |
| `HUZF_BIN_FOLDER` | `bin/` beside executable; `/app/bin` in Docker | Xray config and geo data; legacy `XUI_BIN_FOLDER` is supported |
| `XRAY_BINARY_PATH` | `/usr/local/huzf/bin/xray` | Xray executable |
| `XRAY_LOCATION_ASSET` | `/app/bin` | Where Xray finds `geoip.dat` / `geosite.dat` |
| `HUZF_LOG_LEVEL` | `info` | `debug` / `info` / `notice` / `warning` / `error`; legacy `XUI_LOG_LEVEL` is supported |
| `HUZF_DEBUG` | `false` | Load templates/assets from disk; legacy `XUI_DEBUG` is supported |
| `XRAY_VMESS_AEAD_FORCED` | `false` | Force VMess AEAD |

---

## CLI (`huzf`)

| Command | Purpose |
| :--- | :--- |
| `huzf` | Interactive menu |
| `huzf start` / `stop` / `restart` | Panel lifecycle |
| `huzf restart-xray` | Restart Xray only |
| `huzf status` | Runtime status |
| `huzf settings` | Current settings |
| `huzf enable` / `disable` | Autostart |
| `huzf log` / `banlog` | Panel / Fail2ban logs |
| `huzf update` / `legacy` | Upgrade / switch version |
| `huzf update-all-geofiles` | Update all Geo data; reload Xray only, not the panel (Xray connections may briefly drop) |
| `huzf update-all-geofiles --no-restart` | Update without reloading services; run `huzf restart-xray` later when ready |
| `huzf install` / `uninstall` | Reinstall / uninstall |

---

## Security

1. Change the default credentials and enable TOTP 2FA immediately.
2. Do not expose the panel port directly; use a domain with HTTPS.
3. Only allow 80/443 plus node ports in the firewall; restrict the subscription port.
4. Back up `/etc/huzf/huzf.db` (Docker: `./db/huzf.db`) regularly.
5. Only use `HUZF_DEBUG=true` (legacy `XUI_DEBUG` remains supported) on trusted networks.

---

## Build from source

Requires Go 1.26.2 (or compatible) and a CGO toolchain:

```bash
go test ./...
go build -o huzf main.go
```

Local development:

```bash
mkdir -p tmp/bin tmp/data tmp/log
HUZF_DEBUG=true HUZF_BIN_FOLDER=tmp/bin HUZF_DB_FOLDER=tmp/data HUZF_LOG_FOLDER=tmp/log ./huzf
```

---

## Docs

- [Deployment and reverse proxy](docs/deployment.md)
- [Release process](docs/release-process.md)
- [Changelog](CHANGELOG.md)

---

## Author and credits

- Maintainer: **huzf** — [@Mr-huzhifei](https://github.com/Mr-huzhifei)
- Upstream: [3x-ui](https://github.com/MHSanaei/3x-ui) / [X-UI](https://github.com/vaxilu/x-ui)
- [Iran v2ray rules](https://github.com/chocolate4u/Iran-v2ray-rules) (GPL-3.0)
- [Russia v2ray rules](https://github.com/runetfreedom/russia-v2ray-rules-dat) (GPL-3.0)

See [LICENSE](LICENSE) for upstream and third-party license notices.
