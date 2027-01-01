#!/usr/bin/env bash
# Phase 2: Install sudo-rs and rust-coreutils (user PATH only)
# Idempotent; run as root or via sudo.
set -euo pipefail

if [[ "${EUID}" -ne 0 ]]; then
  echo "Please run as root (e.g., sudo bash $0)" >&2
  exit 1
fi

TARGET_USER="${SUDO_USER:-}"
if [[ -z "${TARGET_USER}" || "${TARGET_USER}" == "root" ]]; then
  echo "Run via sudo from your normal non-root user so PATH is added only to that user." >&2
  exit 1
fi

USER_HOME="$(getent passwd "${TARGET_USER}" | cut -d: -f6)"

echo "=== Phase 2: Installing sudo-rs and rust-coreutils ==="
export DEBIAN_FRONTEND=noninteractive
apt-get update -y
apt-get install -y --no-install-recommends sudo-rs rust-coreutils

echo "--- Installed paths (sudo-rs) ---"
dpkg -L sudo-rs | head -n 30

echo "--- Installed paths (rust-coreutils) ---"
dpkg -L rust-coreutils | head -n 30

# Locate uutils bin directory from dpkg -L rust-coreutils
UUTILS_BIN_DIR="$(dpkg -L rust-coreutils | grep -E '/bin$' | head -n 1 || true)"
if [[ -z "${UUTILS_BIN_DIR}" ]]; then
  # Fallback common Debian path for rust-coreutils
  UUTILS_BIN_DIR="/usr/lib/cargo/bin/coreutils"
fi

BASHRC="${USER_HOME}/.bashrc"
MARKER="# homelab: rust-coreutils user PATH"

if [[ -d "${UUTILS_BIN_DIR}" ]]; then
  if ! grep -qF "${MARKER}" "${BASHRC}" 2>/dev/null; then
    {
      echo ""
      echo "${MARKER}"
      echo "if [ -d \"${UUTILS_BIN_DIR}\" ]; then"
      echo "  export PATH=\"${UUTILS_BIN_DIR}:\$PATH\""
      echo "fi"
    } >> "${BASHRC}"
    chown "${TARGET_USER}:${TARGET_USER}" "${BASHRC}"
    echo "[OK] Added ${UUTILS_BIN_DIR} to ${BASHRC}"
  else
    echo "[OK] rust-coreutils PATH already present in ${BASHRC}"
  fi
else
  echo "[WARN] Could not auto-detect uutils bin dir; inspect 'dpkg -L rust-coreutils' manually."
fi

echo ""
echo "IMPORTANT: Open a second SSH session (while keeping a root session open)"
echo "and test 'sudo-rs -v' and 'sudo-rs whoami' before relying on it."
