# Custom Kernel (`kernel/`)

- **Project:** IPLS - ISIMA Purple Linux System
- **Authors:** Mateo Reymond (@TheMatako),
  Raphael Verginelli (@RaphaelVerginelli)
- **License:** GPL-3.0-or-later
- **File:** `kernel/README.md`

## Purpose

Contains the packaging script and security verification gate for the custom
`linux-ipls` kernel.

## Directory Layout

| File | Role |
| --- | --- |
| `build.sh` | Runs `makepkg` and builds the local `pacman` repository under `out/repo/` consumed by `tools/assemble-profile.sh`. |
| `khc-gate.sh` | Runs `kernel-hardening-checker` (pinned commit) on a kernel `.config` and fails if any `FAIL` is missing from `khc-accepted.txt`. |
| `khc-accepted.txt` | Decision register listing knowingly accepted `kernel-hardening-checker` `FAIL`s and their justification. |
