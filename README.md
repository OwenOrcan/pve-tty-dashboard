# pve-tty-dashboard

[![ci](https://github.com/OwenOrcan/pve-tty-dashboard/actions/workflows/ci.yml/badge.svg)](https://github.com/OwenOrcan/pve-tty-dashboard/actions/workflows/ci.yml)
[![release](https://img.shields.io/github/v/release/OwenOrcan/pve-tty-dashboard)](https://github.com/OwenOrcan/pve-tty-dashboard/releases)
![Proxmox VE 9](https://img.shields.io/badge/Proxmox%20VE-9-e57000)
[![license MIT](https://img.shields.io/badge/license-MIT-blue)](LICENSE)

A live status screen for the monitor attached to a Proxmox VE node. Put a small panel on top
of your server and tty1 shows CPU, memory, temperature, GPU, network, storage and NAS shares,
UPS, and every VM and container, refreshed every few seconds. You need no login and no
keyboard, and nothing listens on the network.

![The dashboard on a 1024x600 panel, refreshing live](docs/media/dashboard.gif)

- **Set up in two minutes**: one command asks about your screen, storage, NAS, UPS and GPU,
  then shows a preview before it takes over tty1.
- **Sized for your panel**: pick the resolution and the setup picks a console font that fits.
- **Everything on the node**: containers and VMs side by side, storages including NFS, SMB
  and PBS shares, a UPS on the node or on your NAS, Intel, AMD or NVIDIA GPUs.
- **Safe**: read-only, owns tty1 only, and removing the package brings the login prompt back.

## Install

From the APT repository, so `apt upgrade` keeps it current:

```sh
curl -fsSL https://owenorcan.github.io/pve-tty-dashboard/pve-tty-dashboard.gpg \
  -o /usr/share/keyrings/pve-tty-dashboard.gpg
cat > /etc/apt/sources.list.d/pve-tty-dashboard.sources <<'EOF'
Types: deb
URIs: https://owenorcan.github.io/pve-tty-dashboard
Suites: stable
Components: main
Signed-By: /usr/share/keyrings/pve-tty-dashboard.gpg
EOF
apt update
apt install pve-tty-dashboard
```

Or download the `.deb` from the [releases page](https://github.com/OwenOrcan/pve-tty-dashboard/releases):

```sh
apt install ./pve-tty-dashboard_1.0.0_all.deb
```

Installing changes nothing on screen. Run the setup next.

## Setup

```sh
pve-tty-dashboard setup
```

![pve-tty-dashboard setup, from screen size to taking over tty1](docs/media/setup.gif)

The setup asks, one screen at a time:

1. **Screen**: your panel's resolution, picked from a list (800x480, 1024x600, 1280x720,
   1280x800, 1366x768, 1920x1080) or typed in. The setup reads the current resolution and
   marks it.
2. **Text size**: every console font that gives at least 80 columns at that resolution, with
   the rows it leaves and how many guests fit.
3. **Network**: the interface for the NET row, usually the `vmbr0` bridge.
4. **Storage and NAS**: which Proxmox storages appear. NAS shares you added to Proxmox (NFS,
   SMB/CIFS, PBS) turn red when they go offline, and you can give storages shorter names.
5. **UPS**: a UPS on this node, or one on a NAS that runs a NUT server (Synology, QNAP,
   TrueNAS, Unraid). The setup lists the UPS units it finds and reads one to confirm.
6. **GPU**: Intel, AMD or NVIDIA, picked automatically or by hand, or hidden.
7. **Guests**: containers, VMs, and whether stopped guests are listed.
8. **Rows**: which rows show and in what order.
9. **Refresh and colours**: refresh interval and the yellow and red thresholds.

It ends with a preview at your panel's size, then asks before it takes over tty1.

## Change a setting

`pve-tty-dashboard config` opens a menu that reruns one step of the setup, then saves and
restarts the dashboard. Here it moves the guest list up the screen:

![pve-tty-dashboard config moving the guest list up](docs/media/config.gif)

## Commands

| Command | What it does |
|---|---|
| `pve-tty-dashboard setup` | the full setup |
| `pve-tty-dashboard config` | change one part of the setup |
| `pve-tty-dashboard config show` | print the effective configuration |
| `pve-tty-dashboard preview` | one frame in your terminal, at your panel's size |
| `pve-tty-dashboard enable` | show the dashboard on tty1 |
| `pve-tty-dashboard disable` | give tty1 back to the login prompt |
| `pve-tty-dashboard status` | which one owns tty1 now |

## Requirements

- Proxmox VE 9. The package pulls in `jq`, `whiptail`, `kbd` and `console-setup-linux`.
- UPS row: `nut-client` (`apt install nut-client`).
- Intel GPU row: `intel-gpu-tools`. AMD needs nothing extra. NVIDIA needs `nvidia-smi` from the driver.
- A GPU passed through to a VM is invisible to the host, so the GPU row cannot show it.
- When the guests do not fit on the screen, the list pages every few seconds.

## Configuration file

The setup writes `/etc/pve-tty-dashboard.conf`. You can edit it by hand: one `KEY="value"` per
line. The dashboard parses the file and never executes it. It skips unknown keys and invalid
values and logs them to the journal (`journalctl -u pve-tty-dashboard`).

| Key | Default | Meaning |
|---|---|---|
| `SCREEN` | detected | panel resolution, e.g. `1024x600` (used by setup and preview) |
| `FONT` | largest that fits | console font file, e.g. `/usr/share/consolefonts/Uni2-TerminusBold20x10.psf.gz` |
| `NET_IFACE` | `vmbr0` | interface for the NET row |
| `STORAGES` | `all` | comma-separated storage ids, or `all` |
| `STORAGE_LABELS` | empty | display names, e.g. `truenas-nfs=NAS,local-lvm=VMs` |
| `UPS_NAME` | empty | NUT UPS, e.g. `ups` or `ups@192.168.1.10`; empty hides the row |
| `GPU` | `auto` | `auto`, `intel`, `amd`, `nvidia` or `none` |
| `SHOW_LXC`, `SHOW_VMS`, `SHOW_STOPPED` | `1` | which guests the list shows |
| `SECTIONS` | `cpu ram gpu net disk ups guests` | rows, top to bottom |
| `REFRESH` | `3` | seconds between frames (an Intel GPU sample adds about 2 s) |
| `PAGE_SECONDS` | `10` | seconds per page when the guests do not fit |
| `CPU_WARN`, `CPU_CRIT` | `60`, `85` | yellow and red, percent (also used for the GPU) |
| `MEM_WARN`, `MEM_CRIT` | `60`, `85` | yellow and red, percent |
| `DISK_WARN`, `DISK_CRIT` | `60`, `85` | yellow and red, percent |
| `TEMP_WARN`, `TEMP_CRIT` | `65`, `78` | yellow and red, degrees C |

After a hand edit, run `systemctl restart pve-tty-dashboard`.

## Safety and recovery

- The dashboard only reads, and it only owns tty1. tty2 to tty6 keep their login prompts, so a
  keyboard and `Ctrl+Alt+F2` always get you a shell. SSH and the web UI are untouched.
- The service ignores Ctrl+C and restarts if it exits, so a stray keypress on tty1 cannot drop
  anyone into a shell.
- `pve-tty-dashboard disable` brings back the tty1 login. So does removing the package
  (`apt remove pve-tty-dashboard`).

## Development

The tests run anywhere with bash, jq and bats. They need no Proxmox node and no root:

```sh
bats tests
```

They render against the made-up node in `tests/fixtures/basic` and drive the setup through
stand-ins for `whiptail` and `systemctl` in `tests/bin`. CI also builds the `.deb` in a Debian
trixie container, runs lintian, and installs it.

The GIFs above come from the same fixtures. `tools/demo/make-casts.sh` records them on any
Linux box with whiptail and python3, and `tools/demo/make-gifs.sh` converts them with
[agg](https://github.com/asciinema/agg). Releases are described in
[docs/RELEASING.md](docs/RELEASING.md).

Not affiliated with or endorsed by Proxmox Server Solutions GmbH.

## License

MIT, see [LICENSE](LICENSE).
