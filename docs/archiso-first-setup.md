# IPLS, First version of the ISO

*Final state of the `ci/infra-archiso` branch (head `1c58cf0`), documented on 26 November 2026.*
## Summary

- The tool is a **declarative `archiso` profile** plus a **tag-driven GitHub Actions pipeline**. A tag produces a bootable ISO, its SHA-256 checksum, its package list and a signed build-provenance attestation, all published as a GitHub Release.
- Implementing **CI/CD** to set up the version control system using a Make rule to automate the process
- The ISO is a **minimal Arch Linux live system** whose only job today is to boot (BIOS and UEFI), get online (Ethernet, Wi-Fi) and run `archinstall`. It contains no offensive or defensive tooling yet.
- Every package carries a one-line justification in `packages.x86_64`, which is the seed of the future `pls` directory.
- The profile is the Arch `releng` profile. Several `releng` defaults remained (empty root password, SSH root login, four hypervisor guest stacks) are kept for now and conflict with the hardening goals.
- **Verified:** the pipeline builds an ISO (`v3.0.0` run succeeded).

## 2. Profile Definition

| Decision | Why | Alternative discarded |
| --- | --- | --- |
| ISO named `ipls`, application "ISIMA Purple Linux System", publisher set to the repository | The image identifies itself; the name drives the artifact file name | Keeping the upstream Arch branding |
| Boot modes: BIOS via syslinux and UEFI via systemd-boot | One medium boots on old and new machines and on VMs of both kinds | UEFI only (breaks legacy VMs); GRUB modes (heavier, files kept but unused) |
| SquashFS with `xz`| Smallest image for a given content, which matters for our limited size goal | `zstd` or `gzip`: faster to build and boot, larger ISO |
| Image type `iso` only, architecture `x86_64` only | Matches the target hardware and the single CI artifact | Bootstrap tarball or netboot images, 32-bit |
| Strict permissions on `/etc/shadow`, `/etc/gshadow` and `/root` | Credential files unreadable by non-root; root home private | Default permissions |


## 3. Package Set

Twenty-one packages are listed explicitly in five groups. Each is commented in `packages.x86_64`.

### 3.1 Baseline

| Package | Why it is here |
| --- | --- |
| `base` | Minimal Arch userland: systemd, pacman, shell, core utilities |
| `linux` | Kernel and modules. Stock kernel for now; `linux-hardened` is the planned replacement (**C3**) |
| `mkinitcpio` | Builds the initramfs |
| `mkinitcpio-archiso` | Provides the hook that mounts the SquashFS image and the RAM overlay at boot. Without it the live system cannot start |
| `openssh` | Remote administration of lab VMs (VS Code Remote-SSH workflow) |
| `pv` | Progress display in pipelines; inherited from `releng` *(inferred)* |
| `syslinux` | Provides the BIOS boot files that `mkarchiso` copies onto the ISO |

### 3.2 Hypervisor guest support

| Package | Why it is here |
| --- | --- |
| `qemu-guest-agent` | Host-to-guest control under QEMU/KVM, which is the Proxmox lab environment. Needs no enabling link: it starts through a udev rule *(inferred)* |
| `open-vm-tools` | Integration under VMware, common on student laptops |
| `virtualbox-guest-utils-nox` | Integration under VirtualBox without graphical dependencies |
| `hyperv` | Integration under Hyper-V (Windows hosts) |

These four are kept so the ISO works in whichever VM a student uses. They add size and services; see section 9.

### 3.3 Installer

| Package | Why it is here |
| --- | --- |
| `archinstall` | Guided installer: makes IPLS installable on disk without manual partitioning |
| `arch-install-scripts` | `pacstrap`, `genfstab` and `arch-chroot`, needed by `archinstall` and by manual installs |
| `archlinux-keyring` | Public keys used to verify package signatures during installation |

### 3.4 Filesystems and disk encryption

| Package | Why it is here |
| --- | --- |
| `dosfstools` | Formats the FAT32 EFI system partition on UEFI machines |
| `e2fsprogs` | ext4 creation, check and resize |
| `btrfs-progs` | Btrfs support; Btrfs is the `archinstall` default layout |
| `cryptsetup` | LUKS full-disk encryption of the installed system |

### 3.5 Wi-Fi and firmware

