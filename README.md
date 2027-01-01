# Rust Home Lab Server (`homelab`)

A lean Debian 13 (`trixie`) `amd64` home lab server setup for low-memory hardware (Samsung N150 Plus, Intel Atom, 1 GB RAM), combining minimal Debian + systemd + Docker (`youki` runtime) with Rust tooling (`rust-coreutils`, `sudo-rs`, `dufs`, `rustic`, and `labctl`).

See [PLAN.md](PLAN.md) for the full architecture, constraints, and phase-by-phase design.

## Repository Layout

- `crates/labctl/` — Custom Rust management CLI (`labctl`)
- `config/` — Drop-in configuration files for systemd, SSH, Docker, `dufs`, and `rustic`
- `scripts/` — Idempotent setup and verification scripts for Phases 0–6

## Quick Start (Target Server: Debian 13 amd64)

> **Warning:** Test all scripts in a 1 GB RAM Debian 13 VM before running on the physical laptop. Never commit `.env` files or `rustic.toml` secrets.

1. **Phase 0 (Live USB):** Run `bash scripts/phase0-hardware-check.sh` to verify 64-bit CPU, SMART disk health, and Ethernet.
2. **Phase 1 (Base System):** After minimal Debian 13 netinst (SSH server + standard utilities), run `sudo bash scripts/phase1-base-setup.sh` and `bash scripts/phase1-verify.sh`.
3. **Phase 2 (Rust Tools):** Run `sudo bash scripts/phase2-rust-tools.sh` and `bash scripts/phase2-verify.sh` to install `sudo-rs` and `rust-coreutils` (user `PATH` only).
4. **Phase 3 (Docker & youki):** Run `sudo bash scripts/phase3-docker-youki.sh` and `bash scripts/phase3-verify.sh`.
5. **Phase 4 (File Storage):** Copy `config/apps/files/.env.example` to `/srv/apps/files/.env` (`chmod 600`), edit credentials/`LAN_IP`, then run `sudo bash scripts/phase4-files-storage.sh` and `bash scripts/phase4-verify.sh`.
6. **Phase 5 (`labctl`):** Cross-compile on your main PC and copy `/usr/local/bin/labctl` to the server:
   ```bash
   rustup target add x86_64-unknown-linux-musl
   cargo build --release --target x86_64-unknown-linux-musl -p labctl
   scp target/x86_64-unknown-linux-musl/release/labctl <user>@<server>:/tmp/
   ```
7. **Phase 6 (Backups & Recovery):** Configure `/etc/rustic/rustic.toml` from `config/rustic/rustic.toml.example` (`chmod 600`), run `sudo bash scripts/phase6-backup-setup.sh`, and test a restore with `bash scripts/phase6-verify-restore.sh`.
