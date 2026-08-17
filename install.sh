#!/bin/bash
# WhatSound installer — builds from source on this Mac and installs to
# ~/Applications, with a login item.
#
#   ./install.sh              build + install + start at login
#   ./install.sh --uninstall  remove everything it created
#
# Builds locally on purpose: a locally-compiled app runs without any
# Gatekeeper argument, whereas a prebuilt .app copied between Macs gets
# quarantined and refused.

set -euo pipefail

APP_NAME="WhatSound"
APP="$HOME/Applications/$APP_NAME.app"
AGENT_LABEL="local.whatsound"
AGENT="$HOME/Library/LaunchAgents/$AGENT_LABEL.plist"
CLI="$HOME/.local/bin/whatsound"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

say()  { printf '\033[1m%s\033[0m\n' "$*"; }
ok()   { printf '  \033[32m✓\033[0m %s\n' "$*"; }
warn() { printf '  \033[33m!\033[0m %s\n' "$*"; }
info() { printf '    %s\n' "$*"; }
die()  { printf '  \033[31m✗\033[0m %s\n' "$*" >&2; exit 1; }

# ---- Xcode Command Line Tools ---------------------------------------------
# The only prerequisite. If it's missing we offer to trigger Apple's own
# installer and wait for it, rather than making the user go away and come
# back. Nothing here needs sudo.

toolchain_ready() {
  xcode-select -p >/dev/null 2>&1 || return 1
  command -v swiftc >/dev/null 2>&1 || return 1
  # Present but licence not yet accepted still fails to build, so prove it
  # can actually compile before calling it ready.
  local probe; probe="$(mktemp -d)"
  printf 'print("ok")\n' > "$probe/p.swift"
  if swiftc -o "$probe/p" "$probe/p.swift" >/dev/null 2>"$probe/err"; then
    rm -rf "$probe"; return 0
  fi
  if grep -qi 'license' "$probe/err" 2>/dev/null; then
    rm -rf "$probe"; return 2          # installed, but licence unaccepted
  fi
  rm -rf "$probe"; return 1
}

wait_for_toolchain() {
  local waited=0 limit=2700 rc         # 45 minutes
  printf '    waiting for the installer to finish'
  while (( waited < limit )); do
    rc=0; toolchain_ready || rc=$?
    if (( rc == 0 )); then printf '\n'; return 0; fi
    # Installed, but Apple's licence hasn't been accepted yet.
    if (( rc == 2 )); then printf '\n'; return 2; fi
    sleep 10; waited=$(( waited + 10 ))
    if (( waited % 60 == 0 )); then printf '.'; fi
  done
  printf '\n'
  return 1
}

ensure_toolchain() {
  local rc=0 reply=""
  toolchain_ready || rc=$?
  case $rc in
    0) ok "Xcode Command Line Tools found ($(swiftc --version 2>/dev/null | head -1 | sed 's/ (.*//'))"
       return 0 ;;
    2) warn "Command Line Tools are installed but the licence isn't accepted."
       info "Run this once, then re-run this script:"
       info "    sudo xcodebuild -license accept"
       exit 1 ;;
  esac

  warn "Xcode Command Line Tools are not installed."
  info "WhatSound compiles on your Mac, so it needs Apple's Swift compiler."
  info "This is a free ~1 GB Apple package. You do NOT need full Xcode,"
  info "and no Apple ID or developer account is required."
  printf '\n'

  if [[ ! -t 0 ]]; then
    die "Not running interactively, so I can't prompt. Install them with:
        xcode-select --install
      then re-run this script."
  fi

  printf '  Install them now? [Y/n] '
  read -r reply
  case "$reply" in
    [Nn]*) die "Nothing installed. Run 'xcode-select --install' when ready, then re-run this script." ;;
  esac

  local out
  out="$(xcode-select --install 2>&1 || true)"

  if grep -qi 'already installed' <<<"$out"; then
    warn "macOS reports them as already installed, but the compiler isn't usable."
    info "This usually means a partial install. Clear it and retry:"
    info "    sudo rm -rf /Library/Developer/CommandLineTools"
    info "    xcode-select --install"
    exit 1
  fi
  if grep -qi 'not currently available' <<<"$out"; then
    warn "Apple's Software Update Server refused the request."
    info "This is the classic partial-install symptom. Clear it and retry:"
    info "    sudo rm -rf /Library/Developer/CommandLineTools"
    info "    xcode-select --install"
    exit 1
  fi

  ok "Apple's installer dialog has opened"
  info "Click Install and accept the licence. Typically 5-15 minutes."
  info "Safe to Ctrl-C here and re-run this script once it's done."
  printf '\n'

  wait_for_toolchain
  case $? in
    0) ok "Xcode Command Line Tools installed ($(swiftc --version 2>/dev/null | head -1 | sed 's/ (.*//'))" ;;
    2) warn "Installed, but the licence still needs accepting."
       info "Run this once, then re-run this script:"
       info "    sudo xcodebuild -license accept"
       exit 1 ;;
    *) die "Timed out waiting for the tools. If the dialog is still running,
      let it finish and re-run this script. If you cancelled it, run
      'xcode-select --install' to try again." ;;
  esac
}

