#!/usr/bin/env bash
set -euo pipefail

REPO_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$REPO_DIR/bin/cleanup-terraform-cache"
TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/terraform-cache-test.XXXXXX")"
trap 'rm -rf "$TEST_DIR"' EXIT

ROOT="$TEST_DIR/repos"
OUT="$TEST_DIR/out"

fail() { printf 'FAIL: %s\n' "$*" >&2; [ ! -f "$OUT" ] || cat "$OUT" >&2; exit 1; }
assert_out() { grep -F -- "$1" "$OUT" >/dev/null || fail "missing output: $1"; }
refute_out() { ! grep -F -- "$1" "$OUT" >/dev/null || fail "unexpected output: $1"; }
assert_dir() { [ -d "$1" ] || fail "should still exist: $1"; }
assert_gone() { [ ! -e "$1" ] || fail "should be deleted: $1"; }

APP="$ROOT/app one/infra"          # plain Terraform, path with a space
LIVE="$ROOT/live/eks"              # Terragrunt unit with a remote backend
LOCAL="$ROOT/local/unit"           # Terragrunt unit with local state
KEEP="$ROOT/keep/ops"              # excluded by pattern

make_tree() {
  rm -rf "$ROOT"
  mkdir -p "$APP/.terraform/providers" \
    "$LIVE/.terragrunt-cache/h1/h2/.terraform/providers" \
    "$LOCAL/.terragrunt-cache/h1/h2" \
    "$KEEP/.terraform" \
    "$ROOT/plain/src"
  printf 'provider' > "$APP/.terraform/providers/aws"
  printf '{}' > "$APP/.terraform/terraform.tfstate"   # backend pointer, not state
  : > "$APP/.terraform.lock.hcl"
  : > "$APP/main.tf"
  printf 'provider' > "$LIVE/.terragrunt-cache/h1/h2/.terraform/providers/aws"
  printf '{}' > "$LOCAL/.terragrunt-cache/h1/h2/terraform.tfstate"
}

# Listing is the default and deletes nothing.
make_tree
"$SCRIPT" "$ROOT" > "$OUT" 2>&1 || fail "listing failed"
assert_out "$APP/.terraform"
assert_out "$LIVE/.terragrunt-cache"
assert_out "$KEEP/.terraform"
assert_out "$LOCAL/.terragrunt-cache  (holds local state, never deleted)"
assert_out '4 folder(s)'
refute_out 'h2/.terraform'
refute_out '.terraform.lock.hcl'
assert_dir "$APP/.terraform"
assert_dir "$LIVE/.terragrunt-cache"

# --delete asks first; anything but "yes" keeps everything.
if printf 'no\n' | "$SCRIPT" --delete "$ROOT" > "$OUT" 2>&1; then
  fail "declined delete should exit non-zero"
fi
assert_out 'Cancelled.'
assert_dir "$APP/.terraform"

if "$SCRIPT" --delete "$ROOT" > "$OUT" 2>&1 < /dev/null; then
  fail "delete without an answer should exit non-zero"
fi
assert_dir "$APP/.terraform"

# Confirmed delete honours --exclude and never removes local state.
printf 'yes\n' | "$SCRIPT" --delete --exclude '*/keep/*' "$ROOT" > "$OUT" 2>&1 ||
  fail "confirmed delete failed"
assert_out 'Deleted 2 folder(s)'
refute_out "$KEEP"
assert_gone "$APP/.terraform"
assert_gone "$LIVE/.terragrunt-cache"
assert_dir "$KEEP/.terraform"
assert_dir "$LOCAL/.terragrunt-cache"
[ -f "$LOCAL/.terragrunt-cache/h1/h2/terraform.tfstate" ] || fail "local state was deleted"
[ -f "$APP/.terraform.lock.hcl" ] || fail "lock file was deleted"
[ -f "$APP/main.tf" ] || fail "configuration was deleted"

# --yes skips the prompt; several roots are accepted.
make_tree
"$SCRIPT" -d -y "$ROOT/app one" "$ROOT/keep/" > "$OUT" 2>&1 < /dev/null ||
  fail "--yes delete failed"
assert_gone "$APP/.terraform"
assert_gone "$KEEP/.terraform"
assert_dir "$LIVE/.terragrunt-cache"

# Only local state left: nothing to delete, and that is not an error.
"$SCRIPT" -d -y "$ROOT/local" > "$OUT" 2>&1 || fail "state-only tree should succeed"
assert_out 'Nothing to delete.'
assert_dir "$LOCAL/.terragrunt-cache"

"$SCRIPT" "$ROOT/plain" > "$OUT" 2>&1 || fail "empty tree should succeed"
assert_out 'No Terraform cache folders found.'

# Usage errors.
status=0
"$SCRIPT" --bogus "$ROOT" > "$OUT" 2>&1 || status=$?
[ "$status" -eq 2 ] || fail "unknown option should exit 2, got $status"
status=0
"$SCRIPT" "$ROOT/missing" > "$OUT" 2>&1 || status=$?
[ "$status" -eq 1 ] || fail "missing root should exit 1, got $status"
assert_out 'not a directory'

printf 'ok\n'
