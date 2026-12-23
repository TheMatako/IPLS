#!/usr/bin/env bash
# ==============================================================================
# Project : IPLS - ISIMA Purple Linux System
# Authors : Mateo Reymond (@TheMatako), Raphael Verginelli (@RaphaelVerginelli)
# License : GPL-3.0-or-later
# File    : audit/stage.sh
# Purpose : Stage audit scripts and post-install hook into an Archiso airootfs
# ==============================================================================
#
# Invoked by tools/assemble-profile.sh when --variant audit is selected.
# Usage: stage.sh AIROOTFS_DIR
# Exit codes: 0 ok | 2 usage
set -Eeuo pipefail
shopt -s inherit_errexit nullglob
IFS=$'\n\t'
umask 022
export LC_ALL=C
PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin
readonly PATH

readonly E_USAGE=2
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
readonly SCRIPT_DIR

main() {
  local airoot
  if (($# != 1)) || [[ ! -d "$1" ]]; then
    printf '[audit-stage] ERROR: usage: stage.sh AIROOTFS_DIR\n' >&2
    exit "${E_USAGE}"
  fi
  airoot="$1"

  install -d -m 0755 \
    "${airoot}/usr/local/lib/ipls/hooks.d/post-install.d" \
    "${airoot}/usr/local/lib/baseline"

  install -m 0755 "${SCRIPT_DIR}/50-audit.sh" \
    "${airoot}/usr/local/lib/ipls/hooks.d/post-install.d/50-audit.sh"
  install -m 0755 "${SCRIPT_DIR}/audit.sh" "${SCRIPT_DIR}/audit-runner.sh" \
    "${airoot}/usr/local/lib/baseline/"
  install -m 0644 "${SCRIPT_DIR}/baseline-audit.service" \
    "${airoot}/usr/local/lib/baseline/baseline-audit.service"
}

main "$@"