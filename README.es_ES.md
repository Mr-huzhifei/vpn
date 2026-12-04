# huzf

Panel web personal para administrar Xray-core. La interfaz, los comandos y los paquetes de este repositorio usan el nombre **huzf**.

## Repositorios y versiones

- Código fuente del panel: [Mr-huzhifei/vpn](https://github.com/Mr-huzhifei/vpn), rama `main`.
- Recursos de Xray: [Mr-huzhifei/huzf-Xray](https://github.com/Mr-huzhifei/huzf-Xray), Release `v1.0`.
- Versión del panel: `v1.0.0` (SemVer). Los paquetes se publican solo al enviar una etiqueta `vX.Y.Z`.
- Autor/mantenedor: **huzf**.

## Instalación

```bash
bash <(curl -Ls https://raw.githubusercontent.com/Mr-huzhifei/vpn/main/install.sh)
```

Haz una copia de seguridad de la base de datos y la configuración antes de actualizar.

## Docker

```bash
git clone https://github.com/Mr-huzhifei/vpn.git
cd huzf-vpn
docker compose up -d
```

## Compilación

Se requiere Go 1.26.2 o compatible y una toolchain CGO:

```bash
go test ./...
go build -o huzf main.go
```

## Licencia y atribución

Este proyecto es una personalización de un panel de código abierto. Conserva los avisos de copyright y licencia de los autores originales y las dependencias; consulta [`LICENSE`](./LICENSE).
