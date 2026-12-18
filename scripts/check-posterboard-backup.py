#!/usr/bin/env python3
"""Exercise Protective PosterBoard consolidation and stitching with real SQLite."""
import subprocess
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
backup = (ROOT / "Nugget/Core/PosterBoardBackup.swift").read_text()
# Compile the actual consolidation methods; the mobilebackup2 fetch needs iOS.
consolidation = backup.split("    // MARK: - Consolidation\n", 1)[1]
# Strip the rest of the file after the consolidation helpers.
for marker in ["\n    private static func fileSize", "\n}\n", "\n/// What the targeted backup offered"]:
    if marker in consolidation:
        pass
# Keep up to and including fileSize helper.
if "private static func fileSize" in consolidation:
    consolidation = consolidation.split("private static func fileSize", 1)[0] + "private static func fileSize" + consolidation.split("private static func fileSize", 1)[1]
# Simpler: take everything up to the final top-level closing brace of the enum.
# The new file ends with fileSize + closing brace.
if consolidation.rstrip().endswith('}'):
    # remove final enum-closing brace so we can append it ourselves
    consolidation = consolidation.rstrip()[:-1]
source = (ROOT / "Nugget/Core/PosterBoardStore.swift").read_text()
source += "\nenum PosterBoardBackup {\n" + consolidation + "\n}\n"
source += (ROOT / "scripts/posterboard-backup-check.swift").read_text()
with tempfile.TemporaryDirectory(prefix="posterboard-backup-") as work:
    main = Path(work) / "main.swift"
    binary = Path(work) / "check"
    main.write_text(source)
    swiftc = ["xcrun", "swiftc"] if subprocess.run(["which", "xcrun"], capture_output=True).returncode == 0 else ["swiftc"]
    subprocess.run(swiftc + ["-swift-version", "5", str(main), "-o", str(binary)], check=True)
    subprocess.run([str(binary)], check=True)
