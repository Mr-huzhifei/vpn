[中文](/README.zh_CN.md) | [English](/README.en_US.md) | [فارسی](/README.fa_IR.md) | [العربية](/README.ar_EG.md) | [Español](/README.es_ES.md) | [Русский](/README.ru_RU.md)

<p align="center">
  <img alt="huzf" src="./web/assets/logo.png" width="150">
</p>

<h1 align="center">huzf · panel de nodos Xray multiprotocolo</h1>

<p align="center">Panel web con Go y Xray-core para configurar entradas, gestionar clientes, distribuir suscripciones y supervisar tráfico.</p>

[![Release](https://img.shields.io/github/v/release/Mr-huzhifei/vpn?style=flat-square&logo=github)](https://github.com/Mr-huzhifei/vpn/releases)
[![Build](https://img.shields.io/github/actions/workflow/status/Mr-huzhifei/vpn/release.yml?style=flat-square&logo=githubactions&label=release)](https://github.com/Mr-huzhifei/vpn/actions)
[![Docker](https://img.shields.io/github/actions/workflow/status/Mr-huzhifei/vpn/docker.yml?style=flat-square&logo=docker&label=docker)](https://github.com/Mr-huzhifei/vpn/actions/workflows/docker.yml)
[![Go Version](https://img.shields.io/github/go-mod/go-version/Mr-huzhifei/vpn?style=flat-square&logo=go)](#)
[![License](https://img.shields.io/badge/license-GPLv3-blue?style=flat-square)](https://www.gnu.org/licenses/gpl-3.0.en.html)

> [!IMPORTANT]
> Solo para aprendizaje personal, redes propias y uso legal. Respeta la legislación local.

---

## Descripción

huzf es un panel web para Xray-core. El backend está escrito en Go (Gin + GORM + SQLite) y las plantillas se incrustan con `go:embed`, por lo que el despliegue requiere un único binario y un archivo de base de datos.

El panel convierte la configuración de entradas, clientes, rutas y salidas en una configuración de Xray, supervisa el proceso y lee tráfico, clientes en línea y registros mediante gRPC. El servicio de suscripción se ejecuta en el mismo proceso.

### Características

- **Protocolos**: VLESS, VMess, Trojan, Shadowsocks, SOCKS, HTTP, Dokodemo-door, WireGuard, Hysteria2, TUN
- **Transportes**: TCP, mKCP, WebSocket, HTTPUpgrade, XHTTP, gRPC; TLS, REALITY, ECH
- **Clientes**: varios por entrada, cuota de tráfico, caducidad, reinicio periódico, estado en línea, límite de IP con Fail2ban
- **Suscripciones**: puerto dedicado, enlaces, JSON, Clash y página personalizada
- **Enrutamiento**: reglas, DNS / FakeDNS, balanceadores; salidas WARP y NordVPN
- **Datos Geo**: actualización con un clic y recursos Geo personalizados
- **Seguridad**: TOTP, LDAP, avisos de inicio de sesión, ruta personalizada
- **Bot de Telegram**: estado, alertas, avisos y copias de seguridad programadas
- **Interfaz**: 13 idiomas, tema claro y oscuro

---

## Valores predeterminados

| Elemento | Valor |
| :--- | :--- |
| URL del panel | `http://<server-ip>:2053/` |
| Puerto de suscripción | `2096` (`/sub/`, `/json/`, `/clash/`) |
| Usuario / contraseña | `huzf` / `huzf` en una base de datos nueva — cámbialos inmediatamente |
| Archivo de base de datos | `huzf.db` (el antiguo `x-ui.db` se migra al primer arranque y se conserva) |
| Idioma de la interfaz | `en-US` |

> `install.sh` genera usuario, contraseña y ruta aleatorios, y guía la configuración de SSL; usa las credenciales mostradas al finalizar.

---

## Despliegue

### 1. Instalación en Linux con un comando (systemd)

```bash
bash <(curl -Ls https://raw.githubusercontent.com/Mr-huzhifei/vpn/main/install.sh)
```

Versión específica:

```bash
bash <(curl -Ls https://raw.githubusercontent.com/Mr-huzhifei/vpn/main/install.sh) v1.0.0
```

Directorio `/usr/local/huzf`, base de datos `/etc/huzf/huzf.db`, registros `/var/log/huzf/`. Al actualizar, la base antigua de `/etc/x-ui` se copia primero y se conserva el origen.

### 2. Docker con un comando

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/Mr-huzhifei/vpn/main/deploy/docker/install.sh)
```

### 3. Panel Baota + proxy inverso

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/Mr-huzhifei/vpn/main/deploy/baota/install.sh)
```

### 4. Nginx / Caddy

- Nginx: [deploy/nginx](deploy/nginx/README.md)
- Caddy: [deploy/caddy](deploy/caddy/README.md)

Solo se proxifican los puertos 2053 y 2096. **No proxifiques los puertos de los nodos.**

---

## Compilar desde el código fuente

Requiere Go 1.26.2 o compatible y una toolchain CGO:

```bash
go test ./...
go build -o huzf main.go
```

---

## Documentación

- [Despliegue y proxy inverso](docs/deployment.md)
- [Proceso de publicación](docs/release-process.md)

---

## Licencia y atribución

Proyecto basado en un panel de código abierto. Conserva los avisos de copyright y licencias originales; consulta [`LICENSE`](./LICENSE).

- Mantenedor: **huzf** — [@Mr-huzhifei](https://github.com/Mr-huzhifei)
- Origen: [3x-ui](https://github.com/MHSanaei/3x-ui)
- [Iran v2ray rules](https://github.com/chocolate4u/Iran-v2ray-rules) (GPL-3.0)
- [Russia v2ray rules](https://github.com/runetfreedom/russia-v2ray-rules-dat) (GPL-3.0)
