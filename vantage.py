#!/usr/bin/env python3
"""Local state and telemetry service for the Vantage Omarchy suite."""
from __future__ import annotations

import fcntl
import json
import math
import os
import re
import shutil
import stat
import subprocess
import sys
import tempfile
import time
from contextlib import contextmanager
from copy import deepcopy
from hashlib import sha256
from pathlib import Path
from urllib.parse import parse_qsl, urlencode, urlsplit, urlunsplit

STATE = Path.home() / ".local/state/omarchy/vantage/state.json"
UPSTREAM_CACHE = STATE.parent / "upstream-check.json"
UPSTREAM_PIN = Path(__file__).resolve().parent / "upstream.json"
UPSTREAM_SCRIPT = Path(__file__).resolve().parent / "bin/check-upstream"
FAN_BACKEND = next(Path.home().glob(".local/share/omarchy/vorssaint-migration-backup-*/ken.fanctl/fanctl.py"), None)

ALERT_RULES = {
    "cpu": {"label": "CPU usage", "unit": "%", "default": 90, "maximum": 100},
    "temperature": {"label": "Temperature", "unit": "°C", "default": 85, "maximum": 150},
    "memory": {"label": "Memory usage", "unit": "%", "default": 90, "maximum": 100},
    "disk": {"label": "Disk usage", "unit": "%", "default": 90, "maximum": 100},
}

MODULES = [
    {"id": "monitor", "name": "System monitor", "category": "Monitor", "description": "CPU, GPU, memory, network and disk telemetry"},
    {"id": "processes", "name": "Process manager", "category": "Monitor", "description": "Search, inspect and stop user processes"},
    {"id": "pods", "name": "Podman", "category": "Monitor", "description": "Containers, resource use and lifecycle controls"},
    {"id": "fan", "name": "Fan control", "category": "Hardware", "description": "Cooling modes, curves and live RPM"},
    {"id": "display", "name": "Displays", "category": "Hardware", "description": "Monitors, brightness and layouts"},
    {"id": "audio", "name": "Audio mixer", "category": "Hardware", "description": "Outputs, inputs and per-app volume"},
    {"id": "network", "name": "Network", "category": "Hardware", "description": "Connection, traffic and quick actions"},
    {"id": "switcher", "name": "Window switcher", "category": "Windows", "description": "Searchable windows and workspace actions"},
    {"id": "window-layout", "name": "Window layout", "category": "Windows", "description": "Snap and arrange windows across workspaces"},
    {"id": "dock", "name": "Dock integration", "category": "Windows", "description": "Preview, minimize and cycle application windows"},
    {"id": "clipboard", "name": "Clipboard", "category": "Files", "description": "Local searchable clipboard history"},
    {"id": "shelf", "name": "Shelf", "category": "Files", "description": "Hold files, links and text for later"},
    {"id": "command-bar", "name": "Command bar", "category": "Tools", "description": "Keyboard-first commands, calculations and actions"},
    {"id": "settings", "name": "Settings", "category": "Tools", "description": "Preferences, alerts and feature lifecycle"},
    {"id": "quick-toggles", "name": "Quick toggles", "category": "Tools", "description": "Appearance, idle, trash and lock actions"},
    {"id": "gpu-boot", "name": "GPU boot profiles", "category": "Tools", "description": "Intel-only and AMD-enabled boot profiles"},
    {"id": "snippets", "name": "Text snippets", "category": "Tools", "description": "Saved text with one-click copy"},
    {"id": "cleanup", "name": "Cleaner", "category": "Tools", "description": "Find and clear cache folders"},
    {"id": "ports", "name": "Port manager", "category": "Tools", "description": "Listening ports and the processes that hold them"},
    {"id": "apps", "name": "Quit apps", "category": "Windows", "description": "Open apps, quit one or all"},
    {"id": "input", "name": "Mouse and keyboard", "category": "Hardware", "description": "Pointer acceleration and natural scroll"},
]


def defaults() -> dict:
    return {
        "version": 1,
        "onboardingComplete": False,
        "compact": False,
        "activeCategory": "All",
        "modules": {module["id"]: {"enabled": True, "installed": True, "favorite": module["id"] in {"monitor", "processes", "quick-toggles"}} for module in MODULES},
        "alerts": dict.fromkeys(ALERT_RULES, True),
        "thresholds": {kind: rule["default"] for kind, rule in ALERT_RULES.items()},
        "warningMessages": {},
        "shelf": [],
        "scratchpad": "",
        "clipboard": [],
        "clipboardPins": [],
        "snippets": [],
        "speedtest": {},
        "layout": {},
        "quickToggles": {"idle": "unknown", "nightlight": "unknown"},
    }


def parse_alert_switch(value: object) -> bool | None:
    # Older versions of the set command saved strings instead of booleans.
    text = str(value).strip().lower()
    if text in {"true", "1", "on", "yes"}:
        return True
    if text in {"false", "0", "off", "no"}:
        return False
    return None


def parse_threshold(value: object) -> int | float | None:
    try:
        number = float(str(value))
    except ValueError:
        return None
    if not math.isfinite(number):
        return None
    return int(number) if number.is_integer() else number


def private_state_directory() -> Path:
    directory = STATE.parent
    directory.mkdir(mode=0o700, parents=True, exist_ok=True)
    mode = directory.lstat().st_mode
    if not stat.S_ISDIR(mode):
        raise OSError(f"Expected a state directory at {directory}")
    if stat.S_IMODE(mode) != 0o700:
        directory.chmod(0o700, follow_symlinks=False)
    return directory


def protect_existing_state_files() -> None:
    directory = private_state_directory()
    for path in (STATE, STATE.with_suffix(".tmp"), directory / "settings-export.json"):
        try:
            mode = path.lstat().st_mode
            if stat.S_ISREG(mode):
                if stat.S_IMODE(mode) != 0o600:
                    path.chmod(0o600, follow_symlinks=False)
            elif path == STATE:
                raise OSError(f"Expected a regular state file at {path}")
        except FileNotFoundError:
            continue


def read_state() -> dict:
    protect_existing_state_files()
    try:
        value = json.loads(STATE.read_text())
        base = defaults()
        base.update({key: value[key] for key in base.keys() if key in value})
        base["modules"] = {**defaults()["modules"], **value.get("modules", {})}
        for module in base["modules"].values():
            module.setdefault("installed", True)
        switches = base["alerts"] if isinstance(base["alerts"], dict) else {}
        thresholds = base["thresholds"] if isinstance(base["thresholds"], dict) else {}
        base["alerts"] = {}
        base["thresholds"] = {}
        # Keep finite values saved before the threshold editor imposed bounds.
        for kind, rule in ALERT_RULES.items():
            threshold = parse_threshold(thresholds.get(kind))
            base["alerts"][kind] = parse_alert_switch(switches.get(kind)) is not False
            base["thresholds"][kind] = rule["default"] if threshold is None else threshold
        if not isinstance(base["warningMessages"], dict):
            base["warningMessages"] = {}
        return base
    except (FileNotFoundError, json.JSONDecodeError, TypeError):
        return defaults()


