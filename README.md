# binder-aurora-dkms

Out-of-tree Android Binder (`binder_linux.ko`) DKMS kernel module for stock **`linux-aurora`** (Linux 7.3, `aarch64`, 16 KiB kernel pages) on Apple Silicon Macs (M1/M2+, Omarchy / Arch Linux ARM), including all four `user4k` (`CONFIG_MM_SUBPAGE` + `CONFIG_ARM64_USER4K_EXPERIMENTAL`) compatibility fixes so Waydroid runs cleanly without maintaining a custom kernel fork.

## Why This Exists

Stock `linux-aurora` (`7.3.0-11-1-ARCH`) ships with `CONFIG_PAGE_SIZE_16KB=y`, `CONFIG_ARM64_USER4K_EXPERIMENTAL=y`, and `CONFIG_MM_SUBPAGE=y`, but leaves `CONFIG_ANDROID_BINDER_IPC` and `CONFIG_ANDROID_BINDERFS` unset.

This DKMS package builds `binder_linux.ko` (combining `binder`, `binder_alloc`, `binderfs`, `binder_netlink`, and a minimal symbol-resolution shim `deps.c`) directly against stock `linux-aurora-headers` using Clang/LLD (`LLVM=1`) and rebuilds automatically on kernel upgrades.

## Apple Silicon `user4k` Fixes Included

Android 13 ARM64 userspace runs in 4 KiB page mode (`PR_AURORA_SET_DEFAULT_PAGE_SIZE=4096`, `mm_page_size(mm) == 4096`) on top of the 16 KiB native kernel (`PAGE_SIZE == 16384`). All four fixes from [`patches/binder-user4k.patch`](patches/binder-user4k.patch) are applied:

1. **Relative page-boundary math (`binder_alloc.c`)**: `binder_page_down()`, `binder_page_up()`, and `binder_page_aligned()` compute offsets relative to `alloc->vm_start`, preventing unsigned index underflow when `vm_start` is 4 KiB-aligned.
2. **Subpage insertion (`binder_alloc.c`)**: Uses `vm_insert_pages_range(vma, addr, &page, 1, 0, PAGE_SIZE)` when `mm_page_size(vma->vm_mm) < PAGE_SIZE` so all four 4 KiB subpages are mapped (preventing `VM_FAULT_SIGBUS`), while preserving `vm_insert_page()` for native 16 KiB processes.
3. **Rounded buffer sizing (`binder_alloc.c`)**: Rounds `alloc->buffer_size` down to `PAGE_SIZE` (`round_down(min_t(unsigned long, vma->vm_end - vma->vm_start, SZ_4M), PAGE_SIZE)`) and rejects zero-sized mappings with `-EINVAL`, cleanly handling Android `libbinder`'s `1 MiB - 8 KiB` (`1040384`-byte) mmaps.
4. **16 KiB VMA alignment (`binder.c`)**: Registers `binder_get_unmapped_area()` on `binder_fops` (covering both `/dev/binder*` and `binderfs` devices) so 4 KiB userspace Binder mappings align to 16 KiB kernel-page boundaries and never straddle PMD locks.

## Symbol Resolution & Module Design

