# huzf

پنل وب شخصی برای مدیریت Xray-core. نام رابط کاربری، فرمان‌ها و بسته‌های این مخزن **huzf** است.

## مخازن و نسخه‌ها

- کد منبع پنل: [Mr-huzhifei/vpn](https://github.com/Mr-huzhifei/vpn)، شاخه `main`.
- فایل‌های Xray: [Mr-huzhifei/huzf-Xray](https://github.com/Mr-huzhifei/huzf-Xray)، انتشار `v1.0`.
- نسخه پنل: `v1.0.0` بر اساس SemVer. بسته‌ها فقط با push تگ `vX.Y.Z` منتشر می‌شوند.
- نویسنده/نگه‌دارنده: **huzf**.

## نصب

```bash
bash <(curl -Ls https://raw.githubusercontent.com/Mr-huzhifei/vpn/main/install.sh)
```

پیش از ارتقا از پایگاه داده و تنظیمات پشتیبان بگیرید.

## Docker

```bash
git clone https://github.com/Mr-huzhifei/vpn.git
cd huzf-vpn
docker compose up -d
```

## ساخت از منبع

به Go 1.26.2 یا نسخه سازگار و ابزارهای CGO نیاز است:

```bash
go test ./...
go build -o huzf main.go
```

## مجوز و انتساب

این پروژه سفارشی‌سازی یک پنل متن‌باز است. اعلان‌های حق نشر و مجوزهای upstream و وابستگی‌ها را حفظ کنید؛ [`LICENSE`](./LICENSE) را ببینید.
