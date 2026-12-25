#!/bin/bash
#
# Makes sure fullrom.tar.zst, the archive of current UEFI Full ROM images, is
# present (see the "fullrom-archive" GitHub Release). Nothing is unpacked here:
# firmware-util.sh extracts and verifies the one ROM a device needs.
#
# Usage: ./setup.sh
#

set -euo pipefail

script_dir="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
cd "$script_dir"

archive="fullrom.tar.zst"
url="https://github.com/Proxy-alt/chromebox-offline/releases/download/fullrom-archive/fullrom.tar.zst"

[[ -f "$archive" ]] && exit 0

echo "No local $archive found; attempting to fetch it (requires network)..."
if ! curl -fsSL --connect-timeout 10 --max-time 1800 -o "${archive}.partial" "$url" \
    || ! zstd -t --long=30 "${archive}.partial"; then
    rm -f "${archive}.partial"
    echo "Could not fetch $archive from $url and no local copy exists." >&2
    echo "If you're air-gapped, use the release payload that already bundles $archive." >&2
    exit 1
fi
mv "${archive}.partial" "$archive"
