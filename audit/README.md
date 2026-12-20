# Automated Audit Overlay (`audit/`)

- **Project:** IPLS - ISIMA Purple Linux System
- **Authors:** Mateo Reymond (@TheMatako),
  Raphael Verginelli (@RaphaelVerginelli)
- **License:** GPL-3.0-or-later
- **File:** `audit/README.md`

## Purpose

Self-contained audit module injected **only** by `tools/assemble-profile.sh --variant audit`.
It arms an automated two-boot security and footprint audit on the installed
target system without modifying `archiso/` or `payload/`.

## Directory Layout

| File | Role |
| --- | --- |
| `stage.sh` | Copies the audit scripts, unit, and post-install hook into their target paths inside the staged Archiso `airootfs/`. |
| `50-audit.sh` | Post-install hook installing the audit files into `/mnt`, writing `/etc/baseline/audit.conf`, and enabling `baseline-audit.service`. |
| `baseline-audit.service` | `systemd` unit launching `audit-runner.sh` on the installed system. |
| `audit-runner.sh` | Two-boot state machine (`/var/lib/baseline/state`): warm-up reboot on boot 1, idle settle + `audit.sh` + USB export wait on boot 2. |
| `audit.sh` | Collects idle metrics and system/kernel state, runs temporary audit tools (`lynis`, `kernel-hardening-checker`, `arch-audit`, `checksec`), restores the package set, and writes a checksummed `.tar.gz` archive. |
