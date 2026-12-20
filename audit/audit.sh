#!/usr/bin/env bash
# ==============================================================================
# Project : IPLS - ISIMA Purple Linux System
# Authors : Mateo Reymond (@TheMatako), Raphael Verginelli (@RaphaelVerginelli)
# License : GPL-3.0-or-later
# File    : audit/audit.sh
# Purpose : Collect a reproducible size and security baseline of the running OS
# ==============================================================================
#
# Write raw outputs plus key metrics (summary.env) into
# /var/log/baseline-audit/<label>-<UTC timestamp>/ and a checksummed .tar.gz.
# Idle/boot/size/package measurements are taken BEFORE any audit tool is
# installed; tools are removed at the end and the package set is verified.
#
# Exit codes: 0 ok | 1 (--copy-to-usb) copy failed | 2 usage | 3 not root | 4 locked
set -Eeuo pipefail
shopt -s inherit_errexit nullglob
IFS=$'\n\t'
umask 077
export LC_ALL=C
PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin
readonly PATH

readonly E_USAGE=2 E_PRIV=3 E_LOCK=4

readonly ROOT_OUT=/var/log/baseline-audit
readonly KHC_DIR=/opt/baseline-khc
# Pure Python (stdlib only), pinned commit matching kernel/khc-gate.sh.
readonly KHC_COMMIT=b2acfd4f8fba4e91996224b29c992cf83be30904
readonly KHC_URL="https://codeload.github.com/a13xp0p0v/kernel-hardening-checker/tar.gz/${KHC_COMMIT}"
readonly -a TOOLS=(lynis python arch-audit checksec)
# Result sticks: dedicated stick, or the Ventoy stick (files go to ipls-results/).
readonly -a USB_LABELS=(IPLS_RESULTS BLRESULTS Ventoy)

LABEL=baseline
COPY_ONLY=0
WITH_TOOLS=1
ALLOW_UNPINNED=0
OUT=""
MARKER=""

# --- helpers ------------------------------------------------------------------

log() {
  local IFS=' '
  printf '%s [audit] %s\n' "$(date -u +%FT%TZ)" "$*" >&2
}

die() {
  local IFS=' ' code="$1"
  shift
  log "ERROR: $*"
  exit "${code}"
}

cleanup() {
  local rc=$?
  trap - EXIT
  if [[ -n "${MARKER}" && -f "${MARKER}" ]]; then
    rm -f -- "${MARKER}"
  fi
  exit "${rc}"
}
trap 'log "ERR line ${LINENO}: ${BASH_COMMAND}"' ERR
trap cleanup EXIT INT TERM

usage() {
  cat >&2 <<'EOF'
Usage: audit.sh [--label NAME] [--no-tools] [--allow-unpinned]
       audit.sh --copy-to-usb

Options:
  --label NAME       Run label (default: baseline), [A-Za-z0-9._-]{1,40}
  --no-tools         Skip the tools phase (Lynis, kernel-hardening-checker, ...)
  --allow-unpinned   Run the tools phase even if mirrorlist is not an ALA snapshot
  --copy-to-usb      Only copy the latest result tarball to a labelled USB stick

Exit codes: 0 ok | 1 (--copy-to-usb) copy failed | 2 usage | 3 not root | 4 locked
EOF
}

# Run a command, store stdout in ${OUT}/$1 and stderr in $1.err (if any).
# Never fails: exit code is recorded in steps.tsv.
capture() {
  local IFS=' '
  local out="$1" rc=0
  shift
  mkdir -p -- "${OUT}/${out%/*}"
  "$@" >"${OUT}/${out}" 2>"${OUT}/${out}.err" </dev/null || rc=$?
  if [[ ! -s "${OUT}/${out}.err" ]]; then
    rm -f -- "${OUT}/${out}.err"
  fi
  printf '%s\t%s\t%s\n' "${rc}" "${out}" "$*" >>"${OUT}/steps.tsv"
  return 0
}

metric() {
  local IFS=' '
  printf '%s=%s\n' "$1" "$2" >>"${OUT}/summary.env"
}

