#!/usr/bin/env bash
# ==============================================================================
# Install GleamOS Liquid Glass UI (native C GTK3 suite + theme overlays)
# into a mounted Debian (trixie/bookworm) arm64 rootfs image.
# ==============================================================================
set -euo pipefail

MNT="${1:-}"
BOARD_USER="${2:-bananapi}"
GLEAM_REPO="${GLEAM_REPO:-https://github.com/Spidermonkey1234/gleam-os.git}"
GLEAM_REF="${GLEAM_REF:-main}"

if [[ -z "${MNT}" || ! -d "${MNT}" ]]; then
    echo "Usage: $0 <mounted-rootfs-dir> [board-user]" >&2
    exit 1
fi

WORK_DIR="$(mktemp -d /tmp/gleam-os-src.XXXXXX)"
cleanup() { rm -rf "${WORK_DIR}"; }
trap cleanup EXIT

echo "[*] Cloning GleamOS (${GLEAM_REF}) from ${GLEAM_REPO}..."
git clone --depth 1 --branch "${GLEAM_REF}" "${GLEAM_REPO}" "${WORK_DIR}/gleam-os"

# Stage source inside target rootfs for native aarch64 compilation
sudo rm -rf "${MNT}/tmp/gleam-build"
sudo mkdir -p "${MNT}/tmp/gleam-build"
sudo cp -a "${WORK_DIR}/gleam-os/src/." "${MNT}/tmp/gleam-build/"
sudo sed -i 's/\r$//' "${MNT}/tmp/gleam-build/"*.c "${MNT}/tmp/gleam-build/Makefile"

echo "[*] Installing GTK3/GLib build dependencies inside Debian chroot..."
sudo chroot "${MNT}" /bin/bash -euo pipefail -c '
    export DEBIAN_FRONTEND=noninteractive
    apt-get update -o Acquire::Retries=3
    apt-get install -y --no-install-recommends \
        build-essential pkg-config libgtk-3-0 libglib2.0-0 libgtk-3-dev libglib2.0-dev
'

echo "[*] Compiling GleamOS native C binaries for arm64..."
sudo chroot "${MNT}" /bin/bash -euo pipefail -c '
    cd /tmp/gleam-build
    make -j"$(nproc)"
    mkdir -p /usr/libexec/cutefish-compat /usr/local/bin
    for bin in gleamd gleam-glass-ui gleam-store-ui gleam-update-ui gleam-webapps-ui \
               gleam-boot-ui gleam-bench-ui gleam-welcome-ui; do
        if [[ -f "${bin}" ]]; then
            strip "${bin}" || true
            install -m 0755 "${bin}" "/usr/libexec/cutefish-compat/${bin}"
            ln -sf "/usr/libexec/cutefish-compat/${bin}" "/usr/local/bin/${bin}"
        fi
    done
'

echo "[*] Applying safe GleamOS theme, launcher, and sysctl overlays..."
# Keep U-Boot / A733 boot configs untouched (skip grub, initramfs, apt pins, sudoers)
if [[ -f "${WORK_DIR}/gleam-os/system/etc/skel/.config/gtk-3.0/settings.ini" ]]; then
    sudo mkdir -p "${MNT}/etc/skel/.config/gtk-3.0" "${MNT}/home/${BOARD_USER}/.config/gtk-3.0"
    sudo cp -f "${WORK_DIR}/gleam-os/system/etc/skel/.config/gtk-3.0/settings.ini" \
        "${MNT}/etc/skel/.config/gtk-3.0/settings.ini"
    sudo cp -f "${WORK_DIR}/gleam-os/system/etc/skel/.config/gtk-3.0/settings.ini" \
        "${MNT}/home/${BOARD_USER}/.config/gtk-3.0/settings.ini"
fi

if [[ -f "${WORK_DIR}/gleam-os/system/etc/sysctl.d/99-cutefish-flow-lightweight.conf" ]]; then
    sudo mkdir -p "${MNT}/etc/sysctl.d"
    sudo cp -f "${WORK_DIR}/gleam-os/system/etc/sysctl.d/99-cutefish-flow-lightweight.conf" \
        "${MNT}/etc/sysctl.d/99-gleam-lightweight.conf"
fi

if [[ -f "${WORK_DIR}/gleam-os/assets/gleam-logo.png" ]]; then
    sudo mkdir -p "${MNT}/usr/share/pixmaps"
    sudo cp -f "${WORK_DIR}/gleam-os/assets/gleam-logo.png" "${MNT}/usr/share/pixmaps/gleam-os.png"
fi

# Desktop entry & autostart for GleamOS Glass UI
sudo mkdir -p "${MNT}/usr/share/applications" "${MNT}/etc/xdg/autostart"
sudo tee "${MNT}/usr/share/applications/gleam-glass-ui.desktop" >/dev/null << DESK_EOF
[Desktop Entry]
Type=Application
Name=GleamOS Glass UI
Comment=Lightweight liquid-glass desktop control panel
Exec=/usr/local/bin/gleam-glass-ui
Icon=gleam-os
Terminal=false
Categories=Settings;System;
DESK_EOF

sudo tee "${MNT}/etc/xdg/autostart/gleam-glass-ui.desktop" >/dev/null << AUTO_EOF
[Desktop Entry]
Type=Application
Name=GleamOS Glass UI
Exec=/usr/local/bin/gleam-glass-ui
X-GNOME-Autostart-enabled=true
OnlyShowIn=XFCE;
AUTO_EOF

sudo chroot "${MNT}" /bin/bash -euo pipefail -c "
    chown -R ${BOARD_USER}:${BOARD_USER} /home/${BOARD_USER}/.config 2>/dev/null || true
    rm -rf /tmp/gleam-build
    apt-get purge -y libgtk-3-dev libglib2.0-dev pkg-config || true
    apt-get autoremove -y || true
    apt-get clean
"

echo "[✓] GleamOS Glass UI installed into ${MNT}"
