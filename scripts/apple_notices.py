#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Build the offline license page from the exact reviewed notices."""
import argparse
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def assemble():
    output = ["Vey and its SDKs"]
    license_text = (ROOT / "LICENSE").read_text(encoding="utf-8").rstrip()
    shared = []
    other = []
    for path in sorted((ROOT / "vendor").glob("*/LICENSE*")):
        text = path.read_text(encoding="utf-8").rstrip()
        if text == license_text:
            shared.append(path.parent.name)
        else:
            name = "nlohmann/json" if path.parent.name == "nlohmann" else path.parent.name
            other += [name, text]
    output += [", ".join(shared), license_text, *other, "Unicode character data"]
    output += [(ROOT / "platforms/shared/native/Unicode.txt").read_text(encoding="utf-8").rstrip()]
    output += [(ROOT / "brand/NOTICE.md").read_text(encoding="utf-8").lstrip("# ").rstrip()]
    body = "\n".join(line.rstrip() for line in "\n\n".join(output).splitlines())
    return (body + "\n").encode("utf-8")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    target = ROOT / "platforms/apple/Resources/Notices.txt"
    expected = assemble()
    if args.check:
        if target.read_bytes() != expected:
            raise SystemExit("Regenerate the bundled notices with scripts/apple_notices.py")
        print("Matched Apple notices against project, SDK, parser, Unicode and brand files")
    else:
        target.write_bytes(expected)


if __name__ == "__main__":
    main()
