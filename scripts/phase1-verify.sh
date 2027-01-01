#!/usr/bin/env bash
# Phase 1 verification: lid switch, swap/zram, SSH hardening, unattended-upgrades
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

check "logind lid switch ignore configured" \
  grep -q 'HandleLidSwitch=ignore' /etc/systemd/logind.conf.d/99-homelab-lid.conf

check "zramswap service active" \
  systemctl is-active --quiet zramswap

check "Total swap >= 1.5 GB" \
  bash -c '[[ $(awk "/SwapTotal/ {print \$2}" /proc/meminfo) -ge 1500000 ]]'

check "unattended-upgrades service enabled" \
  systemctl is-enabled --quiet unattended-upgrades

check "SSH hardening drop-in present" \
  test -f /etc/ssh/sshd_config.d/99-homelab-hardening.conf

echo ""
echo "--- Baseline Memory (free -h) ---"
free -h

echo ""
echo "Summary: ${PASS} passed, ${FAIL} failed"
[[ "${FAIL}" -eq 0 ]]
