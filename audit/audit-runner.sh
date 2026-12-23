#!/usr/bin/env bash
# ==============================================================================
# Project : IPLS - ISIMA Purple Linux System
# Authors : Mateo Reymond (@TheMatako), Raphael Verginelli (@RaphaelVerginelli)
# License : GPL-3.0-or-later
# File    : audit/audit-runner.sh
# Purpose : Two-boot state machine driving audit.sh from systemd
# ==============================================================================
#
# State file /var/lib/baseline/state:
#   (absent)     boot 1: let first-boot work finish, mark "warm", reboot
#   warm         boot 2: wait for an idle system, run audit.sh, wait for USB
#   running      a previous audit crashed: mark "failed" and stop (no retry loop)
#   done|failed  nothing to do
#
# Exit codes: 0 ok | 2 bad config
set -Eeuo pipefail
shopt -s inherit_errexit nullglob
IFS=$'\n\t'
umask 077
export LC_ALL=C
PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin
readonly PATH

readonly STATE_DIR=/var/lib/baseline
readonly STATE_FILE="${STATE_DIR}/state"
readonly CONF=/etc/baseline/audit.conf
readonly LIBDIR=/usr/local/lib/baseline
readonly OUT_ROOT=/var/log/baseline-audit
readonly UNIT=baseline-audit.service
readonly USB_LABELS_TEXT='IPLS_RESULTS, BLRESULTS, or the Ventoy stick'
readonly USB_WAIT_S=7200

log() {
  local IFS=' '
  printf '%s [runner] %s\n' "$(date -u +%T)" "$*"
}

# Log and also print on tty1 so status is visible at the login prompt.
say() {
  local IFS=' '
  log "$*"
  printf '%s\n' "$*" 2>/dev/null >/dev/tty1 || true
}

set_state() {
  mkdir -p -- "${STATE_DIR}"
  printf '%s\n' "$1" >"${STATE_FILE}.tmp"
  mv -f -- "${STATE_FILE}.tmp" "${STATE_FILE}"
  sync
}

get_state() {
  if [[ -r "${STATE_FILE}" ]]; then
    local s
    IFS= read -r s <"${STATE_FILE}" || true
    printf '%s\n' "${s:-fresh}"
  else
    printf 'fresh\n'
  fi
}

wait_boot_finished() {
  systemctl is-system-running --wait >/dev/null 2>&1 || true
}

wait_for_usb_copy() {
  local waited=0
  say "AUDIT DONE. Results: ${OUT_ROOT}/ (tarball path in ${OUT_ROOT}/LATEST)"
  say "Plug a USB stick labelled ${USB_LABELS_TEXT} now; it is detected and the copy is verified."
  while ((waited < USB_WAIT_S)); do
    if "${LIBDIR}/audit.sh" --copy-to-usb 2>/dev/null; then
      say "AUDIT: results copied and verified. You can unplug the stick."
      return 0
    fi
    sleep 5
    waited=$((waited + 5))
  done
  say "AUDIT: no result stick after ${USB_WAIT_S}s. Results remain in ${OUT_ROOT}/."
  return 0
}

main() {
  local state rc=0
  [[ -r "${CONF}" ]] || {
    log "missing ${CONF}"
    exit 2
  }
  # shellcheck disable=SC1090
  source "${CONF}"
  : "${AUDIT_LABEL:?}" "${SETTLE_S:?}"

  state="$(get_state)"
  log "state: ${state}"

  case "${state}" in
    fresh)
      wait_boot_finished
      sleep 30
      set_state warm
      say "AUDIT: warm-up boot complete, rebooting for the measured boot"
      systemctl reboot
      ;;
    warm)
      wait_boot_finished
      log "boot finished, settling ${SETTLE_S}s so the system is idle"
      sleep "${SETTLE_S}"
      set_state running
      if "${LIBDIR}/audit.sh" --label "${AUDIT_LABEL}"; then
        set_state 'done'
      else
        rc=$?
        set_state failed
        say "AUDIT: audit.sh exited with ${rc}, partial results kept"
      fi
      systemctl disable "${UNIT}" || true
      wait_for_usb_copy
      ;;
    running)
      set_state failed
      systemctl disable "${UNIT}" || true
      say "AUDIT: a previous run did not finish; not retrying. See ${OUT_ROOT}"
      ;;
    *)
      systemctl disable "${UNIT}" || true
      log "nothing to do (state ${state})"
      ;;
  esac
}

main "$@"