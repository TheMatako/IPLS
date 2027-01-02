#!/usr/bin/env bash
# ==============================================================================
# Project : IPLS - ISIMA Purple Linux System
# Authors : Mateo Reymond (@TheMatako), Raphael Verginelli (@RaphaelVerginelli)
# License : GPL-3.0-or-later
# File    : archiso/airootfs/usr/local/lib/ipls/install.sh
# Purpose : Unattended IPLS installer executed from the live Archiso environment
# ==============================================================================
#
# Partition the target disk, install Arch Linux pinned to an Arch Linux Archive
# snapshot, apply the versioned configuration payload, and run optional
# post-install hooks found in /usr/local/lib/ipls/hooks.d/post-install.d/.
#
# DESTRUCTIVE: erases the whole target disk. Guards live in select_target_disk().
# Exit codes: 0 ok | 10 env/config | 11 disk selection | 12 network | 13 install
set -Eeuo pipefail
shopt -s inherit_errexit nullglob
IFS=$'\n\t'
# Files written into the target (fstab, hostname, locale.conf, ...) must stay
# world-readable like on a stock Arch install.
umask 022
export LC_ALL=C
PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin
readonly PATH

readonly E_ENV=10 E_DISK=11 E_NET=12 E_INSTALL=13

readonly CONF=/etc/ipls/install.conf
readonly SHARE=/usr/local/share/ipls
readonly LOCAL_REPO="${SHARE}/repo"
readonly HOOK_DIR=/usr/local/lib/ipls/hooks.d/post-install.d
readonly LOG=/var/log/ipls-install.log
readonly MNT=/mnt/ipls-target
readonly PACMAN_CONF=/run/ipls-pacman.conf
readonly NETWORK_FILE=/etc/systemd/network/10-ipls.network
readonly ROOT_LABEL=IPLS-ROOT
# Labels of the boot medium (never wiped). VTOYEFI/Ventoy: Ventoy sticks.
readonly -a ISO_LABELS=(IPLS_ISO ARCHISO_EFI Ventoy VTOYEFI)
# Sticks that may carry ipls/machine.conf: private, per-machine values (never in Git).
readonly -a CONFIG_LABELS=(IPLS_CONFIG Ventoy)
readonly STICK_MNT=/run/ipls-stick
readonly STICK_COPY=/run/ipls-stick.conf
# Keys a stick may override (plain KEY=VALUE lines, never sourced).
readonly -a OVERRIDABLE=(HOST_NAME TIMEZONE LOCALE KEYMAP STATIC_IP GATEWAY DNS_SERVERS TARGET_DISK_ID WIPE_DELAY_S ROOT_PASSWORD_HASH)
readonly MIN_DISK_BYTES=$((20 * 1024 * 1024 * 1024))
readonly NET_TRIES=60

TARGET_DISK=""
ESP_PART=""
ROOT_PART=""
START_SECONDS="${SECONDS}"

# --- logging and error handling -----------------------------------------------

log() {
  local IFS=' ' level="$1"
  shift
  printf '%s [install] %-5s %s\n' "$(date -u +%T)" "${level}" "$*"
}

die() {
  local IFS=' ' code="$1"
  shift
  log ERROR "$*"
  exit "${code}"
}

cleanup() {
  local rc=$?
  trap - EXIT
  if findmnt -rn -- "${MNT}" >/dev/null 2>&1; then
    umount -R -- "${MNT}" || log WARN "could not unmount ${MNT}"
  fi
  if ((rc != 0)); then
    log ERROR "install FAILED (exit ${rc}); machine left running, log: ${LOG}"
  fi
  exit "${rc}"
}
trap 'log ERROR "line ${LINENO}: ${BASH_COMMAND}"' ERR
trap cleanup EXIT

# --- configuration ------------------------------------------------------------

require_match() {
  local name="$1" re="$2"
  local val="${!name-}"
  [[ "${val}" =~ ${re} ]] || die "${E_ENV}" "invalid ${name}: '${val}'"
}

