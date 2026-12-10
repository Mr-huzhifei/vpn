#!/bin/sh
# One-command native installer for Alpine, Debian, and Ubuntu.
set -eu
umask 077

fail() {
    printf 'ERROR: %s\n' "$*" >&2
    exit 1
}

[ "$(id -u)" -eq 0 ] || fail 'Run this command as root.'
[ -r /etc/os-release ] || fail '/etc/os-release is required to identify the operating system.'
# shellcheck disable=SC1091
. /etc/os-release

need_packages=false
command -v bash >/dev/null 2>&1 || need_packages=true
command -v curl >/dev/null 2>&1 || need_packages=true
[ -s /etc/ssl/certs/ca-certificates.crt ] || need_packages=true

case "${ID:-}" in
    alpine)
        command -v apk >/dev/null 2>&1 || fail 'apk is required on Alpine Linux.'
        if [ "$need_packages" = true ]; then
            apk add --no-cache bash curl ca-certificates
        fi
        ;;
    debian|ubuntu)
        command -v apt-get >/dev/null 2>&1 || fail 'apt-get is required on Debian/Ubuntu.'
        if [ "$need_packages" = true ]; then
            export DEBIAN_FRONTEND=noninteractive
            apt-get update
            apt-get install -y --no-install-recommends bash curl ca-certificates
        fi
        ;;
    *)
        fail "Supported systems are Alpine Linux, Debian, and Ubuntu (detected: ${PRETTY_NAME:-${ID:-unknown}})."
        ;;
esac

command -v bash >/dev/null 2>&1 || fail 'Bash installation failed.'
command -v curl >/dev/null 2>&1 || fail 'curl installation failed.'
[ -r /dev/tty ] && [ -w /dev/tty ] || fail 'An interactive terminal is required; connect with SSH -t and retry.'

installer=$(mktemp /tmp/huzf-install.XXXXXX) || fail 'Could not create a temporary installer file.'
cleanup() { rm -f "$installer"; }
trap cleanup EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM

curl -fL --connect-timeout 15 --max-time 900 --retry 3 --retry-delay 2 \
    -o "$installer" \
    'https://raw.githubusercontent.com/Mr-huzhifei/vpn/main/install.sh' \
    || fail 'Could not download the huzf installer.'
[ -s "$installer" ] || fail 'Downloaded installer is empty.'
bash -n "$installer" || fail 'Downloaded installer failed Bash syntax validation.'

printf 'Starting native huzf installation on %s. Docker will not be installed.\n' "${PRETTY_NAME:-$ID}"
if bash "$installer" "$@" </dev/tty; then
    exit 0
else
    status=$?
    exit "$status"
fi
