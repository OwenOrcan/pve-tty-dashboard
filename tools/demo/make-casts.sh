#!/usr/bin/env bash
# make-casts.sh: record the README demos as asciicast files.
# Needs Linux with python3, jq and the real whiptail (a Proxmox node works). It only uses
# temp dirs and the test fixtures; systemctl is a stand-in during the wizard demos.
# usage: make-casts.sh <out-dir>     then turn the casts into GIFs with make-gifs.sh

set -eu
here="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
out="${1:?usage: make-casts.sh <out-dir>}"
mkdir -p "$out"
export TERM=xterm-256color

python3 "$here/record.py" "$out/dashboard.cast" 102 30 - 14 -- "$here/dashboard-demo.sh" 102 30
python3 "$here/record.py" "$out/setup.cast" 104 34 "$here/setup.keys" 150 -- "$here/wizard-demo.sh" setup
python3 "$here/record.py" "$out/config.cast" 104 34 "$here/config.keys" 90 -- "$here/wizard-demo.sh" config "$here/config-demo.conf"
ls -l "$out"
