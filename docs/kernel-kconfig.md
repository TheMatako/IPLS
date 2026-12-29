# Custom Kernel Configuration (`linux-ipls`)

- **Project:** IPLS - ISIMA Purple Linux System
- **Authors:** Mateo Reymond (@TheMatako), Raphael Verginelli (@RaphaelVerginelli)
- **License:** GPL-3.0-or-later
- **File:** `docs/kernel-kconfig.md`
- **Purpose:** Document the layered Kconfig architecture, `LLVM=1` decisions, and KHC compliance gate for `linux-ipls`

---

## 1. Layered Configuration Strategy

Rather than maintaining a forked ~12,500-line `.config` file in Git,
`linux-ipls` layers small, topic-scoped Kconfig fragments on top of an
unmodified upstream Arch Linux `linux-hardened` `7.3.10.hardened1-1` (`x86_64`)
baseline using `LLVM=1 scripts/kconfig/merge_config.sh`. This keeps upstream
kernel upgrades clean and preserves the security rationale for every change.

| File | Role |
| --- | --- |
| `kernel/config.base` | Unmodified Arch `linux-hardened` `7.3.10.hardened1-1` config (12,491 lines). |
| `kernel/fragments/10-attack-surface.config` | Hardware-independent ring-0 surface cuts and datacenter/SAN/RAID driver removal. |
| `kernel/fragments/20-self-protection.config` | Compiler (`LLVM=1`), memory/bounds, DMA/IOMMU, and module-signature hardening. |
| `kernel/fragments/30-lsm.config` | Early Lockdown (confidentiality), active LSM stack, Seccomp/Audit invariants, and unused LSM removal. |
| `kernel/khc-gate.sh` | Automated Policy-as-Code compliance gate (`kernel-hardening-checker`, commit `b2acfd4f`). |
| `kernel/khc-accepted.txt` | Decision register documenting every knowingly accepted `FAIL`. |

> Per-option rationales and ANSSI-BP-028 / CIS / KHC references live directly
> inside `kernel/fragments/*.config` and `kernel/khc-accepted.txt` as the
> single source of truth.

## 2. Architecture Decisions

### ADR-1: Single Portable CI Kernel vs. `make localmodconfig`

- **Decision:** Build one portable kernel image in CI rather than running
  `make localmodconfig` per machine.
- **Rationale:** `localmodconfig` strips drivers to a single host and breaks
  boot across student laptops and Proxmox/VirtualBox VMs. Unreferenced loadable
  modules (`=m`) are never loaded into RAM when matching hardware is absent,
  and module loading is locked down via `CONFIG_MODULE_SIG_FORCE=y` plus
  boot-time `kernel.modules_disabled=1`.
- **Scope:** Aggressively remove hardware-independent ring-0 attack surfaces
  (legacy ABIs, unused socket families, exotic filesystems, debug/tracing,
  risky syscalls, unused built-in LSMs) and datacenter/industrial/SAN/RAID
  trees, while preserving standard endpoint storage, wired/Wi-Fi NICs, GPU KMS,
  and VM guest drivers (`virtio`, `vboxguest`).

### ADR-2: Clang/LLVM (`LLVM=1`) vs. Default GCC

- **Decision:** Configure and compile `linux-ipls` with Clang + LLD (`LLVM=1`,
  verified on Clang/LLD `23.1.7`) instead of Arch's default GCC 16.
- **Security gains:** Unlocks strict Kernel Control Flow Integrity
  (`CONFIG_CFI=y`, default `cfi=kcfi`, non-permissive), trapping local-bounds
  checks (`CONFIG_UBSAN_LOCAL_BOUNDS=y`), and native `CONFIG_RANDSTRUCT_FULL=y`
  while keeping `CONFIG_KSTACK_ERASE=y` active. Also aligns the kernel
  toolchain with Rust-for-Linux (`CONFIG_RUST=y`).
- **Userspace impact:** None. Ring-3 tools (`gcc`, `gdb`, `nmap`, `wireshark`,
  `nftables`, `systemd`) use the standard x86_64 Linux syscall ABI; Clang is
  only required at kernel build time, not on the installed OS. Out-of-tree
  kernel modules must be built with `LLVM=1` against the matching kernel
  headers and signed with the kernel build key.
