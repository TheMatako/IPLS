#!/usr/bin/env bash
# ==============================================================================
# Project : IPLS - ISIMA Purple Linux System
# Authors : Mateo Reymond (@TheMatako), Raphael Verginelli (@RaphaelVerginelli)
# License : GPL-3.0-or-later
# File    : audit/50-audit.sh
# Purpose : Post-install hook arming the two-boot baseline audit on the target
# ==============================================================================
#
# Copy the audit scripts and systemd unit into the newly installed system and
# enable baseline-audit.service. Shipped ONLY by audit-variant ISOs.
# Environment (exported by install.sh): MNT, ARCHIVE_DATE.
set -Eeuo pipefail
shopt -s inherit_errexit nullglob
IFS=$'\n\t'
umask 022
export LC_ALL=C
PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin
readonly PATH

: "${MNT:?MNT must be set by install.sh}"
: "${ARCHIVE_DATE:?ARCHIVE_DATE must be set by install.sh}"
readonly SRC=/usr/local/lib/baseline

install -d -m 0755 "${MNT}${SRC}" "${MNT}/var/lib/baseline"
install -d -m 0700 "${MNT}/etc/baseline"
install -m 0755 "${SRC}/audit.sh" "${SRC}/audit-runner.sh" "${MNT}${SRC}/"
install -m 0644 "${SRC}/baseline-audit.service" "${MNT}/etc/systemd/system/baseline-audit.service"

(
  umask 077
  cat >"${MNT}/etc/baseline/audit.conf" <<CONF
AUDIT_LABEL=baseline
SETTLE_S=90
ARCHIVE_DATE=${ARCHIVE_DATE}
CONF
)

arch-chroot "${MNT}" systemctl enable baseline-audit.service