# Security Policy

## Reporting a Vulnerability

If you discover a security issue in the build scripts, bootloader integrations, device trees, kernel patches, or tooling maintained in **Allwinner-A733-kernel**, please report it privately before opening a public issue:

- **Email:** `support@raccoon.ing`
- **Include:** Affected branch/tag/commit, board model, reproduction steps, and impact (if known).

You should receive an acknowledgment within a few days. Because this project is maintained by an independent individual developer on a best-effort basis, please allow reasonable time for triage and coordination.

## Supported Scope

- Active community branches: `main` (Linux `6.18.y LTS`) and `linux-7.4-wip` (Linux `7.4.y`).
- Upstream Linux kernel, U-Boot, and third-party package vulnerabilities should also be reported to their respective upstream projects.
- For safety-critical or regulated deployments, see the **Intended Use, Safety-Critical Applications & Commercial Engineering** section in [README.md](README.md).
