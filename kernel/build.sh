#!/usr/bin/env bash
# ==============================================================================
# Project : IPLS - ISIMA Purple Linux System
# Authors : Mateo Reymond (@TheMatako), Raphael Verginelli (@RaphaelVerginelli)
# License : GPL-3.0-or-later
# File    : kernel/build.sh
# Purpose : Build the custom kernel package and create a local pacman repository
# ==============================================================================
#
# Run makepkg on kernel/PKGBUILD, then populate kernel/out/repo/ with the built
# packages and regular ipls-local.db / ipls-local.files archives (no symlinks:
# CI artifacts and Git do not preserve them reliably).
# Run as a NON-root user on Arch Linux (makepkg --syncdeps needs sudo).
# Exit codes: 0 ok | 2 usage/env | 3 build failure
set -Eeuo pipefail
shopt -s inherit_errexit nullglob
IFS=$'\n\t'
umask 022
export LC_ALL=C
PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin
readonly PATH

readonly E_ENV=2 E_BUILD=3
readonly REPO_NAME=ipls-local

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
readonly SCRIPT_DIR

log() {
  local IFS=' '
  printf '[kernel] %s\n' "$*" >&2
}

die() {
  local IFS=' ' code="$1"
  shift
  log "ERROR: $*"
  exit "${code}"
}
trap 'log "ERROR line ${LINENO}: ${BASH_COMMAND}"' ERR

main() {
  local f out
  local -a built=() pkgs=()
  ((EUID != 0)) || die "${E_ENV}" "run as a non-root user (makepkg refuses root)"
  [[ -f "${SCRIPT_DIR}/PKGBUILD" ]] || die "${E_ENV}" "kernel/PKGBUILD not found"
  command -v repo-add >/dev/null || die "${E_ENV}" "repo-add missing (pacman package)"

  cd -- "${SCRIPT_DIR}"
  out="${SCRIPT_DIR}/out"
  rm -rf -- "${out}"
  mkdir -p -- "${out}/pkgs" "${out}/repo"

  log "makepkg (MAKEFLAGS='${MAKEFLAGS:-}')"
  PKGDEST="${out}/pkgs" makepkg --syncdeps --noconfirm --cleanbuild --nocheck ||
    die "${E_BUILD}" "makepkg failed"

  for f in "${out}"/pkgs/*.pkg.tar.*; do
    [[ "${f}" == *.sig ]] && continue
    built+=("${f}")
  done
  ((${#built[@]} > 0)) || die "${E_BUILD}" "no package produced"
  cp -- "${built[@]}" "${out}/repo/"
  pkgs=("${out}"/repo/*.pkg.tar.*)
  repo-add "${out}/repo/${REPO_NAME}.db.tar.zst" "${pkgs[@]}"

  # repo-add creates .db/.files as symlinks to the .tar.zst archives. Replace
  # them with regular files (pacman accepts regular archives under these names).
  rm -f -- "${out}/repo/${REPO_NAME}.db" "${out}/repo/${REPO_NAME}.files"
  mv -- "${out}/repo/${REPO_NAME}.db.tar.zst" "${out}/repo/${REPO_NAME}.db"
  mv -- "${out}/repo/${REPO_NAME}.files.tar.zst" "${out}/repo/${REPO_NAME}.files"
  rm -f -- "${out}/repo/"*.old
  log "repository ready: ${out}/repo ($(du -sh -- "${out}/repo" | awk '{print $1}'))"
}

main "$@"