def write_private_json(path: Path, value: dict) -> None:
    temporary_path = None
    try:
        with tempfile.NamedTemporaryFile(mode="w", encoding="utf-8", dir=path.parent,
                                         prefix=f".{path.name}-", delete=False) as stream:
            temporary_path = Path(stream.name)
            os.fchmod(stream.fileno(), 0o600)
            json.dump(value, stream, indent=2, sort_keys=True)
            stream.write("\n")
            stream.flush()
            os.fsync(stream.fileno())
        temporary_path.replace(path)
    finally:
        if temporary_path is not None:
            temporary_path.unlink(missing_ok=True)


@contextmanager
def state_lock():
    private_state_directory()
    # Lock a stable inode because each commit replaces state.json.
    fd = os.open(STATE.with_suffix(".lock"), os.O_CREAT | os.O_RDWR | os.O_NOFOLLOW, 0o600)
    try:
        os.fchmod(fd, 0o600)
        fcntl.flock(fd, fcntl.LOCK_EX)
        yield
    finally:
        os.close(fd)


@contextmanager
def edit_state():
    with state_lock():
        state = read_state()
        before = deepcopy(state)
        yield state
        if state != before:
            write_private_json(STATE, state)


_FAN_TEMP = {"at": 0.0, "value": None}


def fan_temperature() -> float | None:
    """Applesmc on this machine exposes no hwmon node, so the fan backend is
    the only local source for a CPU temperature. Cache it: the panel polls
    metrics every few seconds and the backend spawns a helper."""
    now = time.time()
    if now - _FAN_TEMP["at"] < 60:
        return _FAN_TEMP["value"]
    value = None
    status = fan_status()
    raw = status.get("cpu_temp") if isinstance(status, dict) else None
    try:
        value = float(raw) if raw is not None else None
    except (TypeError, ValueError):
        value = None
    _FAN_TEMP["at"] = now
    _FAN_TEMP["value"] = value
    return value


def temperatures() -> dict:
    values = []
    for root, _dirs, files in os.walk("/sys/class/hwmon"):
        for name in files:
            if name.startswith("temp") and name.endswith("_input"):
                try:
                    value = int(Path(root, name).read_text()) / 1000
                    if 0 < value < 150:
                        values.append(value)
                except (OSError, ValueError):
                    pass
    if not values:
        fallback = fan_temperature()
        if fallback is not None and 0 < fallback < 150:
            values.append(fallback)
    return {"current": round(max(values), 1) if values else None, "all": [round(v, 1) for v in values[:32]]}


def battery_state() -> dict:
    """Battery charge, state and draw. A desktop has none, and the panel hides it."""
    for node in sorted(Path("/sys/class/power_supply").glob("BAT*")):
        def read(name: str) -> str:
            try:
                return Path(node, name).read_text().strip()
            except OSError:
                return ""
        percent = None
        try:
            percent = int(read("capacity")) if read("capacity") else None
        except ValueError:
            percent = None
        power = None
        try:
            if read("power_now"):
                power = round(int(read("power_now")) / 1_000_000, 2)
            elif read("current_now") and read("voltage_now"):
                # No power_now on this battery: microamps times microvolts.
                power = round(int(read("current_now")) * int(read("voltage_now")) / 1e12, 2)
        except ValueError:
            power = None
        return {"present": True, "percent": percent, "status": read("status").lower() or "unknown", "power": power}
    return {"present": False, "percent": None, "status": "absent", "power": None}


def gpu_usage() -> int | None:
    """Busy percentage from the first DRM card that reports one (amdgpu)."""
    for busy in sorted(Path("/sys/class/drm").glob("card*/device/gpu_busy_percent")):
        try:
            return int(busy.read_text().strip())
        except (OSError, ValueError):
            continue
    return None


def cpu_times() -> tuple[int, int] | None:
    try:
        with Path("/proc/stat").open() as stats:
            fields = stats.readline().split()
        if fields[0] != "cpu" or len(fields) < 9:
            return None
        # Guest times are already included in user and nice.
        times = [int(value) for value in fields[1:9]]
        return sum(times), times[3] + times[4]
    except (OSError, ValueError, IndexError):
        return None


def network_counters() -> dict:
    counters = {"rx": 0, "tx": 0}
    try:
        for line in Path("/proc/net/dev").read_text().splitlines()[2:]:
            iface, data = line.split(":", 1)
            if iface.strip() == "lo":
                continue
            fields = data.split()
            counters["rx"] += int(fields[0])
            counters["tx"] += int(fields[8])
    except (OSError, ValueError, IndexError):
        pass
    return counters


def metrics() -> dict:
    state = read_state()
    start_cpu = cpu_times()
    sample_until = time.monotonic() + 0.2
    mem = {}
    try:
        for line in Path("/proc/meminfo").read_text().splitlines():
            key, value = line.split(":", 1)
            mem[key] = int(value.strip().split()[0])
    except (OSError, ValueError):
        pass
    total = mem.get("MemTotal", 0)
    available = mem.get("MemAvailable", 0)
    used = max(0, total - available)
    disk = shutil.disk_usage("/")
    temperature = temperatures()
    cores = os.cpu_count() or 1
    try:
        uptime = int(float(Path("/proc/uptime").read_text().split()[0]))
    except (OSError, ValueError, IndexError):
        uptime = 0
    memory_percent = round(used * 100 / total, 1) if total else None
    disk_percent = round(disk.used * 100 / disk.total, 1)
    cpu_percent = None
    if start_cpu is not None:
        time.sleep(max(0, sample_until - time.monotonic()))
        end_cpu = cpu_times()
        if end_cpu is not None:
            elapsed = end_cpu[0] - start_cpu[0]
            idle = end_cpu[1] - start_cpu[1]
            if elapsed > 0 and 0 <= idle <= elapsed:
                cpu_percent = round(100 * (elapsed - idle) / elapsed, 1)
    readings = {"cpu": cpu_percent, "temperature": temperature["current"],
                "memory": memory_percent, "disk": disk_percent}
    alerts = []
    for kind, rule in ALERT_RULES.items():
        value = readings[kind]
        threshold = state["thresholds"][kind]
        if not state["alerts"][kind] or value is None or value < threshold:
            continue
        unit = rule["unit"]
        message = state["warningMessages"].get(kind) or (
            f"{rule['label']} is {value:g}{unit}. The warning threshold is {threshold:g}{unit}."
        )
        alerts.append({"kind": kind, "value": value, "threshold": threshold, "message": message})
    return {
        "timestamp": int(time.time()),
        "cores": cores,
        "cpu_percent": cpu_percent,
        "uptime": uptime,
        "load": list(os.getloadavg()),
        "memory": {"used_kb": used, "total_kb": total, "percent": memory_percent},
        "disk": {"used": disk.used, "total": disk.total, "free": disk.free, "percent": disk_percent},
        "network": network_counters(),
        "temperature": temperature,
        "gpu": {"profile": "amd" if "session_restore=amd" in Path("/proc/cmdline").read_text() else "intel", "usage": gpu_usage()},
        "battery": battery_state(),
        "alerts": alerts,
    }