| Package | Why it is here |
| --- | --- |
| `iwd` | Lightweight Wi-Fi daemon that relies on kernel cryptography; smaller than NetworkManager |
| `linux-firmware` | Binary firmware required by most physical network cards |
| `wireless-regdb` | Regulatory database; without it 5 GHz channels stay restricted |

### 3.6 Deliberately absent

| Not included | Reason |
| --- | --- |
| `cloud-init` | Targets cloud instances; useless and risky on a student live medium |

| Red and Blue Team tools, Rust utilities | Planned in later branches; the baseline must boot and install first |

### 3.7 Initramfs hooks, in order:

| Hook | Why |
| --- | --- |
| `base`, `udev` | Minimal early userspace and device detection |
| `microcode` | Early CPU microcode loading (currently without effect, see section 9) |
| `modconf` | Applies module configuration |
| `archiso` | Finds the ISO, mounts the SquashFS image and builds the RAM overlay (**C4**) |
| `block`, `filesystems` | Storage drivers and filesystem support needed to read the medium |
| `keyboard` | Keyboard available early, for the French layout and any recovery prompt |

## 4. Root Filesystem Overlay (`airootfs`)

Files under `archiso/airootfs/` are copied into the live root filesystem. Enabling a service is done by committing a symbolic link, exactly as `systemctl enable` would create it, which keeps the image declarative.

### 4.1 Symbolic links

| Link | Role | Why |
| --- | --- | --- |
| `multi-user.target.wants/systemd-networkd.service` | Network configuration daemon | Brings Ethernet and Wi-Fi interfaces up from the `.network` files |
| `multi-user.target.wants/systemd-resolved.service` | DNS resolver | Local DNS stub, with mDNS |
| `sockets.target.wants/systemd-networkd.socket` | Socket activation | Standard companion link created when enabling `systemd-networkd` |
| `network-online.target.wants/systemd-networkd-wait-online.service` | Online detection | Lets other units wait for connectivity |
| `resolv.conf` → resolved stub | System resolver file | Sends every program through `systemd-resolved` |
| `multi-user.target.wants/iwd.service` | Wi-Fi daemon | Needed to join Wi-Fi networks from the live system |
| `multi-user.target.wants/sshd.service` | SSH server | Remote access to the live system in the lab |
| `multi-user.target.wants/pacman-init.service` | Keyring initialization | Points to the custom unit in `/etc`; the installer cannot verify signatures without it |
| `sysinit.target.wants/systemd-timesyncd.service` | NTP client | A correct clock is required for TLS and package signature validity |
| `sysinit.target.wants/systemd-time-wait-sync.service` | Clock synchronization barrier | Lets units wait until the clock is actually set |
| `dbus-org.freedesktop.timesync1.service` | D-Bus alias | Lets `timedatectl` talk to `systemd-timesyncd`; standard enable by-product |
| `multi-user.target.wants/vmtoolsd.service` and `vmware-vmblock-fuse.service` | VMware tools | Guest integration and shared clipboard or drag-and-drop |
| `multi-user.target.wants/vboxservice.service` | VirtualBox guest services | Guest integration |
| `multi-user.target.wants/hv_fcopy_daemon.service`, `hv_kvp_daemon.service`, `hv_vss_daemon.service` | Hyper-V daemons | File copy, key-value exchange and snapshot support with the host |
| `localtime` → UTC | Timezone | No timezone assumption on a travelling medium |
| `system-generators/systemd-gpt-auto-generator` → `/dev/null` | Masks the generator | Stops systemd from automatically activating partitions found on the machine's own disks (swap, EFI, home). Consistent with the "never auto-mount suspect drives" forensic rule retained from CAINE in `state-of-the-art.md` |


## 5. Package Manager Setup

| Decision | Why | Alternative discarded |
| --- | --- | --- |
| Official `core` and `extra` repositories only | Minimal and fully signed source of packages; 64-bit only | `multilib`; third-party repositories such as BlackArch |
| Signature checking required, database signatures optional | Arch default: packages must be signed, repository databases need not be | Disabling verification |
| Five parallel downloads | Faster installs over lab links | Default sequential downloads |
| One static GeoIP mirror (`geo.mirror.pkgbuild.com`) | Official, automatically routes to a nearby server, no service to run at boot | `reflector` at boot: network dependency and an extra service|
| Custom `pacman-init.service` and a `tmpfs` mount on the keyring directory | The keyring is generated at every boot in RAM and never written to the medium, keeping the live system stateless. The unit lives in `/etc` because no installed package provides it | Pre-built keyring stored in the image (stale keys, persistent secrets) |


