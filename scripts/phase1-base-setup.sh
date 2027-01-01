#!/usr/bin/env bash
# Phase 1: Base system setup for Debian 13 amd64 (1 GB RAM)
# Idempotent; run as root or via sudo.
set -euo pipefail

if [[ "${EUID}" -ne 0 ]]; then
  echo "Please run as root (e.g., sudo bash $0)" >&2
  exit 1
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
TARGET_USER="${SUDO_USER:-${USER}}"

echo "=== Phase 1: Base System Setup ==="

export DEBIAN_FRONTEND=noninteractive
apt-get update -y
apt-get install -y --no-install-recommends \
  zram-tools \
  unattended-upgrades \
  apt-listchanges \
  smartmontools \
  curl \
  ca-certificates \
  gnupg \
  ufw

# 1. Configure lid switch ignore
install -d -m 0755 /etc/systemd/logind.conf.d
install -m 0644 "${REPO_ROOT}/config/logind/99-homelab-lid.conf" \
  /etc/systemd/logind.conf.d/99-homelab-lid.conf
systemctl restart systemd-logind

# 2. Configure zram-tools (50% of RAM, lz4/zstd)
if [[ -f /etc/default/zramswap ]]; then
  sed -i 's/^#\?ALGO=.*/ALGO=zstd/' /etc/default/zramswap
  sed -i 's/^#\?PERCENT=.*/PERCENT=50/' /etc/default/zramswap
  systemctl enable --now zramswap
fi

# 3. Ensure ~2 GB disk swap exists
SWAP_KB=$(awk '/SwapTotal/ {print $2}' /proc/meminfo)
if [[ "${SWAP_KB}" -lt 1500000 ]] && [[ ! -f /swapfile ]]; then
  echo "Creating 2G /swapfile..."
  fallocate -l 2G /swapfile || dd if=/dev/zero of=/swapfile bs=1M count=2048 status=progress
  chmod 0600 /swapfile
  mkswap /swapfile
  swapon /swapfile
  if ! grep -q '^/swapfile ' /etc/fstab; then
    echo '/swapfile none swap sw 0 0' >> /etc/fstab
  fi
fi

# 4. Enable unattended-upgrades
dpkg-reconfigure -f noninteractive unattended-upgrades

# 5. Harden SSH ONLY if target user has authorized_keys
USER_HOME="$(getent passwd "${TARGET_USER}" | cut -d: -f6)"
if [[ -s "${USER_HOME}/.ssh/authorized_keys" ]]; then
  install -d -m 0755 /etc/ssh/sshd_config.d
  install -m 0644 "${REPO_ROOT}/config/ssh/99-homelab-hardening.conf" \
    /etc/ssh/sshd_config.d/99-homelab-hardening.conf
  sshd -t
  systemctl reload ssh || systemctl reload sshd
  echo "[OK] SSH hardened (password & root login disabled)."
else
  echo "[WARN] ${USER_HOME}/.ssh/authorized_keys not found or empty."
  echo "       Skipping SSH password disablement to avoid lockout."
fi

echo "Phase 1 setup complete."
