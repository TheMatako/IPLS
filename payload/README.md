# Target System Payload (`payload/`)

- **Project:** IPLS - ISIMA Purple Linux System
- **Authors:** Mateo Reymond (@TheMatako),
  Raphael Verginelli (@RaphaelVerginelli)
- **License:** GPL-3.0-or-later
- **File:** `payload/README.md`

## Purpose

`payload/` is the declarative mirror of `/` for the **installed** IPLS system
(not the live Archiso USB environment, which lives in `archiso/airootfs/`).

## Build and Install Pipeline

1. **ISO build time:** `tools/assemble-profile.sh` validates `MODES`, packs
   this directory into `payload.tar` with `root:root` ownership and the
   declared POSIX permissions, and embeds it in the live ISO.
2. **Install time:** After `pacstrap` installs base packages onto the target
   disk, `install.sh` extracts `payload.tar` over `/mnt` (overriding package
   defaults) and applies `units.enable` and `units.mask` inside `arch-chroot`.

## Directory Layout

| File or Path | Role |
| --- | --- |
| `MODES` | Non-default POSIX permissions (Git only tracks `0644`/`0755`) |
| `units.enable` | `systemd` units enabled via `systemctl enable` at install |
| `units.mask` | `systemd` units masked to `/dev/null` via `systemctl mask` |
