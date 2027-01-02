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
  "tailscale-app|Tailscale"
  "appcleaner|AppCleaner"
  "naver-whale|Whale"
  "visual-studio-code|Visual Studio Code"
  "fork|Fork"
)
# Command line tools: Homebrew cask | command | name
CLIS=(
  "claude-code@latest|claude|Claude Code"
  "antigravity-cli|agy|Antigravity CLI (agy)"
)
PROFILE_URL="https://raw.githubusercontent.com/mdvtkr/newmac/main/profile"
THEME_URL="https://raw.githubusercontent.com/mdvtkr/CliAgentTheme/main/install.sh"
FILEZILLA_URL="https://filezilla-project.org/download.php?type=client"

FAILED=0
RESULTS=""
WANT_OCLP="no"
CLT_TRIED="no"
REASON=""
FIX="none"
BLOCKED_DIRS=""
NEW_APPS="|"
LOG="$HOME/Library/Logs/newmac-install.log"

info() { printf '\n\033[1;34m==> %s\033[0m\n' "$*"; }
ok()   { printf '\033[1;32m  ok\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m  !!\033[0m %s\n' "$*" >&2; }
die()  {
  printf '\033[1;31merror:\033[0m %s\n' "$*" >&2
  if [ -n "$RESULTS" ]; then
    result FAILED "Stopped early: $*"
    print_report
  fi
  exit 1
}

# result STATUS NAME: remember an outcome for the report at the end
result() {
  RESULTS="$RESULTS$1|$2
"
  if [ "$1" = "FAILED" ]; then FAILED=$((FAILED + 1)); fi
}

print_report() {
  info "Result"
  local status name color
  while IFS='|' read -r status name; do
    [ -n "$status" ] || continue
    case "$status" in
      FAILED)           color='1;31' ;;
      "TO DO"|SKIPPED)  color='1;33' ;;
      *)                color='1;32' ;;
    esac
    printf '  \033[%sm%-18s\033[0m %s\n' "$color" "$status" "$name"
  done <<< "$RESULTS"
}

# Sets CHIP and BREW_PREFIX. Uses sysctl because `uname -m` reports x86_64
# on Apple chips when Terminal runs under Rosetta.
detect_chip() {
  if [ "$(sysctl -n hw.optional.arm64 2>/dev/null)" = "1" ]; then
    CHIP="apple"
    BREW_PREFIX="/opt/homebrew"
  else
    CHIP="intel"
    BREW_PREFIX="/usr/local"
  fi
}

# On an Apple chip under Rosetta, restart this script natively.
leave_rosetta() {
  [ "$CHIP" = "apple" ] && [ "$(uname -m)" != "arm64" ] || return 0
  info "Terminal is running under Rosetta, restarting natively"
  if [ -n "${BASH_EXECUTION_STRING:-}" ]; then
    exec arch -arm64 /bin/bash -c "$BASH_EXECUTION_STRING"
  elif [ -f "$0" ]; then
    exec arch -arm64 /bin/bash "$0"
  fi
  die "could not restart natively; turn off 'Open using Rosetta' for Terminal"
}

# Checks for a real tool, not just the path: the path can be left over and broken
# after a macOS upgrade.
clt_ready() {
  local dir
  dir="$(xcode-select -p 2>/dev/null)" && [ -x "$dir/usr/bin/git" ]
}

# Installs Apple's Command Line Tools (what `xcode-select --install` provides).
# Tried only once per run.
install_clt() {
  [ "$CLT_TRIED" = "no" ] || return 1
  CLT_TRIED="yes"
  info "Installing Apple Command Line Tools (this can take a while)"

  # This marker file makes softwareupdate offer the tools, so no window is needed
  local marker="/tmp/.com.apple.dt.CommandLineTools.installondemand.in-progress" label
  touch "$marker"
  label="$(softwareupdate -l 2>/dev/null | sed -n 's/^ *\* *Label: *\(Command Line Tools.*\)$/\1/p' | sort -V | tail -n 1)"
  if [ -n "$label" ]; then
    sudo softwareupdate -i "$label" || warn "softwareupdate could not install them"
  fi
  rm -f "$marker"

  if ! clt_ready; then
    warn "Click Install in the window that opens (waiting up to 30 minutes)"
    xcode-select --install 2>/dev/null
    local waited=0
    until clt_ready || [ "$waited" -ge 1800 ]; do
      sleep 10
      waited=$((waited + 10))
    done
  fi

  if clt_ready; then
    ok "Command Line Tools"
    result INSTALLED "Command Line Tools"
    sudo -v
    return 0
  fi
  warn "Command Line Tools not installed"
  result FAILED "Command Line Tools"
  return 1
}

