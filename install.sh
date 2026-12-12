#!/bin/bash

red='\033[0;31m'
green='\033[0;32m'
blue='\033[0;34m'
yellow='\033[0;33m'
plain='\033[0m'

package_dir=''
cli_temp=''
install_lock_dir='/run/lock/huzf-install.lock'
install_lock_token="$$"
install_lock_acquired=false
cleanup_installer_temps() {
    [[ -z "$package_dir" ]] || rm -rf -- "$package_dir"
    [[ -z "$cli_temp" ]] || rm -f -- "$cli_temp"
    if [[ "$install_lock_acquired" == true && "$(cat "$install_lock_dir/owner" 2>/dev/null)" == "$install_lock_token" ]]; then
        rm -f "$install_lock_dir/owner" "$install_lock_dir/pid"
        rmdir "$install_lock_dir" 2>/dev/null || true
    fi
}
trap cleanup_installer_temps EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM

cur_dir=$(pwd)

xui_folder="${XUI_MAIN_FOLDER:=/usr/local/huzf}"
xui_service="${XUI_SERVICE:=/etc/systemd/system}"

# 下载参数：超时与重试，避免 GitHub 连接挂起时脚本静默卡死。
download_opts=(-fL --connect-timeout 15 --max-time 900 --retry 3 --retry-delay 2 --retry-connrefused)

# 可选镜像前缀：设置 HUZF_GITHUB_MIRROR=https://ghproxy.example/ 后，
# 所有 GitHub 下载地址会自动改走该镜像，例如 https://ghproxy.example/https://github.com/...
github_mirror="${HUZF_GITHUB_MIRROR:-}"
if [[ -n "$github_mirror" && "$github_mirror" != */ ]]; then
    github_mirror="${github_mirror}/"
fi

mirror_url() {
    local url="$1"
    if [[ -z "$github_mirror" ]]; then
        printf '%s' "$url"
        return
    fi
    case "$url" in
        https://github.com/*|https://raw.githubusercontent.com/*)
            printf '%s%s' "$github_mirror" "$url"
            ;;
        *)
            printf '%s' "$url"
            ;;
    esac
}

# 读取远程文本（同样支持镜像），失败返回非零。
fetch_text() {
    local url="$1"
    local final_url
    final_url=$(mirror_url "$url")
    echo -e "${yellow}Fetching metadata (IPv4, 30-second request limit): ${final_url}${plain}" >&2
    if curl --ipv4 --fail --location --silent --show-error --connect-timeout 10 --max-time 30 --retry 1 --retry-delay 2 "$final_url"; then
        return 0
    fi
    if [[ "$final_url" != "$url" ]]; then
        echo -e "${yellow}Mirror metadata fetch failed; retrying GitHub directly once...${plain}" >&2
        curl --ipv4 --fail --location --silent --show-error --connect-timeout 10 --max-time 30 --retry 1 --retry-delay 2 "$url"
        return $?
    fi
    return 1
}

# Prefer the Xray manifest shipped in the already-downloaded panel package so
# installation does not depend on a second silent GitHub metadata request.
load_xray_manifest() {
    local bundled_manifest="$1" remote_url="$2"
    if [[ -s "$bundled_manifest" ]]; then
        echo -e "${green}Using bundled Xray version manifest: $bundled_manifest${plain}" >&2
        cat "$bundled_manifest"
        return $?
    fi
    echo -e "${yellow}Bundled Xray manifest is missing; fetching the remote manifest with a 30-second limit.${plain}" >&2
    fetch_text "$remote_url"
}

# 带进度与重试的下载函数，失败返回非零。
fetch_file() {
    local url="$1"
    local output="$2"
    local final_url
    final_url=$(mirror_url "$url")
    if curl "${download_opts[@]}" -o "$output" "$final_url"; then
        return 0
    fi
    if [[ "$final_url" != "$url" ]]; then
        echo -e "${yellow}镜像下载失败，回退到直连地址重试...${plain}"
        curl "${download_opts[@]}" -o "$output" "$url"
        return $?
    fi
    return 1
}

# Return 0 for a verified sidecar, 2 when an older release has no checksum,
# and 1 for a real download/validation error.
verify_asset_checksum() {
    local url="$1" file="$2" checksum_url="${1}.sha256"
    local checksum_file="${2}.sha256" final_url http_code rc expected actual
    final_url=$(mirror_url "$checksum_url")
    rm -f "$checksum_file"
    http_code=$(curl --location --silent --show-error --connect-timeout 15 --max-time 60 \
        --retry 2 --retry-delay 2 -o "$checksum_file" -w '%{http_code}' "$final_url")
    rc=$?
    if [[ ( "$rc" -ne 0 || "$http_code" != 200 ) && "$final_url" != "$checksum_url" ]]; then
        echo -e "${yellow}Checksum mirror fetch failed; retrying GitHub directly...${plain}" >&2
        http_code=$(curl --location --silent --show-error --connect-timeout 15 --max-time 60 \
            --retry 2 --retry-delay 2 -o "$checksum_file" -w '%{http_code}' "$checksum_url")
        rc=$?
    fi
    if [[ "$http_code" == 404 ]]; then
        rm -f "$checksum_file"
        echo -e "${yellow}No checksum published for this older release; continuing without checksum verification.${plain}" >&2
        return 2
    fi
    if [[ "$rc" -ne 0 || "$http_code" != 200 || ! -s "$checksum_file" ]]; then
        rm -f "$checksum_file"
        echo -e "${red}Failed to download the release checksum (HTTP ${http_code:-unknown}).${plain}" >&2
        return 1
    fi
    expected=$(awk 'NR == 1 {print $1}' "$checksum_file")
    actual=$(sha256sum "$file" | awk '{print $1}') || { rm -f "$checksum_file"; return 1; }
    rm -f "$checksum_file"
    if [[ ! "$expected" =~ ^[0-9a-fA-F]{64}$ || "${expected,,}" != "$actual" ]]; then
        echo -e "${red}Release checksum mismatch for $(basename "$file").${plain}" >&2
        return 1
    fi
    echo -e "${green}Release checksum verified: ${actual}${plain}"
    return 0
}

# check root
[[ $EUID -ne 0 ]] && echo -e "${red}Fatal error: ${plain} Please run this script with root privilege \n " && exit 1

reject_running_docker_panel() {
    command -v docker >/dev/null 2>&1 || return 0
    local container running
    for container in huzf_app huzf; do
        docker container inspect "$container" >/dev/null 2>&1 || continue
        running=$(docker inspect -f '{{.State.Running}}' "$container" 2>/dev/null || true)
        if [[ "$running" == true ]]; then
            echo -e "${red}Docker panel container '$container' is running. Stop/disable it before installing the native service; do not run both modes together.${plain}" >&2
            return 1
        fi
    done
    return 0
}

# Serialize native installs with the Alpine/Debian Docker installer so apk/apt
# package database operations cannot overlap. Wait for an active Docker setup.
mkdir -p /run/lock || exit 1
lock_wait=0
lock_pid_wait=0
while :; do
    blocking_lock=''
    for candidate_lock in "$install_lock_dir" /run/lock/huzf-docker-install.lock; do
        [[ -d "$candidate_lock" ]] || continue
        other_pid=$(cat "$candidate_lock/pid" 2>/dev/null || true)
        if [[ -z "$other_pid" ]]; then
            ((lock_pid_wait += 1))
            if (( lock_pid_wait <= 10 )); then
                blocking_lock="$candidate_lock"
                break
            fi
            echo -e "${red}Installer lock ${candidate_lock} has no PID after waiting; inspect it before retrying.${plain}" >&2
            exit 1
        fi
        if [[ "$other_pid" =~ ^[0-9]+$ ]] && kill -0 "$other_pid" 2>/dev/null; then
            blocking_lock="$candidate_lock"
            break
        fi
        echo -e "${red}Installer lock ${candidate_lock} has no live owner; inspect it and remove it only if stale.${plain}" >&2
        exit 1
    done
    if [[ -n "$blocking_lock" ]]; then
        echo -e "${yellow}Another huzf installation (lock ${blocking_lock}) is active; waiting before package operations...${plain}"
        sleep 5
        ((lock_wait += 5))
        if (( lock_wait >= 1800 )); then
            echo -e "${red}Timed out waiting for another huzf installation.${plain}" >&2
            exit 1
        fi
        continue
    fi
    if mkdir "$install_lock_dir" 2>/dev/null; then
        break
    fi
    sleep 1
    ((lock_wait += 1))
    if (( lock_wait >= 1800 )); then
        echo -e "${red}Timed out waiting for installer lock ${install_lock_dir}.${plain}" >&2
        exit 1
    fi
done
install_lock_acquired=true
printf '%s\n' "$install_lock_token" > "$install_lock_dir/owner"
printf '%s\n' "$$" > "$install_lock_dir/pid"

reject_running_docker_panel || exit 1

# Check OS and set release variable
if [[ -f /etc/os-release ]]; then
    source /etc/os-release
    release=$ID
elif [[ -f /usr/lib/os-release ]]; then
    source /usr/lib/os-release
    release=$ID
else
    echo "Failed to check the system OS, please contact the author!" >&2
    exit 1
fi
echo "The OS release is: $release"

arch() {
    case "$(uname -m)" in
        x86_64 | x64 | amd64) echo 'amd64' ;;
        i*86 | x86) echo '386' ;;
        armv8* | armv8 | arm64 | aarch64) echo 'arm64' ;;
        armv7* | armv7 | arm) echo 'armv7' ;;
        armv6* | armv6) echo 'armv6' ;;
        armv5* | armv5) echo 'armv5' ;;
        s390x) echo 's390x' ;;
        *) echo -e "${red}Unsupported CPU architecture: $(uname -m)${plain}" >&2; exit 1 ;;
    esac
}

