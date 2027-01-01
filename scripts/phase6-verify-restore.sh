#!/usr/bin/env bash
# Phase 6 verification: restore latest snapshot of /srv/apps to a temp dir and diff against original
set -euo pipefail

RUSTIC_CONFIG="${RUSTIC_CONFIG:-/etc/rustic/rustic.toml}"
TARGET_PATH="${1:-/srv/apps}"

if [[ ! -f "${RUSTIC_CONFIG}" ]]; then
  echo "[FAIL] Missing ${RUSTIC_CONFIG}" >&2
  exit 1
fi

TMP_RESTORE="$(mktemp -d)"
trap 'rm -rf "${TMP_RESTORE}"' EXIT

echo "Restoring latest snapshot of ${TARGET_PATH} into ${TMP_RESTORE}..."
rustic -P "${RUSTIC_CONFIG}" restore "latest:${TARGET_PATH}" "${TMP_RESTORE}"

echo "Comparing restored files with ${TARGET_PATH}..."
diff -r --no-dereference "${TARGET_PATH}" "${TMP_RESTORE}"
echo "[PASS] Restore verification succeeded with zero differences."
