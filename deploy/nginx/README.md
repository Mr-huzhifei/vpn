# Nginx 反向代理部署 huzf

适用于已有 Nginx 或想用 Nginx + Let's Encrypt 的服务器，容器用 host 网络，Nginx 把域名反代到 `127.0.0.1:2053`。

```
浏览器 ──> https://panel.域名.com ──> Nginx ──> 127.0.0.1:2053 面板
客户端 ──> 服务器IP:节点端口 ──────────────> Xray 直连
```

## 一键部署

域名需已解析到本机，80 端口可达：

```bash
DOMAIN=panel.example.com EMAIL=you@example.com \
  bash <(curl -fsSL https://raw.githubusercontent.com/Mr-huzhifei/vpn/main/deploy/nginx/install.sh)
```

带独立订阅域名：

```bash
DOMAIN=panel.example.com SUB_DOMAIN=sub.example.com EMAIL=you@example.com \
  bash <(curl -fsSL https://raw.githubusercontent.com/Mr-huzhifei/vpn/main/deploy/nginx/install.sh)
```

脚本需要 root、Docker Compose 插件和受支持的包管理器；会尝试安装 Docker / Nginx / certbot，写入站点配置并尝试申请证书。证书申请失败时脚本仍继续，HTTPS 不一定可用；先检查 DNS、80 端口与安全组，再手动重试 certbot。新数据库或仍使用默认凭据的数据库会在启动容器前改为随机凭据和根路径，凭据会在安装输出中显示一次。

## 手动配置

如果不想用脚本，先启动容器：

```bash
mkdir -p /opt/huzf && cd /opt/huzf
curl -fsSL https://raw.githubusercontent.com/Mr-huzhifei/vpn/main/deploy/docker/docker-compose.yml -o docker-compose.yml
docker compose up -d
```

再写入 `/etc/nginx/conf.d/huzf.conf`：

```nginx
map $http_upgrade $connection_upgrade {
    default upgrade;
    ''      close;
}

server {
    listen 80;
    server_name panel.example.com;

    location / {
        proxy_pass http://127.0.0.1:2053;
        proxy_http_version 1.1;
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
        proxy_set_header Upgrade $http_upgrade;
        proxy_set_header Connection $connection_upgrade;
        proxy_read_timeout 3600s;
        proxy_send_timeout 3600s;
    }

    location ~ ^/(sub|json|clash)/ {
        proxy_pass http://127.0.0.1:2096;
        proxy_http_version 1.1;
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-Proto $scheme;
    }
}
```

```bash
nginx -t && systemctl reload nginx
certbot --nginx -d panel.example.com --agree-tos -m you@example.com --redirect
```

## 安全要点

- 只放行 80/443 和入站节点端口，2053/2096 仅本机可用；
- WebSocket 必须带 `Upgrade` / `Connection` 头，否则面板实时状态不刷新；
- 订阅路径为 `/sub/`、`/json/`、`/clash/`，不要和面板根路径冲突；
- 节点端口使用 Xray 原生协议，**不要**加进 Nginx 反代。

## 排错

| 现象 | 处理 |
| :--- | :--- |
| 502 Bad Gateway | `docker compose ps` 看容器；查询实际 panel scheme/port/base path 后用 GET 探测（原生设置可能不是 `http://127.0.0.1:2053/`） |
| 面板不断重连 | 检查 WebSocket 头是否透传 |
| 证书申请失败 | 确认 DNS 解析、80 端口、安全组 |
| 订阅 404 | 确认面板设置中订阅已启用，端口为 2096 |
