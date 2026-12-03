#!/usr/bin/env python3
"""Canonical PsychopatzCore test runner delegating to tools/test_kernel."""

from __future__ import annotations

import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from tools.test_kernel.py.unified_runner import run_repo_tests


if __name__ == "__main__":
    raise SystemExit(run_repo_tests(ROOT, sys.argv[1:]))
