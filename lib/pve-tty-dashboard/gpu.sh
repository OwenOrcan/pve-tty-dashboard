# shellcheck shell=bash
# gpu.sh: GPU detection and sampling.
#
# Every sampler prints one tab-separated line and returns 0, or prints nothing and returns 1:
#   busy% <TAB> render% <TAB> video% <TAB> MHz <TAB> watts
# render% and video% are "-" when the vendor's tooling does not report them separately.

# gpu_detect: vendors found on this node, one per line, in card order.
gpu_detect() {
    local card drv v seen=" "
    for card in "$PTD_SYSROOT"/sys/class/drm/card*; do
        [[ $card =~ /card[0-9]+$ ]] || continue          # skip connectors (card0-HDMI-A-1)
        drv="$(sed -n 's/^DRIVER=//p' "$card/device/uevent" 2>/dev/null)"
        case $drv in
            i915|xe) v=intel ;;
            amdgpu)  v=amd ;;
            nvidia)  v=nvidia ;;
            *)       continue ;;
        esac
        [[ $seen == *" $v "* ]] && continue
        seen+="$v "
        echo "$v"
    done
    # The proprietary NVIDIA driver only creates a drm card when nvidia-drm is loaded.
    if [[ $seen != *" nvidia "* ]] && [ -z "${PTD_FIXTURES:-}" ] &&
        command -v nvidia-smi >/dev/null 2>&1 && nvidia-smi -L >/dev/null 2>&1; then
        echo nvidia
    fi
}

# gpu_resolve <GPU setting>: the backend to use (intel, amd, nvidia or none).
gpu_resolve() {
    local v
    case $1 in
        auto) v="$(gpu_detect | head -n 1)"; echo "${v:-none}" ;;
        *)    echo "$1" ;;
    esac
}

# intel_gpu_top -J emits a JSON array as a stream; keep the last COMPLETE object.
_gpu_last_object() {
    awk '
        { n = split($0, _a, "{") - 1; m = split($0, _b, "}") - 1
          if (depth == 0 && n == 0) next
          nd = depth + n - m; line = $0
          if (nd == 0) sub(/,[[:space:]]*$/, "", line)
          buf = buf line "\n"; depth = nd
          if (depth == 0) { obj = buf; buf = "" } }
        END { printf "%s", obj }'
}

gpu_sample_intel() {
    local json
    json="$(ptd_src intel_gpu_top.json timeout -k 1 2.2 intel_gpu_top -J -s 250 | _gpu_last_object)"
    [ -n "$json" ] || return 1
    jq -r 'def eng(n): ((.engines[n] // .engines[n + "/0"] // {busy: 0}).busy // 0);
        [ ([eng("Render/3D"), eng("Video"), eng("VideoEnhance")] | max),
          eng("Render/3D"),
          ([eng("Video"), eng("VideoEnhance")] | max),
          (.frequency.actual // 0),
          (.power.Package // .power.GPU // 0) ] | @tsv' <<<"$json" 2>/dev/null |
        awk -F'\t' 'NF == 5 { printf "%d\t%d\t%d\t%d\t%.1f\n", $1, $2, $3, $4, $5; ok = 1 }
                    END { exit !ok }'
}

# AMD: amdgpu exposes everything in sysfs, no extra tools needed.
gpu_sample_amd() {
    local card dev busy mhz=0 w=0 hw
    for card in "$PTD_SYSROOT"/sys/class/drm/card*; do
        [[ $card =~ /card[0-9]+$ ]] || continue
        dev="$card/device"
        [ -r "$dev/gpu_busy_percent" ] || continue
        busy="$(cat "$dev/gpu_busy_percent")"
        [ -r "$dev/pp_dpm_sclk" ] &&
            mhz="$(awk '/\*/ { gsub(/[^0-9]/, "", $2); print $2; exit }' "$dev/pp_dpm_sclk")"
        for hw in "$dev"/hwmon/hwmon*; do
            if [ -r "$hw/power1_average" ]; then w="$(awk '{ printf "%.1f", $1 / 1e6 }' "$hw/power1_average")"; break; fi
            if [ -r "$hw/power1_input" ];   then w="$(awk '{ printf "%.1f", $1 / 1e6 }' "$hw/power1_input")"; break; fi
        done
        printf '%d\t-\t-\t%d\t%s\n' "${busy:-0}" "${mhz:-0}" "$w"
        return 0
    done
    return 1
}

gpu_sample_nvidia() {
    local out
    out="$(ptd_src nvidia-smi.csv nvidia-smi --query-gpu=utilization.gpu,clocks.gr,power.draw \
        --format=csv,noheader,nounits | head -n 1)"
    [ -n "$out" ] || return 1
    awk -F', *' '{ printf "%d\t-\t-\t%d\t%.1f\n", $1 + 0, $2 + 0, $3 + 0 }' <<<"$out"
}

# gpu_sample <backend>: dispatch to the vendor sampler.
gpu_sample() {
    case $1 in
        intel)  gpu_sample_intel ;;
        amd)    gpu_sample_amd ;;
        nvidia) gpu_sample_nvidia ;;
        *)      return 1 ;;
    esac
}