# Reads the output of a failed Homebrew step on stdin.
# Sets REASON (for the report) and FIX (what to try, or "none").
diagnose() {
  local out
  out="$(cat)"
  has() { grep -qiE "$1" <<< "$out"; }

  FIX="none"
  if has 'no space left on device|not enough (free )?(disk )?space'; then
    REASON="the disk is full; free up space"
  elif has 'could not resolve host|failed to connect|couldn.t connect|timed out|connection (reset|refused)|network is unreachable|curl: \([0-9]+\)|download failed'; then
    REASON="network or download problem"; FIX="network"
  elif has 'already locked|another (active )?homebrew.*process|process has already locked'; then
    REASON="another Homebrew process is running"; FIX="wait"
  elif has 'sudo: .*(password|terminal)|incorrect password'; then
    REASON="administrator password was needed"; FIX="sudo"
  elif has 'sha-?256 mismatch|checksum mismatch'; then
    REASON="downloaded file did not match its checksum"; FIX="redownload"
  elif has 'does not run on macos|requires macos|macos .* or (newer|later) is required'; then
    REASON="this macOS version is not supported; update macOS"
  elif has 'xcodebuild -license|xcode license'; then
    REASON="Xcode license not accepted; run: sudo xcodebuild -license"
  elif has 'directories are not writable by your user'; then
    REASON="Homebrew folders belong to another user; see the log"; FIX="owner"
    BLOCKED_DIRS="$(sed -n 's#^ *\(/[^ ]*\)$#\1#p' <<< "$out" | sort -u)"
  elif has 'not writable|permission denied|operation not permitted'; then
    REASON="no permission to write files; see the log"
  elif has 'there is already an app at'; then
    REASON="another copy of the app is in the way; move it to the Trash"
  elif ! clt_ready; then
    REASON="Command Line Tools are missing"; FIX="clt"
  else
    REASON="$(grep -iE '^(error|fatal|installer):' <<< "$out" | tail -n 1 | cut -c1-150)"
    REASON="${REASON:-unknown; see the log}"
  fi
}

