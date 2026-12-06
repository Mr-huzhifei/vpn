[中文](/README.zh_CN.md) | [English](/README.en_US.md) | [فارسی](/README.fa_IR.md) | [العربية](/README.ar_EG.md) | [Español](/README.es_ES.md) | [Русский](/README.ru_RU.md)

<p align="center">
  <img alt="huzf" src="./web/assets/logo.png" width="150">
</p>

<h1 align="center">huzf · панель мультипротокольных узлов Xray</h1>

<p align="center">Веб-панель на Go и Xray-core для настройки входящих подключений, управления клиентами, подписок и трафика.</p>

[![Release](https://img.shields.io/github/v/release/Mr-huzhifei/vpn?style=flat-square&logo=github)](https://github.com/Mr-huzhifei/vpn/releases)
[![Build](https://img.shields.io/github/actions/workflow/status/Mr-huzhifei/vpn/release.yml?style=flat-square&logo=githubactions&label=release)](https://github.com/Mr-huzhifei/vpn/actions)
[![Docker](https://img.shields.io/github/actions/workflow/status/Mr-huzhifei/vpn/docker.yml?style=flat-square&logo=docker&label=docker)](https://github.com/Mr-huzhifei/vpn/actions/workflows/docker.yml)
[![Go Version](https://img.shields.io/github/go-mod/go-version/Mr-huzhifei/vpn?style=flat-square&logo=go)](#)
[![License](https://img.shields.io/badge/license-GPLv3-blue?style=flat-square)](https://www.gnu.org/licenses/gpl-3.0.en.html)

> [!IMPORTANT]
> Только для личного обучения, собственных сетей и законного использования. Соблюдайте местные законы.

---

## Описание

huzf — веб-панель для Xray-core. Бэкенд написан на Go (Gin + GORM + SQLite), шаблоны встроены через `go:embed`, поэтому для развёртывания нужен один бинарник и один файл базы данных.

Панель преобразует настройки входящих, клиентов, маршрутизации и исходящих в конфигурацию Xray, управляет процессом и читает трафик, онлайн-клиентов и логи через gRPC. Сервис подписок работает в том же процессе.

### Возможности

- **Протоколы**: VLESS, VMess, Trojan, Shadowsocks, SOCKS, HTTP, Dokodemo-door, WireGuard, Hysteria2, TUN
- **Транспорты**: TCP, mKCP, WebSocket, HTTPUpgrade, XHTTP, gRPC; TLS, REALITY, ECH
- **Клиенты**: несколько клиентов на входящее, квоты, срок действия, периодический сброс, онлайн-статус, лимит IP с Fail2ban
- **Подписки**: отдельный порт, ссылки, JSON, Clash и настраиваемая страница
- **Маршрутизация**: правила, DNS / FakeDNS, балансировщики; исходящие WARP и NordVPN
- **Geo-данные**: обновление в один клик и собственные Geo-ресурсы
- **Безопасность**: TOTP, LDAP, уведомления о входе, собственный путь панели
- **Telegram-бот**: статус, оповещения о трафике, уведомления, резервное копирование
- **Интерфейс**: 13 языков, светлая и тёмная темы

---

## Значения по умолчанию

| Параметр | Значение |
| :--- | :--- |
| Адрес панели | `http://<server-ip>:2053/` |
| Порт подписки | `2096` (`/sub/`, `/json/`, `/clash/`) |
| Логин / пароль | `huzf` / `huzf` для новой базы — смените сразу после входа |
| Файл базы данных | `huzf.db` (старый `x-ui.db` переносится при первом запуске и сохраняется) |
| Язык интерфейса | `en-US` |

> `install.sh` генерирует случайные логин, пароль и путь панели и запускает настройку SSL; используйте данные, показанные в конце установки.

---

## Установка

### 1. Установка одной командой (systemd)

```bash
bash <(curl -Ls https://raw.githubusercontent.com/Mr-huzhifei/vpn/main/install.sh)
```

Конкретная версия:

```bash
bash <(curl -Ls https://raw.githubusercontent.com/Mr-huzhifei/vpn/main/install.sh) v1.0.0
```

Каталог `/usr/local/huzf`, база данных `/etc/huzf/huzf.db`, логи `/var/log/huzf/`. При обновлении старая база из `/etc/x-ui` сначала копируется, исходный файл сохраняется.

### 2. Docker одной командой

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/Mr-huzhifei/vpn/main/deploy/docker/install.sh)
```

### 3. Панель Baota + обратный прокси

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/Mr-huzhifei/vpn/main/deploy/baota/install.sh)
```

### 4. Nginx / Caddy

- Nginx: [deploy/nginx](deploy/nginx/README.md)
- Caddy: [deploy/caddy](deploy/caddy/README.md)

Проксируются только порты 2053 и 2096. **Порты узлов через прокси не пускайте.**

---

## Сборка из исходного кода

Требуются Go 1.26.2 или совместимая версия и инструменты CGO:

```bash
go test ./...
go build -o huzf main.go
```

---

## Документация

- [Развёртывание и обратный прокси](docs/deployment.md)
- [Процесс релиза](docs/release-process.md)

---

## Лицензия и атрибуция

Проект основан на панели с открытым исходным кодом. Сохраняйте уведомления об авторских правах и лицензиях; см. [`LICENSE`](./LICENSE).

- Сопровождающий: **huzf** — [@Mr-huzhifei](https://github.com/Mr-huzhifei)
- Оригинал: [3x-ui](https://github.com/MHSanaei/3x-ui)
- [Iran v2ray rules](https://github.com/chocolate4u/Iran-v2ray-rules) (GPL-3.0)
- [Russia v2ray rules](https://github.com/runetfreedom/russia-v2ray-rules-dat) (GPL-3.0)
