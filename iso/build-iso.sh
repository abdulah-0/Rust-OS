#!/usr/bin/env bash
# Builds a bootable, installable Rust-OS ISO (Debian 13 trixie amd64 + Rust tools + Docker + youki + labctl)
# Must run as root on Debian/Ubuntu with: debootstrap squashfs-tools xorriso grub-pc-bin grub-efi-amd64-bin mtools curl
set -euo pipefail

if [[ "${EUID}" -ne 0 ]]; then
  echo "Run as root: sudo bash $0" >&2
  exit 1
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

LABCTL_BIN="${LABCTL_BIN:-${REPO_ROOT}/target/x86_64-unknown-linux-musl/release/labctl}"
OUT_ISO="${OUT_ISO:-${REPO_ROOT}/dist/rust-os-amd64.iso}"
WORK_DIR="${WORK_DIR:-/tmp/rust-os-build}"
CHROOT="${WORK_DIR}/chroot"
ISO_DIR="${WORK_DIR}/iso"

YOUKI_VERSION="${YOUKI_VERSION:-v0.8.0}"
RUSTIC_VERSION="${RUSTIC_VERSION:-v0.12.1}"
DEBIAN_SUITE="${DEBIAN_SUITE:-trixie}"
DEBIAN_MIRROR="${DEBIAN_MIRROR:-http://deb.debian.org/debian}"

if [[ ! -x "${LABCTL_BIN}" ]]; then
  echo "ERROR: labctl binary not found or not executable at ${LABCTL_BIN}" >&2
  echo "Build it first: cargo build --release --target x86_64-unknown-linux-musl -p labctl" >&2
  exit 1
fi

rm -rf "${WORK_DIR}"
mkdir -p "${CHROOT}" "${ISO_DIR}/live" "${ISO_DIR}/boot/grub" "$(dirname "${OUT_ISO}")"

echo "=== [1/7] Bootstrapping Debian ${DEBIAN_SUITE} (amd64 minbase) ==="
if [[ ! -e "/usr/share/debootstrap/scripts/${DEBIAN_SUITE}" && -e "/usr/share/debootstrap/scripts/sid" ]]; then
  ln -s sid "/usr/share/debootstrap/scripts/${DEBIAN_SUITE}"
fi
debootstrap --arch=amd64 --variant=minbase "${DEBIAN_SUITE}" "${CHROOT}" "${DEBIAN_MIRROR}"

cleanup() {
  umount -lf "${CHROOT}/dev/pts" 2>/dev/null || true
  umount -lf "${CHROOT}/dev" 2>/dev/null || true
  umount -lf "${CHROOT}/proc" 2>/dev/null || true
  umount -lf "${CHROOT}/sys" 2>/dev/null || true
}
trap cleanup EXIT

mount --bind /dev "${CHROOT}/dev"
mount --bind /dev/pts "${CHROOT}/dev/pts"
mount --bind /proc "${CHROOT}/proc"
mount --bind /sys "${CHROOT}/sys"

echo "=== [2/7] Installing kernel, systemd, Rust tools, and installer utilities ==="
cat > "${CHROOT}/etc/apt/sources.list" <<EOF
deb ${DEBIAN_MIRROR} ${DEBIAN_SUITE} main contrib non-free-firmware
deb http://security.debian.org/debian-security ${DEBIAN_SUITE}-security main contrib non-free-firmware
EOF

chroot "${CHROOT}" /bin/bash -c "
  set -e
  export DEBIAN_FRONTEND=noninteractive
  apt-get update -y
  apt-get install -y --no-install-recommends \
    linux-image-amd64 \
    live-boot \
    systemd-sysv \
    grub-pc \
    grub-pc-bin \
    grub2-common \
    grub-common \
    parted \
    e2fsprogs \
    squashfs-tools \
    openssh-server \
    zram-tools \
    unattended-upgrades \
    smartmontools \
    curl \
    ca-certificates \
    gnupg \
    ufw \
    iproute2 \
    iputils-ping \
    dhcpcd-base \
    nano \
    less \
    sudo \
    sudo-rs \
    rust-coreutils
"

echo "=== [3/7] Installing Docker Engine + Compose plugin ==="
chroot "${CHROOT}" /bin/bash -c "
  set -e
  export DEBIAN_FRONTEND=noninteractive
  install -m 0755 -d /etc/apt/keyrings
  curl -fsSL https://download.docker.com/linux/debian/gpg -o /etc/apt/keyrings/docker.asc
  chmod a+r /etc/apt/keyrings/docker.asc

  # Use trixie if available on Docker's mirror, otherwise fall back to bookworm
  DOCKER_SUITE='${DEBIAN_SUITE}'
  if ! curl -fsSLI \"https://download.docker.com/linux/debian/dists/\${DOCKER_SUITE}/Release\" >/dev/null 2>&1; then
    DOCKER_SUITE='bookworm'
  fi

  echo \"deb [arch=amd64 signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/debian \${DOCKER_SUITE} stable\" > /etc/apt/sources.list.d/docker.list
  apt-get update -y
  apt-get install -y --no-install-recommends \
    docker-ce \
    docker-ce-cli \
    containerd.io \
    docker-buildx-plugin \
    docker-compose-plugin
"

