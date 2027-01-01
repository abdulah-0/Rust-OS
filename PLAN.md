# Rust Home Lab Server: Implementation Plan

Prepared for Abdullah · 1 January 2027

## Goal and scope

Turn a Samsung N150 Plus (1 GB RAM) into a lean home lab server running Docker, file storage and a few small tools. The system uses the Linux kernel with a minimal Debian base, Rust replacements where they are practical, and one custom Rust management tool called `labctl`.

**Out of scope:** a new kernel, rewriting Docker, a desktop environment, and full Ubuntu Server feature parity.

**Why Debian 13 and not Ubuntu:** it has a small minimal install and a much better fit for 1 GB of RAM, while keeping the same `apt` workflow as Ubuntu.

## Architecture

| Layer | Choice | Rust? |
| --- | --- | --- |
| Kernel, drivers | Debian’s Linux kernel | No |
| Init, services, logs | systemd | No |
| Shell commands | uutils (`rust-coreutils`) for interactive use | Yes |
| Privilege escalation | `sudo-rs` | Yes |
| Remote access | OpenSSH | No |
| Containers | Docker Engine and containerd | No |
| Container runtime | youki, with runc as fallback | youki only |
| File storage | dufs (web upload and WebDAV) | Yes |
| Management | `labctl` (you build this) | Yes |
| Backups | rustic | Yes |

## Constraints and risks

| Risk | Response |
| --- | --- |
| 1 GB RAM | Run few containers, set memory limits, enable zram and disk swap |
| Slow single or dual core Atom | Never compile on the laptop; build on your main PC |
| Old CPU instruction set | Some `amd64` images need newer CPUs and fail with *illegal instruction*; test each image |
| Old BIOS | Install in legacy BIOS mode with an MBR disk |
| Old hard disk | Check SMART health first; replace it if it reports errors |
| youki differs from runc | Keep runc installed and switch back if a container fails |
| Old battery | Remove it if swollen; check this before running 24/7 |

**Rough memory targets** (to verify by measurement): base system under 150 MB, Docker and containerd under 200 MB, dufs under 50 MB, at least 300 MB left free.

## Phase 0: Check the hardware

1. Back up anything on the laptop. Installation erases the disk.
2. Boot a Linux live USB and save the output of `lscpu`, `free -h`, `lspci -nn`, `lsblk` and `sudo smartctl -a /dev/sda` (from `smartmontools`).
3. Test Ethernet. Use a cable for the server, not Wi-Fi.

**Pass:** the CPU reports 64-bit support, the disk is healthy and Ethernet works.

## Phase 1: Install the base system

1. Install Debian 13 `amd64` from the netinst image. Select only **SSH server** and **standard system utilities**.
2. Reserve a fixed IP for the laptop in your router.
3. Add your SSH key, then disable password and root login.
4. Set `HandleLidSwitch=ignore` and `HandleLidSwitchExternalPower=ignore` in `/etc/systemd/logind.conf`.
5. Install `zram-tools` and keep about 2 GB of disk swap.
6. Enable automatic security updates with `unattended-upgrades`.

**Pass:** SSH works after a reboot with the lid closed. Record `free -h` as your baseline.

## Phase 2: Add the Rust tools

1. Install `sudo-rs` and `rust-coreutils`. Confirm each package’s file paths with `dpkg -L`.
2. Add uutils to your own user’s `PATH` only. Do not overwrite the GNU tools, because system scripts depend on them.
3. Test `sudo-rs` in a second SSH session while a root session stays open.

**Pass:** your shell runs the Rust commands, and system updates still work.

## Phase 3: Docker and youki

1. Install Docker Engine and the Compose plugin from Docker’s official Debian repository.
2. Install a pinned youki release and verify its checksum if one is published.
3. Register it in `/etc/docker/daemon.json`:

```json
{
  "runtimes": { "youki": { "path": "/usr/local/bin/youki" } },
  "log-driver": "local",
  "log-opts": { "max-size": "10m", "max-file": "3" }
}
```

4. Restart Docker and run `docker run --rm --runtime=youki hello-world`.
5. Make youki the default (`"default-runtime": "youki"`) only after your real containers pass with it.

**Pass:** containers start with both runtimes and survive a reboot.

## Phase 4: File storage

Create `/srv/files`, then `/srv/apps/files/compose.yaml`:

```yaml
services:
  files:
    image: sigoden/dufs:${DUFS_VERSION}
    command: ["/data", "-A", "-a", "${DUFS_USER}:${DUFS_PASS}@/:rw"]
    ports: ["${LAN_IP}:5000:5000"]
    volumes: ["/srv/files:/data"]
    mem_limit: 128m
    restart: unless-stopped
```

Put the values in a `.env` file readable only by you (`chmod 600`). This is plain HTTP, so keep it on your home network and do not forward the port on your router. Docker’s published ports can bypass `ufw` rules, so bind to the LAN IP as shown.

**Pass:** upload and download a 1 GB file from another device, and confirm the checksum matches.

## Phase 5: Build labctl

A single Rust command-line tool, built on your main PC for `x86_64-unknown-linux-musl` with the default CPU target (no `target-cpu=native`).

| Command | Does |
| --- | --- |
| `labctl status` | Shows RAM, swap, disk space, temperature and containers |
| `labctl app list/up/down/logs` | Wraps Docker Compose for folders in `/srv/apps` |
| `labctl backup run` | Calls rustic for `/srv/files` and `/srv/apps` |
| `labctl doctor` | Checks services, disk health and last backup age |

Suggested crates: `clap`, `sysinfo`, `serde`, `anyhow`. Leave a web dashboard for later.

**Pass:** unit tests pass, the static binary runs on the laptop and failed commands return a non-zero exit code.

## Phase 6: Backups and recovery

1. Back up to an external USB drive or another computer, never only to the internal disk.
2. Schedule `labctl backup run` with a systemd timer.
3. Restore a folder to a temporary location and compare it with the original.
4. Keep all config files and Compose files in a Git repository, without passwords.

**Pass:** one restore succeeds, and you can rebuild the server from your notes.

## Later additions

Add one at a time and measure memory after each: Pi-hole or AdGuard Home for ad blocking, Tailscale for remote access, and Vaultwarden for passwords (it needs HTTPS set up first). Avoid Nextcloud, GitLab, Jellyfin transcoding and large databases on this hardware.

## Antigravity instructions

Save this plan as `PLAN.md` in a new repository, then give the agent this prompt:

```text
Read PLAN.md. Work on one phase at a time, starting with Phase <N>.
Target: Debian 13 amd64, Intel Atom, 1 GB RAM.
Produce idempotent setup scripts, config files and a verification script
for this phase's pass criteria. Put labctl in crates/labctl.
Check package names and versions against official docs and pin versions.
Do not run commands on the server or change disks, SSH or sudo without
showing me the commands and waiting for approval.
Never commit secrets. Stop after this phase and report the results.
```

Test scripts in a virtual machine with 1 GB of RAM before running them on the laptop. A VM will not reproduce the old CPU or drivers, so repeat each pass check on the real machine.
