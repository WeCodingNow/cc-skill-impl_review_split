#!/usr/bin/env python3
"""
Install this extension: the impl-review-reviewer and impl-review-feature
skills, from the reviewer/ and feature/ directories.
"""

from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parent / "vendor" / "extension-installer"))
import installer

CONFIG = {
    "entries": [
        {"kind": "skill", "source": "reviewer", "name": "impl-review-reviewer"},
        {"kind": "skill", "source": "feature", "name": "impl-review-feature"},
    ],
}

raise SystemExit(installer.main(extension_root=Path(__file__).resolve().parent, config=CONFIG))
