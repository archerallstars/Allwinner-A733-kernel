#!/usr/bin/env bash
# ==============================================================================
# Install GleamOS Liquid Glass UI + labwc Wayland Desktop (Waybar, Wofi start
# menu, Foot terminal, XWayland) into a Debian (trixie/bookworm) arm64 rootfs.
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
sudo sed -i "s/\r$//" "${MNT}/tmp/gleam-build/"*.c "${MNT}/tmp/gleam-build/Makefile"

echo "[*] Installing Wayland desktop (labwc, waybar, wofi, foot, xwayland) & GTK3 build deps..."
sudo chroot "${MNT}" /bin/bash -euo pipefail -c "
    export DEBIAN_FRONTEND=noninteractive
    apt-get update -o Acquire::Retries=3
    apt-get install -y --no-install-recommends \
        labwc xwayland waybar wofi foot wlr-randr swaybg pavucontrol \
        build-essential pkg-config libgtk-3-0 libglib2.0-0 libgtk-3-dev libglib2.0-dev
"

echo "[*] Compiling GleamOS native C binaries for arm64..."
sudo chroot "${MNT}" /bin/bash -euo pipefail -c "
    cd /tmp/gleam-build
    make -j\"\$(nproc)\"
    mkdir -p /usr/libexec/cutefish-compat /usr/local/bin
    for bin in gleamd gleam-glass-ui gleam-store-ui gleam-update-ui gleam-webapps-ui \
               gleam-boot-ui gleam-bench-ui gleam-welcome-ui; do
        if [[ -f \"\${bin}\" ]]; then
            strip \"\${bin}\" || true
            install -m 0755 \"\${bin}\" \"/usr/libexec/cutefish-compat/\${bin}\"
            ln -sf \"/usr/libexec/cutefish-compat/\${bin}\" \"/usr/local/bin/\${bin}\"
        fi
    done
"

echo "[*] Applying GleamOS theme, wallpaper, and sysctl overlays..."
if [[ -f "${WORK_DIR}/gleam-os/system/etc/skel/.config/gtk-3.0/settings.ini" ]]; then
    sudo mkdir -p "${MNT}/etc/skel/.config/gtk-3.0" "${MNT}/home/${BOARD_USER}/.config/gtk-3.0"
    sudo cp -f "${WORK_DIR}/gleam-os/system/etc/skel/.config/gtk-3.0/settings.ini" "${MNT}/etc/skel/.config/gtk-3.0/settings.ini"
    sudo cp -f "${WORK_DIR}/gleam-os/system/etc/skel/.config/gtk-3.0/settings.ini" "${MNT}/home/${BOARD_USER}/.config/gtk-3.0/settings.ini"
fi

if [[ -f "${WORK_DIR}/gleam-os/system/etc/sysctl.d/99-cutefish-flow-lightweight.conf" ]]; then
    sudo mkdir -p "${MNT}/etc/sysctl.d"
    sudo cp -f "${WORK_DIR}/gleam-os/system/etc/sysctl.d/99-cutefish-flow-lightweight.conf" "${MNT}/etc/sysctl.d/99-gleam-lightweight.conf"
fi

if [[ -f "${WORK_DIR}/gleam-os/assets/gleam-logo.png" ]]; then
    sudo mkdir -p "${MNT}/usr/share/pixmaps"
    sudo cp -f "${WORK_DIR}/gleam-os/assets/gleam-logo.png" "${MNT}/usr/share/pixmaps/gleam-os.png"
fi

# Desktop entry for GleamOS Glass UI (launched from Wofi start menu)
sudo mkdir -p "${MNT}/usr/share/applications"
sudo rm -f "${MNT}/etc/xdg/autostart/gleam-glass-ui.desktop"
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

# Configure labwc Wayland session + Waybar translucent glass bar + Wofi start menu
echo "[*] Configuring labwc Wayland desktop, Waybar glass bar, and Wofi start menu..."
for TARGET_CFG in "${MNT}/etc/skel/.config" "${MNT}/home/${BOARD_USER}/.config"; do
    sudo mkdir -p "${TARGET_CFG}/labwc" "${TARGET_CFG}/waybar" "${TARGET_CFG}/wofi"

    sudo tee "${TARGET_CFG}/labwc/environment" >/dev/null << 'ENV_EOF'
PVR_I_WANT_A_BROKEN_VULKAN_DRIVER=1
VK_ICD_FILENAMES=/usr/share/vulkan/icd.d/powervr_mesa_icd.json
MESA_LOADER_DRIVER_OVERRIDE=zink
MESA_GLES_VERSION_OVERRIDE=3.0
WLR_DRM_DEVICES=/dev/dri/card0
WLR_RENDERER=pixman
XDG_CURRENT_DESKTOP=labwc
ENV_EOF

    sudo tee "${TARGET_CFG}/labwc/autostart" >/dev/null << 'AUTO_EOF'
wlr-randr --output HDMI-A-1 --mode 1920x1080@60 2>/dev/null || true
swaybg -c "#0b1017" >/dev/null 2>&1 &
waybar >/dev/null 2>&1 &
AUTO_EOF

    sudo tee "${TARGET_CFG}/labwc/menu.xml" >/dev/null << 'MENU_EOF'
<?xml version="1.0" encoding="UTF-8"?>
<openbox_menu>
  <menu id="root-menu" label="GleamOS">
    <item label="Applications (Start Menu)">
      <action name="Execute" command="wofi --show drun" />
    </item>
    <item label="Terminal">
      <action name="Execute" command="foot" />
    </item>
    <item label="GleamOS Glass UI">
      <action name="Execute" command="/usr/local/bin/gleam-glass-ui" />
    </item>
    <item label="File Manager">
      <action name="Execute" command="thunar" />
    </item>
    <separator />
    <item label="Reconfigure">
      <action name="Reconfigure" />
    </item>
    <item label="Log Out">
      <action name="Exit" />
    </item>
  </menu>
</openbox_menu>
MENU_EOF

    sudo tee "${TARGET_CFG}/waybar/config.jsonc" >/dev/null << 'WB_EOF'
{
  "layer": "top",
  "position": "top",
  "height": 34,
  "margin-top": 4,
  "margin-left": 8,
  "margin-right": 8,
  "modules-left": ["custom/launcher", "wlr/workspaces"],
  "modules-center": ["clock"],
  "modules-right": ["network", "pulseaudio", "cpu", "memory", "tray", "custom/power"],
  "custom/launcher": {
    "format": "Apps",
    "tooltip": false,
    "on-click": "wofi --show drun"
  },
  "wlr/workspaces": {
    "format": "{name}"
  },
  "clock": {
    "format": "{:%a %b %d  %H:%M}"
  },
  "network": {
    "format-wifi": "WiFi {signalStrength}%",
    "format-ethernet": "LAN",
    "format-disconnected": "Offline"
  },
  "pulseaudio": {
    "format": "Vol {volume}%",
    "on-click": "pavucontrol"
  },
  "cpu": {
    "format": "CPU {usage}%"
  },
  "memory": {
    "format": "RAM {percentage}%"
  },
  "tray": {
    "spacing": 8
  },
  "custom/power": {
    "format": "Power",
    "tooltip": false,
    "on-click": "wofi --show dmenu -p Power <<< $'Reboot\nPower Off\nLog Out' | { read -r c; case \"$c\" in Reboot) systemctl reboot;; \"Power Off\") systemctl poweroff;; \"Log Out\") labwc --exit;; esac; }"
  }
}
WB_EOF

    sudo tee "${TARGET_CFG}/waybar/style.css" >/dev/null << 'CSS_EOF'
* {
  font-family: "Inter", "DejaVu Sans", sans-serif;
  font-size: 13px;
  border: none;
  border-radius: 0;
}
window#waybar {
  background: rgba(15, 23, 42, 0.62);
  color: #f8fafc;
  border: 1px solid rgba(255, 255, 255, 0.16);
  border-radius: 12px;
}
#custom-launcher {
  background: rgba(56, 189, 248, 0.24);
  color: #e0f2fe;
  font-weight: 700;
  padding: 0 14px;
  margin: 4px 6px;
  border-radius: 8px;
}
#custom-launcher:hover {
  background: rgba(56, 189, 248, 0.42);
}
#workspaces button {
  padding: 0 10px;
  color: #cbd5e1;
  border-radius: 8px;
  margin: 4px 2px;
}
#workspaces button.active {
  background: rgba(255, 255, 255, 0.18);
  color: #ffffff;
}
#clock, #network, #pulseaudio, #cpu, #memory, #tray, #custom-power {
  padding: 0 10px;
  margin: 4px 2px;
  color: #f1f5f9;
}
#custom-power {
  color: #fca5a5;
  font-weight: 600;
  padding-right: 12px;
}
CSS_EOF

    sudo tee "${TARGET_CFG}/wofi/style.css" >/dev/null << 'WOFI_EOF'
