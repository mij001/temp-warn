#!/usr/bin/env bash
#
# Installs cputemp-warn: the daemon, its systemd user service, and the Plasma
# widget. Everything lands under $HOME — no root, no system files touched.
#
# Usage: ./install.sh [--no-service] [--no-plasmoid]

set -euo pipefail

SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

BIN_DIR="${XDG_BIN_HOME:-$HOME/.local/bin}"
CONFIG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/cputemp-warn"
UNIT_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user"
APPLET_ID="org.kde.plasma.cputempwarn"

install_service=1
install_plasmoid=1

for arg in "$@"; do
    case "$arg" in
        --no-service)  install_service=0 ;;
        --no-plasmoid) install_plasmoid=0 ;;
        -h|--help)
            sed -n '2,8p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
            exit 0
            ;;
        *)
            echo "unknown option: $arg" >&2
            exit 2
            ;;
    esac
done

say() { printf '  %s\n' "$*"; }

echo "Installing cputemp-warn"

# --- daemon -----------------------------------------------------------------

mkdir -p "$BIN_DIR"
install -m 0755 "$SRC/cputemp-warn" "$BIN_DIR/cputemp-warn"
say "daemon      -> $BIN_DIR/cputemp-warn"

# --- config (never clobber an edited one) ------------------------------------

mkdir -p "$CONFIG_DIR"
if [[ -e "$CONFIG_DIR/config.toml" ]]; then
    say "config      -> $CONFIG_DIR/config.toml (kept existing)"
else
    install -m 0644 "$SRC/config/config.toml" "$CONFIG_DIR/config.toml"
    say "config      -> $CONFIG_DIR/config.toml"
fi

# --- systemd user service ----------------------------------------------------

if (( install_service )); then
    mkdir -p "$UNIT_DIR"
    install -m 0644 "$SRC/systemd/cputemp-warn.service" "$UNIT_DIR/cputemp-warn.service"
    say "service     -> $UNIT_DIR/cputemp-warn.service"

    systemctl --user daemon-reload
    systemctl --user enable cputemp-warn.service >/dev/null 2>&1
    # restart, not `enable --now`: on a reinstall the unit may have changed
    # while the old one is still running.
    systemctl --user restart cputemp-warn.service
    say "service     -> enabled and started"
fi

# --- plasmoid ----------------------------------------------------------------

if (( install_plasmoid )); then
    if command -v kpackagetool6 >/dev/null 2>&1; then
        if kpackagetool6 --type Plasma/Applet --list 2>/dev/null | grep -qx "$APPLET_ID"; then
            kpackagetool6 --type Plasma/Applet --upgrade "$SRC/plasmoid" >/dev/null
            say "plasmoid    -> upgraded ($APPLET_ID)"
        else
            kpackagetool6 --type Plasma/Applet --install "$SRC/plasmoid" >/dev/null
            say "plasmoid    -> installed ($APPLET_ID)"
        fi
    else
        say "plasmoid    -> skipped (kpackagetool6 not found)"
    fi
fi

# --- PATH sanity -------------------------------------------------------------

case ":$PATH:" in
    *":$BIN_DIR:"*) ;;
    *) echo; echo "note: $BIN_DIR is not on your PATH; add it to run cputemp-warn directly." ;;
esac

cat <<EOF

Done. Thresholds resolved for this machine:

$("$BIN_DIR/cputemp-warn" --status 2>/dev/null | sed -n '/^tiers:/,/^$/p' | sed 's/^/  /')
Next:
  cputemp-warn --status              show current temps and settings
  cputemp-warn --test                fire a sample notification per tier
  journalctl --user -u cputemp-warn -f    watch the log
  Edit $CONFIG_DIR/config.toml, then: systemctl --user restart cputemp-warn

Add the widget: right-click the panel or system tray -> Add Widgets ->
"CPU Temperature Warning". You may need to restart Plasma first:
  systemctl --user restart plasma-plasmashell
EOF
