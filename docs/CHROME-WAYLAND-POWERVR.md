# Chrome, YouTube 2K & PowerVR GPU Acceleration on Wayland (Linux 7.4)

Verified live on **Banana Pi BPI-M8** (`7.4.0-sun60iw2`, `Chrome 159.0.8154.112`, `4 GiB LPDDR5`).

## Key Findings

### 1. Why Wayland (`labwc`) Instead of Xorg
Allwinner A733 separates display scanout (`/dev/dri/card0`, `sunxi-drm`) from the 3D GPU (`/dev/dri/card1` / `/dev/dri/renderD128`, `powervr`).

- **Xorg (`modesetting`)** fails `glamor` initialization on `card0` and exposes **no DRI3** → Chrome falls back to CPU **`llvmpipe`** and auto-passes `--disable-gpu-compositing`.
- **`labwc` Wayland** (`WLR_DRM_DEVICES=/dev/dri/card0`, `WLR_RENDERER=pixman`) allows Chrome (`--ozone-platform=wayland --use-gl=angle --use-angle=gles-egl`) to run directly on **`PowerVR B-Series BXM-4-64 MC1`** via **Mesa Zink** (`VK_EXT_external_memory_dma_buf` + `EGL_EXT_image_dma_buf_import` active).

### 2. Required Environment & Chrome Flags
Set in `~/.config/labwc/environment` (already included in the `desktop-gleam` Wayland image):

```bash
PVR_I_WANT_A_BROKEN_VULKAN_DRIVER=1
VK_ICD_FILENAMES=/usr/share/vulkan/icd.d/powervr_mesa_icd.json
MESA_LOADER_DRIVER_OVERRIDE=zink
MESA_GLES_VERSION_OVERRIDE=3.0
WLR_DRM_DEVICES=/dev/dri/card0
WLR_RENDERER=pixman
XDG_CURRENT_DESKTOP=labwc
```

Launch Chrome with:

```bash
/opt/google/chrome/chrome \
  --ozone-platform=wayland \
  --ignore-gpu-blocklist \
  --enable-gpu-rasterization \
  --enable-zero-copy \
  --use-gl=angle \
  --use-angle=gles-egl \
  --disable-gpu-sandbox
```

Verified `chrome://gpu` output:
- `GL_RENDERER`: `ANGLE (Mesa, zink Vulkan 1.2(PowerVR B-Series BXM-4-64 MC1 (IMAGINATION_OPEN_SOURCE_MESA)), OpenGL ES 3.0 Mesa 25.0.7)`
- `Vulkan`: `PowerVR B-Series BXM-4-64 MC1`, API `1.2.354`, driver `26.2.5`

### 3. Measured Performance: Xorg vs. Wayland (YouTube 2K/4K)

| Metric | Xorg (`llvmpipe`) | `labwc` Wayland (`PowerVR` + `Zink`) |
|---|---|---|
| **GPU process CPU** | `59.5 – 68.5%` | **`22.2 – 26.2%`** |
| **Renderer CPU** | `213 – 252%` | **`148 – 188%`** |
| **Load average** | `4.54 – 7.24` | **`0.67 – 4.46`** |
| **2K@25fps playback** | Heavy drops | **Smooth, tear-free, no vsync issues** |

Use **`cma=512M`** in boot args (defaulted for `bananapi-m8` in `scripts/ci-customize-image.sh`) for comfortable contiguous buffer headroom at high resolutions.

### 4. Cooling Requirement (Heatsink + Active Fan!)
> [!WARNING]
> **Proper cooling (heatsink + active fan) is required for sustained 2K/4K video playback.**

On a bare/passively cooled board, sustained YouTube playback (where YouTube serves **VP9/AV1** decoded on CPU) pushes temperatures to:

- **`cpul`**: **`87°C`**
- **`cpub`**: **`86°C`**
- **`gpu`**: **`82°C`**
- **`ddr`**: **`80°C`**
- **`npu`**: **`78°C`**

At these temperatures the kernel **actively thermal-throttles both CPU clusters by `-286 MHz`**:
- `policy0` (6× Cortex-A55): `1.794 GHz` → **`1.508 GHz`**
- `policy6` (2× Cortex-A76): `2.002 GHz` → **`1.716 GHz`**

That thermal throttle directly causes frame drops during sustained playback. Adding a proper **heatsink and fan** keeps both clusters at full boost clocks.

### 5. Networking & Kernel Hygiene Tips
- **Wi-Fi antenna / dual-NIC**: When using Ethernet (`eth0`), disconnect `wlan0` (`nmcli dev disconnect wlan0`) if no Wi-Fi antenna is attached — a weak `-85 dBm` Wi-Fi link sharing the same subnet causes TLS/player drops (`ERR_CONNECTION_CLOSED` / `ERR_SSL_PROTOCOL_ERROR`).
- **Protect `/boot/uInitrd`**: Install **`wireguard-tools`** only (never the `wireguard` metapackage on Debian 13, which pulls in stock `linux-image-rt-arm64`). Keep `/etc/apt/preferences.d/99-no-debian-kernel.pref` (included automatically in new CI images).
