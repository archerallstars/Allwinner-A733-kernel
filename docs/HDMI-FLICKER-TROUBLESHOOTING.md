# HDMI Display Flicker Troubleshooting (Allwinner A733 / Banana Pi BPI-M8)

## Symptom
The HDMI monitor may flicker or momentarily blank out during active Gigabit Ethernet (`eth0`) traffic or other heavy I/O bursts—particularly on the **Banana Pi BPI-M8** when driving high-resolution displays (e.g., `2560x1440` @ `241.7 MHz` pixel clock).

## Likely Causes

1. **5V USB-C Power Supply Headroom / Voltage Droop**
   - Banana Pi BPI-M8 uses the **Realtek RTL8211F** Gigabit Ethernet PHY (unlike the **Maxio MAE0621A** PHY on Radxa Cubie A7A/A7S), which can draw more current during an active GbE link.
   - Gigabit Ethernet (`RTL8211F` PHY + `GMAC-210`), HDMI TX (`5520000.hdmi0`), Display Engine (`5000000.de`), and CPU/DRAM all draw peak current simultaneously during network bursts.
   - An underpowered 5V supply, long/thin USB-C cable, or PC USB port can droop under load, affecting the HDMI TMDS/PHY rails (`axp8191-dcdc2` / `axp8191-cldo2`) and causing brief sync loss or flicker.

2. **High-Resolution Display Engine vs. MBUS/NSI Bandwidth Contention**
   - At `2560x1440` (`241.7 MHz` pixel clock), the Display Engine sustains high continuous memory scanout bandwidth across the shared `MBUS`/`NSI` interconnect (`600 MHz`, `dram0` `450 MHz`).
   - Heavy `4500000.ethernet` DMA bursts can contend with Display Engine FIFO refills on some board revisions.

3. **Worn SD Card / Corrupted Kernel Image (unrelated to flicker, but worth checking if panics occur)**
   - If network activity triggers a kernel panic rather than display flicker, verify kernel integrity on the rootfs with `sudo dpkg --verify linux-image-next-sun60iw2`.

## Recommended Checks & Workarounds

1. **Check the Power Supply First**
   - Use a dedicated **5V / 3A (15W+)** or quality USB-PD power adapter with a short, low-resistance USB-C cable.
   - Avoid powering the board from a computer USB port, monitor USB hub, or daisy-chained splitters.

2. **Test Lowering HDMI Resolution to `1920x1080@60`**
   - If upgrading the power supply does not eliminate flicker at `2560x1440`, force `1080p` (`148.5 MHz` pixel clock) in `/boot/extlinux/extlinux.conf` by appending to the `append` line:
     ```text
     video=HDMI-A-1:1920x1080@60
     ```
   - Reboot and re-test `eth0` traffic. If `1080p` is rock-solid, the flicker is bandwidth/signal-margin related at `1440p`.

3. **Inspect Kernel Logs & Regulator State**
   ```bash
   dmesg | grep -iE "hdmi|drm|dwmac|regulator"
   cat /sys/class/drm/card0-HDMI-A-1/modes
   ```

## Live Clock Tree Evidence (`Banana Pi BPI-M8`, `7.4.0-sun60iw2`)

Captured from `/sys/kernel/debug/clk/clk_summary` on live **Banana Pi BPI-M8** hardware, confirming that **HDMI (`hdcp-esm`)** and **Ethernet (`gmac0-phy`)** share the same `pll-peri0-300m` clock branch (in addition to `dcxo` and `pll-peri0` above it):

```text
dcxo26M (26 MHz)
└── dcxo (26 MHz)
    ├── pll-ref (24 MHz)
    │   └── pll-peri0 (2.40 GHz)
    │       └── pll-peri0-2x (1.20 GHz)
    │           ├── pll-peri0-400m (400 MHz)
    │           │   ├── pcie0-axi-slv (400 MHz)  [6000000.pcie]
    │           │   ├── smhc0 (50 MHz)           [4020000.mmc]
    │           │   └── gic (100 MHz)            [2020000.nsi-controller]
    │           │
    │           └── pll-peri0-600m (600 MHz)
    │               ├── mbus / nsi (600 MHz)     [2020000.nsi-controller]
    │               ├── serdes-phy-cfg (100 MHz) [6c00000.serdes]
    │               └── pll-peri0-300m (300 MHz) <-- SHARED BRANCH
    │                   ├── hdcp-esm (300 MHz)   [5520000.hdmi0]    <-- HDMI
    │                   ├── spi0 (50 MHz)        [2540000.spi]
    │                   ├── g2d (300 MHz, off)   [5440000.g2d]
    │                   └── pll-peri0-150m (150 MHz)
    │                       └── gmac0-phy (25 MHz) [4500000.ethernet] <-- ETHERNET
    │
    ├── hdmi, hdmi-sfr (26 MHz)                  [5520000.hdmi0]
    ├── tcontv0 / tcontv1 (26 MHz)               [5730000.tcon3 / 5731000.tcon4]
    ├── gmac0, gmac0-mclk (26 MHz)               [4500000.ethernet]
    └── iommu0/1-sys-{h,p,m}clk (26 MHz)         [3900000.iommu]
```

### Recommended Workarounds
- Use a **higher-rated / better-regulated 5 V power supply** (and short, thick USB-C cable) to handle simultaneous `RTL8211F` Ethernet + HDMI load without rail sag.
- Or **lower the display resolution to `1080p`** to reduce HDMI PHY / display pipeline draw.
