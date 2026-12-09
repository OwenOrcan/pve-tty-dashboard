#!/usr/bin/env bats
# Renderer output against the fixtures.

bats_require_minimum_version 1.5.0
load helper

setup() {
    setup_env
}

@test "full frame at 102x30 shows every section" {
    conf 'UPS_NAME="ups"'
    run frame 102 30
    [ "$status" -eq 0 ]
    [[ $output == *"pve "*"PVE 9.1.2"*"up 10d 2h 0m"* ]]
    [[ $output == *"Wed 2026-12-09 12:00"* ]]
    [[ $output == *"load 1.77 2.02 2.12"*"62"*"C"* ]]
    [[ $output == *"8.2G/31.0G   swap 3.2G/8.0G"* ]]
    [[ $output == *"render 12%  video 40%  350MHz  28.6W"* ]]
    [[ $output == *"NET  vmbr0  rx"* ]]
    [[ $output == *"DISK local 21%   local-lvm 24%   nas-media 88%   pbs offline"* ]]
    [[ $output == *"UPS  ONLINE   batt 100%   load 15%   120.0V   ~48m runtime"* ]]
    [[ $output == *"GUESTS  4/6 running"* ]]
}

@test "guests are sorted by id, templates and disabled storages are left out" {
    run frame 102 30
    [[ $output != *"debian-template"* ]]
    [[ $output != *"old-usb"* ]]
    ids="$(grep -E '^ +[0-9]+  (CT|VM) ' <<<"$output" | awk '{ print $1 }' | tr '\n' ' ')"
    [ "$ids" = "100 101 102 103 200 201 " ]
}

@test "every line fits 80 columns" {
    run frame 80 24
    [ "$(max_width <<<"$output")" -le 80 ]
}

@test "guests page when they do not fit" {
    run frame 80 16
    [ "$(wc -l <<<"$output")" -eq 16 ]
    [[ $output =~ page\ [12]/2 ]]
}

@test "SECTIONS hides rows and sets their order" {
    conf 'SECTIONS="guests cpu"'
    run frame 102 30
    [[ $output != *" RAM "* ]]
    [[ $output != *" DISK "* ]]
    [[ $output != *" UPS "* ]]
    guests_line="$(grep -n 'GUESTS' <<<"$output" | cut -d: -f1)"
    cpu_line="$(grep -n '^ CPU ' <<<"$output" | cut -d: -f1)"
    [ "$guests_line" -lt "$cpu_line" ]
}

@test "SHOW_STOPPED=0 hides stopped guests" {
    conf 'SHOW_STOPPED=0'
    run frame 102 30
    [[ $output != *"backup"* ]]
    [[ $output != *"win11"* ]]
    [[ $output == *"GUESTS  4/6 running"* ]]
}

@test "SHOW_VMS=0 lists containers only" {
    conf 'SHOW_VMS=0'
    run frame 102 30
    [[ $output != *"homeassistant"* ]]
    [[ $output == *"GUESTS  3/4 running"* ]]
}

@test "STORAGES and STORAGE_LABELS pick and rename storages" {
    conf 'STORAGES="local,nas-media"' 'STORAGE_LABELS="nas-media=NAS"'
    run frame 102 30
    [[ $output == *"DISK local 21%   NAS 88%"* ]]
    [[ $output != *"pbs"* ]]
}

@test "long storage lists wrap instead of running off the screen" {
    conf 'STORAGE_LABELS="local=a-very-long-name-01,local-lvm=a-very-long-name-02,nas-media=a-very-long-name-03,pbs=a-very-long-name-04"'
    run frame 80 30
    [ "$(max_width <<<"$output")" -le 80 ]
    [[ $output == *"a-very-long-name-04 offline"* ]]
}

@test "UPS row is hidden without UPS_NAME" {
    conf 'UPS_NAME=""'
    run frame 102 30
    [[ $output != *" UPS "* ]]
}

@test "GPU=none hides the GPU row" {
    conf 'GPU="none"'
    run frame 102 30
    [[ $output != *" GPU "* ]]
}

@test "GPU=nvidia reads nvidia-smi output" {
    conf 'GPU="nvidia"'
    run frame 102 30
    [[ $output == *" GPU "*" 12%   1350MHz  31."*"W"* ]]
    [[ $output != *"render"* ]]
}

@test "GPU=amd reads amdgpu sysfs" {
    cp -r "$F/root" "$BATS_TEST_TMPDIR/root"
    dev="$BATS_TEST_TMPDIR/root/sys/class/drm/card0/device"
    printf 'DRIVER=amdgpu\n' > "$dev/uevent"
    echo 33 > "$dev/gpu_busy_percent"
    printf '0: 500Mhz\n1: 2100Mhz *\n' > "$dev/pp_dpm_sclk"
    mkdir -p "$dev/hwmon/hwmon3"
    echo 45000000 > "$dev/hwmon/hwmon3/power1_average"
    export PTD_SYSROOT="$BATS_TEST_TMPDIR/root"
    conf 'GPU="auto"'
    run frame 102 30
    [[ $output == *" GPU "*" 33%   2100MHz  45.0W"* ]]
}

@test "a missing interface is reported, not fatal" {
    conf 'NET_IFACE="vmbr9"'
    run frame 102 30
    [ "$status" -eq 0 ]
    [[ $output == *"NET  vmbr9  interface not found"* ]]
}

@test "a bad config line is ignored with a message on stderr" {
    conf 'REFRESH=0' 'this is not config'
    run --separate-stderr frame 102 30
    [ "$status" -eq 0 ]
    [[ $stderr == *"line 1: ignored REFRESH"* ]]
    [[ $stderr == *"line 2: not a KEY=value line"* ]]
}

@test "the footer gives way when that avoids paging" {
    run frame 80 18
    [ "$(wc -l <<<"$output")" -le 18 ]
    [[ $output != *"page "* ]]
    [[ $output != *"auto-refresh"* ]]
    [[ $output == *"win11"* ]]
}
