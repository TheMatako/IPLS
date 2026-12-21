#!/usr/bin/env bash
# ==============================================================================
# Project : IPLS - ISIMA Purple Linux System
# Authors : Mateo Reymond (@TheMatako), Raphael Verginelli (@RaphaelVerginelli)
# License : GPL-3.0-or-later
# File    : tools/check-audit-isolation.sh
# Purpose : Fail CI if audit-specific markers leak outside the audit boundary
# ==============================================================================
#
# Guarantee that deleting audit/ and .github/workflows/audit-iso.yml removes
# the whole audit feature and leaves a clean, working repository.
# Exit codes: 0 isolated | 1 leak found
set -Eeuo pipefail
shopt -s inherit_errexit nullglob
IFS=$'\n\t'
export LC_ALL=C
PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin
readonly PATH

REPO_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
readonly REPO_ROOT

# Audit-specific markers (not the generic word "audit").
readonly PATTERN='baseline-audit|usr/local/lib/baseline|50-audit|audit-iso\.yml'

# Files allowed to mention them: the audit tree itself and the glue that selects it.
readonly -a ALLOWED=(
  'audit/*'
  '.github/workflows/audit-iso.yml'
  '.github/workflows/_build-iso.yml'
  '.github/workflows/README.md'
  'tools/assemble-profile.sh'
  'tools/check-audit-isolation.sh'
  'README.md'
  'docs/*'
)

cd -- "${REPO_ROOT}"
leaks=0
while IFS= read -r f; do
  skip=0
  for a in "${ALLOWED[@]}"; do
    # Allow-list entries are intentional glob patterns.
    # shellcheck disable=SC2254
    case "${f}" in
      ${a}) skip=1 ;;
    esac
  done
  if ((skip)); then
    continue
  fi

  # Skip symlinks (e.g. Archiso systemd *.wants links) and non-regular files.
  [[ -f "${f}" && ! -L "${f}" ]] || continue

  if grep -qE "${PATTERN}" -- "${f}"; then
    printf 'LEAK: %s mentions audit internals\n' "${f}" >&2
    leaks=1
  fi
done < <(if git rev-parse --git-dir >/dev/null 2>&1; then git ls-files; else find . -type f -not -path './.git/*' | sed 's|^\./||'; fi)

if ((leaks)); then
  exit 1
fi
printf 'audit isolation OK\n'