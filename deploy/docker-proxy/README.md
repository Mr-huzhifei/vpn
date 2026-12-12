# Docker + Caddy 反代部署

全部运行在 Docker 里：huzf 面板 + Caddy 反向代理，宿主机不需要 Nginx、certbot 或宝塔。Caddy 自动申请并续期证书。

## 一键部署

域名 A 记录指向本机，80/443 已放行且未被占用：

```bash
HUZF_DOMAIN=panel.example.com \
  bash <(curl -fsSL https://raw.githubusercontent.com/Mr-huzhifei/vpn/main/deploy/docker-proxy/install.sh)
```

同时反代订阅：

```bash
HUZF_DOMAIN=panel.example.com \
HUZF_SUB_DOMAIN=sub.example.com \
HUZF_EMAIL=you@example.com \
  bash <(curl -fsSL https://raw.githubusercontent.com/Mr-huzhifei/vpn/main/deploy/docker-proxy/install.sh)
```

| 变量 | 说明 |
| :--- | :--- |
| `HUZF_DOMAIN` | 面板域名（必填）；填 `:80` 只做 HTTP 反代 |
| `HUZF_SUB_DOMAIN` | 订阅域名（可选） |
| `HUZF_EMAIL` | ACME 邮箱（可选，用于到期提醒） |
| `HUZF_TAG` | 镜像 tag，默认 `latest` |
| `HUZF_DIR` | 安装目录，默认 `/opt/huzf-proxy` |
| `HUZF_ACME_STAGING` | `1` 使用 Let's Encrypt 测试环境 |

## 目录结构

```text
/opt/huzf-proxy/
├── Caddyfile              # 脚本生成，改完 docker compose restart caddy
├── docker-compose.yml     # 脚本生成
├── caddy/{data,config}/   # 证书与 Caddy 状态
└── huzf/{db,cert}/        # 面板数据
```

## 网络与端口

本方案使用 **bridge 网络**：

- 面板 `2053`、订阅 `2096` 只绑定 `127.0.0.1`，公网不能直连；
- 80/443 由 Caddy 监听；
- **入站节点端口需要手动映射**。编辑 `/opt/huzf-proxy/docker-compose.yml`，在 `huzf` 的 `ports` 下追加：

```yaml
    ports:
      - "10086:10086"
```

然后 `docker compose up -d`。

## 与其它方案对比

| 方案 | 网络 | 证书 | 节点端口 |
| :--- | :--- | :--- | :--- |
| docker-proxy（本方案） | bridge | Caddy 自动 | 需手动映射 |
| [baota](../baota/README.md) | host | 宝塔申请 | 直通 |
| [nginx](../nginx/README.md) | host | certbot | 直通 |
| [caddy](../caddy/README.md) | host | Caddy（宿主机安装） | 直通 |

> host 网络的方案不需要映射节点端口，添加即生效；bridge 方案更隔离，但每加一个节点要补一条映射。

## 排错

| 现象 | 处理 |
| :--- | :--- |
| 证书签不下来 | `docker compose logs -f caddy`；检查 DNS、80/443、安全组 |
| 502 | `docker compose ps`；查询当前 panel port/base path/TLS 设置后，对实际 URL 执行 GET 检查（不要固定 HEAD `:2053/`） |
| 节点连不上 | 是否在 `ports` 里映射了该端口并 `up -d` |
| 面板重置 | `docker compose down`，备份后删除 `huzf/db`，再 `up -d` |