echo "Arch: $(arch)"

# Simple helpers
is_ipv4() {
    [[ "$1" =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ ]] && return 0 || return 1
}
is_ipv6() {
    [[ "$1" =~ : ]] && return 0 || return 1
}
is_ip() {
    is_ipv4 "$1" || is_ipv6 "$1"
}
is_domain() {
    [[ "$1" =~ ^([A-Za-z0-9](-*[A-Za-z0-9])*\.)+(xn--[a-z0-9]{2,}|[A-Za-z]{2,})$ ]] && return 0 || return 1
}

# Port helpers
is_port_in_use() {
    local port="$1"
    if command -v ss > /dev/null 2>&1; then
        # Do not use `exit` in the awk action here: END runs afterward and
        # would override that status, making every port look available.
        ss -ltn 2> /dev/null | awk -v p=":${port}$" '$4 ~ p {found=1} END {exit !found}'
        return
    fi
    if command -v netstat > /dev/null 2>&1; then
        netstat -lnt 2> /dev/null | awk -v p=":${port}$" '$4 ~ p {found=1} END {exit !found}'
        return
    fi
    if command -v lsof > /dev/null 2>&1; then
        lsof -nP -iTCP:"${port}" -sTCP:LISTEN > /dev/null 2>&1 && return 0
    fi
    return 1
}

normalize_panel_port() {
    local port="$1"
    [[ "$port" =~ ^[0-9]+$ ]] || return 1
    # Strip leading zeros before arithmetic so Bash does not parse octal.
    port="${port#"${port%%[!0]*}"}"
    [[ -n "$port" && ${#port} -le 5 ]] || return 1
    ((10#$port >= 1 && 10#$port <= 65535)) || return 1
    printf '%s\n' "$port"
}

select_random_panel_port() {
    local attempt port
    for ((attempt = 0; attempt < 100; attempt++)); do
        if command -v shuf >/dev/null 2>&1; then
            port=$(shuf -i 1024-62000 -n 1) || return 1
        else
            port=$(( ( $(od -An -N2 -tu2 /dev/urandom | tr -d ' ') % 60977 ) + 1024 ))
        fi
        if [[ "$port" != 2096 ]] && ! is_port_in_use "$port"; then
            printf '%s\n' "$port"
            return 0
        fi
    done
    return 1
}

stop_service_bounded() {
    local service="$1"
    local state_output
    local state_rc
    if [[ "$release" == "alpine" ]]; then
        if [[ ! -x "/etc/init.d/${service}" ]]; then
            echo -e "${green}${service} service is not installed; skip stop.${plain}"
            return 0
        fi
        echo -e "${yellow}Checking ${service} service state...${plain}"
        state_output=$(timeout 10s rc-service "$service" status 2>&1)
        state_rc=$?
        if [[ "$state_output" == *"status: started"* ]]; then
            :
        elif [[ "$state_output" == *"status: stopped"* || "$state_output" == *"status: crashed"* ]]; then
            echo -e "${green}${service} service is not active; skip stop.${plain}"
            return 0
        else
            echo -e "${red}Could not determine ${service} service state (exit ${state_rc}): ${state_output}${plain}" >&2
            return 1
        fi
    else
        echo -e "${yellow}Checking ${service} service state...${plain}"
        state_output=$(timeout 10s systemctl is-active "$service" 2>&1)
        state_rc=$?
        case "$state_output" in
            active|activating|deactivating) ;;
            inactive|failed|unknown)
                echo -e "${green}${service} service is not active; skip stop.${plain}"
                return 0
                ;;
            *)
                echo -e "${red}Could not determine ${service} service state (exit ${state_rc}): ${state_output}${plain}" >&2
                return 1
                ;;
        esac
    fi

    echo -e "${yellow}Stopping ${service} service (timeout: 120s)...${plain}"
    if [[ "$release" == "alpine" ]]; then
        timeout 120s rc-service "$service" stop || {
            echo -e "${red}Timed out or failed stopping ${service}; refusing to replace files while it may still be running.${plain}" >&2
            return 1
        }
    else
        timeout 10s systemctl --no-block stop "$service" || {
            echo -e "${red}Failed to request stop for ${service}; refusing to replace files.${plain}" >&2
            return 1
        }
        local elapsed=0
        while (( elapsed < 120 )); do
            state_output=$(timeout 10s systemctl show "$service" --property=ActiveState --value 2>&1)
            state_rc=$?
            case "$state_output" in
                inactive|failed|unknown) break ;;
            esac
            if [[ "$state_rc" -ne 0 ]]; then
                echo -e "${red}Could not verify ${service} stopped: ${state_output}${plain}" >&2
                return 1
            fi
            sleep 1
            ((elapsed += 1))
        done
        case "$state_output" in
            inactive|failed) ;;
            *)
                echo -e "${red}Timed out stopping ${service}; current state: ${state_output}. Refusing to replace files.${plain}" >&2
                return 1
                ;;
        esac
    fi
    echo -e "${green}${service} service stopped.${plain}"
}

install_base() {
    # Fail early when the detected service manager does not match this OS.
    if [[ "$release" == alpine ]]; then
        command -v rc-service >/dev/null 2>&1 && command -v rc-update >/dev/null 2>&1 || {
            echo "Alpine OpenRC commands rc-service and rc-update are required." >&2
            return 1
        }
    else
        command -v systemctl >/dev/null 2>&1 || {
            echo "systemd (systemctl) is required for native installation on ${release}." >&2
            return 1
        }
    fi
    # Do not fall back to apt on unknown distributions: that can mutate an
    # unrelated system and gives a misleading impression of support.
    case "${release}" in
        ubuntu | debian | armbian)
            command -v apt-get >/dev/null 2>&1 || { echo "apt-get is required for ${release}." >&2; return 1; }
            apt-get update && apt-get install -y -q cron curl tar tzdata socat ca-certificates openssl jq iproute2 coreutils
            ;;
        fedora | amzn | virtuozzo | rhel | almalinux | rocky | ol)
            command -v dnf >/dev/null 2>&1 || { echo "dnf is required for ${release}." >&2; return 1; }
            dnf makecache -y && dnf install -y -q cronie curl tar tzdata socat ca-certificates openssl jq iproute coreutils
            ;;
        centos)
            if [[ "${VERSION_ID}" =~ ^7 ]]; then
                command -v yum >/dev/null 2>&1 || { echo "yum is required for CentOS 7." >&2; return 1; }
                yum makecache -y && yum install -y cronie curl tar tzdata socat ca-certificates openssl jq iproute coreutils
            else
                command -v dnf >/dev/null 2>&1 || { echo "dnf is required for ${release}." >&2; return 1; }
                dnf makecache -y && dnf install -y -q cronie curl tar tzdata socat ca-certificates openssl jq iproute coreutils
            fi
            ;;
        arch | manjaro | parch | parabola | parabola)
            command -v pacman >/dev/null 2>&1 || { echo "pacman is required for ${release}." >&2; return 1; }
            pacman -Syu --noconfirm --needed cronie curl tar tzdata socat ca-certificates openssl jq iproute2 coreutils
            ;;
        opensuse-tumbleweed | opensuse-leap)
            command -v zypper >/dev/null 2>&1 || { echo "zypper is required for ${release}." >&2; return 1; }
            zypper refresh && zypper -q install -y cron curl tar timezone socat ca-certificates openssl jq iproute2 coreutils
            ;;
        alpine)
            command -v apk >/dev/null 2>&1 || { echo "apk is required for Alpine." >&2; return 1; }
            # The installer itself is Bash; Alpine normally ships only ash.
            apk update && apk add bash dcron curl tar tzdata socat ca-certificates openssl jq coreutils iproute2
            ;;
        *)
            echo "Unsupported distribution: ${release}. See the documented supported OS list." >&2
            return 1
            ;;
    esac
}

migrate_legacy_install() {
    local detected_version=""
    local legacy_folder="/usr/local/x-ui"
    local legacy_binary=""
    if [[ "$xui_folder" == "/usr/local/huzf" && -x "$legacy_folder/x-ui" && ! -x "$xui_folder/huzf" ]]; then
        echo -e "${yellow}Migrating existing panel executable and files; legacy database in /etc/x-ui will be copied to /etc/huzf on first start.${plain}"
        if [[ "${HUZF_STOP_LEGACY_XUI:-}" == "1" ]]; then
            stop_service_bounded x-ui || return 1
        else
            echo -e "${yellow}Leaving legacy x-ui service untouched to avoid dropping an SSH/proxy session.${plain}"
        fi
        mkdir -p "$xui_folder"
        cp -a "$legacy_folder/." "$xui_folder/"
    fi
    if [[ ! -e /usr/local/huzf/bin/xray ]]; then
        legacy_binary="$xui_folder/bin/xray-linux-$(arch)"
        [[ -x "$legacy_binary" ]] || legacy_binary="$xui_folder/bin/xray-linux-arm"
        if [[ -x "$legacy_binary" ]]; then
            mkdir -p /usr/local/huzf/bin
            cp -f "$legacy_binary" /usr/local/huzf/bin/xray
            chmod 755 /usr/local/huzf/bin/xray
            detected_version=$(/usr/local/huzf/bin/xray -version 2>/dev/null | awk 'NR==1 {print $2}')
            [[ -n "$detected_version" ]] && printf '%s\n' "${detected_version#v}" > /usr/local/huzf/bin/XRAY_VERSION
        fi
    fi
}

