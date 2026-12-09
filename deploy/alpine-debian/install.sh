#!/bin/sh
# One-click GHCR image deployment for Alpine Linux and Debian 13.
set -eu
umask 077

TIMEZONE='Asia/Shanghai'
CERT_DIR='/root/cert/huzf'
CERT_FILE="$CERT_DIR/fullchain.pem"
KEY_FILE="$CERT_DIR/privkey.pem"
cert_host='localhost'

fail() {
    printf 'ERROR: %s\n' "$*" >&2
    exit 1
}

[ "$(id -u)" -eq 0 ] || fail 'Run this script as root.'

case "$(uname -m)" in
    x86_64|amd64|aarch64|arm64|armv7l|armv7|armv6l|armv6|i386|i686) ;;
    *) fail "No published vpn GHCR image for architecture $(uname -m). Supported: amd64, arm64, armv7, armv6, 386." ;;
esac

# Catch legacy native background runners that predate installer locking.
for proc_cmdline in /proc/[0-9]*/cmdline; do
    [ -r "$proc_cmdline" ] || continue
    process_id=${proc_cmdline#/proc/}
    process_id=${process_id%/cmdline}
    [ "$process_id" = "$$" ] && continue
    runner_arg=$( { tr '\000' '\n' < "$proc_cmdline" | sed -n '2p'; } 2>/dev/null) || true
    case "$runner_arg" in
        /root/huzf-native-install.*)
            fail "Legacy native installer PID $process_id is still running; inspect /var/log/huzf-native-install.log and let it finish before switching to Docker."
            ;;
    esac
done
if [ -d /run/lock/huzf-native-installer.lock ]; then
    rm -f /run/lock/huzf-native-installer.lock/owner /run/lock/huzf-native-installer.lock/pid
    rmdir /run/lock/huzf-native-installer.lock 2>/dev/null || fail 'A native installer lock remains; inspect /var/log/huzf-native-install.log and verify its process is gone.'
fi

# Reserve a short-lived outer lock while creating the background runner, then
# hand ownership to that runner after it starts.
mkdir -p /run/lock
LOCK_DIR='/run/lock/huzf-install.lock'
LOCK_TOKEN="docker-$$"
if ! mkdir "$LOCK_DIR" 2>/dev/null; then
    lock_pid=$(cat "$LOCK_DIR/pid" 2>/dev/null || true)
    case "$lock_pid" in
        ''|*[!0-9]*) fail 'Installer lock has no valid PID; inspect /run/lock/huzf-install.lock before removing it.' ;;
    esac
    if kill -0 "$lock_pid" 2>/dev/null; then
        fail "Another huzf installer (PID $lock_pid) is already running. Wait for it to finish."
    fi
    fail 'Installer lock owner is stale; inspect it and remove it before retrying.'
fi
LOCK_HANDOFF=0
temp_dir=''
runner_file=''
cleanup_outer() {
    [ -z "$temp_dir" ] || rm -rf "$temp_dir"
    if [ "$LOCK_HANDOFF" != 1 ]; then
        [ -z "$runner_file" ] || rm -f "$runner_file"
        if [ "$(cat "$LOCK_DIR/owner" 2>/dev/null || true)" = "$LOCK_TOKEN" ]; then
            rm -f "$LOCK_DIR/owner" "$LOCK_DIR/pid"
            rmdir "$LOCK_DIR" 2>/dev/null || true
        fi
    fi
}
trap cleanup_outer EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM
printf '%s\n' "$LOCK_TOKEN" > "$LOCK_DIR/owner"
printf '%s\n' "$$" > "$LOCK_DIR/pid"

if [ ! -r /etc/os-release ]; then
    fail '/etc/os-release is missing; cannot detect the operating system.'
fi
# shellcheck disable=SC1091
. /etc/os-release

case "${ID:-}" in
    alpine)
        apk update
        apk add --no-cache bash curl openssl ca-certificates tzdata
        ;;
    debian)
        case "${VERSION_ID:-}" in
            13|13.*) ;;
            *) fail "This script supports Debian 13 only (detected ${VERSION_ID:-unknown})." ;;
        esac
        apt-get update
        DEBIAN_FRONTEND=noninteractive apt-get install -y bash curl openssl ca-certificates tzdata
        ;;
    *)
        fail "Unsupported OS: ${PRETTY_NAME:-${ID:-unknown}}. Supported: Alpine Linux and Debian 13."
        ;;
esac

[ -f "/usr/share/zoneinfo/$TIMEZONE" ] || fail "Timezone data not found for $TIMEZONE."
ln -snf "/usr/share/zoneinfo/$TIMEZONE" /etc/localtime
printf '%s\n' "$TIMEZONE" > /etc/timezone
export TZ="$TIMEZONE"
printf 'Timezone configured: %s\n' "$TIMEZONE"

# Keep existing root shell configuration and add this managed block only once.
ASHRC='/root/.ashrc'
PROFILE='/root/.profile'
touch "$ASHRC" "$PROFILE"
chmod 600 "$ASHRC" "$PROFILE"
if ! grep -Fq '# >>> huzf ash prompt >>>' "$ASHRC"; then
    cat >> "$ASHRC" <<'ASHRC_EOF'

# >>> huzf ash prompt >>>
# ash (Alpine) and bash (Debian root shell) need different non-printing markers.
if [ -n "${BASH_VERSION:-}" ]; then
    PS1='\[\e[1;32m\][\t] \[\e[1;36m\]\u@hzf\[\e[0m\]:\[\e[1;34m\]\w\[\e[0m\]# '
else
    _huzf_esc=$(printf '\033')
    PS1="${_huzf_esc}[1;32m[\\t] ${_huzf_esc}[1;36m${USER:-root}@hzf${_huzf_esc}[0m:${_huzf_esc}[1;34m\\w${_huzf_esc}[0m# "
    unset _huzf_esc
fi
# <<< huzf ash prompt <<<
ASHRC_EOF
fi
if ! grep -Fq '# >>> huzf root profile >>>' "$PROFILE"; then
    cat >> "$PROFILE" <<'PROFILE_EOF'

