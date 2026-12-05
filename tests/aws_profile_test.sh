#!/usr/bin/env bash
set -euo pipefail

REPO_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/aws-profile-test.XXXXXX")"
trap 'rm -rf "$TEST_DIR"' EXIT

fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }

cat > "$TEST_DIR/pbpaste" <<'EOF'
#!/usr/bin/env bash
cat "$CLIP_FILE"
EOF
chmod +x "$TEST_DIR/pbpaste"

export PATH="$TEST_DIR:$PATH"
export SETTINGS_REPO="$REPO_DIR"
export AWS_SHARED_CREDENTIALS_FILE="$TEST_DIR/credentials"
export CLIP_FILE="$TEST_DIR/clip"

cat > "$AWS_SHARED_CREDENTIALS_FILE" <<'EOF'
[other]
aws_access_key_id=AKIAotherkeyexample123
aws_secret_access_key=othersecret

[x]
aws_access_key_id=ASIAoldkey1234567890
aws_secret_access_key=oldsecret
aws_session_token=oldtoken
EOF

cat > "$CLIP_FILE" <<'EOF'
[682120332009_AdministratorAccess]
aws_access_key_id=ASIANEWKEY1234567890
aws_secret_access_key=newsecret/value+
aws_session_token=newtoken====
EOF

alias aws-pro='printf shadowed\n'
# shellcheck source=../shell/aws.sh
. "$REPO_DIR/shell/aws.sh"

type aws-pro | grep -q 'function' || fail "old alias still shadows aws-pro"

export AWS_PROFILE="keep-me"
export AWS_DEFAULT_PROFILE="keep-me"
export AWS_ACCESS_KEY_ID="AKIAnotrealkey123456"
export AWS_SECRET_ACCESS_KEY="exported-secret"
export AWS_SESSION_TOKEN="exported-token"

aws-pro -y x

[ "$AWS_PROFILE" = "keep-me" ] || fail "default profile changed without a terminal"
[ "$AWS_DEFAULT_PROFILE" = "keep-me" ] || fail "AWS_DEFAULT_PROFILE changed without a terminal"
[ "$AWS_ACCESS_KEY_ID" = "AKIAnotrealkey123456" ] || fail "exported key was cleared without a terminal"

_aws_set_default_profile x
[ "$AWS_PROFILE" = "x" ] || fail "AWS_PROFILE was not set"
[ "$AWS_DEFAULT_PROFILE" = "x" ] || fail "AWS_DEFAULT_PROFILE was not set"
[ -z "${AWS_ACCESS_KEY_ID:-}" ] || fail "exported access key still overrides the profile"
[ -z "${AWS_SECRET_ACCESS_KEY:-}" ] || fail "exported secret still overrides the profile"
[ -z "${AWS_SESSION_TOKEN:-}" ] || fail "exported session token still overrides the profile"

cat > "$TEST_DIR/expected" <<'EOF'
[other]
aws_access_key_id=AKIAotherkeyexample123
aws_secret_access_key=othersecret

[x]
aws_access_key_id=ASIANEWKEY1234567890
aws_secret_access_key=newsecret/value+
aws_session_token=newtoken====
EOF
cmp -s "$TEST_DIR/expected" "$AWS_SHARED_CREDENTIALS_FILE" || fail "credentials mismatch"

python3 - "$TEST_DIR" "$REPO_DIR" <<'PY'
import os, pty, select, subprocess, sys

test_dir, repo = sys.argv[1], sys.argv[2]
child = r'''
set -eu
export PATH="%s:$PATH"
export SETTINGS_REPO="%s"
export AWS_SHARED_CREDENTIALS_FILE="%s/credentials"
export CLIP_FILE="%s/clip"
export AWS_PROFILE=old
export AWS_DEFAULT_PROFILE=old
export AWS_ACCESS_KEY_ID=AKIAnotrealkey123456
. "%s/shell/aws.sh"
aws-pro -y x
printf 'PROFILE=%%s\n' "$AWS_PROFILE"
printf 'DEFAULT=%%s\n' "$AWS_DEFAULT_PROFILE"
if [ -n "${AWS_ACCESS_KEY_ID:-}" ]; then
  printf 'KEY=set\n'
else
  printf 'KEY=cleared\n'
fi
''' % (test_dir, repo, test_dir, test_dir, repo)

master, slave = pty.openpty()
proc = subprocess.Popen(
    ["bash", "-c", child],
    stdin=slave,
    stdout=slave,
    stderr=slave,
    close_fds=True,
)
os.close(slave)
buffer = ""
answered = False
while True:
    ready, _, _ = select.select([master], [], [], 3)
    if not ready:
        break
    try:
        chunk = os.read(master, 4096)
    except OSError:
        break
    if not chunk:
        break
    buffer += chunk.decode("utf-8", "replace")
    if (not answered) and "as the current default profile?" in buffer:
        os.write(master, b"y\n")
        answered = True
proc.wait(timeout=5)
os.close(master)
if proc.returncode != 0:
    sys.stderr.write(buffer)
    raise SystemExit("pty aws-pro failed")
if not answered:
    sys.stderr.write(buffer)
    raise SystemExit("default-profile prompt did not appear")
for line in ("PROFILE=x", "DEFAULT=x", "KEY=cleared"):
    if line not in buffer:
        sys.stderr.write(buffer)
        raise SystemExit("missing " + line)
PY

printf 'ok\n'
