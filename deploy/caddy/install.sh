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
SUB_DOMAIN="${SUB_DOMAIN:-}"

valid_domain() {
    case "$1" in
        ''|*[!A-Za-z0-9.-]*|.*|*.|*..*) return 1 ;;
        *.*) ;;
        *) return 1 ;;
    esac
    domain=$1
    [ "${#domain}" -le 253 ] || return 1
    old_ifs=$IFS
    IFS=.
    set -- $domain
    IFS=$old_ifs
    for label do
        case "$label" in ''|-*|*-) return 1 ;; esac
        [ "${#label}" -le 63 ] || return 1
    done
    return 0
}
valid_domain "$DOMAIN" || error 'DOMAIN must be a plain DNS name (no URL, port, path, or wildcard).'
if [ -n "$SUB_DOMAIN" ]; then
    valid_domain "$SUB_DOMAIN" || error 'SUB_DOMAIN must be a plain DNS name (no URL, port, path, or wildcard).'
    [ "$SUB_DOMAIN" != "$DOMAIN" ] || error 'SUB_DOMAIN must differ from DOMAIN.'
fi
TAG="${HUZF_TAG:-latest}"
case "$TAG" in ''|*[!A-Za-z0-9_.-]*|-*|.*) error 'HUZF_TAG must be a valid Docker tag.' ;; esac

INSTALL_DIR="${HUZF_DIR:-/opt/huzf}"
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
CREDENTIALS_HELPER=$(mktemp "$INSTALL_DIR/.initialize-credentials.XXXXXX") || error "无法准备凭据初始化脚本"
if ! curl -fsSL https://raw.githubusercontent.com/Mr-huzhifei/vpn/main/deploy/docker/initialize-credentials.sh -o "$CREDENTIALS_HELPER"; then
    rm -f "$CREDENTIALS_HELPER"
    error "下载凭据初始化脚本失败；容器尚未启动"
fi
if ! HELPER_OUTPUT=$(sh "$CREDENTIALS_HELPER"); then
    rm -f "$CREDENTIALS_HELPER"
    error "设置安全凭据失败；容器尚未启动"
fi
rm -f "$CREDENTIALS_HELPER"
printf '%s\n' "$HELPER_OUTPUT" | grep -v '^PANEL_INFO'
PANEL_INFO=$(printf '%s\n' "$HELPER_OUTPUT" | awk -F '\t' '/^PANEL_INFO\t/ {print; exit}')
[ -n "$PANEL_INFO" ] || error "凭据初始化器未返回面板连接信息"
PANEL_PORT=$(printf '%s\n' "$PANEL_INFO" | awk -F '\t' '{print $2}')
PANEL_PATH=$(printf '%s\n' "$PANEL_INFO" | awk -F '\t' '{print $3}')
PANEL_SCHEME=$(printf '%s\n' "$PANEL_INFO" | awk -F '\t' '{print $4}')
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

# 4. Caddyfile: use the actual panel port and TLS state from its database.
CADDYFILE="/etc/caddy/Caddyfile"
mkdir -p "$(dirname "$CADDYFILE")"
CADDYFILE_TEMP="${CADDYFILE}.huzf.$$"
CADDYFILE_BACKUP=""
if [ -e "$CADDYFILE" ]; then
    CADDYFILE_BACKUP="${CADDYFILE}.huzf.backup.$(date +%Y%m%d-%H%M%S).$$"
    cp -p "$CADDYFILE" "$CADDYFILE_BACKUP" || error "无法备份现有配置：${CADDYFILE}"
    warn "已备份现有 Caddy 配置：${CADDYFILE_BACKUP}"
fi
if [ "$PANEL_SCHEME" = https ]; then
    PANEL_PROXY=$(printf 'reverse_proxy https://127.0.0.1:%s {\n    transport http {\n        tls_insecure_skip_verify\n    }\n}' "$PANEL_PORT")
else
    PANEL_PROXY="reverse_proxy 127.0.0.1:${PANEL_PORT}"
