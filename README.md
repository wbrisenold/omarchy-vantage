# Vantage for Omarchy

A control centre in the Omarchy bar, providing system stats, network, audio, processes, display controls and small utilities through a single themed card.

## Quicklinks
- **GitHub:** https://github.com/wbrisenold/omarchy-vantage
- **Plugin:** `omarchy plugin add https://github.com/wbrisenold/omarchy-vantage --enable`
- **Documentation:** See `docs/` folder

## What it does
- **System** — CPU, memory and disk summary, load graphs, uptime and temperature
- **Network** — connection state, traffic, Wi-Fi, DNS presets and public IP check
- **Processes** — search, sort and kill by PID
- **Audio** — sink and per-app volume, mute, device choice
- **Display** — brightness, layout and monitor actions
- **Controls** — window switcher, layout, Dock, shelf, clipboard, quick toggles and command bar
- **Utilities** — clipboard history, file shelf, containers, fan modes, GPU boot profiles and settings
- **Bar metric** — optional figure in the bar, such as free disk space

Everything runs locally. Python does the system reads; QML draws the panel.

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