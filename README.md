# Offline MrChromebox Firmware Script

## What is this?

An **offline-compatible payload version** of the official [MrChromebox firmware script](https://github.com/MrChromebox/scripts), ideal for use in recovery toolkits, USB-based modding tools, and non-networked environments.

---

## Why use it as a payload?

This repo makes it easy to:
- Include the MrChromebox script in **flashing utilities** and **firmware recovery payloads**
- Operate in **air-gapped** setups or restricted environments with no internet access
- Ensure you’re deploying **up-to-date firmware tooling** even when offline

---

## How does it work?

A daily GitHub Actions workflow ([sync.yml](.github/workflows/sync.yml)):

1. Mirrors MrChromebox's `sources.sh`, `device-db.sh`, `download-fullrom.sh`,
   tools and firmware files. File lists come from `sources.sh`, so new versions
   are picked up without manual edits. Changes are committed only if
   `scripts/check.sh` passes, so an upstream change that no longer fits the
   offline scripts fails the workflow instead of breaking the payload.
2. Updates the Full ROM archive, verifying each image against upstream's SHA-1.
3. Publishes a new release if the repository or the ROM archive changed.

The flashing logic (`firmware.sh`, `functions.sh`) is adapted by hand from
[MrChromebox/scripts](https://github.com/MrChromebox/scripts) with help from
[proxy-alt](https://github.com/proxy-alt); it is not synced automatically.

Boards that `functions.sh` doesn't list are identified from the synced
`device-db.sh`, so new boards work after a sync. A new processor platform still
needs a code change.

### Verification

Every firmware file and tool is checked against a `SHA256SUMS` file before it
is used, and nothing is flashed if the check fails. These sums detect damaged
or incomplete files. They are not signatures. Upstream publishes checksums for
the firmware files, which the sync verifies, but none for the tool archives or
`bootorder.usb`.

### UEFI Full ROM firmware

The ROM images are packed, with their checksums, into one archive,
`fullrom.tar.zst`, published as the asset of the `fullrom-archive` GitHub
Release and replaced in place on each sync. When flashing, only the image for
the device is unpacked (into `/tmp`), so the payload needs space for the
archive, not for every ROM. Unpacking needs `zstd` and about 1 GB of free RAM.

`firmware-util.sh` downloads the archive if it's missing. The release tarball
already includes it, so an air-gapped setup needs only that one download.

A `fullrom/` directory left by an older version is no longer used and can be
deleted.

## Development

```bash
tests/run.sh
```

runs the sync scripts and both flashing paths against small fake files, with no
network or hardware. `scripts/check.sh` checks that the payload is complete.

---

## Credits

- Script authored and maintained by [MrChromebox](https://github.com/MrChromebox)
- Offline adaptation and automation powered by [proxy-alt](https://github.com/proxy-alt)

---

## Disclaimer

This project is not affiliated with or endorsed by MrChromebox. Use at your own risk.  
For the latest official version, visit: [github.com/MrChromebox/scripts](https://github.com/MrChromebox/scripts)
