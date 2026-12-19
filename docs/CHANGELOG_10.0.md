# GoldenNugget Mobile 10.0

A big refactor of applying

## General
- Successful apply shows a Discord invite prompt; a crash during apply opens a crash report sheet
- Home page shows an update card when a newer mobile release is available
- HotLoad caches mobile safety rules for offline use; Settings keeps its master switch, manual rule refresh and update checks
- Remove the legacy AirTraffic integration
- Hotd0g writes directly into the PosterBoard container instead of a protective backup
- More tweaks on iOS 27
- Apple Wallet card skins written straight into Passbook through Hotd0g
- Card IDs parsed from Passbook syslog; invalid stored IDs purged, saves debounced, list rendered lazily
- Wallet view reworked around Hotd0g writes
- Move to hotd0g
- First-run tunnel slide exports a complete Clash Mi loopback profile (`GoldenNugget-Loopback.yaml`) via the system save picker
- Preset export offers the merged `.gnmpreset` document (recommended), v3 YAML ,plain v2 JSON and portable `.gnpreset` ZIP
- Merged file carries a complete v3-style YAML block and a complete v2 JSON block; imports remain JSON/`.gnpreset` only
- Added a small YAML reader for the v3 preset subset
- Added Simplified and Traditional Chinese translations.
- Build switched from xtool to xbuild (`xbuild.yml`, `scripts/prepare-xbuild.sh`)
- Remove idevice
- Migrate to simpleidevice
- Local archive extraction moved to ZIPFoundation for `.tendies` and `.passthm` packs
- Remove updater from home screen

**Full Changelog**: https://github.com/GoldensHQ/GoldenNugget-mobile/compare/9.7.12...main
