# Vantage for Omarchy

A control centre in the Omarchy bar, providing system stats, network, audio, processes, display controls and small utilities through a single themed card.

## Screenshots

<table>
  <tr>
    <td align="center"><img src="screenshots/system.png" width="240" alt="System page"><br><sub>System</sub></td>
    <td align="center"><img src="screenshots/network.png" width="240" alt="Network page"><br><sub>Network</sub></td>
    <td align="center"><img src="screenshots/shelf.png" width="240" alt="Shelf scratchpad page"><br><sub>Shelf</sub></td>
  </tr>
  <tr>
    <td align="center"><img src="screenshots/controls.png" width="240" alt="Controls page"><br><sub>Controls</sub></td>
    <td align="center"><img src="screenshots/utilities.png" width="240" alt="Utilities page"><br><sub>Utilities</sub></td>
    <td align="center"><img src="screenshots/settings.png" width="240" alt="Settings page"><br><sub>Settings</sub></td>
  </tr>
</table>

## Quicklinks
- **GitHub:** https://github.com/wbrisenold/omarchy-vantage
- **Plugin:** `omarchy plugin add https://github.com/wbrisenold/omarchy-vantage --enable`
- **Documentation:** See `docs/` folder

## What it does
- **System** — CPU, GPU, memory, disk and battery summary, load graphs, uptime and temperature
- **Network** — connection state, traffic, Wi-Fi, DNS presets, speed test and public IP check
- **Processes** — search, sort and kill by PID
- **Audio** — output and input choice, microphone mute, sink and per-app volume
- **Display** — brightness, layout and monitor actions
- **Controls** — window switcher, layout save and restore, Dock, shelf, clipboard, quick toggles and command bar
- **Utilities** — clipboard pins and link cleaning, snippets, cleaner, ports, quit apps, startup applications, plugin manager, screen time (daily goal and progress, ignored apps and aliases, yearly month bars and facts, reset today, wipe history), fan modes, GPU boot profiles, pointer settings and settings export
- **Screen time** — per-app focus tracking in the background, with today's total, app breakdown, 7-day trend, insights and yearly total
- **Startup applications** — search and switch XDG autostart entries and Hyprland autostart lines on or off; changes take effect at next login
- **Plugins** — search Omarchy shell plugins, enable or disable them, and uninstall third-party plugins
- **Bar metric** — optional figure in the bar, such as free disk space
- **Shelf scratchpad** — auto-saved notes with copy, paste and clear, plus copy and remove for shelf items

Everything runs locally. Python does the system reads; QML draws the panel.

**Export settings** writes an owner-only copy to `~/.local/state/omarchy/vantage/settings-export.json`. To include clipboard pins and snippets in a private backup, run `python3 vantage.py action settings-export --include-personal-data` from the plugin directory.

## Install
```bash
omarchy plugin add https://github.com/wbrisenold/omarchy-vantage --enable
```
Or clone and enable:
```bash
git clone https://github.com/wbrisenold/omarchy-vantage ~/.config/omarchy/plugins/ken.vantage
omarchy plugin enable ken.vantage
```
Then add the widget to the bar from the bar's settings, and open it with the V mark.

## Requirements
- Omarchy 4.6 or newer with the shell plugin API and Quickshell
- Python 3 for the system reads
- Optional: `lm-sensors`, `brightnessctl`, `pactl`, `podman`, `hyprctl`

## Credit
- **Vorssaint** — original panel design and layout, GPL-3.0-or-later
- **Omarchy** — shell, plugin API and bar
- **Quickshell** — QML runtime the panel uses

## License
GNU General Public License v3.0 or later. See LICENSE.