# Copy ipls/machine.conf from the first labelled stick that contains one.
fetch_stick_conf() {
  local lbl dev found=1
  for lbl in "${CONFIG_LABELS[@]}"; do
    dev="$(blkid -L "${lbl}" 2>/dev/null || true)"
    [[ -n "${dev}" ]] || continue
    mkdir -p -- "${STICK_MNT}"
    if mount -o ro,nosuid,nodev,noexec -- "${dev}" "${STICK_MNT}" 2>/dev/null; then
      if [[ -f "${STICK_MNT}/ipls/machine.conf" ]]; then
        install -m 0600 -- "${STICK_MNT}/ipls/machine.conf" "${STICK_COPY}"
        log INFO "override file read from ${lbl} (${dev})"
        found=0
      fi
      umount -- "${STICK_MNT}" || true
    fi
    if ((found == 0)); then
      return 0
    fi
  done
  return 1
}

# Parse KEY=VALUE overrides from ${STICK_COPY} without executing it.
apply_overrides() {
  local line key val k ok
  while IFS= read -r line || [[ -n "${line}" ]]; do
    line="${line%$'\r'}"
    [[ "${line}" =~ ^[[:space:]]*(#|$) ]] && continue
    if [[ ! "${line}" =~ ^([A-Z_]+)=(.*)$ ]]; then
      log WARN "override ignored (not KEY=VALUE): ${line:0:40}"
      continue
    fi
    key="${BASH_REMATCH[1]}"
    val="${BASH_REMATCH[2]}"
    val="${val#\"}"
    val="${val%\"}"
    ok=0
    for k in "${OVERRIDABLE[@]}"; do
      if [[ "${k}" == "${key}" ]]; then
        ok=1
      fi
    done
    if ((ok == 0)); then
      log WARN "override ignored (key not allowed): ${key}"
      continue
    fi
    printf -v "${key}" '%s' "${val}"
    log INFO "override applied: ${key}"
  done <"${STICK_COPY}"
}

load_config() {
  local pkg
  [[ -r "${CONF}" ]] || die "${E_ENV}" "missing ${CONF}"
  # shellcheck disable=SC1090
  source "${CONF}"
  if fetch_stick_conf; then
    apply_overrides
  fi

  require_match HOST_NAME '^[a-z0-9][a-z0-9-]{0,62}$'
  require_match TIMEZONE '^[A-Za-z0-9_+/-]+$'
  require_match LOCALE '^[a-z]{2,3}_[A-Z]{2}\.UTF-8$'
  require_match KEYMAP '^[A-Za-z0-9_.-]+$'
  require_match ARCHIVE_DATE '^[0-9]{4}/[0-9]{2}/[0-9]{2}$'
  require_match STATIC_IP '^[0-9]{1,3}(\.[0-9]{1,3}){3}/[0-9]{1,2}$'
  require_match GATEWAY '^[0-9]{1,3}(\.[0-9]{1,3}){3}$'
  require_match DNS_SERVERS '^[0-9.]+( [0-9.]+)*$'
  require_match TARGET_DISK_ID '^[A-Za-z0-9._:+@=-]*$'
  require_match WIPE_DELAY_S '^[0-9]{1,4}$'
  require_match KERNEL_PKG '^[a-z0-9@_+][a-z0-9@._+-]*$'
  # Empty hash = root account locked (no interactive login).
  require_match ROOT_PASSWORD_HASH '^(\$[0-9a-z]+\$[./0-9A-Za-z$,=+-]+)?$'

  ((${#PACKAGES[@]} > 0)) || die "${E_ENV}" "PACKAGES is empty"
  for pkg in "${PACKAGES[@]}"; do
    [[ "${pkg}" =~ ^[a-z0-9@_+][a-z0-9@._+-]*$ ]] || die "${E_ENV}" "invalid package name: '${pkg}'"
  done

  # Development ISOs built without a custom kernel fall back to stock 'linux'
  # when KERNEL_PKG points to the custom 'linux-ipls' package.
  if [[ ! -f "${LOCAL_REPO}/ipls-local.db" && "${KERNEL_PKG}" == "linux-ipls" ]]; then
    log WARN "no local kernel repository in this ISO: falling back to the stock 'linux' kernel"
    KERNEL_PKG=linux
  fi
}

configure_live_network() {
  local dns
  local -a dns_list=()
  IFS=' ' read -r -a dns_list <<<"${DNS_SERVERS}"
  {
    printf '[Match]\nName=en* eth*\n\n[Network]\nAddress=%s\nGateway=%s\n' "${STATIC_IP}" "${GATEWAY}"
    for dns in "${dns_list[@]}"; do
      printf 'DNS=%s\n' "${dns}"
    done
  } >"${NETWORK_FILE}"
  systemctl restart systemd-networkd.service || log WARN "could not restart systemd-networkd"
}

check_platform() {
  local tool
  [[ "$(uname -m)" == x86_64 ]] || die "${E_ENV}" "x86_64 only"
  [[ -d /sys/firmware/efi/efivars ]] || die "${E_ENV}" "not booted in UEFI mode (legacy BIOS unsupported)"
  for tool in sfdisk wipefs mkfs.fat mkfs.ext4 pacstrap arch-chroot genfstab lsblk blkid findmnt curl udevadm; do
    command -v "${tool}" >/dev/null || die "${E_ENV}" "missing tool in live ISO: ${tool}"
  done
}

# --- already-installed guard (prevents a reinstall loop) ----------------------

already_installed() {
  local dev tmp rc=1
  dev="$(blkid -L "${ROOT_LABEL}" 2>/dev/null || true)"
  [[ -n "${dev}" ]] || return 1
  tmp="$(mktemp -d)"
  if mount -o ro,noexec,nosuid,nodev -- "${dev}" "${tmp}" 2>/dev/null; then
    if [[ -f "${tmp}/etc/ipls-installed" ]]; then
      rc=0
    fi
    umount -- "${tmp}" || true
  fi
  rmdir -- "${tmp}" || true
  return "${rc}"
}

# --- network and clock --------------------------------------------------------

wait_network() {
  local url="https://archive.archlinux.org/repos/${ARCHIVE_DATE}/core/os/x86_64/core.db"
  local i
  for ((i = 1; i <= NET_TRIES; i++)); do
    if curl -fsSI --max-time 10 -o /dev/null -- "${url}"; then
      log INFO "network OK, snapshot ${ARCHIVE_DATE} reachable"
      return 0
    fi
    if ((i % 10 == 1)); then
      log WARN "waiting for network/snapshot (try ${i}/${NET_TRIES})"
      ip -br addr || true
      ip route || true
    fi
    sleep 3
  done
  return 1
}

sync_clock() {
  local i
  timedatectl set-ntp true 2>/dev/null || log WARN "could not enable NTP"
  for ((i = 0; i < 30; i++)); do
    if [[ "$(timedatectl show -p NTPSynchronized --value 2>/dev/null || true)" == yes ]]; then
      log INFO "clock synchronized"
      return 0
    fi
    sleep 2
  done
  log WARN "clock not confirmed synchronized; continuing"
  return 0
}

wait_unit_settled() {
  local unit="$1" state i
  for ((i = 0; i < 120; i++)); do
    state="$(systemctl show -p ActiveState --value "${unit}" 2>/dev/null || true)"
    if [[ "${state}" != activating ]]; then
      return 0
    fi
    sleep 1
  done
  log WARN "${unit} still activating after 120 s"
  return 0
}

# --- disk selection -----------------------------------------------------------

disk_attr() {
  { lsblk -dnro "$2" -- "$1" 2>/dev/null || true; } | sed -n '1p'
}

# Print every whole disk underneath $1, traversing partitions, dm (Ventoy), loop.
disks_under() {
  { lsblk -nsl -o NAME,TYPE -- "$1" 2>/dev/null || true; } | awk '$2 == "disk" {print "/dev/" $1}'
}

protected_disks() {
  local src lbl dev
  src="$(findmnt -rno SOURCE /run/archiso/bootmnt 2>/dev/null || true)"
  if [[ -n "${src}" ]]; then
    disks_under "${src}"
  fi
  for lbl in "${ISO_LABELS[@]}"; do
    dev="$(blkid -L "${lbl}" 2>/dev/null || true)"
    if [[ -n "${dev}" ]]; then
      disks_under "${dev}"
    fi
  done
}

in_list() {
  local needle="$1" x
  shift
  for x in "$@"; do
    if [[ "${x}" == "${needle}" ]]; then
      return 0
    fi
  done
  return 1
}

# Guards: never the live medium; explicit by-id must be a whole disk; auto mode
# requires exactly one internal (non-removable, non-USB) disk >= 20 GiB.
select_target_disk() {
  local d type removable tran size real
  local -a protected=() cand=()
  mapfile -t protected < <(protected_disks | sort -u)
  log INFO "protected (live medium) disks: ${protected[*]:-none detected}"

  if [[ -n "${TARGET_DISK_ID}" ]]; then
    real="$(readlink -f -- "/dev/disk/by-id/${TARGET_DISK_ID}")"
    [[ -b "${real}" ]] || die "${E_DISK}" "/dev/disk/by-id/${TARGET_DISK_ID} is not a block device"
    [[ "$(disk_attr "${real}" TYPE)" == disk ]] || die "${E_DISK}" "${real} is not a whole disk"
    if in_list "${real}" "${protected[@]}"; then
      die "${E_DISK}" "${real} is the live medium, refusing to wipe it"
    fi
    TARGET_DISK="${real}"
  else
    while IFS= read -r d; do
      type="$(disk_attr "${d}" TYPE)"
      removable="$(disk_attr "${d}" RM)"
      tran="$(disk_attr "${d}" TRAN)"
      size="$(lsblk -dnbo SIZE -- "${d}" 2>/dev/null | sed -n '1p' || true)"
      [[ "${type}" == disk ]] || continue
      case "${d}" in /dev/loop* | /dev/zram* | /dev/sr* | /dev/ram*) continue ;; esac
      [[ "${removable}" == 0 ]] || continue
      [[ "${tran}" != usb ]] || continue
      [[ "${size:-0}" =~ ^[0-9]+$ ]] || continue
      ((size >= MIN_DISK_BYTES)) || continue
      if in_list "${d}" "${protected[@]}"; then
        continue
      fi
      cand+=("${d}")
    done < <(lsblk -dnpro NAME)

    if ((${#cand[@]} != 1)); then
      lsblk -d -o NAME,SIZE,MODEL,SERIAL,TRAN,RM || true
      die "${E_DISK}" "auto-detect found ${#cand[@]} candidate disks (need exactly 1); set TARGET_DISK_ID in ipls/machine.conf on the stick"
    fi
    TARGET_DISK="${cand[0]}"
  fi

  log INFO "TARGET DISK: ${TARGET_DISK}"
  lsblk -o NAME,SIZE,MODEL,SERIAL,TRAN,FSTYPE,LABEL -- "${TARGET_DISK}" || true
}

countdown() {
  local i
  for ((i = WIPE_DELAY_S; i > 0; i -= 5)); do
    log WARN "ERASING ${TARGET_DISK} in ${i}s - power off now to abort"
    sleep 5
  done
}

part_path() {
  case "$1" in
    *[0-9]) printf '%sp%s\n' "$1" "$2" ;;
    *) printf '%s%s\n' "$1" "$2" ;;
  esac
}

# --- install steps ------------------------------------------------------------

partition_and_format() {
  local p i
  local -a parts=()
  mapfile -t parts < <(lsblk -lnpo NAME,TYPE -- "${TARGET_DISK}" | awk '$2 == "part" {print $1}')
  for p in "${parts[@]}"; do
    if findmnt -rn -S "${p}" >/dev/null 2>&1; then
      umount -R -- "${p}" || die "${E_INSTALL}" "cannot unmount ${p}"
    fi
    wipefs --all --force -- "${p}" >/dev/null
  done
  wipefs --all --force -- "${TARGET_DISK}" >/dev/null

  sfdisk --wipe always --wipe-partitions always -- "${TARGET_DISK}" <<'EOF'
label: gpt
size=512MiB, type=C12A7328-F81F-11D2-BA4B-00A0C93EC93B, name="IPLS-ESP"
type=0FC63DAF-8483-4772-8E79-3D69D8477DE4, name="IPLS-ROOT"
EOF
  udevadm settle --timeout=30 || true

  ESP_PART="$(part_path "${TARGET_DISK}" 1)"
  ROOT_PART="$(part_path "${TARGET_DISK}" 2)"
  for ((i = 0; i < 30; i++)); do
    if [[ -b "${ESP_PART}" && -b "${ROOT_PART}" ]]; then
      break
    fi
    sleep 1
  done
  [[ -b "${ESP_PART}" && -b "${ROOT_PART}" ]] || die "${E_INSTALL}" "partition nodes did not appear"

  mkfs.fat -F 32 -n IPLSESP -- "${ESP_PART}" >/dev/null
  mkfs.ext4 -q -F -L "${ROOT_LABEL}" -- "${ROOT_PART}"

  mkdir -p -- "${MNT}"
  mount -- "${ROOT_PART}" "${MNT}"
  mkdir -p -- "${MNT}/boot"
  mount -- "${ESP_PART}" "${MNT}/boot"
  log INFO "formatted and mounted ${ROOT_PART} (root) and ${ESP_PART} (ESP at /boot)"
}

archive_server() {
  # shellcheck disable=SC2016 # $repo and $arch must stay literal for pacman
  printf 'https://archive.archlinux.org/repos/%s/$repo/os/$arch\n' "${ARCHIVE_DATE}"
}

write_pacman_conf() {
  local server
  server="$(archive_server)"
  {
    cat <<EOF
[options]
HoldPkg = pacman glibc
Architecture = auto
CheckSpace
ParallelDownloads = 3
DisableDownloadTimeout
SigLevel = Required DatabaseOptional
LocalFileSigLevel = Optional
EOF
    if [[ -f "${LOCAL_REPO}/ipls-local.db" ]]; then
      # Custom kernel repository shipped inside the ISO. Unsigned for now (debt:
      # sign it with the project key, then restore Required).
      cat <<EOF

[ipls-local]
SigLevel = Optional TrustAll
Server = file://${LOCAL_REPO}
EOF
    fi
    cat <<EOF

[core]
Server = ${server}

[extra]
Server = ${server}
EOF
  } >"${PACMAN_CONF}"
}

microcode_pkg() {
  local vendor
  vendor="$(awk -F: '/^vendor_id/ {gsub(/[ \t]/, "", $2); print $2; exit}' /proc/cpuinfo)"
  case "${vendor}" in
    GenuineIntel) printf 'intel-ucode\n' ;;
    AuthenticAMD) printf 'amd-ucode\n' ;;
    *) ;;
  esac
}

install_base() {
  local ucode
  local -a pkgs=("${PACKAGES[@]}" "${KERNEL_PKG}")
  ucode="$(microcode_pkg)"
  if [[ -n "${ucode}" ]]; then
    pkgs+=("${ucode}")
  fi
  write_pacman_conf
  log INFO "pacstrap: ${pkgs[*]} (snapshot ${ARCHIVE_DATE})"
  pacstrap -K -C "${PACMAN_CONF}" "${MNT}" "${pkgs[@]}" || die "${E_INSTALL}" "pacstrap failed"
  [[ -f "${MNT}/boot/vmlinuz-${KERNEL_PKG}" ]] || die "${E_INSTALL}" "vmlinuz-${KERNEL_PKG} missing after pacstrap"
}

configure_system() {
  local fstab_tmp
  # Keep the installed system pinned to the same snapshot for reproducibility.
  printf 'Server = %s\n' "$(archive_server)" >"${MNT}/etc/pacman.d/mirrorlist"

  # Mount ESP with 0077 to satisfy bootctl security checks.
  fstab_tmp="$(genfstab -U "${MNT}")"
  printf '%s\n' "${fstab_tmp//fmask=0022,dmask=0022/fmask=0077,dmask=0077}" >"${MNT}/etc/fstab"

  [[ -f "${MNT}/usr/share/zoneinfo/${TIMEZONE}" ]] || die "${E_ENV}" "unknown timezone ${TIMEZONE}"
  ln -sf "/usr/share/zoneinfo/${TIMEZONE}" "${MNT}/etc/localtime"
  arch-chroot "${MNT}" hwclock --systohc || log WARN "hwclock --systohc failed"

  sed -i "s/^#${LOCALE} UTF-8/${LOCALE} UTF-8/" "${MNT}/etc/locale.gen"
  arch-chroot "${MNT}" locale-gen
  printf 'LANG=%s\n' "${LOCALE}" >"${MNT}/etc/locale.conf"
  printf 'KEYMAP=%s\n' "${KEYMAP}" >"${MNT}/etc/vconsole.conf"

  printf '%s\n' "${HOST_NAME}" >"${MNT}/etc/hostname"
  printf '127.0.0.1 localhost\n::1 localhost\n127.0.1.1 %s\n' "${HOST_NAME}" >"${MNT}/etc/hosts"

  install -m 0644 "${NETWORK_FILE}" "${MNT}${NETWORK_FILE}"

  if [[ -n "${ROOT_PASSWORD_HASH}" ]]; then
    printf 'root:%s\n' "${ROOT_PASSWORD_HASH}" | arch-chroot "${MNT}" chpasswd -e
  else
    arch-chroot "${MNT}" passwd -l root
    log WARN "no ROOT_PASSWORD_HASH provided: root is LOCKED (no interactive login on the installed system)"
  fi
}

apply_payload() {
  local tarball="${SHARE}/payload.tar"
  if [[ -f "${tarball}" ]]; then
    tar -xpf "${tarball}" -C "${MNT}" --numeric-owner
    log INFO "payload applied ($(tar -tf "${tarball}" | awk 'END {print NR}') entries)"
  else
    log INFO "no payload in this ISO"
  fi
}

install_local_repo() {
  if [[ ! -f "${LOCAL_REPO}/ipls-local.db" ]]; then
    return 0
  fi
  install -d -m 0755 "${MNT}${LOCAL_REPO}"
  cp -a -- "${LOCAL_REPO}/." "${MNT}${LOCAL_REPO}/"
  if ! grep -q '^\[ipls-local\]' "${MNT}/etc/pacman.conf"; then
    printf '\n[ipls-local]\nSigLevel = Optional TrustAll\nServer = file://%s\n' "${LOCAL_REPO}" >>"${MNT}/etc/pacman.conf"
  fi
}

enable_units() {
  local -a enable=(systemd-networkd.service systemd-resolved.service systemd-timesyncd.service)
  local -a more=() masked=()
  if [[ -f "${SHARE}/units.enable" ]]; then
    mapfile -t more < <(grep -Ev '^[[:space:]]*(#|$)' "${SHARE}/units.enable" || true)
    enable+=("${more[@]}")
  fi
  arch-chroot "${MNT}" systemctl enable "${enable[@]}"
  if [[ -f "${SHARE}/units.mask" ]]; then
    mapfile -t masked < <(grep -Ev '^[[:space:]]*(#|$)' "${SHARE}/units.mask" || true)
    if ((${#masked[@]} > 0)); then
      arch-chroot "${MNT}" systemctl mask "${masked[@]}"
    fi
  fi
}

build_initramfs() {
  arch-chroot "${MNT}" mkinitcpio -P
}

run_hooks() {
  local hook
  local -a hooks=("${HOOK_DIR}"/*.sh)
  for hook in "${hooks[@]}"; do
    log INFO "post-install hook: ${hook##*/}"
    env MNT="${MNT}" TARGET_DISK="${TARGET_DISK}" ARCHIVE_DATE="${ARCHIVE_DATE}" \
      bash "${hook}" || die "${E_INSTALL}" "hook failed: ${hook##*/}"
  done
}

install_bootloader() {
  local partuuid
  local -a initrds=()
  # -S (systemd mode) avoids the isolated PID namespace that makes bootctl >= 258
  # skip creating the UEFI NVRAM "Linux Boot Manager" entry.
  arch-chroot -S "${MNT}" bootctl --esp-path=/boot install

  partuuid="$(blkid -s PARTUUID -o value -- "${ROOT_PART}")"
  [[ -n "${partuuid}" ]] || die "${E_INSTALL}" "cannot read PARTUUID of ${ROOT_PART}"

  if ! grep -Eq '^HOOKS=.*[( ]microcode[ )]' "${MNT}/etc/mkinitcpio.conf"; then
    if [[ -f "${MNT}/boot/intel-ucode.img" ]]; then
      initrds+=("initrd  /intel-ucode.img")
    fi
    if [[ -f "${MNT}/boot/amd-ucode.img" ]]; then
      initrds+=("initrd  /amd-ucode.img")
    fi
  fi

  printf 'default arch.conf\ntimeout 3\n' >"${MNT}/boot/loader/loader.conf"
  {
    printf 'title   IPLS (%s)\n' "${KERNEL_PKG}"
    printf 'linux   /vmlinuz-%s\n' "${KERNEL_PKG}"
    if ((${#initrds[@]} > 0)); then
      printf '%s\n' "${initrds[@]}"
    fi
    printf 'initrd  /initramfs-%s.img\n' "${KERNEL_PKG}"
    printf 'options root=PARTUUID=%s rw\n' "${partuuid}"
  } >"${MNT}/boot/loader/entries/arch.conf"
}

write_marker() {
  {
    printf 'installed_utc=%s\n' "$(date -u +%FT%TZ)"
    printf 'archive_date=%s\n' "${ARCHIVE_DATE}"
    printf 'target_disk=%s\n' "${TARGET_DISK}"
    printf 'disk_model=%s\n' "$(disk_attr "${TARGET_DISK}" MODEL)"
    printf 'disk_serial=%s\n' "$(disk_attr "${TARGET_DISK}" SERIAL)"
    printf 'install_seconds=%s\n' "$((SECONDS - START_SECONDS))"
    printf 'packages=%s\n' "${PACKAGES[*]}"
    printf 'kernel_pkg=%s\n' "${KERNEL_PKG}"
    if [[ -f "${SHARE}/BUILD-INFO" ]]; then
      cat -- "${SHARE}/BUILD-INFO"
    fi
  } >"${MNT}/etc/ipls-installed"
}

# --- main ---------------------------------------------------------------------

main() {
  ((EUID == 0)) || die "${E_ENV}" "must run as root"
  mkdir -p -- "${LOG%/*}"
  exec > >(tee -a -- "${LOG}") 2>&1

  log INFO "IPLS installer starting"
  load_config
  configure_live_network
  check_platform

  if grep -Eq '(^| )ipls\.force=1( |$)' /proc/cmdline; then
    log WARN "ipls.force=1 on the kernel command line: skipping the already-installed guard"
  elif already_installed; then
    log INFO "a completed IPLS install already exists on this machine."
    log INFO "REMOVE THE USB STICK. Powering off in 30 s (boot with ipls.force=1 to reinstall)."
    sleep 30
    systemctl poweroff
    return 0
  fi

  wait_unit_settled pacman-init.service
  sync_clock
  wait_network || die "${E_NET}" "no network or snapshot unreachable (check cable, ${STATIC_IP}, gateway ${GATEWAY})"

  select_target_disk
  countdown
  partition_and_format
  install_base
  configure_system
  apply_payload
  install_local_repo
  build_initramfs
  install_bootloader
  enable_units
  run_hooks
  # Must come after the last arch-chroot call (arch-chroot bind-mounts resolv.conf).
  ln -sf ../run/systemd/resolve/stub-resolv.conf "${MNT}/etc/resolv.conf"
  write_marker

  log INFO "install finished in $((SECONDS - START_SECONDS))s"
  cp -- "${LOG}" "${MNT}/var/log/ipls-install.log"
  # Stop gpg-agent spawned by pacstrap -K so ${MNT} can unmounted cleanly.
  gpgconf --homedir "${MNT}/etc/pacman.d/gnupg" --kill all 2>/dev/null || true
  sync
  umount -R -- "${MNT}"
  log INFO "REMOVE THE USB STICK. Rebooting into the installed system in 20 s."
  sleep 20
  systemctl reboot
}

main "$@"