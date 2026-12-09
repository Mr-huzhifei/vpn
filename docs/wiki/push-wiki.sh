#!/bin/sh
# Sync Markdown pages from docs/wiki to the GitHub Wiki.
#
# Usage:
#   sh docs/wiki/push-wiki.sh [owner/repo] [--dry-run] [--prune]
#   WIKI_SOURCE_DIR=/path/to/pages sh docs/wiki/push-wiki.sh [options]
#
# Authentication: GITHUB_TOKEN or GITHUB_TOKEN_FILE (default
# $HOME/.github_token). GitHub CLI credentials are used only when --gh-auth is
# explicitly supplied. The token is kept in a private temporary file and
# supplied through a temporary Git credential helper; it is never embedded in
# a URL or passed as a command-line argument.
#
# GitHub cannot create an uninitialized Wiki through Git. Create its first
# page in the GitHub UI, then rerun this script.
set -eu
umask 077

usage() {
    cat <<'EOF'
Usage: sh docs/wiki/push-wiki.sh [owner/repo] [--dry-run] [--prune] [--gh-auth]

Options:
  --dry-run  Clone and stage changes, but do not commit or push.
  --prune    Delete Wiki Markdown pages missing from the source. By default,
             unmatched Wiki pages are preserved. _Sidebar.md and _Footer.md
             are always preserved.
  --gh-auth  Explicitly use `gh auth token` if no token env/file is provided.
  -h, --help Show this help.

Environment:
  WIKI_SOURCE_DIR    Source directory (default: this script's directory)
  GITHUB_TOKEN       GitHub token with write access to the Wiki
  GITHUB_TOKEN_FILE  Token file (default: $HOME/.github_token)
  WIKI_BRANCH        Target Wiki branch (default: branch checked out by clone)
EOF
}

fail() {
    printf 'ERROR: %s\n' "$*" >&2
    exit 1
}

REPO='Mr-huzhifei/vpn'
DRY_RUN=0
PRUNE=0
GH_AUTH=0
REPO_SET=0
for arg do
    case "$arg" in
        --dry-run) DRY_RUN=1 ;;
        --prune) PRUNE=1 ;;
        --gh-auth) GH_AUTH=1 ;;
        -h|--help) usage; exit 0 ;;
        --*) fail "Unknown option: $arg" ;;
        *)
            [ "$REPO_SET" -eq 0 ] || fail 'Specify at most one owner/repo argument.'
            REPO=$arg
            REPO_SET=1
            ;;
    esac
done

