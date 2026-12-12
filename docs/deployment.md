# huzf 部署手册

本文按场景整理 huzf 的部署方式。所有方式最终都只暴露两类端口：**面板入口**（域名或 2053）和 **节点端口**（Xray 直连）。订阅端口 2096 建议同样只留在本机反代。

## 部署方式对比

| 方式 | 适用场景 | 命令 |
| :--- | :--- | :--- |
| Linux 一键安装 | 裸机、无 Docker | `bash <(curl -Ls .../install.sh)` |
| Docker 一键部署 | 已有或允许安装 Docker | `bash <(curl -fsSL .../deploy/docker/install.sh)` |
| 宝塔反代 | 国内服务器、已有宝塔 | `bash <(curl -fsSL .../deploy/baota/install.sh)` |
| Nginx 反代 | 已有 Nginx，需要域名 + HTTPS | `DOMAIN=... EMAIL=... bash <(curl -fsSL .../deploy/nginx/install.sh)` |
| Caddy 反代 | 希望自动证书、配置最简 | `DOMAIN=... bash <(curl -fsSL .../deploy/caddy/install.sh)` |

仓库地址统一为 `https://github.com/Mr-huzhifei/vpn`。

---

## 一、Linux 一键安装

```bash
bash <(curl -Ls https://raw.githubusercontent.com/Mr-huzhifei/vpn/main/install.sh)
```

指定版本：

```bash
bash <(curl -Ls https://raw.githubusercontent.com/Mr-huzhifei/vpn/main/install.sh) v1.0.0
```

安装位置：

| 内容 | 路径 |
| :--- | :--- |
| 面板程序与 Xray | `/usr/local/huzf/` |
| Xray 内核 | `/usr/local/huzf/bin/xray` |
| 数据库 | `/etc/huzf/huzf.db` |
| 日志 | `/var/log/huzf/` |
| 管理脚本 | `/usr/bin/huzf` |

安装过程会：

1. 拉取系统对应架构的面板包；
2. 下载并安装 Xray 内核；
3. 生成随机用户名、密码和面板根路径；
4. 引导配置 Let's Encrypt（域名或 IP）或自定义证书；
5. 注册 systemd / OpenRC 服务。

安装完成后用 `huzf` 进入管理菜单，或直接使用子命令。

---

## 二、Docker 部署

### 一键脚本

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/Mr-huzhifei/vpn/main/deploy/docker/install.sh)
```

可用变量：

| 变量 | 默认 | 说明 |
| :--- | :--- | :--- |
| `HUZF_DIR` | `/opt/huzf` | 部署目录 |
| `HUZF_TAG` | `latest` | GHCR 镜像标签 |
| `TZ` | `Asia/Shanghai` | 时区 |

### Compose

```bash
git clone https://github.com/Mr-huzhifei/vpn.git
cd vpn
docker compose pull && docker compose up -d --no-build  # 拉取并运行 GHCR 镜像
docker compose up -d --build                           # 本地构建
```

### docker run

```bash
mkdir -p db cert
docker run -d \
  --name huzf \
  --network host \
  --restart unless-stopped \
  -e TZ=Asia/Shanghai \
  -e XRAY_VMESS_AEAD_FORCED=false \
  -e HUZF_ENABLE_FAIL2BAN=false \
  -v "$PWD/db/:/etc/huzf/" \
  -v "$PWD/cert/:/root/cert/" \
  ghcr.io/mr-huzhifei/vpn:latest
