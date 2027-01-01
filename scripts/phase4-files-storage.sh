#!/usr/bin/env bash
# Phase 4: Deploy dufs file storage in /srv/apps/files
# Idempotent; run as root or via sudo.
set -euo pipefail

if [[ "${EUID}" -ne 0 ]]; then
  echo "Please run as root (e.g., sudo bash $0)" >&2
  exit 1
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
TARGET_USER="${SUDO_USER:-root}"

echo "=== Phase 4: File Storage (dufs) Setup ==="

install -d -m 0755 /srv/files
install -d -m 0755 /srv/apps/files
chown "${TARGET_USER}:${TARGET_USER}" /srv/files /srv/apps/files

install -m 0644 "${REPO_ROOT}/config/apps/files/compose.yaml" /srv/apps/files/compose.yaml

if [[ ! -f /srv/apps/files/.env ]]; then
  install -m 0600 "${REPO_ROOT}/config/apps/files/.env.example" /srv/apps/files/.env
  chown "${TARGET_USER}:${TARGET_USER}" /srv/apps/files/.env
  echo "[ACTION REQUIRED] Edit /srv/apps/files/.env with your LAN_IP and DUFS_PASS, then re-run this script."
  exit 1
fi

chmod 600 /srv/apps/files/.env
if grep -q 'CHANGE_ME_STRONG_PASSWORD' /srv/apps/files/.env; then
  echo "[FAIL] /srv/apps/files/.env still contains the placeholder password." >&2
  exit 1
fi

docker compose -f /srv/apps/files/compose.yaml up -d
echo "dufs started. Check with scripts/phase4-verify.sh"
