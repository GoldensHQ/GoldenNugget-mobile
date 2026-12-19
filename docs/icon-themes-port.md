# Icon Themes port

Reference: desktop `GoldenNugget` `main`, the `IconThemesTweak` feature:

```
src/tweaks/icon_themes/icon_theme.py          the per-app model
src/tweaks/icon_themes/icon_themes_tweak.py   store, pack import, WebClip payloads, reset
src/gui/ios/icon_themes.py                    the page, Add Icon dialog, reset flow
src/gui/dialogs/icon_pack_downloader.py       online pack browser (not ported)
src/gui/dialogs/app_list_dialog.py            installed-app picker (not portable)
src/controllers/icon_themes_api.py            pack catalog parsing (not ported)
```

## What it does

The real home-screen icons are never touched. For every themed app the apply
writes a WebClip folder into `HomeDomain`:

```
Library/WebClips/Cowabunga_<bundleID>,<label>.webclip/
    Info.plist     ApplicationBundleIdentifier = the real app's bundle id
    icon.png       the chosen image
```

Tapping the shortcut launches the real app. Because the folder is delivered as
ordinary `HomeDomain` file payloads, it rides the same protective backup and
restore as every other tweak file. A note at `Library/WebClips/note` records the
themed bundle ids, and a reset delivers empty payloads at the recorded folder
paths so the next apply removes them.

## Mobile mapping

| Reference | Here |
|---|---|
| `IconTheme` | `IconTheme` (`Nugget/Core/IconThemes.swift`) |
| `IconThemesTweak` list | `IconThemesStore` (`@Published themes`, keyed by bundle id) |
| `persistent_themes_dir()` | `Documents/IconThemes/` (`AppPaths.iconThemesDirectory`) |
| `apply_tweak` / `make_webclip_plist` | `IconThemesSelection.delivery()` |
| `scan_icon_pack` / `import_pack(_zip)` / `resolve_icon_folder` | `IconThemesStore`'s pack helpers |
| `icon_themes_api.py` (catalog URLs and parsing) | `IconPackCatalog` |
| `IOSIconThemesPage` | `IconThemesView` |
| Add Icon dialog | `AddIconThemeSheet` |
| `AppListExportDialog` | `InstalledAppsSheet` (via the gateway's `installedApps()`) |
| `IconPackDownloaderDialog` | `IconPackBrowserSheet` |
| preset `themes` entry | `IconThemesStore.applyPreset(themes:)`, wired through `GoldenNuggetPresetImport` |

The store index is `Documents/IconThemes/themes.json`; every icon is a sibling
PNG named after the sanitized bundle id, exactly like the desktop store. The
list is durable, so the app can be relaunched between picking icons and pressing
Apply. The home page's single Apply carries the selection; the apply preview
lists every WebClip file and its size.

## Deliberate differences

- **The reset survives a relaunch.** Desktop keeps `reset_webclip_folders` in
  memory and drops it while building the payloads. Here the queued folders are
  persisted and cleared only after an apply succeeds, so a failed or abandoned
  run cannot silently leave the themed icons installed.
- **A theme without an icon is skipped whole.** The reference appends the
  `Info.plist` first and only then discovers that `icon.png` is missing,
  leaving a WebClip that cannot draw.
- **Presets write `IconThemes` explicitly.** A saved preset carries the theme
  list (paths point into the store, and a `.gnpreset` export bundles the images
  through `PortablePreset`'s existing asset capture). The *autosave* deliberately
  omits the entry: the store is already durable, and an autosave load must not
  wipe icons the user picked. GN1 share codes exclude `IconThemes`, as on
  desktop (`LOCAL_ONLY`).

## Not ported

- **The app icons in the "Apps on iPhone" list.** The list itself is ported
  through the gateway's `installedApps()`, and it exports the same
  `[{bundle_id, display_name, version}]` JSON. Drawing each app's artwork needs
  SpringBoard's icon service, which the app-facing gateway does not expose; the
  rows show the name, bundle id and version instead.

## Verification

`xbuild build .` must pass. The iOS-only pieces (WebClip delivery, pack import
through the file picker) still need a device for end-to-end verification: the
protective restore, the WebClip rendering and the reset are device behaviour,
not host-testable. `scripts/check-desktop-sync.py` compiles the preset document
code (including the optional `IconThemes` entry) against the reference format
offline.

`scripts/sync-localizations.py` still has to run on a macOS host with Xcode
after a build, to add this page's new literals to `Localizable.xcstrings`:
`xcstringstool` is a Mach-O binary and cannot run on the Linux build host.
