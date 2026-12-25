#!/usr/bin/env python3
"""
Exports the full codebase into 4 role-based review bundle parts using tools/export_review_bundle.py:
  Part 1: client          -> <out-dir>/audit_code_part1_client_ui.txt
  Part 2: server          -> <out-dir>/audit_code_part2_server_core.txt
  Part 3: shared          -> <out-dir>/audit_code_part3_shared_math.txt
  Part 4: tests_tools_cfg -> <out-dir>/audit_code_part4_tests_tools_cfg.txt
"""

from __future__ import annotations

import argparse
import subprocess
import sys
from pathlib import Path

PARTS = [
    ("client", "audit_code_part1_client_ui.txt"),
    ("server", "audit_code_part2_server_core.txt"),
    ("shared", "audit_code_part3_shared_math.txt"),
    ("tests_tools_cfg", "audit_code_part4_tests_tools_cfg.txt"),
]


def main() -> int:
    parser = argparse.ArgumentParser(description="Export codebase into 4 role-based bundle parts.")
    parser.add_argument(
        "--out-dir",
        default="dist",
        help="Output directory for the 4 bundle files (default: dist)",
    )
    args = parser.parse_args()

    repo_root = Path(__file__).resolve().parent.parent
    bundler = Path(__file__).resolve().parent / "export_review_bundle.py"
    out_dir = Path(args.out_dir)
    if not out_dir.is_absolute():
        out_dir = repo_root / out_dir
    out_dir.mkdir(parents=True, exist_ok=True)

    for group, filename in PARTS:
        out_file = out_dir / filename
        cmd = [
            sys.executable,
            str(bundler),
            "--mode",
            "code",
            "--group",
            group,
            "--out",
            str(out_file),
        ]
        result = subprocess.run(cmd, cwd=str(repo_root), check=False)
        if result.returncode != 0:
            return result.returncode

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
