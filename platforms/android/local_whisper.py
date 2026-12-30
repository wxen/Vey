# SPDX-License-Identifier: MIT
"""Optional APK-only CPU decoder. No network or external build scripts."""
from __future__ import annotations
from concurrent.futures import ThreadPoolExecutor
from hashlib import sha256
from pathlib import Path, PurePosixPath
import os
import shutil
import subprocess
import tarfile

HERE = Path(__file__).resolve().parent / "whisper"
COMMIT = "96ec4d9823e9d0211944172da35f9f29134af990"
ARCHIVE = ("source.tar.gz", 10070481, "4d46e659151f31535b3947e322a58b0c604d3cbe93dfb284294e989a19d25ad7")
MODEL = ("ggml-tiny-q5_1.bin", 32152673, "818710568da3ca15689e31a743197b520007872ff9576237bda97bd1b469c3d7")
ASSET = "assets/voice/" + MODEL[0]


def checked_copy(directory, destination, spec):
    name, size, expected = spec
    source = directory / name
    if not source.is_file() or source.stat().st_size != size:
        raise ValueError("Missing or wrong-size " + name)
    with source.open("rb") as stream:
        data = stream.read(size + 1)
    if len(data) != size or sha256(data).hexdigest() != expected:
        raise ValueError("Unexpected SHA-256 for " + name)
    path = destination / name
    with path.open("xb") as output:
        output.write(data)
    return path


def prepare_sources(directory, work):
    root = work / "whisper"
    root.mkdir()
    archive = checked_copy(directory, root, ARCHIVE)
    with tarfile.open(archive, "r:gz") as package:
        for item in package:
            if not item.isfile():
                continue
            path = PurePosixPath(item.name)
            if not path.parts or path.parts[0] != "whisper.cpp-" + COMMIT or ".." in path.parts:
                raise ValueError("Unexpected archive path")
            suffix = path.relative_to(path.parts[0])
            if not str(suffix).startswith(("src/", "include/", "ggml/src/", "ggml/include/")) and str(suffix) != "LICENSE":
                continue
            target = root / suffix
            target.parent.mkdir(parents=True, exist_ok=True)
            with package.extractfile(item) as inp, target.open("xb") as out:
                shutil.copyfileobj(inp, out)
    (root / "ggml-version.h").write_text(
        '#pragma once\n#define GGML_VERSION "1.0.0"\n#define GGML_COMMIT "' + COMMIT + '"\n')
    return root


def prepare(directory, work):
    root = prepare_sources(directory, work)
    weights = checked_copy(directory, root, MODEL)
    (root / "exports.map").write_text("{ global: Java_app_wxen_vey_RecordingDecoder_decode; local: *; };\n")
    return root, weights


def arm64_dispatch(cpu, output):
    # Use ggml's existing two-row dispatch only in the optional Arm64 library.
    # Keep the shared extraction and the source archive unchanged for other ABIs.
    # A new upstream revision could keep both snippets but move the trait to a different type.
    data = (cpu / "ggml-cpu.c").read_bytes()
    if sha256(data).hexdigest() != "e6f33c7ecbe5eeb6cce487b6aad7ce4932800894d3e33269f0157feaaf74e769":
        raise ValueError("Review the Arm64 Q5_1 dispatch in the changed ggml-cpu.c")
    source = data.decode("utf-8")
    header = '#include "quants.h"'
    trait = """.vec_dot                  = ggml_vec_dot_q5_1_q8_1,
        .vec_dot_type             = GGML_TYPE_Q8_1,
        .nrows                    = 1,"""
    if source.count(header) != 1 or source.count(trait) != 1:
        raise ValueError("Review the pinned CPU dispatch before updating ggml")
    source = source.replace(header, header + '\nextern __typeof__(ggml_vec_dot_q5_1_q8_1) vey_q5_pair;')
    source = source.replace(trait, trait.replace("ggml_vec_dot_q5_1_q8_1", "vey_q5_pair").replace("= 1,", "= 2,"))
    target = output / "ggml-cpu.c"
    target.write_text(source, encoding="utf-8")
    return target


