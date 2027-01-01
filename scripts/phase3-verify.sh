#!/usr/bin/env bash
# Phase 3 verification: Docker + runc + youki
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

check "docker service active" systemctl is-active --quiet docker
check "youki binary executable" test -x /usr/local/bin/youki
check "docker compose plugin available" docker compose version >/dev/null 2>&1
check "hello-world runs with default runtime (runc)" docker run --rm hello-world >/dev/null 2>&1
check "hello-world runs with youki runtime" docker run --rm --runtime=youki hello-world >/dev/null 2>&1

echo "Summary: ${PASS} passed, ${FAIL} failed"
[[ "${FAIL}" -eq 0 ]]
