#!/usr/bin/env bash
set -euo pipefail

REPO_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/media-test.XXXXXX")"
TEST_LOG="$TEST_DIR/yt-dlp.log"
trap 'rm -rf "$TEST_DIR"' EXIT

mkdir -p "$TEST_DIR/bin"
cat >"$TEST_DIR/bin/yt-dlp" <<'STUB'
#!/usr/bin/env bash
printf '%s|%s\n' "${SSL_CERT_FILE:-}" "$*" >>"$TEST_LOG"
STUB
chmod +x "$TEST_DIR/bin/yt-dlp"
export PATH="$TEST_DIR/bin:$PATH" TEST_LOG HOME="$TEST_DIR/home"

# shellcheck source=../shell/media.sh
. "$REPO_DIR/shell/media.sh"

fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
assert_log() { grep -F -- "$1" "$TEST_LOG" >/dev/null || fail "missing yt-dlp call: $1"; }

yt -F https://example.test/v
assert_log '/etc/ssl/cert.pem|--no-check-certificates -F https://example.test/v'

yt-update
assert_log '--no-check-certificates -U'

printf '1080-av1\n\n' | ytget https://example.test/v
assert_log "-f bv*[height=1080][vcodec^=av01]+251 -P $HOME/Downloads/yt https://example.test/v"
[ -d "$HOME/Downloads/yt" ] || fail 'default folder not created'

printf '~/other\n' | ytget https://example.test/v 'bv*+251'
assert_log "-f bv*+251 -P $HOME/other https://example.test/v"

printf '\n\n' | ytget https://example.test/v
assert_log "-f bv*+ba/b -P $HOME/Downloads/yt"

printf 'PASS\n'
