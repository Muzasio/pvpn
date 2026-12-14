#!/usr/bin/env bash
# Install pvpn. Run from your normal account with:
#   sudo bash install.sh                 install or update (asks about autostart)
#   sudo bash install.sh --autostart     also start the tray at login
#   sudo bash install.sh --no-autostart  no autostart (removes it if it was on)
#   sudo bash install.sh --no-packages   skip system packages
#   sudo bash install.sh --user NAME     install for NAME (default: the sudo caller)
#   sudo bash install.sh --uninstall     remove pvpn, keep ~/.config/pvpn
#   sudo bash install.sh --purge         remove pvpn and ~/.config/pvpn (asks first)
#   add --yes to skip questions (autostart unchanged, purge: yes)
# Test only: PVPN_DESTDIR=<dir> installs under <dir> and skips packages/systemd.
set -euo pipefail
umask 022

usage() { sed -n '2,11p' "$0" | sed 's/^# \{0,1\}//'; }

AUTOSTART=ask
PACKAGES=1
UNINSTALL=0
PURGE=0
YES=0
while [ $# -gt 0 ]; do
    case "$1" in
        --autostart)    AUTOSTART=yes ;;
        --no-autostart) AUTOSTART=no ;;
        --no-packages)  PACKAGES=0 ;;
        --uninstall)    UNINSTALL=1 ;;
        --purge)        UNINSTALL=1; PURGE=1 ;;
        --yes|-y)       YES=1 ;;
        --user)
            [ $# -ge 2 ] || { echo "--user needs a name" >&2; exit 1; }
            PVPN_USER="$2"; shift ;;
        -h|--help)      usage; exit 0 ;;
        *) echo "Unknown option: $1" >&2; usage >&2; exit 1 ;;
    esac
    shift
done

if [ "$(id -u)" -ne 0 ]; then
    echo "Run as root: sudo bash $0 $*" >&2
    exit 1
fi

R="${PVPN_DESTDIR:-}"
if [ -n "$R" ]; then
    R="$(realpath -m -- "$R")"
    [ "$R" != / ] || { echo "PVPN_DESTDIR must not be /" >&2; exit 1; }
    PACKAGES=0
fi

SRC="$(cd "$(dirname -- "$0")/src" 2>/dev/null && pwd)" || {
    echo "Can't find the src/ folder: run this from the pvpn folder you cloned" >&2
    exit 1
}
SYS_CONF_DIR="$R/etc/pvpn"
SYS_CONF="$SYS_CONF_DIR/pvpn.conf"
SUDOERS="$R/etc/sudoers.d/zzz-pvpn"
LIB_DIR="$R/usr/local/lib/pvpn"
BIN_DIR="$R/usr/local/bin"
SHARE_DIR="$R/usr/local/share/pvpn"
SERVICE="$R/etc/systemd/system/pvpn-tunnel.service"
DESKTOP="$R/usr/share/applications/pvpn-tui.desktop"
ICON_DIR="$R/usr/share/icons/hicolor"
NOVPN="$R/usr/local/sbin/namespaced-openvpn"
NOVPN_MARK="$LIB_DIR/namespaced-openvpn.installed"
AUTOSTART_NAME="pvpn-tray-autostart.desktop"

# namespaced-openvpn (MIT, github.com/slingamn/namespaced-openvpn) has no
# release tags, so it is pinned to a commit and checked by hash.
NOVPN_COMMIT="a3fa42b2d8645272cbeb6856e26a7ea9547cb7d1"
NOVPN_SHA256="0e4ee8079d096fe21909cddd535f6b6c4f90f65f9d2b0ae3f0e0905e3d778a36"
NOVPN_URL="https://raw.githubusercontent.com/slingamn/namespaced-openvpn/${NOVPN_COMMIT}/namespaced-openvpn"

valid_user() {
    [[ "$1" =~ ^[a-z_][a-z0-9_-]{0,31}$ ]] && [ "$1" != root ] && getent passwd "$1" >/dev/null
}

# The user pvpn is for: saved setup first, then PVPN_USER, then the sudo caller.
find_user() {
    local u=""
    if [ -f "$SYS_CONF" ]; then
        u="$(sed -n 's/^user=//p' "$SYS_CONF" | head -n1)"
    fi
    [ -n "$u" ] || u="${PVPN_USER:-${SUDO_USER:-}}"
    if ! valid_user "$u"; then
        echo "Can't tell which user pvpn is for. Run it with sudo from your" >&2
        echo "normal account, or set PVPN_USER=<name>." >&2
        exit 1
    fi
    printf '%s\n' "$u"
}

user_home() {
    if [ -n "$R" ]; then printf '%s\n' "$HOME"; else getent passwd "$1" | cut -d: -f6; fi
}

# Files in the user's home are written as that user, so a symlink planted
# there can't make root overwrite a system file.
as_user() {
    local u="$1"; shift
    if [ -n "$R" ]; then "$@"; else runuser -u "$u" -- "$@"; fi
}