- **Tradeoff:** Loses the GCC-only `CONFIG_GCC_PLUGIN_LATENT_ENTROPY` plugin
  (documented in `kernel/khc-accepted.txt`).

## 3. Fragment Summary & Cross-Cutting Arbitrations

1. **`10-attack-surface.config`** — Enables `CONFIG_EXPERT=y` (visibility flag
   required to disable `IO_URING`, `RSEQ`, `COREDUMP`, `PROC_PAGE_MONITOR`, and
   `CACHESTAT_SYSCALL`), removes 32-bit/compat ABIs, legacy network protocols,
   `AF_ALG`, tracing/debug (`FTRACE`, `DEBUG_FS`, `KPROBES`), `AIO`, exotic
   filesystems, host virtualization, multimedia/DMA buses, and 19 datacenter
   NIC / FC / enterprise RAID vendor trees; enables `CONFIG_TRIM_UNUSED_KSYMS`.
2. **`20-self-protection.config`** — Enforces strict kCFI,
   `ZERO_CALL_USED_REGS`, `RANDSTRUCT_FULL`, `KSTACK_ERASE`,
   `KMALLOC_PARTITION_*`, trapping `UBSAN_BOUNDS` (with `UBSAN_BOOL`/`ENUM`
   disabled to avoid false traps), `PAGE_TABLE_CHECK_ENFORCED`, Intel VT-d
   IOMMU + `EFI_DISABLE_PCI_DMA`, mandatory SHA-512 module signing,
   `PANIC_ON_OOPS`, and `PROC_MEM_FORCE_PTRACE`.
3. **`30-lsm.config`** — Hard-locks early Kernel Lockdown in `confidentiality`
   mode, sets the default stack to `landlock,lockdown,yama,apparmor`
   (`capability` is implicit; `bpf` LSM drops with `FTRACE` while
   `CONFIG_BPF_SYSCALL` stays intact for `systemd`), locks `SECCOMP`, `AUDIT`,
   and `DEFAULT_MMAP_MIN_ADDR=65536`, and strips 6 unused built-in LSMs
   (`SELinux`, `SMACK`, `TOMOYO`, `LoadPin`, `SafeSetID`, `IPE`).

### Key Arbitrations Impacting System Design

- **Retained filesystems (5):** `ext4` (root), `vfat` (UEFI ESP / USB),
  `exfat` (Ventoy / student USB), `overlayfs` (RAM ephemeral shell /
  containers), and `fuse` + `loop` (read-only ring-3 forensics mounting via
  `ntfs-3g`/`ewfmount` instead of ring-0 `NTFS3`). `squashfs` and `iso9660` are
  cut because the live installer ISO keeps the stock Arch `linux` kernel.
- **`AF_ALG` disabled (`CONFIG_CRYPTO_USER_API*`):** Does not affect in-kernel
  LUKS/WireGuard or userland OpenSSL, but removes `iwd`'s crypto socket
  dependency. The installed IPLS system must therefore use **`wpa_supplicant`**
  instead of `iwd` (the live ISO remains unaffected on stock `linux`).
- **Debugging & lab compatibility:** `CONFIG_PROC_MEM_FORCE_PTRACE=y` (paired
  with Yama `ptrace_scope`) is chosen over `PROC_MEM_NO_FORCE` to keep `gdb`
  software breakpoints working for ISIMA C/C++ labs. GPU KMS drivers (`i915`,
  `xe`, `amdgpu`, `nouveau`) are kept for laptop backlight, HDMI/DisplayPort,
  and power management (which unconditionally selects `CONFIG_KCMP`).
- **Open review items:** `CONFIG_USER_NS=y` (blocked for unprivileged users by
  default via `kernel.unprivileged_userns_clone=0`) awaits final tutor review
  between `systemd` `PrivateUsers=` support and full removal. `CONFIG_KALLSYMS`
  stays enabled during hardware validation (`PANIC_ON_OOPS=y`) and Rust LKM
  development, mitigated by `kptr_restrict=2`, `DMESG_RESTRICT`, and Lockdown
  confidentiality, and will be re-evaluated before final release.

