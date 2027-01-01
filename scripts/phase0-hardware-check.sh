#!/usr/bin/env bash
# Phase 0: Hardware check for Samsung N150 Plus (Live USB)
set -euo pipefail

DISK="${1:-/dev/sda}"
OUT_FILE="${2:-/tmp/phase0-hardware-report.txt}"

echo "=== Phase 0: Hardware Check ==="
{
  echo "Date: $(date -Is)"
  echo ""
  echo "--- lscpu ---"
  lscpu
  echo ""
  echo "--- free -h ---"
  free -h
  echo ""
  echo "--- lspci -nn ---"
  lspci -nn
  echo ""
  echo "--- lsblk ---"
  lsblk -o NAME,SIZE,TYPE,FSTYPE,MOUNTPOINT,MODEL
  echo ""
  echo "--- smartctl -a ${DISK} ---"
  if command -v smartctl >/dev/null 2>&1; then
    sudo smartctl -a "${DISK}" || true
  else
    echo "smartctl not installed; install smartmontools"
  fi
} | tee "${OUT_FILE}"

echo ""
echo "=== Pass Criteria Checks ==="

# 1. 64-bit CPU support
if lscpu | grep -qiE 'Architecture:\s+x86_64|CPU op-mode\(s\):.*64-bit'; then
  echo "[PASS] CPU supports 64-bit (amd64)"
else
  echo "[FAIL] CPU does not report 64-bit support"
  exit 1
fi

# 2. SMART health
if command -v smartctl >/dev/null 2>&1; then
  if sudo smartctl -H "${DISK}" | grep -qiE 'PASSED|OK'; then
    echo "[PASS] Disk ${DISK} SMART health PASSED"
  else
    echo "[FAIL] Disk ${DISK} SMART health did not report PASSED"
    exit 1
  fi
else
  echo "[WARN] smartctl not found; install smartmontools to verify disk health"
  exit 1
fi

# 3. Ethernet link
ETH_UP=0
for iface in /sys/class/net/*; do
  name="$(basename "${iface}")"
  case "${name}" in
    en*|eth*)
      if [[ "$(cat "${iface}/operstate" 2>/dev/null || echo down)" == "up" ]]; then
        echo "[PASS] Ethernet interface ${name} is UP"
        ETH_UP=1
      fi
      ;;
  esac
done

if [[ "${ETH_UP}" -ne 1 ]]; then
  echo "[FAIL] No wired Ethernet interface is UP"
  exit 1
fi

echo "Report saved to ${OUT_FILE}"
