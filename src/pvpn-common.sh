# shellcheck shell=bash
# Shared by the root-run pvpn scripts. Loads the local setup that Setup
# writes on first run, so no user name or home path is ever in the source.
PVPN_SYS_CONF="/etc/pvpn/pvpn.conf"

pvpn_die() {
    echo "pvpn: $*" >&2
    exit 1
}

# Sets TARGET_USER and TARGET_HOME. The file is parsed, never sourced, and
# must be root-owned and not writable by anyone else: these scripts run as
# root, so a user-editable setup file would be a privilege escalation.
load_pvpn_conf() {
    local owner mode key value
    [ -f "$PVPN_SYS_CONF" ] && [ ! -L "$PVPN_SYS_CONF" ] \
        || pvpn_die "$PVPN_SYS_CONF missing, open Setup in the pvpn folder and press Install"
    owner="$(stat -c %u -- "$PVPN_SYS_CONF")"
    mode="$(stat -c %a -- "$PVPN_SYS_CONF")"
    if [ "$owner" != 0 ] || [ $((8#$mode & 8#022)) -ne 0 ]; then
        pvpn_die "$PVPN_SYS_CONF must be owned by root and not writable by others"
    fi

    TARGET_USER=""
    while IFS='=' read -r key value || [ -n "$key" ]; do
        case "$key" in
            user) TARGET_USER="$value" ;;
        esac
    done < "$PVPN_SYS_CONF"

    [[ "$TARGET_USER" =~ ^[a-z_][a-z0-9_-]{0,31}$ ]] \
        || pvpn_die "invalid or missing user= in $PVPN_SYS_CONF"
    [ "$TARGET_USER" != root ] || pvpn_die "user= must not be root"
    TARGET_HOME="$(getent passwd "$TARGET_USER" | cut -d: -f6)"
    [ -n "$TARGET_HOME" ] && [ -d "$TARGET_HOME" ] \
        || pvpn_die "no home folder for user in $PVPN_SYS_CONF"
}
