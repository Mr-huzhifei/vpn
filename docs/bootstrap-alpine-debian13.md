# Alpine / Debian 13 原生全自动安装（不使用 Docker）

`setup-alpine-debian13.sh` 专门用于全新 Alpine Linux 与 Debian 13 主机。它不会安装或启动 Docker，也不会部署 GHCR 容器；脚本直接安装并运行原生 huzf 面板。

## 一键安装

不传主机参数时，脚本通过 `api.ipify.org` 自动获取公网 IPv4，并随机选择面板端口：

```sh
curl -fLsS https://raw.githubusercontent.com/Mr-huzhifei/vpn/main/setup-alpine-debian13.sh | sh
```

也可以显式指定用于登录面板的公网 IPv4 / DNS 名称和面板端口：

```sh
curl -fLsS https://raw.githubusercontent.com/Mr-huzhifei/vpn/main/setup-alpine-debian13.sh | \
  sh -s -- 203.0.113.10 20000
```

- 第一个参数：公网 IPv4 或 DNS 名称；省略时自动检测公网 IPv4；
- 第二个参数：可选面板 TCP 端口，范围 `1024–65535`；
- 也可以设置 `HUZF_PANEL_PORT=20000`；
- 脚本输出的 Access URL、随机账号和密码只显示一次，请立即保存。

安装完成后，在云安全组和主机防火墙放行输出的面板端口。面板直接通过该 IP / 域名访问，不经过 Docker。

## 自动执行内容

1. 检查 root 权限、操作系统和全新安装条件；
2. Alpine 使用 `apk`、Debian 13 使用 `apt-get` 安装 Bash、BusyBox、curl、OpenSSL、tzdata、网络探测和随机端口所需工具；
3. 设置上海时区：

   ```sh
   apk add --no-cache tzdata
   ln -sf /usr/share/zoneinfo/Asia/Shanghai /etc/localtime
   echo 'Asia/Shanghai' > /etc/timezone
   ```

   Debian 13 会执行等价的 apt 安装和时区配置；

4. 写入 `/root/.ashrc` 和 `/root/.profile`，配置时间、用户、`@hzf`、当前路径和彩色提示符。脚本保留文件中的其他内容，可安全重复执行；
5. 使用探测到或传入的主机名生成 RSA 自签证书：
   - `/root/cert/<主机>/fullchain.pem`
   - `/root/cert/<主机>/privkey.pem`
6. 下载并执行原生 `install.sh`，通过环境变量自动配置随机凭据、随机可用面板端口、根路径和证书；
7. 注册 OpenRC / systemd 服务，最后打印完整访问地址；若从 SSH 交互终端运行，随后进入 root 的 BusyBox `ash` 登录 shell，输入 `exit` 返回原终端。

## 提示符配置

脚本写入的核心 Bash 配置等价于：

```sh
# /root/.ashrc
PS1="\[\e[1;36m\]\t\[\e[0m\] \[\e[1;35m\]\u\[\e[1;34m\]@hzf\[\e[0m\]:\[\e[1;37m\]\w\[\e[0m\]\$ "

# /root/.profile
export ENV="/root/.ashrc"
```

在 Alpine BusyBox `ash` 中会使用等价的 ash 转义形式，以避免 Bash 的 `\[` 标记被原样显示。

## 证书和访问

证书是自签名，浏览器和客户端默认不会信任。可以在客户端手动信任：

```sh
openssl x509 -in /root/cert/<主机>/fullchain.pem -noout -dates -ext subjectAltName
```

如果以后更换访问 IP / 域名，必须重新签发包含新 SAN 的证书。X.509 有限期约 100 年，不是无限有效证书。

## 限制与故障排查

- 仅支持全新 Alpine Linux 与 Debian 13；已有 `/usr/local/huzf/huzf` 时拒绝覆盖；
- 不安装、不启动 Docker；
- NAT 环境无法通过 `api.ipify.org` 识别实际登录 IP 时，显式传入公网 IP / DNS；
- 软件源、GitHub 和公网 IP 检测服务必须可访问；
- 证书文件已存在时脚本拒绝覆盖，避免覆盖现有私钥；
- 端口被占用时用第二个参数重新指定未占用端口。
