#!/usr/bin/env bash
# Phase 2 verification: sudo-rs, rust-coreutils, GNU coreutils untouched for system
set -euo pipefail

PASS=0
FAIL=0

check() {
  local desc="$1"
  shift
  if "$@"; then
    echo "[PASS] ${desc}"
    PASS=$((PASS + 1))
  else
    echo "[FAIL] ${desc}"
    FAIL=$((FAIL + 1))
  fi
}

check "sudo-rs package installed" dpkg -s sudo-rs >/dev/null 2>&1
check "rust-coreutils package installed" dpkg -s rust-coreutils >/dev/null 2>&1
check "System /usr/bin/ls remains GNU coreutils" bash -c '/usr/bin/ls --version | grep -qi "GNU coreutils"'
check "apt-get check succeeds" apt-get check >/dev/null 2>&1

if command -v sudo-rs >/dev/null 2>&1; then
  echo "[PASS] sudo-rs binary available in PATH"
  PASS=$((PASS + 1))
else
  echo "[FAIL] sudo-rs binary not found in PATH"
  FAIL=$((FAIL + 1))
fi

echo "Summary: ${PASS} passed, ${FAIL} failed"
[[ "${FAIL}" -eq 0 ]]
