#!/usr/bin/env bash
#
# Removes everything install.sh created. The config is left in place unless
# --purge is given, so reinstalling keeps your thresholds.
#
# Usage: ./uninstall.sh [--purge]

set -euo pipefail

BIN_DIR="${XDG_BIN_HOME:-$HOME/.local/bin}"
CONFIG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/cputemp-warn"
UNIT_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user"
APPLET_ID="org.kde.plasma.cputempwarn"

purge=0
[[ "${1:-}" == "--purge" ]] && purge=1

say() { printf '  %s\n' "$*"; }

echo "Removing cputemp-warn"

if systemctl --user list-unit-files cputemp-warn.service >/dev/null 2>&1; then
    systemctl --user disable --now cputemp-warn.service 2>/dev/null || true
    say "service     -> stopped and disabled"
fi

rm -f "$UNIT_DIR/cputemp-warn.service"
systemctl --user daemon-reload 2>/dev/null || true

rm -f "$BIN_DIR/cputemp-warn"
say "daemon      -> removed"

if command -v kpackagetool6 >/dev/null 2>&1; then
    if kpackagetool6 --type Plasma/Applet --list 2>/dev/null | grep -qx "$APPLET_ID"; then
        kpackagetool6 --type Plasma/Applet --remove "$APPLET_ID" >/dev/null 2>&1 || true
        say "plasmoid    -> removed"
    fi
fi

rm -f "${XDG_RUNTIME_DIR:-/tmp}/cputemp-warn/state.json"
rmdir "${XDG_RUNTIME_DIR:-/tmp}/cputemp-warn" 2>/dev/null || true

if (( purge )); then
    rm -rf "$CONFIG_DIR"
    say "config      -> removed"
else
    say "config      -> kept at $CONFIG_DIR (use --purge to remove)"
fi

echo
echo "Done. If the widget was on a panel, remove it there too."
