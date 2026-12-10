# Alpine / Debian 13 一键初始化与安装

脚本 `setup-alpine-debian13.sh` 适用于全新 Alpine Linux 或 Debian 13 主机。它会配置时区和 root shell 提示符，生成自签 TLS 证书，再调用仓库的 `install.sh` 并自动填写首次安装所需的 SSL 选项。默认使用随机面板端口；也可传入自定义的 `1024–65535` 端口。

## 使用

全新主机可直接从 GitHub 一键执行；建议显式传入公网 IPv4 或面板 DNS 名（下面为示例）：

```sh
curl -fLsS https://raw.githubusercontent.com/Mr-huzhifei/vpn/main/setup-alpine-debian13.sh | sh -s -- panel.example.com 20000
```

第二个参数是可选面板端口，范围为 `1024–65535`；例如使用 `20000`。省略端口时保持随机端口行为。也可以设置 `HUZF_PANEL_PORT=20000`，在原生执行时使用。安装后还需在主机防火墙和云厂商安全组放行该 TCP 端口。

从已克隆的仓库根目录运行：

```sh
sh setup-alpine-debian13.sh panel.example.com
```

省略参数时，脚本会尝试通过 `api.ipify.org` 检测公网 IPv4。若服务器在 NAT 后，或需要证书 SAN 与域名匹配，应显式传入对外可访问的 IP / 域名。

首次执行需要访问 Alpine / Debian 软件仓库及 GitHub。脚本会安装 `bash`、`busybox`、`expect`、`curl`、`openssl`、`tzdata` 等依赖。

## 自动执行的步骤

1. 确认 root 权限和受支持的操作系统：Alpine Linux 或 Debian 13。
2. 设置 `Asia/Shanghai`：安装 `tzdata`，建立 `/etc/localtime` 软链接并写入 `/etc/timezone`。
3. 在 `/root/.ashrc` 设置彩色交互提示符，显示时间、登录用户名、固定主机名 `hzf` 和当前路径；在 `/root/.profile` 加载该配置，并为 ash 设置 `ENV`。
4. 生成带 DNS 或 IP SAN 的 RSA 自签证书，文件路径为：
   - `/root/cert/<主机>/fullchain.pem`
   - `/root/cert/<主机>/privkey.pem`
5. 使用 Expect 驱动上游安装器：默认保留随机面板端口，也可指定自定义端口；随后选择现有自签证书并将证书路径设置给面板。
6. 安装结束后，以交互式 BusyBox `ash` 登录 shell 接管当前终端；输入 `exit` 返回原 shell。

重复执行会替换本脚本标记的 `.ashrc` / `.profile` 配置块，不改动文件其他内容。若证书已存在，脚本拒绝覆盖。已有 `/usr/local/huzf/huzf` 时脚本也会退出，不尝试自动重装或覆盖现有面板。

## 证书说明

脚本向 OpenSSL 请求 36,500 天的有效期（约 100 年），**并非无限有效**。最终 ASN.1 到期时间由 OpenSSL 版本和证书日期编码决定，请以 `openssl x509 -in /root/cert/<主机>/fullchain.pem -noout -dates` 输出为准。自签证书不会被浏览器或客户端默认信任；连接会出现证书警告。需在每台客户端手动安装并信任该证书，或改用受信任 CA 签发的证书。

证书 SAN 只覆盖运行脚本时传入 / 检测到的主机。若后续改用另一个域名或 IP 访问，须重新签发包含新主机名的证书，并更新面板证书路径。

## 提示符

提示符示意：

```text
14:32:10 root@hzf /root #
```

主机名 `hzf` 仅用于提示符显示，不会修改系统 hostname。提示符使用 BusyBox `ash` 的 PS1 展开（颜色使用 ash 支持的 `\e`，时间、用户名和路径使用 `\t`、`\u`、`\w`）；不同 BusyBox 构建的 fancy-prompt 配置可能不同。如果某个系统版本未显示颜色或时间，可检查其 ash 构建选项及 `/root/.ashrc`。

## 故障排查

- 安装器下载失败：检查网络/DNS，然后在全新主机上重试。
- 公网 IP 检测失败：显式传入参数，例如 `sh setup-alpine-debian13.sh panel.example.com`。
- 自签证书警告：这是预期行为；确认访问的主机与证书 SAN 一致，并在客户端手动信任证书。
- 想用 Let's Encrypt 或自己的证书：直接运行 `install.sh` 并在交互菜单中选择对应方式；本脚本会自动选择预生成的自签证书。
