#!/bin/bash
# Set up a new MacBook: Homebrew + apps. Safe to run more than once.
# Must stay compatible with bash 3.2, the version that ships with macOS.
set -uo pipefail

# Homebrew cask | app name in /Applications
APPS=(
  "google-chrome|Google Chrome"
  "karabiner-elements|Karabiner-Elements"
  "betterdisplay|BetterDisplay"
  "aldente|AlDente"
)
FILEZILLA_URL="https://filezilla-project.org/download.php?type=client"

FAILED=""

info() { printf '\n\033[1;34m==> %s\033[0m\n' "$*"; }
ok()   { printf '\033[1;32m  ok\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m  !!\033[0m %s\n' "$*" >&2; }
die()  { printf '\033[1;31merror:\033[0m %s\n' "$*" >&2; exit 1; }

find_brew() {
  command -v brew && return
  local b
  for b in /opt/homebrew/bin/brew /usr/local/bin/brew; do
    [ -x "$b" ] && { echo "$b"; return; }
  done
  return 1
}

setup_homebrew() {
  info "Homebrew"
  if ! find_brew >/dev/null; then
    local installer
    installer="$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)" \
      || die "could not download the Homebrew installer"
    NONINTERACTIVE=1 /bin/bash -c "$installer" || die "Homebrew installation failed"
  fi

  local brew_bin line
  brew_bin="$(find_brew)" || die "brew not found after installation"
  eval "$("$brew_bin" shellenv)"

  # Make brew available in new terminal windows
  line="eval \"\$($brew_bin shellenv)\""
  if ! grep -qs 'brew shellenv' "$HOME/.zprofile"; then
    printf '\n%s\n' "$line" >> "$HOME/.zprofile"
  fi
  ok "$brew_bin"

  info "Updating Homebrew and upgrading packages"
  brew update  || warn "brew update failed, continuing"
  brew upgrade || { warn "brew upgrade failed, continuing"; FAILED="$FAILED brew-upgrade"; }
}

install_apps() {
  info "Installing apps"
  local entry cask app
  for entry in "${APPS[@]}"; do
    cask="${entry%%|*}"
    app="${entry#*|}"
    if [ -d "/Applications/$app.app" ]; then
      ok "$app (already installed)"
    elif brew install --cask "$cask"; then
      ok "$app"
    else
      warn "$app failed to install"
      FAILED="$FAILED $cask"
    fi
  done
}

configure_apps() {
  info "Opening apps for first-time setup"
  local app
  for app in "Karabiner-Elements" "BetterDisplay" "AlDente"; do
    if [ -d "/Applications/$app.app" ]; then
      open -a "/Applications/$app.app" || warn "could not open $app"
    fi
  done

  # FileZilla is not in Homebrew and its site blocks scripted downloads
  if [ -d "/Applications/FileZilla.app" ]; then
    ok "FileZilla (already installed)"
  else
    warn "FileZilla must be downloaded by hand: $FILEZILLA_URL"
    open "$FILEZILLA_URL" || true
  fi
}

main() {
  [ "$(uname -s)" = "Darwin" ] || die "this script only supports macOS"
  [ "$(id -u)" -ne 0 ] || die "do not run with sudo; you will be asked for your password"

  info "Your Mac password is needed to install software"
  sudo -v || die "an administrator account is required"

  setup_homebrew
  install_apps
  configure_apps

  info "Finish by hand"
  cat <<'TXT'
  - Approve the permission prompts from Karabiner, BetterDisplay and AlDente
    (System Settings > Privacy & Security, and General > Login Items & Extensions)
  - AlDente: set your charge limit from the menu bar icon
  - FileZilla: if its download page opened, download it and move it to Applications
TXT

  if [ -n "$FAILED" ]; then
    warn "Failed:$FAILED. Run the script again to retry."
    exit 1
  fi
  info "Done"
}

# Called last so a partially downloaded script does nothing
main "$@"
