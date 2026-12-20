#!/usr/bin/env bash
# ==============================================================================
# Project : IPLS - ISIMA Purple Linux System
# Authors : Mateo Reymond (@TheMatako), Raphael Verginelli (@RaphaelVerginelli)
# License : GPL-3.0-or-later
# File    : tools/assemble-profile.sh
# Purpose : Assemble the Archiso build profile, payload.tar, and optional overlays
# ==============================================================================
set -Eeuo pipefail
shopt -s inherit_errexit nullglob
IFS=$'\n\t'
umask 022
export LC_ALL=C
PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin
readonly PATH

readonly E_USAGE=2 E_REPO=3

REPO_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
readonly REPO_ROOT

VARIANT=""
OUT=""
KERNEL_REPO=""
ALLOW_NO_KERNEL=0
STAGE=""

log() {
  local IFS=' '
  printf '[assemble] %s\n' "$*" >&2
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
  if [[ -n "${STAGE}" && -d "${STAGE}" ]]; then
    rm -rf -- "${STAGE}"
  fi
  exit "${rc}"
}
trap 'log "ERROR line ${LINENO}: ${BASH_COMMAND}"' ERR
trap cleanup EXIT

usage() {
  cat >&2 <<'EOF'
Usage: assemble-profile.sh --variant audit|release --out DIR
                           (--kernel-repo DIR | --allow-no-kernel)

Merge archiso/ (base profile + installer), payload/ (installed system config),
the optional kernel repository, and (for the audit variant only) audit/stage.sh
into a single profile directory ready for mkarchiso.

Environment:
  IPLS_VERSION       Version string recorded in BUILD-INFO (default: "dev")
  SOURCE_DATE_EPOCH  Build timestamp (default: last git commit timestamp)

Exit codes: 0 ok | 2 usage | 3 inconsistent repository or output
EOF
}

