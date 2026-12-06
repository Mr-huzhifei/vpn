[中文](/README.zh_CN.md) | [English](/README.en_US.md) | [فارسی](/README.fa_IR.md) | [العربية](/README.ar_EG.md) | [Español](/README.es_ES.md) | [Русский](/README.ru_RU.md)

<p align="center">
  <img alt="huzf" src="./web/assets/logo.png" width="150">
</p>

<h1 align="center">huzf · پنل مدیریت چندپروتکلی Xray</h1>

<p align="center">پنل وب مبتنی بر Go و Xray-core برای پیکربندی ورودی‌ها، مدیریت کاربران، توزیع اشتراک و مشاهده ترافیک.</p>

[![Release](https://img.shields.io/github/v/release/Mr-huzhifei/vpn?style=flat-square&logo=github)](https://github.com/Mr-huzhifei/vpn/releases)
[![Build](https://img.shields.io/github/actions/workflow/status/Mr-huzhifei/vpn/release.yml?style=flat-square&logo=githubactions&label=release)](https://github.com/Mr-huzhifei/vpn/actions)
[![Docker](https://img.shields.io/github/actions/workflow/status/Mr-huzhifei/vpn/docker.yml?style=flat-square&logo=docker&label=docker)](https://github.com/Mr-huzhifei/vpn/actions/workflows/docker.yml)
[![Go Version](https://img.shields.io/github/go-mod/go-version/Mr-huzhifei/vpn?style=flat-square&logo=go)](#)
[![License](https://img.shields.io/badge/license-GPLv3-blue?style=flat-square)](https://www.gnu.org/licenses/gpl-3.0.en.html)

> [!IMPORTANT]
> این پروژه فقط برای یادگیری شخصی و استفاده قانونی است. قوانین محل خود را رعایت کنید.

---

## معرفی

huzf یک پنل وب برای Xray-core است. بک‌اند با Go (Gin + GORM + SQLite) نوشته شده و قالب‌ها با `go:embed` در یک فایل اجرایی جاسازی شده‌اند.

تنظیمات ورودی، کاربر، مسیریابی و خروجی به پیکربندی Xray تبدیل می‌شود؛ فرآیند Xray اجرا و مدیریت می‌شود و آمار ترافیک، کاربران آنلاین و لاگ‌ها از طریق gRPC خوانده می‌شوند.

### امکانات

- **پروتکل‌ها**: VLESS، VMess، Trojan، Shadowsocks، SOCKS، HTTP، Dokodemo-door، WireGuard، Hysteria2، TUN
- **لایه انتقال**: TCP، mKCP، WebSocket، HTTPUpgrade، XHTTP، gRPC؛ TLS، REALITY، ECH
- **مدیریت کاربران**: چند کاربر در هر ورودی، سهمیه ترافیک، تاریخ انقضا، بازنشانی دوره‌ای، وضعیت آنلاین، محدودیت IP
- **اشتراک**: پورت مستقل، لینک‌های عمومی، JSON، Clash و صفحه اشتراک سفارشی
- **مسیریابی**: قواعد، DNS / FakeDNS، متعادل‌کننده؛ خروجی‌های WARP و NordVPN
- **داده‌های Geo**: به‌روزرسانی یک‌کلیکی و منابع Geo سفارشی
- **امنیت**: TOTP، LDAP، اعلان ورود، مسیر پنل سفارشی
- **ربات تلگرام**: وضعیت، هشدار ترافیک، اعلان ورود، پشتیبان‌گیری خودکار
- **رابط**: ۱۳ زبان، تم روشن و تاریک

---

## پیش‌فرض‌ها

| مورد | مقدار |
| :--- | :--- |
| آدرس پنل | `http://<server-ip>:2053/` |
| پورت اشتراک | `2096` (`/sub/`، `/json/`، `/clash/`) |
| نام کاربری / رمز | `huzf` / `huzf` در پایگاه داده جدید — بلافاصله تغییر دهید |
| فایل پایگاه داده | `huzf.db` (فایل قدیمی `x-ui.db` در اولین اجرا منتقل و نگه داشته می‌شود) |
| زبان پیش‌فرض | `en-US` |

> اسکریپت `install.sh` نام کاربری، رمز و مسیر پنل تصادفی می‌سازد و راهنمای SSL را اجرا می‌کند؛ اطلاعات نهایی در پایان نصب نمایش داده می‌شود.

---

## نصب

### ۱. نصب تک‌خطی لینوکس (systemd)

```bash
bash <(curl -Ls https://raw.githubusercontent.com/Mr-huzhifei/vpn/main/install.sh)
```

نسخه مشخص:

```bash
bash <(curl -Ls https://raw.githubusercontent.com/Mr-huzhifei/vpn/main/install.sh) v1.0.0
```

مسیر نصب `/usr/local/huzf`، پایگاه داده `/etc/huzf/huzf.db`، لاگ‌ها `/var/log/huzf/`. هنگام ارتقا، پایگاه داده قدیمی از `/etc/x-ui` ابتدا کپی می‌شود و فایل مبدأ حفظ خواهد شد.

### ۲. استقرار تک‌خطی Docker

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/Mr-huzhifei/vpn/main/deploy/docker/install.sh)
```

### ۳. پنل Baota + پروکسی معکوس

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/Mr-huzhifei/vpn/main/deploy/baota/install.sh)
```

### ۴. Nginx / Caddy

- Nginx: [deploy/nginx](deploy/nginx/README.md)
- Caddy: [deploy/caddy](deploy/caddy/README.md)

فقط پورت‌های ۲۰۵۳ و ۲۰۹۶ پروکسی می‌شوند؛ **پورت‌های گره را پروکسی نکنید**.

---

## ساخت از منبع

به Go 1.26.2 یا نسخه سازگار و ابزار CGO نیاز است:

```bash
go test ./...
go build -o huzf main.go
```

---

## مستندات

- [استقرار و پروکسی معکوس](docs/deployment.md)
- [فرآیند انتشار](docs/release-process.md)

---

## مجوز و انتساب

این پروژه سفارشی‌سازی یک پنل متن‌باز است. اعلان‌های حق نشر و مجوزهای upstream و وابستگی‌ها را حفظ کنید؛ [`LICENSE`](./LICENSE) را ببینید.

- نگه‌دارنده: **huzf** — [@Mr-huzhifei](https://github.com/Mr-huzhifei)
- بالادست: [3x-ui](https://github.com/MHSanaei/3x-ui)
- [Iran v2ray rules](https://github.com/chocolate4u/Iran-v2ray-rules) (GPL-3.0)
- [Russia v2ray rules](https://github.com/runetfreedom/russia-v2ray-rules-dat) (GPL-3.0)
