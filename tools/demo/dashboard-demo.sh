#!/usr/bin/env bash
# dashboard-demo.sh: run the real render loop against made-up data that changes twice a
# second, for the README GIF. Needs bash, jq and awk; touches nothing outside a temp dir.
# usage: dashboard-demo.sh [cols] [rows]

set -u
repo="$(cd "$(dirname "$(readlink -f "$0")")/../.." && pwd)"
cols="${1:-102}" rows="${2:-30}"
work="$(mktemp -d)"
mut=""
cleanup() { [ -n "$mut" ] && kill "$mut" 2>/dev/null; rm -rf "$work"; }
trap cleanup EXIT
trap 'exit 0' TERM INT

cp -r "$repo/tests/fixtures/basic/." "$work/"
R="$work/root"

cat > "$work/conf" <<'EOF'
REFRESH="1"
UPS_NAME="ups"
STORAGE_LABELS="nas-media=NAS"
EOF

# name, type, status, base cpu (fraction), mem MiB, max MiB
guests='[
  ["100","CT","dns","running",0.01,48,512],
  ["101","CT","reverse-proxy","running",0.03,96,1024],
  ["102","CT","media","running",0.38,6800,8192],
  ["103","CT","nextcloud","running",0.06,1450,4096],
  ["104","CT","monitoring","running",0.09,760,2048],
  ["105","CT","backup","stopped",0,0,2048],
  ["200","VM","homeassistant","running",0.05,2100,4096],
  ["201","VM","win11","stopped",0,0,8192],
  ["202","VM","k3s-node","running",0.17,5300,8192]
]'

put() {  # put <file> <content>: atomic write, so the renderer never reads half a file
    printf '%s\n' "$2" > "$1.tmp" && mv -f "$1.tmp" "$1"
}

mutate() {
    local t=0 user=100000 sys=40000 idle=900000 rx=123456789 tx=9876543
    local busy rxr txr temp gvid grnd jitter
    while :; do
        read -r busy rxr txr temp gvid grnd jitter < <(awk -v t="$t" -v s="$RANDOM" 'BEGIN {
            srand(s)
            printf "%d %d %d %d %d %d %s\n",
                22 + 12 * sin(t / 4) + rand() * 8,
                30e6 + 25e6 * sin(t / 5) + rand() * 8e6,
                2e6 + rand() * 3e6,
                55 + 6 * sin(t / 6) + rand() * 2,
                31 + 9 * sin(t / 3) + rand() * 5,
                8 + rand() * 6,
                rand()
        }')
        user=$(( user + busy * 3 )); sys=$(( sys + busy ))
        idle=$(( idle + (100 - busy) * 4 ))
        put "$R/proc/stat" "cpu  $user 0 $sys $idle 0 0 0 0 0 0"
        rx=$(( rx + rxr / 16 )); tx=$(( tx + txr / 16 ))
        put "$R/sys/class/net/vmbr0/statistics/rx_bytes" "$rx"
        put "$R/sys/class/net/vmbr0/statistics/tx_bytes" "$tx"
        put "$R/sys/class/hwmon/hwmon0/temp1_input" "$(( temp * 1000 ))"
        put "$work/intel_gpu_top.json" "[
{
	\"frequency\": { \"actual\": $(( 450 + gvid * 12 )), \"unit\": \"MHz\" },
	\"power\": { \"Package\": $(( 18 + busy / 3 )).4, \"unit\": \"W\" },
	\"engines\": {
		\"Render/3D\": { \"busy\": $grnd, \"unit\": \"%\" },
		\"Video\": { \"busy\": $gvid, \"unit\": \"%\" }
	}
}
]"
        put "$work/lxc.json" "$(jq -c --argjson j "$jitter" '
            [ .[] | select(.[1] == "CT") | { vmid: .[0], name: .[2], status: .[3],
              cpu: (if .[3] == "running" then ([.[4] * (0.7 + $j * 0.6), 0] | max) else 0 end),
              mem: (.[5] * 1048576), maxmem: (.[6] * 1048576) } ]' <<<"$guests")"
        put "$work/qemu.json" "$(jq -c --argjson j "$jitter" '
            [ .[] | select(.[1] == "VM") | { vmid: (.[0] | tonumber), name: .[2], status: .[3],
              cpu: (if .[3] == "running" then ([.[4] * (1.3 - $j * 0.6), 0] | max) else 0 end),
              mem: (.[5] * 1048576), maxmem: (.[6] * 1048576) } ]' <<<"$guests")"
        t=$(( t + 1 ))
        sleep 0.5
    done
}

mutate &
mut=$!
sleep 1

PTD_FIXTURES="$work" PTD_SYSROOT="$R" PTD_CONF="$work/conf" PTD_COLS="$cols" PTD_ROWS="$rows" \
    "$repo/lib/pve-tty-dashboard/render" &
wait $!