# Homebrew refuses to install anything while one of its folders is not writable.
# Packages such as Tailscale can create share/man/man8 as root on Intel Macs.
# Only takes over root-owned folders inside Homebrew's prefix, not their files,
# so it never takes Homebrew away from another user of this Mac.
fix_folder_owner() {
  local dir
  while read -r dir; do
    case "$dir" in
      *..*)              return 1 ;;
      "$BREW_PREFIX"/*)  ;;
      *)                 return 1 ;;
    esac
    [ -d "$dir" ] && [ ! -L "$dir" ] && [ "$(stat -f %Su "$dir")" = "root" ] || return 1
    warn "Taking ownership of $dir"
    sudo chown "$(id -un)" "$dir" && sudo chmod u+w "$dir" || return 1
  done <<< "$BLOCKED_DIRS"
}

# Returns 0 if it is worth trying the step again.
apply_fix() {
  local waited=0
  case "$1" in
    network)
      until curl -fsS --max-time 5 -o /dev/null https://github.com 2>/dev/null; do
        [ "$waited" -lt 120 ] || return 1
        [ "$waited" -gt 0 ] || warn "No internet connection, waiting up to 2 minutes"
        sleep 5
        waited=$((waited + 5))
      done ;;
    wait)       sleep 30 ;;
    sudo)       sudo -v ;;
    # Never skip the checksum: get fresh package data and download again
    redownload) brew update; brew cleanup --prune=all ;;
    clt)        install_clt ;;
    owner)      fix_folder_owner ;;
    *)          return 1 ;;
  esac
}

# Run a Homebrew step, logging its output. On failure find the reason, fix it
# if possible and try again. Each kind of fix is used once per step.
run_step() {
  local start tried=" "
  while :; do
    start="$(wc -l < "$LOG")"
    "$@" 2>&1 | tee -a "$LOG"
    [ "${PIPESTATUS[0]}" -ne 0 ] || return 0

    diagnose < <(tail -n "+$((start + 1))" "$LOG")
    warn "Failed: $REASON"
    case "$tried" in *" $FIX "*) return 1 ;; esac
    tried="$tried$FIX "
    apply_fix "$FIX" || return 1
    info "Trying again"
  done
}

run_homebrew_installer() {
  NONINTERACTIVE=1 /bin/bash -c "$1"
}

install_homebrew_apple() {
  local installer
  installer="$(curl -fsSL --retry 3 https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)" \
    || die "could not download the Homebrew installer"
  run_step run_homebrew_installer "$installer" || die "Homebrew installation failed: $REASON"
}

# The official installer refuses to run on Intel, but Homebrew itself still
# works there (until about September 2027), so install it from git.
install_homebrew_intel() {
  if ! clt_ready; then
    install_clt || die "Command Line Tools are required; install them and run this again"
  fi

  local d dirs=()
  for d in Homebrew Cellar Caskroom Frameworks bin etc include lib opt sbin share var; do
    dirs+=("$BREW_PREFIX/$d")
  done
  sudo mkdir -p "${dirs[@]}" && sudo chown "$(id -un):admin" "${dirs[@]}" \
    || die "could not prepare $BREW_PREFIX"

  if [ ! -x "$BREW_PREFIX/Homebrew/bin/brew" ]; then
    run_step git clone https://github.com/Homebrew/brew "$BREW_PREFIX/Homebrew" \
      || die "could not download Homebrew: $REASON"
  fi
  ln -sf "$BREW_PREFIX/Homebrew/bin/brew" "$BREW_PREFIX/bin/brew" \
    || die "could not link brew"
}

setup_homebrew() {
  info "Homebrew"
  # Only look in the prefix for this chip: a Mac migrated from Intel can still
  # have an old Intel Homebrew in /usr/local.
  local brew_bin="$BREW_PREFIX/bin/brew"
  if [ -x "$brew_bin" ]; then
    ok "already installed, only upgrading"
    result "ALREADY INSTALLED" "Homebrew"
  else
    "install_homebrew_$CHIP"
    [ -x "$brew_bin" ] && result INSTALLED "Homebrew"
  fi
  [ -x "$brew_bin" ] || die "brew not found after installation"
  eval "$("$brew_bin" shellenv)"

  # Make brew available in new terminal windows
  if ! grep -qsF "$brew_bin shellenv" "$LOGIN_FILE"; then
    printf '\neval "$(%s shellenv)"\n' "$brew_bin" >> "$LOGIN_FILE"
  fi
  ok "$brew_bin"

  info "Updating Homebrew and upgrading packages"
  if run_step brew update; then
    result DONE "brew update"
  else
    warn "brew update failed, continuing"
    result FAILED "brew update: $REASON"
  fi
  if run_step brew upgrade; then
    result DONE "brew upgrade"
  else
    warn "brew upgrade failed, continuing"
    result FAILED "brew upgrade: $REASON"
  fi
}

configure_macos() {
  info "macOS settings"

  # Same as both sliders at their maximum in System Settings > Keyboard.
  # Set before activateSettings below; may still need a new login.
  if defaults write -g KeyRepeat -int 2 && defaults write -g InitialKeyRepeat -int 15; then
    ok "fastest key repeat, shortest delay"
    result DONE "Fastest key repeat, shortest delay"
  else
    warn "could not set key repeat"
    result FAILED "Fastest key repeat, shortest delay"
  fi

  # Tap to click: built-in trackpad, Bluetooth trackpad, and the login session
  if defaults write com.apple.AppleMultitouchTrackpad Clicking -bool true \
    && defaults write com.apple.driver.AppleBluetoothMultitouch.trackpad Clicking -bool true \
    && defaults -currentHost write -g com.apple.mouse.tapBehavior -int 1 \
    && defaults write -g com.apple.mouse.tapBehavior -int 1; then
    # Apply now; if this fails the setting takes effect at the next login
    /System/Library/PrivateFrameworks/SystemAdministration.framework/Resources/activateSettings -u \
      >/dev/null 2>&1
    ok "tap to click"
    result DONE "Tap to click"
  else
    warn "could not turn on tap to click"
    result FAILED "Tap to click"
  fi

  # Never sleep, on battery or charger. `sleep 0` stops idle sleep only;
  # disablesleep (not in the pmset manual) also covers closing the lid.
  if sudo pmset -a sleep 0 && sudo pmset -a disablesleep 1; then
    ok "never sleep, even with the lid closed"
    result DONE "Never sleep, even with the lid closed"
  else
    warn "could not turn off sleep"
    result FAILED "Never sleep, even with the lid closed"
  fi

  # Wake on LAN, on the charger only. It matters if sleep is allowed again. Read the
  # setting back, because some Macs or networks may not offer it.
  if sudo pmset -c womp 1 \
    && pmset -g custom | awk '/^AC Power/ {ac = 1; next} /^[^ ]/ {ac = 0}
      ac && $1 == "womp" && $2 == 1 {found = 1} END {exit !found}'; then
    ok "Wake on LAN, when plugged in"
    result DONE "Wake on LAN, when plugged in"
  else
    warn "could not turn on Wake on LAN"
    result FAILED "Wake on LAN, when plugged in"
  fi
}

# dock_tile TYPE PATH [EXTRA]: one Dock item in the format macOS stores
dock_tile() {
  printf '<dict><key>tile-type</key><string>%s</string><key>tile-data</key><dict><key>file-data</key><dict><key>_CFURLString</key><string>%s</string><key>_CFURLStringType</key><integer>0</integer></dict>%s</dict></dict>' "$1" "$2" "${3:-}"
}

# Keep only Launchpad, Chrome, VS Code, Terminal, App Store, System Settings and
# Downloads in the Dock. Finder and Trash are always there. Must run after
# install_apps, because apps that are missing are left out. Runs once per user, so that running the
# script again does not remove icons added later; the backup marks it as done.
configure_dock() {
  info "Cleaning up the Dock"
  local name="Dock: only the basic icons"
  local backup="$HOME/Library/Preferences/newmac-dock-backup.plist"
  local tiles=() app

  if [ -f "$backup" ]; then
    ok "$name (done before, left as it is)"
    result SKIPPED "$name (done before)"
    return 0
  fi

  # Apps replaced Launchpad in macOS 26; System Settings was System Preferences before 13
  for app in "/System/Applications/Apps.app" "/System/Applications/Launchpad.app" \
    "/Applications/Google Chrome.app" "/Applications/Visual Studio Code.app" \
    "/System/Applications/Utilities/Terminal.app" "/System/Applications/App Store.app" \
    "/System/Applications/System Settings.app" "/System/Applications/System Preferences.app"; do
    if [ -d "$app" ]; then
      tiles+=("$(dock_tile file-tile "$app")")
    fi
  done

  if [ "${#tiles[@]}" -gt 0 ] \
    && { [ -f "$backup.new" ] || defaults export com.apple.dock "$backup.new"; } \
    && defaults write com.apple.dock persistent-apps -array "${tiles[@]}" \
    && defaults write com.apple.dock persistent-others -array \
      "$(dock_tile directory-tile "$HOME/Downloads" '<key>arrangement</key><integer>2</integer><key>showas</key><integer>1</integer>')" \
    && defaults write com.apple.dock show-recents -bool false \
    && mv -f "$backup.new" "$backup"; then
    killall Dock 2>/dev/null || true
    ok "$name"
    result DONE "$name"
  else
    warn "could not change the Dock"
    result FAILED "$name"
  fi
}

# OpenCore Legacy Patcher runs newer macOS on Intel Macs Apple has dropped.
# Asked up front so the rest can run unattended. Anything but yes means no.
ask_oclp() {
  [ "$CHIP" = "intel" ] || return 0
  [ ! -d "/Applications/OpenCore-Patcher.app" ] || return 0
  local answer=""
  info "Optional: OpenCore Legacy Patcher (OCLP)"
  echo "  Only for older Intel Macs that Apple no longer updates. Download is about 740 MB."
  echo "  This installs the app only; it does not patch your Mac."
  printf '  Install it? [y/N] '
  { read -r answer < /dev/tty; } 2>/dev/null || echo
  case "$answer" in
    y|Y|yes|Yes|YES) WANT_OCLP="yes" ;;
    *) ok "skipping OCLP"; result SKIPPED "OpenCore-Patcher" ;;
  esac
}

install_apps() {
  info "Installing apps"
  local entry cask app
  [ "$WANT_OCLP" = "yes" ] && APPS+=("opencore-patcher|OpenCore-Patcher")
  has_turbo_boost && APPS+=("turbo-boost-switcher|Turbo Boost Switcher")
  for entry in "${APPS[@]}"; do
    cask="${entry%%|*}"
    app="${entry#*|}"
    if [ -d "/Applications/$app.app" ]; then
      ok "$app (already installed)"
      result "ALREADY INSTALLED" "$app"
    elif run_step brew install --cask "$cask"; then
      ok "$app"
      result INSTALLED "$app"
      NEW_APPS="$NEW_APPS$app|"
    else
      warn "$app failed to install"
      result FAILED "$app: $REASON"
    fi
  done
}

install_clis() {
  info "Installing command line tools"
  local entry cask cmd name
  for entry in "${CLIS[@]}"; do
    IFS='|' read -r cask cmd name <<< "$entry"
    # Their own installers use ~/.local/bin, which may not be in PATH
    if command -v "$cmd" >/dev/null || [ -x "$HOME/.local/bin/$cmd" ]; then
      ok "$name (already installed)"
      result "ALREADY INSTALLED" "$name"
    elif run_step brew install --cask "$cask"; then
      ok "$name"
      result INSTALLED "$name"
    else
      warn "$name failed to install"
      result FAILED "$name: $REASON"
    fi
  done
}

# Download it completely first, so a broken download never runs half a script
run_theme_installer() {
  local installer
  installer="$(curl -fsSL --retry 3 "$THEME_URL")" && [ -n "$installer" ] || return 1
  sh -c "$installer"
}

# Color theme for Claude Code and Antigravity CLI. Must run after install_clis.
# Running it again updates the theme and keeps the other settings of both tools.
configure_cli_theme() {
  local name="Claude Code and agy theme" entry cask cmd label found="no"
  for entry in "${CLIS[@]}"; do
    IFS='|' read -r cask cmd label <<< "$entry"
    if command -v "$cmd" >/dev/null || [ -x "$HOME/.local/bin/$cmd" ]; then found="yes"; fi
  done
  info "Installing the $name"
  if [ "$found" = "no" ]; then
    warn "neither tool is installed, skipping the theme"
    result SKIPPED "$name"
  elif run_step run_theme_installer; then
    ok "$name"
    result DONE "$name"
  else
    warn "could not install the theme"
    result FAILED "$name: $REASON"
  fi
}

# Stop Claude Code adding "Co-Authored-By: Claude" to commit messages and its
# "Generated with" line to pull requests. Keeps the other settings in the file.
configure_commit_messages() {
  local name="Claude Code: no AI lines in commit messages"
  local file="$HOME/.claude/settings.json"
  local setting='{"commit":"","pr":""}'
  local new="$file.newmac"

  info "Turning off AI lines in commit messages"
  if [ -s "$file" ]; then
    # Write a copy first so a failure cannot damage the settings. The copy is then
    # written into the file, not moved over it, in case the file is a link.
    (umask 077; plutil -replace attribution -json "$setting" -o "$new" "$file" \
      && plutil -convert json -r -o "$new" "$new") >> "$LOG" 2>&1 \
      && cp -p "$file" "$file.newmac-backup" \
      && cat "$new" > "$file"
  else
    mkdir -p "${file%/*}" && printf '{\n  "attribution": %s\n}\n' "$setting" > "$file"
  fi
  if [ $? -eq 0 ]; then
    ok "$name"
    result DONE "$name"
  else
    warn "could not change $file"
    result FAILED "$name: check that $file is valid JSON"
  fi
  rm -f "$new"
}

# Sets LOGIN_SHELL to the user's default shell, zsh or bash, and LOGIN_FILE to the
# file it reads in new Terminal windows.
detect_shell() {
  local path file
  path="$(dscl . -read "/Users/$(id -un)" UserShell 2>/dev/null | awk '{print $2}')"
  LOGIN_SHELL="zsh"
  LOGIN_FILE="$HOME/.zprofile"
  case "${path:-${SHELL:-}}" in
    */bash)
      LOGIN_SHELL="bash"
      LOGIN_FILE="$HOME/.bash_profile"
      # bash reads only the first of these that exists
      for file in .bash_profile .bash_login .profile; do
        if [ -f "$HOME/$file" ]; then LOGIN_FILE="$HOME/$file"; break; fi
      done
      ;;
  esac
}

