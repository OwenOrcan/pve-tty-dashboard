# shellcheck shell=bash
# common.sh: helpers shared by the renderer, the setup wizard and the CLI.
#
# Test hooks, never needed in normal use:
#   PTD_FIXTURES=<dir>  read command output (pvesh, upsc, intel_gpu_top, ...) from files in <dir>
#   PTD_SYSROOT=<dir>   prefix for every /proc and /sys read
#   PTD_FONTDIR=<dir>   console font directory (default /usr/share/consolefonts)

PTD_SYSROOT="${PTD_SYSROOT:-}"

# ptd_src <fixture-file> <command> [args...]
# Runs the command, or prints the fixture file when PTD_FIXTURES is set. stderr is dropped.
ptd_src() {
    if [ -n "${PTD_FIXTURES:-}" ]; then
        cat "$PTD_FIXTURES/$1" 2>/dev/null
    else
        shift
        "$@" 2>/dev/null
    fi
}

# ptd_have <command>: true if the command exists (always true in fixture mode).
ptd_have() {
    [ -n "${PTD_FIXTURES:-}" ] || command -v "$1" >/dev/null 2>&1
}

ptd_node() {
    ptd_src hostname hostname
}

# storage_rows <node>: one line per enabled storage, sorted by name:
#   id <TAB> type <TAB> active(0|1) <TAB> used-percent
storage_rows() {
    ptd_src storage.json timeout 15 pvesh get "/nodes/$1/storage" --output-format json |
        jq -r 'if type == "array" then . else [] end
            | map(select((.enabled // 1) == 1))
            | sort_by(.storage)[]
            | [ .storage, (.type // "?"), (.active // 0),
                ((if .used_fraction then .used_fraction
                  elif (.total // 0) > 0 then (.used // 0) / .total
                  else 0 end) * 100 | floor) ]
            | @tsv' 2>/dev/null
}

# Storage types that live on another machine (shown as "network share" in setup).
is_network_storage() {
    case $1 in
        nfs|cifs|pbs|cephfs|rbd|iscsi|iscsidirect|glusterfs|esxi) return 0 ;;
        *) return 1 ;;
    esac
}

# iface_list: network interfaces worth showing, one per line: name <TAB> kind <TAB> state
iface_list() {
    local d n kind
    for d in "$PTD_SYSROOT"/sys/class/net/*; do
        [ -d "$d" ] || continue          # skip files such as bonding_masters
        n=${d##*/}
        case $n in lo|veth*|tap*|fwbr*|fwpr*|fwln*) continue ;; esac
        if   [ -d "$d/bridge" ];  then kind=bridge
        elif [ -d "$d/bonding" ]; then kind=bond
        elif [ -e "$d/device" ];  then kind=nic
        else                           kind=virtual; fi
        printf '%s\t%s\t%s\n' "$n" "$kind" "$(cat "$d/operstate" 2>/dev/null || echo unknown)"
    done
}

# font_cell <font-path>: prints "height width" for a Terminus console font, or nothing.
font_cell() {
    local b=${1##*/}
    if [[ $b =~ ^Uni2-Terminus(Bold)?([0-9]+)x([0-9]+)\.psf(\.gz)?$ ]]; then
        echo "${BASH_REMATCH[2]} ${BASH_REMATCH[3]}"
    elif [[ $b =~ ^Uni2-Terminus(Bold)?(14|16)\.psf(\.gz)?$ ]]; then
        echo "${BASH_REMATCH[2]} 8"
    fi
}

# font_list: one Terminus font per cell height, Bold preferred, largest first: "height width path"
font_list() {
    local dir="${PTD_FONTDIR:-/usr/share/consolefonts}" f cell h w bold
    local -A best=()
    for f in "$dir"/Uni2-Terminus*.psf.gz; do
        [ -e "$f" ] || continue
        cell="$(font_cell "$f")"
        [ -n "$cell" ] || continue
        read -r h w <<<"$cell"
        bold=0; [[ ${f##*/} == Uni2-TerminusBold* ]] && bold=1
        if [ -z "${best[$h]:-}" ] || (( bold )); then best[$h]="$w $f"; fi
    done
    for h in "${!best[@]}"; do echo "$h ${best[$h]}"; done | sort -n -r -k1,1
}

# fonts_for_screen <width> <height> [min-cols]: fonts giving at least min-cols (default 80)
# columns, largest first: "path height width cols rows"
fonts_for_screen() {
    local W=$1 H=$2 min=${3:-80} h w f
    font_list | while read -r h w f; do
        (( W / w >= min )) && printf '%s %d %d %d %d\n' "$f" "$h" "$w" $(( W / w )) $(( H / h ))
    done
}

# panel_geometry: "cols rows" of the configured screen and font, or nothing if unknown.
panel_geometry() {
    local cell h w
    [[ ${SCREEN:-} =~ ^([0-9]+)x([0-9]+)$ ]] || return 0
    cell="$(font_cell "${FONT:-}")"
    if [ -n "$cell" ]; then read -r h w <<<"$cell"; else h=16 w=8; fi
    echo "$(( ${SCREEN%x*} / w )) $(( ${SCREEN#*x} / h ))"
}

# guest_capacity <rows>: how many guest rows fit with the current SECTIONS.
guest_capacity() {
    local n=5 s   # 3 header lines + blank line and footer
    for s in ${SECTIONS:-}; do
        if [ "$s" = guests ]; then n=$(( n + 3 )); else n=$(( n + 1 )); fi
    done
    local c=$(( $1 - n ))
    (( c < 0 )) && c=0
    echo "$c"
}