def windows() -> list:
    try:
        raw = subprocess.check_output(["hyprctl", "clients", "-j"], text=True, timeout=2)
        return json.loads(raw)
    except (OSError, subprocess.SubprocessError, json.JSONDecodeError):
        return []


def window_previews() -> list:
    rows = windows()
    preview_dir = Path("/tmp/vantage-previews")
    preview_dir.mkdir(mode=0o700, exist_ok=True)
    result = []
    for index, row in enumerate(rows[:12]):
        if not isinstance(row, dict):
            continue
        item = dict(row)
        coords = row.get("at") or []
        size = row.get("size") or []
        if row.get("hidden") or len(coords) < 2 or len(size) < 2:
            result.append(item)
            continue
        try:
            x, y, width, height = [int(value) for value in (coords[0], coords[1], size[0], size[1])]
            if width > 0 and height > 0:
                path = preview_dir / f"window-{index}.png"
                geometry = f"{x},{y} {width}x{height}"
                subprocess.run(["grim", "-g", geometry, str(path)], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=3, check=False)
                if path.exists():
                    item["preview"] = str(path)
        except (TypeError, ValueError, OSError, subprocess.SubprocessError):
            pass
        result.append(item)
    return result


def command_json(command: list[str]) -> object:
    try:
        raw = subprocess.check_output(command, text=True, stderr=subprocess.DEVNULL, timeout=3)
        return json.loads(raw)
    except (OSError, subprocess.SubprocessError, json.JSONDecodeError):
        return []


def processes() -> list:
    try:
        raw = subprocess.check_output(
            ["ps", "-eo", "pid=,%cpu=,%mem=,user=,comm=", "--sort=-%cpu"],
            text=True, stderr=subprocess.DEVNULL, timeout=2,
        )
    except (OSError, subprocess.SubprocessError):
        return []
    rows = []
    for line in raw.splitlines()[:80]:
        # comm comes last: a process name can hold spaces ("GUI Thread").
        try:
            pid, cpu, memory, user, name = line.split(None, 4)
            rows.append({"pid": int(pid), "name": name, "cpu": float(cpu), "memory": float(memory), "user": user})
        except ValueError:
            continue
    return rows


def audio() -> dict:
    return {"sinks": command_json(["pactl", "-f", "json", "list", "sinks"]),
            "sources": command_json(["pactl", "-f", "json", "list", "sources"]),
            "streams": command_json(["pactl", "-f", "json", "list", "sink-inputs"])}


def volume_percent(volume: object) -> int:
    """pactl reports per-channel levels as strings such as \\"100%\\"."""
    if not isinstance(volume, dict):
        return 0
    levels = []
    for value in volume.values():
        if not isinstance(value, dict):
            continue
        raw = str(value.get("value_percent", "0")).strip().rstrip("%")
        try:
            levels.append(float(raw))
        except ValueError:
            continue
    return round(sum(levels) / len(levels)) if levels else 0


def pactl_name(*args: str) -> str:
    try:
        return subprocess.check_output(["pactl", *args], text=True,
                                       stderr=subprocess.DEVNULL, timeout=2).strip()
    except (OSError, subprocess.SubprocessError):
        return ""


def audio_entry(device: dict, default: bool) -> dict:
    props = device.get("properties", {}) if isinstance(device.get("properties"), dict) else {}
    name = props.get("device.description") or device.get("description") or device.get("name") or "Device"
    return {"index": device.get("index"), "name": str(name)[:80],
            "volume": volume_percent(device.get("volume")),
            "muted": bool(device.get("mute", False)), "default": default}


def audio_data() -> dict:
    """Outputs, inputs, app streams and the default source, for the mixer."""
    payload = audio()
    sinks = [d for d in payload.get("sinks", []) if isinstance(d, dict)]
    sources = [d for d in payload.get("sources", []) if isinstance(d, dict)]
    default_sink = pactl_name("get-default-sink")
    default_source = pactl_name("get-default-source")
    outputs = [audio_entry(d, bool(default_sink) and d.get("name") == default_sink) for d in sinks]
    inputs = [audio_entry(d, bool(default_source) and d.get("name") == default_source) for d in sources]
    streams = []
    for stream in payload.get("streams", []):
        if not isinstance(stream, dict):
            continue
        props = stream.get("properties", {}) if isinstance(stream.get("properties"), dict) else {}
        name = props.get("application.name") or props.get("media.name") or "Audio stream"
        streams.append({"index": stream.get("index"), "name": str(name)[:80],
                        "volume": volume_percent(stream.get("volume")),
                        "muted": bool(stream.get("mute", False))})
    default_index = next((item["index"] for item in inputs if item["default"]), None)
    muted = "yes" in pactl_name("get-source-mute", "@DEFAULT_SOURCE@").lower()
    return {"outputs": outputs, "inputs": inputs, "streams": streams,
            "defaultInput": default_index, "muted": muted}


def backlight() -> dict:
    """The panel's brightness slider follows the real backlight device, not
    hyprctl's sdrBrightness (which stays 1.0 on this machine)."""
    try:
        raw = subprocess.check_output(["brightnessctl", "-m"], text=True,
                                      stderr=subprocess.DEVNULL, timeout=2).strip()
        device, _klass, _current, percent, _maximum = raw.split(",")
        return {"device": device, "percent": int(str(percent).rstrip("%"))}
    except (OSError, subprocess.SubprocessError, ValueError):
        return {}


def display_rows() -> list:
    result = []
    monitors = displays()
    light = backlight()
    for monitor in monitors if isinstance(monitors, list) else []:
        brightness = light.get("percent", round(float(monitor.get("sdrBrightness", 1.0)) * 100)) / 100
        result.append({"name": monitor.get("name", "display"), "description": monitor.get("description", ""),
                       "width": monitor.get("width"), "height": monitor.get("height"),
                       "brightness": brightness, "device": light.get("device", "")})
    return result