# write_block FILE TEXT NAME: put TEXT in FILE between two marker lines. Anything
# outside the markers is kept; running again replaces what is between them.
write_block() {
  local file="$1" text="$2" name="$3" old=""
  local start="# >>> newmac profile >>>" end="# <<< newmac profile <<<"

  if [ -f "$file" ]; then
    if grep -qxF "$start" "$file" && ! grep -qxF "$end" "$file"; then
      warn "$file has the start marker but not the end marker"
      result FAILED "$name: remove the line '$start' and run again"
      return 0
    fi
    old="$(awk -v s="$start" -v e="$end" '$0 == s {skip=1} !skip {print} $0 == e {skip=0}' "$file")"
  fi
  [ -z "$old" ] || old="$old"$'\n\n'
  if { [ ! -f "$file" ] || cp -p "$file" "$file.newmac-backup"; } \
    && printf '%s\n' "$old$start" "$text" "$end" > "$file"; then
    ok "$name"
    result DONE "$name"
  else
    warn "could not write $file"
    result FAILED "$name"
  fi
}

# Add the `profile` file from this repo and the history size to the shell's files
configure_profile() {
  info "Shell profile ($LOGIN_SHELL)"
  local name="Aliases (~/${LOGIN_FILE##*/})"
  local text history

  # Use the file next to this script, or download it when run with curl
  if [ -z "${BASH_EXECUTION_STRING:-}" ] && [ -f "$(dirname "$0")/profile" ]; then
    text="$(cat "$(dirname "$0")/profile")"
  else
    text="$(curl -fsSL --retry 3 "$PROFILE_URL")"
  fi
  # The aliases that open and reload the profile must point to this shell's file
  text="${text//.zprofile/${LOGIN_FILE##*/}}"
  if [ -z "$text" ] || ! printf '%s\n' "$text" | "$LOGIN_SHELL" -n 2>> "$LOG"; then
    warn "could not get the profile, or it has a syntax error"
    result FAILED "$name"
    text=""
  fi

  if [ "$LOGIN_SHELL" = "bash" ]; then
    history=$'# Commands to remember: in memory, in the history file\nHISTSIZE=1000\nHISTFILESIZE=2000'
    [ -z "$text" ] || write_block "$LOGIN_FILE" "$text"$'\n\n'"$history" "Aliases and history size (~/${LOGIN_FILE##*/})"
  else
    # Not in ~/.zprofile, because /etc/zshrc runs after it and resets HISTSIZE.
    # zsh cannot save more than it keeps in memory, so both are the same.
    history=$'# Commands to remember: in memory, in the history file\nHISTSIZE=2000\nSAVEHIST=2000'
    [ -z "$text" ] || write_block "$LOGIN_FILE" "$text" "$name"
    write_block "$HOME/.zshrc" "$history" "History size (~/.zshrc)"
  fi
}