has_systemd() { [ -z "$R" ] && [ -d /run/systemd/system ]; }

install_packages() {
    local id like pkgs
    # shellcheck disable=SC1091
    id="$(. /etc/os-release && echo "${ID:-}")"
    # shellcheck disable=SC1091
    like="$(. /etc/os-release && echo "${ID_LIKE:-}")"
    case " $id $like " in
        *" arch "*)
            pkgs=(openvpn wireguard-tools iproute2 xorg-xhost python python-dbus python-gobject python-pillow sudo xterm)
            pacman -S --needed --noconfirm "${pkgs[@]}" ;;
        *" debian "*|*" ubuntu "*)
            pkgs=(openvpn wireguard-tools iproute2 x11-xserver-utils python3 python3-dbus python3-gi python3-pil sudo xterm curl)
            apt-get update && apt-get install -y "${pkgs[@]}" ;;
        *" fedora "*|*" rhel "*)
            pkgs=(openvpn wireguard-tools iproute xhost python3 python3-dbus python3-gobject python3-pillow sudo xterm curl)
            dnf install -y "${pkgs[@]}" ;;
        *" suse "*|*" opensuse "*)
            pkgs=(openvpn wireguard-tools iproute2 xhost python3 python3-dbus-python python3-gobject python3-Pillow sudo xterm curl)
            zypper --non-interactive install "${pkgs[@]}" ;;
        *)
            echo "Unknown distro '$id': install openvpn, wireguard-tools, iproute2," >&2
            echo "xhost, python3 with dbus, gobject and pillow, sudo and xterm yourself." >&2 ;;
    esac
}

install_namespaced_openvpn() {
    if [ -z "$R" ] && command -v namespaced-openvpn >/dev/null; then
        return
    fi
    command -v curl >/dev/null || { echo "curl is needed to download namespaced-openvpn" >&2; exit 1; }
    local tmp
    tmp="$(mktemp)"
    echo "Downloading namespaced-openvpn (pinned commit ${NOVPN_COMMIT:0:7})"
    if ! curl -fsSL --proto '=https' --tlsv1.2 -o "$tmp" "$NOVPN_URL" \
        || ! echo "$NOVPN_SHA256  $tmp" | sha256sum -c --quiet -; then
        rm -f "$tmp"
        echo "namespaced-openvpn download failed or hash mismatch, not installing it" >&2
        exit 1
    fi
    install -D -o root -g root -m 755 "$tmp" "$NOVPN"
    rm -f "$tmp"
    install -D -o root -g root -m 644 /dev/null "$NOVPN_MARK"
}

# Only the commands pvpn-tui runs with sudo, nothing more.
install_sudoers() {
    local u="$1" tmp
    tmp="$(mktemp)"
    cat > "$tmp" <<EOF
# Written by pvpn install.sh. Local only, never commit.
$u ALL=(root) NOPASSWD: /usr/bin/systemctl start pvpn-tunnel.service
$u ALL=(root) NOPASSWD: /usr/bin/systemctl stop pvpn-tunnel.service
$u ALL=(root) NOPASSWD: /usr/bin/systemctl restart pvpn-tunnel.service
$u ALL=(root) NOPASSWD: /usr/local/bin/pvpn-launch-app *
EOF
    if ! visudo -cqf "$tmp"; then
        rm -f "$tmp"
        echo "sudoers rule failed visudo check" >&2
        exit 1
    fi
    install -D -o root -g root -m 440 "$tmp" "$SUDOERS"
    rm -f "$tmp"
}

do_uninstall() {
    local u home reply
    # Needs the user only for their autostart file and ~/.config/pvpn;
    # system files are removed even if the user can't be found.
    u="$(find_user 2>/dev/null)" || u=""
    home=""
    [ -n "$u" ] && home="$(user_home "$u")"
    if has_systemd; then
        systemctl disable --now pvpn-tunnel.service 2>/dev/null || true
        ip netns del protected 2>/dev/null || true
    fi
    rm -f "$BIN_DIR"/pvpn-connect "$BIN_DIR"/pvpn-launch-app "$BIN_DIR"/pvpn-tray "$BIN_DIR"/pvpn-tui \
        "$SERVICE" "$SUDOERS" "$DESKTOP" \
        "$ICON_DIR/256x256/apps/pvpn.png" "$ICON_DIR/128x128/apps/pvpn.png" \
        "$ICON_DIR/scalable/apps/pvpn.svg"
    [ -f "$NOVPN_MARK" ] && rm -f "$NOVPN"
    rm -rf "$LIB_DIR" "$SHARE_DIR" "$SYS_CONF_DIR" "$R/run/pvpn" "$R/etc/netns/protected"
    if [ -n "$home" ]; then
        as_user "$u" rm -f "$home/.config/autostart/$AUTOSTART_NAME"
    fi
    if has_systemd; then
        systemctl daemon-reload
        gtk-update-icon-cache -q -f /usr/share/icons/hicolor 2>/dev/null || true
    fi
    echo "pvpn removed."

    if [ "$PURGE" -eq 0 ]; then
        echo "Your configs and login are kept in ~/.config/pvpn (--purge removes them)."
        return
    fi
    if [ -z "$home" ] || [ ! -d "$home/.config/pvpn" ]; then
        echo "No ~/.config/pvpn folder found, nothing more to remove."
        return
    fi
    if [ "$YES" -eq 0 ]; then
        reply=n
        [ -t 0 ] && read -r -p "Also delete $home/.config/pvpn (VPN configs and login)? [y/N] " reply
        [[ "$reply" =~ ^[Yy] ]] || { echo "Kept ~/.config/pvpn"; return; }
    fi
    as_user "$u" rm -rf -- "$home/.config/pvpn"
    echo "Deleted ~/.config/pvpn"
}

