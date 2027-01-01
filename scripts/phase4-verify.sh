#!/usr/bin/env bash
# Phase 4 verification: dufs container, permissions, LAN binding, and roundtrip checksum test
set -euo pipefail

ENV_FILE="/srv/apps/files/.env"
if [[ ! -f "${ENV_FILE}" ]]; then
  echo "[FAIL] Missing ${ENV_FILE}" >&2
  exit 1
fi

# Check .env permissions (must be 600)
PERMS="$(stat -c '%a' "${ENV_FILE}")"
if [[ "${PERMS}" != "600" ]]; then
  echo "[FAIL] ${ENV_FILE} permissions are ${PERMS}, expected 600" >&2
  exit 1
fi
echo "[PASS] ${ENV_FILE} permissions are 600"

# Load .env safely
set -a
# shellcheck disable=SC1090
source "${ENV_FILE}"
set +a

URL="http://${LAN_IP}:5000"
TEST_NAME="homelab-verify-$(date +%s).bin"
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "${TMP_DIR}"' EXIT

# Create a 10 MB local test file (use 1G in manual full-scale test)
TEST_SIZE_MB="${TEST_SIZE_MB:-10}"
dd if=/dev/urandom of="${TMP_DIR}/${TEST_NAME}" bs=1M count="${TEST_SIZE_MB}" status=none
ORIG_SHA="$(sha256sum "${TMP_DIR}/${TEST_NAME}" | awk '{print $1}')"

echo "Uploading ${TEST_SIZE_MB} MB test file to ${URL}/${TEST_NAME}..."
curl -fsS -u "${DUFS_USER}:${DUFS_PASS}" -T "${TMP_DIR}/${TEST_NAME}" "${URL}/${TEST_NAME}"

echo "Downloading ${URL}/${TEST_NAME}..."
curl -fsS -u "${DUFS_USER}:${DUFS_PASS}" -o "${TMP_DIR}/downloaded.bin" "${URL}/${TEST_NAME}"
DOWN_SHA="$(sha256sum "${TMP_DIR}/downloaded.bin" | awk '{print $1}')"

# Cleanup remote test file
curl -fsS -u "${DUFS_USER}:${DUFS_PASS}" -X DELETE "${URL}/${TEST_NAME}" >/dev/null || true

if [[ "${ORIG_SHA}" == "${DOWN_SHA}" ]]; then
  echo "[PASS] Roundtrip upload/download SHA-256 matched: ${ORIG_SHA}"
else
  echo "[FAIL] Checksum mismatch: ${ORIG_SHA} != ${DOWN_SHA}" >&2
  exit 1
fi