# Same as turning off "Use graphics acceleration when available" in Whale.
# Whale rewrites this file when it quits, so it must not be running.
configure_whale() {
  [ -d "/Applications/Whale.app" ] || return 0
  local name="Whale: hardware acceleration off"
  local dir="$HOME/Library/Application Support/Naver/Whale"
  local file="$dir/Local State"
  local setting='{"enabled":false}'
  local new="$file.newmac"

  if [ "$(plutil -extract hardware_acceleration_mode.enabled raw -o - "$file" 2>/dev/null)" = "false" ]; then
    ok "$name (already set)"
    result DONE "$name"
    return 0
  fi
  if pgrep -x Whale >/dev/null; then
    warn "Whale is open, so its settings cannot be changed"
    result "TO DO" "$name: quit Whale and run this script again"
    return 0
  fi

  if [ -s "$file" ]; then
    # Write a copy first so a failure cannot damage Whale's settings
    (umask 077; plutil -replace hardware_acceleration_mode -json "$setting" -o "$new" "$file") >/dev/null \
      && mv -f "$new" "$file"
  else
    (umask 077; mkdir -p "$dir" && printf '{"hardware_acceleration_mode":%s}' "$setting" > "$file")
  fi
  if [ $? -eq 0 ]; then
    ok "$name"
    result DONE "$name"
  else
    rm -f "$new"
    warn "could not turn off hardware acceleration in Whale"
    result FAILED "$name"
  fi
}

