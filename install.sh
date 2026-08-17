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
die()  { printf '  \033[31m✗\033[0m %s\n' "$*" >&2; exit 1; }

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
if ! command -v swiftc >/dev/null 2>&1; then
  die "Swift compiler not found. Install Xcode Command Line Tools first:
      xcode-select --install
    then re-run this script."
fi
ok "Swift compiler found ($(swiftc --version 2>/dev/null | head -1 | sed 's/ (.*//'))"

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