# >>> huzf root profile >>>
export TZ='Asia/Shanghai'
export ENV='/root/.ashrc'
[ -r /root/.ashrc ] && . /root/.ashrc
# <<< huzf root profile <<<
PROFILE_EOF
fi
printf 'Configured /root/.ashrc and /root/.profile. Start a new root shell to load the prompt.\n'

valid_ipv4() {
    value=$1
    case "$value" in
        ''|*[!0-9.]*) return 1 ;;
    esac
    old_ifs=$IFS
    IFS=.
    # Intentional splitting for strict IPv4 validation.
    set -- $value
    IFS=$old_ifs
    [ "$#" -eq 4 ] || return 1
    for octet do
        case "$octet" in
            ''|*[!0-9]*) return 1 ;;
        esac
        [ "${#octet}" -le 3 ] || return 1
        octet=$(printf '%s' "$octet" | sed 's/^0*//')
        [ -n "$octet" ] || octet=0
        [ "$octet" -le 255 ] 2>/dev/null || return 1
    done
    return 0
}

valid_domain() {
    case "$1" in
        ''|*[!A-Za-z0-9.-]*|.*|*.|*..*) return 1 ;;
        *.*) ;;
        *) return 1 ;;
    esac
    domain=$1
    [ "${#domain}" -le 253 ] || return 1
    old_ifs=$IFS
    IFS=.
    set -- $domain
    IFS=$old_ifs
    for label do
        case "$label" in
            ''|-*|*-) return 1 ;;
        esac
        [ "${#label}" -le 63 ] || return 1
    done
    return 0
}

# Discover the URL host once, whether the certificate is new or being reused.
public_ipv4=$(curl -4fsS --max-time 8 https://api.ipify.org 2>/dev/null || true)
if ! valid_ipv4 "$public_ipv4"; then
    public_ipv4=''
fi
if [ -n "${HUZF_CERT_DOMAIN:-}" ]; then
    valid_domain "$HUZF_CERT_DOMAIN" || fail 'HUZF_CERT_DOMAIN must be a plain DNS name (no URL, port, or wildcard).'
    cert_host=$HUZF_CERT_DOMAIN
elif [ -n "$public_ipv4" ]; then
    cert_host=$public_ipv4
fi

# OpenSSL's maximum practical X.509 expiry is 9999-12-31, not infinity.
# Compute the exact remaining day count so OpenSSL can encode that date.
current_year=$(date -u +%Y)
day_of_year=$(date -u +%j)
while [ "${day_of_year#0}" != "$day_of_year" ]; do
    day_of_year=${day_of_year#0}
done
[ -n "$day_of_year" ] || day_of_year=0
leap_days_end=$((9999 / 4 - 9999 / 100 + 9999 / 400))
leap_days_current=$((current_year / 4 - current_year / 100 + current_year / 400))
days_this_year=365
if [ $((current_year % 4)) -eq 0 ] && { [ $((current_year % 100)) -ne 0 ] || [ $((current_year % 400)) -eq 0 ]; }; then
    days_this_year=366
fi
# Leave three days below the ASN.1/OpenSSL upper bound for year 9999.
certificate_days=$((days_this_year - day_of_year + 365 * (9999 - current_year) + leap_days_end - leap_days_current - 3))
[ "$certificate_days" -gt 0 ] || fail 'Could not calculate a valid certificate lifetime.'

if [ -e "$CERT_FILE" ] || [ -e "$KEY_FILE" ]; then
    [ -s "$CERT_FILE" ] && [ -s "$KEY_FILE" ] || fail "Incomplete existing certificate under $CERT_DIR; refusing to overwrite it."
    openssl x509 -in "$CERT_FILE" -noout >/dev/null 2>&1 || fail "Existing certificate is invalid: $CERT_FILE"
    openssl pkey -in "$KEY_FILE" -noout >/dev/null 2>&1 || fail "Existing private key is invalid: $KEY_FILE"
    cert_public=$(openssl x509 -in "$CERT_FILE" -pubkey -noout) || fail 'Could not read the public key from the existing certificate.'
    key_public=$(openssl pkey -in "$KEY_FILE" -pubout) || fail 'Could not read the existing private key.'
    [ "$cert_public" = "$key_public" ] || fail 'Existing certificate and private key do not match.'
    if [ -n "${HUZF_CERT_DOMAIN:-}" ]; then
        openssl x509 -in "$CERT_FILE" -noout -checkhost "$HUZF_CERT_DOMAIN" >/dev/null 2>&1 || fail "Existing certificate does not cover $HUZF_CERT_DOMAIN; back up and move $CERT_DIR before regenerating it."
        cert_host=$HUZF_CERT_DOMAIN
    elif [ -n "$public_ipv4" ] && openssl x509 -in "$CERT_FILE" -noout -checkip "$public_ipv4" >/dev/null 2>&1; then
        cert_host=$public_ipv4
    elif openssl x509 -in "$CERT_FILE" -noout -checkhost localhost >/dev/null 2>&1; then
        cert_host=localhost
        printf 'WARNING: Existing certificate does not cover the detected public host; access URL uses localhost.\n' >&2
    else
        fail 'Existing certificate does not cover the detected public host or localhost; back up and move the certificate directory before rerunning.'
    fi
    printf 'Reusing existing certificate: %s\n' "$CERT_FILE"
else
    mkdir -p "$CERT_DIR"
    chmod 700 "$CERT_DIR"
    temp_dir=$(mktemp -d "$CERT_DIR/.huzf-cert.XXXXXX")

    subject_alt_names='DNS:localhost,IP:127.0.0.1,IP:::1'
    if [ -n "${HUZF_CERT_DOMAIN:-}" ]; then
        subject_alt_names="$subject_alt_names,DNS:$HUZF_CERT_DOMAIN"
    fi
    if [ -n "$public_ipv4" ]; then
        subject_alt_names="$subject_alt_names,IP:$public_ipv4"
    fi

    openssl req -x509 -newkey rsa:2048 -nodes -sha256 \
        -keyout "$temp_dir/privkey.pem" \
        -out "$temp_dir/fullchain.pem" \
        -days "$certificate_days" \
        -subj "/CN=huzf" \
        -addext "subjectAltName=$subject_alt_names" \
        || fail 'OpenSSL could not generate the self-signed certificate.'
    chmod 600 "$temp_dir/privkey.pem"
    chmod 644 "$temp_dir/fullchain.pem"
    mv "$temp_dir/privkey.pem" "$KEY_FILE"
    mv "$temp_dir/fullchain.pem" "$CERT_FILE"
    rmdir "$temp_dir"
    temp_dir=''
    printf 'Created self-signed certificate: %s\n' "$CERT_FILE"
    printf 'Certificate expiry: %s (X.509 cannot encode literal infinity).\n' "$(openssl x509 -in "$CERT_FILE" -noout -enddate | cut -d= -f2)"
    printf 'Certificate SANs: %s\n' "$subject_alt_names"
    if [ -z "${HUZF_CERT_DOMAIN:-}" ] && [ -z "$public_ipv4" ]; then
        printf 'WARNING: Public IPv4 detection failed; provide HUZF_CERT_DOMAIN when rerunning to add a DNS SAN.\n' >&2
    fi
fi

# The GHCR panel image ships Xray inside the container. Do not install a host binary.
export HUZF_DOCKER_IMAGE="${HUZF_DOCKER_IMAGE:-ghcr.io/mr-huzhifei/vpn:latest}"
export HUZF_CERT_HOST="${HUZF_CERT_DOMAIN:-$cert_host}"
export HUZF_ENABLE_TUN="${HUZF_ENABLE_TUN:-0}"
export HUZF_ENABLE_FAIL2BAN="${HUZF_ENABLE_FAIL2BAN:-false}"
case "$HUZF_ENABLE_TUN" in
    0) ;;
    1) [ -c /dev/net/tun ] || fail 'HUZF_ENABLE_TUN=1 requires host device /dev/net/tun.' ;;
    *) fail 'HUZF_ENABLE_TUN must be 0 or 1.' ;;