# Only Intel CPUs have Turbo Boost, and not all of them. Macs without it
# report 0 or do not have this value at all.
has_turbo_boost() {
  [ "$CHIP" = "intel" ] \
    && [ "$(sysctl -n machdep.cpu.thermal.dynamic_acceleration 2>/dev/null)" = "1" ]
}

# Prints a startup task that runs as root, so it needs no password. It loads the
# kernel extension at boot and again after sleep, which can turn Turbo Boost back
# on. Turning Turbo Boost on by hand lasts until the next restart.
turbo_boost_daemon() {
  cat <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>com.newmac.turbo-boost-off</string>
  <key>RunAtLoad</key>
  <true/>
  <key>ProgramArguments</key>
  <array>
    <string>/bin/bash</string>
    <string>-c</string>
    <string>
kext=/Library/Extensions/DisableTurboBoost.kext
loaded() { kextstat 2>/dev/null | grep -F com.rugarciap.DisableTurboBoost >/dev/null; }
for try in 1 2 3 4 5; do
  if loaded; then break; fi
  kextutil "$kext"
  sleep 10
done
woke="$(sysctl -n kern.waketime)"
while sleep 60; do
  now="$(sysctl -n kern.waketime)"
  if [ "$now" = "$woke" ]; then continue; fi
  woke="$now"
  if loaded; then kextunload "$kext"; kextutil "$kext"; fi
done
    </string>
  </array>
</dict>
</plist>
PLIST
}

