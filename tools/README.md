# Build & Verification Tools (`tools/`)

- **Project:** IPLS - ISIMA Purple Linux System
- **Authors:** Mateo Reymond (@TheMatako),
  Raphael Verginelli (@RaphaelVerginelli)
- **License:** GPL-3.0-or-later
- **File:** `tools/README.md`

## Purpose

`tools/` holds repository-level orchestration and quality-gate scripts executed
locally or in CI before running `mkarchiso`. Nothing in this directory is
shipped inside the generated ISO.

## Directory Layout

| Script | Role |
| --- | --- |
| `assemble-profile.sh` | Copies `archiso/` to a staging directory, builds `payload.tar` with `payload/MODES`, injects the optional local kernel repository, applies the audit overlay when requested, and patches `profiledef.sh` for `mkarchiso`. |
| `check-audit-isolation.sh` | CI gate (run via `make check`) verifying that no audit-specific internals leak into files outside the audit boundary. |

## Usage

```bash
# Assemble a clean release profile (stock kernel)
./tools/assemble-profile.sh --variant release --out /tmp/ipls-profile --allow-no-kernel

# Assemble an audit profile (stock kernel)
./tools/assemble-profile.sh --variant audit --out /tmp/ipls-profile-audit --allow-no-kernel

# Verify audit isolation across the repository
./tools/check-audit-isolation.sh
```
