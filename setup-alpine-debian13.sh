#!/bin/sh
# Bootstrap a fresh Alpine Linux or Debian 13 host for huzf.
# Usage: sh setup-alpine-debian13.sh [public-ip-or-domain] [panel-port]
set -eu
umask 077

INSTALL_URL="https://raw.githubusercontent.com/Mr-huzhifei/vpn/main/install.sh"
CERT_DAYS=36500 # A long finite lifetime; certificate validity is never infinite.
START_MARKER="# >>> huzf ash prompt >>>"
END_MARKER="# <<< huzf ash prompt <<<"

log() { printf '[huzf-bootstrap] %s\n' "$*"; }
die() { printf '[huzf-bootstrap] ERROR: %s\n' "$*" >&2; exit 1; }

[ "$(id -u)" -eq 0 ] || die "Run this script as root."
[ "$#" -le 2 ] || die "Usage: sh $0 [public-ip-or-domain] [panel-port]"
PANEL_PORT=${2:-${HUZF_PANEL_PORT:-}}
if [ -n "$PANEL_PORT" ]; then
    case "$PANEL_PORT" in
        *[!0-9]*) die "Panel port must be a number from 1024 through 65535." ;;
    esac
    while [ "${PANEL_PORT#0}" != "$PANEL_PORT" ]; do PANEL_PORT=${PANEL_PORT#0}; done
    [ -n "$PANEL_PORT" ] || PANEL_PORT=0
    [ "${#PANEL_PORT}" -le 5 ] && [ "$PANEL_PORT" -ge 1024 ] && [ "$PANEL_PORT" -le 65535 ] 2>/dev/null \
        || die "Panel port must be a number from 1024 through 65535."
fi
[ -r /etc/os-release ] || die "Cannot identify the operating system (/etc/os-release is missing)."
# shellcheck disable=SC1091
. /etc/os-release
case "${ID:-}" in
    alpine)
        PKG_MANAGER=apk
        ;;
    debian)
        [ "${VERSION_ID%%.*}" = "13" ] || die "This script supports Debian 13; detected Debian ${VERSION_ID:-unknown}."
        PKG_MANAGER=apt
        ;;
    *)
        die "Supported systems are Alpine Linux and Debian 13; detected ${PRETTY_NAME:-${ID:-unknown}}."
        ;;
esac

# Do not feed installation answers into an existing installation's different prompt flow.
[ ! -x /usr/local/huzf/huzf ] || die "A huzf installation already exists at /usr/local/huzf; refusing to overwrite it."

case "$PKG_MANAGER" in
    apk)
        apk add --no-cache bash busybox ca-certificates curl openssl tzdata iproute2 coreutils jq
        ;;
    apt)
        export DEBIAN_FRONTEND=noninteractive
        apt-get update
        apt-get install -y --no-install-recommends bash busybox ca-certificates curl openssl tzdata iproute2 coreutils jq
        ;;
esac

if ! command -v ash >/dev/null 2>&1; then
    command -v busybox >/dev/null 2>&1 && busybox ash -c ':' >/dev/null 2>&1 || die "BusyBox ash is not available."
fi
command -v bash >/dev/null 2>&1 || die "bash installation failed."
[ -x "$(command -v curl)" ] || die "curl installation failed."
[ -x "$(command -v openssl)" ] || die "OpenSSL installation failed."

# Set the system timezone without opening an interactive tzdata dialog.
[ -f /usr/share/zoneinfo/Asia/Shanghai ] || die "tzdata did not install Asia/Shanghai."
ln -snf /usr/share/zoneinfo/Asia/Shanghai /etc/localtime
printf '%s\n' 'Asia/Shanghai' > /etc/timezone
export TZ=Asia/Shanghai
log "Timezone set to Asia/Shanghai."