# macOS has no setting for Turbo Boost. Turbo Boost Switcher comes with a kernel
# extension that turns it off, but the free app asks for a password to load it.
# So load it with a startup task instead; the app does not need to be open.
configure_turbo_boost() {
  has_turbo_boost || return 0
  local source="/Applications/tbswitcher_resources/DisableTurboBoost.64bits.kext"
  [ -d "$source" ] || return 0
  info "Turning off Turbo Boost"
  local name="Turbo Boost off"
  # Root runs these, so they must be where only root can change them
  local kext="/Library/Extensions/DisableTurboBoost.kext"
  local daemon="/Library/LaunchDaemons/com.newmac.turbo-boost-off.plist"

  # Copy it unchanged: it is not signed, and macOS only accepts this exact build
  if ! diff -rq "$source" "$kext" >/dev/null 2>&1; then
    if ! { sudo rm -rf "$kext" && sudo ditto "$source" "$kext"; }; then
      warn "could not copy the kernel extension"
      result FAILED "$name"
      return 0
    fi
  fi
  if ! { sudo chown -R root:wheel "$kext" && sudo chmod -R go-w "$kext" \
    && turbo_boost_daemon | sudo tee "$daemon" >/dev/null \
    && sudo chown root:wheel "$daemon" && sudo chmod 644 "$daemon"; }; then
    warn "could not add the startup task"
    result FAILED "$name"
    return 0
  fi

  # While open, the app reloads the kernel extension itself after every sleep and
  # asks for a password. The startup task already does that, so keep it closed.
  # pkill ends it without its own quit steps, which can turn Turbo Boost back on.
  pkill -x "Turbo Boost Switcher" || true
  osascript -e 'tell application "System Events" to delete (every login item whose name is "Turbo Boost Switcher")' \
    >> "$LOG" 2>&1 || warn "could not stop Turbo Boost Switcher from opening at login"

  # The first try makes macOS show the Allow button
  turbo_boost_is_off || sudo kextutil "$kext" >> "$LOG" 2>&1
  if turbo_boost_is_off; then
    ok "$name"
    result DONE "$name"
  else
    warn "Turbo Boost stays on until you allow its kernel extension"
    result "TO DO" "$name: allow the kernel extension in Privacy & Security, then restart"
  fi
}

