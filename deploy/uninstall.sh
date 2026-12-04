#!/bin/sh
# ========================================================
# huzf Docker 一键卸载（宝塔 / Caddy / docker-proxy 均适用）
#
# 用法：
#   bash <(curl -fsSL https://raw.githubusercontent.com/Mr-huzhifei/vpn/main/deploy/uninstall.sh)
#
# 默认保留数据目录；彻底删除：
#   HUZF_PURGE=1 bash <(curl -fsSL .../deploy/uninstall.sh)
#
# 自定义目录：
#   HUZF_DIRS="/opt/huzf /opt/huzf-proxy" bash <(curl -fsSL .../deploy/uninstall.sh)
# ========================================================
set -eu

GREEN='\033[32m'; RED='\033[31m'; YELLOW='\033[33m'; NC='\033[0m'
info()  { printf '%b\n' "${GREEN}[huzf]${NC} $*"; }
warn()  { printf '%b\n' "${YELLOW}[huzf]${NC} $*"; }
error() { printf '%b\n' "${RED}[huzf]${NC} $*" >&2; exit 1; }

PURGE="${HUZF_PURGE:-0}"
DIRS="${HUZF_DIRS:-/opt/huzf /opt/huzf-proxy}"

command -v docker >/dev/null 2>&1 || error "未检测到 docker"

if [ "$PURGE" = "1" ]; then
    info "开始卸载 huzf（含数据，不可恢复）"
else
    info "开始卸载 huzf（保留数据）"
fi

for d in $DIRS; do
    if [ -f "$d/docker-compose.yml" ]; then
        info "停止 $d 中的容器 ..."
        ( cd "$d" && docker compose down --remove-orphans ) || warn "$d compose down 失败，继续按容器名清理"
    fi
done

for c in huzf huzf_app huzf-caddy; do
    if docker ps -a --format '{{.Names}}' | grep -qx "$c"; then
        info "删除容器 $c"
        docker rm -f "$c" >/dev/null
    fi
done

for img in ghcr.io/mr-huzhifei/vpn caddy:2-alpine; do
    if docker image inspect "$img" >/dev/null 2>&1; then
        info "删除镜像 $img"
        docker rmi -f "$img" >/dev/null 2>&1 || warn "$img 正被其他容器使用，跳过"
    fi
done

for d in $DIRS; do
    [ -d "$d" ] || continue
    if [ "$PURGE" = "1" ]; then
        info "删除目录 $d"
        rm -rf "$d"
    else
        warn "保留 $d（含数据库与证书）；彻底删除请加 HUZF_PURGE=1 重跑"
    fi
done

if [ -d /www/server/panel ]; then
    warn "检测到宝塔面板：请到「网站」删除反向代理站点，并撤回放行的节点端口"
fi

info "卸载完成。数据保留时可用原安装方式重新部署并继续使用。"
