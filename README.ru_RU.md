# huzf

Персональная веб-панель для управления Xray-core. Интерфейс, команды и пакеты этого репозитория используют название **huzf**.

## Репозитории и версии

- Исходный код панели: [Mr-huzhifei/vpn](https://github.com/Mr-huzhifei/vpn), ветка `main`.
- Ресурсы Xray: [Mr-huzhifei/huzf-Xray](https://github.com/Mr-huzhifei/huzf-Xray), Release `v1.0`.
- Версия панели: `v1.0.0` (SemVer). Пакеты публикуются только при отправке тега `vX.Y.Z`.
- Автор/сопровождающий: **huzf**.

## Установка

```bash
bash <(curl -Ls https://raw.githubusercontent.com/Mr-huzhifei/vpn/main/install.sh)
```

Перед обновлением сохраните резервную копию базы данных и настроек.

## Docker

```bash
git clone https://github.com/Mr-huzhifei/vpn.git
cd huzf-vpn
docker compose up -d
```

## Сборка из исходного кода

Требуются Go 1.26.2 или совместимая версия и инструменты CGO:

```bash
go test ./...
go build -o huzf main.go
```

## Лицензия и атрибуция

Этот проект — персональная модификация панели с открытым исходным кодом. Сохраняйте уведомления об авторских правах и лицензиях upstream и зависимостей; см. [`LICENSE`](./LICENSE).
