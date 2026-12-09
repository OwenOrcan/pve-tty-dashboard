#!/usr/bin/env bash
# wizard-demo.sh: run "pve-tty-dashboard setup" or "config" against the test fixtures with
# real whiptail, for the README GIFs. systemctl is replaced by the logging stand-in from
# tests/bin, so the last step cannot touch the real tty1.
# usage: wizard-demo.sh setup | config <config-file>

set -u
repo="$(cd "$(dirname "$(readlink -f "$0")")/../.." && pwd)"
F="$repo/tests/fixtures/basic"
bin="$(mktemp -d)"
trap 'rm -rf "$bin"' EXIT
cp "$repo/tests/bin/systemctl" "$bin/systemctl"

export PATH="$bin:$repo/bin:$PATH"
export PTD_FIXTURES="$F" PTD_SYSROOT="$F/root" PTD_FONTDIR="$F/fonts"
export LANG=C.UTF-8 TERM="${TERM:-xterm-256color}"

if [ "$(command -v systemctl)" != "$bin/systemctl" ]; then
    echo "wizard-demo: refusing to run, systemctl is not the stand-in" >&2
    exit 1
fi
if ! command -v whiptail >/dev/null; then
    echo "wizard-demo: needs the real whiptail" >&2
    exit 1
fi

case "${1:-}" in
    setup)
        mkdir -p "$bin/etc"; export PTD_CONF="$bin/etc/pve-tty-dashboard.conf"
        clear
        pve-tty-dashboard setup
        sleep 2
        ;;
    config)
        mkdir -p "$bin/etc"; export PTD_CONF="$bin/etc/pve-tty-dashboard.conf"
        cp "$2" "$PTD_CONF"
        clear
        pve-tty-dashboard config
        sleep 1
        clear
        pve-tty-dashboard preview
        sleep 4
        ;;
    *)
        echo "usage: wizard-demo.sh setup | config <config-file>" >&2
        exit 2
        ;;
esac
