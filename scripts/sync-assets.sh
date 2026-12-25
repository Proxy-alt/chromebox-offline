#!/usr/bin/env bash
#
# Mirrors MrChromebox's metadata scripts and binaries (everything except the
# Full ROMs, see sync-fullrom.sh). Downloads go into a staging copy of the
# repository which must pass check.sh; only then is the working tree updated.
#
# Usage: scripts/sync-assets.sh
# FILES_BASE and SCRIPTS_BASE override the upstream locations (used by tests).

set -euo pipefail

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
files_base="${FILES_BASE:-https://www.mrchromebox.tech/files}"
scripts_base="${SCRIPTS_BASE:-https://raw.githubusercontent.com/MrChromebox/scripts/main}"

stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT

die() { echo "sync: $*" >&2; exit 1; }
# -f so that an HTTP error page is never saved as a script or binary.
# Own retry loop: with --retry some curl builds exit 0 after the last attempt fails.
fetch() {
    local try
    for try in 1 2 3; do
        curl -fsSL --connect-timeout 15 --max-time 600 -o "$2" "$1" && return 0
        sleep "$try"
    done
    die "download failed: $1"
}

# fetch_checked <url> <destination> <md5|sha1>: keep the local file if it already
# matches upstream's published checksum, otherwise download it and verify.
fetch_checked() {
    local url="$1" dest="$2" algo="$3" want
    fetch "$url.$algo" "$stage/.sum"
    want="$(awk 'NR == 1 { print $1 }' "$stage/.sum")"
    rm "$stage/.sum"
    [[ "$want" =~ ^[0-9a-f]{32,40}$ ]] || die "bad checksum file: $url.$algo"
    if [[ -f "$dest" && "$("${algo}sum" "$dest" | cut -d' ' -f1)" == "$want" ]]; then
        return 0
    fi
    fetch "$url" "$dest"
    [[ "$("${algo}sum" "$dest" | cut -d' ' -f1)" == "$want" ]] || die "checksum mismatch: $url"
    echo "sync: updated ${dest#"$stage"/}"
}

# write SHA256SUMS for the files the device will verify before using them
write_sums() { (cd "$stage/$1" && rm -f SHA256SUMS && sha256sum -- * > ../.sums && mv ../.sums SHA256SUMS); }

tar -C "$repo" --exclude=./.git --exclude=./fullrom --exclude='./fullrom.tar.zst*' -cf - . | tar -C "$stage" -xf -
mkdir -p "$stage"/{utils,rwl,cbfs,touchpad}

for script in sources.sh device-db.sh download-fullrom.sh; do
    fetch "$scripts_base/$script" "$stage/$script"
    bash -n "$stage/$script" || die "upstream $script does not parse"
done

# upstream publishes no checksums for these; at least require a readable archive
for tool in cbfstool cbfstool-musl ectool flashrom flashrom-musl flashrom_old \
    flashrom_ups_int_20241214 gbb_utility gbb_utility-musl; do
    fetch "$files_base/util/$tool.tar.gz" "$stage/utils/$tool.tar.gz"
    tar -tzf "$stage/utils/$tool.tar.gz" >/dev/null || die "not a tar.gz: $tool"
done
fetch "$files_base/firmware/cbfs/bootorder.usb" "$stage/cbfs/bootorder.usb"
[[ -s "$stage/cbfs/bootorder.usb" ]] || die "bootorder.usb is empty"

# the file lists come from sources.sh, so new versions are picked up by themselves
names_of() {
    # shellcheck disable=SC2016
    env -i PATH="$PATH" bash -c 'source "$1"; for v in $(eval "echo $2"); do echo "${!v}"; done' \
        _ "$stage/sources.sh" "$1" | sort -u
}
rwl_files="$(names_of '${!seabios_@} ${!rwl_altfw_@}')"
touchpad_files="$(names_of 'touchpad_eve_fw touchpad_eve_fw_stock')"
for name in $rwl_files $touchpad_files; do
    [[ "$name" =~ ^[A-Za-z0-9_][A-Za-z0-9._-]*$ ]] || die "unsafe file name in sources.sh: $name"
done
[[ -n "$rwl_files" && -n "$touchpad_files" ]] || die "sources.sh lists no firmware files"

for name in $rwl_files; do fetch_checked "$files_base/firmware/rw_legacy/$name" "$stage/rwl/$name" md5; done
for name in $touchpad_files; do fetch_checked "$files_base/firmware/other/$name" "$stage/touchpad/$name" sha1; done

# drop superseded versions
for path in "$stage"/rwl/*.bin "$stage"/touchpad/*.bin; do
    [[ -e "$path" ]] || continue
    grep -qxF "$(basename "$path")" <<<"$rwl_files"$'\n'"$touchpad_files" || rm "$path"
done

for dir in utils rwl cbfs touchpad; do write_sums "$dir"; done

"$stage/scripts/check.sh" || die "upstream no longer fits the adapted scripts; nothing changed"

cp "$stage"/{sources.sh,device-db.sh,download-fullrom.sh} "$repo/"
for dir in utils rwl cbfs touchpad; do
    rm -rf "${repo:?}/$dir"
    cp -R "$stage/$dir" "$repo/$dir"
done
echo "sync: done"
