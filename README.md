# cputemp-warn

CPU temperature warnings for KDE Plasma that fire on *sustained* heat, not on
spikes.

A modern CPU touching its thermal limit for a second under load is normal and
not worth a popup. The same temperature held for a minute means the cooling is
not keeping up. This daemon only alerts on the second case: a temperature must
stay at or above a threshold continuously for a configured time — a *plateau* —
before anything appears on screen.

Ships with a Plasma 6 widget showing live core temperatures and how close the
machine is to the next alert.

## What you get

- **Daemon** — polls hwmon sysfs directly, tracks plateaus, sends notifications
  via D-Bus. Runs as a systemd user service. No root.
- **Plasmoid** — panel or system-tray widget with per-core bars, plateau
  progress, and colour by severity. Stays hidden in the tray until things get
  warm, then promotes itself.
- **Config** — thresholds expressed relative to *your* chip's critical
  temperature, so one config behaves sensibly on any machine.

## Install

```bash
./install.sh
```

Everything lands under `$HOME`:

| Component | Path |
|---|---|
| Daemon | `~/.local/bin/cputemp-warn` |
| Config | `~/.config/cputemp-warn/config.toml` |
| Service | `~/.config/systemd/user/cputemp-warn.service` |
| Widget | installed via `kpackagetool6` as `org.kde.plasma.cputempwarn` |
| Live state | `$XDG_RUNTIME_DIR/cputemp-warn/state.json` (tmpfs) |

Flags: `--no-service`, `--no-plasmoid`.

Then add the widget: right-click the panel or system tray → **Add Widgets** →
**CPU Temperature Warning**. Plasma caches its widget list, so if it does not
appear yet:

```bash
systemctl --user restart plasma-plasmashell
```

Requirements: Python 3.11+ (for `tomllib`), `dbus-python` (falls back to
`notify-send`), and Plasma 6 for the widget. The daemon alone works on any
desktop with a notification server.

## Configure

Edit `~/.config/cputemp-warn/config.toml`, then:

```bash
systemctl --user restart cputemp-warn
```

The two knobs that matter:

```toml
[[tiers]]
name = "Warning"
threshold = "crit-10"   # 10°C below the chip's own critical temperature
sustain = 90            # must hold there for 90s before alerting
repeat = 300            # re-alert every 5 min while it holds (0 = never)
urgency = "normal"

[[tiers]]
name = "Critical"
threshold = "crit-3"
sustain = 45
repeat = 120
urgency = "critical"    # on Plasma this stays until dismissed
```

### Portable thresholds

`threshold` accepts an absolute number (`90`), an offset from the chip's
critical temperature (`"crit-10"`), the critical temperature itself (`"crit"`),
or a percentage (`"92%"`).

The offset forms are what make one config file work everywhere. `"crit-10"` is
90°C on an Intel chip that trips at 100°C and 85°C on an AMD chip that trips at
95°C — no editing when you move it to another machine. Check what yours
resolved to:

```bash
cputemp-warn --status
```

If the chip reports no critical temperature of its own, offsets resolve against
a 100°C fallback.

### Hysteresis

`hysteresis` (default 3°C) is how far the temperature must *fall* before the
plateau timer resets. Without it a single cool sample would restart the clock
and a genuinely sustained load might never alert. Dips inside the band count as
part of the same plateau.

### Other settings

| Key | Default | Meaning |
|---|---|---|
| `poll_interval` | `3.0` | Seconds between samples |
| `chip` | `"auto"` | hwmon chip; auto-detects coretemp → k10temp → zenpower → cpu_thermal |
| `sources` | `"all"` | `"all"`, `"package"` or `"cores"` |
| `ignore_labels` | `[]` | Sensor labels to skip |
| `recovery_notice` | `true` | Notify when temperatures return to normal |
| `show_top_process` | `true` | Name the busiest process in the alert |

The chip is resolved by *name*, never by `hwmonN` index — that index is
assigned in probe order and changes across reboots.

## Command line

```bash
cputemp-warn --status     # current temps, resolved thresholds, settings
cputemp-warn --test       # fire one sample notification per tier
cputemp-warn --json       # machine-readable state (what the widget reads)
cputemp-warn              # run in the foreground
```

Watch what it is doing:

```bash
journalctl --user -u cputemp-warn -f
```

Every alert and recovery is logged with the peak reached and how long the
plateau lasted, so the journal doubles as thermal history.

## How it works

Each poll reads every monitored `temp*_input` and takes the hottest. That value
drives one timer per tier:

- at or above the threshold → start the timer if it is not already running
- below `threshold - hysteresis` → clear it
- in between → hold, treating the dip as part of the plateau

When a timer passes its `sustain`, the tier fires. The most severe firing tier
wins, and one notification slot is reused so an alert upgrades in place
(Warning → Critical → recovered) rather than stacking popups.

The daemon publishes its state as JSON on every poll. The widget runs
`cputemp-warn --json`, which returns that published state when the daemon is
running and falls back to a direct live reading when it is not — so the widget
shows temperatures either way, and only plateau progress needs the daemon.

## Tests

```bash
python3 tests/test_plateau.py
```

Drives the state machine with synthetic temperature sequences and a fake clock,
covering spike suppression, hysteresis, escalation, repeat intervals, recovery,
and threshold resolution.

## Troubleshooting

**Widget shows "daemon stopped".** `systemctl --user status cputemp-warn`. The
widget still shows live temperatures; only plateau progress needs the daemon.

**Widget shows "No temperature data".** Its **Monitor command** setting must
point at the executable. Default is `$HOME/.local/bin/cputemp-warn`. Check with
`cputemp-warn --json`.

**No notifications but the journal shows alerts.** Check
`systemsettings kcm_notifications`. Plasma's Do Not Disturb suppresses normal
urgency but not critical.

**"no CPU temperature chip found".** Run `sensors` to list chips, then set
`chip = "<name>"` in the config. On some laptops the `coretemp`/`k10temp`
module needs loading first.

**Alerts too frequent.** Raise `sustain` before raising `threshold` — that is
the knob that separates load spikes from real cooling problems.

## Uninstall

```bash
./uninstall.sh            # keeps your config
./uninstall.sh --purge    # removes it too
```

Remove the widget from the panel separately if you added it.