```

### 容器内路径

镜像固定以下环境变量，避免 Xray 找不到配置和 Geo 数据：

| 变量 | 值 |
| :--- | :--- |
| `HUZF_BIN_FOLDER` | Executable-adjacent `bin/` (resolves to `/app/bin` in Docker) |
| `HUZF_DB_FOLDER` | `/etc/huzf` |
| `XRAY_BINARY_PATH` | `/usr/local/huzf/bin/xray` |
| `XRAY_LOCATION_ASSET` | `/app/bin` |

容器内 `geoip.dat` / `geosite.dat` 位于 `/app/bin`，由构建阶段下载。

### 数据库迁移

新版本数据库文件为 `huzf.db`。首次启动时，如果同目录存在旧的 `x-ui.db`：

1. 使用 SQLite `VACUUM INTO` 生成一致性快照（包含已提交的 WAL 内容）；
2. 校验快照完整性；
3. 安装为 `huzf.db`，**保留** `x-ui.db` 不删除；
4. 迁移失败则启动报错，不会静默创建空库。

确认面板数据正常后再手动删除旧库：

```bash
rm -f db/x-ui.db db/x-ui.db-wal db/x-ui.db-shm
```

---

## 三、宝塔面板 + Nginx 反代

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/Mr-huzhifei/vpn/main/deploy/baota/install.sh)
```

完整文档：[deploy/baota/README.md](../deploy/baota/README.md)

要点：

- 容器使用 host 网络；
- 宝塔站点选择「纯静态」，反向代理到 `http://127.0.0.1:2053`；
- 订阅可反代到 `http://127.0.0.1:2096`；
- 节点端口在宝塔「安全」中单独放行，客户端直连。

---

## 四、Nginx 反代（手动管理）

```bash
DOMAIN=panel.example.com EMAIL=you@example.com \
  bash <(curl -fsSL https://raw.githubusercontent.com/Mr-huzhifei/vpn/main/deploy/nginx/install.sh)
```

完整配置示例：[deploy/nginx/README.md](../deploy/nginx/README.md)

必须透传 WebSocket 头，否则面板实时状态不会刷新：

```nginx
proxy_http_version 1.1;
proxy_set_header Upgrade $http_upgrade;
proxy_set_header Connection $connection_upgrade;
```

---

## 五、Caddy 反代

```bash
DOMAIN=panel.example.com \
  bash <(curl -fsSL https://raw.githubusercontent.com/Mr-huzhifei/vpn/main/deploy/caddy/install.sh)
```

Caddy 自动申请和续期证书，并默认处理 WebSocket。完整配置见 [deploy/caddy/README.md](../deploy/caddy/README.md)。

---

## 六、端口与防火墙

| 端口 | 用途 | 公网建议 |
| :--- | :--- | :--- |
| 80 / 443 | 域名入口、证书签发 | 放行 |
| 2053 | 面板 HTTP 端口 | 不放行，走反代 |
| 2096 | 订阅端口 | 不放行，走反代或按需放行 |
| 入站节点端口 | 客户端直连 | 按需放行，尽量限制来源 |

---

## 七、升级与回滚

### systemd 安装

```bash
huzf update            # 升级到最新
huzf legacy            # 切换到指定历史版本
```

### Docker

```bash
cd /opt/huzf
docker compose pull
docker compose up -d
```

升级前备份数据库：

```bash
cp -a db "db.backup.$(date +%Y%m%d-%H%M%S)"
```

回滚时把旧版本镜像标签写回 compose 的 `image` 行并重新 `up -d`，或按备份恢复数据库目录。

---

## 八、常见问题

| 现象 | 排查 |
| :--- | :--- |
| Xray 启动报 `failed to open geoip.dat` | 确认 `XRAY_LOCATION_ASSET` 指向 `/app/bin`，且该目录存在 `geoip.dat` |
| 面板能开但数据为空 | 检查 `db/` 挂载路径；确认 `huzf.db` 是否在预期目录 |
| 反代 502 | `docker compose ps`；检查实际 scheme/port/base path 并使用 GET 探测，而非固定 HEAD `:2053/` |
| 面板频繁重连 | 反代未透传 WebSocket 头 |
| 节点连不上 | Xray 是否监听该端口；防火墙与云安全组是否放行 |
| 证书申请失败 | 域名解析、80 端口、云厂商安全组 |
