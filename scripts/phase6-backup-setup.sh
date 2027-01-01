#!/usr/bin/env bash
# Phase 6: Install pinned rustic binary and enable labctl-backup.timer
# Idempotent; run as root or via sudo.
set -euo pipefail

if [[ "${EUID}" -ne 0 ]]; then
  echo "Please run as root (e.g., sudo bash $0)" >&2
  exit 1
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
RUSTIC_VERSION="${RUSTIC_VERSION:-v0.12.1}"

echo "=== Phase 6: Installing rustic (${RUSTIC_VERSION}) & Backup Timer ==="

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "${TMP_DIR}"' EXIT

RUSTIC_TAR="rustic-${RUSTIC_VERSION}-x86_64-unknown-linux-musl.tar.gz"
RUSTIC_URL="https://github.com/rustic-rs/rustic/releases/download/${RUSTIC_VERSION}/${RUSTIC_TAR}"

if ! command -v rustic >/dev/null 2>&1; then
  curl -fsSL "${RUSTIC_URL}" -o "${TMP_DIR}/${RUSTIC_TAR}"
  if curl -fsSL "${RUSTIC_URL}.sha256" -o "${TMP_DIR}/${RUSTIC_TAR}.sha256" 2>/dev/null; then
    (cd "${TMP_DIR}" && sha256sum -c "${RUSTIC_TAR}.sha256")
  fi
  tar -xzf "${TMP_DIR}/${RUSTIC_TAR}" -C "${TMP_DIR}"
  RUSTIC_BIN="$(find "${TMP_DIR}" -type f -name 'rustic' | head -n 1)"
  install -m 0755 "${RUSTIC_BIN}" /usr/local/bin/rustic
else
  echo "[OK] rustic already installed at $(command -v rustic)"
fi

install -d -m 0700 /etc/rustic
if [[ ! -f /etc/rustic/rustic.toml ]]; then
  install -m 0600 "${REPO_ROOT}/config/rustic/rustic.toml.example" /etc/rustic/rustic.toml
  echo "[ACTION REQUIRED] Edit /etc/rustic/rustic.toml with your external repository & password, then run 'rustic -P /etc/rustic/rustic.toml init'."
fi

install -m 0644 "${REPO_ROOT}/config/systemd/labctl-backup.service" /etc/systemd/system/labctl-backup.service
install -m 0644 "${REPO_ROOT}/config/systemd/labctl-backup.timer" /etc/systemd/system/labctl-backup.timer

systemctl daemon-reload
systemctl enable --now labctl-backup.timer
systemctl status labctl-backup.timer --no-pager || true

echo "Phase 6 setup complete."
