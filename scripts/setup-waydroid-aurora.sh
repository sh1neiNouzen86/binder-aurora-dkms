#!/usr/bin/env bash
# Configure Waydroid runtime requirements for stock linux-aurora on Apple Silicon:
#   1. 4 KiB userspace wrapper (PR_AURORA_SET_DEFAULT_PAGE_SIZE=4096) for Android 13
#      running on Apple Silicon's 16 KiB native kernel (requires user4k=on cmdline).
#   2. /usr/local/bin/waydroid wrapper forcing /usr/bin/python3 so version-manager
#      shims (mise, pyenv, asdf) do not shadow Arch's system python-dbus/gbinder.
#   3. SwiftShader software rendering fallback in waydroid_base.prop for Apple AGX
#      (aurora DRM driver not supported by LineageOS 20 Android Mesa/minigbm).
#   4. Interface-scoped UFW rules on waydroid0 (DHCP/DNS/routing) if UFW is active.
set -euo pipefail

if [[ $EUID -ne 0 ]]; then
    echo "Run as root: sudo $0" >&2
    exit 1
fi

echo "==> 1. Installing 4K userspace wrapper for waydroid-container.service"
install -d -m 755 /usr/local/bin
cat > /usr/local/bin/waydroid-container-user4k <<'PYEOF'
#!/usr/bin/python3
import ctypes
import os

PR_AURORA_SET_DEFAULT_PAGE_SIZE = 0x41555003
libc = ctypes.CDLL(None, use_errno=True)
rc = libc.prctl(PR_AURORA_SET_DEFAULT_PAGE_SIZE, 4096, 0, 0, 0)
if rc != 0:
    err = ctypes.get_errno()
    print(f"waydroid-container-user4k: prctl(4096) returned {rc} (errno={err})", flush=True)

os.execv("/usr/bin/python3", ["/usr/bin/python3", "/usr/bin/waydroid", "container", "start"])
PYEOF
chmod 755 /usr/local/bin/waydroid-container-user4k

install -d -m 755 /etc/systemd/system/waydroid-container.service.d
cat > /etc/systemd/system/waydroid-container.service.d/10-aurora-user4k.conf <<'EOF'
[Service]
ExecStart=
ExecStart=/usr/local/bin/waydroid-container-user4k
EOF
chmod 644 /etc/systemd/system/waydroid-container.service.d/10-aurora-user4k.conf

echo "==> 2. Installing /usr/local/bin/waydroid system-Python wrapper"
cat > /usr/local/bin/waydroid <<'EOF'
#!/bin/sh
exec /usr/bin/python3 /usr/bin/waydroid "$@"
EOF
chmod 755 /usr/local/bin/waydroid

echo "==> 3. Configuring SwiftShader fallback in /var/lib/waydroid/waydroid_base.prop (if initialized)"
BASE_PROP="/var/lib/waydroid/waydroid_base.prop"
if [[ -f "${BASE_PROP}" ]]; then
    sed -i '/^ro\.hardware\.gralloc=/d; /^ro\.hardware\.egl=/d; /^gralloc\.gbm\.device=/d' "${BASE_PROP}"
    printf 'ro.hardware.gralloc=default\nro.hardware.egl=swiftshader\n' >> "${BASE_PROP}"
    echo "Updated ${BASE_PROP}"
else
    echo "Skipped (${BASE_PROP} not found yet — run 'sudo waydroid init' first, then re-run this script)"
fi

echo "==> 4. Configuring interface-scoped UFW rules on waydroid0 (if UFW is active)"
if command -v ufw >/dev/null && ufw status 2>/dev/null | grep -q '^Status: active'; then
    ufw allow in on waydroid0 to any port 67 proto udp
    ufw allow in on waydroid0 to any port 53
    ufw route allow in on waydroid0
else
    echo "UFW not active — skipped"
fi

echo "==> 5. Reloading systemd and enabling waydroid-container.service"
systemctl daemon-reload
systemctl enable --now waydroid-container.service
systemctl restart waydroid-container.service
echo "DONE."
