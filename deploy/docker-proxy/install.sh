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
case "$TAG" in ''|*[!A-Za-z0-9_.-]*|-*|.*) error 'HUZF_TAG must be a valid Docker tag.' ;; esac
valid_domain() {
    case "$1" in ''|*[!A-Za-z0-9.-]*|.*|*.|*..*) return 1 ;; *.*) ;; *) return 1 ;; esac
    domain=$1
    [ "${#domain}" -le 253 ] || return 1
    old_ifs=$IFS; IFS=.; set -- $domain; IFS=$old_ifs
    for label do case "$label" in ''|-*|*-) return 1 ;; esac; [ "${#label}" -le 63 ] || return 1; done
}
if [ "$DOMAIN" != ':80' ]; then valid_domain "$DOMAIN" || error 'HUZF_DOMAIN must be a plain DNS name or exactly :80.'; fi
if [ -n "$SUB_DOMAIN" ]; then
    valid_domain "$SUB_DOMAIN" || error 'HUZF_SUB_DOMAIN must be a plain DNS name.'
    [ "$SUB_DOMAIN" != "$DOMAIN" ] || error 'HUZF_SUB_DOMAIN must differ from HUZF_DOMAIN.'
fi
if [ -n "$EMAIL" ]; then
    case "$EMAIL" in *[!A-Za-z0-9._+@-]*|*@*.*@*|*@.*|*..*@*) error 'HUZF_EMAIL contains invalid characters.' ;; esac
    case "$EMAIL" in *@*.*) ;; *) error 'HUZF_EMAIL must be a valid email address.' ;; esac
fi
case "$ACME_STAGING" in 0|1) ;; *) error 'HUZF_ACME_STAGING must be 0 or 1.' ;; esac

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
CADDYFILE_TEMP="$INSTALL_DIR/.Caddyfile.huzf.$$"

# Keep the old managed Caddyfile until the panel settings are loaded and a new
# configuration has been generated and validated.
if [ -e "$INSTALL_DIR/Caddyfile" ]; then
    CADDYFILE_BACKUP="$INSTALL_DIR/Caddyfile.backup.$(date +%Y%m%d-%H%M%S).$$"
    cp -p "$INSTALL_DIR/Caddyfile" "$CADDYFILE_BACKUP" || error '无法备份现有 Caddyfile'
    warn "已备份旧 Caddyfile：${CADDYFILE_BACKUP}"
fi

# 2. compose
cat > docker-compose.yml <<EOF
services:
  huzf:
    image: ghcr.io/mr-huzhifei/vpn:${TAG}
    container_name: huzf
    restart: unless-stopped
    # bridge 网络：面板/订阅只绑 127.0.0.1，入站节点端口需在 ports 下逐个映射
    expose:
      - "__HUZF_PANEL_PORT__"
      - "2096"
    ports:
      # 面板端口会在初始化后绑定到实际数据库端口；订阅端口仅本机可访问。
      - "127.0.0.1:__HUZF_PANEL_PORT__:__HUZF_PANEL_PORT__"
      - "127.0.0.1:2096:2096"
      # 入站节点端口在这里追加，例如：
      # - "10086:10086"

    volumes:
      - ./huzf/db/:/etc/huzf/
      - ./huzf/cert/:/root/cert/
    environment:
      TZ: Asia/Shanghai
      XRAY_VMESS_AEAD_FORCED: "false"
      HUZF_ENABLE_FAIL2BAN: "false"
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

# 3. Initialize secure first-login credentials before exposing the panel.
info "拉取镜像 ghcr.io/mr-huzhifei/vpn:${TAG} 与 caddy:2-alpine ..."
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
PANEL_PATH=${PANEL_PATH%/}
[ -n "$PANEL_PATH" ] || PANEL_PATH=/
# The panel port may have been randomized or customized in a preserved DB.
sed -i "s|__HUZF_PANEL_PORT__|${PANEL_PORT}|g; s|      - \"2053\"|      - \"${PANEL_PORT}\"|" docker-compose.yml
if [ "$PANEL_SCHEME" = https ]; then
    PANEL_PROXY=$(printf 'reverse_proxy https://huzf:%s {\n    transport http {\n        tls_insecure_skip_verify\n    }\n}' "$PANEL_PORT")
