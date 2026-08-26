#!/usr/bin/env python3
"""Deterministic tests for the plateau state machine.

Drives the monitor with synthetic temperature sequences and a fake clock so
the escalation, hysteresis and recovery paths are exercised without waiting
on real hardware. Run with: python3 tests/test_plateau.py
"""

from __future__ import annotations

import importlib.machinery
import importlib.util
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent

# Loading the daemon by path would otherwise litter the project with a
# __pycache__ directory for a file that is not importable as a module anyway.
sys.dont_write_bytecode = True


def load_module():
    spec = importlib.util.spec_from_loader(
        "cputemp_warn",
        importlib.machinery.SourceFileLoader("cputemp_warn", str(ROOT / "cputemp-warn")),
    )
    module = importlib.util.module_from_spec(spec)
    # dataclasses resolves annotations via sys.modules, so register first.
    sys.modules["cputemp_warn"] = module
    spec.loader.exec_module(module)
    return module


cw = load_module()


class FakeNotifier:
    def __init__(self) -> None:
        self.sent: list[tuple[str, str, str]] = []

    def send(self, summary, body, urgency="normal", icon="", timeout=-1):
        self.sent.append((summary, body, urgency))


class FakeSensor:
    """Stands in for a hwmon sensor backed by a scripted value."""

    def __init__(self, label: str, kind: str = "core", crit: float = 100.0) -> None:
        self.label = label
        self.kind = kind
        self.crit = crit
        self.value = 40.0

    def read(self) -> float:
        return self.value


def build_monitor(tiers, hysteresis=3.0, show_top=False, recovery=True):
    """Construct a Monitor without touching real sysfs."""
    config = cw.Config(
        poll_interval=1.0,
        chip="fake",
        sources="all",
        ignore_labels=[],
        hysteresis=hysteresis,
        recovery_notice=recovery,
        show_top_process=show_top,
        tiers=tiers,
    )
    monitor = cw.Monitor.__new__(cw.Monitor)
    monitor.config = config
    monitor.notifier = FakeNotifier()
    monitor.chip_name = "fake"
    sensor = FakeSensor("Core 0")
    monitor.sensors = [sensor]
    monitor.crit = 100.0
    for tier in tiers:
        tier.resolve(monitor.crit)
    config.tiers.sort(key=lambda t: t.threshold, reverse=True)
    monitor.trackers = [cw.TierTracker(t, hysteresis) for t in config.tiers]
    monitor.episode = None
    monitor.write_state = lambda snapshot: None  # keep the tests off the fs
    return monitor, sensor


def tier(name, threshold, sustain, repeat=0.0, urgency="normal"):
    return cw.Tier(
        name=name,
        threshold_spec=threshold,
        sustain=sustain,
        repeat=repeat,
        urgency=urgency,
        icon="dialog-warning",
        timeout=-1,
    )


def drive(monitor, sensor, samples, start=1000.0, step=1.0):
    """Feed (temperature) samples one per simulated second."""
    now = start
    for temp in samples:
        sensor.value = temp
        monitor.tick(now)
        now += step
    return now


# ---------------------------------------------------------------------------


def test_spike_does_not_alert():
    """A brief excursion above the threshold must stay silent."""
    monitor, sensor = build_monitor([tier("Warning", 90, sustain=10)])
    drive(monitor, sensor, [95, 96, 95] + [70] * 5)
    assert monitor.notifier.sent == [], monitor.notifier.sent


def test_plateau_alerts_once():
    """Holding above the threshold past `sustain` fires exactly one alert."""
    monitor, sensor = build_monitor([tier("Warning", 90, sustain=5)])
    drive(monitor, sensor, [95] * 12)
    assert len(monitor.notifier.sent) == 1, monitor.notifier.sent
    summary, _, urgency = monitor.notifier.sent[0]
    assert "95" in summary and urgency == "normal", summary


def test_alert_waits_for_full_sustain():
    """No alert before the sustain window has elapsed."""
    monitor, sensor = build_monitor([tier("Warning", 90, sustain=10)])
    drive(monitor, sensor, [95] * 9)
    assert monitor.notifier.sent == [], "alerted before sustain elapsed"
    drive(monitor, sensor, [95] * 3, start=1009.0)
    assert len(monitor.notifier.sent) == 1


