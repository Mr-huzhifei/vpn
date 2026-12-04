#!/bin/sh
# ========================================================
# huzf + Caddy 全 Docker 反代部署（自动 HTTPS）
# 宿主机不需要安装 Nginx / 证书工具
#
# 用法：
#   HUZF_DOMAIN=panel.example.com bash <(curl -fsSL https://raw.githubusercontent.com/Mr-huzhifei/vpn/main/deploy/docker-proxy/install.sh)
#
# 可选环境变量：
#   HUZF_DOMAIN       面板域名（必填；填 :80 则跳过 HTTPS，仅做 HTTP 反代）
#   HUZF_SUB_DOMAIN   订阅域名（可选）
#   HUZF_EMAIL        ACME 邮箱（可选）
#   HUZF_TAG          镜像 tag，默认 latest
#   HUZF_DIR          安装目录，默认 /opt/huzf-proxy
#   HUZF_ACME_STAGING 1 = 使用 Let's Encrypt 测试环境
# ========================================================
set -eu

GREEN='\033[32m'; RED='\033[31m'; YELLOW='\033[33m'; NC='\033[0m'
info()  { printf '%b\n' "${GREEN}[huzf]${NC} $*"; }
warn()  { printf '%b\n' "${YELLOW}[huzf]${NC} $*"; }
error() { printf '%b\n' "${RED}[huzf]${NC} $*" >&2; exit 1; }

TAG="${HUZF_TAG:-latest}"
INSTALL_DIR="${HUZF_DIR:-/opt/huzf-proxy}"
DOMAIN="${HUZF_DOMAIN:-}"
SUB_DOMAIN="${HUZF_SUB_DOMAIN:-}"
EMAIL="${HUZF_EMAIL:-}"
ACME_STAGING="${HUZF_ACME_STAGING:-0}"

[ -n "$DOMAIN" ] || error "请设置面板域名：HUZF_DOMAIN=panel.example.com（只做 HTTP 反代可填 :80）"

command -v docker >/dev/null 2>&1 || error "未检测到 docker，请先安装：curl -fsSL https://get.docker.com | sh"
docker compose version >/dev/null 2>&1 || error "docker compose 插件未安装"

for p in 80 443; do
    if ss -tln 2>/dev/null | grep -q ":$p " || netstat -tln 2>/dev/null | grep -q ":$p "; then
        error "端口 $p 已被占用（可能已装 Nginx/宝塔）。请先停掉占用服务，或改用 deploy/baota/install.sh"
    fi
done
for p in 2053 2096; do
    if ss -tln 2>/dev/null | grep -q ":$p " || netstat -tln 2>/dev/null | grep -q ":$p "; then
        warn "端口 $p 已被占用，确认不是其他 huzf 实例"
    fi
done

mkdir -p "$INSTALL_DIR/caddy/data" "$INSTALL_DIR/caddy/config" \
         "$INSTALL_DIR/huzf/db" "$INSTALL_DIR/huzf/cert"
cd "$INSTALL_DIR"

# 1. Caddyfile
{
    echo "# 由 install.sh 生成，修改后执行 docker compose restart caddy"
    echo "{"
    [ -n "$EMAIL" ] && echo "    email ${EMAIL}"
    if [ "$ACME_STAGING" = "1" ]; then
        echo "    acme_ca https://acme-staging-v02.api.letsencrypt.org/directory"
    fi
    echo "}"
    echo
    echo "${DOMAIN} {"
    echo "    encode zstd gzip"
    echo "    reverse_proxy huzf:2053"
    echo "}"
    if [ -n "$SUB_DOMAIN" ]; then
        echo
        echo "${SUB_DOMAIN} {"
        echo "    encode zstd gzip"
        echo "    reverse_proxy huzf:2096"
        echo "}"
    fi
} > Caddyfile
info "已生成 Caddyfile：面板域名 ${DOMAIN}${SUB_DOMAIN:+，订阅域名 $SUB_DOMAIN}"

# 2. compose
cat > docker-compose.yml <<EOF
services:
  huzf:
    image: ghcr.io/mr-huzhifei/vpn:${TAG}
    container_name: huzf
    restart: unless-stopped
    # bridge 网络：面板/订阅只绑 127.0.0.1，入站节点端口需在 ports 下逐个映射
    expose:
      - "2053"
      - "2096"
    ports:
      # 入站节点端口在这里追加，例如：
      # - "10086:10086"
      - "127.0.0.1:2053:2053"
      - "127.0.0.1:2096:2096"
    volumes:
      - ./huzf/db/:/etc/x-ui/
      - ./huzf/cert/:/root/cert/
    environment:
      TZ: Asia/Shanghai
      XRAY_VMESS_AEAD_FORCED: "false"
      XUI_ENABLE_FAIL2BAN: "true"
    tty: true

  caddy:
    image: caddy:2-alpine
    container_name: huzf-caddy
    restart: unless-stopped
    depends_on:
      - huzf
    ports:
      - "80:80"
      - "443:443"
      - "443:443/udp"
    volumes:
      - ./Caddyfile:/etc/caddy/Caddyfile:ro
      - ./caddy/data:/data
      - ./caddy/config:/config
EOF

# 3. 启动
info "拉取镜像 ghcr.io/mr-huzhifei/vpn:${TAG} 与 caddy:2-alpine ..."
docker compose pull
docker compose up -d

i=0
while [ "$i" -lt 20 ]; do
    if curl -fsS http://127.0.0.1:2053/ >/dev/null 2>&1; then
        break
    fi
    i=$((i + 1))
    sleep 1
done
[ "$i" -lt 20 ] || warn "面板暂未响应：cd ${INSTALL_DIR} && docker compose logs -f huzf"

if [ "$DOMAIN" = ":80" ]; then
    info "已按纯 HTTP 模式反代，访问 http://服务器IP/"
else
    info "等待 Caddy 签发证书（首次通常 10~60 秒）..."
    ok=0
    for _ in 1 2 3 4 5 6 7 8 9 10 11 12; do
        sleep 5
        if curl -fsS -o /dev/null "https://${DOMAIN}/"; then ok=1; break; fi
    done
    if [ "$ok" = "1" ]; then
        info "HTTPS 就绪：https://${DOMAIN}/"
    else
        warn "证书尚未就绪，检查域名解析、80/443 放行，然后查看：docker compose logs -f caddy"
    fi
fi

cat <<EOF

部署完成。
  面板：https://${DOMAIN}/（默认 admin/admin，登录后立即改密码并开启 TOTP）
${SUB_DOMAIN:+  订阅：https://${SUB_DOMAIN}/sub/<subId>
}  入站节点端口：编辑 ${INSTALL_DIR}/docker-compose.yml 的 ports 追加 "端口:端口"，再 docker compose up -d
  2053/2096 只绑定 127.0.0.1，公网只能经 80/443 反代进入
  卸载：bash <(curl -fsSL https://raw.githubusercontent.com/Mr-huzhifei/vpn/main/deploy/uninstall.sh)
EOF