turbo_boost_is_off() {
  kextstat 2>/dev/null | grep -F com.rugarciap.DisableTurboBoost >/dev/null
}

configure_apps() {
  info "Opening newly installed apps for first-time setup"
  local app
  for app in "Karabiner-Elements" "BetterDisplay" "AlDente" "Tailscale"; do
    # Apps that were already there have been set up before
    case "$NEW_APPS" in
      *"|$app|"*) open -a "/Applications/$app.app" || warn "could not open $app" ;;
    esac
  done

  # FileZilla is not in Homebrew and its site blocks scripted downloads
  if [ -d "/Applications/FileZilla.app" ]; then
    ok "FileZilla (already installed)"
    result "ALREADY INSTALLED" "FileZilla"
  else
    local version="Intel"
    [ "$CHIP" = "apple" ] && version="Apple silicon (arm64)"
    warn "FileZilla must be downloaded by hand. Choose the macOS $version version:"
    warn "$FILEZILLA_URL"
    open "$FILEZILLA_URL" || true
    result "TO DO" "FileZilla: download the macOS $version version by hand"
  fi
}

main() {
  [ "$(uname -s)" = "Darwin" ] || die "this script only supports macOS"
  [ "$(id -u)" -ne 0 ] || die "do not run with sudo; you will be asked for your password"

  mkdir -p "${LOG%/*}" && : > "$LOG" || die "cannot write $LOG"

  detect_chip
  leave_rosetta
  detect_shell
  info "Detected chip: $CHIP"
  [ "$CHIP" = "intel" ] && warn "Homebrew has only limited support for Intel Macs"

  ask_oclp

  info "Your Mac password is needed to install software"
  sudo -v || die "an administrator account is required"

  configure_macos
  setup_homebrew
  install_apps
  install_clis
  configure_cli_theme
  configure_commit_messages
  configure_profile
  configure_dock
  configure_whale
  configure_turbo_boost
  configure_apps

  info "Finish by hand"
  cat <<'TXT'
  - Log out and back in so the keyboard and trackpad settings fully apply
  - Approve the permission prompts from Karabiner, BetterDisplay, AlDente and Tailscale
    (System Settings > Privacy & Security, and General > Login Items & Extensions)
  - Tailscale: sign in from the menu bar icon
  - Claude Code and Antigravity CLI: run claude and agy in a new Terminal window to sign in
  - AlDente: set your charge limit from the menu bar icon
  - FileZilla: if its download page opened, download it and move it to Applications
TXT

  print_report
  if [ "$FAILED" -gt 0 ]; then
    warn "$FAILED failed. Run the script again to retry."
    warn "Log: $LOG"
    exit 1
  fi
  info "Done, nothing failed"
}

# Called last so a partially downloaded script does nothing
main "$@"