def displays() -> list:
    return command_json(["hyprctl", "monitors", "-j"])


def command_results(query: str, state: dict) -> dict:
    """Search local modules, windows, clipboard entries and processes."""
    needle = query.strip().lower()
    if not needle:
        return {"results": []}
    results = []
    for module in MODULES:
        haystack = " ".join(str(module.get(key, "")) for key in ("name", "category", "description")).lower()
        if needle in haystack:
            results.append({"kind": "module", "label": module["name"], "value": module["description"], "action": "open-module", "arg": module["id"]})
    for window in windows():
        label = str(window.get("class") or "window")
        title = str(window.get("title") or "untitled")
        if needle in f"{label} {title}".lower():
            results.append({"kind": "window", "label": label, "value": title, "action": "focus-window", "arg": str(window.get("address", ""))})
    for index, item in enumerate(state.get("clipboard", [])):
        if needle in str(item).lower():
            results.append({"kind": "clipboard", "label": "Clipboard", "value": str(item)[:160], "action": "copy", "arg": str(index)})
    for process in processes():
        label = f"{process.get('name', 'process')} ({process.get('pid', '')})"
        if needle in label.lower():
            results.append({"kind": "process", "label": label, "value": f"{process.get('cpu', 0)}% CPU · {process.get('memory', 0)}% MEM", "action": "kill", "arg": str(process.get('pid', ''))})
    return {"results": results[:24]}


def upstream_status(force: bool = False) -> dict:
    """Pinned-vs-live Vorssaint state, cached for an hour. The shell script owns
    the network call so an update checker and the panel read the same answer."""
    cached = {}
    try:
        cached = json.loads(UPSTREAM_CACHE.read_text())
    except (OSError, json.JSONDecodeError):
        cached = {}
    try:
        fresh = (time.time() - float(cached.get("checkedAt") or 0)) < 3600
    except (TypeError, ValueError):
        fresh = False
    if fresh and not force and not cached.get("error"):
        return cached
    try:
        result = subprocess.run([str(UPSTREAM_SCRIPT), "--json"], text=True,
                                capture_output=True, timeout=15, check=False)
        if result.returncode in (0, 10) and result.stdout.strip():
            return json.loads(result.stdout)
    except (OSError, subprocess.SubprocessError, json.JSONDecodeError):
        pass
    if cached:
        cached["stale"] = True
        return cached
    pinned = "unknown"
    try:
        pinned = json.loads(UPSTREAM_PIN.read_text()).get("pinned", {}).get("version", "unknown")
    except (OSError, json.JSONDecodeError):
        pass
    return {"pinned": pinned, "updateAvailable": False, "error": "check unavailable", "uiChanges": []}


def fan_status() -> dict:
    if FAN_BACKEND and FAN_BACKEND.exists():
        try:
            return json.loads(subprocess.check_output(["/usr/bin/python3", str(FAN_BACKEND), "status"], text=True, timeout=3))
        except (OSError, subprocess.SubprocessError, json.JSONDecodeError):
            pass
    return {"backend": "none", "mode": "firmware", "fans": [], "live": False}


def clipboard() -> dict:
    current = ""
    try:
        current = subprocess.check_output(["wl-paste", "--no-newline"], text=True, stderr=subprocess.DEVNULL, timeout=2)[:4000]
    except (OSError, subprocess.SubprocessError):
        pass
    with edit_state() as state:
        history = state["clipboard"]
        if current and (not history or history[0] != current):
            history.insert(0, current)
            del history[30:]
    return {"current": current, "history": history, "pins": state.get("clipboardPins", [])}


PLUGIN_DIR = Path(__file__).resolve().parent


def script_output(name: str, *args: str, timeout: float = 4) -> str:
    """Run one of the bin/ helpers read-only and return its stdout."""
    try:
        result = subprocess.run(
            [str(PLUGIN_DIR / "bin" / name), *args],
            capture_output=True, text=True, timeout=timeout, check=False,
        )
    except (OSError, subprocess.TimeoutExpired):
        return ""
    return result.stdout


def dns_presets() -> list[dict]:
    """The encrypted-DNS catalog, with the active preset flagged."""
    presets = []
    for line in script_output("dot-dns", "--list").splitlines():
        fields = line.split("\t")
        if len(fields) < 4:
            continue
        presets.append({
            "id": fields[0], "label": fields[1], "note": fields[2],
            "active": fields[3].strip() == "1",
        })
    return presets


def connection_identity() -> dict:
    """MAC the network sees, the current IP, and the MAC policy in force."""
    lines = script_output("net-identity", "--list").splitlines()
    fields = (lines[0] if lines else "").split("\t")
    fields += [""] * (4 - len(fields))
    return {"mode": fields[0], "mac": fields[1], "ip": fields[2], "iface": fields[3]}


def resolved_settings() -> dict:
    """The [Resolve] keys this machine is running with (readable without root)."""
    values = {}
    try:
        lines = Path("/etc/systemd/resolved.conf").read_text().splitlines()
    except OSError:
        return values
    for line in lines:
        stripped = line.strip()
        if not stripped or stripped.startswith("#") or "=" not in stripped:
            continue
        key, value = stripped.split("=", 1)
        values[key.strip()] = value.strip()
    return values


def dns_state(presets: list[dict], values: dict | None = None) -> str:
    """off = plain DNS, preset = one from the catalog, custom = other DoT.

    A missing or unreadable resolved.conf is unknown, never "off": the panel
    must not claim the link is unencrypted when it could not look.
    """
    if values is None:
        values = resolved_settings()
    if not values:
        return "unknown"
    if values.get("DNSOverTLS", "").lower() != "yes" or not values.get("DNS", ""):
        return "off"
    return "preset" if any(p.get("active") for p in presets) else "custom"


def wifi_status() -> dict:
    """Radio, link, signal, band and address of the Wi-Fi interface."""
    status = command_json(["omarchy-network-wifi", "status", "--json"])
    return status if isinstance(status, dict) else {}


def wifi_networks() -> list[dict]:
    """Read NetworkManager's cached list through Omarchy."""
    rows = command_json(["omarchy-network-wifi", "list", "--json"])
    return rows if isinstance(rows, list) else []


def network_details(state: dict) -> dict:
    presets = dns_presets()
    return {
        "speedtest": state.get("speedtest", {}),
        "traffic": network_counters(),
        "dns": presets,
        "activeDns": next((p["id"] for p in presets if p["active"]), ""),
        "dnsState": dns_state(presets),
        "dnsError": "" if presets else "DNS controls unavailable",
        "identity": connection_identity(),
    }