# Preserve existing startup files and atomically replace only this script's
# single, well-formed managed block. Refuse symlinks or malformed markers.
write_managed_block() {
    target=$1
    content_file=$2
    [ ! -L "$target" ] || die "Refusing to replace symlinked startup file: $target"
    if [ -f "$target" ] && ! awk -v start="$START_MARKER" -v end="$END_MARKER" '
        $0 == start { starts++; if (inside) bad=1; inside=1; next }
        $0 == end { ends++; if (!inside) bad=1; inside=0; next }
        END { if (inside || starts != ends || starts > 1) bad=1; exit bad }
    ' "$target"; then
        die "Managed markers are unbalanced or duplicated in $target; refusing to rewrite it."
    fi
    temp_file=$(mktemp "${target}.huzf.XXXXXX") || die "Cannot create temporary file beside $target"
    if [ -f "$target" ]; then
        awk -v start="$START_MARKER" -v end="$END_MARKER" '
            $0 == start { skip=1; next }
            $0 == end { skip=0; next }
            !skip { print }
        ' "$target" > "$temp_file" || die "Cannot read $target"
    fi
    {
        [ ! -s "$temp_file" ] || { cat "$temp_file"; printf '\n'; }
        cat "$content_file"
    } > "${temp_file}.new" || die "Cannot prepare updated startup file $target"
    chmod 600 "${temp_file}.new"
    mv -f "${temp_file}.new" "$target"
    rm -f "$temp_file" "$content_file"
}

ashrc_content=$(mktemp)
cat > "$ashrc_content" <<'EOF'
# >>> huzf ash prompt >>>
if [ -n "${BASH_VERSION:-}" ]; then
    PS1="\[\e[1;36m\]\t\[\e[0m\] \[\e[1;35m\]\u\[\e[1;34m\]@hzf\[\e[0m\]:\[\e[1;37m\]\w\[\e[0m\]\$ "
else
    PS1="\e[1;36m\t\e[0m \e[1;35m\u\e[1;34m@hzf\e[0m:\e[1;37m\w\e[0m\$ "
fi
# <<< huzf ash prompt <<<
EOF

bashrc_content=$(mktemp)
cat > "$bashrc_content" <<'EOF'
# >>> huzf ash prompt >>>
[ -r /root/.ashrc ] && . /root/.ashrc
# <<< huzf ash prompt <<<
EOF
profile_content=$(mktemp)
cat > "$profile_content" <<'EOF'
# >>> huzf ash prompt >>>
export ENV="/root/.ashrc"
[ -r /root/.ashrc ] && . /root/.ashrc
# <<< huzf ash prompt <<<
EOF
write_managed_block /root/.ashrc "$ashrc_content"
write_managed_block /root/.bashrc "$bashrc_content"
write_managed_block /root/.profile "$profile_content"
log "Shanghai timezone and the requested @hzf prompt were configured in /root/.ashrc and /root/.profile."

PANEL_HOST=${1:-${HUZF_PANEL_HOST:-}}
if [ -z "$PANEL_HOST" ]; then
    PANEL_HOST=$(curl -4 -fsS --connect-timeout 5 --max-time 10 https://api.ipify.org 2>/dev/null || true)
fi
[ -n "$PANEL_HOST" ] || die "Could not detect a public IPv4 address. Re-run with the panel IP/domain: sh $0 panel.example.com"

# Accept a public IPv4 address or DNS hostname; reject shell/config metacharacters.
case "$PANEL_HOST" in
    *[!A-Za-z0-9.-]*) die "Use a DNS hostname or IPv4 address (IPv6 is not supported by this bootstrap)." ;;
    .*|*.|*..*) die "Invalid DNS hostname: $PANEL_HOST" ;;
esac
case "$PANEL_HOST" in
    *.*) ;;
    *) die "The panel host must be a DNS hostname or IPv4 address." ;;
esac
case "$PANEL_HOST" in
    *[!0-9.]* )
        # Validate each DNS label, its length, and hyphen placement.
        old_ifs=$IFS
        IFS=.
        set -- $PANEL_HOST
        IFS=$old_ifs
        label_count=0
        for label do
            label_count=$((label_count + 1))
            [ -n "$label" ] && [ "${#label}" -le 63 ] || die "Invalid DNS hostname: $PANEL_HOST"
            case "$label" in -*|*-) die "Invalid DNS hostname: $PANEL_HOST" ;; esac
        done
        [ "$label_count" -ge 2 ] || die "Invalid DNS hostname: $PANEL_HOST"
        [ "${#PANEL_HOST}" -le 253 ] || die "Invalid DNS hostname: $PANEL_HOST"
        ;;
    *)
        # Validate each IPv4 octet and its range.
        old_ifs=$IFS
        IFS=.
        set -- $PANEL_HOST
        IFS=$old_ifs
        [ "$#" -eq 4 ] || die "Invalid IPv4 address: $PANEL_HOST"
        for octet do
            case "$octet" in ''|*[!0-9]*) die "Invalid IPv4 address: $PANEL_HOST" ;; esac
            [ "${#octet}" -le 3 ] && [ "$octet" -le 255 ] 2>/dev/null || die "Invalid IPv4 address: $PANEL_HOST"
        done
        ;;
