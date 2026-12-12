#!/bin/sh
# ========================================================
# huzf Docker 一键部署脚本
# 用法：bash <(curl -fsSL https://raw.githubusercontent.com/Mr-huzhifei/vpn/main/deploy/docker/install.sh)
# 可选环境变量：
#   HUZF_DIR  部署目录（默认 /opt/huzf）
#   HUZF_TAG  镜像标签（默认 latest）
#   TZ        容器时区（默认 Asia/Shanghai）
# ========================================================
set -eu

GREEN='\033[32m'; RED='\033[31m'; YELLOW='\033[33m'; NC='\033[0m'
info()  { printf '%b\n' "${GREEN}[huzf]${NC} $*"; }
warn()  { printf '%b\n' "${YELLOW}[huzf]${NC} $*"; }
error() { printf '%b\n' "${RED}[huzf]${NC} $*" >&2; exit 1; }

[ "$(id -u)" -eq 0 ] || error "请使用 root 用户运行"

INSTALL_DIR="${HUZF_DIR:-/opt/huzf}"
TAG="${HUZF_TAG:-latest}"
COMPOSE_URL="https://raw.githubusercontent.com/Mr-huzhifei/vpn/main/deploy/docker/docker-compose.yml"

info "huzf Docker 部署开始（目录 ${INSTALL_DIR}，镜像标签 ${TAG}）"

# 1. 安装 docker
if ! command -v docker >/dev/null 2>&1; then
    warn "未检测到 docker，正在通过 get.docker.com 安装..."
    curl -fsSL https://get.docker.com | sh
    systemctl enable docker >/dev/null 2>&1 || true
    systemctl start docker  >/dev/null 2>&1 || true
fi
docker info >/dev/null 2>&1 || error "docker 未正常运行，请先启动 docker"

# 2. 检查 compose 插件，缺失时安装
if ! docker compose version >/dev/null 2>&1; then
    warn "未检测到 docker compose 插件，正在安装..."
    if command -v apt-get >/dev/null 2>&1; then
        apt-get update -qq && apt-get install -y -qq docker-compose-plugin
    elif command -v dnf >/dev/null 2>&1; then
        dnf install -y docker-compose-plugin
    elif command -v yum >/dev/null 2>&1; then
        yum install -y docker-compose-plugin
    elif command -v apk >/dev/null 2>&1; then
        apk add --no-cache docker-cli-compose
    fi
    docker compose version >/dev/null 2>&1 || error "docker compose 插件安装失败，请手动安装后重跑"
fi

# 3. 检查端口占用
for p in 2053 2096; do
    if ss -tln 2>/dev/null | grep -q ":$p " || netstat -tln 2>/dev/null | grep -q ":$p "; then
        warn "端口 $p 已被占用，huzf 可能无法启动，请先处理占用进程"
    fi
done

# 4. 准备目录与配置
mkdir -p "$INSTALL_DIR/db" "$INSTALL_DIR/cert"
chmod 700 "$INSTALL_DIR/db" "$INSTALL_DIR/cert"
cd "$INSTALL_DIR"
if [ -f docker-compose.yml ]; then
    info "检测到已有 docker-compose.yml，保留现有配置"
else
    curl -fsSL "$COMPOSE_URL" -o docker-compose.yml
fi
# This installer edits the DB in INSTALL_DIR/db; reject compose files that do
# not mount that exact directory into the panel's database directory.
COMPOSE_CONFIG_TMP="$INSTALL_DIR/.compose-config.$$"
docker compose config --format json > "$COMPOSE_CONFIG_TMP" || error 'docker compose config validation failed'
if ! grep -Fq "\"source\": \"$INSTALL_DIR/db\"" "$COMPOSE_CONFIG_TMP" || \
    ! grep -Fq '"target": "/etc/huzf"' "$COMPOSE_CONFIG_TMP"; then
    rm -f "$COMPOSE_CONFIG_TMP"
    error "compose file must bind ${INSTALL_DIR}/db to /etc/huzf for safe credential initialization"
fi
rm -f "$COMPOSE_CONFIG_TMP"
sed -i "s|image: ghcr.io/mr-huzhifei/vpn:.*|image: ghcr.io/mr-huzhifei/vpn:${TAG}|" docker-compose.yml