metric_cmd() {
  local key="$1" v
  shift
  v="$("$@" 2>/dev/null </dev/null)" || v="NA"
  v="${v//$'\n'/ }"
  metric "${key}" "${v:-NA}"
}

nlines() {
  if [[ -f "$1" ]]; then
    awk 'END {print NR}' "$1"
  else
    return 1
  fi
}

# Print contents of files/directories with "==> path <==" headers (skip opasswd).
dump_paths() {
  local p
  for p in "$@"; do
    [[ -e "${p}" ]] || continue
    if [[ -d "${p}" ]]; then
      find -L "${p}" -type f ! -name opasswd -print0 | sort -z | xargs -0 -r tail -v -n +1 --
    else
      tail -v -n +1 -- "${p}"
    fi
  done
}

find_sorted() {
  find "$@" | sort
}

pkg_list() {
  pacman -Qq | sort
}

# --- metric helpers (each prints one value) -----------------------------------

m_rootfs_used() { df -B1 --output=used / | awk 'NR == 2 {print $1}'; }
m_du_blocks() { du -x -s -B1 / | awk '{print $1}'; }
m_du_apparent() { du -x -s -b / | awk '{print $1}'; }
m_cache_bytes() { du -s -B1 /var/cache/pacman/pkg | awk '{print $1}'; }
m_boot_time() { systemd-analyze time | sed -n '1p'; }
m_procs() { ps -e --no-headers | awk 'END {print NR}'; }
m_mem_used() { awk '/^MemTotal/ {t = $2} /^MemAvailable/ {a = $2} END {print (t - a) * 1024}' /proc/meminfo; }
m_listening() { ss -H -tuln | awk 'END {print NR}'; }
m_kernel_vmlinuz() { stat -c %s "/usr/lib/modules/$(uname -r)/vmlinuz"; }
m_initramfs_default() { find /boot -maxdepth 1 -name 'initramfs-*.img' ! -name '*fallback*' -printf '%s\n' | sed -n '1p'; }
m_initramfs_fallback() { find /boot -maxdepth 1 -name 'initramfs-*-fallback.img' -printf '%s\n' | sed -n '1p'; }
m_modules_dir() { du -s -B1 "/usr/lib/modules/$(uname -r)" | awk '{print $1}'; }
m_firmware_dir() { du -s -B1 /usr/lib/firmware | awk '{print $1}'; }
m_modules_avail() { find "/usr/lib/modules/$(uname -r)" -type f -name '*.ko*' | awk 'END {print NR}'; }
m_modules_loaded() { awk 'END {print NR}' /proc/modules; }
m_modules_builtin() { awk 'END {print NR}' "/usr/lib/modules/$(uname -r)/modules.builtin"; }
m_cfg_y() { zcat /proc/config.gz | awk '/=y$/ {n++} END {print n + 0}'; }
m_cfg_m() { zcat /proc/config.gz | awk '/=m$/ {n++} END {print n + 0}'; }
m_pkgs_total() { pacman -Qq | awk 'END {print NR}'; }
m_pkgs_explicit() { pacman -Qqe | awk 'END {print NR}'; }
m_pkgs_deps() { pacman -Qqd | awk 'END {print NR}'; }
m_services_enabled() { systemctl list-unit-files --state=enabled --no-legend --no-pager | awk 'END {print NR}'; }
m_units_failed() { systemctl --failed --no-legend --no-pager | awk 'END {print NR}'; }
m_cpu_vuln_open() { grep -h . /sys/devices/system/cpu/vulnerabilities/* | awk 'tolower($0) ~ /^vulnerable/ {n++} END {print n + 0}'; }

pkg_sizes() {
  awk '$0 == "%NAME%" {getline n} $0 == "%SIZE%" {getline s; printf "%s\t%s\n", s, n}' \
    /var/lib/pacman/local/*/desc | sort -rn
}

