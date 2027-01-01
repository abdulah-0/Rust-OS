#!/usr/bin/env bash
# Phase 3: Install Docker Engine, Compose plugin, and pinned youki runtime
# Idempotent; run as root or via sudo.
set -euo pipefail

if [[ "${EUID}" -ne 0 ]]; then
  echo "Please run as root (e.g., sudo bash $0)" >&2
  exit 1
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
YOUKI_VERSION="${YOUKI_VERSION:-v0.8.0}"
YOUKI_SHA256="${YOUKI_SHA256:-}"

echo "=== Phase 3: Installing Docker Engine & youki (${YOUKI_VERSION}) ==="

export DEBIAN_FRONTEND=noninteractive
apt-get update -y
apt-get install -y --no-install-recommends ca-certificates curl gnupg

# 1. Add Docker official GPG key & Debian repository
install -m 0755 -d /etc/apt/keyrings
if [[ ! -f /etc/apt/keyrings/docker.asc ]]; then
  curl -fsSL https://download.docker.com/linux/debian/gpg -o /etc/apt/keyrings/docker.asc
  chmod a+r /etc/apt/keyrings/docker.asc
fi

CODENAME="$(. /etc/os-release && echo "${VERSION_CODENAME}")"
ARCH="$(dpkg --print-architecture)"
cat > /etc/apt/sources.list.d/docker.list <<EOF
deb [arch=${ARCH} signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/debian ${CODENAME} stable
EOF

apt-get update -y
apt-get install -y --no-install-recommends \
  docker-ce \
  docker-ce-cli \
  containerd.io \
  docker-buildx-plugin \
  docker-compose-plugin

# Add SUDO_USER to docker group if present
if [[ -n "${SUDO_USER:-}" && "${SUDO_USER}" != "root" ]]; then
  usermod -aG docker "${SUDO_USER}"
fi

# 2. Install pinned youki musl binary
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "${TMP_DIR}"' EXIT

YOUKI_TAR="youki-${YOUKI_VERSION#v}-x86_64-musl.tar.gz"
YOUKI_URL="https://github.com/youki-dev/youki/releases/download/${YOUKI_VERSION}/${YOUKI_TAR}"

echo "Downloading ${YOUKI_URL}..."
curl -fsSL "${YOUKI_URL}" -o "${TMP_DIR}/${YOUKI_TAR}"

if [[ -n "${YOUKI_SHA256}" ]]; then
  echo "${YOUKI_SHA256}  ${TMP_DIR}/${YOUKI_TAR}" | sha256sum -c -
else
  # Attempt to download checksum file if published alongside release
  if curl -fsSL "${YOUKI_URL}.sha256" -o "${TMP_DIR}/${YOUKI_TAR}.sha256" 2>/dev/null; then
    (cd "${TMP_DIR}" && sha256sum -c "${YOUKI_TAR}.sha256")
  else
    echo "[WARN] No YOUKI_SHA256 provided and no .sha256 asset found; skipping checksum verification."
  fi
fi

tar -xzf "${TMP_DIR}/${YOUKI_TAR}" -C "${TMP_DIR}"
YOUKI_BIN="$(find "${TMP_DIR}" -type f -name 'youki' | head -n 1)"
if [[ -z "${YOUKI_BIN}" ]]; then
  echo "[FAIL] youki binary not found inside ${YOUKI_TAR}" >&2
  exit 1
fi
install -m 0755 "${YOUKI_BIN}" /usr/local/bin/youki

# 3. Configure Docker daemon.json
install -d -m 0755 /etc/docker
install -m 0644 "${REPO_ROOT}/config/docker/daemon.json" /etc/docker/daemon.json

systemctl enable --now docker
systemctl restart docker

echo "Phase 3 setup complete."