else
    PANEL_PROXY="reverse_proxy huzf:${PANEL_PORT}"
fi
{
    echo '# Managed by deploy/docker-proxy/install.sh'
    echo '{'
    [ -z "$EMAIL" ] || printf '    email %s\n' "$EMAIL"
    [ "$ACME_STAGING" != 1 ] || echo '    acme_ca https://acme-staging-v02.api.letsencrypt.org/directory'
    echo '}'
    echo
    if [ "$DOMAIN" = ':80' ]; then site_domain=':80'; else site_domain=$DOMAIN; fi
    printf '%s {\n    encode zstd gzip\n' "$site_domain"
    if [ "$DOMAIN" != ':80' ] && [ -z "$SUB_DOMAIN" ]; then
        printf '    handle /sub/* {\n        reverse_proxy huzf:2096\n    }\n    handle /json/* {\n        reverse_proxy huzf:2096\n    }\n    handle /clash/* {\n        reverse_proxy huzf:2096\n    }\n'
    fi
    if [ "$PANEL_PATH" = / ]; then
        printf '    handle {\n        %s\n    }\n' "$PANEL_PROXY"
    else
        printf '    redir / %s/\n    redir %s %s/\n    handle %s/* {\n        %s\n    }\n' "$PANEL_PATH" "$PANEL_PATH" "$PANEL_PATH" "$PANEL_PATH" "$PANEL_PROXY"
    fi
    if [ -n "$SUB_DOMAIN" ]; then
        printf '\n%s {\n    encode zstd gzip\n    reverse_proxy huzf:2096\n}\n' "$SUB_DOMAIN"
    fi
} > "$CADDYFILE_TEMP"
# Validate the staged Caddyfile before replacing the existing configuration.
if ! docker run --rm -v "$CADDYFILE_TEMP:/etc/caddy/Caddyfile:ro" --entrypoint caddy caddy:2-alpine validate --config /etc/caddy/Caddyfile --adapter caddyfile >/dev/null; then
    rm -f "$CADDYFILE_TEMP"
    error 'Generated Caddyfile validation failed; existing config is unchanged.'
fi
mv -f "$CADDYFILE_TEMP" Caddyfile || error 'Could not install generated Caddyfile.'
if ! docker compose up -d; then
    if [ -n "${CADDYFILE_BACKUP:-}" ]; then cp -p "$CADDYFILE_BACKUP" Caddyfile; fi
    error 'Docker Compose startup failed; restored the previous Caddyfile when available.'
fi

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
[ "$i" -lt 20 ] || warn "面板暂未响应：cd ${INSTALL_DIR} && docker compose logs -f huzf"

if [ "$PANEL_PATH" = / ]; then access_path=/; else access_path="${PANEL_PATH%/}/"; fi
if [ "$DOMAIN" = ":80" ]; then
    PANEL_URL="http://服务器IP${access_path}"
    info "已按纯 HTTP 模式反代，访问 ${PANEL_URL}"
else
    PANEL_URL="https://${DOMAIN}${access_path}"
    info "等待 Caddy 签发证书（首次通常 10~60 秒）..."
    ok=0
    for _ in 1 2 3 4 5 6 7 8 9 10 11 12; do
        sleep 5
        if curl -fsS -o /dev/null "https://${DOMAIN}${access_path}"; then ok=1; break; fi
    done
    if [ "$ok" = "1" ]; then
        info "HTTPS 就绪：https://${DOMAIN}${access_path}"
    else
        warn "证书尚未就绪，检查域名解析、80/443 放行，然后查看：docker compose logs -f caddy"
    fi
fi

cat <<EOF

部署完成。
  面板：${PANEL_URL}（新数据库凭据如有变更，已在上方显示，仅显示一次）
${SUB_DOMAIN:+  订阅：https://${SUB_DOMAIN}/sub/<subId>
}  入站节点端口：编辑 ${INSTALL_DIR}/docker-compose.yml 的 ports 追加 "端口:端口"，再 docker compose up -d
  2053/2096 只绑定 127.0.0.1，公网只能经 80/443 反代进入
  卸载：bash <(curl -fsSL https://raw.githubusercontent.com/Mr-huzhifei/vpn/main/deploy/uninstall.sh)
EOF
