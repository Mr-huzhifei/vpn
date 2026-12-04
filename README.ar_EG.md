# huzf

لوحة ويب شخصية لإدارة Xray-core. تستخدم الواجهة والأوامر والحزم في هذا المستودع الاسم **huzf**.

## المستودعات والإصدارات

- مصدر اللوحة: [Mr-huzhifei/vpn](https://github.com/Mr-huzhifei/vpn)، فرع `main`.
- ملفات Xray: [Mr-huzhifei/huzf-Xray](https://github.com/Mr-huzhifei/huzf-Xray)، إصدار `v1.0`.
- إصدار اللوحة: `v1.0.0` وفق SemVer. تُنشر الحزم عند دفع وسم `vX.Y.Z` فقط.
- المؤلف/المشرف: **huzf**.

## التثبيت

```bash
bash <(curl -Ls https://raw.githubusercontent.com/Mr-huzhifei/vpn/main/install.sh)
```

أنشئ نسخة احتياطية من قاعدة البيانات والإعدادات قبل التحديث.

## Docker

```bash
git clone https://github.com/Mr-huzhifei/vpn.git
cd huzf-vpn
docker compose up -d
```

## البناء من المصدر

يتطلب Go 1.26.2 أو إصدارًا متوافقًا وأدوات CGO:

```bash
go test ./...
go build -o huzf main.go
```

## الترخيص والنَسب

هذا المشروع تخصيص للوحة مفتوحة المصدر. احتفظ بإشعارات حقوق النشر والتراخيص الأصلية وتراخيص التبعيات؛ راجع [`LICENSE`](./LICENSE).
