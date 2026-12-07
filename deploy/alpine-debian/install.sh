#!/bin/sh
# One-click native install for Alpine Linux and Debian 13.
set -eu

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
    printf 'Reusing existing self-signed certificate: %s\n' "$CERT_FILE"
else
    mkdir -p "$CERT_DIR"
    chmod 700 "$CERT_DIR"
    temp_dir=$(mktemp -d "$CERT_DIR/.huzf-cert.XXXXXX")
    trap 'rm -rf "$temp_dir"' EXIT HUP INT TERM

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
    trap - EXIT HUP INT TERM
    printf 'Created self-signed certificate: %s\n' "$CERT_FILE"
    printf 'Certificate expiry: %s (X.509 cannot encode literal infinity).\n' "$(openssl x509 -in "$CERT_FILE" -noout -enddate | cut -d= -f2)"
    printf 'Certificate SANs: %s\n' "$subject_alt_names"
    if [ -z "${HUZF_CERT_DOMAIN:-}" ] && [ -z "$public_ipv4" ]; then
        printf 'WARNING: Public IPv4 detection failed; provide HUZF_CERT_DOMAIN when rerunning to add a DNS SAN.\n' >&2
    fi
fi

# The installer remains responsible for panel files, service registration, and migration.
# HUZF_INSTALL_NONINTERACTIVE tells it to configure this certificate without ACME prompts.
export HUZF_INSTALL_NONINTERACTIVE=1
export HUZF_SSL_CERT_FILE="$CERT_FILE"
export HUZF_SSL_KEY_FILE="$KEY_FILE"
export HUZF_SSL_HOST="${HUZF_CERT_DOMAIN:-$cert_host}"

# Run the installer detached: replacing a legacy x-ui service can drop the
# current SSH path (for example, when SSH itself travels through its Xray core).
# Keep the process and its logs alive after the terminal disconnects.
RUNNER=$(mktemp /root/huzf-native-install.XXXXXX)
cat > "$RUNNER" <<'RUNNER_EOF'
#!/bin/bash
set -e
LOCK_DIR='/run/lock/huzf-native-installer.lock'
mkdir -p /run/lock
if ! mkdir "$LOCK_DIR" 2>/dev/null; then
    printf 'Another huzf installer is already running (lock: %s).\n' "$LOCK_DIR" >&2
    exit 1
fi
cleanup() {
    rmdir "$LOCK_DIR" 2>/dev/null || true
    rm -f "$0"
}
trap cleanup EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM
bash -c 'bash <(curl -fLsS https://raw.githubusercontent.com/Mr-huzhifei/vpn/main/install.sh)'
RUNNER_EOF
chmod 700 "$RUNNER"
INSTALL_LOG='/var/log/huzf-native-install.log'
nohup bash "$RUNNER" > "$INSTALL_LOG" 2>&1 </dev/null &
install_pid=$!
sleep 1
if ! kill -0 "$install_pid" 2>/dev/null; then
    printf 'Installer failed to start; recent log output:\n' >&2
    tail -n 40 "$INSTALL_LOG" >&2 || true
    exit 1
fi
printf '\nInstaller continues in the background (PID %s).\n' "$install_pid"
printf 'Follow progress after reconnecting: tail -f %s\n' "$INSTALL_LOG"
printf 'The SSH session may disconnect while the legacy panel service is replaced.\n'
