#!/usr/bin/env python3
"""Differential check of `ProtectiveBackup`'s HomeDomain keep/skip predicates.

Ported from GoldenNugget's `tools/test_protective_filters.py`, extended with the
two rows the reference added in a2d5373 and with the shape cases this port's
`startsWith` deliberately differs on (see `ProtectiveBackup.startsWith`).
"""

from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DEFAULT_SOURCE = ROOT / "Nugget" / "Core" / "ProtectiveBackup.swift"

PASS = 0
FAIL = 0


def check(label: str, condition: bool, detail: str = "") -> None:
    global PASS, FAIL
    if condition:
        PASS += 1
        print(f"  ok   {label}")
    else:
        FAIL += 1
        print(f"  FAIL {label}{(': ' + detail) if detail else ''}")


def swift_string_array(source: str, name: str) -> list[str]:
    match = re.search(rf"let {re.escape(name)}\s*(?::[^=\n]*)?=\s*\[(.*?)\]", source, re.S)
    if match is None:
        sys.exit(f"check-protective-filters: no `let {name} = [ … ]` in the Swift source")
    body = match.group(1)
    body = re.sub(r"//[^\n]*", "", body)
    body = re.sub(r"/\*.*?\*/", "", body, flags=re.S)
    return re.findall(r'"([^"]*)"', body)


