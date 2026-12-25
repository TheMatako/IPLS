# CI/CD Workflows (`.github/workflows/`)

- **Project:** IPLS - ISIMA Purple Linux System
- **Authors:** Mateo Reymond (@TheMatako),
  Raphael Verginelli (@RaphaelVerginelli)
- **License:** GPL-3.0-or-later
- **File:** `.github/workflows/README.md`

## Purpose

Documents the GitHub Actions entry points and reusable pipelines (`_*`) that
lint the repository, build standalone `linux-ipls` kernel pre-releases, and
assemble release or audit ISOs.

## Workflow Call Graph

```text
push (any branch) / PR (main)  ──► lint.yml
                                     └─ pre-flight: checkout ─► linters ─► make check

push / PR (main) / manual      ──► pages.yml
                                     ├─ build: mdBook ─► make wiki
                                     └─ deploy (main only): GitHub Pages

tag kernel-* / manual          ──► kernel.yml
                                     ├─ calls _build-kernel.yml (plan ─► build)
                                     └─ publish: verify SHA256 ─► attest ─► Pre-release

tag vX.Y.Z / -rc.N / manual    ──► iso.yml
(excludes vX.0.0)                    └─ calls _build-iso.yml (kernel_source=latest)
                                          └─ verify ─► build (reuse kernel-*) ─► release

tag vX.0.0 / manual            ──► release.yml
                                     ├─ calls _build-kernel.yml (plan ─► build)
                                     └─ calls _build-iso.yml (kernel_source=artifact)
                                          └─ verify ─► build (fresh kernel) ─► release

tag vX.Y.Z-audit / manual      ──► audit-iso.yml
                                     ├─ classify (vX.0.0-audit => build, else => latest)
                                     ├─ optional: calls _build-kernel.yml
                                     └─ calls _build-iso.yml (variant=audit)
                                          └─ verify ─► build ─► Pre-release
```

## Entry-Point Workflows

| Workflow | Trigger | Included Pipelines & Job Chain | Role |
| --- | --- | --- | --- |
| `lint.yml` | `push` on any branch (`**`), `pull_request` to `main` | Standalone: `pre-flight` (`shellcheck`, `markdownlint-cli`, `make check`) | Fast quality gate validating every pushed branch and blocking non-compliant PRs before merge. |
| `pages.yml` | `push` and `pull_request` to `main`, `workflow_dispatch` | Standalone: `build` (pinned mdBook, `make wiki`) → `deploy` (`main` only) | Checks that the tool wiki builds on every PR and publishes it to GitHub Pages after merge. |
| `kernel.yml` | Tags `kernel-*`, `workflow_dispatch` | Calls `_build-kernel.yml` → `publish` (SHA256 check, SLSA provenance attestation, Pre-release) | Compiles `linux-ipls` and publishes the standalone package and local pacman repository tarball. |
| `iso.yml` | Tags `vX.Y.Z`, `vX.Y.Z-rc.N` (excluding `vX.0.0`), `workflow_dispatch` | Calls `_build-iso.yml` (`variant=release`, `kernel_source=latest`) | Builds non-major clean ISOs without recompiling the kernel; reuses the latest `kernel-*` pre-release (or archive `linux` / `linux-hardened`). |
| `release.yml` | Tags `vX.0.0`, `workflow_dispatch` | Calls `_build-kernel.yml` → `_build-iso.yml` (`variant=release`, `kernel_source=artifact`) | Rebuilds the kernel from the tagged commit, then builds and publishes a stable major ISO release. |
| `audit-iso.yml` | Tags `vX.Y.Z-audit`, `workflow_dispatch` | `classify` → optional `_build-kernel.yml` (on `vX.0.0-audit` or manual `build`) → `_build-iso.yml` (`variant=audit`) | Builds an audit-variant ISO and publishes it as a pre-release, isolated from clean distribution workflows. |

## Reusable Workflows (`workflow_call`)

| Workflow | Called By | Internal Job Chain | Role |
| --- | --- | --- | --- |
| `_build-kernel.yml` | `kernel.yml`, `release.yml`, `audit-iso.yml` | `plan` (check `main` ancestor, resolve `KERNEL_PKG` & `kernel/PKGBUILD`) → `build` (Arch container: `kernel/build.sh`, pack `ipls-kernel-repo.tar.zst` + `KERNEL-INFO.txt` + `SHA256SUMS`, upload artifact) | Decoupled custom kernel builder; skips compilation when using archive `linux` or `linux-hardened`. |
| `_build-iso.yml` | `iso.yml`, `release.yml`, `audit-iso.yml` | `verify` (`main` ancestor, `make check`, ALA snapshot check) → `build` (privileged Arch container: resolve kernel, `tools/assemble-profile.sh`, `mkarchiso`, `< 2 GiB` gate, `.sha256` + `.pkglist.txt`, upload artifact) → `release` (on tag: verify checksum, SLSA attestation, `gh release create`) | Shared ISO verification, assembly, build, and GitHub Release publication engine. |
