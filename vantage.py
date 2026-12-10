#!/usr/bin/env python3
"""Local state and telemetry service for the Vantage Omarchy suite."""
from __future__ import annotations

import json
import os
import shutil
import subprocess
import sys
import time
from pathlib import Path

STATE = Path.home() / ".local/state/omarchy/vantage/state.json"
TMP = STATE.with_suffix(".tmp")
UPSTREAM_CACHE = STATE.parent / "upstream-check.json"
UPSTREAM_PIN = Path(__file__).resolve().parent / "upstream.json"
UPSTREAM_SCRIPT = Path(__file__).resolve().parent / "bin/check-upstream"
FAN_BACKEND = next(Path.home().glob(".local/share/omarchy/vorssaint-migration-backup-*/ken.fanctl/fanctl.py"), None)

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
]


def defaults() -> dict:
    return {
        "version": 1,
        "onboardingComplete": False,
        "compact": False,
        "activeCategory": "All",
        "modules": {module["id"]: {"enabled": True, "installed": True, "favorite": module["id"] in {"monitor", "processes", "quick-toggles"}} for module in MODULES},
        "alerts": {"cpu": True, "temperature": True, "memory": True, "disk": True},
        "thresholds": {"cpu": 90, "temperature": 85, "memory": 90, "disk": 90},
        "warningMessages": {},
        "shelf": [],
        "clipboard": [],
        "quickToggles": {"idle": "unknown", "nightlight": "unknown"},
    }


def read_state() -> dict:
    try:
        value = json.loads(STATE.read_text())
        base = defaults()
        base.update({key: value[key] for key in base.keys() if key in value})
        base["modules"] = {**defaults()["modules"], **value.get("modules", {})}
        for module in base["modules"].values():
            module.setdefault("installed", True)
        return base
    except (OSError, json.JSONDecodeError, TypeError):
        return defaults()


def write_state(value: dict) -> None:
    STATE.parent.mkdir(parents=True, exist_ok=True)
    TMP.write_text(json.dumps(value, indent=2, sort_keys=True) + "\n")
    os.replace(TMP, STATE)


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


def metrics() -> dict:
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
    net = {"rx": 0, "tx": 0}
    try:
        for line in Path("/proc/net/dev").read_text().splitlines()[2:]:
            iface, data = line.split(":", 1)
            if iface.strip() == "lo":
                continue
            fields = data.split()
            net["rx"] += int(fields[0])
            net["tx"] += int(fields[8])
    except (OSError, ValueError, IndexError):
        pass
    disk = shutil.disk_usage("/")
    temperature = temperatures()
    threshold_state = read_state().get("thresholds", {})
    warnings = read_state().get("warningMessages", {})
    cores = os.cpu_count() or 1
    load1 = os.getloadavg()[0]
    cpu_percent = round((load1 / cores) * 100, 1)
    try:
        uptime = int(float(Path("/proc/uptime").read_text().split()[0]))
    except (OSError, ValueError, IndexError):
        uptime = 0
    memory_percent = round(used * 100 / total, 1) if total else None
    disk_percent = round(disk.used * 100 / disk.total, 1)
    alerts = []
    if cpu_percent >= float(threshold_state.get("cpu", 90)):
        msg = warnings.get("cpu", "CPU usage {value}% exceeds threshold {threshold}%".format(value=cpu_percent, threshold=threshold_state.get("cpu", 90)))
        alerts.append({"kind": "cpu", "value": cpu_percent, "threshold": threshold_state.get("cpu", 90), "message": msg})
    if memory_percent is not None and memory_percent >= float(threshold_state.get("memory", 90)):
        msg = warnings.get("memory", "Memory usage {value}% exceeds threshold {threshold}%".format(value=memory_percent, threshold=threshold_state.get("memory", 90)))
        alerts.append({"kind": "memory", "value": memory_percent, "threshold": threshold_state.get("memory", 90), "message": msg})
    if disk_percent >= float(threshold_state.get("disk", 90)):
        msg = warnings.get("disk", "Disk usage {value}% exceeds threshold {threshold}%".format(value=disk_percent, threshold=threshold_state.get("disk", 90)))
        alerts.append({"kind": "disk", "value": disk_percent, "threshold": threshold_state.get("disk", 90), "message": msg})
    if temperature["current"] is not None and temperature["current"] >= float(threshold_state.get("temperature", 85)):
        msg = warnings.get("temperature", "Temperature {value}°C exceeds threshold {threshold}°C".format(value=temperature["current"], threshold=threshold_state.get("temperature", 85)))
        alerts.append({"kind": "temperature", "value": temperature["current"], "threshold": threshold_state.get("temperature", 85), "message": msg})
    return {
        "timestamp": int(time.time()),
        "cores": cores,
        "cpu_percent": cpu_percent,
        "uptime": uptime,
        "load": list(os.getloadavg()),
        "memory": {"used_kb": used, "total_kb": total, "percent": memory_percent},
        "disk": {"used": disk.used, "total": disk.total, "free": disk.free, "percent": disk_percent},
        "network": net,
        "temperature": temperature,
        "gpu": {"profile": "amd" if "session_restore=amd" in Path("/proc/cmdline").read_text() else "intel"},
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
            ["ps", "-eo", "pid=,comm=,%cpu=,%mem=,user=", "--sort=-%cpu"],
            text=True, stderr=subprocess.DEVNULL, timeout=2,
        )
        rows = []
        for line in raw.splitlines()[:80]:
            parts = line.split(None, 4)
            if len(parts) == 5:
                rows.append({"pid": int(parts[0]), "name": parts[1], "cpu": float(parts[2]), "memory": float(parts[3]), "user": parts[4]})
        return rows
    except (OSError, subprocess.SubprocessError, ValueError):
        return []