# Cache folders only: every path holds files the system rebuilds, so clearing
# one cannot lose a document. Trash and app state stay out of reach.
CLEANUP_TARGETS = [
    ("thumbnails", "Thumbnails", lambda: Path.home() / ".cache/thumbnails"),
    ("shaders", "Shader cache", lambda: Path.home() / ".cache/mesa_shader_cache"),
    ("fonts", "Font cache", lambda: Path.home() / ".cache/fontconfig"),
    ("pip", "Python cache", lambda: Path.home() / ".cache/pip"),
]

TRACKING_PARAMS = {"fbclid", "gclid", "igshid", "mc_eid", "ref", "ref_src", "si", "spm"}


def human_size(value: int) -> str:
    size = float(max(0, int(value)))
    for unit in ("B", "KB", "MB", "GB"):
        if size < 1024:
            return f"{int(size)} {unit}" if unit == "B" else f"{size:.1f} {unit}"
        size /= 1024
    return f"{size:.1f} TB"


def file_size(path: Path) -> int:
    try:
        return path.stat().st_size
    except OSError:
        return 0


def dir_size(path: Path) -> int:
    try:
        raw = subprocess.check_output(["du", "-sk", str(path)], text=True,
                                      stderr=subprocess.DEVNULL, timeout=4)
        return int(raw.split()[0]) * 1024
    except (OSError, subprocess.SubprocessError, ValueError, IndexError):
        return file_size(path)


def cleanup_targets() -> list[dict]:
    rows = []
    total = 0
    for target_id, label, resolve in CLEANUP_TARGETS:
        path = resolve()
        if not path.is_dir():
            continue
        size = dir_size(path)
        total += size
        rows.append({"id": target_id, "label": label, "path": str(path),
                     "size": size, "sizeText": human_size(size)})
    return rows


def clear_directory(path: Path) -> int:
    """Delete the contents of one cache folder, never the folder itself."""
    freed = 0
    try:
        children = list(path.iterdir())
    except OSError:
        return 0
    for child in children:
        size = dir_size(child) if child.is_dir() and not child.is_symlink() else file_size(child)
        try:
            if child.is_dir() and not child.is_symlink():
                shutil.rmtree(child)
            else:
                child.unlink()
            freed += size
        except OSError:
            continue
    return freed


def ports_data() -> list[dict]:
    try:
        raw = subprocess.check_output(["ss", "-tulpnH"], text=True,
                                      stderr=subprocess.DEVNULL, timeout=3)
    except (OSError, subprocess.SubprocessError):
        return []
    rows = []
    for line in raw.splitlines():
        fields = line.split()
        if len(fields) < 5:
            continue
        proto, local = fields[0], fields[4]
        _address, _, port = local.rpartition(":")
        try:
            number = int(port)
        except ValueError:
            continue
        process, pid = "", 0
        procinfo = next((field for field in fields[5:] if field.startswith("users:")), "")
        if procinfo:
            quoted = procinfo.split('"')
            if len(quoted) > 1:
                process = quoted[1]
            match = re.search(r"pid=(\d+)", procinfo)
            if match:
                pid = int(match.group(1))
        rows.append({"port": number, "proto": proto, "process": process,
                     "pid": pid, "address": local.rpartition(":")[0].strip("[]")})
    rows.sort(key=lambda row: (row["port"], row["proto"]))
    return rows


def apps_data() -> dict:
    grouped: dict[str, list[str]] = {}
    for window in windows():
        if not isinstance(window, dict):
            continue
        label = str(window.get("class") or window.get("title") or "app")
        grouped.setdefault(label, []).append(str(window.get("address", "")))
    items = [{"class": name, "count": len(addresses), "addresses": addresses}
             for name, addresses in grouped.items()]
    items.sort(key=lambda item: (-item["count"], item["class"].lower()))
    return {"items": items}


def input_state() -> dict:
    if not shutil.which("hyprctl"):
        return {"accel": True, "natural": False, "available": False}

    def value(payload: object) -> str:
        return str(payload.get("str", "")) if isinstance(payload, dict) else ""

    profile = command_json(["hyprctl", "-j", "getoption", "input:accel_profile"])
    natural = command_json(["hyprctl", "-j", "getoption", "input:natural_scroll"])
    return {"accel": value(profile) != "flat", "natural": value(natural) == "true", "available": True}


def strip_tracking(url: str) -> str:
    parts = urlsplit(url)
    if not parts.query:
        return url
    kept = [(key, value) for key, value in parse_qsl(parts.query, keep_blank_values=True)
            if not key.startswith("utm_") and key not in TRACKING_PARAMS]
    return urlunsplit((parts.scheme, parts.netloc, parts.path, urlencode(kept), parts.fragment))


def shelf_revision(items: list) -> str:
    return sha256(json.dumps(items).encode()).hexdigest()


def module_data(module: str, state: dict) -> object:
    if module == "monitor":
        return metrics()
    if module == "processes":
        return processes()
    if module == "pods":
        return command_json(["podman", "ps", "-a", "--format", "json"])
    if module == "switcher":
        return {"windows": window_previews()}
    if module == "window-layout":
        return {"layouts": ["left", "right", "up", "down", "maximize"], "windows": windows(),
                "saved": state.get("layout", {})}
    if module == "dock":
        return {"status": "Hyprland dock integration", "windows": windows()}
    if module == "command-bar":
        return {"commands": ["Search modules, windows, clipboard and processes"]}
    if module == "settings":
        return {"thresholds": state.get("thresholds", {}), "alerts": state.get("alerts", {}),
                "warningMessages": state.get("warningMessages", {}),
                "onboardingComplete": state.get("onboardingComplete", False),
                "upstream": upstream_status()}
    if module == "display":
        return display_rows()
    if module == "fan":
        return fan_status()
    if module == "audio":
        return audio_data()
    if module == "clipboard":
        return clipboard()
    if module == "shelf":
        items = state["shelf"]
        return {"items": items, "revision": shelf_revision(items),
                "scratchpad": str(state.get("scratchpad", ""))}
    if module == "network":
        wifi = wifi_status()
        return {**network_details(state), "wifi": wifi,
                "wifiError": "" if wifi else "Wi-Fi controls unavailable",
                "networks": wifi_networks() if wifi.get("radio") == "on" else []}
    if module == "network-details":
        return network_details(state)
    if module == "snippets":
        items = [item if isinstance(item, dict) else {"label": str(item)[:40], "text": str(item)}
                 for item in state.get("snippets", [])]
        return {"items": items, "max": 20}
    if module == "cleanup":
        targets = cleanup_targets()
        return {"targets": targets,
                "totalText": human_size(sum(target["size"] for target in targets))}
    if module == "ports":
        return {"items": ports_data()}
    if module == "apps":
        return apps_data()
    if module == "input":
        return input_state()
    if module == "quick-toggles":
        return {"toggles": [
            {"id": "idle", "label": "Keep awake", "value": state.get("quickToggles", {}).get("idle", "unknown")},
            {"id": "lock", "label": "Lock screen", "value": "ready"},
        ]}
    return state.get("quickToggles", {})


