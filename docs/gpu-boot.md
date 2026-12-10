# GPU boot profiles

The **GPU boot profiles** page reboots into one of two Limine entries and reopens
your apps after login.

- `Omarchy/linux-t2` — Intel only (`apple_gmux.force_igd=1`).
- `Omarchy/linux-t2-amd` — Radeon available (`dgpu_on=1`).

Tested on a MacBookPro15,1 with Limine 12.11.3.

## Why not `systemctl reboot --boot-loader-entry`

Limine writes the entry list as UTF-16. systemd reads it as bytes, so logind
answers `Boot loader entry is not known`. The helper writes `default_entry:` in
`limine.conf` instead, which Limine reads itself.

## Install the helper

```bash
sudo install -m 755 bin/omarchy-gpu-profile /usr/local/bin/omarchy-gpu-profile
echo "$USER ALL=(root) NOPASSWD: /usr/local/bin/omarchy-gpu-profile amd, /usr/local/bin/omarchy-gpu-profile intel" \
  | sudo tee /etc/sudoers.d/omarchy-gpu-profile >/dev/null
sudo chmod 0440 /etc/sudoers.d/omarchy-gpu-profile
sudo visudo -cf /etc/sudoers.d/omarchy-gpu-profile
```

Check both entries before the first reboot:

```bash
/usr/local/bin/omarchy-gpu-profile amd --check
```

The helper keeps a copy of the boot config at `limine.conf.before-gpu-profile`.
A kernel update can rewrite `limine.conf` and drop `default_entry`; click the
button again to restore it.

## Session restore

`~/.local/bin/omarchy-session-restore` and the
`omarchy-session-restore.service` user unit save and relaunch the windows. Both
boot entries must carry `session_restore=intel` or `session_restore=amd` on the
kernel command line. Without that service the profile still switches, but apps
do not reopen.
