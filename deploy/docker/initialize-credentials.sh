#!/bin/sh
# Initialize a new database or rotate known default credentials before a
# deployment script exposes the panel. Run from the directory with compose.
set -eu

fail() {
    printf 'ERROR: %s\n' "$*" >&2
    exit 1
}

command -v docker >/dev/null 2>&1 || fail 'docker is required.'
docker compose version >/dev/null 2>&1 || fail 'Docker Compose plugin is required.'

settings=$(docker compose run --rm --no-deps --entrypoint /app/huzf huzf setting -show true 2>&1) || {
    printf '%s\n' "$settings" >&2
    fail 'Could not initialize or read the panel database settings.'
}
has_default=$(printf '%s\n' "$settings" | awk -F': ' '/^hasDefaultCredential:/ {print $2; exit}')
case "$has_default" in
    false)
        printf 'Existing non-default panel credentials are preserved.\n'
        ;;
    true)
        # Generate secrets inside the image so minimal hosts do not need OpenSSL.
        values=$(docker compose run --rm --no-deps --entrypoint /bin/sh huzf \
            -c 'openssl rand -hex 8; openssl rand -hex 16; openssl rand -hex 16') || fail 'Could not generate initial credentials.'
        set -- $values
        [ "$#" -eq 3 ] || fail 'Random credential generation returned invalid data.'
        username=$1
        password=$2
        base_path=$3

        output=$(docker compose run --rm --no-deps --entrypoint /app/huzf huzf \
            setting -username "$username" -password "$password" -webBasePath "$base_path" 2>&1) || {
            printf '%s\n' "$output" >&2
            fail 'Could not set secure initial credentials.'
        }
        case "$output" in
            *'Username and password updated successfully'*) ;;
            *) printf '%s\n' "$output" >&2; fail 'Panel did not confirm the credential update.' ;;
        esac

        settings=$(docker compose run --rm --no-deps --entrypoint /app/huzf huzf setting -show true 2>&1) || {
            printf '%s\n' "$settings" >&2
            fail 'Could not verify the updated panel settings.'
        }
        printf '%s\n' "$settings" | grep -Fq 'hasDefaultCredential: false' || fail 'Panel still reports default credentials.'
        actual_path=$(printf '%s\n' "$settings" | awk -F': ' '/^webBasePath:/ {print $2; exit}')
        case "$actual_path" in
            "/$base_path"|"/$base_path/") ;;
            *) fail 'Panel did not apply the generated base path.' ;;
        esac

        printf '\n首次登录凭据（只显示一次，请立即保存）：\n用户名：%s\n密码：%s\n面板路径：/%s\n\n' \
            "$username" "$password" "$base_path"
        ;;
    *) fail 'Panel image did not report credential status; refusing to expose the panel.' ;;
esac

settings=$(docker compose run --rm --no-deps --entrypoint /app/huzf huzf setting -show true 2>&1) || {
    printf '%s\n' "$settings" >&2
    fail 'Could not read panel connection settings.'
}
port=$(printf '%s\n' "$settings" | awk -F': ' '/^port:/ {print $2; exit}')
base_path=$(printf '%s\n' "$settings" | awk -F': ' '/^webBasePath:/ {print $2; exit}')
case "$port" in ''|*[!0-9]*) fail "Invalid panel port in database: $port" ;; esac
[ "$port" -ge 1 ] && [ "$port" -le 65535 ] || fail "Panel port outside valid range: $port"
case "$base_path" in
    ''|/) health_path=/ ;;
    /*) health_path=$base_path ;;
    *) fail "Invalid panel base path in database: $base_path" ;;
esac
[ "${#health_path}" -le 512 ] || fail 'Panel base path is too long.'
case "$health_path" in
    *[!A-Za-z0-9/_~.-]*|*//*|*/../*|*/..|*/./*|*/.) fail 'Panel base path contains unsupported characters or traversal segments.' ;;
esac
scheme=http
if printf '%s\n' "$settings" | grep -Fq 'Panel is secure with SSL'; then
    scheme=https
fi
printf 'PANEL_INFO\t%s\t%s\t%s\n' "$port" "$health_path" "$scheme"
