#!/usr/bin/env bash
#
# Checks that the payload is complete: everything the scripts can ask for is
# present and matches its checksum. Fails when an upstream change to sources.sh
# no longer fits the adapted scripts.
#
# Usage: scripts/check.sh

set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.." || exit 1

fail=0
problem() { echo "check: $*" >&2; fail=1; }

# shellcheck source=/dev/null
script_dir="$PWD" source ./offline.sh

for f in *.sh scripts/*.sh; do
    bash -n "$f" || problem "syntax error in $f"
done

# shellcheck source=/dev/null
source ./sources.sh || problem "cannot load sources.sh"

# every variable the scripts read from sources.sh is set
for var in $(grep -ohE '\$\{?(seabios|rwl_altfw|touchpad)_[a-z0-9_]+' firmware.sh functions.sh \
    | tr -d '${' | sort -u); do
    [[ -n "${!var:-}" ]] || problem "\$$var is used but sources.sh does not set it"
done

need() { verify_file "$1" || problem "missing or corrupt: $1"; }

for var in ${!seabios_@} ${!rwl_altfw_@}; do need "rwl/${!var}"; done
need "touchpad/${touchpad_eve_fw:-unset}"
need "touchpad/${touchpad_eve_fw_stock:-unset}"
need cbfs/bootorder.usb
for tool in $(grep -ohE '[A-Za-z0-9_-]+\.tar\.gz' functions.sh | sort -u); do need "utils/$tool"; done

grep -q '^DEVICE_DB=(' device-db.sh || problem "device-db.sh has no DEVICE_DB"

[[ "$fail" -eq 0 ]] && echo "check: ok"
exit "$fail"