def audio() -> dict:
    return {"sinks": command_json(["pactl", "-f", "json", "list", "sinks"]),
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


def audio_rows() -> list:
    rows = []
    payload = audio()
    for stream in payload.get("streams", []):
        if not isinstance(stream, dict):
            continue
        props = stream.get("properties", {}) if isinstance(stream.get("properties"), dict) else {}
        name = props.get("application.name") or props.get("media.name") or "Audio stream"
        rows.append({"index": stream.get("index"), "name": str(name)[:80], "volume": volume_percent(stream.get("volume")), "muted": bool(stream.get("mute", False))})
    if not rows:
        # No app streams playing: the default output is still worth a slider,
        # which is what the upstream mixer shows at rest.
        for sink in payload.get("sinks", []):
            if not isinstance(sink, dict):
                continue
            props = sink.get("properties", {}) if isinstance(sink.get("properties"), dict) else {}
            name = props.get("device.description") or sink.get("description") or sink.get("name") or "Output"
            rows.append({"index": sink.get("index"), "name": str(name)[:80], "volume": volume_percent(sink.get("volume")), "muted": bool(sink.get("mute", False)), "sink": True})
            break
    return rows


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


def clipboard(state: dict) -> dict:
    current = ""
    try:
        current = subprocess.check_output(["wl-paste", "--no-newline"], text=True, stderr=subprocess.DEVNULL, timeout=2)[:4000]
    except (OSError, subprocess.SubprocessError):
        pass
    history = state.setdefault("clipboard", [])
    if current and (not history or history[0] != current):
        history.insert(0, current)
        del history[30:]
        write_state(state)
    return {"current": current, "history": history}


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
    """Nearby networks, connected first, then strongest first."""
    rows = command_json(["omarchy-network-wifi", "list", "--json"])
    if not isinstance(rows, list):
        return []
    networks = []
    for row in rows:
        if not isinstance(row, dict):
            continue
        ssid = str(row.get("ssid") or "").strip()
        if not ssid:
            continue
        networks.append({
            "ssid": ssid,
            "signal": int(row.get("signal") or 0),
            "security": str(row.get("security") or ""),
            "bands": [str(band) for band in (row.get("bands") or [])],
            "connected": row.get("connected") is True,
            "known": row.get("known") is True,
        })
    networks.sort(key=lambda net: (not net["connected"], -net["signal"]))
    return networks[:10]


def network_data() -> dict:
    presets = dns_presets()
    identity = connection_identity()
    wifi = wifi_status()
    return {
        "traffic": metrics().get("network", {}),
        "wifi": wifi,
        "wifiError": "" if wifi else "Wi-Fi controls unavailable",
        "networks": wifi_networks(),
        "dns": presets,
        "activeDns": next((p["id"] for p in presets if p["active"]), ""),
        "dnsState": dns_state(presets),
        "dnsError": "" if presets else "DNS controls unavailable",
        "identity": identity,
    }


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
        return {"layouts": ["left", "right", "up", "down", "maximize"], "windows": windows()}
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
        return audio_rows()
    if module == "clipboard":
        return clipboard(state)
    if module == "shelf":
        return {"items": state.get("shelf", [])}
    if module == "network":
        return network_data()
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


def perform_action(name: str, args: list[str], state: dict) -> dict:
    if name == "set-warning" and len(args) >= 2:
        kind, message = args[0], " ".join(args[1:])
        warnings = state.setdefault("warningMessages", {})
        warnings[kind] = message
        write_state(state)
        return {"ok": True, "warning": warnings.get(kind)}
    elif name == "shelf-add" and args:
        item = " ".join(args)[:4000]
        state.setdefault("shelf", []).insert(0, item)
        state["shelf"] = state["shelf"][:50]
        write_state(state)
        return {"ok": True, "items": state["shelf"]}
    elif name == "shelf-remove" and args:
        items = state.setdefault("shelf", [])
        index = int(args[0])
        if 0 <= index < len(items):
            items.pop(index)
            write_state(state)
        return {"ok": True, "items": state["shelf"]}
    elif name == "shelf-add-current":
        try:
            item = subprocess.check_output(["wl-paste", "--no-newline"], text=True, stderr=subprocess.DEVNULL, timeout=2)[:4000]
        except (OSError, subprocess.SubprocessError):
            item = ""
        if item:
            state.setdefault("shelf", []).insert(0, item)
            state["shelf"] = state["shelf"][:50]
            write_state(state)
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
        history = state.get("clipboard", [])
        if 0 <= int(args[0]) < len(history):
            subprocess.run(["wl-copy"], input=history[int(args[0])], text=True, check=False, timeout=2)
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
            state.setdefault("quickToggles", {})["idle"] = "toggled"
            write_state(state)
        elif args[0] == "lock":
            subprocess.run(["loginctl", "lock-session"], check=False, timeout=5)


def main() -> int:
    action = sys.argv[1] if len(sys.argv) > 1 else "state"
    state = read_state()
    if action == "state":
        print(json.dumps({"state": state, "modules": MODULES}))
    elif action == "metrics":
        print(json.dumps(metrics()))
    elif action == "upstream":
        print(json.dumps(upstream_status(force="--force" in sys.argv[2:])))
    elif action == "windows":
        print(json.dumps(windows()))
    elif action == "data" and len(sys.argv) > 2:
        print(json.dumps(module_data(sys.argv[2], state)))
    elif action == "search" and len(sys.argv) > 2:
        print(json.dumps(command_results(" ".join(sys.argv[2:]), state)))
    elif action == "action" and len(sys.argv) > 2:
        result = perform_action(sys.argv[2], sys.argv[3:], state)
        print(json.dumps(result))
    elif action == "toggle" and len(sys.argv) > 2:
        module = sys.argv[2]
        if module in state["modules"]:
            state["modules"][module]["enabled"] = not state["modules"][module].get("enabled", True)
            write_state(state)
        print(json.dumps(state))
    elif action == "favorite" and len(sys.argv) > 2:
        module = sys.argv[2]
        if module in state["modules"]:
            state["modules"][module]["favorite"] = not state["modules"][module].get("favorite", False)
            write_state(state)
        print(json.dumps(state))
    elif action == "lifecycle" and len(sys.argv) > 3:
        module, operation = sys.argv[2:4]
        if module in state["modules"] and operation in {"install", "remove"}:
            state["modules"][module]["installed"] = operation == "install"
            if operation == "remove":
                state["modules"][module]["enabled"] = False
            write_state(state)
        print(json.dumps(state))
    elif action == "onboard":
        state["onboardingComplete"] = True
        write_state(state)
        print(json.dumps(state))
    elif action == "set" and len(sys.argv) > 4:
        section, key, value = sys.argv[2:5]
        if section in state and isinstance(state[section], dict):
            state[section][key] = value
            write_state(state)
            print(json.dumps(state))
        else:
            print(json.dumps({"ok": False, "error": f"unknown section: {section}"}))
            return 2
    elif action == "set-warning" and len(sys.argv) > 4:
        kind, message = sys.argv[2], " ".join(sys.argv[3:])
        state.setdefault("warningMessages", {})[kind] = message
        write_state(state)
        print(json.dumps({"ok": True, "warning": state["warningMessages"].get(kind)}))
    else:
        print(json.dumps({"ok": False, "error": "unknown action"}))
        return 2
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
