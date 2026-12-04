# huzf

A personal web-panel distribution for managing Xray-core. The login screen and visible panel branding use **huzf**. This repository contains the panel source code.

> Personal-use customization. Follow applicable laws and assess your deployment security before installation.

## Repositories and versions

- Author/maintainer: **huzf**.
- Panel source: [`Mr-huzhifei/vpn`](https://github.com/Mr-huzhifei/vpn). The `main` branch contains source code.
- Xray release assets: [`Mr-huzhifei/huzf-Xray`](https://github.com/Mr-huzhifei/huzf-Xray); its SemVer tags are independent from panel tags (both start at `v1.0.0`).
- Panel version: `v1.0.0` (Semantic Versioning). Panel packages are built from `vX.Y.Z` tags; ordinary `main` commits do not publish a Release.

## Install

```bash
bash <(curl -Ls https://raw.githubusercontent.com/Mr-huzhifei/vpn/main/install.sh)
```

Back up your database and configuration before installing or upgrading.

## Docker

```bash
git clone https://github.com/Mr-huzhifei/vpn.git
cd huzf-vpn
docker compose up -d
```

## Build from source

Requires Go 1.26.2 (or compatible) and a CGO toolchain:

```bash
go test ./...
go build -o huzf main.go
```

## Release process

Panel and Xray versions are independent:

- Panel: update `config/version`, root `VERSION`, and `version.json`; push a `vX.Y.Z` tag in `huzf-vpn` to build/publish panel-only packages.
- Xray: update `xray-version-list.json` and assets, then push a separate `vX.Y.Z` tag in `huzf-Xray`.
- Detailed steps and manifest schemas: [`docs/release-process.md`](./docs/release-process.md).

## Upstream and license

This project is a personal customization of an upstream open-source panel. Preserve all upstream and third-party copyright and license notices. See [`LICENSE`](./LICENSE). The user-facing product and command name in this repository is **huzf**.