esac
case "$HUZF_ENABLE_FAIL2BAN" in
    true|false) ;;
    *) fail 'HUZF_ENABLE_FAIL2BAN must be true or false.' ;;
esac

# The project GHCR image already bundles the matching Xray runtime. Docker
# pulls that image; no standalone Xray binary is downloaded onto the host.
runner_file=$(mktemp /root/huzf-docker-install.XXXXXX)
RUNNER=$runner_file
cat > "$RUNNER" <<'RUNNER_EOF'
#!/bin/sh
set -eu

LOCK_DIR='/run/lock/huzf-install.lock'
LOCK_TOKEN=${HUZF_INSTALL_LOCK_TOKEN:-${HUZF_DOCKER_LOCK_TOKEN:-}}
INSTALL_DIR='/opt/huzf'
DB_DIR='/etc/huzf'
CERT_ROOT='/root/cert'
LOG_DIR='/var/log/huzf'
IMAGE="${HUZF_DOCKER_IMAGE:-ghcr.io/mr-huzhifei/vpn:latest}"
INSTALL_LOG='/var/log/huzf-docker-install.log'
[ -n "$LOCK_TOKEN" ] && [ "$(cat "$LOCK_DIR/owner" 2>/dev/null || true)" = "$LOCK_TOKEN" ] || { printf 'Docker deployment lock ownership mismatch.\n' >&2; exit 1; }
# Transfer lock liveness to this long-running worker before the launcher exits.
printf '%s\n' "$$" > "$LOCK_DIR/pid"
native_huzf_was_active=0
native_xui_was_active=0
native_huzf_was_enabled=0
native_xui_was_enabled=0
deployment_complete=0

fail() {
    printf 'ERROR: %s\n' "$*" >&2
    exit 1
}

rollback_native_services() {
    [ "$deployment_complete" = 1 ] && return 0
    if [ "$native_huzf_was_enabled" = 1 ]; then
        if [ "$ID" = alpine ]; then
            rc-update add huzf default >/dev/null 2>&1 || true
        else
            systemctl enable huzf >/dev/null 2>&1 || true
        fi
    fi
    if [ "$native_huzf_was_active" = 1 ]; then
        printf 'Docker migration failed; restarting the previously active native huzf service.\n' >&2
        if [ "$ID" = alpine ]; then
            timeout 120s rc-service huzf start >/dev/null 2>&1 || true
        else
            systemctl start huzf >/dev/null 2>&1 || true
        fi
    fi
    if [ "$native_xui_was_enabled" = 1 ]; then
        if [ "$ID" = alpine ]; then
            rc-update add x-ui default >/dev/null 2>&1 || true
        else
            systemctl enable x-ui >/dev/null 2>&1 || true
        fi
    fi
    if [ "$native_xui_was_active" = 1 ]; then
        printf 'Docker migration failed; restarting the previously active native x-ui service.\n' >&2
        if [ "$ID" = alpine ]; then
            timeout 120s rc-service x-ui start >/dev/null 2>&1 || true
        else
            systemctl start x-ui >/dev/null 2>&1 || true
        fi
    fi
}
cleanup() {
    if [ "$deployment_complete" != 1 ] && [ -n "${install_pid:-}" ] && kill -0 "$install_pid" 2>/dev/null; then
        kill -TERM "$install_pid" 2>/dev/null || true
        wait "$install_pid" 2>/dev/null || true
    fi
    if [ "$deployment_complete" != 1 ] && docker container inspect huzf_app >/dev/null 2>&1; then
        printf 'Removing incomplete Docker panel container before native rollback.\n' >&2
        docker rm -f huzf_app >/dev/null 2>&1 || true
    fi
    if [ "$deployment_complete" != 1 ]; then
        for command_pair in '/usr/bin/huzf|/opt/huzf/backup/usr-bin-huzf' '/usr/local/bin/huzf|/opt/huzf/backup/usr-local-bin-huzf'; do
            old_ifs=$IFS
            IFS='|'
            set -- $command_pair
            IFS=$old_ifs
            command_path=$1
            backup_path=$2
            if [ -e "$backup_path" ] || [ -L "$backup_path" ]; then
                cp -a "$backup_path" "$command_path.rollback" 2>/dev/null && mv -f "$command_path.rollback" "$command_path" || true
            elif [ -L "$command_path" ] && [ "$(readlink "$command_path" 2>/dev/null || true)" = /opt/huzf/huzf-docker-wrapper ]; then
                rm -f "$command_path"
            fi
        done
    fi
    rollback_native_services
    if [ "$(cat "$LOCK_DIR/owner" 2>/dev/null || true)" = "$LOCK_TOKEN" ]; then
        rm -f "$LOCK_DIR/owner" "$LOCK_DIR/pid"
        rmdir "$LOCK_DIR" 2>/dev/null || true
    fi
    rm -f "$0"
}
trap cleanup EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM

