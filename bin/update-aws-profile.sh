#!/usr/bin/env bash
# Replace one profile in ~/.aws/credentials from an AWS credential snippet.
#
# Snippet format (as copied from the IAM Identity Center access portal):
#   [profile-name]
#   aws_access_key_id=...
#   aws_secret_access_key=...
#   aws_session_token=...
#
# Examples:
#   aws-pro x
#   pbpaste | update-aws-profile.sh x
#   update-aws-profile.sh -y -c x
#
# The profile argument is the destination name. It renames the [name] in the
# snippet and replaces that profile in the credentials file.
# Interactive runs ask before writing. -y skips that prompt.
# A backup of the previous file is kept at <credentials>.bak

set -euo pipefail
umask 077

usage() {
  cat <<'EOF'
Usage: update-aws-profile.sh [-c|--clipboard] [-y] [profile]

Replace one profile in ~/.aws/credentials.

Input is a snippet like:
  [profile-name]
  aws_access_key_id=...
  aws_secret_access_key=...
  aws_session_token=...

  -c, --clipboard   Read the snippet from the clipboard (pbpaste).
                    Without -c, the snippet is read from stdin.
  -y                Write without a confirmation prompt.
  profile           Destination profile. Renames the snippet's [name]
                    and replaces that profile. Defaults to the snippet name.

AWS_SHARED_CREDENTIALS_FILE overrides ~/.aws/credentials.
EOF
}

die() {
  printf 'update-aws-profile: %s\n' "$1" >&2
  exit 1
}

clipboard=0
assume_yes=0
profile_override=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    -h|--help)
      usage
      exit 0
      ;;
    -c|--clipboard)
      clipboard=1
      ;;
    -y|--yes)
      assume_yes=1
      ;;
    --)
      shift
      break
      ;;
    -*)
      die "unknown option: $1"
      ;;
    *)
      if [[ -n "$profile_override" ]]; then
        die "unexpected argument: $1"
      fi
      profile_override="$1"
      ;;
  esac
  shift
done

