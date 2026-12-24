#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Build the reviewed Qwen3 text-only setup in an operator-selected new directory."""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import platform
import shutil
import subprocess
import sys
import tarfile
import tempfile
import urllib.request
from pathlib import Path

ENGINE = "7b923e60af99239b876f33c192b736623ab573cf"
MODEL = "23749fefcc72300e3a2ad315e1317431b06b590a"
GGUF = "Qwen3-0.6B-Q8_0.gguf"
HF = "https://huggingface.co/Qwen/Qwen3-0.6B-GGUF/resolve/" + MODEL + "/"
INPUTS = {
    "source.tgz": ("https://codeload.github.com/ggml-org/llama.cpp/tar.gz/" + ENGINE,
                   "f9de435f3b356d0be32198a3db551c100dcf2f6a4c85afb9c0f69a986a422fc0", 60 * 1024**2),
    GGUF: (HF + GGUF, "9465e63a22add5354d9bb4b99e90117043c7124007664907259bd16d043bb031", 639446688),
    "Qwen3-LICENSE": (HF + "LICENSE",
                      "5de36594c10839788a8c589443a8ef9d8b8d17c65a1b5807206ae037fc36c6bd", 65536),
}
FLAGS = [
    "-DCMAKE_BUILD_TYPE=Release", "-DCMAKE_OSX_ARCHITECTURES=arm64", "-DCMAKE_OSX_DEPLOYMENT_TARGET=14.0",
    "-DBUILD_SHARED_LIBS=OFF", "-DGGML_METAL=ON", "-DGGML_METAL_EMBED_LIBRARY=ON",
    "-DGGML_BLAS=OFF", "-DGGML_ACCELERATE=ON", "-DGGML_OPENMP=OFF", "-DGGML_RPC=OFF",
    "-DLLAMA_OPENSSL=OFF", "-DLLAMA_BUILD_APP=OFF", "-DLLAMA_BUILD_COMMON=ON",
    "-DLLAMA_BUILD_TOOLS=ON", "-DLLAMA_BUILD_SERVER=ON", "-DLLAMA_BUILD_UI=OFF",
    "-DLLAMA_USE_PREBUILT_UI=OFF", "-DLLAMA_CONNECT=OFF", "-DLLAMA_BUILD_TESTS=OFF",
    "-DLLAMA_BUILD_EXAMPLES=OFF", "-DGGML_CCACHE=OFF",
    "-DLLAMA_BUILD_IS_DEV=OFF", "-DLLAMA_BUILD_NUMBER=0", "-DLLAMA_BUILD_COMMIT=" + ENGINE[:12],
    "-DFETCHCONTENT_FULLY_DISCONNECTED=ON",
]


class HTTPSOnly(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        if not newurl.startswith("https://"):
            raise ValueError("Refusing a redirect without HTTPS")
        return super().redirect_request(req, fp, code, msg, headers, newurl)


def obtain(folder: Path, cache: Path | None, name: str) -> Path:
    url, digest, limit = INPUTS[name]
    result = folder / name
    stream = (cache / name).open("rb") if cache else urllib.request.build_opener(HTTPSOnly()).open(url, timeout=90)
    with stream, result.open("xb") as output:
        seen = 0
        checksum = hashlib.sha256()
        while block := stream.read(1024 * 1024):
            seen += len(block)
            if seen > limit:
                raise RuntimeError("Unexpected file size for " + name)
            checksum.update(block)
            output.write(block)
    if checksum.hexdigest() != digest:
        raise RuntimeError("Digest mismatch for " + name)
    return result


def build(target: Path, cache: Path | None) -> None:
    if sys.platform != "darwin" or platform.machine() != "arm64":
        raise SystemExit("This example targets Apple Silicon on macOS.")
    for utility in ("cmake", "ninja", "xcrun"):
        if not shutil.which(utility):
            raise SystemExit("Install the required build tool first: " + utility)
    target = target.expanduser().absolute()
    if target.exists() or target.is_symlink():
        raise SystemExit("Choose a new destination")
    target.parent.mkdir(parents=True, exist_ok=True)
    os.umask(0o077)
    with tempfile.TemporaryDirectory(prefix="vey-build-", dir=target.parent) as tmp:
        base = Path(tmp)
        source = obtain(base, cache, "source.tgz")
        model = obtain(base, cache, GGUF)
        license_file = obtain(base, cache, "Qwen3-LICENSE")
        with tarfile.open(source) as archive:
            entries = archive.getmembers()
            if sum(x.size for x in entries) > 380 * 1024**2:
                raise ValueError("Unexpected source size")
            for entry in entries:
                if Path(entry.name).parts[0] != "llama.cpp-" + ENGINE:
                    raise ValueError("Unexpected release layout")
            archive.extractall(base, filter="data")
        (base / ("llama.cpp-" + ENGINE)).rename(base / "source")
        subprocess.run(["cmake", "-G", "Ninja", "-S", "source", "-B", "build", *FLAGS], cwd=base, check=True)
        subprocess.run(["cmake", "--build", "build", "--target", "llama-server", "--parallel", "3"],
                       cwd=base, check=True)
        package = base / "package"
        package.mkdir(mode=0o700)
        executable = package / "llama-server"
        shutil.copyfile(base / "build/bin/llama-server", executable)
        executable.chmod(0o700)
        model.rename(package / GGUF)
        license_file.rename(package / "Qwen3-LICENSE")
        shutil.copyfile(base / "source/LICENSE", package / "llama.cpp-LICENSE")
        shutil.copytree(base / "source/licenses", package / "upstream-licenses")
        with executable.open("rb") as f:
            local_digest = hashlib.file_digest(f, "sha256").hexdigest()
        manifest = {"engine": ENGINE, "model": MODEL, "inputs": {k: v[1] for k, v in INPUTS.items()},
                    "binary": local_digest, "architecture": platform.machine()}
        (package / "build.json").write_text(json.dumps(manifest, indent=2) + "\n")
        if target.exists() or target.is_symlink():
            raise RuntimeError("Destination changed while building")
        package.rename(target)
    print("Ready for local use. Preserve all third-party notices when copying a build.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path)
    parser.add_argument("--cache", help="Read three pinned inputs locally without downloading", type=Path)
    args = parser.parse_args()
    build(args.directory, args.cache)
