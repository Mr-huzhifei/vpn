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
cd "$INSTALL_DIR"
if [ -f docker-compose.yml ]; then
    info "检测到已有 docker-compose.yml，保留现有配置"
else
    curl -fsSL "$COMPOSE_URL" -o docker-compose.yml
fi
sed -i "s|image: ghcr.io/mr-huzhifei/vpn:.*|image: ghcr.io/mr-huzhifei/vpn:${TAG}|" docker-compose.yml

# 5. 拉取并启动
info "拉取镜像 ghcr.io/mr-huzhifei/vpn:${TAG} ..."
docker compose pull
docker compose up -d

# 6. 健康检查
i=0
while [ "$i" -lt 20 ]; do
    if curl -fsS http://127.0.0.1:2053/ >/dev/null 2>&1; then
        info "面板已在 127.0.0.1:2053 启动"
        break
    fi
    i=$((i + 1))
    sleep 1
done
[ "$i" -lt 20 ] || warn "面板暂未响应，请执行：cd ${INSTALL_DIR} && docker compose logs -f"

cat <<EOF

部署完成。
  面板地址：http://<服务器IP>:2053/
  默认账号：huzf / huzf（仅新数据库，首次登录后立即修改）
  数据库：  ${INSTALL_DIR}/db/huzf.db
  管理命令：cd ${INSTALL_DIR} && docker compose logs -f | stop | restart | down

安全建议：
  1. 面板设置里修改账号密码并开启 2FA；
  2. 用防火墙限制 2053 的公网访问，推荐参考 deploy/baota 或 deploy/nginx 做域名 + HTTPS 反代；
  3. 入站节点端口按需放行，订阅端口 2096 同样建议收口。
EOF
