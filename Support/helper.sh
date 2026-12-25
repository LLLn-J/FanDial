#!/bin/sh
# Installs or removes FanDial's root helper. Must run as root.
#   helper.sh install <launchd plist>
#   helper.sh uninstall
set -e

LABEL=local.fandial.helper
BINARY=/Library/PrivilegedHelperTools/$LABEL
PLIST=/Library/LaunchDaemons/$LABEL.plist

# The helper gives the fans back to macOS before it exits, so wait for that.
stop() {
    launchctl bootout "system/$LABEL" 2>/dev/null || true
    for _ in 1 2 3 4 5 6 7 8 9 10; do
        launchctl print "system/$LABEL" >/dev/null 2>&1 || return 0
        sleep 0.5
    done
}

case "$1" in
install)
    stop
    mkdir -p /Library/PrivilegedHelperTools
    install -o root -g wheel -m 755 "$(dirname "$0")/../Helpers/fandiald" "$BINARY"
    install -o root -g wheel -m 644 "$2" "$PLIST"
    launchctl bootstrap system "$PLIST"
    ;;
uninstall)
    stop
    rm -f "$BINARY" "$PLIST"
    ;;
*)
    echo "usage: helper.sh install <plist> | uninstall" >&2
    exit 64
    ;;
esac
