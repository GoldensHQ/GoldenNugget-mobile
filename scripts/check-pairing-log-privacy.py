#!/usr/bin/env python3
"""Reject credential dictionary dumps in simpleidevice pairing sources and archives."""
from pathlib import Path
import argparse

ROOT = Path(__file__).resolve().parent.parent
SIMPLEIDEVICE = ROOT / "Vendor" / "simpleidevice"
FORBIDDEN = b"Read dictionary for rppairingfile:"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--archives", action="store_true", help="also inspect the linked iOS archive")
    args = parser.parse_args()
    paths = [
        SIMPLEIDEVICE / "src/sid_pairing.c",
        SIMPLEIDEVICE / "src/sid_rppair.c",
    ]
    if args.archives:
        paths.append(SIMPLEIDEVICE / "src/.libs/libimobiledevice-1.0.a")
    for path in paths:
        if not path.is_file():
            raise SystemExit(f"FAIL: missing {path}")
        data = path.read_bytes()
        if FORBIDDEN in data:
            raise SystemExit(f"FAIL: old pairing credential log found in {path}")
        print(f"PASS: {path}")


if __name__ == "__main__":
    main()