class Model:
    def __init__(self, source: str) -> None:
        self.skip = swift_string_array(source, "skipPathPrefixes")
        self.skip_files = set(swift_string_array(source, "skipFiles"))
        self.domains = set(swift_string_array(source, "protectiveDomains"))
        self.groups = {}
        for key in ("appleIDPrefixes", "springBoardPrefixes", "watchStatePrefixes", "keyboardPrefixes",
                    "controlCenterPrefixes", "shortcutsPrefixes", "webClipsPrefixes", "webAppPrefixes",
                    "webkitWebsiteDataPrefixes", "addressBookPrefixes", "permissionStatePrefixes"):
            self.groups[key] = swift_string_array(source, key)

    @staticmethod
    def starts_with(path: str, prefix: str) -> bool:
        return path.startswith(prefix)

    @staticmethod
    def is_preference_file(domain: str, relative_path: str) -> bool:
        path = relative_path[1:] if relative_path.startswith('/') else relative_path
        if domain == 'HomeDomain':
            return path.startswith('Library/Preferences/') and path.endswith('.plist')
        if domain == 'ManagedPreferencesDomain':
            return path.endswith('.plist')
        if domain == 'SystemPreferencesDomain':
            return path == 'FeatureFlags/Global.plist'
        if domain == 'DatabaseDomain':
            return path == 'com.apple.xpc.launchd/disabled.plist'
        return False

    @staticmethod
    def is_preference_parent(domain: str, relative_path: str) -> bool:
        return relative_path in {
            'HomeDomain': ('', 'Library', 'Library/Preferences'),
            'ManagedPreferencesDomain': ('', 'mobile', 'root'),
            'SystemPreferencesDomain': ('', 'FeatureFlags'),
            'DatabaseDomain': ('', 'com.apple.xpc.launchd'),
        }.get(domain, ())

    def entry(self, domain: str, relative_path: str, include_photos=False, include_keychain=False) -> bool:
        filename = relative_path.rsplit("/", 1)[-1]
        if filename in self.skip_files and not (include_keychain and filename == 'keychain-backup.plist'):
            return False
        if self.is_preference_file(domain, relative_path):
            return True
        if domain == 'KeyboardDomain':
            return True
        if domain == "HomeDomain":
            for prefix in self.skip:
                if self.starts_with(relative_path, prefix):
                    return False
            for name, group in self.groups.items():
                for prefix in group:
                    if name in ('watchStatePrefixes', 'keyboardPrefixes'):
                        if relative_path == prefix or relative_path.startswith(prefix + '/'):
                            return True
                    elif self.starts_with(relative_path, prefix):
                        return True
            return False
        if include_photos and domain in ('CameraRollDomain', 'MediaDomain'):
            return True
        if include_keychain and domain == 'KeychainDomain':
            return True
        return domain in self.domains

    def keeps_row(self, domain: str, relative_path: str, include_photos=False, include_keychain=False) -> bool:
        if self.is_preference_parent(domain, relative_path):
            return True
        if domain and relative_path and (
            self.entry(domain, relative_path, include_photos, include_keychain) or domain == "SystemPreferencesDomain"
        ):
            return True
        if not relative_path and domain in ("SystemPreferencesDomain", "MessagesDomain", "KeyboardDomain"):
            return True
        if include_keychain and not relative_path and domain == 'KeychainDomain':
            return True
        return False


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--swift-source", default=str(DEFAULT_SOURCE))
    args = ap.parse_args()
    source_path = Path(args.swift_source)
    if not source_path.is_file():
        sys.exit(f"check-protective-filters: no {source_path}")
    model = Model(source_path.read_text(encoding="utf-8"))

    print("== status bar override files stay out of the backup (both spellings) ==")
    check("classic statusBarOverrides dropped",
          not model.entry("HomeDomain", "Library/SpringBoard/statusBarOverrides"))
    check("iOS 27 StatusBarOverrides.archive dropped",
          not model.entry("HomeDomain", "Library/SpringBoard/StatusBarOverrides.archive"))
    check("neighbouring SpringBoard state kept",
          model.entry("HomeDomain", "Library/SpringBoard/IconState.plist"))
    check("SpringBoardPreferences.plist kept",
          model.entry("HomeDomain", "Library/SpringBoard/SpringBoardPreferences.plist"))

    print("\n== how far the loose prefix test reaches ==")
    for prefix in model.skip:
        leaf = prefix.rsplit("/", 1)[-1]
        parent = prefix.rsplit("/", 1)[0]
        check(f"{prefix} does match a longer sibling sharing its prefix (the reference's loose test, kept deliberately)",
              model.starts_with(f"{parent}/{leaf}Extra", prefix))
        check(f"{prefix} leaves an unrelated sibling in {parent} kept",
              model.entry("HomeDomain", f"{parent}/IconState.plist"))
        check(f"{prefix} leaves SpringBoardPreferences.plist kept",
              model.entry("HomeDomain", f"{parent}/SpringBoardPreferences.plist"))

    print("\n== the kept set is unchanged by the new skip ==")
    for path in ("Library/Preferences/com.apple.Preferences.plist",
                 "Library/Accounts/Accounts3.sqlite",
                 "Library/ConfigurationProfiles/foo.mobileconfig",
                 "Library/ControlCenter/ModuleConfig.plist",
                 "Library/Shortcuts/shortcuts.db",
                 "Library/WebClips/bookmark.plist",
                 "Library/WebApp/Manifest.json",
                 "Library/WebKit/WebsiteData/History.db",
                 "Library/AddressBook/AddressBookImages.ab",
                 "Library/TCC/TCC.db",
                 "Library/UserNotifications/abcd/settings.plist",
                 "Library/BulletinBoard/VersionedSectionInfo.plist"):
        check(f"{path} kept", model.entry("HomeDomain", path))
    check("Watch state kept (path boundary)", model.entry("HomeDomain", "Library/DeviceRegistry/state/activeStateMachine.plist"))
    check("Keyboard state kept (path boundary)", model.entry("HomeDomain", "Library/Keyboard/dynamic-text.dat"))
    check("MessagesDomain kept", model.entry("MessagesDomain", "Library/SMS/sms.db"))
    check("AddressBookDomain kept", model.entry("AddressBookDomain", "Library/AddressBook/AddressBook.sqlitedb"))
    check("KeyboardDomain kept", model.entry("KeyboardDomain", "Library/Keyboard/local-keyboard.plist"))
    check("SystemPreferencesDomain FeatureFlags kept", model.entry("SystemPreferencesDomain", "FeatureFlags/Global.plist"))
    check("DatabaseDomain launchd disabled plist kept", model.entry("DatabaseDomain", "com.apple.xpc.launchd/disabled.plist"))

    print("\n== Mobile media ownership (PHPhotoLibrary, not protective backup) ==")
    check("CameraRollDomain excluded by default", not model.entry("CameraRollDomain", "DCIM/100APPLE/IMG_1.HEIC"))
    check("MediaDomain excluded by default", not model.entry("MediaDomain", "PhotoData/Photos.sqlite"))
    check("CameraRollDomain can be included when explicitly requested", model.entry("CameraRollDomain", "DCIM/100APPLE/IMG_1.HEIC", include_photos=True))

    print("\n== rows dropped for their own reasons are still dropped ==")
    check("keychain-backup.plist dropped", not model.entry("HomeDomain", "Library/Keychain/keychain-backup.plist"))
    check(".GlobalPreferences.plist dropped", not model.entry("HomeDomain", "Library/Preferences/.GlobalPreferences.plist"))
    check("an unrelated HomeDomain path dropped", not model.entry("HomeDomain", "Library/Caches/something.bin"))

    print("\n== the domain ROOT rows GoldenNugget keeps ==")
    check("SystemPreferencesDomain root kept", model.keeps_row("SystemPreferencesDomain", ""))
    check("MessagesDomain root kept", model.keeps_row("MessagesDomain", ""))
    check("KeyboardDomain root kept", model.keeps_row("KeyboardDomain", ""))
    check("HomeDomain root kept (preference parent)", model.keeps_row("HomeDomain", ""))
    check("CameraRollDomain root dropped", not model.keeps_row("CameraRollDomain", ""))

    print(f"\n{PASS} passed, {FAIL} failed")
    return 1 if FAIL else 0


if __name__ == "__main__":
    raise SystemExit(main())
