[中文](/README.zh_CN.md) | [English](/README.en_US.md) | [فارسی](/README.fa_IR.md) | [العربية](/README.ar_EG.md) | [Español](/README.es_ES.md) | [Русский](/README.ru_RU.md)

<p align="center">
  <img alt="huzf" src="./web/assets/logo.png" width="150">
</p>

<h1 align="center">huzf · لوحة إدارة عقد Xray متعددة البروتوكولات</h1>

<p align="center">لوحة ويب مبنية على Go وXray-core لإدارة الاتصالات الواردة والعملاء والاشتراكات وحركة المرور.</p>

[![Release](https://img.shields.io/github/v/release/Mr-huzhifei/vpn?style=flat-square&logo=github)](https://github.com/Mr-huzhifei/vpn/releases)
[![Build](https://img.shields.io/github/actions/workflow/status/Mr-huzhifei/vpn/release.yml?style=flat-square&logo=githubactions&label=release)](https://github.com/Mr-huzhifei/vpn/actions)
[![Docker](https://img.shields.io/github/actions/workflow/status/Mr-huzhifei/vpn/docker.yml?style=flat-square&logo=docker&label=docker)](https://github.com/Mr-huzhifei/vpn/actions/workflows/docker.yml)
[![Go Version](https://img.shields.io/github/go-mod/go-version/Mr-huzhifei/vpn?style=flat-square&logo=go)](#)
[![License](https://img.shields.io/badge/license-GPLv3-blue?style=flat-square)](https://www.gnu.org/licenses/gpl-3.0.en.html)

> [!IMPORTANT]
> هذا المشروع للاستخدام الشخصي والقانوني فقط. التزم بقوانين بلدك.

---

## نظرة عامة

huzf لوحة ويب لإدارة Xray-core. الخادم مكتوب بـ Go (Gin + GORM + SQLite)، والقوالب مضمّنة داخل ملف تنفيذي واحد عبر `go:embed`، لذا يكفي ملف تنفيذي واحد وقاعدة بيانات واحدة.

تحوّل اللوحة إعدادات الواردة والعملاء والتوجيه والصادرة إلى إعداد Xray، وتدير عملية Xray، وتقرأ الإحصاءات والعملاء المتصلين والسجلات عبر gRPC. خدمة الاشتراك تعمل داخل نفس العملية.

### المزايا

- **البروتوكولات**: VLESS، VMess، Trojan، Shadowsocks، SOCKS، HTTP، Dokodemo-door، WireGuard، Hysteria2، TUN
- **النقل**: TCP، mKCP، WebSocket، HTTPUpgrade، XHTTP، gRPC؛ TLS، REALITY، ECH
- **العملاء**: عملاء متعددون، حصة مرور، تاريخ انتهاء، إعادة تعيين دورية، حالة الاتصال، حد عناوين IP مع Fail2ban
- **الاشتراكات**: منفذ مستقل، روابط عادية، JSON، Clash وصفحة اشتراك مخصصة
- **التوجيه**: قواعد وDNS / FakeDNS وموازنة؛ خروج WARP وNordVPN
- **بيانات Geo**: تحديث بنقرة واحدة وموارد Geo مخصصة
- **الأمان**: TOTP، LDAP، إشعارات الدخول، مسار لوحة مخصص
- **بوت Telegram**: الحالة، تنبيهات المرور، إشعارات الدخول، نسخ احتياطي دوري
- **الواجهة**: 13 لغة، سمة فاتحة وداكنة

---

## الإعدادات الافتراضية

| العنصر | القيمة |
| :--- | :--- |
| عنوان اللوحة | `http://<server-ip>:2053/` |
| منفذ الاشتراك | `2096` (`/sub/`، `/json/`، `/clash/`) |
| المستخدم / كلمة المرور | `huzf` / `huzf` عند إنشاء قاعدة بيانات جديدة — غيّرها فوراً |
| ملف قاعدة البيانات | `huzf.db` (يُنقل `x-ui.db` القديم عند أول تشغيل ويُحتفظ به) |
| لغة الواجهة | `en-US` |

> سكربت `install.sh` ينشئ اسم مستخدم وكلمة مرور ومسار لوحة عشوائية، ويرشدك لإعداد SSL؛ استخدم البيانات المعروضة في نهاية التثبيت.

---

## التثبيت

### 1. أمر واحد على Linux (systemd)

```bash
bash <(curl -Ls https://raw.githubusercontent.com/Mr-huzhifei/vpn/main/install.sh)
```

تثبيت إصدار محدد:

```bash
bash <(curl -Ls https://raw.githubusercontent.com/Mr-huzhifei/vpn/main/install.sh) v1.0.0
```

مجلد التثبيت `/usr/local/huzf`، قاعدة البيانات `/etc/huzf/huzf.db`، السجلات `/var/log/huzf/`. عند الترقية، تُنسخ قاعدة البيانات القديمة من `/etc/x-ui` أولاً ويُحتفظ بالمصدر.

### 2. نشر Docker بأمر واحد

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/Mr-huzhifei/vpn/main/deploy/docker/install.sh)
```

### 3. لوحة Baota + بروكسي عكسي

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/Mr-huzhifei/vpn/main/deploy/baota/install.sh)
```

### 4. Nginx / Caddy

- Nginx: [deploy/nginx](deploy/nginx/README.md)
- Caddy: [deploy/caddy](deploy/caddy/README.md)

يُمرّر فقط المنفذان 2053 و2096؛ **لا تمرّر منافذ العقد عبر البروكسي**.

---

## البناء من المصدر

يتطلب Go 1.26.2 أو إصداراً متوافقاً وأدوات CGO:

```bash
go test ./...
go build -o huzf main.go
```

---

## المستندات

- [النشر والبروكسي العكسي](docs/deployment.md)
- [عملية الإصدار](docs/release-process.md)

---

## الترخيص والنَسب

هذا المشروع تخصيص للوحة مفتوحة المصدر. احتفظ بإشعارات حقوق النشر والتراخيص الأصلية وتراخيص التبعيات؛ راجع [`LICENSE`](./LICENSE).

- المشرف: **huzf** — [@Mr-huzhifei](https://github.com/Mr-huzhifei)
- المنبع: [3x-ui](https://github.com/MHSanaei/3x-ui)
- [Iran v2ray rules](https://github.com/chocolate4u/Iran-v2ray-rules) (GPL-3.0)
- [Russia v2ray rules](https://github.com/runetfreedom/russia-v2ray-rules-dat) (GPL-3.0)
