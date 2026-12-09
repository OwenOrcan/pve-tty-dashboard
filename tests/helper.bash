# Shared setup for the bats tests. Everything runs against tests/fixtures/basic,
# so the tests need no Proxmox node, no root and no real tty.

setup_env() {
    ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
    F="$ROOT/tests/fixtures/basic"
    export PTD_FIXTURES="$F"
    export PTD_SYSROOT="$F/root"
    export PTD_FONTDIR="$F/fonts"
    export PTD_CONF="$BATS_TEST_TMPDIR/conf"
    export PTD_NOW="Wed 2026-12-09 12:00"
    export FAKE_WT_ANSWERS="$BATS_TEST_TMPDIR/answers"
    export FAKE_WT_LOG="$BATS_TEST_TMPDIR/whiptail.log"
    export FAKE_SYSTEMCTL_LOG="$BATS_TEST_TMPDIR/systemctl.log"
    export PATH="$ROOT/tests/bin:$PATH"
    : > "$FAKE_SYSTEMCTL_LOG"
}

# frame <cols> <rows>: one rendered frame with the colour codes removed
frame() {
    PTD_ONESHOT=1 PTD_COLS="$1" PTD_ROWS="$2" "$ROOT/lib/pve-tty-dashboard/render" |
        sed 's/\x1b\[[0-9;?]*[A-Za-z]//g'
}

# conf <KEY=value>...: write a config file for the next command
conf() {
    printf '%s\n' "$@" > "$PTD_CONF"
}

# answers <line>...: queue answers for the fake whiptail
answers() {
    printf '%s\n' "$@" > "$FAKE_WT_ANSWERS"
}

# max_width: longest line on stdin, in characters
max_width() {
    LC_ALL=C.UTF-8 awk '{ if (length($0) > m) m = length($0) } END { print m + 0 }'
}

load_lib() {
    # shellcheck source=lib/pve-tty-dashboard/common.sh
    . "$ROOT/lib/pve-tty-dashboard/common.sh"
    # shellcheck source=lib/pve-tty-dashboard/config.sh
    . "$ROOT/lib/pve-tty-dashboard/config.sh"
    # shellcheck source=lib/pve-tty-dashboard/gpu.sh
    . "$ROOT/lib/pve-tty-dashboard/gpu.sh"
}

# refute <command...>: fail when the command succeeds. (A bare "! cmd" never fails a bats test.)
refute() {
    if "$@"; then return 1; fi
}