kernel_files() {
  local kv
  kv="$(uname -r)"
  stat -c '%s %n' /boot/vmlinuz-* /boot/initramfs-*.img /boot/*-ucode.img "/usr/lib/modules/${kv}/vmlinuz"
  du -s -B1 "/usr/lib/modules/${kv}"
}

# --- phases -------------------------------------------------------------------

phase_meta() {
  log "phase: meta"
  capture meta/os-release.txt cat /etc/os-release
  capture meta/uname.txt uname -a
  capture meta/proc-version.txt cat /proc/version
  capture meta/date.txt date -u +%FT%TZ
  capture meta/cpu.txt lscpu
  capture meta/meminfo.txt cat /proc/meminfo
  capture meta/dmi.txt grep -H . /sys/class/dmi/id/sys_vendor /sys/class/dmi/id/product_name \
    /sys/class/dmi/id/product_version /sys/class/dmi/id/bios_vendor /sys/class/dmi/id/bios_version \
    /sys/class/dmi/id/bios_date
  capture meta/cmdline.txt cat /proc/cmdline
  capture meta/bootctl-status.txt bootctl --no-pager status
  capture meta/boot-config.txt dump_paths /boot/loader /etc/mkinitcpio.conf /etc/mkinitcpio.d /etc/fstab
  capture meta/pacman-config.txt dump_paths /etc/pacman.conf /etc/pacman.d/mirrorlist
  capture meta/install-info.txt dump_paths /etc/ipls-installed /var/log/ipls-install.log /etc/ipls/install.conf /etc/baseline/audit.conf
  capture meta/key-package-versions.txt bash -c "pacman -Q systemd glibc pacman util-linux; pacman -Q | grep -E '^linux'"
  metric label "${LABEL}"
  metric audit_utc "$(date -u +%FT%TZ)"
  metric_cmd kernel_release uname -r
}

# Idle snapshot: taken first, before any heavy scan or tool installation.
phase_runtime() {
  log "phase: runtime (idle snapshot)"
  capture runtime/systemd-analyze-time.txt systemd-analyze time
  capture runtime/systemd-analyze-blame.txt systemd-analyze --no-pager blame
  capture runtime/systemd-analyze-critical-chain.txt systemd-analyze --no-pager critical-chain
  capture runtime/free.txt free -b
  capture runtime/uptime.txt uptime
  capture runtime/ps.txt ps -eo pid,ppid,user,stat,rss,vsz,args --sort=pid
  capture runtime/ss-listening.txt ss -tulpn
  capture runtime/ss-unix-listening.txt ss -xlpn
  capture runtime/ip-addr.txt ip -d addr
  capture runtime/ip-route.txt ip route
  capture runtime/mounts.txt findmnt -o TARGET,SOURCE,FSTYPE,OPTIONS
  capture runtime/nft-ruleset.txt nft list ruleset
  capture runtime/iptables-save.txt iptables-save
  metric_cmd boot_time_raw m_boot_time
  metric_cmd processes m_procs
  metric_cmd ram_used_bytes m_mem_used
  metric_cmd listening_sockets m_listening
}

phase_sizes() {
  log "phase: sizes"
  capture sizes/df.txt df -B1 -T
  capture sizes/df-inodes.txt df -i
  capture sizes/du-root-blocks.txt du -x -s -B1 /
  capture sizes/du-root-apparent.txt du -x -s -b /
  capture sizes/du-top-level.txt bash -c "du -x -B1 -d1 / | sort -rn"
  capture sizes/du-usr.txt bash -c "du -x -B1 -d2 /usr | sort -rn | sed -n '1,60p'"
  capture sizes/pacman-cache.txt du -s -B1 /var/cache/pacman/pkg
  capture sizes/kernel-files.txt kernel_files
  metric_cmd rootfs_used_bytes m_rootfs_used
  metric_cmd root_du_blocks_bytes m_du_blocks
  metric_cmd root_du_apparent_bytes m_du_apparent
  metric_cmd pacman_cache_bytes m_cache_bytes
  metric_cmd kernel_vmlinuz_bytes m_kernel_vmlinuz
  metric_cmd initramfs_default_bytes m_initramfs_default
  metric_cmd initramfs_fallback_bytes m_initramfs_fallback
  metric_cmd modules_dir_bytes m_modules_dir
  metric_cmd firmware_dir_bytes m_firmware_dir
}

phase_packages() {
  log "phase: packages"
  capture packages/pacman-Q.txt pacman -Q
  capture packages/pacman-Qe.txt pacman -Qe
  capture packages/pacman-Qd.txt pacman -Qd
  capture packages/pacman-Qm.txt pacman -Qm
  capture packages/pacman-Qi.txt pacman -Qi
  capture packages/pacman-Qk.txt pacman -Qk
  capture packages/sizes-bytes.tsv pkg_sizes
  metric_cmd packages_total m_pkgs_total
  metric_cmd packages_explicit m_pkgs_explicit
  metric_cmd packages_deps m_pkgs_deps
  # shellcheck disable=SC2016 # awk program, not shell expansion
  metric_cmd packages_installed_size_sum_bytes awk -F'\t' '{s += $1} END {if (NR == 0) exit 1; print s}' "${OUT}/packages/sizes-bytes.tsv"
}

phase_kernel() {
  local kv
  kv="$(uname -r)"
  log "phase: kernel (${kv})"
  capture kernel/config.txt zcat /proc/config.gz
  capture kernel/cmdline.txt cat /proc/cmdline
  capture kernel/lsm.txt cat /sys/kernel/security/lsm
  capture kernel/lockdown.txt cat /sys/kernel/security/lockdown
  capture kernel/cpu-vulnerabilities.txt grep -H . /sys/devices/system/cpu/vulnerabilities/*
  capture kernel/lsmod.txt lsmod
  capture kernel/proc-modules.txt cat /proc/modules
  capture kernel/modules-available.txt find_sorted "/usr/lib/modules/${kv}" -type f -name '*.ko*' -printf '%P\t%s\n'
  capture kernel/modules-builtin.txt cat "/usr/lib/modules/${kv}/modules.builtin"
  capture kernel/modprobe-effective.txt bash -c "modprobe -c | awk '\$1 != \"alias\"'"
  capture kernel/modprobe-files.txt dump_paths /etc/modprobe.d /usr/lib/modprobe.d /etc/modules-load.d /usr/lib/modules-load.d
  capture kernel/sysctl-all.txt sysctl -a
  capture kernel/sysctl-config-files.txt dump_paths /etc/sysctl.conf /etc/sysctl.d /usr/lib/sysctl.d /run/sysctl.d
  capture kernel/dmesg.txt dmesg
  metric_cmd kernel_lsm cat /sys/kernel/security/lsm
  metric_cmd kernel_lockdown cat /sys/kernel/security/lockdown
  metric_cmd kernel_tainted cat /proc/sys/kernel/tainted
  metric_cmd kernel_modules_available m_modules_avail
  metric_cmd kernel_modules_loaded m_modules_loaded
  metric_cmd kernel_modules_builtin m_modules_builtin
  metric_cmd kernel_config_y m_cfg_y
  metric_cmd kernel_config_m m_cfg_m
  metric_cmd cpu_vulnerabilities_not_mitigated m_cpu_vuln_open
  metric_cmd sysctl_keys nlines "${OUT}/kernel/sysctl-all.txt"
}

phase_systemd() {
  local name
  log "phase: systemd"
  capture systemd/unit-files.txt systemctl list-unit-files --no-pager
  capture systemd/units-all.txt systemctl list-units --all --no-pager
  capture systemd/units-running.txt systemctl list-units --type=service --state=running --no-pager
  capture systemd/failed.txt systemctl --failed --no-pager
  capture systemd/timers.txt systemctl list-timers --all --no-pager
  capture systemd/sockets.txt systemctl list-sockets --all --no-pager
  capture systemd/analyze-security.txt systemd-analyze --no-pager security
  capture systemd/analyze-security.json systemd-analyze --no-pager --json=short security
  for name in system.conf user.conf journald.conf logind.conf coredump.conf resolved.conf networkd.conf timesyncd.conf; do
    capture "systemd/effective-config-${name}.txt" systemd-analyze cat-config "systemd/${name}"
  done
  capture systemd/etc-systemd-listing.txt find_sorted /etc/systemd -printf '%p\t%y %m %u:%g -> %l\n'
  metric_cmd services_enabled m_services_enabled
  metric_cmd units_failed m_units_failed
}

phase_users() {
  log "phase: users, PAM, login"
  capture users/passwd.txt cat /etc/passwd
  capture users/group.txt cat /etc/group
  capture users/passwd-status.txt passwd -S -a
  capture users/shells.txt cat /etc/shells
  capture users/login.defs.txt grep -Ev '^[[:space:]]*(#|$)' /etc/login.defs
  capture users/pam-d-full.txt dump_paths /etc/pam.d
  capture users/pam-d-effective.txt grep -rEv '^[[:space:]]*(#|$)' /etc/pam.d
  capture users/security-dir.txt dump_paths /etc/security
  capture users/sudoers.txt dump_paths /etc/sudoers /etc/sudoers.d
  capture users/umask-settings.txt grep -rn umask /etc/profile /etc/profile.d /etc/bash.bashrc /etc/login.defs /etc/skel
  capture users/sessions.txt loginctl --no-pager list-sessions
}

phase_files() {
  log "phase: filesystem exposure"
  capture files/suid.txt find_sorted / -xdev -type f -perm -4000 -printf '%p\t%m\t%u:%g\t%s\n'
  capture files/sgid.txt find_sorted / -xdev -type f -perm -2000 -printf '%p\t%m\t%u:%g\t%s\n'
  capture files/capabilities.txt find / -xdev -type f -exec getcap '{}' +
  capture files/world-writable.txt find_sorted / -xdev ! -type l '(' -type f -o -type d ')' -perm -0002 -printf '%p\t%y %m %u:%g\n'
  capture files/nouser-nogroup.txt find_sorted / -xdev '(' -nouser -o -nogroup ')' -printf '%p\t%y %m %u:%g\n'
  capture files/etc-permissions.txt find_sorted /etc -xdev -printf '%p\t%y %m %u:%g\n'
  metric_cmd suid_files nlines "${OUT}/files/suid.txt"
  metric_cmd sgid_files nlines "${OUT}/files/sgid.txt"
  metric_cmd capability_files nlines "${OUT}/files/capabilities.txt"
  metric_cmd world_writable_entries nlines "${OUT}/files/world-writable.txt"
  metric_cmd orphan_owner_entries nlines "${OUT}/files/nouser-nogroup.txt"
}

# --- tools phase --------------------------------------------------------------

mirror_is_pinned() {
  grep -qE '^Server[[:space:]]*=[[:space:]]*https://archive\.archlinux\.org/repos/' /etc/pacman.d/mirrorlist
}

restore_system() {
  local -a added=()
  pkg_list >"${OUT}/tools/packages-after-tools.txt"
  mapfile -t added < <(comm -13 "${OUT}/tools/packages-before.txt" "${OUT}/tools/packages-after-tools.txt")
  if ((${#added[@]} > 0)); then
    pacman -Rn --noconfirm -- "${added[@]}" >"${OUT}/tools/pacman-remove.log" 2>&1 ||
      log "WARN: package removal reported errors, see tools/pacman-remove.log"
  fi
  rm -rf -- "${KHC_DIR}"
  if [[ -n "${MARKER}" ]]; then
    find /var/cache/pacman/pkg -type f -newer "${MARKER}" -delete
  fi
  pkg_list >"${OUT}/tools/packages-restored.txt"
  if cmp -s "${OUT}/tools/packages-before.txt" "${OUT}/tools/packages-restored.txt"; then
    metric tools_restore_clean yes
  else
    metric tools_restore_clean NO
    log "WARN: package set differs from the pre-tools state"
  fi
  capture tools/leftovers-after-restore.txt find_sorted / -xdev -newer "${MARKER}" ! -path "${ROOT_OUT}/*" -printf '%p\n'
}

phase_tools() {
  local t cfg="${OUT}/kernel/config.txt" sysctl_file="${OUT}/kernel/sysctl-all.txt"
  log "phase: tools"
  mkdir -p -- "${OUT}/tools/lynis" "${OUT}/tools/khc"

  if ((!ALLOW_UNPINNED)) && ! mirror_is_pinned; then
    log "tools phase skipped: mirrorlist is not an Arch Archive snapshot (see --allow-unpinned)"
    metric tools_phase skipped-unpinned
    return 0
  fi

  MARKER="$(mktemp /run/baseline-marker.XXXXXX)"
  pkg_list >"${OUT}/tools/packages-before.txt"

  if ! pacman -Sy --noconfirm >"${OUT}/tools/pacman-sync.log" 2>&1; then
    log "WARN: pacman -Sy failed (network?), tools phase skipped"
    metric tools_phase skipped-no-network
    return 0
  fi
  for t in "${TOOLS[@]}"; do
    pacman -S --noconfirm --needed -- "${t}" >>"${OUT}/tools/pacman-install.log" 2>&1 ||
      log "WARN: could not install ${t}"
  done

  if command -v python >/dev/null &&
    mkdir -p -- "${KHC_DIR}" &&
    curl -fsSL --max-time 120 -o "${KHC_DIR}/khc.tar.gz" -- "${KHC_URL}" &&
    tar -xzf "${KHC_DIR}/khc.tar.gz" -C "${KHC_DIR}" --strip-components=1; then
    {
      printf 'commit=%s\n' "${KHC_COMMIT}"
      printf 'tarball_sha256=%s\n' "$(sha256sum -- "${KHC_DIR}/khc.tar.gz" | awk '{print $1}')"
    } >"${OUT}/tools/khc/version.txt"
    export PYTHONPATH="${KHC_DIR}"
    capture tools/khc/khc.txt python "${KHC_DIR}/bin/kernel-hardening-checker" -c "${cfg}" -l /proc/cmdline -s "${sysctl_file}"
    capture tools/khc/khc.json python "${KHC_DIR}/bin/kernel-hardening-checker" -m json -c "${cfg}" -l /proc/cmdline -s "${sysctl_file}"
    unset PYTHONPATH
    metric_cmd khc_summary_raw bash -c "grep -i 'finished' '${OUT}/tools/khc/khc.txt' | tail -n 1"
  else
    log "WARN: kernel-hardening-checker unavailable (python or GitHub download failed)"
    metric khc_summary_raw NA
  fi

  if command -v lynis >/dev/null; then
    capture tools/lynis/version.txt lynis show version
    capture tools/lynis/stdout.txt lynis audit system --no-colors --quick \
      --logfile "${OUT}/tools/lynis/lynis.log" --report-file "${OUT}/tools/lynis/lynis-report.dat"
    metric_cmd lynis_hardening_index bash -c "grep -m1 '^hardening_index=' '${OUT}/tools/lynis/lynis-report.dat' | cut -d= -f2"
  else
    metric lynis_hardening_index NA
  fi

  if command -v arch-audit >/dev/null; then
    capture tools/arch-audit.txt arch-audit
  fi
  if command -v checksec >/dev/null; then
    capture tools/checksec-version.txt checksec --version
    capture tools/checksec-usr-bin.txt checksec --no-banner --color never dir /usr/bin
    capture tools/checksec-kernel.txt checksec --no-banner --color never kernel
  fi

  restore_system
  metric tools_phase 'done'
}

# --- finalisation -------------------------------------------------------------

copy_to_usb() {
  local tarball="$1" lbl dev tmp dest name rc=1
  name="${tarball##*/}"
  for lbl in "${USB_LABELS[@]}"; do
    dev="$(blkid -L "${lbl}" 2>/dev/null || true)"
    [[ -n "${dev}" ]] || continue
    rc=2
    tmp="$(mktemp -d)"
    if mount -o rw,nosuid,nodev,noexec -- "${dev}" "${tmp}"; then
      dest="${tmp}"
      if [[ "${lbl}" == Ventoy ]]; then
        dest="${tmp}/ipls-results"
        mkdir -p -- "${dest}"
      fi
      if cp -- "${tarball}" "${tarball}.sha256" "${dest}/" && sync &&
        (cd -- "${dest}" && sha256sum -c --quiet -- "${name}.sha256"); then
        log "results copied and verified on ${dev} (${lbl})"
        rc=0
      else
        log "WARN: copy to ${dev} failed or does not match its checksum"
      fi
      umount -- "${tmp}" || true
    else
      log "WARN: cannot mount ${dev}"
    fi
    rmdir -- "${tmp}" || true
    if ((rc == 0)); then
      return 0
    fi
  done
  return "${rc}"
}

