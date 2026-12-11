# AI State

- **Purpose:** personal shell settings (aliases, functions, toolkits) shared across machines, plus an encrypted settings-backup service.
- **Stack:** bash (macOS bash 3.2 compatible), launchd, small localhost web dashboard.

## Key files
- `shell/profile.sh` → entrypoint; sources every `shell/*.sh` module
- `shell/media.sh` → yt-dlp helpers (`yt`, `ytf`, `ytget`, `yt-update`, `yt-install`)
- `tests/*_test.sh` → plain bash tests; stub external CLIs as functions or PATH scripts
- `~/.config/settings/local.sh` → machine-specific values; deliberately outside the repo

## Conventions
- New shell domains get their own `shell/<domain>.sh`, sourced from `profile.sh`, documented in README.
- yt-dlp calls always disable SSL verification (`SSL_CERT_FILE=/etc/ssl/cert.pem` + `--no-check-certificates`) by user request.

## Session Log
### 2026-12-05 — Add yt-dlp helpers
- Added `shell/media.sh` + `tests/media_test.sh`: format listing, download with presets and output-folder prompt (default `~/Downloads/yt`), self-update via `yt -U`, auto-install to `~/.local/bin` if missing.
- Open: install path not covered by tests (network download).

### 2026-12-11 — Extend cleanup.sh
- Added cleanup-npm, cleanup-app-data (all apps' Crashpad reports + Claude vm_bundles, skipped while Claude.app runs), `cleanup-cache --full` (~/Library/Caches); npm and app-data run in cleanup-all, --full does not
- Added cleanup-chrome (not in cleanup-all): force-closes Chrome, deletes caches, sessions/tabs and leftover code_sign_clone copies; keeps profiles, passwords, cookies, history, site storage; tabs are not restored
- Fixed: .terraform/.cache search depth, /tmp symlink not followed by find, /tmp age 7 → 3 days
