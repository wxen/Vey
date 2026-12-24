#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Verify both packaged copies against the reviewed profile-1 catalog bytes."""
import argparse
import hashlib
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--index", type=Path, help="also compare a reviewed vey-plugins checkout")
    args = parser.parse_args()
    body = (ROOT / "platforms/apple/Resources/OfficialCatalog.json").read_bytes()
    header = (ROOT / "platforms/shared/native/catalog-offline.h").read_bytes()
    digest = hashlib.sha256(body).hexdigest()
    start = b'inline constexpr char offline[] = R"VEY_CATALOG('
    end = b')VEY_CATALOG";'
    if (not header.startswith(b"// Generated from a reviewed Vey profile-1 index. SHA-256 " + digest.encode() + b"\n")
            or header.count(start) != 1 or header.count(end) != 1
            or header.split(start, 1)[1].split(end, 1)[0] != body):
        raise SystemExit("Apple and shared catalog snapshots differ")
    if args.index and body != args.index.read_bytes():
        raise SystemExit("Review and refresh both catalog snapshots")
    if len(body) > 512 * 1024:
        raise SystemExit("Catalog exceeds the profile limit")
    catalog = json.loads(body)
    items = {item["id"]: item["adapter"] for item in catalog["plugins"]}
    if (catalog["schema"] != 1 or len(items) != len(catalog["plugins"])
            or items.get("local-text") != "openai" or items.get("sub2api") != "sub2api"):
        raise SystemExit("Required adapter missing or changed")
    print(f"Matched {len(items)} packaged connectors at {digest}")


if __name__ == "__main__":
    main()
