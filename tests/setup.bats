#!/usr/bin/env bats
# The setup wizard and the CLI, driven through the fake whiptail and systemctl in tests/bin.

load helper

setup() {
    setup_env
}

cli() {
    "$ROOT/bin/pve-tty-dashboard" "$@" </dev/null
}

full_run_answers() {
    answers \
        '0' \
        '0 1024x600' \
        '0 10x20' \
        '0 vmbr0' \
        '0 "local-lvm" "nas-media" "pbs"' \
        '0' '0 nas-media' '0 NAS' '0 done' \
        '0' '0 localhost' '0 ups' '0' \
        '0 auto' \
        '0 "lxc" "vms"' \
        '0 "cpu" "ram" "gpu" "net" "disk" "ups" "guests"' \
        '0' '0 guests' '0 done' \
        '0 customize' '0 5' '0 abc' '0' '0 8' \
        '0 70 90' '0 90 80' '0' '0 70 90' '0 75 90' '0 70 85' \
        '0' \
        '0'
}

@test "setup: a full run writes the config and takes over tty1" {
    full_run_answers
    run cli setup
    [ "$status" -eq 0 ]
    [ ! -s "$FAKE_WT_ANSWERS" ]
    grep -qx 'SCREEN="1024x600"' "$PTD_CONF"
    grep -qx "FONT=\"$F/fonts/Uni2-TerminusBold20x10.psf.gz\"" "$PTD_CONF"
    grep -qx 'STORAGES="local-lvm,nas-media,pbs"' "$PTD_CONF"
    grep -qx 'STORAGE_LABELS="nas-media=NAS"' "$PTD_CONF"
    grep -qx 'UPS_NAME="ups"' "$PTD_CONF"
    grep -qx 'SHOW_STOPPED="0"' "$PTD_CONF"
    grep -qx 'SECTIONS="cpu ram gpu net disk guests ups"' "$PTD_CONF"
    grep -qx 'REFRESH="5"' "$PTD_CONF"
    grep -qx 'PAGE_SECONDS="8"' "$PTD_CONF"
    grep -qx 'MEM_WARN="70"' "$PTD_CONF"
    grep -qx 'TEMP_CRIT="85"' "$PTD_CONF"
    grep -qx 'disable --now getty@tty1.service' "$FAKE_SYSTEMCTL_LOG"
    grep -qx 'enable --now pve-tty-dashboard.service' "$FAKE_SYSTEMCTL_LOG"
    # the preview uses the panel's geometry: 1024x600 with a 10x20 font is 102 columns
    clean="$(sed 's/\x1b\[[0-9;?]*[A-Za-z]//g' <<<"$output")"
    [[ $clean == *"DISK local-lvm 24%   NAS 88%   pbs offline"* ]]
}

@test "setup: the font list is sized for the chosen screen" {
    full_run_answers
    run cli setup
    grep -q '12x24 85 columns x 25 rows, room for 11 guests ON' "$FAKE_WT_LOG"
    grep -q '10x20 102 columns x 30 rows, room for 16 guests OFF' "$FAKE_WT_LOG"
}

@test "setup: answering no to tty1 saves but changes nothing" {
    full_run_answers
    sed -i '$ s/^0$/1/' "$FAKE_WT_ANSWERS"
    run cli setup
    [ "$status" -eq 0 ]
    [ -s "$PTD_CONF" ]
    refute grep -q 'getty' "$FAKE_SYSTEMCTL_LOG"
    [[ $output == *"Turn it on with: pve-tty-dashboard enable"* ]]
}

@test "setup: when the dashboard already runs, saving restarts it" {
    full_run_answers
    sed -i '$d' "$FAKE_WT_ANSWERS"
    FAKE_ACTIVE=1 run cli setup
    [ "$status" -eq 0 ]
    grep -qx 'restart pve-tty-dashboard.service' "$FAKE_SYSTEMCTL_LOG"
    refute grep -q 'getty' "$FAKE_SYSTEMCTL_LOG"
}

@test "setup: declining the welcome exits without writing" {
    answers '1'
    run cli setup
    [ "$status" -eq 1 ]
    [ ! -e "$PTD_CONF" ]
}

@test "setup: cancel then quit exits without writing" {
    answers '0' '1' '0'
    run cli setup
    [ "$status" -eq 1 ]
    [ ! -e "$PTD_CONF" ]
}

@test "setup: cancel then carry on repeats the step" {
    answers '0' '1' '1' '0 800x480' '0 10x20' '1' '0'
    run cli setup
    [ "$status" -eq 1 ]
    grep -c -- '--radiolist Resolution' "$FAKE_WT_LOG" | grep -qx 2
}

@test "config: change one part and save" {
    conf 'GPU="auto"' 'NET_IFACE="vmbr0"'
    answers '0 gpu' '0 none' '0 save'
    FAKE_ACTIVE=1 run cli config
    [ "$status" -eq 0 ]
    grep -qx 'GPU="none"' "$PTD_CONF"
    grep -qx 'restart pve-tty-dashboard.service' "$FAKE_SYSTEMCTL_LOG"
}

@test "config: quitting with changes asks before discarding" {
    conf 'GPU="auto"'
    answers '0 gpu' '0 none' '0 quit' '0'
    run cli config
    [ "$status" -eq 0 ]
    grep -qx 'GPU="auto"' "$PTD_CONF"
}

@test "config without a config file points to setup" {
    run cli config
    [ "$status" -eq 1 ]
    [[ $output == *"Run: pve-tty-dashboard setup"* ]]
}

@test "config show prints the effective config" {
    conf 'NET_IFACE="vmbr1"'
    run cli config show
    [ "$status" -eq 0 ]
    [[ $output == *'NET_IFACE="vmbr1"'* ]]
    [[ $output == *'REFRESH="3"'* ]]
}

@test "preview uses the configured panel size" {
    conf 'SCREEN="800x480"' "FONT=\"$F/fonts/Uni2-TerminusBold20x10.psf.gz\""
    run cli preview
    [ "$status" -eq 0 ]
    clean="$(sed 's/\x1b\[[0-9;?]*[A-Za-z]//g' <<<"$output")"
    [ "$(max_width <<<"$clean")" -le 80 ]
    [ "$(wc -l <<<"$clean")" -le 24 ]
}

@test "enable and disable swap tty1 between the dashboard and getty" {
    run cli enable
    [ "$status" -eq 0 ]
    run cli disable
    [ "$status" -eq 0 ]
    [ "$(cat "$FAKE_SYSTEMCTL_LOG")" = "daemon-reload
disable --now getty@tty1.service
enable --now pve-tty-dashboard.service
disable --now pve-tty-dashboard.service
enable --now getty@tty1.service" ]
}

@test "help, version and unknown commands" {
    run cli help
    [ "$status" -eq 0 ]
    [[ $output == *"pve-tty-dashboard setup"* || $output == *"setup "* ]]
    run cli version
    [ "$output" = "pve-tty-dashboard 1.0.0" ]
    run cli frobnicate
    [ "$status" -eq 2 ]
}