def compile_ggml(root, abi, clang, target_flags, jobs, sources):
    # Share the CPU units, dispatch and optimization flags with the host graph test.
    arch = "x86" if abi == "x86_64" else "arm"
    ggml = root / "ggml/src"
    cpu = ggml / "ggml-cpu"
    inputs = list(sources)
    inputs.extend(ggml / path for path in (
        "ggml.c", "ggml.cpp", "ggml-alloc.c", "ggml-backend.cpp", "ggml-backend-meta.cpp",
        "ggml-opt.cpp", "ggml-threading.cpp", "ggml-quants.c", "gguf.cpp",
        "ggml-backend-dl.cpp", "ggml-backend-reg.cpp"))
    inputs.extend(cpu / path for path in (
        "ggml-cpu.c", "ggml-cpu.cpp", "repack.cpp", "hbm.cpp", "quants.c", "traits.cpp",
        "amx/amx.cpp", "amx/mmq.cpp", "tiled/tiled.cpp", "tiled/tiled-kernel.cpp", "binary-ops.cpp",
        "unary-ops.cpp", "vec.cpp", "ops.cpp", f"arch/{arch}/quants.c", f"arch/{arch}/repack.cpp"))
    output = root / abi
    output.mkdir()
    if abi == "arm64-v8a":
        inputs[inputs.index(cpu / "ggml-cpu.c")] = arm64_dispatch(cpu, output)
        inputs.append(HERE / "arm64-pair.c")
    flags = ["-fPIC", "-O3", "-DNDEBUG", "-D_FORTIFY_SOURCE=2", "-fvisibility=hidden",
             "-fdata-sections", "-ffunction-sections", "-fstack-protector-strong",
             "-DGGML_SCHED_MAX_COPIES=4", "-DGGML_USE_CPU", "-DGGML_USE_CPU_REPACK",
             '-DWHISPER_VERSION="1.9.6"', f"-ffile-prefix-map={root}=whisper.cpp",
             f"-ffile-prefix-map={HERE}=vey"]
    if any(flag.startswith("-fsanitize=") for flag in target_flags):
        flags.remove("-D_FORTIFY_SOURCE=2")  # Apple Clang sets this to zero under ASan.
    for path in (root, root / "include", root / "src", root / "ggml", root / "ggml/include", ggml, cpu):
        flags.extend(["-I", path])

    def compile_unit(pair):
        index, path = pair
        obj = output / f"{index}.o"
        lang = ["-x", "c", "-std=gnu11", "-D_GNU_SOURCE"] if path.suffix == ".c" else ["-std=gnu++17", "-fvisibility-inlines-hidden"]
        subprocess.run([clang, *target_flags, *lang, *flags, "-c", path, "-o", obj], check=True)
        return obj

    with ThreadPoolExecutor(max_workers=max(1, min(jobs, 4))) as pool:
        return output, list(pool.map(compile_unit, enumerate(inputs)))


def library(root, abi, triple, toolchain, jobs):
    clang = toolchain / ("clang++.exe" if os.name == "nt" else "clang++")
    target = "--target=" + triple + "26"
    sources = [HERE / "decoder.cpp", root / "src/whisper.cpp", root / "src/aneforge/whisper-aneforge.cpp"]
    output, objects = compile_ggml(root, abi, clang, [target], jobs, sources)
    library = output / "libvey_whisper.so"
    subprocess.run([clang, target, "-shared", "-static-libstdc++", "-s",
                    "-Wl,--gc-sections,--exclude-libs,ALL,--build-id=sha1,-soname,libvey_whisper.so",
                    "-Wl,-z,max-page-size=16384,-z,relro,-z,now,--no-undefined",
                    "-Wl,--version-script=" + str(root / "exports.map"), *objects, "-o", library], check=True)
    return library, f"lib/{abi}/libvey_whisper.so"


def notices(root, destination):
    # The model card identifies OpenAI Whisper, converted to ggml under MIT.
    # Its license and the bundled CPU operation use the same MIT grant.
    license = (root / "LICENSE").read_text(encoding="utf-8")
    holder = "Copyright (c) 2023-2026 The ggml authors"
    if license.count(holder) != 1:
        raise ValueError("Review the pinned notices")
    notice = ("whisper.cpp and ggml\nhttps://github.com/ggml-org/whisper.cpp/tree/" + COMMIT + "\n"
              "Whisper tiny, multilingual, GGML q5_1\nhttps://github.com/openai/whisper\n"
              "https://huggingface.co/ggerganov/whisper.cpp/tree/5359861c739e955e79d9a303bcbc70fb988958b1\n\n")
    notice += license.replace(holder, holder + "\nCopyright (c) 2022 OpenAI\n"
                              "Copyright (c) 2023 Jeffrey Quesnelle and Bowen Peng")
    (destination / "whisper.txt").write_text(notice, encoding="utf-8")