- **`deps.c` (13 unexported symbols)**: Registers a temporary kprobe on `kallsyms_lookup_name`, unregisters it immediately after reading `kp.addr`, and resolves only the 13 genuinely unexported Linux 7.3 symbols into `__ro_after_init` pointers (`__wake_up_pollfree`, `can_nice`, `file_close_fd`, `init_ipc_ns`, `list_lru_del`, `lock_vma_under_rcu`, `put_ipc_ns`, `security_binder_set_context_mgr`, `security_binder_transaction`, `security_binder_transfer_binder`, `security_binder_transfer_file`, `task_work_add`, `zap_vma_range`). Fails module initialization cleanly if any symbol is missing.
- **Unique module parameters**: `binder_alloc.c`'s `debug_mask` is renamed to `alloc_debug_mask` to avoid a sysfs collision with `binder.c`'s `debug_mask` when linked into a single loadable module.
- **Device nodes + `binderfs`**: Creates `/dev/binder`, `/dev/hwbinder`, and `/dev/vndbinder` via `devices="binder,hwbinder,vndbinder"` and registers `binderfs` (`nodev binder` in `/proc/filesystems`).
- **Intentionally non-unloadable (`[permanent]`)**: Omits `module_exit()` because `binder_release()` schedules asynchronous `binder_deferred_work` and `task_work_add()` callbacks onto user tasks without holding a module reference, matching upstream `CONFIG_ANDROID_BINDER_IPC=bool` safety semantics.
- **Safe coexistence (`BUILD_EXCLUSIVE_CONFIG`)**: `dkms.conf` specifies `BUILD_EXCLUSIVE_CONFIG="!CONFIG_ANDROID_BINDER_IPC CONFIG_KPROBES CONFIG_KALLSYMS_ALL"` so DKMS automatically skips any fallback kernel that already has Binder built in.

## Prerequisites

- Stock `linux-aurora` + `linux-aurora-headers` (7.3+) booted with `user4k=on` in kernel cmdline
- Build & DKMS toolchain:
  ```bash
  sudo pacman -S --needed dkms clang llvm lld bc
  ```

## Installation

### Option A: Omarchy-Native Package (`PKGBUILD` + `omarchy install`)

Install the Arch/Omarchy package (registers DKMS sources, modprobe/modules-load config, and native `omarchy install waydroid` / `omarchy install waydroid ui` commands):

```bash
git clone https://github.com/sh1neiNouzen86/binder-aurora-dkms.git
cd binder-aurora-dkms
makepkg -si
```

Then use the native Omarchy CLI commands:

```bash
omarchy install waydroid             # Installs Waydroid + user4k wrapper + SwiftShader + UFW rules + resize-safe floating rule
omarchy install waydroid ui --list   # Lists 10 famous Android UI presets (xiaomi, pixel, samsung, oneplus, dex, nothing, ...)
omarchy install waydroid ui samsung  # Switches Android UI preset live and auto-grants launcher permissions
omarchy-waydroid-window float phone right  # Locks floating window & Waydroid surface size (prevents SwiftShader surfaceflinger resize crashes)
```

Both commands register automatically in `omarchy install --help`.

### Option B: Direct Script Install (No Package)

#### 1. Build & Install the DKMS Module

```bash
sudo ./install-dkms.sh
```

This installs the source to `/usr/src/binder-aurora-7.3/`, builds and installs `binder_linux.ko` with `LLVM=1`, configures `/etc/modprobe.d/binder_linux.conf` and `/etc/modules-load.d/waydroid-binder.conf`, and loads `binder_linux` if already running the target kernel.

#### 2. Configure Waydroid Runtime for Apple Silicon (Optional)

```bash
sudo ./scripts/setup-waydroid-aurora.sh
```

This configures:
- `/usr/local/bin/waydroid-container-user4k` + systemd drop-in (`PR_AURORA_SET_DEFAULT_PAGE_SIZE=4096`)
- `/usr/local/bin/waydroid` wrapper (pins `/usr/bin/python3` so `mise`/`pyenv` shims don't break `waydroid`)
- SwiftShader fallback (`ro.hardware.gralloc=default`, `ro.hardware.egl=swiftshader`) for Apple M1/M2+ `aurora` GPU
- Interface-scoped UFW rules on `waydroid0` (UDP 67, port 53, route allow) if UFW is active

## Verification

```bash
dkms status
modinfo binder_linux
lsmod | grep binder
ls -la /dev/binder /dev/hwbinder /dev/vndbinder
grep binder /proc/filesystems
waydroid status
```

## Uninstall

```bash
sudo dkms remove -m binder-aurora -v 7.3 --all
sudo rm -rf /usr/src/binder-aurora-7.3 /etc/modprobe.d/binder_linux.conf /etc/modules-load.d/waydroid-binder.conf
```

## License

GPL-2.0-only (matching the upstream Linux kernel Android Binder driver).
