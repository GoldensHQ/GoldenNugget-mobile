#!/usr/bin/env python3
"""Verify that a packaged IPA contains the translations its catalogs declare.

Usage: python3 scripts/check-packaged-localizations.py path/to/application.ipa
Uses the same catalog compiler as xtool and accepts text or binary .strings.
"""

from __future__ import annotations

import argparse
import importlib.util
import json
import plistlib
import re
import tempfile
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CATALOG_DIR = ROOT / "layout/Applications/GoldenNuggetMobile.app"
STRING_PAIR = re.compile(r'\s*(?:/\*.*?\*/|//[^\n]*|("(?:\\.|[^"\\])*")\s*=\s*("(?:\\.|[^"\\])*")\s*;)', re.S)


def strings_table(data: bytes) -> dict:
    if data.startswith(b"bplist") or data.lstrip().startswith(b"<?xml"):
        return plistlib.loads(data)
    encoding = "utf-16" if data.startswith((b"\xff\xfe", b"\xfe\xff")) else "utf-8-sig"
    text = data.decode(encoding)
    table = {}
    offset = 0
    while offset < len(text):
        if not text[offset:].strip():
            break
        pair = STRING_PAIR.match(text, offset)
        if pair is None:
            raise ValueError(f"Invalid .strings syntax at character {offset}")
        if pair[1] is not None:
            key, value = (json.loads(re.sub(r"\\U([0-9a-fA-F]{4})", r"\\u\1", item))
                          for item in pair.groups())
            if key in table:
                raise ValueError(f"Duplicate .strings key {key!r}")
            table[key] = value
        offset = pair.end()
    return table


def source_fallback(key: str, value: str) -> bool:
    # Xcode may omit English source units marked "new". Their lookup key is
    # the English fallback, with the same argument order as positional values.
    positions = [int(position) for position in re.findall(r"%(\d+)\$", value)]
    return (not positions or positions == list(range(1, len(positions) + 1))) \
        and re.sub(r"%\d+\$", "%", value) == key


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("ipa", type=Path)
    parser.add_argument("--catalog-dir", type=Path, default=CATALOG_DIR)
    args = parser.parse_args()

    spec = importlib.util.spec_from_file_location("compile_localizations", ROOT / "scripts/compile-localizations.py")
    compiler = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(compiler)
    catalogs = sorted(path for path in args.catalog_dir.glob("*.xcstrings") if path.name in compiler.TABLES)
    if not catalogs:
        raise SystemExit(f"No String Catalogs in {args.catalog_dir}")

    problems = []
    checked = 0
    with tempfile.TemporaryDirectory() as temporary, zipfile.ZipFile(args.ipa) as archive:
        app_plists = [name for name in archive.namelist()
                      if re.fullmatch(r"Payload/[^/]+\.app/Info\.plist", name)]
        if len(app_plists) != 1:
            raise SystemExit("Expected one application in the IPA Payload")
        prefix = app_plists[0].removesuffix("Info.plist")
        expected_dir = Path(temporary)
        for catalog in catalogs:
            compiler.compile_catalog(catalog, expected_dir)

        for expected_path in sorted(expected_dir.rglob("*")):
            if not expected_path.is_file():
                continue
            relative = expected_path.relative_to(expected_dir).as_posix()
            if prefix + relative not in archive.namelist():
                problems.append(f"Missing language resource {relative}")
                continue
            if expected_path.suffix == ".stringsdict":
                expected = plistlib.loads(expected_path.read_bytes())
                actual = plistlib.loads(archive.read(prefix + relative))
            else:
                expected = strings_table(expected_path.read_bytes())
                actual = strings_table(archive.read(prefix + relative))
            english_source = relative == "en.lproj/Localizable.strings"
            for key, value in expected.items():
                if key not in actual and english_source and source_fallback(key, value):
                    continue
                if actual.get(key) != value:
                    problems.append(f"Missing or incorrect translation in {relative}: {key!r}")
            checked += 1

    if problems:
        shown = problems[:20]
        if len(problems) > len(shown):
            shown.append(f"... and {len(problems) - len(shown)} more failures")
        raise SystemExit("\n".join(shown))
    print(f"Verified {checked} packaged localization tables against the source catalogs.")


if __name__ == "__main__":
    main()
