# Maintainer: shineiNouzen86 <shinei.nouzen86@yahoo.com>
pkgname=binder-aurora-dkms
pkgver=7.3
pkgrel=1
pkgdesc="Out-of-tree Android Binder DKMS module (binder_linux.ko) with Apple Silicon user4k fixes for stock linux-aurora"
arch=('aarch64')
url="https://github.com/sh1neiNouzen86/binder-aurora-dkms"
license=('GPL-2.0-only')
depends=('dkms' 'clang' 'llvm' 'lld' 'bc')
optdepends=(
  'linux-aurora-headers: Kernel headers for stock linux-aurora'
  'waydroid: Android container runtime'
  'android-tools: ADB for Waydroid UI reskinning and APK management'
)
provides=('BINDER-MODULE')

package() {
  local _src="${startdir}"
  local _dst="${pkgdir}/usr/src/binder-aurora-${pkgver}"

  install -dm755 "${_dst}"
  for _f in \
    Kbuild Makefile dkms.conf \
    deps.h deps.c \
    binder.c binder_alloc.c binder_alloc.h \
    binder_internal.h binder_trace.h \
    binderfs.c binder_netlink.c binder_netlink.h dbitmap.h; do
    install -Dm644 "${_src}/${_f}" "${_dst}/${_f}"
  done

  install -Dm644 /dev/stdin "${pkgdir}/usr/lib/modprobe.d/binder_linux.conf" <<'EOF'
options binder_linux devices="binder,hwbinder,vndbinder"
EOF

  install -Dm644 /dev/stdin "${pkgdir}/usr/lib/modules-load.d/waydroid-binder.conf" <<'EOF'
binder_linux
EOF

  install -Dm755 "${_src}/omarchy/omarchy-install-waydroid" "${pkgdir}/usr/bin/omarchy-install-waydroid"
  install -Dm755 "${_src}/omarchy/omarchy-install-waydroid-ui" "${pkgdir}/usr/bin/omarchy-install-waydroid-ui"
  install -Dm755 "${_src}/omarchy/omarchy-waydroid-window" "${pkgdir}/usr/bin/omarchy-waydroid-window"
}
