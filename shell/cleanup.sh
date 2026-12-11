# Cleanup and maintenance utilities for macOS. Bash 3.2 compatible.

_cleanup_confirm() {
  local reply
  printf '%s\n' "$1" >&2
  printf 'Type yes to continue: ' >&2
  IFS= read -r reply
  [ "$reply" = yes ] || {
    printf 'Cancelled.\n' >&2
    return 1
  }
}

_cleanup_count_dirs() {
  find "$1" -type d -name "$2" 2>/dev/null | wc -l | tr -d ' '
}

cleanup-cache() {
  local count cache_dir full=

  [ "$1" = --full ] && full=1

  printf 'Cache cleanup\n' >&2

  if [ -n "$full" ]; then
    printf '  ~/Library/Caches: %s (full clean: every app cache; apps rebuild them, open apps may need a restart)\n' \
      "$(du -sh "$HOME/Library/Caches" 2>/dev/null | cut -f1)" >&2
  fi

  # Home cache
  if [ -d "$HOME/.cache" ]; then
    printf '  ~/.cache: will delete\n' >&2
  fi

  # Recursive cache in current directory
  count="$(_cleanup_count_dirs . ".cache")"
  if [ "$count" -gt 0 ]; then
    printf '  Found %s .cache folders in current tree\n' "$count" >&2
  fi

  _cleanup_confirm "Delete cache folders?" || return

  [ -d "$HOME/.cache" ] && rm -rf "$HOME/.cache"
  find . -type d -name ".cache" -exec rm -rf {} + 2>/dev/null || true
  [ -n "$full" ] && find "$HOME/Library/Caches" -mindepth 1 -maxdepth 1 -exec rm -rf {} + 2>/dev/null
  printf 'Cache cleanup complete.\n'
}

cleanup-npm() {
  if ! command -v npm >/dev/null 2>&1; then
    printf 'npm: command not found\n' >&2
    return 127
  fi

  printf 'npm cache: %s\n' "$(du -sh "$(npm config get cache)" 2>/dev/null | cut -f1)" >&2

  _cleanup_confirm "Run npm cache clean --force?" || return

  npm cache clean --force
  printf 'npm cleanup complete.\n'
}

cleanup-app-data() {
  local support="$HOME/Library/Application Support" claude_running=

  printf 'App crash reports and Claude VM bundles\n' >&2
  printf '  Crash reports: %s\n' \
    "$(du -shc "$support"/*/Crashpad/pending "$support"/*/Crashpad/completed 2>/dev/null | tail -1 | cut -f1)" >&2

  if pgrep -f '/Applications/Claude.app/Contents/MacOS/Claude' >/dev/null; then
    claude_running=1
    printf '  Claude vm_bundles: skipped, Claude is running\n' >&2
  elif [ -d "$support/Claude/vm_bundles" ]; then
    printf '  Claude vm_bundles: %s\n' "$(du -sh "$support/Claude/vm_bundles" | cut -f1)" >&2
  fi

  _cleanup_confirm "Delete crash reports and VM bundles?" || return

  find "$support" -mindepth 4 -maxdepth 4 \( -path '*/Crashpad/pending/*' -o -path '*/Crashpad/completed/*' \) \
    -exec rm -rf {} + 2>/dev/null
  [ -z "$claude_running" ] && rm -rf "$support/Claude/vm_bundles"
  printf 'App data cleanup complete.\n'
}