install_xray_kernel() {
    local version_manifest="https://raw.githubusercontent.com/Mr-huzhifei/Xray-core/main/xray-version-list.json"
    local platform_key
    local marker_version
    local asset_url
    local temp_binary

    case "$(uname -m)" in
        x86_64 | amd64) platform_key="linux-amd64" ;;
        aarch64 | arm64) platform_key="linux-arm64" ;;
        armv7l | armv7) platform_key="linux-armv7" ;;
        armv6l | armv6) platform_key="linux-armv6" ;;
        armv5l | armv5) platform_key="linux-armv5" ;;
        i386 | i686) platform_key="linux-386" ;;
        s390x) platform_key="linux-s390x" ;;
        *) echo -e "${red}Unsupported Xray CPU architecture: $(uname -m)${plain}"; return 1 ;;
    esac

    if [ -f /usr/local/huzf/bin/xray ]; then
        echo -e "${green}Xray kernel already installed; leaving it unchanged.${plain}"
        if [[ ! -s /usr/local/huzf/bin/XRAY_VERSION ]]; then
            local detected_version
            detected_version=$(/usr/local/huzf/bin/xray -version 2>/dev/null | awk 'NR==1 {print $2}')
            [[ -n "$detected_version" ]] && printf '%s\n' "${detected_version#v}" > /usr/local/huzf/bin/XRAY_VERSION
        fi
        return 0
    fi

    echo -e "${yellow}Checking Xray kernel installation...${plain}"
    local xray_manifest
    xray_manifest=$(load_xray_manifest "$xui_folder/xray-version-list.json" "$version_manifest") || {
        echo -e "${red}Failed to read Xray version manifest: ${version_manifest}${plain}"
        return 1
    }
    marker_version=$(printf '%s' "$xray_manifest" | jq -er '.versions | map(select(.current == true))[0].version // .versions[0].version') || {
        echo -e "${red}Failed to parse Xray version manifest.${plain}"
        return 1
    }
    asset_url=$(printf '%s' "$xray_manifest" | jq -er --arg version "$marker_version" --arg platform "$platform_key" '.versions[] | select(.version == $version) | .assets[$platform]') || {
        echo -e "${red}Failed to resolve Xray asset for ${platform_key}.${plain}"
        return 1
    }
    if [[ -z "$asset_url" || "$asset_url" == "null" ]]; then
        echo -e "${red}No Xray asset for $platform_key in version manifest.${plain}"
        return 1
    fi

    mkdir -p /usr/local/huzf/bin
    temp_binary=$(mktemp /usr/local/huzf/bin/xray.XXXXXX)
    echo -e "${yellow}Downloading Xray kernel v${marker_version} for ${platform_key} (~35MB)...${plain}"
    if ! fetch_file "$asset_url" "$temp_binary"; then
        rm -f "$temp_binary"
        echo -e "${red}Xray kernel download failed.${plain}"
        echo -e "${yellow}If GitHub is slow or blocked, retry with a mirror, for example:${plain}"
        echo -e "${yellow}  HUZF_GITHUB_MIRROR=https://ghfast.top/ bash install.sh${plain}"
        echo -e "${yellow}Or download manually: ${asset_url}${plain}"
        echo -e "${yellow}Save it to /usr/local/huzf/bin/xray, chmod 755, then rerun install.sh${plain}"
        return 1
    fi
    chmod 755 "$temp_binary"
    mv -f "$temp_binary" /usr/local/huzf/bin/xray
    printf '%s\n' "$marker_version" > /usr/local/huzf/bin/XRAY_VERSION
}

gen_random_string() {
    local length="$1"
    openssl rand -base64 $((length * 2)) \
        | tr -dc 'a-zA-Z0-9' \
        | head -c "$length"
}

install_acme() {
    echo -e "${green}Installing acme.sh for SSL certificate management...${plain}"
    cd ~ || return 1
    curl -s https://get.acme.sh | sh > /dev/null 2>&1
    if [ $? -ne 0 ]; then
        echo -e "${red}Failed to install acme.sh${plain}"
        return 1
    else
        echo -e "${green}acme.sh installed successfully${plain}"
    fi
    return 0
}

setup_ssl_certificate() {
    local domain="$1"
    local server_ip="$2"
    local existing_port="$3"
    local existing_webBasePath="$4"

    echo -e "${green}Setting up SSL certificate...${plain}"

    # Check if acme.sh is installed
    if ! command -v ~/.acme.sh/acme.sh &> /dev/null; then
        install_acme
        if [ $? -ne 0 ]; then
            echo -e "${yellow}Failed to install acme.sh, skipping SSL setup${plain}"
            return 1
        fi
    fi

    # Create certificate directory
    local certPath="/root/cert/${domain}"
    mkdir -p "$certPath"

    # Issue certificate
    echo -e "${green}Issuing SSL certificate for ${domain}...${plain}"
    echo -e "${yellow}Note: Port 80 must be open and accessible from the internet${plain}"

    ~/.acme.sh/acme.sh --set-default-ca --server letsencrypt --force > /dev/null 2>&1
    ~/.acme.sh/acme.sh --issue -d ${domain} --listen-v6 --standalone --httpport 80 --force

    if [ $? -ne 0 ]; then
        echo -e "${yellow}Failed to issue certificate for ${domain}${plain}"
        echo -e "${yellow}Please ensure port 80 is open and try again later with: huzf${plain}"
        echo -e "${yellow}Keeping any previously installed certificate files at ${certPath}.${plain}"
        return 1
    fi

    # Install certificate
    ~/.acme.sh/acme.sh --installcert -d ${domain} \
        --key-file /root/cert/${domain}/privkey.pem \
        --fullchain-file /root/cert/${domain}/fullchain.pem \
        --reloadcmd "systemctl restart huzf 2>/dev/null || rc-service huzf restart 2>/dev/null || true" > /dev/null 2>&1

    if [ $? -ne 0 ]; then
        echo -e "${yellow}Failed to install certificate${plain}"
        return 1
    fi

    # Enable auto-renew
    ~/.acme.sh/acme.sh --upgrade --auto-upgrade > /dev/null 2>&1
    # Secure permissions: private key readable only by owner
    chmod 600 $certPath/privkey.pem 2> /dev/null
    chmod 644 $certPath/fullchain.pem 2> /dev/null

    # Set certificate for panel
    local webCertFile="/root/cert/${domain}/fullchain.pem"
    local webKeyFile="/root/cert/${domain}/privkey.pem"

    if [[ -f "$webCertFile" && -f "$webKeyFile" ]]; then
        ${xui_folder}/huzf cert -webCert "$webCertFile" -webCertKey "$webKeyFile" > /dev/null 2>&1
        echo -e "${green}SSL certificate installed and configured successfully!${plain}"
        return 0
    else
        echo -e "${yellow}Certificate files not found${plain}"
        return 1
    fi
}