SESSION_RESTORE = Path.home() / ".local/bin/omarchy-session-restore"
GPU_HELPER = "/usr/local/bin/omarchy-gpu-profile"


def current_gpu_profile() -> str:
    try:
        cmdline = Path("/proc/cmdline").read_text()
    except OSError:
        cmdline = ""
    return "amd" if "session_restore=amd" in cmdline else "intel"


def reboot_into_gpu_profile(target: str) -> None:
    if target not in {"amd", "intel"} or current_gpu_profile() == target:
        return
    # Snapshot the open windows so the session-restore unit reopens them after
    # login. It reads the session_restore= value from the new boot profile.
    try:
        subprocess.run([str(SESSION_RESTORE), "once"], check=False, timeout=8)
    except (OSError, subprocess.SubprocessError):
        pass
    result = subprocess.run(
        ["/usr/bin/sudo", "-n", GPU_HELPER, target],
        check=False, timeout=20,
    )
    if result.returncode != 0:
        subprocess.run(
            ["omarchy-notification-send", "-u", "critical", "Reboot failed",
             "The GPU profile did not change. Check the boot entry and the helper."],
            check=False, timeout=5,
        )


def perform_action(name: str, args: list[str]) -> dict:
    if name == "set-warning" and len(args) >= 2:
        kind, message = args[0], " ".join(args[1:])
        with edit_state() as state:
            state["warningMessages"][kind] = message
        return {"ok": True, "warning": message}
    elif name == "shelf-add" and args:
        item = " ".join(args)[:4000]
        with edit_state() as state:
            state["shelf"].insert(0, item)
            del state["shelf"][50:]
        return {"ok": True, "items": state["shelf"]}
    elif name == "shelf-remove" and args:
        index = int(args[0])
        with edit_state() as state:
            items = state["shelf"]
            if len(args) > 1 and args[1] != shelf_revision(items):
                return {"ok": False, "error": "Shelf changed", "items": items}
            if 0 <= index < len(items):
                items.pop(index)
        return {"ok": True, "items": state["shelf"]}
    elif name == "shelf-add-items" and args:
        with edit_state() as state:
            for arg in reversed(args):
                item = str(arg)[:4000]
                if item:
                    state["shelf"].insert(0, item)
            del state["shelf"][50:]
        return {"ok": True, "items": state["shelf"]}
    elif name == "shelf-copy" and args:
        try:
            item = str(read_state()["shelf"][int(args[0])])
        except (ValueError, IndexError):
            return {"ok": False, "error": "no such item"}
        subprocess.run(["wl-copy"], input=item, text=True, check=False, timeout=3,
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        return {"ok": True}
    elif name == "scratchpad-save":
        text = args[0] if len(args) == 1 else " ".join(args)
        text = text[:100000]
        with edit_state() as state:
            state["scratchpad"] = text
        return {"ok": True, "length": len(text)}
    elif name == "scratchpad-copy":
        text = (args[0] if len(args) == 1 else " ".join(args))[:100000]
        with edit_state() as state:
            state["scratchpad"] = text
        if text:
            subprocess.run(["wl-copy"], input=text, text=True, check=False, timeout=3,
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        return {"ok": True, "length": len(text)}
    elif name == "shelf-add-current":
        try:
            item = subprocess.check_output(["wl-paste", "--no-newline"], text=True, stderr=subprocess.DEVNULL, timeout=2)[:4000]
        except (OSError, subprocess.SubprocessError):
            item = ""
        with edit_state() as state:
            if item:
                state["shelf"].insert(0, item)
                del state["shelf"][50:]
        return {"ok": True, "items": state["shelf"]}
    elif name == "gpu-profile" and args:
        reboot_into_gpu_profile(args[0])
    elif name == "kill" and args:
        try:
            os.kill(int(args[0]), 15)
        except (ValueError, OSError):
            pass
    elif name == "open-router":
        gateway = wifi_status().get("gateway")
        if gateway:
            subprocess.run(["xdg-open", f"http://{gateway}"], check=False, timeout=5)
    elif name == "open-upstream":
        repo = "https://github.com/vorssaint/vorssaint-utils"
        try:
            repo = json.loads(UPSTREAM_PIN.read_text()).get("repo") or repo
        except (OSError, json.JSONDecodeError):
            pass
        subprocess.run(["xdg-open", repo], check=False, timeout=5)
    elif name == "focus-window" and args:
        subprocess.run(["hyprctl", "dispatch", "focuswindow", f"address:{args[0]}"], check=False, timeout=2)
    elif name == "copy" and args:
        history = read_state()["clipboard"]
        if 0 <= int(args[0]) < len(history):
            subprocess.run(["wl-copy"], input=history[int(args[0])], text=True, check=False, timeout=2)
    elif name == "copy-pin" and args:
        pins = read_state()["clipboardPins"]
        try:
            index = int(args[0])
        except ValueError:
            index = -1
        if 0 <= index < len(pins):
            subprocess.run(["wl-copy"], input=str(pins[index]), text=True, check=False,
                           timeout=2, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            return {"ok": True}
        return {"ok": False, "error": "no such pin"}
    elif name == "pod" and len(args) >= 2:
        subprocess.run(["podman", args[1], args[0]], check=False, timeout=8)
    elif name == "fan" and args and FAN_BACKEND:
        subprocess.run(["/usr/bin/python3", str(FAN_BACKEND), "set-mode", args[0]], check=False, timeout=3)
    elif name == "brightness" and args:
        subprocess.run(["brightnessctl", "set", args[0]], check=False, timeout=3)
    elif name == "volume" and args:
        try:
            percent = max(0, min(150, int(args[0])))
        except ValueError:
            percent = 0
        subprocess.run(["pactl", "set-sink-volume", "@DEFAULT_SINK@", f"{percent}%"], check=False, timeout=3)
    elif name == "volume-stream" and len(args) >= 2:
        try:
            index = str(int(args[0]))
            percent = max(0, min(150, int(args[1])))
            subprocess.run(["pactl", "set-sink-input-volume", index, f"{percent}%"], check=False, timeout=3)
        except ValueError:
            pass
    elif name == "mute-stream" and args:
        try:
            subprocess.run(["pactl", "set-sink-input-mute", str(int(args[0])), "toggle"], check=False, timeout=3)
        except ValueError:
            pass
    elif name == "display-brightness" and len(args) >= 2:
        try:
            percent = max(1, min(200, int(args[1])))
        except ValueError:
            percent = 0
        if percent:
            # The panel sends the monitor name (eDP-1); the brightness device is
            # gmux_backlight, so resolve the real device and let brightnessctl
            # fall back to its class default if that name is not present.
            device = backlight().get("device") or args[0]
            result = subprocess.run(["brightnessctl", "-d", device, "set", f"{percent}%"],
                                    check=False, timeout=3)
            if result.returncode != 0:
                subprocess.run(["brightnessctl", "--class=backlight", "set", f"{percent}%"],
                               check=False, timeout=3)
    elif name == "layout" and len(args) >= 2:
        layout, address = args[0], args[1]
        if layout in {"left", "right", "up", "down"}:
            subprocess.run(["hyprctl", "dispatch", "focuswindow", f"address:{address}"], check=False, timeout=2)
            subprocess.run(["hyprctl", "dispatch", "movewindow", layout], check=False, timeout=2)
        elif layout == "maximize":
            subprocess.run(["hyprctl", "dispatch", "fullscreenstate", "1", "2"], check=False, timeout=2)
    elif name == "toggle-idle":
        subprocess.run(["omarchy", "toggle", "idle"], check=False, timeout=5)
    elif name == "quick-toggle" and args:
        if args[0] == "idle":
            subprocess.run(["omarchy", "toggle", "idle"], check=False, timeout=5)
            with edit_state() as state:
                state["quickToggles"]["idle"] = "toggled"
        elif args[0] == "lock":
            subprocess.run(["loginctl", "lock-session"], check=False, timeout=5)
        elif args[0] == "trash":
            subprocess.run(["gio", "trash", "--empty"], check=False, timeout=15)
    elif name == "mic-mute":
        subprocess.run(["pactl", "set-source-mute", "@DEFAULT_SOURCE@", "toggle"], check=False, timeout=3)
        muted = "yes" in pactl_name("get-source-mute", "@DEFAULT_SOURCE@").lower()
        return {"ok": True, "muted": muted}
    elif name == "mic-default" and args:
        try:
            subprocess.run(["pactl", "set-default-source", str(int(args[0]))], check=False, timeout=3)
        except ValueError:
            return {"ok": False, "error": "bad index"}
        return {"ok": True}
    elif name == "output-default" and args:
        try:
            subprocess.run(["pactl", "set-default-sink", str(int(args[0]))], check=False, timeout=3)
        except ValueError:
            return {"ok": False, "error": "bad index"}
        return {"ok": True}
    elif name == "volume-source" and len(args) >= 2:
        try:
            index = str(int(args[0]))
            percent = max(0, min(150, int(args[1])))
        except ValueError:
            return {"ok": False, "error": "bad value"}
        subprocess.run(["pactl", "set-source-volume", index, f"{percent}%"], check=False, timeout=3)
        return {"ok": True}
    elif name == "speedtest":
        started = time.time()
        try:
            raw = subprocess.check_output([
                "curl", "-fsS", "-o", "/dev/null", "-w", "%{speed_download}", "--max-time", "30",
                "https://speed.cloudflare.com/__down?bytes=10000000",
            ], text=True, stderr=subprocess.DEVNULL, timeout=40)
            mbps = round(float(raw.strip()) * 8 / 1_000_000, 1)
        except (OSError, subprocess.SubprocessError, ValueError):
            return {"ok": False, "error": "speed test failed"}
        with edit_state() as state:
            state["speedtest"] = {"mbps": mbps, "at": int(time.time())}
        return {"ok": True, "mbps": mbps, "seconds": round(time.time() - started, 1)}
    elif name == "snippet-copy" and args:
        try:
            item = read_state()["snippets"][int(args[0])]
        except (ValueError, IndexError):
            return {"ok": False, "error": "no such snippet"}
        text = item.get("text", "") if isinstance(item, dict) else str(item)
        # wl-copy stays alive as the clipboard owner: detach its pipes so the
        # panel's action process can end and the list can refresh.
        subprocess.run(["wl-copy"], input=str(text), text=True, check=False, timeout=3,
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        return {"ok": True}
    elif name == "snippet-remove" and args:
        with edit_state() as state:
            try:
                state["snippets"].pop(int(args[0]))
            except (ValueError, IndexError):
                return {"ok": False, "error": "no such snippet"}
        return {"ok": True, "items": state.get("snippets", [])}
    elif name == "snippet-add" and len(args) >= 2:
        with edit_state() as state:
            items = state["snippets"]
            items.append({"label": args[0][:60], "text": " ".join(args[1:])[:4000]})
            del items[:-20]
        return {"ok": True, "items": items}
    elif name == "clean" and args:
        target = next((row for row in cleanup_targets() if row["id"] == args[0]), None)
        if not target:
            return {"ok": False, "error": "unknown target"}
        freed = clear_directory(Path(target["path"]))
        return {"ok": True, "freed": freed, "freedText": human_size(freed)}
    elif name == "port-kill" and args:
        try:
            os.kill(int(args[0]), 15)
        except (ValueError, OSError):
            return {"ok": False, "error": "cannot stop that process"}
        return {"ok": True}
    elif name == "quit-app" and args:
        closed = 0
        for window in windows():
            if isinstance(window, dict) and str(window.get("class", "")) == args[0]:
                subprocess.run(["hyprctl", "dispatch", "closewindow",
                                f"address:{window.get('address', '')}"], check=False, timeout=2)
                closed += 1
        return {"ok": closed > 0, "closed": closed}
    elif name == "quit-all-apps":
        closed = 0
        for window in windows():
            if isinstance(window, dict) and window.get("address"):
                subprocess.run(["hyprctl", "dispatch", "closewindow",
                                f"address:{window.get('address')}"], check=False, timeout=2)
                closed += 1
        return {"ok": True, "closed": closed}
    elif name == "input-toggle" and args:
        if not shutil.which("hyprctl"):
            return {"ok": False, "error": "hyprctl not found"}
        current = input_state()
        if args[0] == "accel":
            value = "adaptive" if current["accel"] else "flat"
            subprocess.run(["hyprctl", "keyword", "input:accel_profile", value], check=False, timeout=2)
            return {"ok": True, "value": value != "flat", "accel": value != "flat"}
        if args[0] == "natural":
            value = "false" if current["natural"] else "true"
            subprocess.run(["hyprctl", "keyword", "input:natural_scroll", value], check=False, timeout=2)
            return {"ok": True, "value": value == "true", "natural": value == "true"}
        return {"ok": False, "error": "unknown setting"}
    elif name == "settings-export":
        if args and args != ["--include-personal-data"]:
            return {"ok": False, "error": "Expected --include-personal-data"}
        keys = ("thresholds", "alerts", "warningMessages", "modules")
        if args:
            keys += ("snippets", "clipboardPins")
        path = STATE.parent / "settings-export.json"
        with state_lock():
            state = read_state()
            write_private_json(path, {key: state[key] for key in keys})
        return {"ok": True, "path": str(path)}
    elif name == "layout-save":
        saved = []
        for window in windows():
            if not isinstance(window, dict) or window.get("hidden"):
                continue
            at = window.get("at") or []
            size = window.get("size") or []
            if len(at) < 2 or len(size) < 2:
                continue
            saved.append({"class": str(window.get("class", "")),
                          "address": str(window.get("address", "")),
                          "x": int(at[0]), "y": int(at[1]),
                          "w": int(size[0]), "h": int(size[1])})
        with edit_state() as state:
            state["layout"] = {"at": int(time.time()), "windows": saved}
        return {"ok": True, "count": len(saved)}
    elif name == "layout-restore":
        saved = (read_state()["layout"] or {}).get("windows", [])
        live = {str(window.get("address", "")): window for window in windows() if isinstance(window, dict)}
        restored = 0
        for item in saved:
            if not isinstance(item, dict):
                continue
            address = str(item.get("address", ""))
            if address not in live:
                address = next((key for key, window in live.items()
                                if str(window.get("class", "")) == item.get("class")), "")
            if not address:
                continue
            subprocess.run(["hyprctl", "dispatch", "focuswindow", f"address:{address}"], check=False, timeout=2)
            subprocess.run(["hyprctl", "dispatch", "movewindowpixel", "exact",
                            f"{item.get('x')} {item.get('y')},address:{address}"], check=False, timeout=2)
            subprocess.run(["hyprctl", "dispatch", "resizeactive", "exact",
                            f"{item.get('w')} {item.get('h')}"], check=False, timeout=2)
            restored += 1
        return {"ok": restored > 0, "restored": restored}
    elif name == "clipboard-pin" and args:
        with edit_state() as state:
            try:
                item = state["clipboard"][int(args[0])]
            except (ValueError, IndexError):
                return {"ok": False, "error": "no such entry"}
            pins = state["clipboardPins"]
            if item not in pins:
                pins.insert(0, str(item)[:4000])
                del pins[20:]
        return {"ok": True, "pins": pins}
    elif name == "clipboard-clear":
        with edit_state() as state:
            state["clipboard"] = []
        return {"ok": True}
    elif name == "clean-url":
        try:
            text = subprocess.check_output(["wl-paste", "--no-newline"], text=True,
                                           stderr=subprocess.DEVNULL, timeout=2).strip()
        except (OSError, subprocess.SubprocessError):
            return {"ok": False, "error": "clipboard is empty"}
        cleaned = strip_tracking(text)
        if cleaned:
            subprocess.run(["wl-copy"], input=cleaned, text=True, check=False, timeout=3,
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        return {"ok": bool(cleaned), "text": cleaned}
    elif name == "shelf-open" and args:
        try:
            item = str(read_state()["shelf"][int(args[0])]).strip()
        except (ValueError, IndexError):
            return {"ok": False, "error": "no such item"}
        if not item.startswith(("http://", "https://", "/", "file://", "~/")):
            return {"ok": False, "error": "not a path or link"}
        target = item if item.startswith(("http://", "https://", "file://")) else os.path.expanduser(item)
        subprocess.run(["xdg-open", target], check=False, timeout=5)
        return {"ok": True}
    elif name == "shelf-clear":
        with edit_state() as state:
            state["shelf"] = []
        return {"ok": True}


def main() -> int:
    action = sys.argv[1] if len(sys.argv) > 1 else "state"
    if action == "state":
        print(json.dumps({"state": read_state(), "modules": MODULES, "alertRules": ALERT_RULES}))
    elif action == "metrics":
        print(json.dumps(metrics()))
    elif action == "upstream":
        print(json.dumps(upstream_status(force="--force" in sys.argv[2:])))
    elif action == "windows":
        print(json.dumps(windows()))
    elif action == "data" and len(sys.argv) > 2:
        print(json.dumps(module_data(sys.argv[2], read_state())))
    elif action == "search" and len(sys.argv) > 2:
        print(json.dumps(command_results(" ".join(sys.argv[2:]), read_state())))
    elif action == "action" and len(sys.argv) > 2:
        result = perform_action(sys.argv[2], sys.argv[3:])
        print(json.dumps(result))
    elif action == "toggle" and len(sys.argv) > 2:
        module = sys.argv[2]
        with edit_state() as state:
            if module in state["modules"]:
                state["modules"][module]["enabled"] = not state["modules"][module].get("enabled", True)
        print(json.dumps(state))
    elif action == "favorite" and len(sys.argv) > 2:
        module = sys.argv[2]
        with edit_state() as state:
            if module in state["modules"]:
                state["modules"][module]["favorite"] = not state["modules"][module].get("favorite", False)
        print(json.dumps(state))
    elif action == "lifecycle" and len(sys.argv) > 3:
        module, operation = sys.argv[2:4]
        with edit_state() as state:
            if module in state["modules"] and operation in {"install", "remove"}:
                state["modules"][module]["installed"] = operation == "install"
                if operation == "remove":
                    state["modules"][module]["enabled"] = False
        print(json.dumps(state))
    elif action == "onboard":
        with edit_state() as state:
            state["onboardingComplete"] = True
        print(json.dumps(state))
    elif action == "set" and len(sys.argv) > 4:
        section, key, value = sys.argv[2:5]
        if section in {"alerts", "thresholds"}:
            if key not in ALERT_RULES:
                print(json.dumps({"ok": False, "error": f"Unknown warning: {key}"}))
                return 2
            if section == "alerts":
                value = parse_alert_switch(value)
            else:
                value = parse_threshold(value)
                if value is not None and not 0 <= value <= ALERT_RULES[key]["maximum"]:
                    value = None
            if value is None:
                print(json.dumps({"ok": False, "error": "Invalid warning setting"}))
                return 2
        with edit_state() as state:
            if section not in state or not isinstance(state[section], dict):
                print(json.dumps({"ok": False, "error": f"unknown section: {section}"}))
                return 2
            state[section][key] = value
        print(json.dumps(state))
    elif action == "set-warning" and len(sys.argv) > 4:
        print(json.dumps(perform_action("set-warning", sys.argv[2:])))
    else:
        print(json.dumps({"ok": False, "error": "unknown action"}))
        return 2
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
