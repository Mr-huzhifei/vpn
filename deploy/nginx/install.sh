#!/bin/sh
# ========================================================
# huzf Docker + Nginx 反代 + Let's Encrypt 一键部署
# 用法：DOMAIN=panel.example.com bash <(curl -fsSL .../deploy/nginx/install.sh)
# 可选环境变量：
#   DOMAIN      面板域名（必填）
#   EMAIL       证书通知邮箱（必填）
#   SUB_DOMAIN  订阅域名（可选，如 sub.example.com）
#   HUZF_TAG    镜像标签（默认 latest）
#   HUZF_DIR    部署目录（默认 /opt/huzf）
# ========================================================
set -eu

GREEN='\033[32m'; RED='\033[31m'; YELLOW='\033[33m'; NC='\033[0m'
info()  { printf '%b\n' "${GREEN}[huzf]${NC} $*"; }
warn()  { printf '%b\n' "${YELLOW}[huzf]${NC} $*"; }
error() { printf '%b\n' "${RED}[huzf]${NC} $*" >&2; exit 1; }

[ "$(id -u)" -eq 0 ] || error "请使用 root 用户运行"
DOMAIN="${DOMAIN:-}"
EMAIL="${EMAIL:-}"
[ -n "$DOMAIN" ] || error "请通过 DOMAIN 环境变量指定面板域名"
[ -n "$EMAIL"  ] || error "请通过 EMAIL 环境变量指定证书通知邮箱"

INSTALL_DIR="${HUZF_DIR:-/opt/huzf}"
TAG="${HUZF_TAG:-latest}"
SUB_DOMAIN="${SUB_DOMAIN:-}"
COMPOSE_URL="https://raw.githubusercontent.com/Mr-huzhifei/vpn/main/deploy/docker/docker-compose.yml"
PANEL_PORT="2053"
SUB_PORT="2096"

info "huzf 部署开始：域名 ${DOMAIN}，目录 ${INSTALL_DIR}"

# 1. docker
if ! command -v docker >/dev/null 2>&1; then
    warn "未检测到 docker，正在安装..."
    curl -fsSL https://get.docker.com | sh
    systemctl enable docker >/dev/null 2>&1 || true
    systemctl start docker >/dev/null 2>&1 || true
fi
docker info >/dev/null 2>&1 || error "docker 未正常运行"
docker compose version >/dev/null 2>&1 || error "docker compose 插件缺失，请先安装"

# 2. nginx / certbot
if ! command -v nginx >/dev/null 2>&1; then
    warn "未检测到 nginx，正在安装..."
    if command -v apt-get >/dev/null 2>&1; then
        apt-get update -qq && apt-get install -y -qq nginx
    elif command -v dnf >/dev/null 2>&1; then
        dnf install -y nginx
    elif command -v yum >/dev/null 2>&1; then
        yum install -y nginx
    else
        error "无法自动安装 nginx，请手动安装后重跑"
    fi
fi
if ! command -v certbot >/dev/null 2>&1; then
    warn "未检测到 certbot，正在安装..."
    if command -v apt-get >/dev/null 2>&1; then
        apt-get install -y -qq certbot python3-certbot-nginx
    elif command -v dnf >/dev/null 2>&1; then
        dnf install -y certbot python3-certbot-nginx
    elif command -v yum >/dev/null 2>&1; then
        yum install -y certbot python3-certbot-nginx
    else
        error "无法自动安装 certbot，请手动安装后重跑"
    fi
fi

# 3. 启动 huzf 容器
mkdir -p "$INSTALL_DIR/db" "$INSTALL_DIR/cert"
cd "$INSTALL_DIR"
if [ -f docker-compose.yml ]; then
    info "复用已有 docker-compose.yml"
else
    curl -fsSL "$COMPOSE_URL" -o docker-compose.yml
fi
sed -i "s|image: ghcr.io/mr-huzhifei/vpn:.*|image: ghcr.io/mr-huzhifei/vpn:${TAG}|" docker-compose.yml
docker compose pull
docker compose up -d

# 4. Nginx 站点配置（先 HTTP，certbot 再自动补 HTTPS）
NGINX_CONF="/etc/nginx/conf.d/huzf.conf"

cat > "$NGINX_CONF" <<EOF
map \$http_upgrade \$connection_upgrade {
    default upgrade;
    ''      close;
}

server {
    listen 80;
    listen [::]:80;
    server_name ${DOMAIN} ${SUB_DOMAIN};

    location / {
        proxy_pass http://127.0.0.1:${PANEL_PORT};
        proxy_http_version 1.1;
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto \$scheme;
        proxy_set_header Upgrade \$http_upgrade;
        proxy_set_header Connection \$connection_upgrade;
        proxy_read_timeout 3600s;
        proxy_send_timeout 3600s;
    }

    location ~ ^/(sub|json|clash)/ {
        proxy_pass http://127.0.0.1:${SUB_PORT};
        proxy_http_version 1.1;
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto \$scheme;
    }
}
EOF

nginx -t || error "Nginx 配置检查失败，请查看 ${NGINX_CONF}"
systemctl enable nginx >/dev/null 2>&1 || true
systemctl reload nginx 2>/dev/null || systemctl restart nginx

# 5. 申请证书（需要 80 端口可达）
info "正在为 ${DOMAIN} 申请 Let's Encrypt 证书，请确保域名已解析到本机且 80 端口放行..."
certbot --nginx -d "$DOMAIN" --non-interactive --agree-tos -m "$EMAIL" --redirect || \
    warn "证书申请失败，请检查域名解析与 80 端口后重试：certbot --nginx -d ${DOMAIN}"
[ -n "$SUB_DOMAIN" ] && {
    certbot --nginx -d "$SUB_DOMAIN" --non-interactive --agree-tos -m "$EMAIL" --redirect || \
        warn "订阅域名证书申请失败：certbot --nginx -d ${SUB_DOMAIN}"
}

# 6. 健康检查
i=0
while [ "$i" -lt 20 ]; do
    if curl -fsS "http://127.0.0.1:${PANEL_PORT}/" >/dev/null 2>&1; then
        break
    fi
    i=$((i + 1))
    sleep 1
done
[ "$i" -lt 20 ] || warn "面板未响应，请查看：cd ${INSTALL_DIR} && docker compose logs -f"

cat <<EOF

部署完成。
  面板地址：https://${DOMAIN}/
  订阅地址：https://${DOMAIN}/sub/（按客户端生成）
  默认账号：huzf / huzf（仅新数据库，首次登录后立即修改）
  配置文件：${NGINX_CONF}
  数据目录：${INSTALL_DIR}/db

注意：
  1. 证书续期由 certbot 的 systemd timer 自动完成；
  2. 2053/2096 不要对外放行，只保留本机反代；
  3. 入站节点端口仍需单独放行，客户端直连。
EOF