# Issue Let's Encrypt IP certificate with shortlived profile (~6 days validity)
# Requires acme.sh and port 80 open for HTTP-01 challenge
setup_ip_certificate() {
    local ipv4="$1"
    local ipv6="$2" # optional

    echo -e "${green}Setting up Let's Encrypt IP certificate (shortlived profile)...${plain}"
    echo -e "${yellow}Note: IP certificates are valid for ~6 days and will auto-renew.${plain}"
    echo -e "${yellow}Default listener is port 80. If you choose another port, ensure external port 80 forwards to it.${plain}"

    # Check for acme.sh
    if ! command -v ~/.acme.sh/acme.sh &> /dev/null; then
        install_acme
        if [ $? -ne 0 ]; then
            echo -e "${red}Failed to install acme.sh${plain}"
            return 1
        fi
    fi

    # Validate IP address
    if [[ -z "$ipv4" ]]; then
        echo -e "${red}IPv4 address is required${plain}"
        return 1
    fi

    if ! is_ipv4 "$ipv4"; then
        echo -e "${red}Invalid IPv4 address: $ipv4${plain}"
        return 1
    fi

    # Create certificate directory
    local certDir="/root/cert/ip"
    mkdir -p "$certDir"

    # Build domain arguments
    local domain_args="-d ${ipv4}"
    if [[ -n "$ipv6" ]] && is_ipv6 "$ipv6"; then
        domain_args="${domain_args} -d ${ipv6}"
        echo -e "${green}Including IPv6 address: ${ipv6}${plain}"
    fi

    # Set reload command for auto-renewal (add || true so it doesn't fail during first install)
    local reloadCmd="systemctl restart huzf 2>/dev/null || rc-service huzf restart 2>/dev/null || true"

    # Choose port for HTTP-01 listener (default 80, prompt override)
    local WebPort="" normalized_port alt_port
    read -rp "Port to use for ACME HTTP-01 listener (default 80): " WebPort || return 1
    WebPort="${WebPort:-80}"
    normalized_port=$(normalize_panel_port "$WebPort") || {
        echo -e "${red}Invalid port. Enter a decimal value from 1 to 65535.${plain}" >&2
        return 1
    }
    WebPort=$normalized_port

    # Ensure the standalone listener port is available and normalized.
    while is_port_in_use "$WebPort"; do
        echo -e "${yellow}Port ${WebPort} is in use.${plain}"
        read -rp "Enter another port for acme.sh standalone listener (leave empty to abort): " alt_port || return 1
        alt_port="${alt_port//[[:space:]]/}"
        [[ -n "$alt_port" ]] || { echo -e "${red}Port ${WebPort} is busy; cannot proceed.${plain}" >&2; return 1; }
        normalized_port=$(normalize_panel_port "$alt_port") || {
            echo -e "${red}Invalid port. Enter a decimal value from 1 to 65535.${plain}" >&2
            return 1
        }
        WebPort=$normalized_port
    done
    echo -e "${green}Using port ${WebPort} for standalone validation.${plain}"
    if [[ "$WebPort" -ne 80 ]]; then
        echo -e "${yellow}Reminder: Let's Encrypt still connects on port 80; forward external port 80 to ${WebPort}.${plain}"
    fi

    # Issue certificate with shortlived profile
    echo -e "${green}Issuing IP certificate for ${ipv4}...${plain}"
    ~/.acme.sh/acme.sh --set-default-ca --server letsencrypt --force > /dev/null 2>&1

    ~/.acme.sh/acme.sh --issue \
        ${domain_args} \
        --standalone \
        --server letsencrypt \
        --certificate-profile shortlived \
        --days 6 \
        --httpport ${WebPort} \
        --force

    if [ $? -ne 0 ]; then
        echo -e "${red}Failed to issue IP certificate${plain}"
        echo -e "${yellow}Please ensure port ${WebPort} is reachable (or forwarded from external port 80)${plain}"
        # Preserve both installed files and acme.sh renewal state on failure.
        echo -e "${yellow}Keeping existing certificate files and acme.sh state; inspect them before retrying.${plain}"
        return 1
    fi

    echo -e "${green}Certificate issued successfully, installing...${plain}"

    # Install certificate
    # Note: acme.sh may report "Reload error" and exit non-zero if reloadcmd fails,
    # but the cert files are still installed. We check for files instead of exit code.
    ~/.acme.sh/acme.sh --installcert -d ${ipv4} \
        --key-file "${certDir}/privkey.pem" \
        --fullchain-file "${certDir}/fullchain.pem" \
        --reloadcmd "${reloadCmd}" 2>&1 || true

    # Verify certificate files exist (don't rely on exit code - reloadcmd failure causes non-zero)
    if [[ ! -f "${certDir}/fullchain.pem" || ! -f "${certDir}/privkey.pem" ]]; then
        echo -e "${red}Certificate files not found after installation${plain}"
        # Preserve both installed files and acme.sh renewal state on failure.
        echo -e "${yellow}Keeping existing certificate files and acme.sh state; inspect them before retrying.${plain}"
        return 1
    fi

    echo -e "${green}Certificate files installed successfully${plain}"

    # Enable auto-upgrade for acme.sh (ensures cron job runs)
    ~/.acme.sh/acme.sh --upgrade --auto-upgrade > /dev/null 2>&1

    # Secure permissions: private key readable only by owner
    chmod 600 ${certDir}/privkey.pem 2> /dev/null
    chmod 644 ${certDir}/fullchain.pem 2> /dev/null

    # Configure panel to use the certificate
    echo -e "${green}Setting certificate paths for the panel...${plain}"
    ${xui_folder}/huzf cert -webCert "${certDir}/fullchain.pem" -webCertKey "${certDir}/privkey.pem"

    if [ $? -ne 0 ]; then
        echo -e "${yellow}Warning: Could not set certificate paths automatically${plain}"
        echo -e "${yellow}Certificate files are at:${plain}"
        echo -e "  Cert: ${certDir}/fullchain.pem"
        echo -e "  Key:  ${certDir}/privkey.pem"
    else
        echo -e "${green}Certificate paths configured successfully${plain}"
    fi

    echo -e "${green}IP certificate installed and configured successfully!${plain}"
    echo -e "${green}Certificate valid for ~6 days, auto-renews via acme.sh cron job.${plain}"
    echo -e "${yellow}acme.sh will automatically renew and reload huzf before expiry.${plain}"
    return 0
}

# Comprehensive manual SSL certificate issuance via acme.sh
ssl_cert_issue() {
    local existing_webBasePath=$(${xui_folder}/huzf setting -show true | grep 'webBasePath:' | awk -F': ' '{print $2}' | tr -d '[:space:]' | sed 's#^/##')
    local existing_port=$(${xui_folder}/huzf setting -show true | grep 'port:' | awk -F': ' '{print $2}' | tr -d '[:space:]')

    # check for acme.sh first
    if ! command -v ~/.acme.sh/acme.sh &> /dev/null; then
        echo "acme.sh could not be found. Installing now..."
        cd ~ || return 1
        curl -s https://get.acme.sh | sh
        if [ $? -ne 0 ]; then
            echo -e "${red}Failed to install acme.sh${plain}"
            return 1
        else
            echo -e "${green}acme.sh installed successfully${plain}"
        fi
    fi

    # get the domain here, and we need to verify it
    local domain=""
    while true; do
        read -rp "Please enter your domain name: " domain
        domain="${domain// /}" # Trim whitespace

        if [[ -z "$domain" ]]; then
            echo -e "${red}Domain name cannot be empty. Please try again.${plain}"
            continue
        fi

        if ! is_domain "$domain"; then
            echo -e "${red}Invalid domain format: ${domain}. Please enter a valid domain name.${plain}"
            continue
        fi

        break
    done
    echo -e "${green}Your domain is: ${domain}, checking it...${plain}"
    SSL_ISSUED_DOMAIN="${domain}"

    # detect existing certificate and reuse it if present
    local cert_exists=0
    if ~/.acme.sh/acme.sh --list 2> /dev/null | awk '{print $1}' | grep -Fxq "${domain}"; then
        cert_exists=1
        local certInfo=$(~/.acme.sh/acme.sh --list 2> /dev/null | grep -F "${domain}")
        echo -e "${yellow}Existing certificate found for ${domain}, will reuse it.${plain}"
        [[ -n "${certInfo}" ]] && echo "$certInfo"
    else
        echo -e "${green}Your domain is ready for issuing certificates now...${plain}"
    fi

    # create a directory for the certificate
    certPath="/root/cert/${domain}"
    # Preserve existing cert/key files while issuing or reusing a certificate.
    mkdir -p "$certPath"

    # get the port number for the standalone server
    local WebPort=80 normalized_port
    if ! read -rp "Please choose which port to use (default is 80): " WebPort; then
        echo -e "${red}Could not read the ACME listener port.${plain}" >&2
        return 1
    fi
    WebPort="${WebPort:-80}"
    normalized_port=$(normalize_panel_port "$WebPort") || {
        echo -e "${yellow}Invalid port; falling back to 80.${plain}"
        normalized_port=80
    }
    WebPort=$normalized_port
    if is_port_in_use "$WebPort"; then
        echo -e "${red}Port ${WebPort} is in use; cannot issue a standalone certificate.${plain}" >&2
        return 1
    fi
    echo -e "${green}Will use port: ${WebPort} to issue certificates. Please make sure external port 80 reaches it.${plain}"

    # Stop panel temporarily
    echo -e "${yellow}Stopping panel temporarily...${plain}"
    systemctl stop huzf 2> /dev/null || rc-service huzf stop 2> /dev/null

    if [[ ${cert_exists} -eq 0 ]]; then
        # issue the certificate
        ~/.acme.sh/acme.sh --set-default-ca --server letsencrypt --force
        ~/.acme.sh/acme.sh --issue -d ${domain} --listen-v6 --standalone --httpport ${WebPort} --force
        if [ $? -ne 0 ]; then
            echo -e "${red}Issuing certificate failed, please check logs.${plain}"
            echo -e "${yellow}Keeping existing acme.sh state for ${domain}.${plain}"
            systemctl start huzf 2> /dev/null || rc-service huzf start 2> /dev/null
            return 1
        else
            echo -e "${green}Issuing certificate succeeded, installing certificates...${plain}"
        fi
    else
        echo -e "${green}Using existing certificate, installing certificates...${plain}"
    fi

    # Setup reload command
    reloadCmd="systemctl restart huzf || rc-service huzf restart"
    echo -e "${green}Default --reloadcmd for ACME is: ${yellow}systemctl restart huzf || rc-service huzf restart${plain}"
    echo -e "${green}This command will run on every certificate issue and renew.${plain}"
    read -rp "Would you like to modify --reloadcmd for ACME? (y/n): " setReloadcmd
    if [[ "$setReloadcmd" == "y" || "$setReloadcmd" == "Y" ]]; then
        echo -e "\n${green}\t1.${plain} Preset: systemctl reload nginx ; systemctl restart huzf"
        echo -e "${green}\t2.${plain} Input your own command"
        echo -e "${green}\t0.${plain} Keep default reloadcmd"
        read -rp "Choose an option: " choice
        case "$choice" in
            1)
                echo -e "${green}Reloadcmd is: systemctl reload nginx ; systemctl restart huzf${plain}"
                reloadCmd="systemctl reload nginx ; systemctl restart huzf"
                ;;
            2)
                echo -e "${yellow}It's recommended to put huzf restart at the end${plain}"
                read -rp "Please enter your custom reloadcmd: " reloadCmd
                echo -e "${green}Reloadcmd is: ${reloadCmd}${plain}"
                ;;
            *)
                echo -e "${green}Keeping default reloadcmd${plain}"
                ;;
        esac
    fi

    # install the certificate
    local installOutput=""
    installOutput=$(~/.acme.sh/acme.sh --installcert -d ${domain} \
        --key-file /root/cert/${domain}/privkey.pem \
        --fullchain-file /root/cert/${domain}/fullchain.pem --reloadcmd "${reloadCmd}" 2>&1)
    local installRc=$?
    echo "${installOutput}"

    local installWroteFiles=0
    if echo "${installOutput}" | grep -q "Installing key to:" && echo "${installOutput}" | grep -q "Installing full chain to:"; then
        installWroteFiles=1
    fi

    if [[ -f "/root/cert/${domain}/privkey.pem" && -f "/root/cert/${domain}/fullchain.pem" && (${installRc} -eq 0 || ${installWroteFiles} -eq 1) ]]; then
        echo -e "${green}Installing certificate succeeded, enabling auto renew...${plain}"
    else
        echo -e "${red}Installing certificate failed, exiting.${plain}"
        if [[ ${cert_exists} -eq 0 ]]; then
            echo -e "${yellow}Keeping existing acme.sh state for ${domain}.${plain}"
        fi
        systemctl start huzf 2> /dev/null || rc-service huzf start 2> /dev/null
        return 1
    fi

    # enable auto-renew
    ~/.acme.sh/acme.sh --upgrade --auto-upgrade
    if [ $? -ne 0 ]; then
        echo -e "${yellow}Auto renew setup had issues, certificate details:${plain}"
        ls -lah /root/cert/${domain}/
        # Secure permissions: private key readable only by owner
        chmod 600 $certPath/privkey.pem 2> /dev/null
        chmod 644 $certPath/fullchain.pem 2> /dev/null
    else
        echo -e "${green}Auto renew succeeded, certificate details:${plain}"
        ls -lah /root/cert/${domain}/
        # Secure permissions: private key readable only by owner
        chmod 600 $certPath/privkey.pem 2> /dev/null
        chmod 644 $certPath/fullchain.pem 2> /dev/null
    fi

    # start panel
    systemctl start huzf 2> /dev/null || rc-service huzf start 2> /dev/null

    # Prompt user to set panel paths after successful certificate installation
    read -rp "Would you like to set this certificate for the panel? (y/n): " setPanel
    if [[ "$setPanel" == "y" || "$setPanel" == "Y" ]]; then
        local webCertFile="/root/cert/${domain}/fullchain.pem"
        local webKeyFile="/root/cert/${domain}/privkey.pem"

        if [[ -f "$webCertFile" && -f "$webKeyFile" ]]; then
            ${xui_folder}/huzf cert -webCert "$webCertFile" -webCertKey "$webKeyFile"
            echo -e "${green}Certificate paths set for the panel${plain}"
            echo -e "${green}Certificate File: $webCertFile${plain}"
            echo -e "${green}Private Key File: $webKeyFile${plain}"
            echo ""
            echo -e "${green}Access URL: https://${domain}:${existing_port}/${existing_webBasePath}${plain}"
            echo -e "${yellow}Panel will restart to apply SSL certificate...${plain}"
            systemctl restart huzf 2> /dev/null || rc-service huzf restart 2> /dev/null
        else
            echo -e "${red}Error: Certificate or private key file not found for domain: $domain.${plain}"
        fi
    else
        echo -e "${yellow}Skipping panel path setting.${plain}"
    fi

    return 0
}

