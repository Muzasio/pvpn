# pvpn

**Run only the apps you choose through a VPN, with a kill switch built in. The rest of your PC stays on your normal internet.**

![Status: beta](https://img.shields.io/badge/status-beta-yellow)
![Python 3.9+](https://img.shields.io/badge/python-3.9%2B-blue)
![Platform: Linux](https://img.shields.io/badge/platform-Linux-lightgrey)
![VPN: OpenVPN | WireGuard](https://img.shields.io/badge/VPN-OpenVPN%20%7C%20WireGuard-informational)
![License: MIT](https://img.shields.io/badge/license-MIT-green)

<p>
  <img src="docs/images/pvpn-main.png" alt="pvpn main menu: connected, with app launchers" width="300">
  <img src="docs/images/pvpn-config.png" alt="pvpn config picker" width="300">
</p>

## What is pvpn?

A normal VPN app sends **all** your traffic through the VPN. If the VPN drops, your apps quietly go back to your real connection.

pvpn puts the VPN in a separate, closed-off network. Only the apps you start from pvpn can use it.

| | Normal VPN app | pvpn |
|---|---|---|
| Which apps use the VPN | All of them | Only the ones you pick |
| If the VPN drops | Apps show your real IP | Picked apps lose internet (kill switch) |
| Rest of the PC | Goes through the VPN | Normal internet |

## Features

- **Per-app VPN:** pick which apps go through the VPN (default: LibreWolf and Telegram).
- **Kill switch:** picked apps can only reach the internet through the VPN. No VPN, no internet.
- **WireGuard and OpenVPN:** use the config files from your VPN provider (for example ProtonVPN).
- **Automatic fallback:** if WireGuard is blocked, pvpn switches to an OpenVPN config you choose.
- **Tray icon:** click it to open the pvpn menu.
- **Keyboard menu:** connect, pick configs, start apps and see logs, all with single keys.
- **Safe by design:** pvpn checks every config before using it, and only gets the exact admin rights it needs.

## Quick start

**1. Requirements**

- Linux with systemd (most distros: Arch, Debian/Ubuntu, Fedora, openSUSE)
- A VPN account that gives you WireGuard (`.conf`) or OpenVPN (`.ovpn`) files

**2. Install**

Easiest way: download the repo, double-click `Setup`, then press **Install**.

```bash
git clone https://github.com/Muzasio/pvpn.git
cd pvpn
./Setup
```

If KDE asks, choose **Execute**. Setup shows a window:

| Setting | What it does |
|---|---|
| Install missing system packages | Only the missing ones (OpenVPN, WireGuard, Python parts...). Asks for your password |
| Install pvpn system files | The VPN service, a sudo rule for only pvpn's commands, the programs in `/usr/local`, the app menu entry. Asks for your password |
| Start the pvpn tray icon at login | Your choice, on or off |

No window? Python Tk is missing (Arch: `tk`, Debian/Ubuntu: `python3-tk`). Or use terminal mode:

```bash
./Setup --cli
```

Packages by hand (if you skip that step):

| Distro | Command |
|---|---|
| Arch | `sudo pacman -S openvpn wireguard-tools iproute2 xorg-xhost python python-dbus python-gobject python-pillow sudo xterm` |
| Debian/Ubuntu | `sudo apt install openvpn wireguard-tools iproute2 x11-xserver-utils python3 python3-dbus python3-gi python3-pil sudo xterm` |
| Fedora | `sudo dnf install openvpn wireguard-tools iproute xhost python3 python3-dbus python3-gobject python3-pillow sudo xterm` |
| openSUSE | `sudo zypper install openvpn wireguard-tools iproute2 xhost python3 python3-dbus-python python3-gobject python3-Pillow sudo xterm` |

**3. Get your VPN config files**

Download them from your VPN provider's website. For ProtonVPN: account page → **Downloads** → WireGuard or OpenVPN configuration.

**4. Add them to pvpn**

```bash
mkdir -p ~/.config/pvpn/configs
```

Copy your downloaded `.conf` / `.ovpn` files into `~/.config/pvpn/configs/`.

OpenVPN only: save your VPN login (not your website login) in `auth.txt`, user name on line 1, password on line 2:

```bash
nano ~/.config/pvpn/auth.txt
chmod 600 ~/.config/pvpn/auth.txt
```

**5. Use it**

1. Press **Open pvpn** in Setup, or open **pvpn** from the app menu.
2. Click the tray icon.
3. Press `c` and pick a config.
4. Press `t` to connect.
5. Press an app number (`1`, `2`, ...) to start that app through the VPN.

**Setup terminal options**

| Option | What it does |
|---|---|
| `--dry-run` | Show the plan, change nothing |
| `--cli` | Same steps in the terminal (asks before it starts) |
| `--yes` | Don't ask |
| `--autostart` / `--no-autostart` | Turn tray start at login on / off |
| `--no-packages` | Don't install system packages |
| `--no-system` | Skip the pvpn system files |

**Update:** run `git pull` in the pvpn folder, then open `Setup` and press **Install** again.

If pvpn was running, restart it after an update:

```bash
sudo systemctl restart pvpn-tunnel.service
```

Then Quit the tray and open it again.

**Remove pvpn**

Open `Setup`, click **Uninstall…** (bottom left), then press **Uninstall**. Or in the terminal:

```bash
./Setup --uninstall
```

This keeps your `~/.config/pvpn` folder (configs and login). To delete that too, tick **App settings** in the window, or add `--remove-settings`. The pvpn folder itself always stays: delete it yourself if you want.

## Settings

All your files are in `~/.config/pvpn/`.

| File | What it holds |
|---|---|
| `configs/` | Your `.conf` and `.ovpn` files |
| `auth.txt` | OpenVPN login: user name on line 1, password on line 2 |
| `apps.txt` | Apps to run through the VPN (up to 9) |
| `pvpn.log` | Log file |

**Adding an app:** one line per app in `apps.txt`, as `name:program:Label`.

```
librewolf:librewolf:LibreWolf
telegram:Telegram:Telegram
chromium:chromium:Chromium
```

- `name`: a short ID (letters, numbers, `-`, `_`)
- `program`: the command that starts the app
- `Label`: what the menu shows

**Menu keys**

| Key | Action |
|---|---|
| `t` | VPN on / off |
| `c` | Pick config |
| `f` | Pick fallback (OpenVPN) config |
| `1`–`9` | Start an app |
| `g` | Diagnostics |
| `v` | Logs |
| `r` | Reset |
| `q` | Quit |

## Known limits

- Linux only. Needs systemd and sudo.
- Only one VPN connection at a time.
- If an app is **already open** without pvpn, close it first. Otherwise it may open a new window outside the VPN.
- Some Wayland-only apps may not open.
- WireGuard configs: the `DNS` line must be IP addresses, and extra scripts (`PostUp` and similar) are not allowed.
- OpenVPN configs with unusual options are refused for safety.

## Troubleshooting

| Problem | Fix |
|---|---|
| `/etc/pvpn/pvpn.conf missing` | Open `Setup` and press **Install** |
| The menu asks for a sudo password | Open `Setup` and press **Install** again |
| Double-clicking `Setup` does nothing | Run `python3 Setup` in the pvpn folder |
| WireGuard never connects | Your network probably blocks it. Press `f` and pick an OpenVPN fallback |
| `Refusing config: directive ...` | The config has an option pvpn doesn't allow. Delete that line or use another config |
| Logs say `journal unreadable` | Run `sudo usermod -aG systemd-journal $USER`, then log out and back in |
| App opens without VPN | Close every window of that app, then start it from pvpn |
| No tray icon | Check `$XDG_RUNTIME_DIR/pvpn_tray_debug.log` |

## Status

- **Tested:** OpenVPN with ProtonVPN configs, starting apps through the VPN, tray icon, Setup's pvpn system files step (install, re-run, uninstall) in a test folder on a fresh clone, Setup window and terminal mode.
- **Not tested yet:** Setup on a real system (password window), WireGuard live connection, OpenVPN fallback, DNS leak tests, Debian/Ubuntu, Fedora, openSUSE, GNOME and other desktops, other VPN providers.

## License

[MIT](LICENSE). Setup downloads `namespaced-openvpn`, a separate MIT-licensed project by Shivaram Lingamneni.
