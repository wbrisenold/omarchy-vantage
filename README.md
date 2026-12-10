> **Based on [Vorssaint](https://github.com/vorssaint/vorssaint-utils) by vorssaint.** The panel design, the sections and the workflow come from that project. This is an Omarchy port, not the original. If you like the idea, support the author: [Buy Me a Coffee](https://buymeacoffee.com/vorssaint) · [GitHub Sponsors](https://github.com/sponsors/vorssaint) · [vorssaint.com](https://vorssaint.com)

# Vantage for Omarchy

<p align="center">
  <a href="https://github.com/wbrisenold/omarchy-vantage"><img src="https://socialify.git.ci/wbrisenold/omarchy-vantage/image?description=1&font=Inter&language=1&name=1&owner=1&pattern=Solid&theme=Dark" alt="Vantage for Omarchy" width="640"></a>
</p>

A control centre in the Omarchy bar, in the spirit of Vorssaint's menu panel: one icon opens system stats, network, audio, processes, display controls and small utilities, all inside a single card that follows the Omarchy theme.

![Vantage system tab](screenshots/system.png)
![GPU boot profiles](screenshots/gpu-boot.png)

![license](https://img.shields.io/badge/license-GPL--3.0--or--later-blue)
![platform](https://img.shields.io/badge/Omarchy-4.6-black)
![panel](https://img.shields.io/badge/panel-Quickshell-black)

## What it does

- **System** — CPU, memory and disk summary, load graphs, uptime and the temperature maximum.
- **Network** — connection state, traffic, Wi-Fi radio, scan and join, DNS presets and a public IP check.
- **Processes** — search, sort and kill by PID.
- **Audio** — sink and per-app volume, mute, device choice.
- **Display** — brightness, layout and monitor actions.
- **Controls** — window switcher, layout, Dock, shelf, clipboard, quick toggles and a command bar.
- **Utilities** — clipboard history, file shelf, containers, fan modes, GPU boot profiles and settings.
- **Bar metric** — an optional figure in the bar, such as free disk space.

Everything runs locally. Python does the system reads; QML draws the panel.

## GPU boot profiles (the part this fork adds)

On a hybrid Mac (Intel iGPU plus Radeon) the GPU comes from the boot entry. This fork makes the GPU page act:

- **AMD GPU** — reboot on the `linux-t2-amd` Limine entry, with the Radeon available.
- **Intel only** — reboot on the default entry with `apple_gmux.force_igd=1`.

Each action snapshots the open windows, sets the Limine default entry, reboots, and lets Omarchy's session-restore service reopen the apps after login. The helper is `bin/omarchy-gpu-profile`; [`docs/gpu-boot.md`](docs/gpu-boot.md) has the install steps.

## Install

```bash
omarchy plugin add https://github.com/wbrisenold/omarchy-vantage --enable
```

Or clone it yourself and enable it:

```bash
git clone https://github.com/wbrisenold/omarchy-vantage ~/.config/omarchy/plugins/ken.vantage
omarchy plugin enable ken.vantage
```

Then add the widget to the bar from the bar's settings, and open it with the V mark. The GPU page needs the helper and the sudoers rule in [`docs/gpu-boot.md`](docs/gpu-boot.md); without them the page still shows the active profile.

## Requirements

- Omarchy 4.6 or newer with the shell plugin API and Quickshell.
- Python 3 for the system reads.
- Optional: `lm-sensors`, `brightnessctl`, `pactl`, `podman`, `hyprctl`.

Developed against Omarchy 4.6.1-1 on a MacBookPro15,1.

## Credit

- **Vorssaint** — [github.com/vorssaint/vorssaint-utils](https://github.com/vorssaint/vorssaint-utils). The panel this one tracks, from layout to section order. GPL-3.0-or-later.
- **Omarchy** — [github.com/basecamp/omarchy](https://github.com/basecamp/omarchy). The shell, the plugin API and the bar.
- **Quickshell** — the QML runtime the panel uses.

This repository is not affiliated with Vorssaint. The name, the V mark and the code are this fork's own; the design credit belongs to Vorssaint.

## Licence

GNU General Public License v3.0 or later. See [LICENSE](LICENSE), which is Vorssaint's licence text.
