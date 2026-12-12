# 宝塔面板 + Nginx 反代部署 huzf

> 适用场景：服务器已安装 [宝塔面板](https://www.bt.cn)，用 Nginx 反向代理把面板映射到域名。
> 本方案 Docker 使用 **host 网络**，面板与订阅端口只通过防火墙收口，入站节点端口直通。

---

## 架构

```
客户端 ──> 服务器IP:入站端口 (如 10086) ──> Xray 节点     ← 直连，不走反代
浏览器 ──> https://panel.域名.com ──> 宝塔 Nginx ──> 127.0.0.1:2053 (面板)
```

| 端口 | 工作方式 |
| :--- | :--- |
| 面板端口 2053 | 宝塔 Nginx 反代，绑定域名 + HTTPS |
| 订阅端口 2096 | 可反代到 `sub.域名.com`，也可防火墙放行直连 |
| 入站节点端口 | Xray 直接监听宿主机，客户端直连，不经过反代 |

> 关键：入站列表里添加的每个端口（如 VLESS 10086）就是客户端连接端口。
> 协议是 VMess/VLESS/Trojan 等，**不能也不需要**通过 Nginx 反代。

---

## 一、Docker 一键部署

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/Mr-huzhifei/vpn/main/deploy/baota/install.sh)
```

指定镜像版本：

```bash
HUZF_TAG=v1.0.0 bash <(curl -fsSL https://raw.githubusercontent.com/Mr-huzhifei/vpn/main/deploy/baota/install.sh)
```

手动部署：

```bash
mkdir -p /opt/huzf && cd /opt/huzf
curl -fsSL https://raw.githubusercontent.com/Mr-huzhifei/vpn/main/deploy/baota/docker-compose.yml -o docker-compose.yml
docker compose up -d
```

验证：

```bash
# 用部署输出的实际 scheme、端口、路径做 GET 请求；一键部署可能已随机化这些值
curl -k -sS -o /dev/null -w '%{http_code}\n' '<实际面板 URL>'
docker compose ps
```

---

## 二、宝塔反代设置

### 1. 创建站点

宝塔面板 → **网站** → **添加站点**：

| 配置项 | 值 |
| :--- | :--- |
| 域名 | `panel.你的域名.com` |
| 根目录 | 默认即可 |
| PHP 版本 | **纯静态** |

### 2. 配置反向代理

站点 **设置** → **反向代理** → **添加反向代理**：

| 配置项 | 值 |
| :--- | :--- |
| 代理名称 | `huzf-panel` |
| 目标 URL | `http://127.0.0.1:<面板端口><根路径>`（填写安装脚本输出值） |
| 发送域名 | `$host` |

### 3. HTTPS 证书

站点 **设置** → **SSL** → **Let's Encrypt** → 申请并勾选 **强制 HTTPS**。

### 4.（可选）订阅端口反代

| 配置项 | 值 |
| :--- | :--- |
| 域名 | `sub.你的域名.com` |
| 代理名称 | `huzf-sub` |
| 目标 URL | `http://127.0.0.1:2096` |
| 发送域名 | `$host` |

---

## 三、添加入站节点

1. 登录面板 → **入站列表** → **添加入站**
2. 端口填一个未占用端口，如 `10086`（VLESS / VMess / Trojan 按需选择）
3. 宝塔 → **安全** → **放行端口** → 添加 `10086`（TCP）
4. 客户端订阅或节点配置填 `服务器IP:10086`，直连即通

> 建议节点端口按 10086、10087、10088… 递增，便于管理。放行时尽量限制来源 IP。

---

## 四、安全收口

| 端口 | 建议 |
| :--- | :--- |
| 80 / 443 | 放行（站点入口） |
| 2053 / 2096 | **不放行**（只走 127.0.0.1 反代） |
| 入站节点端口 | 按需放行 |
| SSH 端口 | 保留 |

---

## 五、登录与收尾

- 面板地址：`https://panel.你的域名.com/`
- 面板访问路径、端口及凭据：请使用部署脚本输出值；新数据库或默认凭据会在启动前轮换为随机值（仅显示一次）
- **首次登录后立即改密码，并开启 TOTP 两步验证**

---

## 六、常见问题

| 现象 | 处理 |
| :--- | :--- |
| 节点连不上 | `ss -tlnp \| grep 入站端口` 确认 Xray 监听；检查宝塔与云厂商安全组 |
| 反代 502 | `docker compose ps`；检查安装输出的实际 scheme、端口、根路径，并用 GET 探测该 URL |
| 端口被占用 | 入站端口与宿主机服务冲突，换端口或停掉冲突服务 |
| 想重置面板 | `docker compose down && rm -rf db && docker compose up -d`（会丢失数据，先备份） |