if [ "$UNINSTALL" -eq 1 ]; then
    do_uninstall
    exit 0
fi

PVPN_USER="$(find_user)"
HOME_DIR="$(user_home "$PVPN_USER")"

[ "$PACKAGES" -eq 1 ] && install_packages
install_namespaced_openvpn

for f in pvpn-common.sh pvpn-connect pvpn-launch-app pvpn-tray pvpn-tui pvpn-tunnel.service \
         pvpn.xpm pvpn.png pvpn-tray.png pvpn.svg pvpn-tui.desktop "$AUTOSTART_NAME"; do
    [ -f "$SRC/$f" ] || { echo "Missing src/$f: re-clone the repo" >&2; exit 1; }
done

# First run: save who pvpn is for in a root-owned local file, so the source
# never needs a user name or home path.
if [ ! -f "$SYS_CONF" ]; then
    install -d -o root -g root -m 755 "$SYS_CONF_DIR"
    printf '# Written by pvpn install.sh. Local only, never commit.\nuser=%s\n' \
        "$PVPN_USER" > "$SYS_CONF"
    chown root:root "$SYS_CONF"
    chmod 644 "$SYS_CONF"
    echo "Created $SYS_CONF"
fi

install_sudoers "$PVPN_USER"

install -D -o root -g root -m 644 "$SRC/pvpn-common.sh" "$LIB_DIR/common.sh"
for bin in pvpn-connect pvpn-launch-app pvpn-tray pvpn-tui; do
    install -D -o root -g root -m 755 "$SRC/$bin" "$BIN_DIR/$bin"
done
install -D -o root -g root -m 644 "$SRC/pvpn-tunnel.service" "$SERVICE"
install -D -o root -g root -m 644 "$SRC/pvpn.xpm" "$SHARE_DIR/pvpn.xpm"
install -D -o root -g root -m 644 "$SRC/pvpn.png" "$SHARE_DIR/pvpn.png"
install -D -o root -g root -m 644 "$SRC/pvpn-tray.png" "$SHARE_DIR/pvpn-tray.png"
rm -f "$ICON_DIR/128x128/apps/pvpn.png"   # old icon location
install -D -o root -g root -m 644 "$SRC/pvpn.png" "$ICON_DIR/256x256/apps/pvpn.png"
install -D -o root -g root -m 644 "$SRC/pvpn.svg" "$ICON_DIR/scalable/apps/pvpn.svg"
install -D -o root -g root -m 644 "$SRC/pvpn-tui.desktop" "$DESKTOP"

if [ "$AUTOSTART" = ask ]; then
    AUTOSTART=keep                       # no question possible: leave as it is
    if [ "$YES" -eq 0 ] && [ -t 0 ]; then
        read -r -p "Start the pvpn tray icon at login? [y/N] " reply
        if [[ "$reply" =~ ^[Yy] ]]; then AUTOSTART=yes; else AUTOSTART=no; fi
    fi
fi
if [ "$AUTOSTART" = yes ]; then
    as_user "$PVPN_USER" install -D -m 644 "$SRC/$AUTOSTART_NAME" \
        "$HOME_DIR/.config/autostart/$AUTOSTART_NAME"
    echo "Autostart on: the tray starts at login."
elif [ "$AUTOSTART" = no ]; then
    as_user "$PVPN_USER" rm -f "$HOME_DIR/.config/autostart/$AUTOSTART_NAME"
fi

if has_systemd; then
    gtk-update-icon-cache -q -f /usr/share/icons/hicolor 2>/dev/null || true
    systemctl daemon-reload
fi

for bin in openvpn wg ip xhost python3; do
    command -v "$bin" >/dev/null || echo "Warning: '$bin' not found (see README requirements)" >&2
done

cat <<EOF
Installed. Next steps:
  1. Put your VPN configs (.ovpn or WireGuard .conf) in ~/.config/pvpn/configs/
  2. For OpenVPN, put your VPN login in ~/.config/pvpn/auth.txt
     (user name on line 1, password on line 2), then: chmod 600 ~/.config/pvpn/auth.txt
  3. Open "pvpn" from the app menu, or run: pvpn-tray
If pvpn was already running, restart it:
  sudo systemctl restart pvpn-tunnel.service   (and Quit + reopen the tray)
EOF