parse_args() {
  while (($# > 0)); do
    case "$1" in
      --variant)
        (($# >= 2)) || die "${E_USAGE}" "--variant needs a value"
        VARIANT="$2"
        shift 2
        ;;
      --out)
        (($# >= 2)) || die "${E_USAGE}" "--out needs a value"
        OUT="$2"
        shift 2
        ;;
      --kernel-repo)
        (($# >= 2)) || die "${E_USAGE}" "--kernel-repo needs a value"
        KERNEL_REPO="$2"
        shift 2
        ;;
      --allow-no-kernel)
        ALLOW_NO_KERNEL=1
        shift
        ;;
      -h | --help)
        usage
        exit 0
        ;;
      *) die "${E_USAGE}" "unknown argument: $1" ;;
    esac
  done
  [[ "${VARIANT}" == audit || "${VARIANT}" == release ]] || die "${E_USAGE}" "--variant must be audit or release"
  [[ -n "${OUT}" ]] || die "${E_USAGE}" "--out is required"
  if [[ -z "${KERNEL_REPO}" ]] && ((!ALLOW_NO_KERNEL)); then
    die "${E_USAGE}" "give --kernel-repo DIR, or --allow-no-kernel for a development ISO"
  fi
}

# Build payload.tar from payload/, applying modes listed in payload/MODES
# (git does not preserve arbitrary POSIX modes; one "MODE /absolute/path" per line).
build_payload() {
  local share="$1" mode path f
  STAGE="$(mktemp -d)"
  cp -a -- "${REPO_ROOT}/payload/." "${STAGE}/"
  rm -f -- "${STAGE}/README.md" "${STAGE}/MODES" "${STAGE}/units.enable" "${STAGE}/units.mask"

  if [[ -f "${REPO_ROOT}/payload/MODES" ]]; then
    while IFS=' ' read -r mode path || [[ -n "${mode}" ]]; do
      [[ -z "${mode}" || "${mode}" == \#* ]] && continue
      [[ "${mode}" =~ ^[0-7]{3,4}$ ]] || die "${E_REPO}" "payload/MODES: bad mode '${mode}'"
      [[ "${path}" == /* ]] || die "${E_REPO}" "payload/MODES: path must be absolute: '${path}'"
      [[ -e "${STAGE}${path}" ]] || die "${E_REPO}" "payload/MODES: no such file in payload/: ${path}"
      chmod "${mode}" -- "${STAGE}${path}"
    done <"${REPO_ROOT}/payload/MODES"
  fi

  tar --sort=name --owner=0 --group=0 --numeric-owner \
    --mtime="@${SOURCE_DATE_EPOCH}" -cf "${share}/payload.tar" -C "${STAGE}" .
  for f in units.enable units.mask; do
    if [[ -f "${REPO_ROOT}/payload/${f}" ]]; then
      install -m 0644 "${REPO_ROOT}/payload/${f}" "${share}/${f}"
    fi
  done
}

# Set ISO label/name and mark embedded helper scripts executable in the live system.
patch_profiledef() {
  local profile="$1" airoot="$2" name f
  [[ -f "${profile}/profiledef.sh" ]] || die "${E_REPO}" "archiso/profiledef.sh is missing"
  grep -q '^iso_label=' "${profile}/profiledef.sh" || die "${E_REPO}" "profiledef.sh has no iso_label= line"
  grep -q '^iso_name=' "${profile}/profiledef.sh" || die "${E_REPO}" "profiledef.sh has no iso_name= line"

  # install.sh locates the live medium by this volume label.
  sed -i -E 's/^iso_label=.*/iso_label="IPLS_ISO"/' "${profile}/profiledef.sh"
  if [[ "${VARIANT}" == audit ]]; then
    name="$(sed -n -E 's/^iso_name="?([^"]*)"?$/\1/p' "${profile}/profiledef.sh" | sed -n '1p')"
    [[ -n "${name}" ]] || die "${E_REPO}" "cannot read iso_name from profiledef.sh"
    sed -i -E "s/^iso_name=.*/iso_name=\"${name}-audit\"/" "${profile}/profiledef.sh"
  fi

  if [[ -d "${airoot}/usr/local/lib" ]]; then
    {
      printf '\nfile_permissions+=(\n'
      while IFS= read -r f; do
        printf '  ["%s"]="0:0:755"\n' "${f#"${airoot}"}"
      done < <(find "${airoot}/usr/local/lib" -type f -name '*.sh' | sort)
      printf ')\n'
    } >>"${profile}/profiledef.sh"
  fi
}

main() {
  local profile airoot share commit
  parse_args "$@"
  : "${IPLS_VERSION:=dev}"
  if [[ -z "${SOURCE_DATE_EPOCH:-}" ]]; then
    SOURCE_DATE_EPOCH="$(git -C "${REPO_ROOT}" log -1 --format=%ct 2>/dev/null || date +%s)"
  fi
  export SOURCE_DATE_EPOCH

  [[ -d "${REPO_ROOT}/archiso" ]] || die "${E_REPO}" "archiso/ directory missing"
  [[ ! -e "${OUT}" ]] || die "${E_REPO}" "output already exists: ${OUT}"
  profile="${OUT}"
  airoot="${profile}/airootfs"
  share="${airoot}/usr/local/share/ipls"

  mkdir -p -- "$(dirname -- "${OUT}")"
  cp -a -- "${REPO_ROOT}/archiso" "${profile}"
  install -d -m 0755 "${share}"

  build_payload "${share}"

  if [[ -n "${KERNEL_REPO}" ]]; then
    [[ -f "${KERNEL_REPO}/ipls-local.db" ]] || die "${E_REPO}" "${KERNEL_REPO}/ipls-local.db not found"
    compgen -G "${KERNEL_REPO}/*.pkg.tar.*" >/dev/null || die "${E_REPO}" "no package in ${KERNEL_REPO}"
    install -d -m 0755 "${share}/repo"
    cp -a -- "${KERNEL_REPO}/." "${share}/repo/"
  else
    log "WARNING: development ISO without the custom kernel (installer falls back to stock linux)"
  fi

  # Symlinks do not survive every checkout/artifact path: create them at build time.
  install -d -m 0755 "${airoot}/etc/systemd/system/multi-user.target.wants"
  ln -sf ../ipls-install.service "${airoot}/etc/systemd/system/multi-user.target.wants/ipls-install.service"

  if [[ "${VARIANT}" == audit ]]; then
    [[ -x "${REPO_ROOT}/audit/stage.sh" ]] || die "${E_REPO}" "audit/stage.sh missing or not executable"
    "${REPO_ROOT}/audit/stage.sh" "${airoot}"
  elif grep -rqE 'baseline-audit|usr/local/lib/baseline' "${profile}"; then
    die "${E_REPO}" "audit traces found in a release variant: $(grep -rlE 'baseline-audit|usr/local/lib/baseline' "${profile}" | head -n 3 | tr '\n' ' ')"
  fi

  commit="$(git -C "${REPO_ROOT}" rev-parse HEAD 2>/dev/null || echo unknown)"
  {
    printf 'variant=%s\n' "${VARIANT}"
    printf 'version=%s\n' "${IPLS_VERSION}"
    printf 'commit=%s\n' "${commit}"
    printf 'source_date_epoch=%s\n' "${SOURCE_DATE_EPOCH}"
  } >"${share}/BUILD-INFO"

  patch_profiledef "${profile}" "${airoot}"
  log "profile ready in ${OUT} (variant=${VARIANT}, version=${IPLS_VERSION})"
}

main "$@"