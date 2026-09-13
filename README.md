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

This repo uses **GitHub Actions** to:
- Check for updates to [MrChromebox/scripts](https://github.com/MrChromebox/scripts) daily
- Mirror and store the latest version
- Preserve an offline-modifiable format suitable for embedded payload use

The source was adapted with help from [proxy-alt](https://github.com/proxy-alt) to support **offline script execution**.

### UEFI Full ROM firmware

The board list and current release/hotfix dates are derived automatically
from upstream's `sources.sh` + `device-db.sh` (via `download-fullrom.sh`) —
nothing is hardcoded, so new boards and date bumps show up without any manual
edits here.

To keep the repository small, the ROM images themselves aren't committed to
`main` as loose files (or as a git object at all — GitHub rejects any single
git object over 100MB). They're packaged into a single compressed archive,
`fullrom.tar.zst`, published as the sole asset of a stable `fullrom-archive`
GitHub Release. That asset is replaced in place on every sync, so superseded
ROM generations never accumulate and repo/history size stays flat.

Run `./setup.sh` (or just run `firmware-util.sh`, which calls it
automatically) to extract the archive into `fullrom/` before flashing. It's
safe to run repeatedly — it no-ops once `fullrom/` is already up to date.
The GitHub Release tarball already bundles the current `fullrom.tar.zst`, so
a fully offline/air-gapped setup only needs that one download.

---

## Credits

- Script authored and maintained by [MrChromebox](https://github.com/MrChromebox)
- Offline adaptation and automation powered by [proxy-alt](https://github.com/proxy-alt)

---

## Disclaimer

This project is not affiliated with or endorsed by MrChromebox. Use at your own risk.  
For the latest official version, visit: [github.com/MrChromebox/scripts](https://github.com/MrChromebox/scripts)
