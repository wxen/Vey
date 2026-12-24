#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Reconstruct only the locked retrieval source inputs in a new directory, offline."""
import argparse
from hashlib import sha256
import json
import os
from pathlib import Path
import re
import subprocess

REV = "0eb9ca0907e7cdbcba98400be58ca22a91ad5a92"
LOCK = "tests/apple-recall/results/sources.json"
LOCK_SHA = "88f271406566955ae523325a3b577cebc1b0b5b659e6df47001c44165b9372c3"
RANK = "vendor/agents-sdk/src/agents.cpp"
PARTS = Path(__file__).resolve().parent / "fragments"


def verified(data, digest, label):
    found = sha256(data).hexdigest()
    if found != digest:
        raise SystemExit(f"SHA-256 mismatch for {label}. Expected {digest}, found {found}.")
    return data


def local(root, name):
    path = root / name
    if path.resolve() != path or not path.is_file():
        raise SystemExit(f"Expected a regular checkout file at {name}.")
    return path.read_bytes()


def historical(root, name):
    env = {k:v for k,v in os.environ.items() if not k.startswith("GIT_")}
    env.update(GIT_ALLOW_PROTOCOL="", GIT_NO_LAZY_FETCH="1", GIT_OPTIONAL_LOCKS="0",
               GIT_TERMINAL_PROMPT="0", GIT_CONFIG_NOSYSTEM="1", GIT_CONFIG_GLOBAL=os.devnull)
    cmd = ["git", "--no-pager", "--no-replace-objects", "-c", "protocol.allow=never",
           "show", "--no-ext-diff", "--no-textconv", REV + ":" + name]
    result = subprocess.run(cmd, cwd=root, env=env, stdin=subprocess.DEVNULL,
                            stdout=subprocess.PIPE, stderr=subprocess.PIPE, check=False)
    if result.returncode:
        raise SystemExit(f"Cannot read {REV}:{name}. A local Git object with its blobs is required.")
    return result.stdout


def fragment(data, old, new):
    # The six pinned zero-context hunks only replace or delete text in agents.cpp.
    rows = local(PARTS, f"{old}-to-{new}.patch").splitlines(keepends=True)
    headers = [f"--- {old}/{RANK}\n".encode(), f"+++ {new}/{RANK}\n".encode()]
    if rows[:2] != headers:
        raise SystemExit("Unexpected fragment headers.")
    lines, i, shift = data.splitlines(keepends=True), 2, 0
    while i < len(rows):
        header = re.fullmatch(rb"@@ -(\d+)(?:,(\d+))? \+(\d+)(?:,(\d+))? @@\n", rows[i])
        if not header:
            raise SystemExit("Invalid change fragment.")
        start, count, dest, size = (int(v or 1) for v in header.groups())
        pos = start - 1 + shift
        removed = rows[i+1:i+1+count]
        added = rows[i+1+count:i+1+count+size]
        if (pos < 0 or not count or dest != pos + int(size > 0)
                or removed != [b"-" + x for x in lines[pos:pos+count]]
                or len(added) != size or any(not x.startswith(b"+") for x in added)):
            raise SystemExit(f"Fragment does not match {old} at line {start}.")
        lines[pos:pos+count] = [x[1:] for x in added]
        shift += size - count
        i += count + size + 1
    return b"".join(lines)


def build(root, output):
    if output.exists() or output.is_symlink() or not output.parent.is_dir():
        raise SystemExit("Choose a new directory under an existing parent.")
    # Verify the exact allowlist before consulting Git or reading checkout sources.
    lock = json.loads(verified(local(root, LOCK), LOCK_SHA, LOCK))
    shared, variants = lock["shared"], lock["per_snapshot"]
    original = {p:verified(historical(root,p), h, f"{REV}:{p}")
                for p,h in {**shared, **variants["release"]}.items()}
    current = {p:verified(local(root,p), h, p) for p,h in variants["final"].items()}
    common = {p:original[p] for p in shared}
    trees = {"release":original, "final":{**common, **current}}
    for old,new in [("final","second"), ("second","first")]:
        ranker = fragment(trees[old][RANK],old,new)
        trees[new] = {**trees[old], RANK:verified(ranker, variants[new][RANK], new + "/" + RANK)}
    for name, files in trees.items():
        expected = {**shared, **variants[name]}
        if files.keys() != expected.keys():
            raise SystemExit(f"Unexpected file set in {name}.")
        for path,data in files.items():
            verified(data, expected[path], name + "/" + path)
    # Publication starts only after every source has passed preflight.
    output.mkdir(mode=0o700)
    for name in ["release","first","second","final"]:
        folder = output / ("baseline" if name == "release" else name)
        for path,data in trees[name].items():
            target = folder / path
            target.parent.mkdir(parents=True, exist_ok=True)
            with target.open("xb") as file:
                file.write(data)
            verified(target.read_bytes(), variants[name].get(path, shared.get(path)), str(target))
        print(f"{folder.name}: verified {len(trees[name])} source files")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path, help="New scratch directory. Existing paths are refused.")
    parser.add_argument("--repo", type=Path, default=Path.cwd(), help="Local Vey checkout")
    args = parser.parse_args()
    try:
        build(args.repo.resolve(strict=True), args.output.absolute())
    except OSError as exc:
        parser.exit(1, f"Could not reconstruct source inputs. {exc}\n")