finalize() {
  local base="${OUT##*/}"
  {
    printf 'IPLS BASELINE AUDIT - %s\n' "${base}"
    printf 'Key metrics (see summary.env; sizes are bytes):\n\n'
    cat -- "${OUT}/summary.env"
    printf '\nSteps with a non-zero exit code (often expected, e.g. missing optional tools):\n'
    awk -F'\t' '$1 != 0 {print "  rc=" $1 "  " $2}' "${OUT}/steps.tsv"
  } >"${OUT}/SUMMARY.txt"

  (cd -- "${OUT}" && find . -type f -print0 | sort -z | xargs -0 -r sha256sum >"${ROOT_OUT}/.sums.$$" && mv -f -- "${ROOT_OUT}/.sums.$$" SHA256SUMS)
  tar -C "${ROOT_OUT}" -czf "${OUT}.tar.gz" -- "${base}"
  (cd -- "${ROOT_OUT}" && sha256sum -- "${base}.tar.gz" >"${base}.tar.gz.sha256")
  printf '%s\n' "${OUT}.tar.gz" >"${ROOT_OUT}/LATEST"
  # Best effort: works when the stick is already plugged in; audit-runner.sh waits otherwise.
  copy_to_usb "${OUT}.tar.gz" || log "no verified USB copy (stick absent or failed); files stay in ${ROOT_OUT}"
  log "done: ${OUT} and ${OUT}.tar.gz"
}

