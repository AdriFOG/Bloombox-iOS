#!/usr/bin/env python3
"""Guard the fast IPA build against the stalled compiler-cache configuration."""
from pathlib import Path

workflow = (Path(__file__).resolve().parents[2] / ".github/workflows/fast-fixes.yml").read_text()
start = workflow.index("      - name: Archive fresh Release iOS arm64 app")
end = workflow.index("      - name: Pack native archive and checksum", start)
archive = workflow[start:end]

assert "timeout-minutes: 70" in archive
assert "COMPILATION_CACHE_ENABLE_CACHING=NO" in archive
assert "-jobs 4" in archive
assert 'tee "$log"' in archive
assert "set -euo pipefail" in archive
assert "if xcodebuild archive" in archive
assert "Fast-fix archive failed. Compiler errors:" in archive
assert "COMPILATION_CACHE_ENABLE_CACHING=YES" not in workflow
assert "Restore verified Xcode compiler cache" not in workflow
assert "Save Xcode cache for subsequent fixes" not in workflow
assert "Tests/app-data-reset/test_contract.py" in workflow
assert "Tests/fast-build/test_contract.py" in workflow

print("Fast IPA Archive: uncached, bounded and compiler errors streamed.")
