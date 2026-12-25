#!/usr/bin/env bash
#
# Runs the sync scripts and both flashing paths against a fake upstream made of
# small local files. No network, no root, no hardware.
#
# Usage: tests/run.sh

set -uo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
t="$(mktemp -d)"
trap 'rm -rf "$t"' EXIT
fails=0

ok() { echo "ok   - $1"; }
bad() { echo "FAIL - $1"; fails=$((fails + 1)); [[ -f "$t/log" ]] && tail -n 15 "$t/log" | sed 's/^/       /'; }
check() { local name="$1"; shift; if "$@" >"$t/log" 2>&1; then ok "$name"; else bad "$name"; fi; }
refute() { local name="$1"; shift; if "$@" >"$t/log" 2>&1; then bad "$name"; else ok "$name"; fi; }

# Anything that tries to reach the network hits a dead proxy and fails fast.
export http_proxy=http://127.0.0.1:9 https_proxy=http://127.0.0.1:9 ALL_PROXY=http://127.0.0.1:9
unset no_proxy NO_PROXY

# --- fixtures ----------------------------------------------------------------
repo="$t/repo" up="$t/upstream"
mkdir -p "$repo" "$up"/scripts "$up"/files/{util,firmware/{cbfs,rw_legacy,other,full_rom}}
tar -C "$root" --exclude=./.git --exclude=./fullrom --exclude='./fullrom.tar.zst*' -cf - . | tar -C "$repo" -xf -

cp "$root"/{device-db.sh,download-fullrom.sh} "$up/scripts/"
sed "s|^export fullrom_source=.*|export fullrom_source=\"file://$up/files/firmware/full_rom/\"|" \
    "$root/sources.sh" > "$up/scripts/sources.sh"

