#!/bin/sh
# Sync Wiki-formatted Markdown pages to the GitHub Wiki repository.
#
# Usage:
#   sh docs/wiki/push-wiki.sh [owner/repo]
#   WIKI_SOURCE_DIR=/path/to/final/source/docs/wiki sh docs/wiki/push-wiki.sh
#
# Source selection: WIKI_SOURCE_DIR when set, otherwise this repository's
# docs/wiki directory. Pages are copied as-is to preserve their Wiki format.
#
# Token resolution (first hit wins):
#   1. $GITHUB_TOKEN
#   2. $HOME/.github_token   (one line, no quotes)
#
# Note: GitHub does NOT let API/git create the wiki repo. If it does not
# exist yet, open https://github.com/<owner>/<repo>/wiki/_new in a browser
# while logged in, save any first page, then re-run this script (it will
# overwrite that page with the real content).
set -e

REPO="${1:-Mr-huzhifei/vpn}"
TOKEN_FILE="${GITHUB_TOKEN_FILE:-$HOME/.github_token}"

if [ -z "$GITHUB_TOKEN" ] && [ -f "$TOKEN_FILE" ]; then
    GITHUB_TOKEN=$(tr -d ' \t\r\n' < "$TOKEN_FILE")
fi

if [ -z "$GITHUB_TOKEN" ]; then
    echo "ERROR: no token. Set GITHUB_TOKEN or put it in $TOKEN_FILE" >&2
    echo "  printf '%s' 'github_pat_xxx' > \"\$HOME/.github_token\" && chmod 600 \"\$HOME/.github_token\"" >&2
    exit 1
fi

OWNER="${REPO%%/*}"
NAME="${REPO##*/}"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
if [ -n "${WIKI_SOURCE_DIR:-}" ]; then
    SRC=$(cd "$WIKI_SOURCE_DIR" && pwd)
else
    SRC="$SCRIPT_DIR"
fi
if [ ! -d "$SRC" ] || ! ls "$SRC"/*.md >/dev/null 2>&1; then
    echo "ERROR: no Markdown Wiki pages found in $SRC" >&2
    exit 1
fi
echo "Wiki Markdown source: $SRC"
URL="https://github.com/${OWNER}/${NAME}.wiki.git"

# Never let git-credential-manager pop up and hijack the request.
GIT_TERMINAL_PROMPT=0
export GIT_TERMINAL_PROMPT

# Send the token as an Authorization header instead of embedding it in the
# clone URL, so it does not leak into process listings or git error output.
AUTH_B64=$(printf 'x-access-token:%s' "$GITHUB_TOKEN" | base64 | tr -d '\n')
git_auth() {
    git -c credential.helper= \
        -c "http.https://github.com/.extraheader=Authorization: Basic ${AUTH_B64}" \
        "$@"
}

if ! git_auth ls-remote "$URL" >/dev/null 2>&1; then
    echo "ERROR: wiki repo ${OWNER}/${NAME}.wiki.git does not exist, or the token lacks access." >&2
    echo "If the wiki has no pages yet: open https://github.com/${OWNER}/${NAME}/wiki/_new , save one page, re-run." >&2
    exit 1
fi

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

git_auth clone --depth 1 "$URL" "$WORK/wiki" >/dev/null 2>&1
cp "$SRC"/*.md "$WORK/wiki"/

cd "$WORK/wiki"
git add -A
if git diff --cached --quiet; then
    echo "No changes."
    exit 0
fi
git -c user.name="huzf" -c user.email="huzf@users.noreply.github.com" \
    commit -q -m "docs: sync wiki pages"
git_auth push origin HEAD:master
echo "Wiki synced: https://github.com/${OWNER}/${NAME}/wiki"
