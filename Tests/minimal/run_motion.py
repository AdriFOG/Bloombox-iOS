"""Exercise the real motion curves with Swift/Foundation, without building the iOS app."""
from pathlib import Path
import subprocess
import sys
import tempfile

tests = Path(__file__).resolve().parent
path = tests.parents[1] / "LiveContainerSwiftUI/Views/BloomBox/BloomBoxMinimalMotion.swift"
motion = path.read_text().split("enum MinimalMotion {", 1)[1].split("\nstruct MinimalDrawerDrag", 1)[0]
motion = "\n".join(line for line in motion.splitlines() if "= Animation." not in line)
with tempfile.TemporaryDirectory() as d:
    script = Path(d) / "motion.swift"
    script.write_text("import Foundation\nenum MinimalMotion {\n" + motion + "\n" + (tests / "motion_cases.swift").read_text())
    subprocess.run([sys.argv[1] if len(sys.argv) > 1 else "swift", "-module-cache-path", d, str(script)], check=True)