cleanup-chrome() {
  local clones data="$HOME/Library/Application Support/Google/Chrome" i=0 keep= c

  clones="$(dirname "$(getconf DARWIN_USER_CACHE_DIR)")/X/com.google.Chrome.code_sign_clone"

  if [ "$1" != --full ]; then
    pgrep -xq 'Google Chrome' && keep="$(ls -t "$clones" 2>/dev/null | head -1)"
    printf 'Chrome leftover update copies: %s in %s folders\n' \
      "$(du -sh "$clones" 2>/dev/null | cut -f1)" "$(ls "$clones" 2>/dev/null | wc -l | tr -d ' ')" >&2
    [ -n "$keep" ] && printf '  Keeping %s (in use by running Chrome)\n' "$keep" >&2
    printf '  Active caches are kept; use cleanup-chrome --full to delete them too.\n' >&2

    _cleanup_confirm "Delete leftover Chrome update copies?" || return

    for c in "$clones"/*; do
      [ "${c##*/}" = "$keep" ] || rm -rf "$c"
    done
    printf 'Chrome copies cleanup complete.\n'
    return
  fi

  printf 'Chrome full cleanup (closes Chrome, deletes all caches and open tabs/sessions, keeps profiles,\n' >&2
  printf 'passwords, cookies, bookmarks, history, extensions and site data; tabs are NOT restored)\n' >&2
  printf '  Leftover update copies: %s\n' "$(du -sh "$clones" 2>/dev/null | cut -f1)" >&2
  printf '  ~/Library/Caches/Google/Chrome: %s\n' "$(du -sh "$HOME/Library/Caches/Google/Chrome" 2>/dev/null | cut -f1)" >&2

  _cleanup_confirm "Close Chrome and delete its caches and sessions?" || return

  osascript -e 'quit app "Google Chrome"' 2>/dev/null
  while pgrep -xq 'Google Chrome'; do
    i=$((i + 1))
    [ "$i" -ge 15 ] && pkill -9 -x 'Google Chrome'
    sleep 1
  done

  rm -rf "$clones" "$HOME/Library/Caches/Google/Chrome"
  find "$data" -mindepth 1 -maxdepth 1 \( -name ShaderCache -o -name GrShaderCache -o -name GraphiteDawnCache \
    -o -name GPUPersistentCache -o -name component_crx_cache -o -name extensions_crx_cache -o -name Snapshots \
    -o -name Crashpad -o -name 'Local Traces' \) -exec rm -rf {} + 2>/dev/null
  find "$data" -mindepth 2 -maxdepth 2 \( -name 'Code Cache' -o -name GPUCache -o -name DawnCache \
    -o -name DawnGraphiteCache -o -name DawnWebGPUCache -o -name 'Shared Dictionary' -o -name AutofillAiModelCache \
    -o -name optimization_guide_hint_cache_store -o -name blob_storage -o -name Sessions -o -name Sessions_Encrypted \
    -o -name 'Session Storage' -o -name 'Current Session' -o -name 'Current Tabs' -o -name 'Last Session' \
    -o -name 'Last Tabs' \) -exec rm -rf {} + 2>/dev/null
  find "$data" -mindepth 3 -maxdepth 3 \( -path '*/Service Worker/CacheStorage' -o -path '*/Service Worker/ScriptCache' \) \
    -exec rm -rf {} + 2>/dev/null
  sed -i '' 's/"exit_type":"Crashed"/"exit_type":"Normal"/' "$data"/*/Preferences 2>/dev/null

  open -a 'Google Chrome'
  printf 'Chrome cleanup complete.\n'
}

cleanup-terraform() {
  local count
  count="$(_cleanup_count_dirs . ".terraform")"

  if [ "$count" -eq 0 ]; then
    printf 'No .terraform folders found.\n'
    return
  fi

  printf 'Found %s .terraform folder(s) in current tree:\n' "$count" >&2
  find . -type d -name ".terraform" -exec printf '  %s\n' {} \; >&2

  _cleanup_confirm "Delete all .terraform folders?" || return

  find . -type d -name ".terraform" -exec rm -rf {} + 2>/dev/null || true
  printf 'Terraform cleanup complete.\n'
}

cleanup-docker() {
  if ! command -v docker >/dev/null 2>&1; then
    printf 'docker: command not found\n' >&2
    return 127
  fi

  printf 'Docker cleanup (remove unused images, containers, networks, volumes)\n' >&2
  docker system df >&2

  _cleanup_confirm "Run docker system prune -a?" || return

  docker system prune -a
}

cleanup-tmp() {
  local count

  printf 'Tmp folder cleanup\n' >&2

  if [ -d "$HOME/tmp" ]; then
    count="$(find "$HOME/tmp" -maxdepth 1 -type f 2>/dev/null | wc -l | tr -d ' ')"
    printf '  ~/tmp: %s files\n' "$count" >&2
  fi

  if [ -d "/tmp" ]; then
    count="$(find /tmp/ -maxdepth 1 -type f -mtime +3 2>/dev/null | wc -l | tr -d ' ')"
    printf '  /tmp: %s files older than 3 days\n' "$count" >&2
  fi

  _cleanup_confirm "Delete tmp files (keeps /tmp subdirs and recent files)?" || return

  [ -d "$HOME/tmp" ] && find "$HOME/tmp" -maxdepth 1 -type f -delete 2>/dev/null || true
  [ -d "/tmp" ] && find /tmp/ -maxdepth 1 -type f -mtime +3 -delete 2>/dev/null || true

  printf 'Tmp cleanup complete.\n'
}

app-list() {
  if ! command -v system_profiler >/dev/null 2>&1; then
    printf 'app-list: system_profiler not found (macOS only)\n' >&2
    return 1
  fi

  printf 'Installed Applications:\n\n'
  system_profiler SPApplicationsDataType | grep -E '^\s+(Location|Version):' | paste - - | \
    sed 's/Location: //' | sed 's/Version: /  v/' | sort
}

app-usage() {
  printf 'Top running processes by memory usage:\n\n'
  ps aux | sort -k 4 -rn | head -11 | tail -10 | awk '{ printf "%-8s %5s%% %7sMB %s\n", $1, $4, int($6/1024), substr($0, index($0, $11)) }'
}

schedule-task() {
  [ "$#" -ge 1 ] || {
    printf 'usage: schedule-task COMMAND [INTERVAL]\n' >&2
    printf '  COMMAND: shell command to run (quote if multiple words)\n' >&2
    printf '  INTERVAL: daily (default), hourly, weekly, or HH:MM for specific time\n' >&2
    return 2
  }

  if ! command -v launchctl >/dev/null 2>&1; then
    printf 'schedule-task: launchctl not found (macOS only)\n' >&2
    return 1
  fi

  local command="$1" interval="${2:-daily}" label plist start_time

  label="com.user.scheduled.$(printf '%s' "$command" | tr ' /' '..' | sed 's/[^a-zA-Z0-9._-]//g')"
  plist="$HOME/Library/LaunchAgents/$label.plist"

  printf 'Will schedule: %s\n' "$command" >&2
  printf 'Label: %s\n' "$label" >&2
  printf 'Plist: %s\n' "$plist" >&2
  printf 'Interval: %s\n' "$interval" >&2

  _cleanup_confirm "Create launchd agent?" || return

  mkdir -p "$HOME/Library/LaunchAgents" || return

  case "$interval" in
    daily) start_time='<key>StartCalendarInterval</key>
    <dict>
      <key>Hour</key>
      <integer>2</integer>
      <key>Minute</key>
      <integer>0</integer>
    </dict>' ;;
    hourly) start_time='<key>StartCalendarInterval</key>
    <dict>
      <key>Minute</key>
      <integer>0</integer>
    </dict>' ;;
    weekly) start_time='<key>StartCalendarInterval</key>
    <dict>
      <key>Weekday</key>
      <integer>0</integer>
      <key>Hour</key>
      <integer>2</integer>
      <key>Minute</key>
      <integer>0</integer>
    </dict>' ;;
    *:*) start_time="<key>StartCalendarInterval</key>
    <dict>
      <key>Hour</key>
      <integer>${interval%%:*}</integer>
      <key>Minute</key>
      <integer>${interval##*:}</integer>
    </dict>" ;;
    *) printf 'schedule-task: invalid interval (use daily, hourly, weekly, or HH:MM)\n' >&2; return 2 ;;
  esac

  cat > "$plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>$label</string>
  <key>ProgramArguments</key>
  <array>
    <string>/bin/bash</string>
    <string>-c</string>
    <string>$command</string>
  </array>
  $start_time
  <key>RunAtLoad</key>
  <true/>
  <key>StandardOutPath</key>
  <string>$HOME/Library/Logs/$label.log</string>
  <key>StandardErrorPath</key>
  <string>$HOME/Library/Logs/$label.err</string>
</dict>
</plist>
EOF

  chmod 644 "$plist"
  launchctl load "$plist" 2>/dev/null || {
    printf 'Loaded via launchctl. To unload later: launchctl unload %s\n' "$plist"
  }
  printf 'Scheduled. Check %s/Library/Logs/%s.log for output.\n' "$HOME" "$label"
}

cleanup-all() {
  printf 'Running all cleanup functions.\n\n'
  cleanup-cache && printf '\n'
  cleanup-terraform && printf '\n'
  cleanup-docker && printf '\n'
  cleanup-tmp && printf '\n'
  cleanup-npm && printf '\n'
  cleanup-app-data && printf '\n'
  printf 'All cleanups complete.\n'
}

_cleanup_help() {
  cat <<'EOF'
System cleanup and maintenance utilities (macOS)

Cleanup functions (all prompt before making changes)
  cleanup-cache              delete ~/.cache and .cache folders recursively
  cleanup-terraform          find and delete .terraform folders in current tree
  cleanup-docker             run docker system prune -a
  cleanup-cache --full       also delete ~/Library/Caches (every app cache, more extensive)
  cleanup-tmp                purge ~/tmp and old /tmp files
  cleanup-npm                run npm cache clean --force
  cleanup-app-data           delete app crash reports and Claude vm_bundles (skipped while Claude runs)
  cleanup-all                run all cleanup functions above (cache without --full)
  cleanup-chrome             delete leftover Chrome update copies, keep active caches (not in cleanup-all)
  cleanup-chrome --full      also close Chrome, delete all caches and open tabs/sessions, keep profiles and saved data

Utilities
  app-list                   show installed applications
  app-usage                  show top running processes by file descriptors
  schedule-task CMD [WHEN]   schedule a command as a launchd agent
                             WHEN: daily (02:00), hourly, weekly, or HH:MM

Examples:
  cleanup-cache
  cleanup-terraform
  schedule-task 'brew update' daily
  schedule-task 'cleanup-all' 03:00
  schedule-task 'find ~/Downloads -mtime +30 -delete' weekly
EOF
}
