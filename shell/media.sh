# yt-dlp helpers. SSL verification is always disabled for yt-dlp calls.
YT_DOWNLOAD_DIR="${YT_DOWNLOAD_DIR:-$HOME/Downloads/yt}"

yt-install() {
  local asset=yt-dlp dest="$HOME/.local/bin/yt-dlp"
  [ "$(uname -s)" = Darwin ] && asset=yt-dlp_macos
  mkdir -p -- "${dest%/*}" &&
    curl -fL -o "$dest" "https://github.com/yt-dlp/yt-dlp/releases/latest/download/$asset" &&
    chmod +x "$dest" || return
  hash -r
  command -v yt-dlp >/dev/null 2>&1 || printf 'Installed %s; add %s to PATH\n' "$dest" "${dest%/*}" >&2
}

yt() {
  command -v yt-dlp >/dev/null 2>&1 || yt-install || return
  SSL_CERT_FILE=/etc/ssl/cert.pem command yt-dlp --no-check-certificates "$@"
}

yt-update() {
  yt -U
}

ytget() {
  local url="${1:?usage: ytget URL [FORMAT|1080-av1|1080|best|audio]}" format="${2:-}" dir
  if [ -z "$format" ]; then
    printf 'Presets: 1080-av1, 1080, best, audio (or any yt-dlp format string)\n'
    read -r -p 'Format [best]: ' format
  fi
  case "${format:-best}" in
    1080-av1) format='bv*[height=1080][vcodec^=av01]+251' ;;
    1080) format='bv*[height=1080]+ba' ;;
    best) format='bv*+ba/b' ;;
    audio) format='ba' ;;
  esac
  read -r -p "Output folder [$YT_DOWNLOAD_DIR]: " dir
  dir="${dir:-$YT_DOWNLOAD_DIR}"
  dir="${dir/#\~/$HOME}"
  mkdir -p -- "$dir" && yt -f "$format" -P "$dir" "$url"
}

alias ytf='yt -F'
