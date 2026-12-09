# shellcheck shell=bash
# shellcheck disable=SC2154  # settings and helpers come from config.sh, sourced by the caller
# setup.sh: the interactive setup wizard and the config menu (whiptail).
# Sourced by bin/pve-tty-dashboard after common.sh, config.sh, gpu.sh and cfg_load.
# Every step_* function returns 0 when done and 1 when the user pressed Cancel.

WT_BACK="pve-tty-dashboard $PTD_VERSION"

wt() {  # wt <whiptail args>: prints the answer on stdout, returns whiptail's exit code
    whiptail --backtitle "$WT_BACK" "$@" 3>&1 1>&2 2>&3
}

onoff() {  # onoff <test command...>: ON or OFF for checklist and radiolist items
    if "$@"; then echo ON; else echo OFF; fi
}

has_word() {  # has_word <word> <space separated list>
    [[ " $2 " == *" $1 "* ]]
}

# ensure_one_on <array name>: radiolists need one item ON; turn on the first if none is.
ensure_one_on() {
    local -n _arr=$1
    local i
    for (( i = 2; i < ${#_arr[@]}; i += 3 )); do [ "${_arr[i]}" = ON ] && return 0; done
    (( ${#_arr[@]} >= 3 )) && _arr[2]=ON
}

font_name() {
    local cell h w
    cell="$(font_cell "$FONT")"
    if [ -n "$cell" ]; then read -r h w <<<"$cell"; printf "%sx%s font" "$w" "$h"
    elif [ -n "$FONT" ]; then printf "%s" "${FONT##*/}"
    else printf "kernel font"; fi
}

section_desc() {
    case $1 in
        cpu)    echo "CPU usage, load, temperature" ;;
        ram)    echo "memory and swap" ;;
        gpu)    echo "GPU usage" ;;
        net)    echo "network traffic" ;;
        disk)   echo "storage and NAS usage" ;;
        ups)    echo "UPS status" ;;
        guests) echo "VMs and containers" ;;
    esac
}

run_step() {  # run_step <step>: repeat a step until it finishes or the user quits
    until "$1"; do
        wt --title "Quit setup?" --yesno "Quit setup without saving anything?" 8 52 && exit 1
    done
}

# ---- steps ----

step_welcome() {
    if ! ptd_have pveversion; then
        wt --title "Not a Proxmox VE node" --msgbox \
            "pveversion was not found. pve-tty-dashboard reads its data from pvesh, so it has to run on a Proxmox VE node." 10 70
        exit 1
    fi
    wt --title "Welcome" --yesno "This sets up the status dashboard for node '$NODE':

  1. screen size and text size
  2. network interface
  3. storages and NAS shares
  4. UPS
  5. GPU
  6. guests, rows, refresh and colours

Nothing on this node changes until the last step asks you. Continue?" 18 70 || exit 1
}

SCREEN_PRESETS=(
    "800x480:5 and 7 inch panels"
    "1024x600:7 inch panels"
    "1280x720:HD panels"
    "1280x800:10 inch panels"
    "1366x768:laptop panels"
    "1920x1080:Full HD monitors"
)

detect_resolution() {
    local v
    v="$(cat "$PTD_SYSROOT/sys/class/graphics/fb0/virtual_size" 2>/dev/null)"
    [[ $v =~ ^([0-9]+),([0-9]+)$ ]] && echo "${BASH_REMATCH[1]}x${BASH_REMATCH[2]}"
}

