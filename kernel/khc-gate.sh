#!/usr/bin/env bash
# ==============================================================================
# Project : IPLS - ISIMA Purple Linux System
# Authors : Mateo Reymond (@TheMatako), Raphael Verginelli (@RaphaelVerginelli)
# License : GPL-3.0-or-later
# File    : kernel/khc-gate.sh
# Purpose : Fail CI if any kernel-hardening-checker FAIL is not in khc-accepted.txt
# ==============================================================================
#
# Run kernel-hardening-checker (pinned commit) against a kernel .config and
# verify that every FAIL matches a documented entry in khc-accepted.txt.
# Exit codes: 0 gate passed | 1 unaccepted FAIL | 2 usage | 3 tool failure
set -Eeuo pipefail
shopt -s inherit_errexit nullglob
IFS=$'\n\t'
umask 077
export LC_ALL=C
PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin
readonly PATH

readonly E_FAIL=1 E_USAGE=2 E_TOOL=3
# Same pinned commit as the audit (bump deliberately, in its own commit).
readonly KHC_COMMIT=b2acfd4f8fba4e91996224b29c992cf83be30904
readonly KHC_URL="https://codeload.github.com/a13xp0p0v/kernel-hardening-checker/tar.gz/${KHC_COMMIT}"

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
readonly SCRIPT_DIR
CONFIG=""
CMDLINE=""
SYSCTL=""
ACCEPTED="${SCRIPT_DIR}/khc-accepted.txt"
WORK=""

log() {
  local IFS=' '
  printf '[khc-gate] %s\n' "$*" >&2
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
  if [[ -n "${WORK}" && -d "${WORK}" ]]; then
    rm -rf -- "${WORK}"
  fi
  exit "${rc}"
}
trap 'log "ERROR line ${LINENO}: ${BASH_COMMAND}"' ERR
trap cleanup EXIT

usage() {
  cat >&2 <<'EOF'
Usage: khc-gate.sh --config FILE [--cmdline FILE] [--sysctl FILE] [--accepted FILE]

Run kernel-hardening-checker (pinned commit) on a kernel .config and fail if any
FAIL row is missing from the decision register (default: kernel/khc-accepted.txt).

Exit codes: 0 gate passed | 1 unaccepted FAIL | 2 usage | 3 tool failure
EOF
}

parse_args() {
  while (($# > 0)); do
    case "$1" in
      --config)
        (($# >= 2)) || die "${E_USAGE}" "--config needs a value"
        CONFIG="$2"
        shift 2
        ;;
      --cmdline)
        (($# >= 2)) || die "${E_USAGE}" "--cmdline needs a value"
        CMDLINE="$2"
        shift 2
        ;;
      --sysctl)
        (($# >= 2)) || die "${E_USAGE}" "--sysctl needs a value"
        SYSCTL="$2"
        shift 2
        ;;
      --accepted)
        (($# >= 2)) || die "${E_USAGE}" "--accepted needs a value"
        ACCEPTED="$2"
        shift 2
        ;;
      -h | --help)
        usage
        exit 0
        ;;
      *) die "${E_USAGE}" "unknown argument: $1" ;;
    esac
  done
  [[ -f "${CONFIG}" ]] || die "${E_USAGE}" "--config FILE is required"
  [[ -z "${CMDLINE}" || -f "${CMDLINE}" ]] || die "${E_USAGE}" "--cmdline file not found: ${CMDLINE}"
  [[ -z "${SYSCTL}" || -f "${SYSCTL}" ]] || die "${E_USAGE}" "--sysctl file not found: ${SYSCTL}"
  [[ -f "${ACCEPTED}" ]] || die "${E_USAGE}" "accepted list not found: ${ACCEPTED}"
}

# Print the names of FAIL rows from a kernel-hardening-checker report.
failing_names() {
  awk -F'|' 'NF >= 4 && $NF ~ /^[[:space:]]*FAIL/ {gsub(/^[[:space:]]+|[[:space:]]+$/, "", $1); print $1}' "$1" | sort -u
}

# Print names from the accepted file (first token, comments and CR stripped).
accepted_names() {
  awk '{sub(/\r$/, "")} !/^[[:space:]]*(#|$)/ {print $1}' "$1" | sort -u
}

main() {
  local report fails accepted unaccepted stale ok nfail tool
  local -a args=()
  parse_args "$@"

  for tool in curl tar python3 comm; do
    command -v "${tool}" >/dev/null || die "${E_TOOL}" "missing required tool: ${tool}"
  done

  WORK="$(mktemp -d)"
  curl -fsSL --max-time 120 -o "${WORK}/khc.tgz" -- "${KHC_URL}" ||
    die "${E_TOOL}" "cannot download kernel-hardening-checker"
  tar -xzf "${WORK}/khc.tgz" -C "${WORK}" --strip-components=1

  args=(-c "${CONFIG}")
  if [[ -n "${CMDLINE}" ]]; then args+=(-l "${CMDLINE}"); fi
  if [[ -n "${SYSCTL}" ]]; then args+=(-s "${SYSCTL}"); fi
  report="${WORK}/report.txt"
  PYTHONPATH="${WORK}" python3 "${WORK}/bin/kernel-hardening-checker" "${args[@]}" >"${report}" ||
    die "${E_TOOL}" "kernel-hardening-checker failed"

  fails="${WORK}/fails.txt"
  accepted="${WORK}/accepted.txt"
  failing_names "${report}" >"${fails}"
  accepted_names "${ACCEPTED}" >"${accepted}"
  unaccepted="$(comm -23 "${fails}" "${accepted}")"
  stale="$(comm -13 "${fails}" "${accepted}")"
  nfail="$(awk 'END {print NR}' "${fails}")"
  ok="$(grep -E "finished" "${report}" | tail -n 1 || true)"
  log "${ok:-no summary line}"
  log "FAIL total: ${nfail}; accepted: $(awk 'END {print NR}' "${accepted}")"

  if [[ -n "${stale}" ]]; then
    log "WARNING: accepted but no longer failing (remove from ${ACCEPTED##*/}):"
    awk '{print "  " $0}' <<<"${stale}" >&2
  fi
  if [[ -n "${unaccepted}" ]]; then
    log "UNACCEPTED FAIL (fix the config or document the decision in ${ACCEPTED##*/}):"
    awk '{print "  " $0}' <<<"${unaccepted}" >&2
    exit "${E_FAIL}"
  fi
  log "gate passed"
}

main "$@"