stop_running() {
  launchctl bootout "gui/$(id -u)/$AGENT_LABEL" 2>/dev/null || true
  pkill -f "$APP_NAME.app/Contents/MacOS/$APP_NAME" 2>/dev/null || true
  pkill -f 'log stream --predicate process == "usernoted"' 2>/dev/null || true
  sleep 1
}

if [[ "${1:-}" == "--uninstall" ]]; then
  say "Uninstalling $APP_NAME"
  stop_running
  rm -f  "$AGENT";                 ok "removed login item"
  rm -rf "$APP";                   ok "removed $APP"
  rm -f  "$CLI";                   ok "removed CLI"
  say "Done. Nothing left behind."
  exit 0
fi

say "Installing $APP_NAME"

# ---- prerequisites --------------------------------------------------------
ensure_toolchain

[[ -f "$HERE/main.swift"     ]] || die "main.swift not found next to this script"
[[ -f "$HERE/makeicon.swift" ]] || die "makeicon.swift not found next to this script"

stop_running

# ---- bundle skeleton ------------------------------------------------------
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>WhatSound</string>
  <key>CFBundleDisplayName</key><string>WhatSound</string>
  <key>CFBundleIdentifier</key><string>local.whatsound</string>
  <key>CFBundleVersion</key><string>1.0</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleExecutable</key><string>WhatSound</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSUIElement</key><true/>
</dict>
</plist>
PLIST
ok "created app bundle"

# ---- icon -----------------------------------------------------------------
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
swiftc -O -framework AppKit -o "$TMP/makeicon" "$HERE/makeicon.swift" 2>/dev/null \
  || die "icon generator failed to compile"
"$TMP/makeicon" "$TMP/$APP_NAME.iconset" >/dev/null
iconutil -c icns "$TMP/$APP_NAME.iconset" -o "$APP/Contents/Resources/AppIcon.icns"
ok "generated app icon"

# ---- app ------------------------------------------------------------------
swiftc -O -framework AppKit -o "$APP/Contents/MacOS/$APP_NAME" "$HERE/main.swift" 2>/dev/null \
  || die "app failed to compile"
ok "compiled app"

codesign --force --deep --sign - "$APP" >/dev/null 2>&1 || true
ok "signed locally"

/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister \
  -f "$APP" 2>/dev/null || true

# ---- optional CLI ---------------------------------------------------------
if [[ -f "$HERE/whatsound" ]]; then
  mkdir -p "$HOME/.local/bin"
  install -m 0755 "$HERE/whatsound" "$CLI"
  ok "installed CLI to ~/.local/bin/whatsound"
  case ":$PATH:" in
    *":$HOME/.local/bin:"*) : ;;
    *) printf '    note: ~/.local/bin is not on your PATH; add it to use the CLI\n' ;;
  esac
fi

# ---- login item -----------------------------------------------------------
mkdir -p "$HOME/Library/LaunchAgents"
cat > "$AGENT" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$AGENT_LABEL</string>
  <key>ProgramArguments</key>
  <array><string>$APP/Contents/MacOS/$APP_NAME</string></array>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><false/>
  <key>ProcessType</key><string>Interactive</string>
  <key>LimitLoadToSessionType</key><string>Aqua</string>
</dict>
</plist>
PL
plutil -lint "$AGENT" >/dev/null || die "generated login item is malformed"
launchctl bootstrap "gui/$(id -u)" "$AGENT" 2>/dev/null || true
ok "set to start at login"

sleep 2
if pgrep -f "$APP_NAME.app/Contents/MacOS/$APP_NAME" >/dev/null; then
  ok "running now — look for the arcs icon in your menu bar"
else
  printf '  note: not running yet; open %s manually\n' "$APP"
fi

cat <<EOF

$(say "Installed.")
  App        $APP
  Login item $AGENT
  CLI        $CLI  (try: whatsound 10m)

  Click the menu bar icon for recent sounds, newest first.
  Clicking an entry brings that app forward.
  Quit from its menu; it comes back at next login.

  To remove everything:  ./install.sh --uninstall

EOF
