#!/usr/bin/env python3
"""record.py: run a command in a pseudo-terminal and save what it draws as an asciicast v2
file, typing scripted keystrokes along the way. Makes the README GIFs (see make-casts.sh).

usage: record.py OUT.cast COLS ROWS KEYS-FILE|- MAX-SECONDS -- COMMAND [ARGS...]

KEYS-FILE has one step per line: "<seconds to wait> <keys>". Keys use Python escapes:
\\r Enter, \\t Tab, \\x20 space, \\x1b[A up, \\x1b[B down. "type:<text>" types the text one
character at a time. Blank lines and lines starting with # are ignored. Recording stops when
the command exits or MAX-SECONDS pass, whichever comes first.
"""
import codecs
import fcntl
import json
import os
import pty
import re
import select
import signal
import struct
import sys
import termios
import time

TYPE_DELAY = 0.15


def load_steps(path):
    steps = []
    if path == "-":
        return steps
    with open(path, encoding="ascii") as f:
        for line in f:
            line = line.rstrip("\n")
            if not line.strip() or line.lstrip().startswith("#"):
                continue
            delay, _, keys = line.partition(" ")
            if keys.startswith("type:"):
                for i, ch in enumerate(keys[5:]):
                    steps.append((float(delay) if i == 0 else TYPE_DELAY, ch))
            else:
                steps.append((float(delay), codecs.decode(keys, "unicode_escape")))
    return steps


ESCAPES = re.compile(r"\x1b(\[[0-9;?]*[A-Za-z]|[()][0B]|[=>78])")


def tidy(events, window=0.04):
    """Start the clock at the first output that draws visible text (folding the clears and
    mode switches before it into that event), and merge output that arrives within `window`
    seconds of the previous event, so no GIF frame shows a blank or half-drawn screen."""
    first = next((i for i, ev in enumerate(events) if ESCAPES.sub("", ev[2]).strip()), 0)
    if first:
        lead = "".join(ev[2] for ev in events[:first])
        events = [[events[first][0], "o", lead + events[first][2]]] + events[first + 1:]
    merged = []
    for t, kind, text in events:
        if merged and t - merged[-1][0] < window:
            merged[-1][2] += text
        else:
            merged.append([t, kind, text])
    if merged:
        t0 = merged[0][0]
        for ev in merged:
            ev[0] = round(ev[0] - t0, 4)
    return merged


def main():
    if "--" not in sys.argv or len(sys.argv) < 8:
        sys.exit(__doc__)
    out, cols, rows, keys_path, limit = sys.argv[1:6]
    cols, rows, limit = int(cols), int(rows), float(limit)
    cmd = sys.argv[sys.argv.index("--") + 1:]
    steps = load_steps(keys_path)

    pid, fd = pty.fork()
    if pid == 0:
        fcntl.ioctl(0, termios.TIOCSWINSZ, struct.pack("HHHH", rows, cols, 0, 0))
        os.execvp(cmd[0], cmd)

    decoder = codecs.getincrementaldecoder("utf-8")("replace")
    events = []
    start = time.monotonic()
    step = 0
    due = start + steps[0][0] if steps else None
    while time.monotonic() - start < limit:
        ready, _, _ = select.select([fd], [], [], 0.02)
        if ready:
            try:
                data = os.read(fd, 65536)
            except OSError:
                break
            if not data:
                break
            text = decoder.decode(data)
            if text:
                events.append([round(time.monotonic() - start, 4), "o", text])
        if due is not None and time.monotonic() >= due:
            os.write(fd, steps[step][1].encode("utf-8"))
            step += 1
            due = time.monotonic() + steps[step][0] if step < len(steps) else None

    try:
        os.killpg(pid, signal.SIGTERM)
    except ProcessLookupError:
        pass
    os.waitpid(pid, 0)

    events = tidy(events)
    header = {"version": 2, "width": cols, "height": rows, "timestamp": int(time.time()),
              "env": {"TERM": os.environ.get("TERM", "xterm-256color"), "SHELL": "/bin/bash"}}
    with open(out, "w", encoding="utf-8") as f:
        f.write(json.dumps(header) + "\n")
        for ev in events:
            f.write(json.dumps(ev) + "\n")
    if step < len(steps):
        sys.exit(f"record.py: only {step} of {len(steps)} key steps were sent before the end")


if __name__ == "__main__":
    main()
