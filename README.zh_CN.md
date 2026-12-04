# huzf

基于 Xray-core 的 Web 管理面板个人定制版。本仓库维护面板源码，登录界面及面板显示名为 **huzf**。

> 个人定制分支。请遵守所在地法律法规，并在部署前自行评估安全性。

## 仓库与版本

- 作者/维护者：**huzf**。
- 面板源码仓库：[`Mr-huzhifei/vpn`](https://github.com/Mr-huzhifei/vpn)，`main` 是源码分支。
- Xray 发行资源仓库：[`Mr-huzhifei/huzf-Xray`](https://github.com/Mr-huzhifei/huzf-Xray)，资源以 `v1.0` Release 发布。
- 面板当前版本：`v1.0.0`，遵循 SemVer。面板打包发布由 `vX.Y.Z` tag 触发，不以普通 `main` 提交发布 Release。

## 安装

```bash
bash <(curl -Ls https://raw.githubusercontent.com/Mr-huzhifei/vpn/main/install.sh)
```

安装或升级前，请备份数据库和配置文件。

## Docker

```bash
git clone https://github.com/Mr-huzhifei/vpn.git
cd huzf-vpn
docker compose up -d
```

## 从源码构建

需要 Go 1.26.2 或兼容版本及 CGO 构建工具链：

```bash
go test ./...
go build -o huzf main.go
```

## 发布流程

面板与 Xray 内核版本独立：

1. 面板：将 `config/version` 与 `VERSION` 更新为相同版本，更新 `version.json` 的版本和各平台 Release 下载地址。
2. 在 `main` 分支测试后，向 `huzf-vpn` 推送 `vX.Y.Z` tag，GitHub Actions 打包并发布面板。
3. 内核：在 `huzf-Xray` 更新 `xray-version-list.json`，为各平台上传内核二进制并将所选版本标记为 `current: true`。
4. 向 `huzf-Xray` 单独推送 `vX.Y.Z` tag 发布内核；此操作不更改面板版本。

详细流程见 [`docs/release-process.md`](./docs/release-process.md)。

## 上游与许可

本项目基于上游开源项目定制，保留上游及第三方组件的版权和许可要求，详见 [`LICENSE`](./LICENSE)。本仓库的界面与命令名称统一为 **huzf**。
