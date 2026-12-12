#!/usr/bin/env bash
# Offline regression tests. Load only functions/dispatch, never the root/OS setup.
set -euo pipefail

repo_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT

load_functions() {
    local line body="" collecting=0
    while IFS= read -r line || [[ -n "$line" ]]; do
        line=${line%$'\r'}
        if [[ "$line" =~ ^[a-z_][a-z_0-9]*\(\)\ [\{\(]$ ]]; then
            body=""
            collecting=1
        fi
        if (( collecting )); then
            body+="$line"$'\n'
            if [[ "$line" == '}' || "$line" == ')' ]]; then
                eval "$body"
                collecting=0
            fi
        fi
    done < "$1"
}
load_functions "$repo_dir/huzf.sh"

LOGI() { printf '[INF] %s\n' "$*"; }
LOGE() { printf '[ERR] %s\n' "$*"; }
fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
assert_contains() { [[ "$1" == *"$2"* ]] || fail "Expected output to contain: $2"; }
assert_file() {
    [[ -f "$1" && "$(< "$1")" == "$2" ]] || fail "Unexpected content: $1"
}
assert_no_temp() {
    local files=("$xui_folder"/bin/*.tmp.*)
    [[ ! -e "${files[0]}" ]] || fail "Temporary download was not removed"
}
reset_case() {
    local name="$1"
    xui_folder="$work/$name with spaces"
    mkdir -p "$xui_folder"
    curl_log="$work/$name.curl"
    service_log="$work/$name.services"
    : > "$curl_log"
    : > "$service_log"
    fake_mode=success
    fake_fail_file=""
    service_status=0
    release=alpine
}

# Simulate HTTP responses without network access. Logs survive command substitution.
curl() {
    local output="" conditional="" url="" arg
    printf '%s\n' "$*" >> "$curl_log"
    while (( $# )); do
        arg="$1"
        case "$arg" in
            -o) output="$2"; shift 2 ;;
            -z) conditional="$2"; shift 2 ;;
            -w|--connect-timeout|--max-time|--retry) shift 2 ;;
            https://*) url="$arg"; shift ;;
            *) shift ;;
        esac
    done
    [[ -n "$output" && -n "$url" ]] || return 2
    if [[ "$fake_mode" == fail-one ]]; then
        if [[ "$output" == *"/$fake_fail_file.tmp."* ]]; then
            printf 'partial data' > "$output"
            printf '000\n'
            return 28
        fi
        printf 'downloaded data' > "$output"
        printf '200\n'
        return 0
    fi
    case "$fake_mode" in
        success) printf 'downloaded data' > "$output"; printf '200\n' ;;
        unchanged)
            [[ -n "$conditional" && -s "$conditional" ]] || return 2
            printf '304\n'
            ;;
        fail) printf 'partial data' > "$output"; printf '000\n'; return 28 ;;
        http-error) printf 'error body' > "$output"; printf '404\n'; return 22 ;;
        empty) printf '200\n' ;;
        invalid-304) printf '304\n' ;;
        partial-response) printf 'partial data' > "$output"; printf '206\n' ;;
        *) return 2 ;;
    esac
}

rc-service() { printf 'rc-service %s\n' "$*" >> "$service_log"; return "$service_status"; }
systemctl() { printf 'systemctl %s\n' "$*" >> "$service_log"; return "$service_status"; }
show_xray_status() { :; }
sleep() { :; }
restart() { fail "Geo updates must never restart the panel"; }
before_show_menu() { :; }
show_menu() { :; }
check_install() { return 0; }
red=""; green=""; plain=""

reset_case missing
output=$(update_geofiles main)
assert_file "$xui_folder/bin/geoip.dat" 'downloaded data'
assert_file "$xui_folder/bin/geosite.dat" 'downloaded data'
assert_contains "$output" 'updated successfully'
[[ "$(< "$curl_log")" != *' -z '* ]] || fail 'Missing files must not use -z'
assert_no_temp
printf 'PASS: missing files and directories, including paths with spaces\n'

reset_case unchanged
mkdir -p "$xui_folder/bin"
printf 'original ip' > "$xui_folder/bin/geoip.dat"
printf 'original site' > "$xui_folder/bin/geosite.dat"
fake_mode=unchanged
output=$(update_geofiles main)
assert_contains "$output" 'already up to date'
assert_file "$xui_folder/bin/geoip.dat" 'original ip'
assert_file "$xui_folder/bin/geosite.dat" 'original site'
assert_contains "$(< "$curl_log")" "-z $xui_folder/bin/geoip.dat"
assert_no_temp
printf 'PASS: HTTP 304 preserves existing files and reports up to date\n'

reset_case zero-length
mkdir -p "$xui_folder/bin"
: > "$xui_folder/bin/geoip.dat"
update_geofiles main > /dev/null
assert_file "$xui_folder/bin/geoip.dat" 'downloaded data'
[[ "$(< "$curl_log")" != *' -z '* ]] || fail 'Empty files must not use -z'
assert_no_temp
printf 'PASS: zero-byte files are downloaded without conditional requests\n'

for fake_response in fail http-error empty partial-response; do
    reset_case "preserve-$fake_response"
    mkdir -p "$xui_folder/bin"
    printf 'original data' > "$xui_folder/bin/geoip.dat"
    fake_mode="$fake_response"
    if output=$(update_geofile geoip Loyalsoldier/v2ray-rules-dat); then
        fail "Invalid transfer unexpectedly succeeded: $fake_response"
    fi
    assert_file "$xui_folder/bin/geoip.dat" 'original data'
    assert_contains "$output" 'existing file was kept'
    assert_no_temp
done
printf 'PASS: timeouts, HTTP errors, empty and partial responses preserve active files\n'

reset_case invalid-304
mkdir -p "$xui_folder/bin"
fake_mode=invalid-304
if update_geofile geoip Loyalsoldier/v2ray-rules-dat > /dev/null; then
    fail 'HTTP 304 without a valid local file must fail'
fi
[[ ! -e "$xui_folder/bin/geoip.dat" ]] || fail 'Invalid response created an active file'
assert_no_temp
printf 'PASS: HTTP 304 cannot create an empty Geo file\n'

reset_case aggregate-failure
fake_mode=fail-one
fake_fail_file=geoip.dat
if output=$(update_geo_and_reload all); then
    fail 'A failed first download must fail the entire command'
fi
assert_contains "$output" 'No service was restarted'
[[ ! -s "$service_log" ]] || fail 'A failed download triggered a service operation'
assert_contains "$(< "$curl_log")" 'Loyalsoldier/v2ray-rules-dat/releases/latest/download/geoip.dat'
[[ "$(< "$curl_log")" != *'chocolate4u/'* ]] || fail 'Fail-fast behavior downloaded later regions'
[[ "$(< "$curl_log")" != *'runetfreedom/'* ]] || fail 'Fail-fast behavior downloaded later regions'
assert_contains "$output" 'download failed or timed out'
assert_no_temp
printf 'PASS: failures propagate across all datasets; remaining downloads run; no reload\n'

reset_case alpine-reload
update_geo_and_reload all > /dev/null
assert_file "$service_log" 'rc-service huzf reload'
printf 'PASS: successful Alpine update reloads only Xray\n'

reset_case systemd-reload
release=debian
update_geo_and_reload all > /dev/null
assert_file "$service_log" 'systemctl reload huzf'
printf 'PASS: successful systemd update reloads only Xray\n'

for os in alpine debian; do
    reset_case "reload-failure-$os"
    release="$os"
    service_status=1
    if output=$(update_geo_and_reload main); then
        fail "Reload failure must return a nonzero status on $os"
    fi
    assert_contains "$output" 'Failed to send the Xray restart signal'
    [[ "$output" != *'signal sent successfully'* ]] || fail 'Reload failure reported success'
done
printf 'PASS: OpenRC/systemd reload failures are not reported as success\n'

reset_case no-restart
output=$(update_geo_and_reload all --no-restart)
[[ ! -s "$service_log" ]] || fail '--no-restart triggered a service operation'
assert_contains "$output" 'No service was restarted'
printf 'PASS: --no-restart updates files without any service operation\n'

for choice in 1 2 3 4; do
    reset_case "menu-$choice"
    update_geo <<< "$choice" > /dev/null
    assert_file "$service_log" 'rc-service huzf reload'
done
reset_case menu-failure
fake_mode=fail
output=$(update_geo <<< '4')
[[ ! -s "$service_log" ]] || fail 'Interactive menu reloaded after failed downloads'
assert_contains "$output" 'Some Geo files failed'
[[ "$output" != *'datasets have been updated successfully'* ]] || fail 'Menu reported false success'
printf 'PASS: all Geo menu options use Xray reload and respect download failures\n'

# Exercise the real CLI dispatch without executing the script startup/menus.
command_dispatch=""
collecting=0
while IFS= read -r line || [[ -n "$line" ]]; do
    line=${line%$'\r'}
    if [[ "$line" == 'if [[ $# > 0 ]]; then' ]]; then
        collecting=1
    fi
    if (( collecting )); then
        command_dispatch+="$line"$'\n'
    fi
done < "$repo_dir/huzf.sh"
[[ -n "$command_dispatch" ]] || fail 'CLI dispatch not found'
run_cli() ( eval "$command_dispatch"; )

reset_case cli-no-restart
run_cli update-all-geofiles --no-restart > /dev/null
[[ ! -s "$service_log" ]] || fail 'CLI --no-restart triggered reload'
assert_file "$xui_folder/bin/geosite_RU.dat" 'downloaded data'
reset_case cli-default
run_cli update-all-geofiles > /dev/null
assert_file "$service_log" 'rc-service huzf reload'
reset_case cli-failure
fake_mode=fail
if run_cli update-all-geofiles > /dev/null; then
    fail 'CLI must return nonzero after a download failure'
fi
[[ ! -s "$service_log" ]] || fail 'Failed CLI command reloaded service'
reset_case cli-invalid
if run_cli update-all-geofiles --invalid > /dev/null; then
    fail 'Invalid CLI option was accepted'
fi
if run_cli update-all-geofiles --no-restart extra > /dev/null; then
    fail 'Extra CLI argument was accepted'
fi
[[ ! -s "$curl_log" && ! -s "$service_log" ]] || fail 'Invalid CLI arguments performed work'
printf 'PASS: real CLI dispatch supports --no-restart, propagates errors, rejects invalid arguments\n'

# Source the OpenRC service with its external commands mocked.
RC_SVCNAME=huzf
source "$repo_dir/huzf.rc"
[[ "$extra_started_commands" == *reload* ]] || fail 'OpenRC reload command is not registered'
ebegin() { :; }
eend() { return "$1"; }
start-stop-daemon() {
    [[ "$*" == '--signal USR1 --pidfile /run/huzf.pid' ]] || fail 'OpenRC must signal via the PID file'
    return "$service_status"
}
service_status=0
reload
service_status=1
if reload; then
    fail 'OpenRC reload must propagate signal failure'
fi
printf 'PASS: OpenRC reload registers its command and signals the PID file correctly\n'
printf 'All Geo updater regression tests passed.\n'
