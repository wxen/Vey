"""Tools shared by the Android NDK and Windows LLVM-MinGW builds."""
from __future__ import annotations
import concurrent.futures
import hashlib
import os
from pathlib import Path
import shutil
import subprocess

ROOT = Path(__file__).resolve().parents[2]
SHARED = ROOT / "platforms/shared"
BRAND = ROOT / "brand"
SDK_ROOT = Path(os.getenv("VEY_SDK_ROOT", ROOT / "vendor")).resolve()
SDK_FILES = {
    "agents-sdk": "agents.cpp",
    "ai-providers-sdk": "ai_providers.cpp",
    "mcp-tools-sdk": "tools.cpp",
}


def compile_core(compiler: Path | str, out: Path, native: list[Path], flags: list[str], jobs: int) -> list[Path]:
    """Compile separate translation units and reuse objects only for matching inputs."""
    out.mkdir(parents=True, exist_ok=True)
    includes = [ROOT / "vendor", SHARED / "native"]
    engine = SHARED / "native/engine.cpp"
    sources = [engine, *native]
    inputs = [ROOT / "vendor/nlohmann/json.hpp", *sorted((SHARED/"native").glob("*.h*"))]
    for folder in sorted({path.parent for path in native}):
        inputs.extend(sorted(folder.glob("*.h*")))
    for name, filename in SDK_FILES.items():
        sdk = SDK_ROOT / name
        sources.append(sdk / "src" / filename)
        includes.append(sdk / "include")
        inputs.extend(sorted((sdk / "include").rglob("*.h*")))
        inputs.extend(sorted((sdk / "src").rglob("*.h*")))
    options = [str(compiler), "-std=c++17", "-Os", "-DNDEBUG", "-fvisibility=hidden", "-ffunction-sections",
               "-fdata-sections", "-fstack-protector-strong", *flags, *["-I"+str(path) for path in includes]]
    fingerprint = hashlib.sha256(repr(options).encode())
    fingerprint.update(subprocess.check_output([str(compiler), "--version"]))
    for path in inputs:
        fingerprint.update(path.read_bytes())

    def one(source: Path) -> Path:
        digest = fingerprint.copy()
        if source == engine:
            # The coordinator also includes headers outside the platform
            # tree. The host and SDK objects do not depend on these files.
            for header in sorted((ROOT / "core/include").rglob("*.h*")):
                data = header.read_bytes()
                digest.update(repr((header.relative_to(ROOT).as_posix(), len(data))).encode())
                digest.update(data)
        digest.update(source.read_bytes())
        key = digest.hexdigest()
        obj, stamp = out / (source.stem + ".o"), out / (source.stem + ".sha256")
        if not (obj.is_file() and stamp.exists() and stamp.read_text() == key):
            subprocess.run([*options, "-c", source, "-o", obj], check=True)
            stamp.write_text(key)
        return obj

    with concurrent.futures.ThreadPoolExecutor(max_workers=max(1,jobs)) as executor:
        return list(executor.map(one,sources))


def resize_png(source: Path, destination: Path, side: int) -> None:
    """Create platform renditions of the code-rendered, reserved app artwork."""
    destination.parent.mkdir(parents=True, exist_ok=True)
    if shutil.which("sips"):
        subprocess.run(["sips","-z",str(side),str(side),source,"--out",destination],
                       stdout=subprocess.DEVNULL,check=True)
    else:
        subprocess.run(["magick",source,"-resize",f"{side}x{side}",destination],check=True)


def stage_web(directory: Path, alternate: bool) -> None:
    directory.mkdir(parents=True, exist_ok=True)
    for name in ("index.html","app.css","words.js","transfer.js","transfer-ui.js","app.js"):
        shutil.copy2(SHARED/"ui"/name,directory/name)
    resize_png(BRAND/"Icon.png",directory/"mark.png",192)
    if alternate:
        # The APK and Android App Bundle use this same asset set.
        for name in ("PRIVACY.md","PRIVACY.zh-CN.md","PRIVACY.ja.md"):
            shutil.copyfile(ROOT/name,directory/name)
        resize_png(BRAND/"Fold.png",directory/"fold.png",144)
        resize_png(BRAND/"Bloom.png",directory/"bloom.png",144)


def notices(directory: Path) -> None:
    directory.mkdir(parents=True, exist_ok=True)
    for name in SDK_FILES:
        shutil.copy2(SDK_ROOT/name/"LICENSE",directory/(name+".txt"))
    shutil.copy2(ROOT/"vendor/nlohmann/LICENSE.MIT",directory/"json.txt")
    shutil.copy2(BRAND/"NOTICE.md",directory/"brand.txt")
    shutil.copy2(SHARED/"native/Unicode.txt",directory/"Unicode.txt")
    shutil.copy2(ROOT/"LICENSE",directory/"Vey.txt")