def test_hysteresis_keeps_plateau_alive():
    """Dips inside the hysteresis band must not restart the clock."""
    monitor, sensor = build_monitor([tier("Warning", 90, sustain=6)], hysteresis=3.0)
    # 88 is within 90-3, so the plateau timer keeps running through it.
    drive(monitor, sensor, [91, 88, 91, 88, 91, 91, 91])
    assert len(monitor.notifier.sent) == 1, monitor.notifier.sent


def test_drop_below_hysteresis_resets():
    """A real drop clears the timer, so the count starts over."""
    monitor, sensor = build_monitor([tier("Warning", 90, sustain=6)], hysteresis=3.0)
    # 80 is below 90-3, resetting; only 4 more hot samples follow.
    drive(monitor, sensor, [91, 91, 91, 80, 91, 91, 91, 91])
    assert monitor.notifier.sent == [], "reset failed to restart the plateau timer"


def test_escalation_to_critical():
    """Crossing into a higher tier re-notifies at the higher urgency."""
    monitor, sensor = build_monitor(
        [tier("Warning", 90, sustain=3), tier("Critical", 97, sustain=3, urgency="critical")]
    )
    drive(monitor, sensor, [92] * 5)
    assert len(monitor.notifier.sent) == 1
    assert monitor.notifier.sent[0][2] == "normal"

    drive(monitor, sensor, [98] * 5, start=1005.0)
    assert len(monitor.notifier.sent) == 2, monitor.notifier.sent
    assert monitor.notifier.sent[1][2] == "critical"
    assert "critical" in monitor.notifier.sent[1][0].lower()


def test_recovery_notice_reports_peak():
    """Cooling off produces one recovery notice carrying the episode peak."""
    monitor, sensor = build_monitor([tier("Warning", 90, sustain=3)])
    drive(monitor, sensor, [95, 99, 95, 95])
    assert len(monitor.notifier.sent) == 1
    drive(monitor, sensor, [60] * 3, start=1004.0)
    assert len(monitor.notifier.sent) == 2, monitor.notifier.sent
    summary, body, _ = monitor.notifier.sent[1]
    assert "normal" in summary.lower(), summary
    assert "99" in body, body


def test_repeat_interval():
    """A sustained plateau re-alerts on the repeat interval, not every tick."""
    monitor, sensor = build_monitor([tier("Warning", 90, sustain=2, repeat=10)])
    drive(monitor, sensor, [95] * 25)
    # One initial alert at t+2, then repeats at roughly 10s intervals.
    assert 3 <= len(monitor.notifier.sent) <= 4, len(monitor.notifier.sent)


def test_threshold_specs_are_portable():
    """Offset specs track whatever the chip's critical temperature is."""
    assert cw.resolve_threshold("crit-10", 100.0, "t") == 90.0
    assert cw.resolve_threshold("crit-10", 95.0, "t") == 85.0
    assert cw.resolve_threshold("crit", 95.0, "t") == 95.0
    assert cw.resolve_threshold("90%", 100.0, "t") == 90.0
    assert cw.resolve_threshold(88, None, "t") == 88.0
    # No crit reported by the chip falls back rather than crashing.
    assert cw.resolve_threshold("crit-10", None, "t") == cw.FALLBACK_CRIT - 10


def test_invalid_threshold_is_rejected():
    try:
        cw.resolve_threshold("hot", 100.0, "Warning")
    except SystemExit as exc:
        assert "Warning" in str(exc)
    else:
        raise AssertionError("invalid threshold was accepted")


def test_snapshot_shape():
    """The plasmoid depends on these keys being present."""
    monitor, sensor = build_monitor([tier("Warning", 90, sustain=3)])
    sensor.value = 95.0
    readings = monitor.read_all()
    snap = monitor.snapshot(readings, None, 1000.0)
    for key in ("updated", "state", "instant_tier", "sensors", "tiers", "hottest", "crit"):
        assert key in snap, f"missing key {key}"
    assert snap["instant_tier"] == "Warning"
    assert snap["state"] == "normal"
    assert snap["sensors"][0]["temp"] == 95.0


def main() -> int:
    tests = [v for k, v in sorted(globals().items()) if k.startswith("test_")]
    failures = 0
    for func in tests:
        try:
            func()
        except AssertionError as exc:
            failures += 1
            print(f"FAIL  {func.__name__}: {exc}")
        except Exception as exc:  # noqa: BLE001
            failures += 1
            print(f"ERROR {func.__name__}: {type(exc).__name__}: {exc}")
        else:
            print(f"ok    {func.__name__}")
    print(f"\n{len(tests) - failures}/{len(tests)} passed")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