echo "=== [4/7] Installing youki (${YOUKI_VERSION}), rustic (${RUSTIC_VERSION}), and labctl ==="
YOUKI_TAR="youki-${YOUKI_VERSION#v}-x86_64-musl.tar.gz"
curl -fsSL "https://github.com/youki-dev/youki/releases/download/${YOUKI_VERSION}/${YOUKI_TAR}" -o "${WORK_DIR}/${YOUKI_TAR}"
tar -xzf "${WORK_DIR}/${YOUKI_TAR}" -C "${WORK_DIR}"
install -m 0755 "$(find "${WORK_DIR}" -maxdepth 3 -type f -name 'youki' | head -n 1)" "${CHROOT}/usr/local/bin/youki"

RUSTIC_TAR="rustic-${RUSTIC_VERSION}-x86_64-unknown-linux-musl.tar.gz"
curl -fsSL "https://github.com/rustic-rs/rustic/releases/download/${RUSTIC_VERSION}/${RUSTIC_TAR}" -o "${WORK_DIR}/${RUSTIC_TAR}"
tar -xzf "${WORK_DIR}/${RUSTIC_TAR}" -C "${WORK_DIR}"
install -m 0755 "$(find "${WORK_DIR}" -maxdepth 3 -type f -name 'rustic' | head -n 1)" "${CHROOT}/usr/local/bin/rustic"

install -m 0755 "${LABCTL_BIN}" "${CHROOT}/usr/local/bin/labctl"
install -m 0755 "${SCRIPT_DIR}/installer/rust-os-install" "${CHROOT}/usr/local/sbin/rust-os-install"

echo "=== [5/7] Applying Rust-OS configuration files ==="
install -d -m 0755 "${CHROOT}/etc/docker"
install -m 0644 "${REPO_ROOT}/config/docker/daemon.json" "${CHROOT}/etc/docker/daemon.json"

install -d -m 0755 "${CHROOT}/etc/systemd/logind.conf.d"
install -m 0644 "${REPO_ROOT}/config/logind/99-homelab-lid.conf" "${CHROOT}/etc/systemd/logind.conf.d/99-homelab-lid.conf"

install -m 0644 "${REPO_ROOT}/config/systemd/labctl-backup.service" "${CHROOT}/etc/systemd/system/labctl-backup.service"
install -m 0644 "${REPO_ROOT}/config/systemd/labctl-backup.timer" "${CHROOT}/etc/systemd/system/labctl-backup.timer"

install -d -m 0755 "${CHROOT}/srv/files" "${CHROOT}/srv/apps/files"
install -m 0644 "${REPO_ROOT}/config/apps/files/compose.yaml" "${CHROOT}/srv/apps/files/compose.yaml"
install -m 0644 "${REPO_ROOT}/config/apps/files/.env.example" "${CHROOT}/srv/apps/files/.env.example"

install -d -m 0700 "${CHROOT}/etc/rustic"
install -m 0600 "${REPO_ROOT}/config/rustic/rustic.toml.example" "${CHROOT}/etc/rustic/rustic.toml.example"

# Enable DHCP on wired Ethernet interfaces via systemd-networkd
install -d -m 0755 "${CHROOT}/etc/systemd/network"
cat > "${CHROOT}/etc/systemd/network/20-wired.network" <<'EOF'
[Match]
Name=en* eth*

[Network]
DHCP=yes
EOF
chroot "${CHROOT}" systemctl enable systemd-networkd || true

# Configure zram-tools
if [[ -f "${CHROOT}/etc/default/zramswap" ]]; then
  sed -i 's/^#\?ALGO=.*/ALGO=zstd/' "${CHROOT}/etc/default/zramswap"
  sed -i 's/^#\?PERCENT=.*/PERCENT=50/' "${CHROOT}/etc/default/zramswap"
fi

# Live boot greeting + auto-login on tty1 so user can immediately run rust-os-install
install -d -m 0755 "${CHROOT}/etc/systemd/system/getty@tty1.service.d"
cat > "${CHROOT}/etc/systemd/system/getty@tty1.service.d/autologin.conf" <<'EOF'
[Service]
ExecStart=
ExecStart=-/sbin/agetty --autologin root --noclear %I $TERM
EOF

cat > "${CHROOT}/etc/motd" <<'EOF'

==============================================================
  Welcome to Rust-OS (Debian 13 + Rust Tools + Docker + youki)
==============================================================
  To install Rust-OS to your laptop's internal disk, run:

      rust-os-install

  Or test commands right now: labctl status | docker --version
==============================================================

EOF

echo "=== [6/7] Cleaning apt caches and generating initramfs ==="
chroot "${CHROOT}" /bin/bash -c "
  set -e
  apt-get clean
  rm -rf /var/lib/apt/lists/* /tmp/* /var/tmp/*
  update-initramfs -u
"

cleanup
trap - EXIT

echo "=== [7/7] Packing squashfs and building bootable ISO ==="
cp "${CHROOT}/boot"/vmlinuz-* "${ISO_DIR}/live/vmlinuz"
cp "${CHROOT}/boot"/initrd.img-* "${ISO_DIR}/live/initrd.img"

mksquashfs "${CHROOT}" "${ISO_DIR}/live/filesystem.squashfs" \
  -comp xz -b 1M -noappend -e boot

install -m 0644 "${SCRIPT_DIR}/grub/grub.cfg" "${ISO_DIR}/boot/grub/grub.cfg"
grub-mkrescue -o "${OUT_ISO}" "${ISO_DIR}" -- -volid "RUST_OS"

sha256sum "${OUT_ISO}" > "${OUT_ISO}.sha256"
echo ""
echo "ISO built successfully: ${OUT_ISO}"
ls -lh "${OUT_ISO}"