# Reusable interactive SSL setup (domain or IP)
# Sets global `SSL_HOST` to the chosen domain/IP for Access URL usage
prompt_and_setup_ssl() {
    local panel_port="$1"
    local web_base_path="$2" # expected without leading slash
    local server_ip="$3"

    local ssl_choice=""

    echo -e "${yellow}Choose SSL certificate setup method:${plain}"
    echo -e "${green}1.${plain} Let's Encrypt for Domain (90-day validity, auto-renews)"
    echo -e "${green}2.${plain} Let's Encrypt for IP Address (6-day validity, auto-renews)"
    echo -e "${green}3.${plain} Custom SSL Certificate (Path to existing files)"
    echo -e "${blue}Note:${plain} Options 1 & 2 require port 80 open. Option 3 requires manual paths."
    read -rp "Choose an option (default 2 for IP): " ssl_choice
    ssl_choice="${ssl_choice// /}" # Trim whitespace

    # Default to 2 (IP cert) if input is empty or invalid (not 1 or 3)
    if [[ "$ssl_choice" != "1" && "$ssl_choice" != "3" ]]; then
        ssl_choice="2"
    fi

    case "$ssl_choice" in
        1)
            # User chose Let's Encrypt domain option
            echo -e "${green}Using Let's Encrypt for domain certificate...${plain}"
            if ssl_cert_issue; then
                local cert_domain="${SSL_ISSUED_DOMAIN}"
                if [[ -z "${cert_domain}" ]]; then
                    cert_domain=$(~/.acme.sh/acme.sh --list 2> /dev/null | tail -1 | awk '{print $1}')
                fi

                if [[ -n "${cert_domain}" ]]; then
                    SSL_HOST="${cert_domain}"
                    echo -e "${green}✓ SSL certificate configured successfully with domain: ${cert_domain}${plain}"
                else
                    echo -e "${yellow}SSL setup may have completed, but domain extraction failed${plain}"
                    SSL_HOST="${server_ip}"
                fi
            else
                echo -e "${red}SSL certificate setup failed for domain mode.${plain}"
                SSL_HOST="${server_ip}"
            fi
            ;;
        2)
            # User chose Let's Encrypt IP certificate option
            echo -e "${green}Using Let's Encrypt for IP certificate (shortlived profile)...${plain}"

            # Ask for optional IPv6
            local ipv6_addr=""
            read -rp "Do you have an IPv6 address to include? (leave empty to skip): " ipv6_addr
            ipv6_addr="${ipv6_addr// /}" # Trim whitespace

            # Stop panel if running (port 80 needed)
            if [[ $release == "alpine" ]]; then
                rc-service huzf stop > /dev/null 2>&1
            else
                systemctl stop huzf > /dev/null 2>&1
            fi

            setup_ip_certificate "${server_ip}" "${ipv6_addr}"
            if [ $? -eq 0 ]; then
                SSL_HOST="${server_ip}"
                echo -e "${green}✓ Let's Encrypt IP certificate configured successfully${plain}"
            else
                echo -e "${red}✗ IP certificate setup failed. Please check port 80 is open.${plain}"
                SSL_HOST="${server_ip}"
            fi
            ;;
        3)
            # User chose Custom Paths (User Provided) option
            echo -e "${green}Using custom existing certificate...${plain}"
            local custom_cert=""
            local custom_key=""
            local custom_domain=""

            # 3.1 Request Domain to compose Panel URL later
            read -rp "Please enter domain name certificate issued for: " custom_domain
            custom_domain="${custom_domain// /}" # Remove spaces

            # 3.2 Loop for Certificate Path
            while true; do
                read -rp "Input certificate path (keywords: .crt / fullchain): " custom_cert
                # Strip quotes if present
                custom_cert=$(echo "$custom_cert" | tr -d '"' | tr -d "'")

                if [[ -f "$custom_cert" && -r "$custom_cert" && -s "$custom_cert" ]]; then
                    break
                elif [[ ! -f "$custom_cert" ]]; then
                    echo -e "${red}Error: File does not exist! Try again.${plain}"
                elif [[ ! -r "$custom_cert" ]]; then
                    echo -e "${red}Error: File exists but is not readable (check permissions)!${plain}"
                else
                    echo -e "${red}Error: File is empty!${plain}"
                fi
            done

            # 3.3 Loop for Private Key Path
            while true; do
                read -rp "Input private key path (keywords: .key / privatekey): " custom_key
                # Strip quotes if present
                custom_key=$(echo "$custom_key" | tr -d '"' | tr -d "'")

                if [[ -f "$custom_key" && -r "$custom_key" && -s "$custom_key" ]]; then
                    break
                elif [[ ! -f "$custom_key" ]]; then
                    echo -e "${red}Error: File does not exist! Try again.${plain}"
                elif [[ ! -r "$custom_key" ]]; then
                    echo -e "${red}Error: File exists but is not readable (check permissions)!${plain}"
                else
                    echo -e "${red}Error: File is empty!${plain}"
                fi
            done

            # 3.4 Apply Settings via huzf binary
            ${xui_folder}/huzf cert -webCert "$custom_cert" -webCertKey "$custom_key" > /dev/null 2>&1

            # Set SSL_HOST for composing Panel URL
            if [[ -n "$custom_domain" ]]; then
                SSL_HOST="$custom_domain"
            else
                SSL_HOST="${server_ip}"
            fi

            echo -e "${green}✓ Custom certificate paths applied.${plain}"
            echo -e "${yellow}Note: You are responsible for renewing these files externally.${plain}"

            systemctl restart huzf > /dev/null 2>&1 || rc-service huzf restart > /dev/null 2>&1
            ;;
        *)
            echo -e "${red}Invalid option. Skipping SSL setup.${plain}"
            SSL_HOST="${server_ip}"
            ;;
    esac
}

