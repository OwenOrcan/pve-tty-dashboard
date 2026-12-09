# shellcheck shell=bash
# shellcheck disable=SC2034  # the settings are read by the scripts that source this file
# config.sh: defaults, parser and writer for /etc/pve-tty-dashboard.conf.
#
# The file holds KEY="value" lines. It is parsed, never sourced: the renderer runs as root,
# so only known keys with values that pass validation are accepted. Anything else is
# reported in CFG_ERRORS and the default stays in place.

PTD_CONF="${PTD_CONF:-/etc/pve-tty-dashboard.conf}"

PTD_KEYS=(
    SCREEN FONT NET_IFACE STORAGES STORAGE_LABELS UPS_NAME GPU
    SHOW_LXC SHOW_VMS SHOW_STOPPED SECTIONS REFRESH PAGE_SECONDS
    CPU_WARN CPU_CRIT MEM_WARN MEM_CRIT DISK_WARN DISK_CRIT TEMP_WARN TEMP_CRIT
)
PTD_SECTIONS_ALL="cpu ram gpu net disk ups guests"
PTD_THRESHOLD_GROUPS="CPU MEM DISK TEMP"

cfg_defaults() {
    SCREEN="" FONT="" NET_IFACE="vmbr0"
    STORAGES="all" STORAGE_LABELS=""
    UPS_NAME="" GPU="auto"
    SHOW_LXC=1 SHOW_VMS=1 SHOW_STOPPED=1
    SECTIONS="$PTD_SECTIONS_ALL"
    REFRESH=3 PAGE_SECONDS=10
    CPU_WARN=60  CPU_CRIT=85
    MEM_WARN=60  MEM_CRIT=85
    DISK_WARN=60 DISK_CRIT=85
    TEMP_WARN=65 TEMP_CRIT=78
}

# cfg_default_of <KEY>: the default value of one key.
cfg_default_of() {
    ( cfg_defaults; printf '%s' "${!1}" )
}

_re_id='[A-Za-z0-9][A-Za-z0-9._-]*'
_re_label='[A-Za-z0-9._ -]{1,20}'

# cfg_valid <KEY> <value>: true if KEY is known and value is acceptable for it.
cfg_valid() {
    local k=$1 v=$2 w seen=" "
    case $k in
        SCREEN)         [[ -z $v || $v =~ ^[0-9]{3,5}x[0-9]{3,5}$ ]] ;;
        FONT)           [[ -z $v || $v =~ ^/[A-Za-z0-9._/-]+$ ]] ;;
        NET_IFACE)      [[ $v =~ ^[A-Za-z0-9._-]{1,15}$ ]] ;;
        STORAGES)       [[ $v == all || $v =~ ^${_re_id}(,${_re_id})*$ ]] ;;
        STORAGE_LABELS) [[ -z $v || $v =~ ^${_re_id}=${_re_label}(,${_re_id}=${_re_label})*$ ]] ;;
        UPS_NAME)       [[ -z $v || $v =~ ^${_re_id}(@[A-Za-z0-9._:-]+)?$ ]] ;;
        GPU)            [[ $v =~ ^(auto|intel|amd|nvidia|none)$ ]] ;;
        SHOW_LXC|SHOW_VMS|SHOW_STOPPED) [[ $v =~ ^[01]$ ]] ;;
        SECTIONS)
            [ -n "$v" ] || return 1
            for w in $v; do
                [[ " $PTD_SECTIONS_ALL " == *" $w "* ]] || return 1
                [[ $seen == *" $w "* ]] && return 1
                seen+="$w "
            done ;;
        REFRESH)        [[ $v =~ ^[1-9][0-9]{0,3}$ ]] && (( v >= 1 && v <= 3600 )) ;;
        PAGE_SECONDS)   [[ $v =~ ^[1-9][0-9]{0,3}$ ]] && (( v >= 2 && v <= 3600 )) ;;
        CPU_*|MEM_*|DISK_*) [[ $v =~ ^[1-9][0-9]{0,2}$ ]] && (( v >= 1 && v <= 100 )) ;;
        TEMP_*)         [[ $v =~ ^[1-9][0-9]{0,2}$ ]] && (( v >= 1 && v <= 150 )) ;;
        *)              return 1 ;;
    esac
}

# cfg_pair_ok <GROUP>: true if GROUP_WARN is below GROUP_CRIT.
cfg_pair_ok() {
    local w="${1}_WARN" c="${1}_CRIT"
    (( ${!w} < ${!c} ))
}

# cfg_load: defaults, then the config file on top. Problems go to CFG_ERRORS.
cfg_load() {
    local line key val n=0 g
    cfg_defaults
    CFG_ERRORS=()
    [ -r "$PTD_CONF" ] || return 0
    while IFS= read -r line || [ -n "$line" ]; do
        n=$(( n + 1 ))
        line=${line%$'\r'}
        [[ $line =~ ^[[:space:]]*(#.*)?$ ]] && continue
        if [[ $line =~ ^[[:space:]]*([A-Z_]+)=(.*)$ ]]; then
            key=${BASH_REMATCH[1]} val=${BASH_REMATCH[2]}
            if [[ $val =~ ^\"(.*)\"$ ]] || [[ $val =~ ^\'(.*)\'$ ]]; then val=${BASH_REMATCH[1]}; fi
            if cfg_valid "$key" "$val"; then
                printf -v "$key" '%s' "$val"
            else
                CFG_ERRORS+=("line $n: ignored $key (unknown key or invalid value)")
            fi
        else
            CFG_ERRORS+=("line $n: not a KEY=value line")
        fi
    done < "$PTD_CONF"
    for g in $PTD_THRESHOLD_GROUPS; do
        if ! cfg_pair_ok "$g"; then
            CFG_ERRORS+=("${g}_WARN must be below ${g}_CRIT, using defaults for both")
            printf -v "${g}_WARN" '%s' "$(cfg_default_of "${g}_WARN")"
            printf -v "${g}_CRIT" '%s' "$(cfg_default_of "${g}_CRIT")"
        fi
    done
}

# cfg_dump: the effective configuration as KEY="value" lines.
cfg_dump() {
    local k
    for k in "${PTD_KEYS[@]}"; do printf '%s="%s"\n' "$k" "${!k}"; done
}

# cfg_write: write the current values to PTD_CONF atomically.
cfg_write() {
    local tmp
    tmp="$(mktemp "${PTD_CONF}.XXXXXX")" || return 1
    {
        echo "# pve-tty-dashboard configuration, written by 'pve-tty-dashboard setup'."
        echo "# Change it with 'pve-tty-dashboard config'. Hand edits work too: one KEY=\"value\" per line."
        cfg_dump
    } > "$tmp" && chmod 644 "$tmp" && mv -f "$tmp" "$PTD_CONF"
}

# label_for <storage-id>: display name from STORAGE_LABELS, or the id itself.
label_for() {
    local pair
    local IFS=,
    for pair in $STORAGE_LABELS; do
        [ "${pair%%=*}" = "$1" ] && { printf '%s' "${pair#*=}"; return; }
    done
    printf '%s' "$1"
}

# storage_selected <storage-id>: true if STORAGES includes it.
storage_selected() {
    [ "$STORAGES" = all ] && return 0
    [[ ",$STORAGES," == *",$1,"* ]]
}
