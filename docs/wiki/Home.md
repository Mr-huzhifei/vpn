# huzf · Xray 多协议节点管理面板 Wiki

基于 **Go + Xray-core** 的 Web 控制面板。单二进制、SQLite 存储、内置订阅服务、WebSocket 实时监控。

> 本项目仅用于个人学习、组网与合法合规场景，请遵守所在地法律法规。

---

## 目录

| 页面 | 内容 |
| :--- | :--- |
| [[快速开始]] | 系统要求、一键安装、首次登录、改密码 |
| [[安装部署]] | Alpine / Debian 13 原生全自动安装、通用原生安装、Docker 与反代部署 |
| [[面板功能]] | 仪表盘、入站、客户端、订阅、路由、设置逐项说明 |
| [[订阅服务]] | 端口、路径、三种输出格式、反代与安全 |
| [[环境变量]] | 全部 `XUI_*` 环境变量与数据目录 |
| [[命令行工具]] | `huzf` 子命令、程序本体 `setting` / `cert` 参数 |
| [[常见问题]] | 面板打不开、证书、订阅 400/403、Xray 不启动、数据迁移 |
| [[开发指南]] | 本地构建、项目结构、定时任务、API 一览 |
| [[升级与卸载]] | 面板升级、Xray 升级、Geo 更新、备份与彻底删除 |
| [Wiki 发布脚本说明](push-wiki.md) | 用 `push-wiki.sh` 预览并发布 Wiki 页面 |

---

## 核心特性

- **实时监控** — WebSocket 推送 CPU（含历史曲线）、内存、Swap、磁盘、负载、上下行速率、累计流量、TCP/UDP 连接数
- **全协议入站** — VLESS（XTLS-Vision / REALITY）、VMess、Trojan、Shadowsocks（含 2022 Blake3）、Hysteria 2、WireGuard、Mixed（SOCKS+HTTP）、HTTP、Dokodemo-door（Tunnel）、TUN
- **传输层** — TCP、mKCP、WebSocket、HTTPUpgrade、XHTTP、gRPC；支持 TLS、REALITY、ECH、外部代理
- **客户端管理** — 单入站多客户端、流量配额、周期重置、到期时间、在线检测、IP 数量限制、Fail2ban 联动
- **独立订阅服务** — 通用链接、Clash/Mihomo、JSON 配置、可定制订阅页
- **路由与出站** — DNS / FakeDNS、负载均衡、可视化分流规则、Cloudflare WARP、NordVPN 出站、自定义 Geo 资源
- **安全** — TOTP 2FA、LDAP 认证、登录告警、自定义面板根路径、Telegram Bot 通知与备份
- **界面** — 亮色 / 暗色 / 超暗色三套主题，13 种语言

---

## 默认信息

### Docker / 手工运行

| 配置项 | 默认值 |
| :--- | :--- |
| 面板地址 | `http://<服务器IP>:2053/` |
| 订阅端口 | `2096` |
| 订阅路径 | `/sub/` |
| Clash 路径 | `/clash/` |
| JSON 路径 | `/json/`（默认关闭） |
| 默认账号 | `huzf`（直接二进制 / 手工 Docker） |
| 默认密码 | `huzf`（直接二进制 / 手工 Docker） |
| 默认界面语言 | `en-US`（无 cookie 时跟随浏览器 `Accept-Language`） |

### 一键安装脚本

全新安装时会**随机生成**端口、账号、密码和根路径，并引导配置 SSL。
最终凭据和 Access URL 只在安装结束时打印，用 `huzf settings` 可查看端口与根路径。

> 上表默认账号适用于直接运行二进制或手工 Docker 部署；一键部署可能为新数据库生成随机凭据，以安装器实际输出为准。任何部署方式首次登录后都应立即修改密码并开启 TOTP 双因素认证。

---

## 相关链接

- [README（简体中文）](https://github.com/Mr-huzhifei/vpn/blob/main/README.zh_CN.md)
- [README (English)](https://github.com/Mr-huzhifei/vpn/blob/main/README.en_US.md)
- [部署手册](https://github.com/Mr-huzhifei/vpn/blob/main/docs/deployment.md)
- [Releases](https://github.com/Mr-huzhifei/vpn/releases)
- [Issues](https://github.com/Mr-huzhifei/vpn/issues)
