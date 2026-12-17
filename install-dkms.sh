#!/usr/bin/env bash
# Install binder-aurora 7.3 DKMS module for stock linux-aurora, configure
# modprobe/modules-load, and verify DKMS + modinfo output.
#
# Usage:
#   sudo ./install-dkms.sh [kernel-release]
#
# If kernel-release is omitted, targets the running kernel (or /usr/src/linux-aurora
# if the running kernel already has built-in Binder).
set -euo pipefail

if [[ $EUID -ne 0 ]]; then
    echo "Run as root: sudo $0 [kernel-release]" >&2
    exit 1
fi

SRC_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PKG="binder-aurora"
VER="7.3"
DST_DIR="/usr/src/${PKG}-${VER}"

if [[ -n "${1:-}" ]]; then
    KVER="$1"
elif [[ -L /usr/src/linux-aurora ]]; then
    KVER="$(basename "$(dirname "$(readlink -f /usr/src/linux-aurora)")")"
else
    KVER="$(uname -r)"
fi

KBUILD="/usr/lib/modules/${KVER}/build"

echo "==> 1. Verifying target kernel headers (${KVER})"
[[ -d "${KBUILD}" ]] || { echo "ERROR: missing ${KBUILD} (install linux-aurora-headers)" >&2; exit 1; }
command -v dkms >/dev/null || { echo "ERROR: dkms not installed (sudo pacman -S dkms)" >&2; exit 1; }
command -v clang >/dev/null || { echo "ERROR: clang not installed (sudo pacman -S clang llvm lld bc)" >&2; exit 1; }
command -v ld.lld >/dev/null || { echo "ERROR: lld not installed (sudo pacman -S lld)" >&2; exit 1; }

if grep -q '^CONFIG_ANDROID_BINDER_IPC=[ym]' "${KBUILD}/.config" 2>/dev/null; then
    echo "ERROR: target kernel ${KVER} already has CONFIG_ANDROID_BINDER_IPC enabled." >&2
    exit 1
fi

echo "==> 2. Installing DKMS source tree to ${DST_DIR}"
dkms remove -m "${PKG}" -v "${VER}" --all 2>/dev/null || true
rm -rf "${DST_DIR}"
mkdir -p "${DST_DIR}"
for f in \
    Kbuild Makefile dkms.conf \
    deps.h deps.c \
    binder.c binder_alloc.c binder_alloc.h \
    binder_internal.h binder_trace.h \
    binderfs.c binder_netlink.c binder_netlink.h dbitmap.h; do
    install -m 644 "${SRC_DIR}/${f}" "${DST_DIR}/${f}"
done

echo "==> 3. Registering, building, and installing DKMS module for ${KVER}"
dkms install -m "${PKG}" -v "${VER}" -k "${KVER}"

echo "==> 4. Installing modprobe and modules-load configuration"
cat > /etc/modprobe.d/binder_linux.conf <<'EOF'
options binder_linux devices="binder,hwbinder,vndbinder"
EOF
chmod 644 /etc/modprobe.d/binder_linux.conf

cat > /etc/modules-load.d/waydroid-binder.conf <<'EOF'
binder_linux
EOF
chmod 644 /etc/modules-load.d/waydroid-binder.conf

echo "==> 5. Verifying DKMS status and modinfo"
dkms status
MOD_PATH="$(find "/usr/lib/modules/${KVER}/updates/dkms" -maxdepth 1 -name 'binder_linux.ko*' | head -n 1)"
[[ -n "${MOD_PATH}" ]] || { echo "ERROR: binder_linux module not found in updates/dkms" >&2; exit 1; }
modinfo "${MOD_PATH}"

if [[ "$(uname -r)" == "${KVER}" ]]; then
    echo "==> 6. Loading binder_linux into running kernel (${KVER})"
    modprobe binder_linux
    ls -la /dev/binder /dev/hwbinder /dev/vndbinder
    grep binder /proc/filesystems
else
    echo "==> Done. Reboot into ${KVER} to load binder_linux automatically."
fi