if [[ $# -gt 0 ]]; then
  if [[ -n "$profile_override" ]]; then
    die "unexpected argument: $1"
  fi
  profile_override="$1"
  shift
  [[ $# -eq 0 ]] || die "unexpected argument: $1"
fi

cred_file="${AWS_SHARED_CREDENTIALS_FILE:-$HOME/.aws/credentials}"

if [[ "$clipboard" -eq 1 ]]; then
  command -v pbpaste >/dev/null 2>&1 || die "pbpaste is not available; pipe the snippet on stdin instead"
  input="$(pbpaste)"
elif [[ -t 0 ]]; then
  usage >&2
  exit 1
else
  input="$(cat)"
fi

[[ -n "${input//[[:space:]]/}" ]] || die "credential snippet is empty"

profile=""
access=""
secret=""
token=""
seen_header=0

while IFS= read -r line || [[ -n "$line" ]]; do
  line="${line%$'\r'}"
  line="${line#"${line%%[![:space:]]*}"}"
  line="${line%"${line##*[![:space:]]}"}"
  [[ -z "$line" || "$line" == \#* ]] && continue

  if [[ "$line" =~ ^\[(.+)\]$ ]]; then
    if [[ "$seen_header" -eq 1 ]]; then
      break
    fi
    seen_header=1
    profile="${BASH_REMATCH[1]}"
    profile="${profile#"${profile%%[![:space:]]*}"}"
    profile="${profile%"${profile##*[![:space:]]}"}"
    profile="${profile#profile }"
    continue
  fi

  if [[ "$line" =~ ^([A-Za-z0-9_]+)[[:space:]]*=[[:space:]]*(.*)$ ]]; then
    key="${BASH_REMATCH[1]}"
    val="${BASH_REMATCH[2]}"
    case "$key" in
      aws_access_key_id) access="$val" ;;
      aws_secret_access_key) secret="$val" ;;
      aws_session_token) token="$val" ;;
    esac
  fi
done <<< "$input"

if [[ -n "$profile_override" ]]; then
  profile="$profile_override"
fi

[[ -n "$profile" ]] || die "no profile name; pass one as an argument or include [profile] in the snippet"
[[ -n "$access" && -n "$secret" ]] || die "snippet is missing aws_access_key_id or aws_secret_access_key"

if [[ ! "$profile" =~ ^[A-Za-z0-9_+=,.@-]+$ ]]; then
  die "profile name contains unsupported characters: $profile"
fi

if [[ "$access" != AKIA* && "$access" != ASIA* ]]; then
  die "aws_access_key_id does not look like an AWS access key"
fi

cred_dir="$(dirname "$cred_file")"
created_dir=0
if [[ ! -d "$cred_dir" ]]; then
  mkdir -p "$cred_dir"
  created_dir=1
fi
if [[ "$created_dir" -eq 1 || "$cred_dir" == "$HOME/.aws" ]]; then
  chmod 700 "$cred_dir"
fi

if [[ -L "$cred_file" ]]; then
  die "refusing to replace a symlink: $cred_file"
fi

existed=0
if [[ -f "$cred_file" ]]; then
  existed=1
fi

if [[ "$assume_yes" -eq 0 && -t 1 && -r /dev/tty ]]; then
  key_tail="${access: -4}"
  action="create"
  if [[ "$existed" -eq 1 ]] && awk -v name="$profile" '
    BEGIN { found=0 }
    $0 == "[" name "]" { found=1 }
    END { exit !found }
  ' "$cred_file"; then
    action="replace"
  fi
  printf '%s profile "%s" in %s (access key ...%s)? [y/N] ' \
    "$action" "$profile" "$cred_file" "$key_tail" > /dev/tty
  IFS= read -r answer < /dev/tty || answer=""
  case "$answer" in
    y|Y|yes|YES) ;;
    *) die "aborted" ;;
  esac
fi

section_file="$(mktemp "${TMPDIR:-/tmp}/aws-profile.XXXXXX")"
tmp_file="$(mktemp "${TMPDIR:-/tmp}/aws-credentials.XXXXXX")"
trimmed_file="${tmp_file}.trimmed"
cleanup() {
  rm -f "$section_file" "$trimmed_file"
  if [[ -n "${tmp_file:-}" && -f "$tmp_file" ]]; then
    rm -f "$tmp_file"
  fi
}
trap cleanup EXIT

{
  printf '[%s]\n' "$profile"
  printf 'aws_access_key_id=%s\n' "$access"
  printf 'aws_secret_access_key=%s\n' "$secret"
  if [[ -n "$token" ]]; then
    printf 'aws_session_token=%s\n' "$token"
  fi
} > "$section_file"

if [[ "$existed" -eq 1 ]]; then
  cp -p "$cred_file" "${cred_file}.bak"
  chmod 600 "${cred_file}.bak"
  awk -v name="$profile" '
    BEGIN { skip=0 }
    /^\[/ { skip = ($0 == "[" name "]") }
    !skip { print }
  ' "$cred_file" > "$tmp_file"
else
  : > "$tmp_file"
fi

# Drop blank lines left at the ends after the old section is removed, then append.
awk '
  { lines[NR] = $0 }
  END {
    start = 1
    n = NR
    while (start <= n && lines[start] ~ /^[[:space:]]*$/) start++
    while (n >= start && lines[n] ~ /^[[:space:]]*$/) n--
    for (i = start; i <= n; i++) print lines[i]
    if (n >= start) print ""
  }
' "$tmp_file" > "$trimmed_file"
mv "$trimmed_file" "$tmp_file"

cat "$section_file" >> "$tmp_file"
chmod 600 "$tmp_file"
mv "$tmp_file" "$cred_file"
trap - EXIT
rm -f "$section_file"
tmp_file=""

if [[ -n "${AWS_PRO_STATUS_FILE:-}" ]]; then
  printf '%s\n' "$profile" > "$AWS_PRO_STATUS_FILE" || true
fi

if [[ -n "$token" ]]; then
  printf 'Updated profile "%s" in %s (temporary credentials)\n' "$profile" "$cred_file"
else
  printf 'Updated profile "%s" in %s\n' "$profile" "$cred_file"
fi
