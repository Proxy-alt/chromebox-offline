#!/bin/bash
#
# Ensures fullrom/ is populated from fullrom.tar.zst, the compressed archive
# of current UEFI Full ROM images (see .github/workflows/sync-fullrom.yml and
# the "fullrom-archive" GitHub Release). Safe to run every time
# firmware-util.sh starts: it no-ops if fullrom/ is already up to date with
# the local archive.
#
# Usage: ./setup.sh
#

set -euo pipefail

script_dir="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
cd "$script_dir"

archive="fullrom.tar.zst"
target="fullrom"
marker="${target}/.archive-checksum"
fallback_url="https://github.com/Proxy-alt/chromebox-offline/releases/download/fullrom-archive/fullrom.tar.zst"

checksum_of() {
    sha256sum "$1" 2>/dev/null | cut -d' ' -f1
}

if [[ ! -f "$archive" ]]; then
    echo "No local $archive found; attempting to fetch it (requires network)..."
    if ! curl -fsSL --connect-timeout 10 --max-time 300 -o "${archive}.partial" "$fallback_url"; then
        rm -f "${archive}.partial"
        echo "Could not fetch $archive from $fallback_url and no local copy exists." >&2
        echo "If you're air-gapped, use the release payload that already bundles $archive." >&2
        exit 1
    fi
    mv "${archive}.partial" "$archive"
fi

current_checksum="$(checksum_of "$archive")"

if [[ -d "$target" && -f "$marker" && "$(cat "$marker" 2>/dev/null || true)" == "$current_checksum" ]]; then
    echo "fullrom/ is already up to date ($(find "$target" -maxdepth 1 -name '*.rom' | wc -l | tr -d ' ') ROM(s)); nothing to do."
    exit 0
fi

echo "Extracting $archive to $target/ ..."
rm -rf "$target"
mkdir -p "$target"
zstd -dc --long=30 "$archive" | tar -C "$target" -xf -
echo "$current_checksum" > "$marker"

echo "Done: $(find "$target" -maxdepth 1 -name '*.rom' | wc -l | tr -d ' ') ROM(s) extracted to $target/."