step_screen() {
    local det cur p r d items=() preset=0 ans
    det="$(detect_resolution)"
    cur="${SCREEN:-${det:-1024x600}}"
    for p in "${SCREEN_PRESETS[@]}"; do
        r=${p%%:*} d=${p#*:}
        [ "$r" = "$det" ] && { d+=" (detected)"; preset=1; }
        items+=("$r" "$d" "$(onoff [ "$r" = "$cur" ])")
    done
    if [ -n "$det" ] && (( !preset )); then
        items=("$det" "detected on this node" "$(onoff [ "$det" = "$cur" ])" "${items[@]}")
    fi
    items+=(custom "type width x height" OFF)
    ensure_one_on items
    while :; do
        ans="$(wt --title "Screen" --radiolist \
            "Resolution of the screen attached to this node. It decides which text sizes fit." \
            18 64 8 "${items[@]}")" || return 1
        if [ "$ans" = custom ]; then
            ans="$(wt --title "Screen" --inputbox "Width x height in pixels, for example 1024x600:" 9 56 "$cur")" || continue
        fi
        if [[ $ans =~ ^[0-9]{3,5}x[0-9]{3,5}$ ]]; then break; fi
        wt --title "Screen" --msgbox "'$ans' is not WIDTHxHEIGHT." 8 50
    done
    SCREEN=$ans
    step_font
}

step_font() {
    local W=${SCREEN%x*} H=${SCREEN#*x} list f h w c r items=() def="" ans
    list="$(fonts_for_screen "$W" "$H" 80)"
    [ -n "$list" ] || list="$(fonts_for_screen "$W" "$H" 1 | tail -n 1)"
    if [ -z "$list" ]; then
        wt --title "Text size" --msgbox "No Terminus console fonts were found in ${PTD_FONTDIR:-/usr/share/consolefonts}, so the dashboard keeps the kernel's font. The console-setup-linux package provides them." 10 72
        FONT=""
        return 0
    fi
    while read -r f h w c r; do
        [ "$f" = "$FONT" ] && def="${w}x${h}"
    done <<<"$list"
    [ -n "$def" ] || def="$(awk 'NR == 1 { print $3 "x" $2 }' <<<"$list")"
    while read -r f h w c r; do
        items+=("${w}x${h}" "$c columns x $r rows, room for $(guest_capacity "$r") guests" "$(onoff [ "${w}x${h}" = "$def" ])")
    done <<<"$list"
    items+=(kernel "keep the kernel's font" OFF)
    ans="$(wt --title "Text size" --radiolist \
        "Font cell size in pixels (width x height) for $SCREEN. Bigger text reads better from across the room; smaller text fits more guests." \
        18 74 9 "${items[@]}")" || return 1
    if [ "$ans" = kernel ]; then
        FONT=""
    else
        FONT="$(awk -v t="$ans" '$3 "x" $2 == t { print $1; exit }' <<<"$list")"
    fi
}

step_network() {
    local items=() n kind state def ans
    def="$NET_IFACE"
    if ! iface_list | awk -F'\t' -v d="$def" '$1 == d { f = 1 } END { exit !f }'; then
        def="$(iface_list | awk -F'\t' '$2 == "bridge" { print $1; exit }')"
    fi
    while IFS=$'\t' read -r n kind state; do
        items+=("$n" "$kind, $state" "$(onoff [ "$n" = "$def" ])")
    done < <(iface_list)
    if (( ${#items[@]} == 0 )); then
        wt --title "Network" --msgbox "No network interfaces found. Keeping $NET_IFACE." 8 60
        return 0
    fi
    ensure_one_on items
    ans="$(wt --title "Network" --radiolist \
        "Interface for the NET row. On Proxmox the main bridge (usually vmbr0) carries the node's and the guests' traffic." \
        18 70 8 "${items[@]}")" || return 1
    NET_IFACE=$ans
}

step_storage() {
    local rows id type act pct items=() desc ans sel=() total=0
    rows="$(storage_rows "$NODE")"
    if [ -z "$rows" ]; then
        wt --title "Storage" --msgbox "pvesh returned no storages. The DISK row will show every storage it finds later." 9 70
        STORAGES=all
        return 0
    fi
    while IFS=$'\t' read -r id type act pct; do
        total=$(( total + 1 ))
        desc="$type"
        is_network_storage "$type" && desc+=", network share"
        if [ "$act" = 1 ]; then desc+=", ${pct}% used"; else desc+=", offline now"; fi
        items+=("$id" "$desc" "$(onoff storage_selected "$id")")
    done <<<"$rows"
    ans="$(wt --title "Storage and NAS" --checklist \
        "Pick the storages for the DISK row. NAS shares added to Proxmox (NFS, SMB/CIFS, PBS) are listed as network shares and turn red when they go offline.

Ticking all of them also shows storages you add later." \
        20 74 10 "${items[@]}")" || return 1
    read -ra sel <<<"${ans//\"/}"
    if (( ${#sel[@]} == 0 )); then
        wt --title "Storage" --msgbox "No storage picked, so the DISK row will be hidden." 8 60
        STORAGES=all
        SECTIONS="$(for s in $SECTIONS; do [ "$s" = disk ] || printf '%s ' "$s"; done)"
        SECTIONS="${SECTIONS% }"
        [ -n "$SECTIONS" ] || SECTIONS=cpu
        return 0
    fi
    if (( ${#sel[@]} == total )); then
        STORAGES=all
    else
        STORAGES="$(IFS=,; echo "${sel[*]}")"
    fi
    step_storage_labels "${sel[@]}"
    return 0
}

step_storage_labels() {  # step_storage_labels <storage-id>...
    local id ans lab pair items
    local -A labels=()
    local -a pairs=()
    IFS=, read -ra pairs <<<"$STORAGE_LABELS"
    for pair in "${pairs[@]}"; do labels[${pair%%=*}]=${pair#*=}; done
    if wt --title "Storage names" --defaultno --yesno \
        "Give any of these storages a shorter display name? For example 'nas' instead of 'truenas-media-nfs'." 9 72; then
        while :; do
            items=()
            for id in "$@"; do items+=("$id" "${labels[$id]:-(shown as $id)}"); done
            items+=("done" "finished renaming")
            ans="$(wt --title "Storage names" --menu "Pick a storage to rename." 18 70 10 "${items[@]}")" || break
            [ "$ans" = "done" ] && break
            lab="$(wt --title "Rename $ans" --inputbox \
                "Display name for $ans: up to 20 letters, digits, spaces, dots, dashes or underscores. Leave it empty to show the id." \
                10 72 "${labels[$ans]:-}")" || continue
            if [ -z "$lab" ]; then
                unset "labels[$ans]"
            elif [[ $lab =~ ^${_re_label}$ ]]; then
                labels[$ans]=$lab
            else
                wt --title "Storage names" --msgbox "'$lab' has characters that are not allowed." 8 60
            fi
        done
    fi
    STORAGE_LABELS=""
    while read -r id; do
        [ -n "$id" ] && STORAGE_LABELS+="${STORAGE_LABELS:+,}$id=${labels[$id]}"
    done < <(printf '%s\n' "${!labels[@]}" | sort)
}

step_ups() {
    local cur_name=${UPS_NAME%%@*} cur_host=localhost host list name items=() ans st
    local -a dflt=(--defaultno)
    [[ $UPS_NAME == *@* ]] && cur_host=${UPS_NAME#*@}
    [ -n "$UPS_NAME" ] && dflt=()
    if ! wt --title "UPS" "${dflt[@]}" --yesno \
        "Is there a UPS watched by NUT (Network UPS Tools)?

That covers a UPS plugged into this node by USB, and a UPS plugged into a NAS (Synology, QNAP, TrueNAS, Unraid) that runs a NUT server." 12 72; then
        UPS_NAME=""
        return 0
    fi
    if ! ptd_have upsc; then
        wt --title "UPS" --msgbox "The UPS row needs the NUT client. Install it with:

  apt install nut-client

then run 'pve-tty-dashboard config' and pick UPS. Skipping the UPS for now." 13 70
        UPS_NAME=""
        return 0
    fi
    while :; do
        host="$(wt --title "UPS" --inputbox \
            "Address of the NUT server: localhost if the UPS is plugged into this node, or the NAS address, for example 192.168.1.10." \
            10 72 "$cur_host")" || return 1
        if [[ ! $host =~ ^[A-Za-z0-9._:-]+$ ]]; then
            wt --title "UPS" --msgbox "'$host' is not a host name or address." 8 60
            continue
        fi
        list="$(ptd_src upsc-l.txt upsc -l "$host")"
        [ -n "$list" ] && break
        wt --title "UPS" --yesno "No UPS found on $host.

Check that a NUT server runs there and lets this node in. On a Synology or QNAP NAS, turn on the network UPS server and add this node's IP address to its permitted devices.

Try another address?" 15 72 || { UPS_NAME=""; return 0; }
        cur_host=$host
    done
    while read -r name; do
        [ -n "$name" ] && items+=("$name" "on $host" "$(onoff [ "$name" = "$cur_name" ])")
    done <<<"$list"
    ensure_one_on items
    ans="$(wt --title "UPS" --radiolist "Pick the UPS to show." 14 60 6 "${items[@]}")" || return 1
    if [ "$host" = localhost ]; then name=$ans; else name="$ans@$host"; fi
    if ! cfg_valid UPS_NAME "$name"; then
        wt --title "UPS" --msgbox "'$name' is not a UPS name this tool can store." 8 60
        return 1
    fi
    st="$(ptd_src upsc.txt upsc "$name" | awk -F': ' '
        $1 == "ups.status" { s = $2 } $1 == "battery.charge" { c = $2 }
        END { if (s != "") printf "status %s, battery %s%%", s, c }')"
    if [ -n "$st" ]; then
        wt --title "UPS" --yesno "$name reports $st.

Use this UPS?" 10 60 || return 1
    else
        wt --title "UPS" --yesno "Could not read $name right now. Use it anyway?" 8 60 || return 1
    fi
    UPS_NAME=$name
}

step_gpu() {
    local det auto_now items=() v desc ans note=""
    det=" $(gpu_detect | tr '\n' ' ')"
    auto_now="$(gpu_resolve auto)"
    items+=(auto "pick automatically (now: $auto_now)" "$(onoff [ "$GPU" = auto ])")
    for v in intel amd nvidia; do
        case $v in
            intel)  desc="Intel iGPU, uses intel_gpu_top" ;;
            amd)    desc="AMD, amdgpu driver" ;;
            nvidia) desc="NVIDIA, uses nvidia-smi" ;;
        esac
        has_word "$v" "$det" && desc+=" (detected)"
        items+=("$v" "$desc" "$(onoff [ "$GPU" = "$v" ])")
    done
    items+=(none "hide the GPU row" "$(onoff [ "$GPU" = none ])")
    [ -z "${det// /}" ] && note="

No GPU driver was found on the host. A GPU passed through to a VM is not visible here."
    ans="$(wt --title "GPU" --radiolist "GPU for the GPU row.$note" 17 70 6 "${items[@]}")" || return 1
    GPU=$ans
    case "$(gpu_resolve "$GPU")" in
        intel)
            ptd_have intel_gpu_top || wt --title "GPU" --msgbox "Intel GPU usage comes from intel_gpu_top. Install it with:

  apt install intel-gpu-tools" 10 64 ;;
        nvidia)
            ptd_have nvidia-smi || wt --title "GPU" --msgbox "NVIDIA GPU usage comes from nvidia-smi, which ships with the NVIDIA driver." 9 64 ;;
    esac
    return 0
}

step_guests() {
    local ans
    ans="$(wt --title "Guests" --checklist "Which guests should the list show?" 12 64 3 \
        lxc     "containers (LXC)"          "$(onoff [ "$SHOW_LXC" = 1 ])" \
        vms     "virtual machines (QEMU)"   "$(onoff [ "$SHOW_VMS" = 1 ])" \
        stopped "also list stopped guests"  "$(onoff [ "$SHOW_STOPPED" = 1 ])")" || return 1
    ans="${ans//\"/}"
    SHOW_LXC=0 SHOW_VMS=0 SHOW_STOPPED=0
    has_word lxc "$ans" && SHOW_LXC=1
    has_word vms "$ans" && SHOW_VMS=1
    has_word stopped "$ans" && SHOW_STOPPED=1
    return 0
}

step_sections() {
    local s items=() ans picked=() sel=() i j tmp
    for s in $PTD_SECTIONS_ALL; do
        items+=("$s" "$(section_desc "$s")" "$(onoff has_word "$s" "$SECTIONS")")
    done
    while :; do
        ans="$(wt --title "Rows" --checklist "Rows to show on the dashboard." 16 64 7 "${items[@]}")" || return 1
        read -ra picked <<<"${ans//\"/}"
        (( ${#picked[@]} > 0 )) && break
        wt --title "Rows" --msgbox "Pick at least one row." 8 40
    done
    # Rows already shown keep their order; newly ticked rows go after them.
    for s in $SECTIONS; do has_word "$s" "${picked[*]}" && sel+=("$s"); done
    for s in "${picked[@]}"; do has_word "$s" "${sel[*]}" || sel+=("$s"); done
    if (( ${#sel[@]} > 1 )) && wt --title "Rows" --defaultno --yesno \
        "Order, top to bottom:

  ${sel[*]}

Change the order?" 12 64; then
        ans=""
        while :; do
            items=(); i=1
            for s in "${sel[@]}"; do items+=("$s" "$i. $(section_desc "$s")"); i=$(( i + 1 )); done
            items+=("done" "keep this order")
            ans="$(wt --title "Row order" --default-item "${ans:-done}" --menu \
                "Pick a row to move it up one place." 18 64 9 "${items[@]}")" || break
            [ "$ans" = "done" ] && break
            for i in "${!sel[@]}"; do
                if [ "${sel[i]}" = "$ans" ] && (( i > 0 )); then
                    j=$(( i - 1 )); tmp=${sel[j]}; sel[j]=${sel[i]}; sel[i]=$tmp
                    break
                fi
            done
        done
    fi
    SECTIONS="${sel[*]}"
}

ask_value() {  # ask_value <KEY> <prompt>
    local v
    while :; do
        v="$(wt --title "Refresh and colours" --inputbox "$2" 10 72 "${!1}")" || return 1
        if cfg_valid "$1" "$v"; then printf -v "$1" '%s' "$v"; return 0; fi
        wt --title "Refresh and colours" --msgbox "'$v' is not valid here." 8 50
    done
}

ask_pair() {  # ask_pair <CPU|MEM|DISK|TEMP>
    local w="${1}_WARN" c="${1}_CRIT" v a b name unit="percent"
    case $1 in
        CPU)  name="CPU and GPU usage" ;;
        MEM)  name="Memory usage" ;;
        DISK) name="Storage usage" ;;
        TEMP) name="CPU temperature"; unit="degrees C" ;;
    esac
    while :; do
        v="$(wt --title "Refresh and colours" --inputbox \
            "$name: the value where it turns yellow, then where it turns red ($unit), separated by a space." \
            10 72 "${!w} ${!c}")" || return 1
        read -r a b _ <<<"$v"
        if cfg_valid "$w" "${a:-x}" && cfg_valid "$c" "${b:-x}" && (( a < b )); then
            printf -v "$w" '%s' "$a"
            printf -v "$c" '%s' "$b"
            return 0
        fi
        wt --title "Refresh and colours" --msgbox "Enter two numbers, the first lower than the second." 8 60
    done
}

step_thresholds() {
    local ans k g
    ans="$(wt --title "Refresh and colours" --menu \
        "Refresh every ${REFRESH}s, pages turn every ${PAGE_SECONDS}s. Yellow/red at: CPU ${CPU_WARN}/${CPU_CRIT}%, memory ${MEM_WARN}/${MEM_CRIT}%, storage ${DISK_WARN}/${DISK_CRIT}%, temperature ${TEMP_WARN}/${TEMP_CRIT} C." \
        15 74 3 \
        keep      "keep these values" \
        defaults  "reset to the defaults" \
        customize "change them")" || return 1
    case $ans in
        keep) return 0 ;;
        defaults)
            for k in REFRESH PAGE_SECONDS CPU_WARN CPU_CRIT MEM_WARN MEM_CRIT DISK_WARN DISK_CRIT TEMP_WARN TEMP_CRIT; do
                printf -v "$k" '%s' "$(cfg_default_of "$k")"
            done
            return 0 ;;
    esac
    ask_value REFRESH "Seconds between refreshes (1 to 3600). Reading an Intel GPU adds about 2 seconds." || return 1
    ask_value PAGE_SECONDS "Seconds per page when the guests do not fit on one screen (2 to 3600)." || return 1
    for g in $PTD_THRESHOLD_GROUPS; do ask_pair "$g" || return 1; done
}

setup_summary() {
    local guests="" ups="${UPS_NAME:-none}"
    (( SHOW_LXC )) && guests+="containers "
    (( SHOW_VMS )) && guests+="VMs "
    (( SHOW_STOPPED )) && guests+="(stopped too)"
    printf '%s\n' \
        "Screen:   ${SCREEN:-not set}, $(font_name)" \
        "Network:  $NET_IFACE" \
        "Storage:  $STORAGES" \
        "UPS:      $ups" \
        "GPU:      $GPU" \
        "Guests:   ${guests:-none}" \
        "Rows:     $SECTIONS" \
        "Refresh:  every ${REFRESH}s"
}

step_finish() {
    wt --title "Save" --yesno "$(setup_summary)

Save this to $PTD_CONF?" 18 74 || return 1
    if ! cfg_write; then
        echo "pve-tty-dashboard: could not write $PTD_CONF" >&2
        exit 1
    fi
    echo "Saved $PTD_CONF. This is how the dashboard will look on your screen:"
    echo
    ptd_preview
    echo
    printf 'Press Enter to continue. '
    read -r _ || true
    echo
    if ptd_is_active; then
        ptd_apply
    elif wt --title "Take over tty1?" --yesno "Show the dashboard on tty1 now?

This replaces the tty1 login prompt. tty2 to tty6 keep theirs (plug in a keyboard and press Ctrl+Alt+F2). SSH and the web UI are not touched.

Undo any time with: pve-tty-dashboard disable" 15 72; then
        ptd_enable && echo "The dashboard now owns tty1. Undo with: pve-tty-dashboard disable"
    else
        echo "Not enabled yet. Turn it on with: pve-tty-dashboard enable"
    fi
    return 0
}

# ---- entry points ----

wizard_setup() {
    NODE="$(ptd_node)"
    step_welcome
    run_step step_screen
    run_step step_network
    run_step step_storage
    run_step step_ups
    run_step step_gpu
    run_step step_guests
    run_step step_sections
    run_step step_thresholds
    run_step step_finish
}

wizard_config_menu() {
    local ans changed=0
    if [ ! -r "$PTD_CONF" ]; then
        echo "No configuration yet. Run: pve-tty-dashboard setup" >&2
        exit 1
    fi
    NODE="$(ptd_node)"
    while :; do
        ans="$(wt --title "Configure" --menu "Pick a part to change, then save." 20 74 10 \
            screen  "screen and text size ($SCREEN, $(font_name))" \
            network "network interface ($NET_IFACE)" \
            storage "storages and NAS shares ($STORAGES)" \
            ups     "UPS (${UPS_NAME:-none})" \
            gpu     "GPU ($GPU)" \
            guests  "which guests are listed" \
            rows    "rows and their order" \
            colours "refresh and colour thresholds" \
            save    "save and apply" \
            quit    "quit without saving")" || ans=quit
        case $ans in
            screen)  step_screen     && changed=1 ;;
            network) step_network    && changed=1 ;;
            storage) step_storage    && changed=1 ;;
            ups)     step_ups        && changed=1 ;;
            gpu)     step_gpu        && changed=1 ;;
            guests)  step_guests     && changed=1 ;;
            rows)    step_sections   && changed=1 ;;
            colours) step_thresholds && changed=1 ;;
            save)
                cfg_write || { echo "pve-tty-dashboard: could not write $PTD_CONF" >&2; exit 1; }
                echo "Saved $PTD_CONF."
                ptd_apply
                return 0 ;;
            quit)
                if (( changed )) && ! wt --title "Quit" --yesno "Discard your changes?" 8 44; then
                    continue
                fi
                return 0 ;;
        esac
    done
}
