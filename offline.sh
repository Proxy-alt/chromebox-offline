#!/bin/bash
#
# Offline-payload helpers: checksum verification and access to the bundled
# files. Everything here is local; nothing touches the network.
#
# Kept separate from firmware.sh/functions.sh so the code adapted from upstream
# stays easy to compare against it. Expects $script_dir to be set.
#
# script_dir and _hwid are set by the scripts that source this one, which also
# read the flags and _x set here.
# shellcheck disable=SC2154,SC2034

fullrom_archive="${script_dir}/fullrom.tar.zst"
fullrom_sums="/tmp/fullrom-SHA256SUMS"

# verify_file <path> [sums file]
# Succeeds only if <path> is listed in the sums file (by default the SHA256SUMS
# next to it) and its contents match.
function verify_file() {
    local path="$1"
    local sums="${2:-$(dirname "$1")/SHA256SUMS}"
    local name want
    name=$(basename "$path")
    want=$(awk -v f="$name" '{ n = $2; sub(/^\*?(\.\/)?/, "", n) } n == f { print $1; exit }' "$sums" 2>/dev/null)
    [[ -n "$want" && "$(sha256sum "$path" 2>/dev/null | cut -d' ' -f1)" = "$want" ]]
}

# extract_tool <archive in utils/> <binary> <destination dir>
# Unpacks in place: the payload keeps its copy, so it works on every run.
function extract_tool() {
    local archive="${script_dir}/utils/$1"

    if ! verify_file "$archive"; then
        echo_red "$1 is missing or corrupt; cannot proceed."
        return 1
    fi
    if ! tar -zxf "$archive" -C "$3" --no-same-owner; then
        echo_red "Error extracting $2; cannot proceed."
        return 1
    fi
    chmod +x "$3/$2"
}

# Print one "|" separated field of the device-db entry matching this device
# (longest pattern wins). Field 3 is the ROM board override, field 4 the flags.
function db_field() {
    local pattern best="" key="${_hwid^^}"
    local -a fields

    for pattern in "${!DEVICE_DB[@]}"; do
        # shellcheck disable=SC2053
        [[ "$key" == $pattern && ${#pattern} -gt ${#best} ]] && best="$pattern"
    done
    [[ -n "$best" ]] || return 0
    IFS='|' read -r -a fields <<<"${DEVICE_DB[$best]}"
    printf '%s' "${fields[$(($1 - 1))]:-}"
}

# Name of the ROM image for this device: many variants share one image.
function rom_board() {
    local override
    override=$(db_field 3)
    printf '%s' "${override:-$device}"
}

# Extract the ROM checksum index from the archive, once per run. An empty cache
# file records that the archive has none, so menus don't retry every redraw.
function fullrom_index() {
    if [[ ! -e "$fullrom_sums" ]]; then
        [[ -f "$fullrom_archive" ]] || return 1
        zstd -dc --long=30 "$fullrom_archive" 2>/dev/null \
            | tar -xOf - ./SHA256SUMS > "$fullrom_sums" 2>/dev/null
    fi
    [[ -s "$fullrom_sums" ]]
}

# Print the newest ROM file name in the archive for <board>.
function fullrom_file_for() {
    fullrom_index || return 1
    awk -v p="coreboot_edk2-$1-mrchromebox_" '
        { n = $2; sub(/^\*?(\.\/)?/, "", n) }
        index(n, p) == 1 && substr(n, length(p) + 1) ~ /^[0-9]+\.rom$/ { print n }
    ' "$fullrom_sums" | sort | tail -n 1
}

# fullrom_extract <rom file name> <destination dir>
# Extracts that one ROM and verifies it. Leaves nothing behind on failure.
function fullrom_extract() {
    local out="$2/$1"

    if zstd -dc --long=30 "$fullrom_archive" | tar -xOf - "./$1" > "$out" \
        && verify_file "$out" "$fullrom_sums"; then
        return 0
    fi
    rm -f "$out"
    return 1
}

# --- boards functions.sh doesn't list ----------------------------------------

# Identify a board from its device-db entry: sets device and _x
# ("CPU|description"). Fails if device-db doesn't know it either.
function db_identify() {
    local cpu override
    cpu=$(db_field 2)
    [[ -n "$cpu" ]] || return 1
    override=$(db_field 3)
    device="${override:-$device}"
    _x="$cpu|$(db_field 1)"
}

# Set the family flags from the device-db entry alone, replacing whatever the
# board lists in functions.sh matched.
function db_family_flags() {
    local cpu flags
    cpu=$(db_field 2)
    flags=$(db_field 4)

    isHsw=false isBdw=false isByt=false isBsw=false isSkl=false isSnbIvb=false
    isApl=false isKbl=false isGlk=false isStr=false isWhl=false isCml=false
    isPco=false isCzn=false isMdn=false isJsl=false isTgl=false isAdl=false
    isAdl_2=false isAdlN=false isMtl=false
    isHswBox=false isHswBook=false isBdwBox=false isBdwBook=false
    isCmlBox=false isCmlBook=false kbl_use_rwl18=false
    isUnsupported=false hasUEFIoption=true hasCR50=true isEOL=false

    case "$cpu" in
        SNB|IVB) isSnbIvb=true ;;
        HSW) isHsw=true; if [[ "$flags" == *isCbox* ]]; then isHswBox=true; else isHswBook=true; fi ;;
        BDW) isBdw=true; if [[ "$flags" == *isCbox* ]]; then isBdwBox=true; else isBdwBook=true; fi ;;
        BYT) isByt=true ;;
        BSW) isBsw=true ;;
        SKL) isSkl=true ;;
        APL) isApl=true ;;
        KBL) isKbl=true; [[ "$flags" == *kbl_rwl18* ]] && kbl_use_rwl18=true ;;
        GLK) isGlk=true ;;
        STR) isStr=true ;;
        WHL) isWhl=true ;;
        CML) isCml=true; if [[ "$flags" == *isCbox* ]]; then isCmlBox=true; else isCmlBook=true; fi ;;
        PCO) isPco=true ;;
        CZN) isCzn=true ;;
        MDN) isMdn=true ;;
        JSL) isJsl=true ;;
        TGL) isTgl=true ;;
        ADL) isAdl=true; [[ "$flags" == *adl_fixed_rwl* ]] && isAdl_2=true ;;
        ADN|TWL) isAdlN=true ;;   # Twin Lake uses the Alder Lake-N firmware
        MTL) isMtl=true ;;
        *) isUnsupported=true hasUEFIoption=false hasCR50=false ;;
    esac
    case "$cpu" in
        SNB|IVB|HSW|BDW|BYT|BSW|SKL) isEOL=true hasCR50=false ;;
    esac
    [[ "$flags" == *noUEFI* ]] && hasUEFIoption=false
    return 0
}