fi
PANEL_PATH=${PANEL_PATH%/}
[ -n "$PANEL_PATH" ] || PANEL_PATH=/
case "$PANEL_PATH" in
    /*) ;;
    *) error 'Panel base path must begin with /.' ;;
esac
case "$PANEL_PATH" in *[!A-Za-z0-9/_~.-]*|*//*|*/../*|*/..|*/./*|*/.) error 'Panel base path contains unsupported characters.' ;; esac
if [ "$PANEL_PATH" = / ]; then
    PANEL_HANDLERS=$(printf 'handle {\n    %s\n}' "$PANEL_PROXY")
else
    PANEL_HANDLERS=$(printf 'redir / %s/\nredir %s %s/\nhandle %s/* {\n    %s\n}' "$PANEL_PATH" "$PANEL_PATH" "$PANEL_PATH" "$PANEL_PATH" "$PANEL_PROXY")
fi
SUB_ROUTES=''
if [ -z "$SUB_DOMAIN" ]; then
    SUB_ROUTES=$(printf 'handle /sub/* {\n    reverse_proxy 127.0.0.1:2096\n}\nhandle /json/* {\n    reverse_proxy 127.0.0.1:2096\n}\nhandle /clash/* {\n    reverse_proxy 127.0.0.1:2096\n}\n')
fi
if [ -n "$SUB_DOMAIN" ]; then
    cat > "$CADDYFILE_TEMP" <<EOF
${DOMAIN} {
    ${PANEL_HANDLERS}
}

${SUB_DOMAIN} {
    reverse_proxy 127.0.0.1:2096
}
EOF
else
    cat > "$CADDYFILE_TEMP" <<EOF
${DOMAIN} {
${SUB_ROUTES}    ${PANEL_HANDLERS}
}
EOF
fi

if ! caddy validate --config "$CADDYFILE_TEMP" --adapter caddyfile >/dev/null 2>&1; then
    rm -f "$CADDYFILE_TEMP"
    error "生成的 Caddyfile 校验失败；现有配置未修改。"
fi
mv -f "$CADDYFILE_TEMP" "$CADDYFILE" || error "无法安装新配置到 ${CADDYFILE}"
if ! caddy validate --config "$CADDYFILE" --adapter caddyfile >/dev/null 2>&1; then
    [ -z "$CADDYFILE_BACKUP" ] || cp -p "$CADDYFILE_BACKUP" "$CADDYFILE"
    error "Caddyfile 校验失败，已尝试恢复旧配置。"
fi
systemctl enable caddy >/dev/null 2>&1 || true
if ! systemctl reload caddy 2>/dev/null && ! systemctl restart caddy; then
    if [ -n "$CADDYFILE_BACKUP" ]; then
        cp -p "$CADDYFILE_BACKUP" "$CADDYFILE"
        systemctl reload caddy 2>/dev/null || systemctl restart caddy 2>/dev/null || true
    fi
    error "Caddy 无法加载新配置；已尝试恢复旧配置。"
fi

# 5. Health check the configured panel port and base path.
i=0
while [ "$i" -lt 20 ]; do
    if [ "$PANEL_SCHEME" = https ]; then
        panel_ready=$(curl -k -sS -o /dev/null -w '%{http_code}' --max-time 3 "https://127.0.0.1:${PANEL_PORT}${PANEL_PATH}" 2>/dev/null || true)
    else
        panel_ready=$(curl -sS -o /dev/null -w '%{http_code}' --max-time 3 "http://127.0.0.1:${PANEL_PORT}${PANEL_PATH}" 2>/dev/null || true)
    fi
    case "$panel_ready" in [2-4][0-9][0-9]) break ;; esac
    i=$((i + 1))
    sleep 1
done
[ "$i" -lt 20 ] || warn "面板未响应，请查看：cd ${INSTALL_DIR} && docker compose logs -f"

if [ "$PANEL_PATH" = / ]; then PANEL_URL_PATH=/; else PANEL_URL_PATH="${PANEL_PATH%/}/"; fi
cat <<EOF

部署完成。
  面板地址：https://${DOMAIN}${PANEL_URL_PATH}
  订阅地址：https://${DOMAIN}/sub/（或独立订阅域名）
  新数据库凭据已在上方显示（仅显示一次）
  Caddyfile：${CADDYFILE}

Caddy 会自动申请并续期证书，前提是：
  1. 域名已解析到本机；
  2. 80 与 443 端口可达；
  3. 若启用了防火墙，先放行 80/443。
EOF
