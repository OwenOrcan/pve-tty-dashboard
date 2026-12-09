#!/usr/bin/env bats
# Config parser, font picker and data helpers.

load helper

setup() {
    setup_env
    load_lib
}

@test "defaults apply when there is no config file" {
    rm -f "$PTD_CONF"
    cfg_load
    [ "${#CFG_ERRORS[@]}" -eq 0 ]
    [ "$NET_IFACE" = vmbr0 ]
    [ "$SECTIONS" = "cpu ram gpu net disk ups guests" ]
    [ "$REFRESH" = 3 ]
}

@test "valid values load, with or without quotes" {
    conf '# comment' '' 'NET_IFACE=vmbr1' "UPS_NAME='ups@192.168.1.10'" 'STORAGE_LABELS="nas=My NAS"'
    cfg_load
    [ "${#CFG_ERRORS[@]}" -eq 0 ]
    [ "$NET_IFACE" = vmbr1 ]
    [ "$UPS_NAME" = "ups@192.168.1.10" ]
    [ "$STORAGE_LABELS" = "nas=My NAS" ]
}

@test "the config file is never executed" {
    conf "NET_IFACE=\$(touch $BATS_TEST_TMPDIR/pwned)" "FONT=\`touch $BATS_TEST_TMPDIR/pwned\`"
    cfg_load
    [ ! -e "$BATS_TEST_TMPDIR/pwned" ]
    [ "$NET_IFACE" = vmbr0 ]
    [ "${#CFG_ERRORS[@]}" -eq 2 ]
}

@test "unknown keys and malformed lines are reported" {
    conf 'PATH=/tmp' 'just words'
    cfg_load
    [ "${#CFG_ERRORS[@]}" -eq 2 ]
    [[ ${CFG_ERRORS[0]} == *"ignored PATH"* ]]
    [[ ${CFG_ERRORS[1]} == *"not a KEY=value line"* ]]
}

@test "numbers with leading zeros or out of range are rejected" {
    refute cfg_valid REFRESH 08
    refute cfg_valid REFRESH 0
    refute cfg_valid CPU_WARN 101
    cfg_valid CPU_WARN 100
    cfg_valid TEMP_CRIT 105
}

@test "SECTIONS rejects unknown and repeated rows" {
    cfg_valid SECTIONS "cpu guests"
    refute cfg_valid SECTIONS "cpu cpu"
    refute cfg_valid SECTIONS "cpu fans"
    refute cfg_valid SECTIONS ""
}

@test "a warn threshold at or above crit falls back to the defaults" {
    conf 'CPU_WARN=90' 'CPU_CRIT=80'
    cfg_load
    [ "$CPU_WARN" = 60 ]
    [ "$CPU_CRIT" = 85 ]
    [[ ${CFG_ERRORS[0]} == *"CPU_WARN must be below CPU_CRIT"* ]]
}

@test "cfg_write output loads back unchanged" {
    cfg_defaults
    STORAGES="local,nas" STORAGE_LABELS="nas=Big NAS" SECTIONS="guests cpu" UPS_NAME="ups@nas.lan"
    cfg_write
    before="$(cfg_dump)"
    cfg_load
    [ "${#CFG_ERRORS[@]}" -eq 0 ]
    [ "$(cfg_dump)" = "$before" ]
}

@test "label_for and storage_selected" {
    STORAGE_LABELS="nas=Big NAS,pbs=Backups" STORAGES="local,nas"
    [ "$(label_for nas)" = "Big NAS" ]
    [ "$(label_for local)" = local ]
    storage_selected nas
    refute storage_selected pbs
    STORAGES=all
    storage_selected pbs
}

@test "font picker: largest Bold Terminus font with 80+ columns comes first" {
    run fonts_for_screen 1024 600
    first="$(head -n 1 <<<"$output")"
    [[ $first == *"/Uni2-TerminusBold24x12.psf.gz 24 12 85 25" ]]
    [[ $output == *"/Uni2-TerminusBold20x10.psf.gz 20 10 102 30"* ]]
    [[ $output != *"Uni2-Terminus20x10"* ]]
    [[ $output != *"VGA"* ]]
    [[ $output != *"Lat15"* ]]
}

@test "font picker on an 800x480 panel" {
    run fonts_for_screen 800 480
    [[ $(head -n 1 <<<"$output") == *"Bold20x10.psf.gz 20 10 80 24" ]]
}

@test "panel_geometry from SCREEN and FONT" {
    SCREEN=1024x600 FONT=/usr/share/consolefonts/Uni2-TerminusBold20x10.psf.gz
    [ "$(panel_geometry)" = "102 30" ]
    SCREEN=""
    [ -z "$(panel_geometry)" ]
}

@test "iface_list skips loopback, veth, tap and non-interface files" {
    run iface_list
    [[ $output == *$'vmbr0\tbridge\tup'* ]]
    [[ $output == *$'enp1s0\tnic\tup'* ]]
    [[ $output != *"lo"$'\t'* ]]
    [[ $output != *"veth"* ]]
    [[ $output != *"tap"* ]]
    [[ $output != *"bonding_masters"* ]]
}

@test "storage_rows skips disabled storages" {
    run storage_rows pve
    [ "$(wc -l <<<"$output")" -eq 4 ]
    [[ $output == *$'pbs\tpbs\t0\t0'* ]]
    [[ $output != *"old-usb"* ]]
}

@test "gpu_detect finds the Intel card and skips connectors" {
    [ "$(gpu_detect)" = intel ]
    [ "$(gpu_resolve auto)" = intel ]
    [ "$(gpu_resolve none)" = none ]
}

@test "intel sampler keeps the last complete JSON object" {
    run gpu_sample_intel
    [ "$output" = $'40\t12\t40\t350\t28.6' ]
}
