#!/bin/sh
# ========================================================
# huzf 宝塔面板 + Nginx 反代一键部署脚本
# 用法：bash <(curl -fsSL https://raw.githubusercontent.com/Mr-huzhifei/vpn/main/deploy/baota/install.sh)
# 可选环境变量：HUZF_TAG（镜像标签，默认 latest）、HUZF_DIR（默认 /opt/huzf）
# ========================================================
set -eu

GREEN='\033[32m'; RED='\033[31m'; YELLOW='\033[33m'; NC='\033[0m'
info()  { printf '%b\n' "${GREEN}[huzf]${NC} $*"; }
warn()  { printf '%b\n' "${YELLOW}[huzf]${NC} $*"; }
error() { printf '%b\n' "${RED}[huzf]${NC} $*" >&2; exit 1; }

INSTALL_DIR="${HUZF_DIR:-/opt/huzf}"
TAG="${HUZF_TAG:-latest}"
COMPOSE_URL="https://raw.githubusercontent.com/Mr-huzhifei/vpn/main/deploy/baota/docker-compose.yml"

info "huzf 宝塔反代部署开始（目录 ${INSTALL_DIR}，镜像标签 ${TAG}）"

# 1. docker 与 compose
command -v docker >/dev/null 2>&1 || error "未检测到 docker，请先在宝塔「Docker」插件或命令行安装 docker 与 docker compose"
docker info >/dev/null 2>&1 || error "docker 未运行，请先启动 docker 服务"
docker compose version >/dev/null 2>&1 || error "docker compose 插件未安装"

# 2. 端口检查
for p in 2053 2096; do
    if ss -tln 2>/dev/null | grep -q ":$p " || netstat -tln 2>/dev/null | grep -q ":$p "; then
        warn "端口 $p 已被占用，请确认不是其他面板实例"
    fi
done

# 3. 生成 compose
mkdir -p "$INSTALL_DIR/db" "$INSTALL_DIR/cert"
cd "$INSTALL_DIR"
if [ -f docker-compose.yml ]; then
    info "检测到已有 docker-compose.yml，复用现有配置"
else
    curl -fsSL "$COMPOSE_URL" -o docker-compose.yml
fi
sed -i "s|image: ghcr.io/mr-huzhifei/vpn:.*|image: ghcr.io/mr-huzhifei/vpn:${TAG}|" docker-compose.yml

# 4. 启动
info "拉取镜像 ghcr.io/mr-huzhifei/vpn:${TAG} ..."
docker compose pull
docker compose up -d

# 5. 健康检查
i=0
while [ "$i" -lt 20 ]; do
    if curl -fsS http://127.0.0.1:2053/ >/dev/null 2>&1; then
        info "面板已在 127.0.0.1:2053 启动"
        break
    fi
    i=$((i + 1))
    sleep 1
done
[ "$i" -lt 20 ] || warn "面板暂未响应，请查看：cd ${INSTALL_DIR} && docker compose logs -f"

cat <<EOF

部署完成。接下来在宝塔面板操作：
  1. 网站 → 添加站点（域名填面板域名，PHP 选「纯静态」）
  2. 站点设置 → 反向代理 → 目标 URL: http://127.0.0.1:2053，发送域名: \$host
  3. 站点设置 → SSL → Let's Encrypt 申请证书并开启强制 HTTPS
  4. 安全 → 不放行 2053/2096；入站节点端口按需放行
  5. 访问 https://你的域名/ 登录（新数据库默认 huzf/huzf，登录后立即改密码）

完整说明见：https://github.com/Mr-huzhifei/vpn/blob/main/deploy/baota/README.md
EOF