cp "$root"/utils/*.tar.gz "$up/files/util/"
echo tool > "$t/flashrom" && tar -C "$t" -czf "$up/files/util/flashrom-musl.tar.gz" flashrom
echo order > "$up/files/firmware/cbfs/bootorder.usb"

publish() { # <dir> <name> <content> <md5|sha1>
    echo "$3" > "$1/$2"
    (cd "$1" && "${4}sum" "$2" > "$2.$4")
}
names() { bash -c 'source "$1"; for v in $(eval "echo $2"); do echo "${!v}"; done' _ "$up/scripts/sources.sh" "$1" | sort -u; }
# shellcheck disable=SC2016
for f in $(names '${!seabios_@} ${!rwl_altfw_@}'); do publish "$up/files/firmware/rw_legacy" "$f" "rwl $f" md5; done
for f in $(names 'touchpad_eve_fw touchpad_eve_fw_stock'); do publish "$up/files/firmware/other" "$f" "tp $f" sha1; done

sync_assets() { FILES_BASE="file://$up/files" SCRIPTS_BASE="file://$up/scripts" bash "$repo/scripts/sync-assets.sh"; }
snapshot() { (cd "$repo" && find . -type f -exec sha256sum {} + | sort -k2); }

# download-fullrom.sh reads the local sources.sh only inside a git checkout
mkdir "$repo/.git"

# --- asset sync --------------------------------------------------------------
echo stale > "$repo/rwl/rwl_altfw_old.bin"
check "asset sync succeeds" sync_assets
check "synced payload passes check.sh" bash "$repo/scripts/check.sh"
refute "superseded RW_LEGACY file is removed" test -e "$repo/rwl/rwl_altfw_old.bin"

before="$(snapshot)"
first="$(names '${!rwl_altfw_@}' | head -n 1)"
echo tampered > "$up/files/firmware/rw_legacy/$first"
rm "$repo/rwl/$first"; before="$(snapshot)"
refute "sync rejects a checksum mismatch" sync_assets
check "rejected sync changes nothing" test "$before" = "$(snapshot)"
publish "$up/files/firmware/rw_legacy" "$first" "rwl $first" md5

cp "$up/scripts/sources.sh" "$t/sources.good"
grep -v '^export rwl_altfw_whl=' "$t/sources.good" > "$up/scripts/sources.sh"
refute "sync rejects an upstream change the scripts can't use" sync_assets
check "rejected sync changes nothing (2)" test "$before" = "$(snapshot)"
cp "$t/sources.good" "$up/scripts/sources.sh"

mv "$up/scripts/device-db.sh" "$t/device-db.sh"
refute "sync fails on a missing upstream file" sync_assets
mv "$t/device-db.sh" "$up/scripts/device-db.sh"
check "asset sync recovers" sync_assets

# --- Full ROM sync -----------------------------------------------------------
urls="$(bash "$repo/download-fullrom.sh" --all --dry-run --outdir "$t/unused" | grep '^file://')"
[[ -n "$urls" ]] || { echo "FAIL - fixture sources.sh was not used; stopping"; exit 1; }
for url in $urls; do
    path="${url#file://}"
    mkdir -p "$(dirname "$path")"
    publish "$(dirname "$path")" "$(basename "$path")" "rom $(basename "$path")" sha1
done
mkdir "$t/roms"
sync_roms() { bash "$repo/scripts/sync-fullrom.sh" "$t/roms" "$1"; }
echo junk > "$t/roms/coreboot_edk2-gone-mrchromebox_20000101.rom"

check "ROM sync succeeds" sync_roms "$repo/fullrom.tar.zst"
check "archive is written" test -s "$repo/fullrom.tar.zst"
refute "unverifiable ROM is dropped" test -e "$t/roms/coreboot_edk2-gone-mrchromebox_20000101.rom"
check "second sync runs" sync_roms "$t/second.tar.zst"
refute "unchanged ROM set is not repacked" test -e "$t/second.tar.zst"

# --- device side -------------------------------------------------------------
# Runs <code> with the real scripts loaded and the hardware tools stubbed.
cat > "$t/flashrom-stub" <<STUB
#!/bin/sh
echo "\$@" >> "$t/flashrom.calls"
STUB
chmod +x "$t/flashrom-stub"
device() {
    rm -f /tmp/fullrom-SHA256SUMS "$t/flashrom.calls"
    bash -c '
        script_dir="$1"
        source "$script_dir/sources.sh"; source "$script_dir/firmware.sh"
        source "$script_dir/functions.sh"; source "$script_dir/device-db.sh"
        source "$script_dir/offline.sh"
        flashromcmd="$2" cbfstoolcmd=true gbbutilitycmd=true
        isChromeOS=false isStock=false isFullRom=true isUEFI=false wpEnabled=false
        eval "$3"
    ' _ "$repo" "$t/flashrom-stub" "$1"
}

check "variant boards resolve to the shared ROM" device \
    '_hwid=ASTRONAUT device=astronaut; [[ $(rom_board) = coral ]]'
check "Librem resolves to its ROM name" device \
    '_hwid=LIBREM_13_V2 device=librem13v2; [[ $(rom_board) = librem_13v2 ]]'
check "every device-db board is identified and has a ROM" device '
    declare -A family=([SNB]=SnbIvb [IVB]=SnbIvb [HSW]=Hsw [BDW]=Bdw [BYT]=Byt [BSW]=Bsw
        [SKL]=Skl [APL]=Apl [KBL]=Kbl [GLK]=Glk [STR]=Str [WHL]=Whl [CML]=Cml [PCO]=Pco
        [CZN]=Czn [MDN]=Mdn [JSL]=Jsl [TGL]=Tgl [ADL]=Adl [ADN]=AdlN [TWL]=AdlN [MTL]=Mtl)
    fail=0
    for p in "${!DEVICE_DB[@]}"; do
        (
            _hwid="${p%\*}"; _hwid="${_hwid//\?/A}"; device="${_hwid,,}"; device="${device%%[- ]*}"
            [[ $(db_field 4) == *noUEFI* ]] && exit 0
            identify_device >/dev/null
            got=""
            for f in Hsw Bdw Byt Bsw Skl SnbIvb Apl Kbl Str Whl Glk Cml Pco Jsl Tgl Adl Czn Mdn AdlN Mtl; do
                v=is$f; [[ ${!v} = true ]] && got+="$f "
            done
            want="${family[$(db_field 2)]} "
            [[ $got = "$want" && $isUnsupported = false && $hasUEFIoption = true ]] \
                || { echo "$p: families [$got] want [$want] unsupported=$isUnsupported"; exit 1; }
            [[ -n $(fullrom_file_for "$(rom_board)") ]] || { echo "$p: no ROM"; exit 1; }
        ) || fail=1
    done
    exit $fail'

check "Full ROM flash writes the verified image" device '
    cd "$(mktemp -d)"; _hwid=AKEMI device=akemi
    printf "y\ny\n\n" | flash_full_rom
    grep -q -- "-w coreboot_edk2-akemi-mrchromebox_" "${flashromcmd%/*}/flashrom.calls"'

check "RW_LEGACY flash writes the verified image" device '
    device=drallion isStock=true isFullRom=false
    printf "y\n\n" | flash_rwlegacy
    grep -q "RW_LEGACY:rwl_altfw-drallion" "${flashromcmd%/*}/flashrom.calls"'

check "tools unpack on a second run too" device '
    for i in 1 2; do
        d=$(mktemp -d); cbfstoolcmd=$d/cbfstool; get_cbfstool && test -x $d/cbfstool || exit 1
    done'

# a corrupted image must never reach flashrom
cp "$repo/rwl/SHA256SUMS" "$t/sums.good"
for f in "$repo"/rwl/*drallion*.bin; do echo corrupt >> "$f"; done
check "corrupt RW_LEGACY file is not flashed" device '
    device=drallion
    printf "y\n\n" | flash_rwlegacy
    test ! -e "${flashromcmd%/*}/flashrom.calls"'

cp "$repo/fullrom.tar.zst" "$t/archive.good"
mkdir "$t/evil" && cp "$t"/roms/* "$t/evil/"
for f in "$t"/evil/*akemi*.rom; do echo corrupt >> "$f"; done
(cd "$t/evil" && tar -cf - ./SHA256SUMS ./*.rom) | zstd -q --long=30 -f -o "$repo/fullrom.tar.zst"
check "corrupt Full ROM is not flashed" device '
    cd "$(mktemp -d)"; _hwid=AKEMI device=akemi
    printf "y\ny\n\n" | flash_full_rom
    test ! -e "${flashromcmd%/*}/flashrom.calls"'
cp "$t/archive.good" "$repo/fullrom.tar.zst"

rm -f /tmp/fullrom-SHA256SUMS /tmp/coreboot_edk2-akemi-* /tmp/rwl_altfw-drallion-*
echo
if [[ "$fails" -eq 0 ]]; then echo "all tests passed"; else echo "$fails test(s) failed"; exit 1; fi