window {
  background-color: rgba(15, 23, 42, 0.88);
  border: 1px solid rgba(255, 255, 255, 0.18);
  border-radius: 14px;
  font-family: "Inter", "DejaVu Sans", sans-serif;
  color: #f8fafc;
}
#input {
  margin: 10px;
  padding: 8px 12px;
  border-radius: 8px;
  background-color: rgba(30, 41, 59, 0.9);
  color: #ffffff;
  border: 1px solid rgba(56, 189, 248, 0.35);
}
#entry:selected {
  background-color: rgba(56, 189, 248, 0.28);
  border-radius: 8px;
}
WOFI_EOF
done

# Default LightDM autologin to labwc Wayland
if [[ -d "${MNT}/etc/lightdm" ]]; then
    sudo mkdir -p "${MNT}/etc/lightdm/lightdm.conf.d"
    sudo tee "${MNT}/etc/lightdm/lightdm.conf.d/99-wayland-default.conf" >/dev/null << 'LDM_EOF'
[Seat:*]
user-session=labwc
autologin-session=labwc
LDM_EOF
fi

sudo chroot "${MNT}" /bin/bash -euo pipefail -c "
    chown -R ${BOARD_USER}:${BOARD_USER} /home/${BOARD_USER}/.config 2>/dev/null || true
    rm -rf /tmp/gleam-build
    apt-get purge -y libgtk-3-dev libglib2.0-dev pkg-config || true
    apt-get autoremove -y || true
    apt-get clean
"

echo "[✓] GleamOS Glass UI + labwc Wayland desktop installed into ${MNT}"