case "${ID:-}" in
    alpine)
        apk update
        apk add --no-cache docker curl ca-certificates tzdata openssl coreutils iproute2
        rc-update add docker default >/dev/null 2>&1 || true
        rc-service docker start || true
        ;;
    debian)
        apt-get update
        DEBIAN_FRONTEND=noninteractive apt-get install -y docker.io curl ca-certificates tzdata openssl coreutils iproute2
        systemctl enable --now docker
        ;;
    *)
        fail "Unsupported OS: ${PRETTY_NAME:-${ID:-unknown}}. Supported: Alpine Linux and Debian 13."
        ;;
esac

attempt=0
until docker info >/dev/null 2>&1; do
    attempt=$((attempt + 1))
    [ "$attempt" -lt 60 ] || fail 'Docker daemon did not become ready within 60 seconds.'
    sleep 1
done

for name in huzf_app huzf; do
    if docker container inspect "$name" >/dev/null 2>&1; then
        fail "Container '$name' already exists. Inspect it before retrying; this script will not remove existing containers."
    fi
done

# Prefer inherited service/install environment, then inspect native environment
# files as data (never source or execute them).
native_db_folder=${HUZF_DB_FOLDER:-${XUI_DB_FOLDER:-}}
for env_file in /etc/default/huzf /etc/conf.d/huzf /etc/sysconfig/huzf; do
    if [ -z "$native_db_folder" ] && [ -r "$env_file" ]; then
        native_db_folder=$(awk -F= '/^[[:space:]]*(export[[:space:]]+)?(HUZF_DB_FOLDER|XUI_DB_FOLDER)=/ {sub(/^[^=]*=/, ""); print; exit}' "$env_file" | tr -d "\"'" | sed 's/^[[:space:]]*//; s/[[:space:]]*$//')
        native_db_folder=${native_db_folder:-}
    fi
done
if [ -n "$native_db_folder" ]; then
    case "$native_db_folder" in
        /*) ;;
        *) native_db_folder="/usr/local/huzf/$native_db_folder" ;;
    esac
fi

mkdir -p "$INSTALL_DIR" "$DB_DIR" "$CERT_DIR" "$LOG_DIR"
chmod 700 "$CERT_DIR" "$DB_DIR" "$LOG_DIR"
for service_name in huzf x-ui; do
    if [ -f "/etc/default/$service_name" ] && [ ! -e "$INSTALL_DIR/${service_name}.default.bak" ]; then
        cp -p "/etc/default/$service_name" "$INSTALL_DIR/${service_name}.default.bak" || fail "Could not back up /etc/default/$service_name."
    fi
    if [ -f "/etc/systemd/system/$service_name.service" ] && [ ! -e "$INSTALL_DIR/${service_name}.service.bak" ]; then
        cp -p "/etc/systemd/system/$service_name.service" "$INSTALL_DIR/${service_name}.service.bak" || fail "Could not back up $service_name.service."
    fi
done
previous_fresh_database=$(cat "$INSTALL_DIR/fresh-database" 2>/dev/null || true)
if [ "$previous_fresh_database" = 1 ]; then
    # Resume a first install interrupted before secure credentials were applied.
    fresh_database=1
else
    fresh_database=1
    for db_candidate in "$DB_DIR/huzf.db" "$DB_DIR/x-ui.db" /etc/x-ui/huzf.db /etc/x-ui/x-ui.db; do
        if [ -s "$db_candidate" ]; then fresh_database=0; break; fi
    done
    if [ "$fresh_database" = 1 ] && [ -n "$native_db_folder" ]; then
        for db_candidate in "$native_db_folder/huzf.db" "$native_db_folder/x-ui.db"; do
            if [ -s "$db_candidate" ]; then fresh_database=0; break; fi
        done
    fi
fi
printf '%s\n' "$HUZF_ENABLE_TUN" > "$INSTALL_DIR/tun-enabled"
printf '%s\n' "$HUZF_ENABLE_FAIL2BAN" > "$INSTALL_DIR/fail2ban-enabled"
printf '%s\n' "$fresh_database" > "$INSTALL_DIR/fresh-database"
if [ ! -s "$INSTALL_DIR/panel-port" ]; then printf '2053\n' > "$INSTALL_DIR/panel-port"; fi
if [ ! -s "$INSTALL_DIR/panel-base-path" ]; then printf '/\n' > "$INSTALL_DIR/panel-base-path"; fi

printf 'Pulling panel image (includes Xray): %s\n' "$IMAGE"
docker pull "$IMAGE"

# Store the panel image reference. Xray stays inside the pulled GHCR image.
printf '%s\n' "$IMAGE" > "$INSTALL_DIR/image"
if ! docker volume inspect huzf_geo >/dev/null 2>&1; then
    docker volume create huzf_geo >/dev/null
fi
# Seed an empty Geo volume from the image, without copying the Xray executable.
if ! docker run --rm -v huzf_geo:/target --entrypoint /bin/sh "$IMAGE" -c 'test -s /app/bin/geoip.dat && test -s /app/bin/geosite.dat && for f in /app/bin/*.dat; do [ -f "$f" ] || continue; dst="/target/${f##*/}"; [ -e "$dst" ] || cp -p "$f" "$dst"; done'; then
    fail 'Could not initialize persistent Geo data from the GHCR panel image.'
fi
cat > "$INSTALL_DIR/run-container.sh" <<'START_EOF'
#!/bin/sh
set -eu
IMAGE=$(cat /opt/huzf/image)
HUZF_ENABLE_TUN=$(cat /opt/huzf/tun-enabled 2>/dev/null || printf '0')
HUZF_ENABLE_FAIL2BAN=$(cat /opt/huzf/fail2ban-enabled 2>/dev/null || printf 'false')
DOCKER_CAP_ARGS=''
if [ "${HUZF_ENABLE_TUN:-0}" = 1 ] || [ "$HUZF_ENABLE_FAIL2BAN" = true ]; then
    DOCKER_CAP_ARGS='--cap-add=NET_ADMIN'