# 5. Pull image; initialize secure first-login credentials before exposing the panel.
info "拉取镜像 ghcr.io/mr-huzhifei/vpn:${TAG} ..."
docker compose pull
CURRENT_SETTINGS=$(docker compose run --rm --no-deps --entrypoint /app/huzf huzf setting -show true 2>&1) || {
    printf '%s\n' "$CURRENT_SETTINGS" >&2
    error "无法初始化或读取数据库设置；面板尚未启动"
}
HAS_DEFAULT=$(printf '%s\n' "$CURRENT_SETTINGS" | awk -F': ' '/^hasDefaultCredential:/ {print $2; exit}')
if [ "$HAS_DEFAULT" = true ]; then
    RANDOM_VALUES=$(docker compose run --rm --no-deps --entrypoint /bin/sh huzf \
        -c 'openssl rand -hex 8; openssl rand -hex 16; openssl rand -hex 16') || error "容器无法生成首次登录凭据"
    set -- $RANDOM_VALUES
    [ "$#" -eq 3 ] || error "随机凭据生成结果无效"
    USERNAME=$1
    PASSWORD=$2
    WEB_BASE_PATH=$3
    info "检测到新数据库，正在设置随机凭据和面板路径..."
    INIT_OUTPUT=$(docker compose run --rm --no-deps --entrypoint /app/huzf huzf \
        setting -username "$USERNAME" -password "$PASSWORD" -webBasePath "$WEB_BASE_PATH" 2>&1) || {
        printf '%s\n' "$INIT_OUTPUT" >&2
        error "初始化新数据库凭据失败；面板尚未启动"
    }
    case "$INIT_OUTPUT" in
        *"Username and password updated successfully"*) ;;
        *) printf '%s\n' "$INIT_OUTPUT" >&2; error "面板未确认随机凭据设置成功；面板尚未启动" ;;
    esac
    CURRENT_SETTINGS=$(docker compose run --rm --no-deps --entrypoint /app/huzf huzf setting -show true 2>&1) || {
        printf '%s\n' "$CURRENT_SETTINGS" >&2
        error "无法验证更新后的数据库设置；面板尚未启动"
    }
    printf '%s\n' "$CURRENT_SETTINGS" | grep -Fq 'hasDefaultCredential: false' || error "数据库仍使用默认凭据，拒绝启动面板"
    ACTUAL_BASE_PATH=$(printf '%s\n' "$CURRENT_SETTINGS" | awk -F': ' '/^webBasePath:/ {print $2; exit}')
    case "$ACTUAL_BASE_PATH" in
        "/$WEB_BASE_PATH"|"/$WEB_BASE_PATH/") ;;
        *) error "随机根路径未生效，拒绝启动面板" ;;
    esac
    printf '\n首次登录凭据（只显示一次，请立即保存）：\n用户名：%s\n密码：%s\n面板路径：/%s\n\n' \
        "$USERNAME" "$PASSWORD" "$WEB_BASE_PATH"
else
    [ "$HAS_DEFAULT" = false ] || error "面板镜像未提供有效凭据状态，拒绝启动"
fi
PANEL_PORT=$(printf '%s\n' "$CURRENT_SETTINGS" | awk -F': ' '/^port:/ {print $2; exit}')
PANEL_BASE_PATH=$(printf '%s\n' "$CURRENT_SETTINGS" | awk -F': ' '/^webBasePath:/ {print $2; exit}')
PANEL_SCHEME=http
if printf '%s\n' "$CURRENT_SETTINGS" | grep -Fq 'Panel is secure with SSL'; then
    PANEL_SCHEME=https
fi
case "$PANEL_PORT" in ''|*[!0-9]*) error "数据库返回了无效的面板端口：$PANEL_PORT" ;; esac
[ "$PANEL_PORT" -ge 1 ] && [ "$PANEL_PORT" -le 65535 ] || error "面板端口超出有效范围：$PANEL_PORT"
case "$PANEL_BASE_PATH" in
    ''|/) HEALTH_PATH=/ ;;
    /*) HEALTH_PATH=$PANEL_BASE_PATH ;;
    *) HEALTH_PATH="/$PANEL_BASE_PATH" ;;
esac
docker compose up -d

# 6. Check the configured port and base path (not assumed defaults).
i=0
while [ "$i" -lt 20 ]; do
    if [ "$PANEL_SCHEME" = https ]; then
        panel_ready=$(curl -k -sS -o /dev/null -w '%{http_code}' --max-time 3 "https://127.0.0.1:${PANEL_PORT}${HEALTH_PATH}" 2>/dev/null || true)
    else
        panel_ready=$(curl -sS -o /dev/null -w '%{http_code}' --max-time 3 "http://127.0.0.1:${PANEL_PORT}${HEALTH_PATH}" 2>/dev/null || true)
    fi
    case "$panel_ready" in
        [2-4][0-9][0-9])
            info "面板已在 127.0.0.1:${PANEL_PORT}${HEALTH_PATH} 启动"
            break
            ;;
    esac
    i=$((i + 1))
    sleep 1
done
[ "$i" -lt 20 ] || warn "面板暂未响应，请执行：cd ${INSTALL_DIR} && docker compose logs -f"

cat <<EOF

部署完成。
  面板地址：${PANEL_SCHEME}://<服务器IP>:${PANEL_PORT}${HEALTH_PATH}
  新数据库凭据如有变更，已在上方显示（仅显示一次）
  数据库：  ${INSTALL_DIR}/db/huzf.db
  常用命令：
    cd ${INSTALL_DIR} && docker compose logs -f
    cd ${INSTALL_DIR} && docker compose stop
    cd ${INSTALL_DIR} && docker compose restart
    cd ${INSTALL_DIR} && docker compose down

安全建议：
  1. 面板设置里修改账号密码并开启 2FA；
  2. 用防火墙限制 2053 的公网访问，推荐参考 deploy/baota 或 deploy/nginx 做域名 + HTTPS 反代；
  3. 入站节点端口按需放行，订阅端口 2096 同样建议收口。
EOF
