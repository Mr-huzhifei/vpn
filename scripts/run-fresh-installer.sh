#!/bin/bash
# Run the upstream Bash installer while capturing its exit status for Expect.
# Usage: run-fresh-installer.sh INSTALL_SCRIPT
set -u
if [[ $# -ne 1 ]]; then
    printf 'Usage: %s INSTALL_SCRIPT\n' "$0" >&2
    exit 64
fi
installer=$1
if [[ ! -r "$installer" ]]; then
    printf 'Installer is not readable: %s\n' "$installer" >&2
    exit 66
fi
bash "$installer"
status=$?
printf '\n__HUZF_INSTALL_DONE__%s\n' "$status"
if [[ $status -ne 0 ]]; then
    exit "$status"
fi
exit 0
