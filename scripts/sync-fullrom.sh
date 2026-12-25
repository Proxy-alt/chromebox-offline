#!/usr/bin/env bash
#
# Brings a directory of Full ROM images up to date with upstream, verifies every
# image against upstream's SHA-1, and records their SHA-256 sums for the device
# to check before flashing. Packs the result into an archive if anything changed.
#
# Usage: scripts/sync-fullrom.sh <rom dir> <archive to write>
# <rom dir> holds the previously published set (may be empty). No archive is
# written when nothing changed.

set -euo pipefail
shopt -s nullglob

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
roms="$(cd "$1" && pwd)"
out="$2"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

die() { echo "fullrom: $*" >&2; exit 1; }
# Own retry loop: with --retry some curl builds exit 0 after the last attempt fails.
get() {
    local try
    for try in 1 2 3; do
        curl -fsSL --connect-timeout 15 --max-time 600 -o "$2" "$1" && return 0
        sleep "$try"
    done
    return 1
}
sha_ok() { [[ -f "$1" && "$("$2" "$1" | cut -d' ' -f1)" == "$3" ]]; }

bash "$repo/download-fullrom.sh" --all --dry-run --outdir "$work/unused" > "$work/list"
urls="$(grep -E '^(https|file)://' "$work/list")" || die "no ROM URLs resolved"

touch "$roms/SHA256SUMS"
cp "$roms/SHA256SUMS" "$work/previous"
: > "$work/sums"
verified=0 failed=0

for url in $urls; do
    file="${url##*/}"
    board="${file#coreboot_edk2-}"
    board="${board%-mrchromebox_*}"

    want=""
    get "$url.sha1" "$work/sha1" && want="$(awk 'NR == 1 { print $1 }' "$work/sha1")"
    if [[ ! "$want" =~ ^[0-9a-f]{40}$ ]]; then
        echo "::warning::no published checksum for $file"
        failed=$((failed + 1))
        continue
    fi

    if ! sha_ok "$roms/$file" sha1sum "$want"; then
        if ! get "$url" "$work/rom" || ! sha_ok "$work/rom" sha1sum "$want"; then
            echo "::warning::download or verification failed for $file"
            failed=$((failed + 1))
            continue
        fi
        rm -f "$roms"/coreboot_edk2-"$board"-mrchromebox_*.rom
        mv "$work/rom" "$roms/$file"
        echo "fullrom: updated $file"
    fi
    (cd "$roms" && sha256sum "$file") >> "$work/sums"
    verified=$((verified + 1))
done

echo "fullrom: $verified verified, $failed failed"
[[ "$verified" -gt 0 ]] || die "nothing could be verified"

# Keep older images that were verified on an earlier run (their board has no
# current download); remove anything that has no trustworthy checksum.
for path in "$roms"/*.rom; do
    file="${path##*/}"
    grep -qxF "$file" <<<"$(awk '{ print $2 }' "$work/sums")" && continue
    want="$(awk -v f="$file" '$2 == f { print $1 }' "$work/previous")"
    if [[ -n "$want" ]] && sha_ok "$path" sha256sum "$want"; then
        echo "$want  $file" >> "$work/sums"
    else
        echo "::warning::removing unverifiable $file"
        rm "$path"
    fi
done

sort -k2 "$work/sums" > "$roms/SHA256SUMS"
if cmp -s "$roms/SHA256SUMS" "$work/previous"; then
    echo "fullrom: no change"
    exit 0
fi
# the index goes first so reading it doesn't depend on the images after it
(cd "$roms" && tar -cf - ./SHA256SUMS ./*.rom) | zstd -q -19 --long=30 -T0 -f -o "$out"
echo "fullrom: wrote $out"