esac

CERT_DIR="/root/cert/$PANEL_HOST"
CERT_FILE="$CERT_DIR/fullchain.pem"
KEY_FILE="$CERT_DIR/privkey.pem"
mkdir -p "$CERT_DIR"
chmod 700 "$CERT_DIR"
if [ -e "$CERT_FILE" ] || [ -e "$KEY_FILE" ]; then
    die "Certificate files already exist in $CERT_DIR; refusing to overwrite them. Remove them explicitly and re-run if replacement is intended."
fi

# Generate a self-signed certificate with a SAN matching the supplied host.
case "$PANEL_HOST" in
    *[!0-9.]*) SAN="DNS:$PANEL_HOST" ;;
    *) SAN="IP:$PANEL_HOST" ;;
esac
log "Creating a self-signed certificate for $PANEL_HOST (valid for $CERT_DAYS days, approximately 100 years)."
openssl req -x509 -newkey rsa:3072 -sha256 -nodes \
    -days "$CERT_DAYS" \
    -keyout "$KEY_FILE" \
    -out "$CERT_FILE" \
    -subj "/CN=$PANEL_HOST" \
    -addext "subjectAltName=$SAN"
chmod 600 "$KEY_FILE"
chmod 644 "$CERT_FILE"
openssl x509 -in "$CERT_FILE" -noout -subject -issuer -dates -ext subjectAltName

cat <<EOF

Bootstrap is ready.
  Panel host: $PANEL_HOST
  Certificate: $CERT_FILE
  Private key: $KEY_FILE

The certificate is self-signed and will trigger a browser trust warning until
it is manually trusted on client devices. X.509 has no infinite-validity mode;
this certificate is valid for approximately 100 years.

Starting the native panel installer in noninteractive bootstrap mode.
  - panel host: $PANEL_HOST
  - panel port: ${PANEL_PORT:-random available port}
  - self-signed certificate: $CERT_FILE
EOF

TEMP_INSTALL_DIR=$(mktemp -d /tmp/huzf-bootstrap.XXXXXX)
trap 'rm -rf "$TEMP_INSTALL_DIR"' EXIT HUP INT TERM
INSTALL_SCRIPT="$TEMP_INSTALL_DIR/install.sh"

# Download only the validated native installer. Noninteractive mode is handled
# by install.sh itself; no Docker, Expect, or external prompt driver is used.
curl -fLsS --connect-timeout 15 --max-time 900 --retry 3 \
    "$INSTALL_URL" -o "$INSTALL_SCRIPT" || die "Could not download the upstream installer."
chmod 700 "$INSTALL_SCRIPT"

export HUZF_INSTALL_NONINTERACTIVE=1
export HUZF_SSL_CERT_FILE="$CERT_FILE"
export HUZF_SSL_KEY_FILE="$KEY_FILE"
export HUZF_SSL_HOST="$PANEL_HOST"
if [ -n "$PANEL_PORT" ]; then
    export HUZF_PANEL_PORT="$PANEL_PORT"
else
    unset HUZF_PANEL_PORT 2>/dev/null || true
fi

log "Starting the native installer with the self-signed certificate preselected."
if ! bash "$INSTALL_SCRIPT"; then
    die "The native installer did not complete successfully. Review the output above."
fi

log "Installation finished. The panel URL, credentials, certificate and prompt configuration are ready."
rm -rf "$TEMP_INSTALL_DIR"
trap - EXIT HUP INT TERM
if [ -r /dev/tty ] && [ -w /dev/tty ]; then
    if command -v ash >/dev/null 2>&1; then
        exec ash -l </dev/tty
    else
        exec busybox ash -l </dev/tty
    fi
fi
log "No interactive TTY; open a new root login shell to use the configured prompt."
exit 0
