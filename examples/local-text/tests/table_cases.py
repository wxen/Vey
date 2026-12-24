# SPDX-License-Identifier: MIT
"""Produce the earlier long-table diagnostic in the notebook host's input format."""
from __future__ import annotations

import json
import sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parent))
from recall import samples


def inputs():
    result = []
    for n, (language, _, _, query, expected) in enumerate(samples(), 1):
        notes, question = query.rsplit("\n\n", 1)
        result.append({"id": f"T{n:02}", "language": language, "notes": notes.splitlines(),
                       "expected": expected, "question": question, "category": "long"})
    return result


if __name__ == "__main__":
    print(json.dumps({"cases": inputs()}, ensure_ascii=False, indent=2))