## 6. CI/CD

* **Architecture consisting of 3 sequential jobs:**
    1. **`verify`:** Checks that the tagged commit is indeed an ancestor of `main` (`git merge-base --is-ancestor`), installs `shellcheck` and `markdownlint-cli`, and runs `make check`.
    2. **`build`:** Starts an official `archlinux:base-devel` container in `--privileged` mode (required by `mkarchiso` for loop mounts and `chroot`), installs `archiso`, `git`, and `grub`, generates the ISO, verifies that its size is `< 2 GiB`, calculates the `sha256sum` hash, and exports the package manifest (`pkglist.x86_64.txt`).
    3. **`release`:** Verifies SHA-256 integrity between jobs, generates an **OIDC cryptographic provenance attestation** (`actions/attest-build-provenance`), and publishes the release via `gh release create`.
    4. **`make v%` (e.g., `make v1.0.0`):** Automates the creation and publication of a version tag after verifying that the Git working tree is completely clean (`git diff --quiet && git diff --cached --quiet`).


## 7 Configuring the Live Environment in `archiso/airootfs/`

* **Files created and modified:**
  1. **`archiso/airootfs/etc/mkinitcpio.conf.d/archiso.conf` (modified):**
     ```bash
     HOOKS=(base udev microcode modconf archiso block filesystems keyboard)
     ```
     *Loads the CPU microcode (`microcode`) before mounting the filesystems and ensures support for USB keyboards (`keyboard`) in the initramfs emergency shell.*
  2. **`archiso/airootfs/etc/systemd/system/etc-pacman.d-gnupg.mount` (created):**
     Mounts `/etc/pacman.d/gnupg` in memory (`tmpfs`, `mode=0755`). Resolves the `keyring is not writeable` error on the read-only SquashFS system and ensures that no static GPG private keys are hardcoded into the ISO.
  3. **`archiso/airootfs/etc/systemd/system/pacman-init.service` (created):**
     A `oneshot` service that runs `pacman-key --init` followed by `pacman-key --populate archlinux` as soon as the `tmpfs` is mounted.
  4. **`archiso/airootfs/etc/systemd/network/20-wlan.network` (created):**
     Configures `systemd-networkd` to automatically obtain an IPv4/IPv6 address via DHCP on the `wl*` interfaces, with a metric (`RouteMetric=600`) that gives priority to the Ethernet cable (`20-ethernet.network`).
  5. **`archiso/airootfs/etc/pacman.d/mirrorlist` (created):**
     Defines a single official Geo-DNS mirror encrypted with HTTPS:
     `Server = https://geo.mirror.pkgbuild.com/$repo/os/$arch`
  6. **`archiso/airootfs/etc/vconsole.conf` (created):**
        Sets the Live console to the French keyboard layout (`KEYMAP=fr`).



## 8 Connect to the Network and Install After Booting from the ISO (mandatory)

* **Option A — Ethernet Cable or USB Tethering:**
  No commands required: `systemd-networkd` automatically assigns an IP address via DHCP.
* **Option B — Wi-Fi or Phone Tethering (`iwctl`):**
  ```bash
  iwctl
  device list
  station wlan0 scan
  station wlan0 get-networks
  station wlan0 connect “WIFI_SHARING_NAME”
  # Enter the password at the “Passphrase:” prompt, then exit:
  exit
  ```
* **Check Internet access and start the installation:**
  ```bash
  ping -c 3 archlinux.org
  archinstall
  ```
  *

## 9 What Still Needs to Be Corrected

Basically, hardened configuration and clean some extra packages that are still present.

| Limitation | Impact | Next step |
| --- | --- | --- |
| Dangling `NetworkManager` link and orphan `reflector.conf` | Confusing, no functional effect | Delete both |
| Empty root password, SSH root login with passwords, SSH enabled at boot, mDNS on, no firewall, stock kernel | Contradicts the hardening pillars | Harden in the dedicated branches; at least disable SSH at boot |
| Four hypervisor stacks | Extra size and services | Keep `qemu-guest-agent` and move the others to optional profiles |
| `microcode` hook with no microcode package | No effect | Add the two microcode packages and load them in the boot entries, or drop the hook |
| Boot menus still read "Arch Linux" | Inconsistent branding | Rename entries to IPLS |