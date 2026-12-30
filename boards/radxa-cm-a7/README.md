# Radxa CM-A7 (Planned — Untested)

Reference EDK2/UEFI device tree, DSC, board config (`dram_para2` for 8 GiB CXMT LPDDR5), and CM5 IO overlays imported from [`BigfootACA/edk2-sunxi`](https://github.com/BigfootACA/edk2-sunxi) (MIT/BSD-2-Clause-Patent / GPL-2.0-or-later).

- **Status:** Planned / untested — no physical hardware available yet.
- **Next step when hardware is available:** Run `scripts/a733-board-capture.sh` on the vendor image to capture live GPIO, regulator, clock, and IOMMU dumps before enabling CI builds.
