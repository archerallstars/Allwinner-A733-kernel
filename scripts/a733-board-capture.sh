#!/usr/bin/env bash
# ==============================================================================
# Allwinner A733 (sun60iw2) First-Boot Board Capture Script
# Run on a newly arrived board's vendor image to collect hardware bring-up data:
#   - kernel, cmdline, CPU, memory, block devices, modules, network
#   - dmesg (boot log, PMIC, clocks, USB, PCIe, MMC, DRM, Wi-Fi, IOMMU)
#   - active Device Tree (/proc/device-tree -> DTS if dtc is available)
#   - /sys/kernel/debug/gpio, regulator_summary, clk_summary
#   - optional: --dump-boot /dev/mmcblkX (saves first 32 MiB bootloader area)
# ==============================================================================
set -euo pipefail

BOARD_NAME="${1:-unknown-a733}"
DUMP_BOOT_DEV=""
if [[ "${1:-}" == "--dump-boot" ]]; then
    DUMP_BOOT_DEV="${2:-}"
    BOARD_NAME="${3:-unknown-a733}"
elif [[ "${2:-}" == "--dump-boot" ]]; then
    DUMP_BOOT_DEV="${3:-}"
fi

STAMP="$(date -u +%Y%m%d-%H%M%SZ)"
SAFE_NAME="$(echo "${BOARD_NAME}" | tr -c 'A-Za-z0-9._-' '_' | sed 's/_*$//')"
OUT_DIR="$(mktemp -d "/tmp/a733-capture-${SAFE_NAME}.XXXXXX")"
ARCHIVE="${PWD}/a733-capture-${SAFE_NAME}-${STAMP}.tar.gz"
trap 'rm -rf "${OUT_DIR}"' EXIT

if [[ "$(id -u)" -ne 0 ]]; then
    echo "Please run as root (sudo bash $0 <board-name> [--dump-boot /dev/mmcblkX])." >&2
    exit 1
fi

echo "[*] Capturing hardware state for '${SAFE_NAME}'..."

# Ensure debugfs is mounted
mountpoint -q /sys/kernel/debug 2>/dev/null || mount -t debugfs none /sys/kernel/debug 2>/dev/null || true

# 1. System summary
{
    echo "=== BOARD ==="
    echo "board=${SAFE_NAME}"
    echo "timestamp_utc=${STAMP}"
    tr '\0' ' ' < /proc/device-tree/model 2>/dev/null || true
    echo
    echo "=== UNAME ==="
    uname -a
    echo "=== CMDLINE ==="
    cat /proc/cmdline
    echo "=== OS-RELEASE ==="
    cat /etc/os-release 2>/dev/null || true
    echo "=== MEMORY ==="
    free -h
    echo "=== CPU ==="
    grep -E 'processor|Features|CPU part|BogoMIPS' /proc/cpuinfo || true
    echo "=== LSBLK ==="
    lsblk -f 2>/dev/null || true
} > "${OUT_DIR}/summary.txt"

# 2. Boot & subsystem logs
dmesg > "${OUT_DIR}/dmesg.txt" 2>&1 || true

# 3. IOMMU check
{
    echo "=== /proc/device-tree/soc*/iommu* ==="
    if ls -d /proc/device-tree/soc*/iommu* >/dev/null 2>&1; then
        for n in /proc/device-tree/soc*/iommu*; do
            echo "--- ${n} ---"
            echo -n "compatible: "; tr '\0' ' ' < "${n}/compatible" 2>/dev/null || echo "n/a"; echo
            echo -n "status: "; tr '\0' ' ' < "${n}/status" 2>/dev/null || echo "default (okay)"; echo
        done
    else
        echo "no iommu node"
    fi
    echo "=== dmesg iommu/smmu ==="
    grep -iE 'iommu|smmu' "${OUT_DIR}/dmesg.txt" || true
} > "${OUT_DIR}/iommu.txt"

# 4. Debugfs hardware dumps
cat /sys/kernel/debug/gpio > "${OUT_DIR}/gpio.txt" 2>&1 || echo "unavailable" > "${OUT_DIR}/gpio.txt"
cat /sys/kernel/debug/regulator/regulator_summary > "${OUT_DIR}/regulator_summary.txt" 2>&1 || echo "unavailable" > "${OUT_DIR}/regulator_summary.txt"
cat /sys/kernel/debug/clk/clk_summary > "${OUT_DIR}/clk_summary.txt" 2>&1 || echo "unavailable" > "${OUT_DIR}/clk_summary.txt"

# 5. Peripherals & modules
lsusb -t > "${OUT_DIR}/lsusb-t.txt" 2>&1 || true
lsusb > "${OUT_DIR}/lsusb.txt" 2>&1 || true
lspci -nnk > "${OUT_DIR}/lspci.txt" 2>&1 || true
ip link > "${OUT_DIR}/ip-link.txt" 2>&1 || true
ip addr > "${OUT_DIR}/ip-addr.txt" 2>&1 || true
lsmod > "${OUT_DIR}/lsmod.txt" 2>&1 || true

# 6. Active Device Tree
if command -v dtc >/dev/null 2>&1 && [[ -d /proc/device-tree ]]; then
    echo "[*] Decompiling active /proc/device-tree -> active.dts..."
    dtc -I fs -O dts -o "${OUT_DIR}/active.dts" /proc/device-tree 2>/dev/null || true
fi
for dtb in /boot/board.dtb /boot/dtb/allwinner/*.dtb /boot/dtb-*/allwinner/*.dtb; do
    [[ -f "${dtb}" ]] || continue
    cp -f "${dtb}" "${OUT_DIR}/$(basename "${dtb}")" 2>/dev/null || true
    break
done

# 7. Optional bootloader backup (first 32 MiB)
if [[ -n "${DUMP_BOOT_DEV}" ]]; then
    if [[ -b "${DUMP_BOOT_DEV}" ]]; then
        echo "[*] Dumping first 32 MiB of ${DUMP_BOOT_DEV} -> boot_32m.bin..."
        dd if="${DUMP_BOOT_DEV}" of="${OUT_DIR}/boot_32m.bin" bs=1M count=32 status=none
        sha256sum "${OUT_DIR}/boot_32m.bin" > "${OUT_DIR}/boot_32m.bin.sha256"
    else
        echo "[!] Warning: ${DUMP_BOOT_DEV} is not a block device; skipping boot dump." >&2
    fi
fi

tar -czf "${ARCHIVE}" -C "${OUT_DIR}" .
chmod 644 "${ARCHIVE}"
sha256sum "${ARCHIVE}" > "${ARCHIVE}.sha256"
echo "[✓] Capture saved: ${ARCHIVE}"
echo "[✓] SHA-256      : $(cat "${ARCHIVE}.sha256")"
