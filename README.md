# Rust-OS: Lean Rust-Powered Home Lab Server

A minimal, reproducible home lab server stack built for **1 GB RAM / low-power hardware** (specifically a Samsung N150 Plus with an Intel Atom CPU), combining a slim **Debian 13 (`trixie`) `amd64`** base with Rust system tools, containerization via **Docker + `youki`**, encrypted backups via **`rustic`**, file sharing via **`dufs`**, and a custom static Rust management CLI (**`labctl`**).

> **Project Philosophy:** Keep the Linux kernel, `systemd`, and Docker Engine where they excel, replace user-facing and management layers with lean Rust tools, never compile on the target laptop, and keep everything reproducible via idempotent scripts and version-controlled config.

---

## Why This Project Exists

Older netbooks and low-spec machines (1 GB RAM, legacy BIOS, slow Atom CPUs) are often discarded because modern server distros and heavy stacks (Ubuntu Server, Nextcloud, GitLab, transcoding media servers) overwhelm them. **Rust-OS** turns that hardware into a reliable 24/7 home lab server for:

- **LAN File Storage & WebDAV** (`sigoden/dufs` capped at 128 MB RAM)
- **Lightweight Containerized Services** (Docker Engine + `youki` OCI runtime)
- **Single-Binary Server Management** (`labctl` compiled statically with `musl`)
- **Automated Encrypted Backups** (`rustic` + `systemd` timer to external/remote storage)

### Architecture Overview

| Layer | Choice | Written in Rust? | Purpose |
| --- | --- | --- | --- |
| **Kernel & Drivers** | Debian 13 Linux kernel | No | Hardware & filesystem support |
| **Init & Services** | `systemd` | No | Service lifecycle, timers, logging |
| **Interactive Shell Tools** | `rust-coreutils` (uutils) | Yes | User-space coreutils (non-invasive `PATH`) |
| **Privilege Escalation** | `sudo-rs` | Yes | Memory-safe `sudo` alternative |
| **Remote Access** | OpenSSH | No | Key-only remote administration |
| **Containers** | Docker Engine + Compose | No | Container orchestration |
| **Container Runtime** | `youki` (`runc` fallback) | Yes | Lightweight OCI runtime |
| **File Storage** | `dufs` | Yes | Web upload/download & WebDAV |
| **Management CLI** | `labctl` (`crates/labctl`) | Yes | Status, Compose apps, backups, diagnostics |
| **Backups** | `rustic` | Yes | Encrypted, deduplicated backups |

### Memory Budget (1 GB RAM Target)

- **Base Debian 13 + systemd:** `< 150 MB`
- **Docker + containerd:** `< 200 MB`
- **`dufs` file server:** `< 50 MB` (hard `mem_limit: 128m`)
- **Headroom + zram + 2 GB disk swap:** `>= 300 MB` free

---

## Repository Layout

```text
.
├── Cargo.toml                         # Cargo workspace (crates/labctl)
├── PLAN.md                            # Full architecture & phase implementation plan
├── crates/
│   └── labctl/                        # Custom Rust management CLI
│       ├── Cargo.toml
│       └── src/
│           ├── main.rs                # CLI entrypoint & exit code handling
│           ├── status.rs              # RAM, swap, disk, temperature, containers
│           ├── app.rs                 # Docker Compose wrapper for /srv/apps/*
│           ├── backup.rs              # rustic backup runner & timestamp tracking
│           └── doctor.rs              # Service, disk usage, and backup age checks
├── config/
│   ├── apps/files/
│   │   ├── compose.yaml               # dufs service (LAN-bound, 128m limit)
│   │   └── .env.example               # Template for /srv/apps/files/.env
│   ├── docker/daemon.json             # youki runtime + local log rotation
│   ├── logind/99-homelab-lid.conf     # Ignore laptop lid close events
│   ├── rustic/rustic.toml.example     # Encrypted backup repo template
│   ├── ssh/99-homelab-hardening.conf  # Key-only SSH, no root login
│   └── systemd/
│       ├── labctl-backup.service      # Oneshot backup unit
│       └── labctl-backup.timer        # Daily randomized backup timer
├── iso/
│   ├── build-iso.sh                   # Builds bootable rust-os-amd64.iso
│   ├── grub/grub.cfg                  # GRUB boot menu
│   └── installer/rust-os-install      # MBR/Legacy BIOS disk installer
└── scripts/                           # Standalone phase setup & verify scripts
    ├── phase0-hardware-check.sh
    ├── phase1-base-setup.sh / phase1-verify.sh
    ├── phase2-rust-tools.sh / phase2-verify.sh
    ├── phase3-docker-youki.sh / phase3-verify.sh
    ├── phase4-files-storage.sh / phase4-verify.sh
    └── phase6-backup-setup.sh / phase6-verify-restore.sh
```

---

## Option 1: Install Directly via `rust-os-amd64.iso` (Recommended)

`rust-os-amd64.iso` is a lightweight bootable image built from minimal Debian 13 (`trixie` `amd64`) with **Linux kernel, `systemd`, `rust-coreutils`, `sudo-rs`, Docker Engine, Docker Compose, `youki`, `dufs`, `rustic`, and `labctl`** already baked in.

