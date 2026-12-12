#!/usr/bin/env bash
# Offline tests for installer archive, manifest, and Geo asset helpers.
set -euo pipefail
repo_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT

helpers=$(awk '
    /^# Keep the extracted archive on the installation filesystem/ { capture=1 }
    /^install_huzf\(\) \{/ { capture=0 }
    capture { print }
' "$repo_dir/install.sh")
[[ -n "$helpers" ]] || { printf 'FAIL: installer helpers not found\n' >&2; exit 1; }
red=''; green=''; yellow=''; plain=''
eval "$helpers"

# Debian uses GNU tar checkpoints; Alpine stays on the BusyBox-compatible path.
tar_calls="$work/tar-calls"
tar() {
    if [[ "$1" == --help ]]; then
        printf '%s\n' '--checkpoint=NUMBER --checkpoint-action=ACTION'
        return 0
    fi
    printf '%s\n' "$*" >> "$tar_calls"
}
release=debian
tar_with_progress -tzf panel.tar.gz
[[ "$(< "$tar_calls")" == '--checkpoint=32768 --checkpoint-action=dot -tzf panel.tar.gz' ]] || {
    printf 'FAIL: Debian tar progress options missing\n' >&2; exit 1;
}
: > "$tar_calls"
release=alpine
tar_with_progress -tzf panel.tar.gz
[[ "$(< "$tar_calls")" == '-tzf panel.tar.gz' ]] || {
    printf 'FAIL: Alpine BusyBox tar compatibility changed\n' >&2; exit 1;
}
unset -f tar
printf 'PASS: GNU tar progress is enabled on Debian and skipped on Alpine\n'

# Load only the Xray manifest helper; the bundled path must not access the network.
manifest_helper=$(awk '
    /^# Prefer the Xray manifest shipped/ { capture=1 }
    /^# 带进度与重试的下载函数/ { capture=0 }
    capture { print }
' "$repo_dir/install.sh")
[[ -n "$manifest_helper" ]] || { printf 'FAIL: Xray manifest helper not found\n' >&2; exit 1; }
eval "$manifest_helper"
manifest="$work/xray-version-list.json"
printf '{"versions":[{"version":"test","current":true}]}' > "$manifest"
output=$(load_xray_manifest "$manifest" https://invalid.example/manifest.json)
[[ "$output" == *'"version":"test"'* ]] || { printf 'FAIL: bundled Xray manifest was not used\n' >&2; exit 1; }
printf 'PASS: uses the bundled Xray manifest without a network request\n'

# Fail early when the install filesystem cannot hold the archive, staging tree and Xray.
df() {
    printf 'Filesystem 1024-blocks Used Available Capacity Mounted on\n'
    printf '/dev/mock 1000000 500000 %s 50%% /\n' "$mock_free_kb"
}
mock_free_kb=409600
output=$(check_install_space /usr/local)
[[ "$output" == *'400 MiB free'* ]] || { printf 'FAIL: sufficient space was not accepted\n' >&2; exit 1; }
mock_free_kb=1000
if check_install_space /usr/local >/dev/null 2>&1; then
    printf 'FAIL: insufficient space was accepted\n' >&2
    exit 1
fi
unset -f df
printf 'PASS: checks installation filesystem capacity before downloading\n'

geo_files=(geoip.dat geosite.dat geoip_IR.dat geosite_IR.dat geoip_RU.dat geosite_RU.dat)
make_source() {
    local dir="$1" file
    mkdir -p "$dir"
    for file in "${geo_files[@]}"; do printf 'fixture %s\n' "$file" > "$dir/$file"; done
}

source_bin="$work/source"
target_bin="$work/install path/bin"
make_source "$source_bin"
install_geo_assets "$source_bin" "$target_bin"
for file in "${geo_files[@]}"; do
    [[ -s "$target_bin/$file" ]] || { printf 'FAIL: missing installed asset %s\n' "$file" >&2; exit 1; }
    [[ ! -e "$source_bin/$file" ]] || { printf 'FAIL: source asset was not moved %s\n' "$file" >&2; exit 1; }
done
printf 'PASS: installs all six Geo files by moving them into a path with spaces\n'

# Repair a partial prior destination from a freshly extracted package.
rm -f "$target_bin/geosite_RU.dat"
repair_source="$work/repair-source"
make_source "$repair_source"
install_geo_assets "$repair_source" "$target_bin"
[[ -s "$target_bin/geosite_RU.dat" ]] || { printf 'FAIL: did not repair incomplete destination\n' >&2; exit 1; }
printf 'PASS: repairs an incomplete pre-existing Geo asset directory\n'

# Simulate mv returning success while omitting one file; post-move verification catches it.
partial_source="$work/partial-source"
partial_target="$work/partial-copy/bin"
make_source "$partial_source"
mv() {
    if [[ "$1" == -f && "$2" == *geosite_RU.dat ]]; then return 0; fi
    command mv "$@"
}
if install_geo_assets "$partial_source" "$partial_target"; then
    printf 'FAIL: silent partial move was accepted\n' >&2
    exit 1
fi
unset -f mv
printf 'PASS: detects a partial Geo asset move\n'

missing_source="$work/missing-source"
make_source "$missing_source"
rm -f "$missing_source/geoip_IR.dat"
missing_target="$work/should-not-be-created/bin"
if install_geo_assets "$missing_source" "$missing_target"; then
    printf 'FAIL: incomplete release package was accepted\n' >&2
    exit 1
fi
[[ ! -e "$missing_target" ]] || { printf 'FAIL: created target for invalid release package\n' >&2; exit 1; }
printf 'PASS: rejects an incomplete release package before moving\n'

empty_source="$work/empty-source"
make_source "$empty_source"
: > "$empty_source/geoip.dat"
if verify_geo_assets "$empty_source"; then
    printf 'FAIL: empty Geo asset was accepted\n' >&2
    exit 1
fi
printf 'PASS: rejects zero-length release Geo assets\n'
printf 'All installer tests passed.\n'
