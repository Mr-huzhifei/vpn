# Caddy 反向代理部署 huzf

Caddy 自动申请和续期 TLS 证书，配置最简单，适合不想手动折腾 certbot 的场景。主机级安装脚本会备份后替换 `/etc/caddy/Caddyfile`；已有配置先检查生成的备份，确认可回滚。Docker bridge 方案则使用 `/opt/huzf-proxy/Caddyfile`，不改写主机配置。

## 一键部署

域名解析到本机、80/443 可达后执行。主机级 Caddy 脚本会备份并替换 `/etc/caddy/Caddyfile`；已有配置先审阅备份。脚本创建的新数据库使用随机凭据和根路径，登录信息会显示一次：

```bash
DOMAIN=panel.example.com \
  bash <(curl -fsSL https://raw.githubusercontent.com/Mr-huzhifei/vpn/main/deploy/caddy/install.sh)
```

带独立订阅域名：

```bash
DOMAIN=panel.example.com SUB_DOMAIN=sub.example.com \
  bash <(curl -fsSL https://raw.githubusercontent.com/Mr-huzhifei/vpn/main/deploy/caddy/install.sh)
```

## 手动配置

```bash
mkdir -p /opt/huzf && cd /opt/huzf
curl -fsSL https://raw.githubusercontent.com/Mr-huzhifei/vpn/main/deploy/docker/docker-compose.yml -o docker-compose.yml
docker compose up -d
```

同域反代 `/etc/caddy/Caddyfile`：

```caddyfile
panel.example.com {
    handle /sub/* {
        reverse_proxy 127.0.0.1:2096
    }
    handle /json/* {
        reverse_proxy 127.0.0.1:2096
    }
    handle /clash/* {
        reverse_proxy 127.0.0.1:2096
    }
    handle {
        reverse_proxy 127.0.0.1:2053
    }
}
```

或独立订阅域名：

```caddyfile
panel.example.com {
    reverse_proxy 127.0.0.1:2053
}

sub.example.com {
    reverse_proxy 127.0.0.1:2096
}
```

```bash
caddy validate --config /etc/caddy/Caddyfile
systemctl reload caddy
```

## 说明

- Caddy 默认自动处理 WebSocket 升级，无需额外配置 `Upgrade` 头；
- 一键脚本会读取数据库当前面板端口和根路径并生成对应反代；若面板已有自签证书，Caddy 上游使用 TLS 且跳过上游证书校验（客户端到 Caddy 的公网 TLS 仍由 Caddy 正常签发）；
- 证书自动续期，无需 cron；
- 反向代理只覆盖 2053 / 2096，节点端口仍由 Xray 直接监听；
- 如果同域反代订阅路径，面板设置里的订阅根路径应与 `/sub/`、`/json/`、`/clash/` 一致。

## 排错

| 现象 | 处理 |
| :--- | :--- |
| 证书申请失败 | `journalctl -u caddy -n 50`；检查域名解析与 80/443 |
| 502 | 容器未运行或端口冲突，`docker compose ps`；核对数据库实际 panel port/base path 与反代目标 |
| 订阅路径 404 | 确认订阅已启用，且路径未被面板根路径占用 |
