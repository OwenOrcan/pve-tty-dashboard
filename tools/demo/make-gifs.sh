#!/usr/bin/env bash
# make-gifs.sh: turn the casts from make-casts.sh into the README GIFs with agg
# (https://github.com/asciinema/agg). Colours follow the Linux console.
# usage: make-gifs.sh <cast-dir> <gif-dir>      (set AGG=/path/to/agg if it is not on PATH)

set -eu
src="${1:?usage: make-gifs.sh <cast-dir> <gif-dir>}"
dst="${2:?usage: make-gifs.sh <cast-dir> <gif-dir>}"
agg="${AGG:-agg}"
theme="0c0c0c,d0d0d0,0c0c0c,e05555,4ec94e,d7c64c,5b8def,c678dd,4fc1c9,d0d0d0,6b6b6b,ff6e6e,6af06a,f5e26b,7aa7ff,e39cf5,73e0e8,ffffff"
mkdir -p "$dst"
for name in dashboard setup config; do
    "$agg" --theme "$theme" --font-size 18 --line-height 1.25 --idle-time-limit 6 \
        --last-frame-duration 4 "$src/$name.cast" "$dst/$name.gif"
done
ls -l "$dst"
