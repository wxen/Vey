#!/bin/sh
# SPDX-License-Identifier: MIT
# Build one pinned CPU-only server in a new private directory. Nothing is installed.
set -eu
umask 077
[ "$#" = 1 ] || { echo "Usage: sh build_whisper.sh NEW_DIRECTORY" >&2; exit 2; }
out=$1
cmake=${CMAKE:-}
archive=${WHISPER_ARCHIVE:-}
weights=${WHISPER_TINY:-}
small=${WHISPER_SMALL:-}
for path in "$cmake" "$archive" "$weights" "$small"; do
    case "$path" in ""|/*) ;; *) echo "Use absolute paths for local inputs." >&2; exit 2;; esac
done
if [ -z "$cmake" ] && [ "${PRIVATE_MAC_CMAKE:-0}" != 1 ]; then
    cmake=$(command -v cmake) || { echo "Set CMAKE to a CMake executable or opt into PRIVATE_MAC_CMAKE=1 on macOS." >&2; exit 2; }
fi
mkdir -- "$out"
cd -- "$out"
mkdir tmp home
export TMPDIR="$PWD/tmp" CLANG_MODULE_CACHE_PATH="$PWD/tmp/modules" HOME="$PWD/home"
export GIT_CEILING_DIRECTORIES="$PWD"
commit=96ec4d9823e9d0211944172da35f9f29134af990
revision=5359861c739e955e79d9a303bcbc70fb988958b1

fetch() {
    curl -q --fail --silent --show-error --location --proto '=https' --proto-redir '=https' \
        --connect-timeout 15 --max-time 180 --max-filesize "$1" --output "$2" "$3"
}
verify() {
    python3 -B - "$1" "$2" "$3" <<'PY'
from pathlib import Path
import hashlib, sys
path = Path(sys.argv[1])
if not path.is_file() or path.stat().st_size != int(sys.argv[2]):
    sys.exit("Unexpected artifact size")
h = hashlib.sha256()
with path.open("rb") as stream:
    for block in iter(lambda: stream.read(1024*1024), b""):
        h.update(block)
if h.hexdigest() != sys.argv[3]:
    sys.exit("Unexpected artifact digest")
PY
}
if [ -z "$cmake" ]; then
    [ "$(uname -s)" = Darwin ] || { echo "Private wheel requires macOS." >&2; exit 2; }
    fetch 48001731 cmake.whl 'https://files.pythonhosted.org/packages/99/3b/6ed408a99709808df4014bead522e075f0e8d1100e6d886eb5bc30fee04e/cmake-3.31.10-py3-none-macosx_10_10_universal2.whl'
    verify cmake.whl 48001731 ad697643a00d9ba85179590a383c4f7401169b55ebf4b8b2938daf28c6bdeb6d
    python3 -B - <<'PY'
import zipfile
with zipfile.ZipFile("cmake.whl") as package:
    for member in package.infolist():
        if member.filename == "cmake/data/bin/cmake" or member.filename.startswith("cmake/data/share/cmake-3.31/"):
            package.extract(member)
PY
    cmake="$PWD/cmake/data/bin/cmake"
    chmod 700 "$cmake"
    rm cmake.whl
fi
"$cmake" --version
if [ -n "$archive" ]; then
    cp "$archive" source.tar.gz
else
    fetch 10070481 source.tar.gz "https://codeload.github.com/ggml-org/whisper.cpp/tar.gz/$commit"
fi
verify source.tar.gz 10070481 4d46e659151f31535b3947e322a58b0c604d3cbe93dfb284294e989a19d25ad7
if [ -n "$weights" ]; then
    cp "$weights" ggml-tiny-q5_1.bin
else
    fetch 32152673 ggml-tiny-q5_1.bin "https://huggingface.co/ggerganov/whisper.cpp/resolve/$revision/ggml-tiny-q5_1.bin"
fi
verify ggml-tiny-q5_1.bin 32152673 818710568da3ca15689e31a743197b520007872ff9576237bda97bd1b469c3d7
if [ "${WITH_SMALL:-0}" = 1 ]; then
    if [ -n "$small" ]; then
        cp "$small" ggml-small-q5_1.bin
    else
        fetch 190085487 ggml-small-q5_1.bin "https://huggingface.co/ggerganov/whisper.cpp/resolve/$revision/ggml-small-q5_1.bin"
    fi
    verify ggml-small-q5_1.bin 190085487 ae85e4a935d7a567bd102fe55afc16bb595bdb618e11b2fc7591bc08120411bb
fi
python3 -B - "$commit" <<'PY'
from pathlib import Path, PurePosixPath
import shutil, sys, tarfile
root = "whisper.cpp-" + sys.argv[1]
skip = {"samples", "tests", "bindings", "models", "docs", ".github", "examples_old"}
with tarfile.open("source.tar.gz", mode="r:gz") as pack:
    for member in pack:
        if not member.isfile():
            continue
        path = PurePosixPath(member.name)
        if path.is_absolute() or ".." in path.parts or path.parts[0] != root:
            sys.exit("Unexpected archive path")
        suffix = path.relative_to(root)
        if set(suffix.parts) & skip and str(suffix) != "bindings/javascript/package-tmpl.json":
            continue
        target = Path("source") / suffix
        target.parent.mkdir(parents=True, exist_ok=True)
        with pack.extractfile(member) as src, target.open("xb") as dest:
            shutil.copyfileobj(src, dest)
        target.chmod(0o700 if member.mode & 0o111 else 0o600)
PY
flags="-DCPPHTTPLIB_PAYLOAD_MAX_LENGTH=1048576 -DCPPHTTPLIB_MULTIPART_FORM_DATA_FILE_MAX_COUNT=16 -DCPPHTTPLIB_THREAD_POOL_COUNT=2"
"$cmake" -S source -B build -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_DISABLE_FIND_PACKAGE_Git=ON -DGIT_EXE:FILEPATH=OFF -DGIT_EXECUTABLE:FILEPATH=OFF \
    -DBUILD_SHARED_LIBS=OFF -DWHISPER_BUILD_IS_DEV=OFF -DWHISPER_BUILD_COMMIT="$commit" \
    -DCMAKE_CXX_FLAGS="$flags" -DWHISPER_BUILD_TESTS=OFF -DWHISPER_BUILD_EXAMPLES=ON \
    -DWHISPER_BUILD_SERVER=ON -DWHISPER_CURL=OFF -DWHISPER_SDL2=OFF -DWHISPER_COREML=OFF \
    -DGGML_METAL=OFF -DGGML_OPENMP=OFF -DGGML_ACCELERATE=ON -DGGML_CCACHE=OFF -DGGML_NATIVE=OFF
"$cmake" --build build --config Release --target whisper-server --parallel 3
test -x build/bin/whisper-server