main() {
  while (($# > 0)); do
    case "$1" in
      --label)
        (($# >= 2)) || die "${E_USAGE}" "--label needs a value"
        LABEL="$2"
        shift 2
        ;;
      --no-tools)
        WITH_TOOLS=0
        shift
        ;;
      --allow-unpinned)
        ALLOW_UNPINNED=1
        shift
        ;;
      --copy-to-usb)
        COPY_ONLY=1
        shift
        ;;
      -h | --help)
        usage
        exit 0
        ;;
      *) die "${E_USAGE}" "unknown argument: $1" ;;
    esac
  done
  [[ "${LABEL}" =~ ^[A-Za-z0-9._-]{1,40}$ ]] || die "${E_USAGE}" "invalid label"
  ((EUID == 0)) || die "${E_PRIV}" "must run as root"

  if ((COPY_ONLY)); then
    local latest
    [[ -r "${ROOT_OUT}/LATEST" ]] || die "${E_USAGE}" "no previous audit (${ROOT_OUT}/LATEST missing)"
    IFS= read -r latest <"${ROOT_OUT}/LATEST"
    [[ -f "${latest}" ]] || die "${E_USAGE}" "${latest} missing"
    copy_to_usb "${latest}" || exit 1
    exit 0
  fi

  exec 9>/run/baseline-audit.lock
  flock -n 9 || die "${E_LOCK}" "another audit is running"

  mkdir -p -- "${ROOT_OUT}"
  OUT="${ROOT_OUT}/${LABEL}-$(date -u +%Y%m%dT%H%M%SZ)"
  mkdir -m 0700 -- "${OUT}"
  log "output: ${OUT}"

  phase_meta
  phase_runtime
  phase_sizes
  phase_packages
  phase_kernel
  phase_systemd
  phase_users
  phase_files
  if ((WITH_TOOLS)); then
    phase_tools
  else
    metric tools_phase disabled
  fi
  finalize
}

main "$@"