### 1. Get or Build the ISO
- **From GitHub Releases / Actions:** Download `rust-os-amd64.iso` from the **Releases** page (or run the **Build Rust-OS ISO** workflow in the **Actions** tab).
- **Or build locally on Debian/Ubuntu:**
  ```bash
  rustup target add x86_64-unknown-linux-musl
  cargo build --release --target x86_64-unknown-linux-musl -p labctl
  sudo apt-get install -y debootstrap squashfs-tools xorriso grub-pc-bin grub-efi-amd64-bin mtools curl
  sudo bash iso/build-iso.sh
  # Output: dist/rust-os-amd64.iso
  ```

### 2. Flash to USB & Install on the Samsung N150 Plus
1. Flash `rust-os-amd64.iso` to a USB stick (e.g., with Rufus in **MBR / Legacy BIOS** mode or `dd`).
2. Plug in an **Ethernet cable** and boot the N150 Plus from USB.
3. At the live prompt, run the built-in disk installer:
   ```bash
   rust-os-install
   ```
   It partitions `/dev/sda` (MBR + `ext4` for Legacy BIOS), extracts the pre-built Rust-OS rootfs, creates a 2 GB `/swapfile` (alongside `zram`), sets your username/password/SSH key, installs GRUB, and enables `ssh`, `docker`, `zramswap`, `unattended-upgrades`, and `labctl-backup.timer`.
4. Reboot, remove the USB stick, and manage your server with `labctl status`, `labctl app up files`, and `labctl doctor`.

---

## Option 2: Manual Phase-by-Phase Setup (From Stock Debian 13)

> **Important:** Test scripts in a **1 GB RAM Debian 13 VM** before running on physical hardware. Never commit real `.env` files or `/etc/rustic/rustic.toml` secrets.

### Phase 0 — Hardware Check (Live USB)
Boot a Linux live USB on the target laptop with Ethernet plugged in and verify 64-bit CPU support, SMART disk health, and link state:
```bash
bash scripts/phase0-hardware-check.sh /dev/sda
```

### Phase 1 — Base System (Debian 13 `amd64` netinst)
Install Debian 13 selecting only **SSH server** and **standard system utilities**, copy your SSH public key to `~/.ssh/authorized_keys`, then run:
```bash
sudo bash scripts/phase1-base-setup.sh
bash scripts/phase1-verify.sh
```
This configures `zram-tools`, a 2 GB `/swapfile`, `unattended-upgrades`, lid-close ignore, and SSH hardening.

### Phase 2 — Rust System Tools
```bash
sudo bash scripts/phase2-rust-tools.sh
bash scripts/phase2-verify.sh
```
Installs `sudo-rs` and `rust-coreutils`, adding uutils to your user's `PATH` only so system scripts continue using GNU coreutils safely.

### Phase 3 — Docker Engine & `youki`
```bash
sudo bash scripts/phase3-docker-youki.sh
bash scripts/phase3-verify.sh
```
Installs Docker Engine + Compose from Docker's official Debian repo, downloads a pinned `youki` musl release (`v0.8.0`), configures `/etc/docker/daemon.json` with log rotation (`10m` x `3`), and tests both `runc` and `youki`.

### Phase 4 — File Storage (`dufs`)
```bash
sudo bash scripts/phase4-files-storage.sh
# Edit /srv/apps/files/.env with your LAN_IP and strong password (chmod 600)
sudo bash scripts/phase4-files-storage.sh
bash scripts/phase4-verify.sh
```
Binds `dufs` strictly to `${LAN_IP}:5000` (plain HTTP on LAN only; do not port-forward) and verifies upload/download SHA-256 integrity.

### Phase 5 — Build & Deploy `labctl`
Compile on your **main PC** (never on the Atom laptop) as a static `musl` binary without `target-cpu=native`:
```bash
rustup target add x86_64-unknown-linux-musl
cargo build --release --target x86_64-unknown-linux-musl -p labctl
scp target/x86_64-unknown-linux-musl/release/labctl <user>@<server>:/tmp/
# On the server:
sudo install -m 0755 /tmp/labctl /usr/local/bin/labctl
```

Run unit tests locally:
```bash
cargo test -p labctl
```

#### `labctl` Commands
| Command | Description |
| --- | --- |
| `labctl status [--json]` | Displays RAM, swap, disk usage, thermal sensors, and running containers |
| `labctl app list` | Lists Docker Compose apps discovered under `/srv/apps` |
| `labctl app up <name>` | Starts an app (`docker compose up -d`) |
| `labctl app down <name>` | Stops an app (`docker compose down`) |
| `labctl app logs <name> [-f]` | Streams or tails container logs |
| `labctl backup run` | Runs `rustic` backup for `/srv/files` and `/srv/apps` |
| `labctl doctor` | Verifies `systemd` services, root disk usage, and last backup age |

### Phase 6 — Automated Backups & Restore Verification
```bash
sudo bash scripts/phase6-backup-setup.sh
# Edit /etc/rustic/rustic.toml (chmod 600) with your external USB/remote repo & password
sudo rustic -P /etc/rustic/rustic.toml init
sudo labctl backup run
sudo bash scripts/phase6-verify-restore.sh /srv/apps
```

---

## License

MIT
