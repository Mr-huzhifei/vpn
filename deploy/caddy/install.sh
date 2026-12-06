#!/bin/sh
# ========================================================
# huzf + Caddy 一键部署（自动 HTTPS）
# 用法：DOMAIN=panel.example.com bash <(curl -fsSL .../deploy/caddy/install.sh)
# 可选环境变量：
#   DOMAIN      面板域名（必填）
#   SUB_DOMAIN  订阅域名（可选）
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
[ -n "$DOMAIN" ] || error "请通过 DOMAIN 环境变量指定面板域名"

INSTALL_DIR="${HUZF_DIR:-/opt/huzf}"
TAG="${HUZF_TAG:-latest}"
SUB_DOMAIN="${SUB_DOMAIN:-}"
COMPOSE_URL="https://raw.githubusercontent.com/Mr-huzhifei/vpn/main/deploy/docker/docker-compose.yml"

info "huzf + Caddy 部署开始：域名 ${DOMAIN}"

# 1. docker
if ! command -v docker >/dev/null 2>&1; then
    warn "未检测到 docker，正在安装..."
    curl -fsSL https://get.docker.com | sh
    systemctl enable docker >/dev/null 2>&1 || true
    systemctl start docker  >/dev/null 2>&1 || true
fi
docker info >/dev/null 2>&1 || error "docker 未正常运行"
docker compose version >/dev/null 2>&1 || error "docker compose 插件缺失，请先安装"

# 2. 启动 huzf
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

# 3. caddy
if ! command -v caddy >/dev/null 2>&1; then
    warn "未检测到 caddy，正在安装..."
    if command -v apt-get >/dev/null 2>&1; then
        apt-get update -qq
        apt-get install -y -qq debian-keyring debian-archive-keyring apt-transport-https curl gnupg
        curl -1sLf 'https://dl.cloudsmith.io/public/caddy/stable/gpg.key' | gpg --dearmor -o /usr/share/keyrings/caddy-stable-archive-keyring.gpg
        curl -1sLf 'https://dl.cloudsmith.io/public/caddy/stable/debian.deb.txt' | tee /etc/apt/sources.list.d/caddy-stable.list >/dev/null
        apt-get update -qq && apt-get install -y -qq caddy
    elif command -v dnf >/dev/null 2>&1; then
        dnf install -y 'dnf-command(copr)'
        dnf copr enable -y @caddy/caddy
        dnf install -y caddy
    elif command -v yum >/dev/null 2>&1; then
        yum install -y yum-plugin-copr
        yum copr enable -y @caddy/caddy
        yum install -y caddy
    else
        error "无法自动安装 caddy，请参考 https://caddyserver.com/docs/install 手动安装"
    fi
fi

# 4. Caddyfile
CADDYFILE="/etc/caddy/Caddyfile"
if [ -n "$SUB_DOMAIN" ]; then
    cat > "$CADDYFILE" <<EOF
${DOMAIN} {
    reverse_proxy 127.0.0.1:2053
}

${SUB_DOMAIN} {
    reverse_proxy 127.0.0.1:2096
}
EOF
else
    cat > "$CADDYFILE" <<EOF
${DOMAIN} {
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
EOF
fi

caddy validate --config "$CADDYFILE" >/dev/null 2>&1 || error "Caddyfile 校验失败，请查看 ${CADDYFILE}"
systemctl enable caddy >/dev/null 2>&1 || true
systemctl reload caddy 2>/dev/null || systemctl restart caddy

# 5. 健康检查
i=0
while [ "$i" -lt 20 ]; do
    if curl -fsS "http://127.0.0.1:2053/" >/dev/null 2>&1; then
        break
    fi
    i=$((i + 1))
    sleep 1
done
[ "$i" -lt 20 ] || warn "面板未响应，请查看：cd ${INSTALL_DIR} && docker compose logs -f"

cat <<EOF

部署完成。
  面板地址：https://${DOMAIN}/
  订阅地址：https://${DOMAIN}/sub/（或独立订阅域名）
  默认账号：huzf / huzf（仅新数据库，首次登录后立即修改）
  Caddyfile：${CADDYFILE}

Caddy 会自动申请并续期证书，前提是：
  1. 域名已解析到本机；
  2. 80 与 443 端口可达；
  3. 若启用了防火墙，先放行 80/443。
EOF