case "$REPO" in */*) ;; *) fail "Repository must be owner/repo, got: $REPO" ;; esac
OWNER=${REPO%%/*}
NAME=${REPO#*/}
case "$NAME" in */*) fail "Repository must contain exactly one slash: $REPO" ;; esac
case "$OWNER" in ''|*[!A-Za-z0-9-]*) fail "Invalid GitHub owner: $OWNER" ;; esac
case "$NAME" in ''|*[!A-Za-z0-9_.-]*) fail "Invalid GitHub repository name: $NAME" ;; esac

SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd) || fail 'Cannot locate script directory.'
if [ -n "${WIKI_SOURCE_DIR:-}" ]; then
    SRC=$(CDPATH='' cd -- "$WIKI_SOURCE_DIR" && pwd) || fail "Cannot access WIKI_SOURCE_DIR: $WIKI_SOURCE_DIR"
else
    SRC=$SCRIPT_DIR
fi
set -- "$SRC"/*.md
[ -f "$1" ] || fail "No Markdown Wiki pages found in $SRC"

command -v git >/dev/null 2>&1 || fail 'git is required.'

TOKEN=${GITHUB_TOKEN:-}
if [ -z "$TOKEN" ]; then
    TOKEN_FILE=${GITHUB_TOKEN_FILE:-${HOME:-}/.github_token}
    if [ -r "$TOKEN_FILE" ]; then
        TOKEN=$(tr -d ' \t\r\n' < "$TOKEN_FILE")
    fi
fi
if [ -z "$TOKEN" ] && [ "$GH_AUTH" -eq 1 ]; then
    command -v gh >/dev/null 2>&1 || fail '--gh-auth requires GitHub CLI (gh).'
    TOKEN=$(gh auth token 2>/dev/null || true)
fi
[ -n "$TOKEN" ] || {
    printf 'ERROR: no token. Set GITHUB_TOKEN, set GITHUB_TOKEN_FILE, or pass --gh-auth explicitly.\n' >&2
    printf "  printf '%%s' 'github_pat_xxx' > \"\$HOME/.github_token\" && chmod 600 \"\$HOME/.github_token\"\n" >&2
    exit 1
}

WORK=$(mktemp -d "${TMPDIR:-/tmp}/push-wiki.XXXXXX") || fail 'Could not create a temporary work directory.'
cleanup() {
    rm -rf "$WORK"
}
trap cleanup EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM

# Git's HTTP transport does not consistently consult .netrc. Use a temporary
# credential helper instead; the secret itself stays out of argv and URLs.
AUTH_HOME="$WORK/auth-home"
mkdir -m 700 "$AUTH_HOME"
AUTH_TOKEN_FILE="$WORK/token"
printf '%s' "$TOKEN" > "$AUTH_TOKEN_FILE"
chmod 600 "$AUTH_TOKEN_FILE"
AUTH_HELPER="$WORK/git-credential-wiki"
cat > "$AUTH_HELPER" <<'HELPER_EOF'
#!/bin/sh
[ "${1:-}" = get ] || exit 0
printf 'username=x-access-token\npassword='
cat "$WIKI_AUTH_TOKEN_FILE"
printf '\n\n'
HELPER_EOF
chmod 700 "$AUTH_HELPER"
export WIKI_AUTH_TOKEN_FILE="$AUTH_TOKEN_FILE"
unset TOKEN GITHUB_TOKEN 2>/dev/null || true
GIT_TERMINAL_PROMPT=0
GIT_CONFIG_NOSYSTEM=1
export GIT_TERMINAL_PROMPT GIT_CONFIG_NOSYSTEM

git_auth() (
    HOME="$AUTH_HOME" git -c credential.helper= -c "credential.helper=!\"$AUTH_HELPER\"" "$@"
)

URL="https://github.com/${OWNER}/${NAME}.wiki.git"
printf 'Wiki Markdown source: %s\n' "$SRC"
if ! git_auth ls-remote "$URL" >/dev/null 2>&1; then
    printf 'ERROR: Wiki repository %s.wiki.git is unavailable or token lacks Wiki access.\n' "$REPO" >&2
    printf 'If Wiki is not initialized, create its first page at https://github.com/%s/wiki/_new, then retry.\n' "$REPO" >&2
    exit 1
fi
if ! git_auth clone "$URL" "$WORK/wiki"; then
    fail 'Could not clone the GitHub Wiki repository.'
fi
WIKI_DIR="$WORK/wiki"
WIKI_BRANCH=${WIKI_BRANCH:-$(git -C "$WIKI_DIR" symbolic-ref --quiet --short HEAD || true)}
[ -n "$WIKI_BRANCH" ] || fail 'Could not determine the Wiki branch; set WIKI_BRANCH explicitly.'

# Replace same-named pages while preserving non-Markdown assets in the Wiki.
cp -f "$SRC"/*.md "$WIKI_DIR"/

if [ "$PRUNE" -eq 1 ]; then
    for page in "$WIKI_DIR"/*.md; do
        [ -f "$page" ] || continue
        name=${page##*/}
        case "$name" in _Sidebar.md|_Footer.md) continue ;; esac
        [ -f "$SRC/$name" ] || rm -f "$page"
    done
fi

git -C "$WIKI_DIR" add -A -- '*.md'
if git -C "$WIKI_DIR" diff --cached --quiet; then
    printf 'No Wiki Markdown changes.\n'
    exit 0
fi

if [ "$DRY_RUN" -eq 1 ]; then
    printf '\nDry run: Wiki changes staged, not committed or pushed.\n'
    git -C "$WIKI_DIR" diff --cached --stat
    git -C "$WIKI_DIR" status --short
    exit 0
fi

git -C "$WIKI_DIR" \
    -c user.name='huzf' \
    -c user.email='huzf@users.noreply.github.com' \
    commit -m 'docs: sync wiki pages'
git_auth -C "$WIKI_DIR" push origin "HEAD:${WIKI_BRANCH}"
printf 'Wiki synced: https://github.com/%s/wiki (branch %s)\n' "$REPO" "$WIKI_BRANCH"