fi
if [ "${HUZF_ENABLE_TUN:-0}" = 1 ]; then
    [ -c /dev/net/tun ] || { echo 'HUZF_ENABLE_TUN=1 but /dev/net/tun is missing on the host.' >&2; exit 1; }
    DOCKER_CAP_ARGS="$DOCKER_CAP_ARGS --device=/dev/net/tun"
fi
current_settings=$(docker run --rm \
    -e TZ=Asia/Shanghai \
    -v /etc/huzf:/etc/huzf \
    -v /root/cert/huzf:/root/cert/huzf \
    -v /var/log/huzf:/var/log/huzf \
    -v huzf_geo:/app/bin \
    --entrypoint /app/huzf "$IMAGE" setting -show true) || { echo 'Could not read panel settings before container start.' >&2; exit 1; }
current_port=$(printf '%s\n' "$current_settings" | awk -F': ' '/^port:/ {print $2; exit}')
current_base_path=$(printf '%s\n' "$current_settings" | awk -F': ' '/^webBasePath:/ {print $2; exit}')
current_listen_ip=$(printf '%s\n' "$current_settings" | awk -F': ' '/^listenIP:/ {print $2; exit}')
[ -n "$current_port" ] || { echo 'Panel database has no valid port.' >&2; exit 1; }
[ -n "$current_base_path" ] || current_base_path=/
printf '%s\n' "$current_port" > /opt/huzf/panel-port
printf '%s\n' "$current_base_path" > /opt/huzf/panel-base-path
printf '%s\n' "$current_listen_ip" > /opt/huzf/panel-listen-ip
wait_for_panel() {
    port=$(cat /opt/huzf/panel-port)
    panel_base_path=$(cat /opt/huzf/panel-base-path 2>/dev/null || printf '/')
    case "$panel_base_path" in
        ''|/) health_path=/ ;;
        /*) health_path=$panel_base_path ;;
        *) health_path="/$panel_base_path" ;;
    esac
    listen_ip=$(cat /opt/huzf/panel-listen-ip 2>/dev/null || true)
    case "$listen_ip" in
        ''|0.0.0.0|::) health_host=127.0.0.1 ;;
        *:*) health_host="[$listen_ip]" ;;
        *) health_host=$listen_ip ;;
    esac
    attempt=0
    while [ "$attempt" -lt 60 ]; do
        running=$(docker inspect -f '{{.State.Running}}' huzf_app 2>/dev/null || true)
        [ "$running" = true ] || return 1
        code=$(curl -k -sS -o /dev/null -w '%{http_code}' --max-time 3 "https://${health_host}:${port}${health_path}" 2>/dev/null || true)
        case "$code" in [2-4][0-9][0-9]) return 0 ;; esac
        code=$(curl -sS -o /dev/null -w '%{http_code}' --max-time 3 "http://${health_host}:${port}${health_path}" 2>/dev/null || true)
        case "$code" in [2-4][0-9][0-9]) return 0 ;; esac
        sleep 1
        attempt=$((attempt + 1))
    done
    docker logs --tail 80 huzf_app >&2 || true
    return 1
}
if docker container inspect huzf_app >/dev/null 2>&1; then
    if [ "$(docker inspect -f '{{.Config.Image}}' huzf_app)" = "$IMAGE" ]; then
        docker start huzf_app >/dev/null
        wait_for_panel || { echo 'Existing panel container failed health check.' >&2; exit 1; }
        exit 0
    fi
    echo "Container image differs from /opt/huzf/image; refusing implicit replacement." >&2
    exit 1
fi
docker run -d \
    --name huzf_app \
    --label com.mr-huzhifei.huzf=panel \
    --network host \
    --restart unless-stopped \
    -e TZ=Asia/Shanghai \
    -e XRAY_VMESS_AEAD_FORCED=false \
    -e HUZF_ENABLE_FAIL2BAN="$HUZF_ENABLE_FAIL2BAN" \
    $DOCKER_CAP_ARGS \
    -v /etc/huzf:/etc/huzf \
    -v /root/cert/huzf:/root/cert/huzf \
    -v /var/log/huzf:/var/log/huzf \
    -v huzf_geo:/app/bin \
    "$IMAGE" >/dev/null || return 1
wait_for_panel || {
    echo 'New panel container failed health check; removing the failed container.' >&2
    docker rm -f huzf_app >/dev/null 2>&1 || true
    return 1
}
START_EOF
chmod 700 "$INSTALL_DIR/run-container.sh"

# Stop native services only after Docker and the panel image are ready. The
# background runner survives SSH sessions that depend on the old Xray process.
# Existing service definitions are left in place but disabled for rollback.
stop_native_service() {
    service_name=$1
    if [ "$ID" = alpine ]; then
        if [ ! -x "/etc/init.d/$service_name" ]; then
            return 0
        fi
        if rc-update show default 2>/dev/null | awk -v name="$service_name" '$1 == name { found=1 } END { exit !found }'; then
            case "$service_name" in huzf) native_huzf_was_enabled=1 ;; x-ui) native_xui_was_enabled=1 ;; esac
        fi
        cp -p "/etc/init.d/$service_name" "/opt/huzf/${service_name}.openrc.bak" 2>/dev/null || true
        service_state=$(timeout 10s rc-service "$service_name" status 2>&1 || true)
        case "$service_state" in
            *'status: started'*)
                case "$service_name" in huzf) native_huzf_was_active=1 ;; x-ui) native_xui_was_active=1 ;; esac
                printf 'Stopping existing native %s service (timeout 120s)...\n' "$service_name"
                timeout 120s rc-service "$service_name" stop || fail "Timed out stopping native $service_name service."
                ;;
            *) printf 'Native %s service is not active.\n' "$service_name" ;;
        esac
        rc-update del "$service_name" default >/dev/null 2>&1 || true
    else
        enabled_state=$(timeout 10s systemctl is-enabled "$service_name" 2>&1 || true)
        if [ "$enabled_state" = enabled ] || [ "$enabled_state" = enabled-runtime ]; then
            case "$service_name" in huzf) native_huzf_was_enabled=1 ;; x-ui) native_xui_was_enabled=1 ;; esac
        fi
        service_state=$(timeout 10s systemctl is-active "$service_name" 2>&1 || true)
        case "$service_state" in
            active|activating|deactivating)
                case "$service_name" in huzf) native_huzf_was_active=1 ;; x-ui) native_xui_was_active=1 ;; esac
                printf 'Stopping existing native %s service (timeout 120s)...\n' "$service_name"
                systemctl --no-block stop "$service_name" || fail "Could not request native $service_name service stop."
                elapsed=0
                while [ "$elapsed" -lt 120 ]; do
                    service_state=$(timeout 10s systemctl is-active "$service_name" 2>&1 || true)
                    case "$service_state" in
                        inactive|failed|unknown) break ;;
                    esac
                    sleep 1
                    elapsed=$((elapsed + 1))
                done
                case "$service_state" in
                    inactive|failed|unknown) ;;
                    *) fail "Timed out stopping native $service_name service (state: $service_state)." ;;
                esac
                ;;
            *) printf 'Native %s service is not active.\n' "$service_name" ;;
        esac
        systemctl disable "$service_name" >/dev/null 2>&1 || true
    fi
}

stop_native_service huzf
if [ -x /usr/local/x-ui/x-ui ] || [ -x /usr/local/huzf/x-ui ] || [ -x /usr/local/x-ui/x-ui.sh ] || [ -x /usr/local/huzf/x-ui.sh ]; then
    has_legacy_xui=1
    stop_native_service x-ui
else
    printf 'No legacy x-ui binary found; leave any unrelated x-ui service untouched.\n'
fi

# Copy a stopped native installation's DB only after its service is shut down.
# Copy, rather than move: the old DB stays intact for rollback.
copy_legacy_db() {
    legacy_db=$1
    [ -s "$legacy_db" ] || return 1
    [ "$legacy_db" != "$DB_DIR/huzf.db" ] || return 1
    [ "$legacy_db" != "$DB_DIR/x-ui.db" ] || return 1
    base=$(basename "$legacy_db")
    cp -p "$legacy_db" "$DB_DIR/$base" || fail "Could not copy legacy database $legacy_db"
    for suffix in -wal -shm; do
        if [ -f "$legacy_db$suffix" ]; then
            cp -p "$legacy_db$suffix" "$DB_DIR/$base$suffix" || fail "Could not copy SQLite sidecar $legacy_db$suffix"
        fi
    done
    printf 'Copied legacy database and any SQLite sidecars: %s\n' "$legacy_db"
    return 0
}
if [ ! -s "$DB_DIR/huzf.db" ]; then
    copied_legacy_db=0
    if [ -n "$native_db_folder" ]; then
        copy_legacy_db "$native_db_folder/huzf.db" && copied_legacy_db=1 || true
        if [ "$copied_legacy_db" = 0 ]; then
            copy_legacy_db "$native_db_folder/x-ui.db" && copied_legacy_db=1 || true
        fi
    fi
    if [ "$copied_legacy_db" = 0 ]; then
        copy_legacy_db /etc/x-ui/huzf.db && copied_legacy_db=1 || true
    fi
    if [ "$copied_legacy_db" = 0 ]; then
        copy_legacy_db /etc/x-ui/x-ui.db && copied_legacy_db=1 || true
    fi
    if [ "$copied_legacy_db" = 0 ]; then
        copy_legacy_db "$DB_DIR/x-ui.db" && copied_legacy_db=1 || true
    fi
fi

# Invoke the image's own CLI in a one-shot container to initialize/preserve the
# bind-mounted DB, secure fresh default credentials, and register the cert paths.
docker_cli() {
    docker run --rm \
        -e TZ=Asia/Shanghai \
        -e XRAY_VMESS_AEAD_FORCED=false \
        -v "$DB_DIR:/etc/huzf" \
        -v "$CERT_ROOT/huzf:/root/cert/huzf" \
        -v "$LOG_DIR:/var/log/huzf" \
        -v huzf_geo:/app/bin \
        --entrypoint /app/huzf "$IMAGE" "$@"
}

if [ "$(cat "$INSTALL_DIR/fresh-database")" = 1 ]; then
    username=$(openssl rand -hex 8)
    password=$(openssl rand -hex 16)
    web_base_path=$(openssl rand -hex 16)
    attempt=0
    while :; do
        port=$(( ( $(od -An -N2 -tu2 /dev/urandom | tr -d ' ') % 60977 ) + 1024 ))
        if [ "$port" -ne 2096 ] && ! ss -H -ltn "sport = :$port" 2>/dev/null | grep -q .; then
            break
        fi
        attempt=$((attempt + 1))
        [ "$attempt" -lt 64 ] || fail 'Could not find an unused panel port after 64 attempts.'
    done
    if ss -H -ltn 'sport = :2096' 2>/dev/null | grep -q .; then
        fail 'Subscription TCP port 2096 is already in use; free it before deploying.'
    fi
    credential_result=$(docker_cli setting -username "$username" -password "$password" -port "$port" -webBasePath "$web_base_path" 2>&1) || {
        printf '%s\n' "$credential_result" >&2
        fail 'Failed to initialize secure first-login credentials.'
    }
    case "$credential_result" in
        *'Username and password updated successfully'*) ;;
        *) printf '%s\n' "$credential_result" >&2; fail 'The panel image did not confirm the fresh credential update.' ;;
    esac
    verified_settings=$(docker_cli setting -show true) || fail 'Could not verify the fresh panel settings.'
    verified_default=$(printf '%s\n' "$verified_settings" | awk -F': ' '/hasDefaultCredential:/ {print $2; exit}')
    verified_port=$(printf '%s\n' "$verified_settings" | awk -F': ' '/^port:/ {print $2; exit}')
    verified_path=$(printf '%s\n' "$verified_settings" | awk -F': ' '/^webBasePath:/ {print $2; exit}')
    [ "$verified_default" != true ] || fail 'The image still reports default credentials after setup; refusing to start the panel.'
    [ "$verified_port" = "$port" ] || fail 'The panel image did not apply the generated port.'
    case "$verified_path" in
        "/$web_base_path"|"/$web_base_path/") ;;
        *) fail 'The panel image did not apply the generated web base path.' ;;
    esac
    printf '0\n' > "$INSTALL_DIR/fresh-database"
    printf 'Generated first-login username: %s\n' "$username"
    printf 'Generated first-login password: %s\n' "$password"
fi
settings=$(docker_cli setting -show true) || fail 'Could not initialize/read the panel database using the GHCR image.'
port=$(printf '%s\n' "$settings" | awk -F': ' '/^port:/ {print $2; exit}')
web_base_path=$(printf '%s\n' "$settings" | awk -F': ' '/^webBasePath:/ {print $2; exit}')
listen_ip=$(docker_cli setting -getListen true | awk -F': ' '/^listenIP:/ {print $2; exit}')
case "$listen_ip" in
    ''|0.0.0.0|::) health_host=127.0.0.1 ;;
    *:*) health_host="[$listen_ip]" ;;
    *) health_host=$listen_ip ;;
esac
case "$port" in
    ''|*[!0-9]*) fail "Invalid panel port reported by the database: $port" ;;
esac
case "$web_base_path" in
    /*) ;;
    *) fail "Invalid panel base path reported by the database: $web_base_path" ;;
esac
# The outer runner is a separate process from run-container.sh, so derive its
# health path here instead of relying on that child's shell variable.
case "$web_base_path" in
    ''|/) health_path=/ ;;
    /*) health_path=$web_base_path ;;
    *) health_path="/$web_base_path" ;;
esac
[ "$port" -ge 1 ] && [ "$port" -le 65535 ] || fail "Panel port is outside 1-65535: $port"
if ss -H -ltn "sport = :$port" 2>/dev/null | grep -q .; then
    fail "Panel port $port is already occupied on the host. Free it or change the existing database port before deploying."
fi
if ss -H -ltn 'sport = :2096' 2>/dev/null | grep -q .; then
    fail 'Subscription port 2096 is already occupied on the host. Free it before deploying.'
fi
[ -n "$web_base_path" ] || web_base_path=/
printf '%s\n' "$port" > "$INSTALL_DIR/panel-port"
printf '%s\n' "$web_base_path" > "$INSTALL_DIR/panel-base-path"
printf '%s\n' "$listen_ip" > "$INSTALL_DIR/panel-listen-ip"
if [ "$(cat "$INSTALL_DIR/fresh-database")" != 1 ]; then
    printf 'Existing database found; preserving its credentials, port, and base path.\n'
fi

docker_cli cert -webCert /root/cert/huzf/fullchain.pem -webCertKey /root/cert/huzf/privkey.pem || fail 'Failed to configure the self-signed certificate in the panel database.'
saved_cert_settings=$(docker_cli setting -getCert true) || fail 'Could not verify certificate settings in the panel database.'
saved_cert=$(printf '%s\n' "$saved_cert_settings" | awk -F': ' '/^cert:/ {print $2; exit}')
saved_key=$(printf '%s\n' "$saved_cert_settings" | awk -F': ' '/^key:/ {print $2; exit}')
[ "$saved_cert" = /root/cert/huzf/fullchain.pem ] || fail "Panel did not save expected certificate path: $saved_cert"
[ "$saved_key" = /root/cert/huzf/privkey.pem ] || fail "Panel did not save expected private key path: $saved_key"

"$INSTALL_DIR/run-container.sh" >/dev/null || fail 'Failed to start the panel container.'

attempt=0
until [ "$(docker inspect -f '{{.State.Running}}' huzf_app 2>/dev/null || true)" = true ]; do
    attempt=$((attempt + 1))
    [ "$attempt" -lt 60 ] || {
        docker logs --tail 80 huzf_app >&2 || true
        fail 'Panel container exited or failed to start; see the container logs above.'
    }
    sleep 1
done
attempt=0
while :; do
    response_code=$(curl -k -sS -o /dev/null -w '%{http_code}' --max-time 3 "https://${health_host}:${port}${health_path}" 2>/dev/null || true)
    case "$response_code" in
        [2-4][0-9][0-9]) break ;;
    esac
    response_code=$(curl -sS -o /dev/null -w '%{http_code}' --max-time 3 "http://${health_host}:${port}${health_path}" 2>/dev/null || true)
    case "$response_code" in
        [2-4][0-9][0-9]) break ;;
    esac
    attempt=$((attempt + 1))
    [ "$attempt" -lt 60 ] || {
        docker logs --tail 80 huzf_app >&2 || true
        fail 'Panel container is running but the configured panel port is not responding.'
    }
    sleep 1
done

# Preserve prior host management commands for rollback, then install one
# managed wrapper shared by /usr/bin and /usr/local/bin.
mkdir -p "$INSTALL_DIR/backup"
for command_path in /usr/bin/huzf /usr/local/bin/huzf; do
    if [ -e "$command_path" ] || [ -L "$command_path" ]; then
        case "$command_path" in
            /usr/bin/*) backup_path="$INSTALL_DIR/backup/usr-bin-huzf" ;;
            /usr/local/bin/*) backup_path="$INSTALL_DIR/backup/usr-local-bin-huzf" ;;
        esac
        if [ ! -e "$backup_path" ] && [ ! -L "$backup_path" ]; then
            cp -a "$command_path" "$backup_path" || fail "Could not back up $command_path"
        fi
    fi
done

# Host `huzf` commands proxy to the panel CLI or container lifecycle. The Xray
# executable is part of the GHCR image and is never copied to the host.
cat > "$INSTALL_DIR/huzf-docker-wrapper" <<'WRAPPER_EOF'
#!/bin/sh
set -eu
IMAGE_FILE='/opt/huzf/image'
RUNNER='/opt/huzf/run-container.sh'
[ -s "$IMAGE_FILE" ] || { echo 'Missing /opt/huzf/image' >&2; exit 1; }
IMAGE=$(cat "$IMAGE_FILE")
if [ "$#" -eq 0 ]; then
    while :; do
        printf '\n===== huzf Docker 管理 =====\n'
        printf '1) Start    2) Stop    3) Restart    4) Restart Xray\n'
        printf '5) Status   6) Logs    7) Update     8) Settings\n'
        printf '0) Exit\n'
        printf 'Select: '
        IFS= read -r choice || exit 0
        case "$choice" in
            1) "$0" start ;;
            2) "$0" stop ;;
            3) "$0" restart ;;
            4) "$0" restart-xray ;;
            5) "$0" status ;;
            6) "$0" log ;;
            7) "$0" update ;;
            8) "$0" settings ;;
            0) exit 0 ;;
            *) printf 'Invalid choice.\n' >&2 ;;
        esac
    done
fi
case "$1" in
    start)
        "$RUNNER" >/dev/null
        ;;
    stop)
        docker stop -t 120 huzf_app >/dev/null
        ;;
    restart)
        docker restart -t 120 huzf_app >/dev/null
        ;;
    restart-xray)
        docker kill --signal USR1 huzf_app >/dev/null
        ;;
    status)
        docker inspect -f 'Container={{.Name}} State={{.State.Status}} Image={{.Config.Image}}' huzf_app
        ;;
    log|logs)
        exec docker logs -f huzf_app
        ;;
    settings)
        set -- setting -show true
        exec docker run --rm \
            -e TZ=Asia/Shanghai \
            -v /etc/huzf:/etc/huzf \
            -v /root/cert/huzf:/root/cert/huzf \
            -v /var/log/huzf:/var/log/huzf \
            -v huzf_geo:/app/bin \
            --entrypoint /app/huzf "$IMAGE" "$@"
        ;;
    update)
        docker pull "$IMAGE"
        old_image=$(docker inspect -f '{{.Image}}' huzf_app)
        old_tag=$(docker inspect -f '{{.Config.Image}}' huzf_app)
        docker stop -t 120 huzf_app >/dev/null
        docker rm huzf_app >/dev/null
        if ! "$RUNNER" >/dev/null; then
            echo 'Update failed; cleaning the failed container and restoring previous panel image.' >&2
            docker rm -f huzf_app >/dev/null 2>&1 || true
            printf '%s\n' "$old_tag" > "$IMAGE_FILE"
            docker image tag "$old_image" "$old_tag"
            "$RUNNER" >/dev/null || echo 'Previous image could not be restarted automatically.' >&2
            exit 1
        fi
        ;;
    enable)
        docker update --restart unless-stopped huzf_app >/dev/null
        ;;
    disable)
        docker update --restart=no huzf_app >/dev/null
        ;;
    uninstall)
        echo 'Use docker stop/rm, then remove /etc/huzf, /root/cert, and /var/log/huzf explicitly. This command preserves data.' >&2
        exit 2
        ;;
    help|-h|--help)
        printf '%s\n' 'huzf start|stop|restart|restart-xray|status|settings|log|update|enable|disable' 'Panel CLI: huzf setting ... | huzf cert ... | huzf migrate' 'Xray is bundled in the GHCR image and runs in the panel container.'
        ;;
    *)
        exec docker run --rm \
            -e TZ=Asia/Shanghai \
            -e XRAY_VMESS_AEAD_FORCED=false \
            -v /etc/huzf:/etc/huzf \
            -v /root/cert/huzf:/root/cert/huzf \
            -v /var/log/huzf:/var/log/huzf \
            -v huzf_geo:/app/bin \
            --entrypoint /app/huzf "$IMAGE" "$@"
        ;;
esac
WRAPPER_EOF
chmod 755 "$INSTALL_DIR/huzf-docker-wrapper"
ln -sfn "$INSTALL_DIR/huzf-docker-wrapper" /usr/local/bin/huzf
ln -sfn "$INSTALL_DIR/huzf-docker-wrapper" /usr/bin/huzf

if [ "$web_base_path" = / ]; then access_path=/; else access_path="/${web_base_path#/}"; fi
host="${HUZF_CERT_HOST:-localhost}"
printf '\nDocker deployment completed.\n'
printf 'Container: huzf_app\nImage: %s\n' "$IMAGE"
printf 'Access URL: https://%s:%s%s\n' "$host" "$port" "$access_path"
printf 'Database: %s/huzf.db\n' "$DB_DIR"
printf 'Xray runtime: bundled in the GHCR panel image; no host binary or separate data volume is used\n'
printf 'Installer log: %s\n' "$INSTALL_LOG"
printf 'Follow logs: docker logs -f huzf_app\n'
printf 'The certificate is self-signed; browsers will show a trust warning.\n'
deployment_complete=1
RUNNER_EOF
chmod 700 "$RUNNER"
INSTALL_LOG='/var/log/huzf-docker-install.log'
(umask 077; : > "$INSTALL_LOG")
chmod 600 "$INSTALL_LOG"
nohup env ID="$ID" PRETTY_NAME="${PRETTY_NAME:-}" HUZF_DOCKER_IMAGE="$HUZF_DOCKER_IMAGE" HUZF_CERT_HOST="$HUZF_CERT_HOST" HUZF_ENABLE_TUN="$HUZF_ENABLE_TUN" HUZF_ENABLE_FAIL2BAN="$HUZF_ENABLE_FAIL2BAN" HUZF_DB_FOLDER="${HUZF_DB_FOLDER:-}" XUI_DB_FOLDER="${XUI_DB_FOLDER:-}" HUZF_DOCKER_LOCK_TOKEN="$LOCK_TOKEN" HUZF_INSTALL_LOCK_TOKEN="$LOCK_TOKEN" sh "$RUNNER" > "$INSTALL_LOG" 2>&1 </dev/null &
install_pid=$!
printf '%s\n' "$install_pid" > "$LOCK_DIR/pid"
LOCK_HANDOFF=1
# Keep the lock owned by the parent during this short handoff window so a
# native installer cannot mistake a not-yet-started child for a stale lock.
sleep 1
if ! kill -0 "$install_pid" 2>/dev/null; then
    printf 'Docker deployment failed to start; recent log output:\n' >&2
    tail -n 40 "$INSTALL_LOG" >&2 || true
    rm -f "$LOCK_DIR/owner" "$RUNNER"
    rmdir "$LOCK_DIR" 2>/dev/null || true
    LOCK_HANDOFF=0
    exit 1
fi
LOCK_HANDOFF=1
printf '\nDocker deployment continues in the background (PID %s).\n' "$install_pid"
printf 'The panel and Xray runtime come from the GHCR image; Xray is not stored on the host filesystem.\n'
printf 'Fail2ban inside the image: %s\n' "$HUZF_ENABLE_FAIL2BAN"
printf 'TUN capability enabled: %s\n' "$HUZF_ENABLE_TUN"
printf 'Follow progress after reconnecting: tail -f /var/log/huzf-docker-install.log\n'