config_after_install() {
    if [[ "${HUZF_INSTALL_NONINTERACTIVE:-}" == "1" ]]; then
        local config_webBasePath config_username config_password config_port ssl_host settings has_default web_base_path_value access_path
        [[ -s "${HUZF_SSL_CERT_FILE:-}" && -s "${HUZF_SSL_KEY_FILE:-}" ]] || {
            echo -e "${red}Self-signed certificate files are missing or empty.${plain}" >&2
            return 1
        }
        settings=$("${xui_folder}/huzf" setting -show true) || return 1
        has_default=$(printf '%s\n' "$settings" | awk -F': ' '/hasDefaultCredential:/ {print $2; exit}')
        config_port=$(printf '%s\n' "$settings" | awk -F': ' '/^port:/ {print $2; exit}')
        web_base_path_value=$(printf '%s\n' "$settings" | awk -F': ' '/^webBasePath:/ {print $2; exit}')
        config_webBasePath=${web_base_path_value#/}
        [[ -n "$config_webBasePath" ]] || config_webBasePath="/"
        ssl_host="${HUZF_SSL_HOST:-localhost}"
        if [[ "$has_default" == "true" ]]; then
            config_webBasePath=$(gen_random_string 24)
            config_username=$(gen_random_string 12)
            config_password=$(gen_random_string 20)
            if [[ -n "${HUZF_PANEL_PORT:-}" ]]; then
                config_port=$(normalize_panel_port "$HUZF_PANEL_PORT") || {
                    echo -e "${red}Invalid HUZF_PANEL_PORT; use a decimal port from 1024 through 65535.${plain}" >&2
                    return 1
                }
                if ((config_port < 1024 || config_port > 65535)) || [[ "$config_port" == "2096" ]] || is_port_in_use "$config_port"; then
                    echo -e "${red}HUZF_PANEL_PORT ${config_port} is reserved or already in use.${plain}" >&2
                    return 1
                fi
            else
                config_port=$(select_random_panel_port) || {
                    echo -e "${red}Could not find an available panel port.${plain}" >&2
                    return 1
                }
            fi
            "${xui_folder}/huzf" setting -username "$config_username" -password "$config_password" -port "$config_port" -webBasePath "$config_webBasePath" || return 1
            echo -e "${yellow}New username: ${config_username}${plain}"
            echo -e "${yellow}New password: ${config_password}${plain}"
        else
            [[ -n "$config_port" && -n "$config_webBasePath" ]] || {
                echo -e "${red}Could not read the existing panel port and web base path.${plain}" >&2
                return 1
            }
            echo -e "${green}Existing panel credentials and access settings are preserved.${plain}"
        fi
        "${xui_folder}/huzf" cert -webCert "$HUZF_SSL_CERT_FILE" -webCertKey "$HUZF_SSL_KEY_FILE" || return 1
        "${xui_folder}/huzf" migrate || return 1
        if [[ "$config_webBasePath" == "/" || -z "$config_webBasePath" ]]; then
            access_path="/"
        else
            access_path="/${config_webBasePath#/}"
        fi
        echo -e "${green}huzf one-click installation configured with a self-signed certificate.${plain}"
        echo -e "${yellow}Port: ${config_port}${plain}"
        echo -e "${yellow}WebBasePath: ${config_webBasePath}${plain}"
        echo -e "${yellow}Access URL: https://${ssl_host}:${config_port}${access_path}${plain}"
        echo -e "${yellow}Browsers will warn because this certificate is self-signed; add trust only if you understand the risk.${plain}"
        return 0
    fi

    local existing_hasDefaultCredential=$(${xui_folder}/huzf setting -show true | grep -Eo 'hasDefaultCredential: .+' | awk '{print $2}')
    local existing_webBasePath=$(${xui_folder}/huzf setting -show true | grep -Eo 'webBasePath: .+' | awk '{print $2}' | sed 's#^/##')
    local existing_port=$(${xui_folder}/huzf setting -show true | grep -Eo 'port: .+' | awk '{print $2}')
    # Properly detect empty cert by checking if cert: line exists and has content after it
    local existing_cert=$(${xui_folder}/huzf setting -getCert true | grep 'cert:' | awk -F': ' '{print $2}' | tr -d '[:space:]')
    local URL_lists=(
        "https://api4.ipify.org"
        "https://ipv4.icanhazip.com"
        "https://v4.api.ipinfo.io/ip"
        "https://ipv4.myexternalip.com/raw"
        "https://4.ident.me"
        "https://check-host.net/ip"
    )
    local server_ip=""
    for ip_address in "${URL_lists[@]}"; do
        local response=$(curl -s -w "\n%{http_code}" --max-time 3 "${ip_address}" 2> /dev/null)
        local http_code=$(echo "$response" | tail -n1)
        local ip_result=$(echo "$response" | head -n-1 | tr -d '[:space:]')
        if [[ "${http_code}" == "200" && -n "${ip_result}" ]]; then
            server_ip="${ip_result}"
            break
        fi
    done

    if [[ ${#existing_webBasePath} -lt 4 ]]; then
        if [[ "$existing_hasDefaultCredential" == "true" ]]; then
            local config_webBasePath=$(gen_random_string 18)
            local config_username=$(gen_random_string 10)
            local config_password=$(gen_random_string 10)

            if ! read -rp "Would you like to customize the Panel Port settings? (If not, a random port will be applied) [y/n]: " config_confirm; then
                echo -e "${red}Could not read the panel port selection.${plain}" >&2
                return 1
            fi
            if [[ "${config_confirm}" == "y" || "${config_confirm}" == "Y" ]]; then
                while true; do
                    if ! read -rp "Please set up the panel port: " config_port; then
                        echo -e "${red}Could not read the panel port.${plain}" >&2
                        return 1
                    fi
                    if config_port=$(normalize_panel_port "$config_port"); then
                        if [[ "$config_port" != "2096" ]] && ! is_port_in_use "$config_port"; then
                            break
                        fi
                        echo -e "${yellow}Port ${config_port} is reserved or already in use; choose another.${plain}"
                    else
                        echo -e "${yellow}Invalid port. Enter a decimal value from 1 to 65535.${plain}"
                    fi
                done
                echo -e "${yellow}Your Panel Port is: ${config_port}${plain}"
            else
                config_port=$(select_random_panel_port) || {
                    echo -e "${red}Could not find an available panel port after 100 attempts.${plain}" >&2
                    return 1
                }
                echo -e "${yellow}Generated random port: ${config_port}${plain}"
            fi

            ${xui_folder}/huzf setting -username "${config_username}" -password "${config_password}" -port "${config_port}" -webBasePath "${config_webBasePath}"

            echo ""
            echo -e "${green}═══════════════════════════════════════════${plain}"
            echo -e "${green}     SSL Certificate Setup (MANDATORY)     ${plain}"
            echo -e "${green}═══════════════════════════════════════════${plain}"
            echo -e "${yellow}For security, SSL certificate is required for all panels.${plain}"
            echo -e "${yellow}Let's Encrypt now supports both domains and IP addresses!${plain}"
            echo ""

            prompt_and_setup_ssl "${config_port}" "${config_webBasePath}" "${server_ip}"

            # Display final credentials and access information
            echo ""
            echo -e "${green}═══════════════════════════════════════════${plain}"
            echo -e "${green}     Panel Installation Complete!         ${plain}"
            echo -e "${green}═══════════════════════════════════════════${plain}"
            echo -e "${green}Username:    ${config_username}${plain}"
            echo -e "${green}Password:    ${config_password}${plain}"
            echo -e "${green}Port:        ${config_port}${plain}"
            echo -e "${green}WebBasePath: ${config_webBasePath}${plain}"
            echo -e "${green}Access URL:  https://${SSL_HOST}:${config_port}/${config_webBasePath}${plain}"
            echo -e "${green}═══════════════════════════════════════════${plain}"
            echo -e "${yellow}⚠ IMPORTANT: Save these credentials securely!${plain}"
            echo -e "${yellow}⚠ SSL Certificate: Enabled and configured${plain}"
        else
            local config_webBasePath=$(gen_random_string 18)
            echo -e "${yellow}WebBasePath is missing or too short. Generating a new one...${plain}"
            ${xui_folder}/huzf setting -webBasePath "${config_webBasePath}"
            echo -e "${green}New WebBasePath: ${config_webBasePath}${plain}"

            # If the panel is already installed but no certificate is configured, prompt for SSL now
            if [[ -z "${existing_cert}" ]]; then
                echo ""
                echo -e "${green}═══════════════════════════════════════════${plain}"
                echo -e "${green}     SSL Certificate Setup (RECOMMENDED)   ${plain}"
                echo -e "${green}═══════════════════════════════════════════${plain}"
                echo -e "${yellow}Let's Encrypt now supports both domains and IP addresses!${plain}"
                echo ""
                prompt_and_setup_ssl "${existing_port}" "${config_webBasePath}" "${server_ip}"
                echo -e "${green}Access URL:  https://${SSL_HOST}:${existing_port}/${config_webBasePath}${plain}"
            else
                # If a cert already exists, just show the access URL
                echo -e "${green}Access URL: https://${server_ip}:${existing_port}/${config_webBasePath}${plain}"
            fi
        fi
    else
        if [[ "$existing_hasDefaultCredential" == "true" ]]; then
            local config_username=$(gen_random_string 10)
            local config_password=$(gen_random_string 10)

            echo -e "${yellow}Default credentials detected. Security update required...${plain}"
            ${xui_folder}/huzf setting -username "${config_username}" -password "${config_password}"
            echo -e "Generated new random login credentials:"
            echo -e "###############################################"
            echo -e "${green}Username: ${config_username}${plain}"
            echo -e "${green}Password: ${config_password}${plain}"
            echo -e "###############################################"
        else
            echo -e "${green}Username, Password, and WebBasePath are properly set.${plain}"
        fi

        # Existing install: if no cert configured, prompt user for SSL setup
        # Properly detect empty cert by checking if cert: line exists and has content after it
        existing_cert=$(${xui_folder}/huzf setting -getCert true | grep 'cert:' | awk -F': ' '{print $2}' | tr -d '[:space:]')
        if [[ -z "$existing_cert" ]]; then
            echo ""
            echo -e "${green}═══════════════════════════════════════════${plain}"
            echo -e "${green}     SSL Certificate Setup (RECOMMENDED)   ${plain}"
            echo -e "${green}═══════════════════════════════════════════${plain}"
            echo -e "${yellow}Let's Encrypt now supports both domains and IP addresses!${plain}"
            echo ""
            prompt_and_setup_ssl "${existing_port}" "${existing_webBasePath}" "${server_ip}"
            echo -e "${green}Access URL:  https://${SSL_HOST}:${existing_port}/${existing_webBasePath}${plain}"
        else
            echo -e "${green}SSL certificate already configured. No action needed.${plain}"
        fi
    fi

    ${xui_folder}/huzf migrate
}

# Keep the extracted archive on the installation filesystem. Debian often uses
# a size-limited tmpfs for /tmp, while the compressed panel archive expands to
# more than 200 MB. GNU tar checkpoints also keep long scans visible over SSH;
# BusyBox tar on Alpine uses its regular command for compatibility.
check_install_space() {
    local target="$1" available_kb required_kb=$((300 * 1024))
    available_kb=$(df -Pk "$target" | awk 'NR == 2 {print $4}') || return 1
    if [[ ! "$available_kb" =~ ^[0-9]+$ ]]; then
        echo -e "${red}Could not determine free space on the filesystem containing $target.${plain}" >&2
        return 1
    fi
    if (( available_kb < required_kb )); then
        echo -e "${red}Not enough free space on the installation filesystem: ${available_kb} KiB available, at least ${required_kb} KiB required for the panel package and Xray.${plain}" >&2
        return 1
    fi
    echo -e "${green}Installation filesystem has $((available_kb / 1024)) MiB free; staging requires at least 300 MiB.${plain}"
}

tar_with_progress() {
    if [[ "$release" != "alpine" ]] && tar --help 2>&1 | grep -q -- '--checkpoint'; then
        tar --checkpoint=32768 --checkpoint-action=dot "$@"
    else
        tar "$@"
    fi
}

# Fail loudly if the release bundle is missing Geo data or installation cannot copy it.
verify_geo_assets() {
    local bin_dir="$1" file
    local -a geo_files=(
        geoip.dat geosite.dat
        geoip_IR.dat geosite_IR.dat
        geoip_RU.dat geosite_RU.dat
    )
    for file in "${geo_files[@]}"; do
        if [[ ! -s "$bin_dir/$file" ]]; then
            echo -e "${red}Required Geo asset is missing or empty: $bin_dir/$file${plain}" >&2
            return 1
        fi
    done
}

install_geo_assets() {
    local source_bin="$1" target_bin="$2" file
    local -a geo_files=(
        geoip.dat geosite.dat
        geoip_IR.dat geosite_IR.dat
        geoip_RU.dat geosite_RU.dat
    )
    verify_geo_assets "$source_bin" || return 1
    mkdir -p "$target_bin" || {
        echo -e "${red}Could not create Geo asset directory: $target_bin${plain}" >&2
        return 1
    }
    for file in "${geo_files[@]}"; do
        mv -f "$source_bin/$file" "$target_bin/$file" || {
            echo -e "${red}Failed to install $file from $source_bin to $target_bin${plain}" >&2
            return 1
        }
    done
    verify_geo_assets "$target_bin" || return 1
    echo -e "${green}Verified Geo assets installed in $target_bin:${plain}"
    ls -lh "$target_bin/geoip.dat" "$target_bin/geosite.dat" \
        "$target_bin/geoip_IR.dat" "$target_bin/geosite_IR.dat" \
        "$target_bin/geoip_RU.dat" "$target_bin/geosite_RU.dat"
}

install_huzf() {
    local install_root
    local manifest_url="https://raw.githubusercontent.com/Mr-huzhifei/vpn/main/version.json"
    local asset_url
    local version_manifest
    local archive checksum_rc
    if [[ "$xui_folder" == "/usr/local/huzf" && -x /usr/local/x-ui/x-ui && ! -x /usr/local/huzf/huzf ]]; then
        echo -e "${yellow}Keeping existing /usr/local/x-ui install path so its settings remain in place.${plain}"
        xui_folder="/usr/local/x-ui"
    fi
    install_root=$(dirname "$xui_folder")
    mkdir -p "$install_root" "$xui_folder"
    cd "$install_root" || exit 1
    check_install_space "$install_root" || exit 1

    if ! command -v jq >/dev/null 2>&1; then
        echo -e "${red}jq is required to read the panel version manifest.${plain}"
        exit 1
    fi

    # Resolve the initial or explicitly requested panel release from version.json.
    local manifest
    manifest=$(fetch_text "$manifest_url") || {
        echo -e "${red}Failed to fetch panel version manifest: ${manifest_url}${plain}"
        echo -e "${yellow}If GitHub is slow or blocked, retry with a mirror:${plain}"
        echo -e "${yellow}  HUZF_GITHUB_MIRROR=https://ghfast.top/ bash install.sh${plain}"
        exit 1
    }
    if [[ $# == 0 ]]; then
        version_manifest="$manifest"
        tag_version=$(printf '%s' "$version_manifest" | jq -r '.version')
    else
        tag_version=${1#v}
        versioned_manifest="https://raw.githubusercontent.com/Mr-huzhifei/vpn/v${tag_version}/version.json"
        version_manifest=$(fetch_text "$versioned_manifest") || { echo -e "${red}Version manifest for v${tag_version} is unavailable.${plain}"; exit 1; }
        [[ "$(printf '%s' "$version_manifest" | jq -r '.version' | sed 's/^v//')" == "$tag_version" ]] || { echo -e "${red}Requested tag and version manifest do not match.${plain}"; exit 1; }
    fi
    tag_version_numeric=${tag_version#v}
    if [[ ! "$tag_version_numeric" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
        echo -e "${red}Invalid semantic version: ${tag_version}${plain}"
        exit 1
    fi
    if [[ "$(printf '%s\n' "1.0.0" "$tag_version_numeric" | sort -V | head -n1)" != "1.0.0" ]]; then
        echo -e "${red}Please use a panel version at least v1.0.0.${plain}"
        exit 1
    fi
    asset_platform="linux-$(arch)"
    asset_url=$(printf '%s' "$version_manifest" | jq -r --arg platform "$asset_platform" '.assets[$platform]')
    if [[ -z "$asset_url" || "$asset_url" == "null" ]]; then
        echo -e "${red}No panel package is published for ${asset_platform}.${plain}"
        exit 1
    fi
    echo -e "Downloading huzf v${tag_version_numeric} panel package (~60MB)..."
    local archive="huzf-linux-$(arch).tar.gz"
    if ! fetch_file "$asset_url" "$archive"; then
        echo -e "${red}Panel package download failed.${plain}"
        echo -e "${yellow}If GitHub is slow or blocked, retry with a mirror:${plain}"
        echo -e "${yellow}  HUZF_GITHUB_MIRROR=https://ghfast.top/ bash install.sh${plain}"
        exit 1
    fi
    echo -e "${yellow}Validating release archive entries (progress dots may appear)...${plain}"
    if [[ ! -s "$archive" ]] || ! tar_with_progress -tzf "$archive" > "$archive.contents"; then
        rm -f "$archive" "$archive.contents"
        echo -e "${red}Downloaded panel package is empty or not a valid gzip tar archive.${plain}" >&2
        exit 1
    fi
    if ! awk '
        /^huzf\// && $0 !~ /(^|\/)\.\.($|\/)/ && $0 !~ /\\/ { next }
        { invalid=1; print "Unsafe or unexpected archive entry: " $0 > "/dev/stderr" }
        END { exit invalid }
    ' "$archive.contents"; then
        rm -f "$archive" "$archive.contents"
        echo -e "${red}Panel package contains paths outside its expected huzf/ directory.${plain}" >&2
        exit 1
    fi
    if ! grep -Fxq 'huzf/huzf' "$archive.contents"; then
        rm -f "$archive" "$archive.contents"
        echo -e "${red}Panel package does not contain the huzf application binary.${plain}" >&2
        exit 1
    fi
    echo -e "${yellow}Checking archive file types before extraction (progress dots may appear)...${plain}"
    if ! tar_with_progress -tvzf "$archive" > "$archive.verbose"; then
        rm -f "$archive" "$archive.contents" "$archive.verbose"
        echo -e "${red}Could not list the downloaded panel package.${plain}" >&2
        exit 1
    fi
    if awk '$1 ~ /^[lhpcbs]/ {found=1; print "Refusing archive link or special file: " $0 > "/dev/stderr"} END {exit !found}' "$archive.verbose"; then
        rm -f "$archive" "$archive.contents" "$archive.verbose"
        echo -e "${red}Panel package contains a link or special file; refusing extraction.${plain}" >&2
        exit 1
    fi
    rm -f "$archive.contents" "$archive.verbose"
    if verify_asset_checksum "$asset_url" "$archive"; then
        :
    else
        checksum_rc=$?
        if [[ "$checksum_rc" -ne 2 ]]; then
            rm -f "$archive"
            exit 1
        fi
    fi
    package_dir=$(mktemp -d "$install_root/.huzf-package.XXXXXX") || { rm -f "$archive"; echo -e "${red}Could not create a staging directory on $install_root.${plain}" >&2; exit 1; }
    echo -e "${yellow}Extracting validated panel package on the installation filesystem into $package_dir (progress dots may appear)...${plain}"
    if ! tar_with_progress -zxf "$archive" -C "$package_dir" || [[ ! -f "$package_dir/huzf/huzf" || -L "$package_dir/huzf/huzf" ]]; then
        rm -rf "$package_dir"
        rm -f "$archive"
        echo -e "${red}Panel package extraction or staged binary validation failed.${plain}" >&2
        exit 1
    fi
    verify_geo_assets "$package_dir/huzf/bin" || {
        rm -rf "$package_dir"
        rm -f "$archive"
        exit 1
    }
    rm -f "$archive"
    cli_temp="/usr/bin/huzf-temp.$$"
    if [[ ! -s "$package_dir/huzf/huzf.sh" ]]; then
        echo -e "${red}Panel package does not contain its matching huzf.sh management script.${plain}" >&2
        exit 1
    fi
    cp -f "$package_dir/huzf/huzf.sh" "$cli_temp" || {
        echo -e "${red}Could not stage the version-matched huzf.sh.${plain}" >&2
        exit 1
    }
    bash -n "$cli_temp" || { echo -e "${red}Packaged huzf.sh failed syntax validation.${plain}" >&2; exit 1; }

    # Stop only a recognized legacy panel service. Do not touch an unrelated
    # service merely because it happens to be named x-ui.
    local has_legacy_xui=false
    if [[ -x /usr/local/x-ui/x-ui || -x "$xui_folder/x-ui" ]]; then
        has_legacy_xui=true
    fi
    if [[ $release == "alpine" ]]; then
        if [[ "$has_legacy_xui" == true ]]; then
            stop_service_bounded x-ui || exit 1
            rc-update del x-ui 2>/dev/null || true
            rm -f /etc/init.d/x-ui
        else
            echo -e "${yellow}No legacy x-ui binary found; leaving any unrelated x-ui service untouched.${plain}"
        fi
        stop_service_bounded huzf || exit 1
    else
        if [[ "$has_legacy_xui" == true ]]; then
            stop_service_bounded x-ui || exit 1
            systemctl disable x-ui 2>/dev/null || true
            rm -f "${xui_service}/x-ui.service"
        else
            echo -e "${yellow}No legacy x-ui binary found; leaving any unrelated x-ui service untouched.${plain}"
        fi
        stop_service_bounded huzf || exit 1
    fi
    systemctl daemon-reload 2>/dev/null || true
    mkdir -p "$xui_folder"
    echo -e "${green}Legacy service handling complete; installing the validated package...${plain}"
    if [[ -e ${xui_folder}/ ]]; then
        rm -f "${xui_folder}/x-ui" "${xui_folder}/x-ui.sh" \
            "${xui_folder}/x-ui.service" "${xui_folder}/x-ui.service.debian" \
            "${xui_folder}/x-ui.service.arch" "${xui_folder}/x-ui.service.rhel"
    fi

    # The archive was checksum-verified and extracted into package_dir before
    # stopping services, so invalid packages cannot take the old panel offline.
    if [[ -f "$package_dir/huzf/huzf" && ! -L "$package_dir/huzf/huzf" ]]; then
        cp -f "$package_dir/huzf/huzf" "$xui_folder/huzf"
        cp -f "$package_dir/huzf/huzf.sh" "$xui_folder/huzf.sh"
        cp -f "$package_dir/huzf/huzf.service."* "$package_dir/huzf/huzf.rc" "$xui_folder/" 2>/dev/null || true
        if ! install_geo_assets "$package_dir/huzf/bin" "$xui_folder/bin"; then
            echo -e "${red}Geo asset installation failed; refusing to report a successful install.${plain}" >&2
            exit 1
        fi
        mkdir -p /usr/local/huzf/bin
        if [[ ! -e /usr/local/huzf/bin/xray ]]; then
            for candidate in "$xui_folder/bin/xray-linux-$(arch)" "$xui_folder/bin/xray-linux-arm"; do
                if [[ -x "$candidate" ]]; then
                    cp -f "$candidate" /usr/local/huzf/bin/xray
                    chmod 755 /usr/local/huzf/bin/xray
                    break
                fi
            done
        fi
        cp -f "$package_dir/huzf/VERSION" "$xui_folder/VERSION" 2>/dev/null || true
        cp -f "$package_dir/huzf/xray-version-list.json" "$xui_folder/xray-version-list.json" 2>/dev/null || true
    else
        rm -rf "$package_dir"
        echo -e "${red}Package does not contain the huzf application binary.${plain}"
        exit 1
    fi
    rm -rf "$package_dir"
    chmod +x "$xui_folder/huzf" "$xui_folder/huzf.sh"
    mkdir -p /usr/local/huzf/bin
    migrate_legacy_install || {
        echo -e "${red}Legacy installation migration failed.${plain}" >&2
        exit 1
    }
    install_xray_kernel || {
        echo -e "${red}Xray kernel installation failed; aborting before service startup.${plain}" >&2
        exit 1
    }

    # Update huzf cli and se set permission
    mv -f "$cli_temp" /usr/bin/huzf
    cli_temp=''
    chmod +x /usr/bin/huzf
    rm -f /usr/bin/x-ui
    mkdir -p "${HUZF_LOG_FOLDER:-${XUI_LOG_FOLDER:-/var/log/huzf}}"
    config_after_install || {
        echo -e "${red}Panel configuration failed; refusing to continue with service startup.${plain}" >&2
        exit 1
    }

    # Etckeeper compatibility
    if [ -d "/etc/.git" ]; then
        touch "/etc/.gitignore"
        for db_file in "huzf/huzf.db" "x-ui/x-ui.db" "x-ui/huzf.db"; do
            if ! grep -Fqx "$db_file" "/etc/.gitignore"; then
                echo "$db_file" >> "/etc/.gitignore"
                echo -e "${green}Added $db_file to /etc/.gitignore for etckeeper${plain}"
            fi
        done
    fi

    if [[ $release == "alpine" ]]; then
        if ! fetch_file "https://raw.githubusercontent.com/Mr-huzhifei/vpn/main/huzf.rc" /etc/init.d/huzf; then
            echo -e "${red}Failed to download huzf.rc${plain}"
            exit 1
        fi
        chmod +x /etc/init.d/huzf
        rc-update add huzf
        rc-service huzf start
    else
        # Install systemd service file
        service_installed=false

        if [ -f "huzf.service" ]; then
            echo -e "${green}Found huzf.service in extracted files, installing...${plain}"
            cp -f huzf.service ${xui_service}/ > /dev/null 2>&1
            if [[ $? -eq 0 ]]; then
                service_installed=true
            fi
        fi

        if [ "$service_installed" = false ]; then
            case "${release}" in
                ubuntu | debian | armbian)
                    if [ -f "huzf.service.debian" ]; then
                        echo -e "${green}Found huzf.service.debian in extracted files, installing...${plain}"
                        cp -f huzf.service.debian ${xui_service}/huzf.service > /dev/null 2>&1
                        if [[ $? -eq 0 ]]; then
                            service_installed=true
                        fi
                    fi
                    ;;
                arch | manjaro | parch | parabola | parabola)
                    if [ -f "huzf.service.arch" ]; then
                        echo -e "${green}Found huzf.service.arch in extracted files, installing...${plain}"
                        cp -f huzf.service.arch ${xui_service}/huzf.service > /dev/null 2>&1
                        if [[ $? -eq 0 ]]; then
                            service_installed=true
                        fi
                    fi
                    ;;
                *)
                    if [ -f "huzf.service.rhel" ]; then
                        echo -e "${green}Found huzf.service.rhel in extracted files, installing...${plain}"
                        cp -f huzf.service.rhel ${xui_service}/huzf.service > /dev/null 2>&1
                        if [[ $? -eq 0 ]]; then
                            service_installed=true
                        fi
                    fi
                    ;;
            esac
        fi

        # If service file not found in tar.gz, download from GitHub
        if [ "$service_installed" = false ]; then
            echo -e "${yellow}Service files not found in tar.gz, downloading from GitHub...${plain}"
            local service_url
            case "${release}" in
                ubuntu | debian | armbian)
                    service_url="https://raw.githubusercontent.com/Mr-huzhifei/vpn/main/huzf.service.debian"
                    ;;
                arch | manjaro | parch | parabola | parabola)
                    service_url="https://raw.githubusercontent.com/Mr-huzhifei/vpn/main/huzf.service.arch"
                    ;;
                *)
                    service_url="https://raw.githubusercontent.com/Mr-huzhifei/vpn/main/huzf.service.rhel"
                    ;;
            esac

            if ! fetch_file "$service_url" "${xui_service}/huzf.service"; then
                echo -e "${red}Failed to install huzf.service from GitHub${plain}"
                exit 1
            fi
            service_installed=true
        fi

        if [ "$service_installed" = true ]; then
            echo -e "${green}Setting up systemd unit...${plain}"
            chown root:root "${xui_service}/huzf.service" > /dev/null 2>&1 || exit 1
            chmod 644 "${xui_service}/huzf.service" > /dev/null 2>&1 || exit 1
            timeout 30s systemctl daemon-reload || {
                echo -e "${red}systemctl daemon-reload failed or timed out.${plain}" >&2
                exit 1
            }
            timeout 30s systemctl enable huzf || {
                echo -e "${red}systemctl enable huzf failed or timed out.${plain}" >&2
                exit 1
            }
            echo -e "${yellow}Starting huzf systemd service (90-second limit)...${plain}"
            timeout 90s systemctl start huzf || {
                echo -e "${red}systemctl start huzf failed or timed out; recent service logs follow.${plain}" >&2
                timeout 10s systemctl status huzf --no-pager -l >&2 || true
                timeout 10s journalctl -u huzf -n 80 --no-pager >&2 || true
                exit 1
            }
        else
            echo -e "${red}Failed to install huzf.service file${plain}"
            exit 1
        fi
    fi

    echo -e "${green}huzf ${tag_version}${plain} installation finished, it is running now..."
    echo -e ""
    echo -e "┌───────────────────────────────────────────────────────┐
│  ${blue}huzf control menu usages (subcommands):${plain}              │
│                                                       │
│  ${blue}huzf${plain}              - Admin Management Script          │
│  ${blue}huzf start${plain}        - Start                            │
│  ${blue}huzf stop${plain}         - Stop                             │
│  ${blue}huzf restart${plain}      - Restart                          │
│  ${blue}huzf status${plain}       - Current Status                   │
│  ${blue}huzf settings${plain}     - Current Settings                 │
│  ${blue}huzf enable${plain}       - Enable Autostart on OS Startup   │
│  ${blue}huzf disable${plain}      - Disable Autostart on OS Startup  │
│  ${blue}huzf log${plain}          - Check logs                       │
│  ${blue}huzf banlog${plain}       - Check Fail2ban ban logs          │
│  ${blue}huzf update${plain}       - Update                           │
│  ${blue}huzf legacy${plain}       - Legacy version                   │
│  ${blue}huzf install${plain}      - Install                          │
│  ${blue}huzf uninstall${plain}    - Uninstall                        │
└───────────────────────────────────────────────────────┘"
}

echo -e "${green}Running...${plain}"
install_base || exit 1
install_huzf "$@"