## 4. Policy-as-Code Compliance Gate (`khc-gate.sh`)

`kernel/khc-gate.sh` downloads a pinned commit of `kernel-hardening-checker`
(`b2acfd4f`, 260 rules) and compares every `FAIL` against
`kernel/khc-accepted.txt`:

- **Unaccepted `FAIL`:** exits `1` (fails the build on regressions).
- **Stale entry:** prints a warning when an accepted option no longer fails.
- **All `FAIL`s documented:** exits `0` (`gate passed`).

> **Version note:** Arch's packaged `kernel-hardening-checker` (`0.6.17.1`)
> checks 250 rules and misses newer `AF_ALG` and `BPF_JIT_ALWAYS_ON` checks.
> Always treat `kernel/khc-gate.sh` (`b2acfd4f`) as the authoritative score.

The **16 accepted `FAIL`s** in `kernel/khc-accepted.txt` fall into three
categories:

- **Upstream KHC false negatives (4):** `CFI_CLANG`, `CFI_PERMISSIVE`,
  `RANDOM_KMALLOC_CACHES` (renamed in Linux 7.3 while protections are active),
  and `LSM_MMAP_MIN_ADDR` (SELinux-only; enforced via `DEFAULT_MMAP_MIN_ADDR`).
- **Toolchain & self-protection tradeoffs (4):** `GCC_PLUGIN_LATENT_ENTROPY`,
  `STATIC_USERMODEHELPER`, `WERROR`, and `PROC_MEM_NO_FORCE`.
- **Portability & functional requirements (8):** `MODULES`, `FB`, `VT`,
  `KCMP`, `INET_DIAG`, `BPF_SYSCALL`, `KALLSYMS`, and `USER_NS`.

## 5. Measured Kconfig Impact

Static Kconfig comparison between unmodified `kernel/config.base` (Arch
`linux-hardened` `7.3.10`, GCC 16) and the merged `linux-ipls` `.config`
(`LLVM=1`, Clang `23.1.7`):

| Metric | `config.base` | Merged `linux-ipls` | Delta |
| --- | :---: | :---: | :---: |
| Built-in options (`=y`) | 3,108 | 2,481 | -627 (-20.2%) |
| Loadable modules (`=m`) | 6,269 | 3,748 | -2,521 (-40.2%) |
| Total active options (`=y` + `=m`) | 9,377 | 6,229 | -3,148 (-33.6%) |
| Options removed in cascade (`diffconfig -`) | — | 3,281 | — |
| Blocked fragment directives | — | 0 | — |
| `kernel-hardening-checker` score | 176 OK / 74 FAIL *(local 0.6.17.1)* | **244 OK / 16 FAIL** *(`khc-gate.sh` `b2acfd4f`)* | **Gate passed (`exit 0`)** |

## 6. Local Sandbox & Reproducibility

Prepare the upstream source tree inside `kernel/src/` (gitignored) without
compiling the kernel:

```bash
sudo pacman -S --needed base-devel clang llvm lld
# Inside kernel/src/upstream-hardened/ (Arch linux-hardened 7.3.10)
makepkg --nobuild --nodeps --skippgpcheck
```

Merge all fragments under `LLVM=1`, inspect the diff, and run the compliance
gate:

```bash
cd ~/IPLS/kernel/src/upstream-hardened/src/linux-7.3.10
LLVM=1 ./scripts/kconfig/merge_config.sh \
  ~/IPLS/kernel/config.base ~/IPLS/kernel/fragments/*.config
./scripts/diffconfig ~/IPLS/kernel/config.base .config | head -n 40

cd ~/IPLS
./kernel/khc-gate.sh \
  --config kernel/src/upstream-hardened/src/linux-7.3.10/.config
```

### Fragment Authoring Rule

`scripts/kconfig/merge_config.sh` parses disabled symbols with the strict regex
`^# (CONFIG_[a-zA-Z0-9_]*) is not set$`. **Never place inline comments** on
directive lines; write all human documentation on dedicated `##` lines above
each directive (supported by the shared `.vscode/settings.json` highlighting).
