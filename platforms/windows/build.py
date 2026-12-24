#!/usr/bin/env python3
"""Cross-build Vey with LLVM-MinGW. Package with Microsoft's MSIX SDK."""
from __future__ import annotations
import argparse
from pathlib import Path
import shutil
import struct
import subprocess
import sys
import tempfile
import zipfile

from dependencies import CURL_VERSION, deps
from bundle import package_bundle
HERE = Path(__file__).resolve().parent
sys.path.insert(0,str(HERE.parent/"shared"))
from build_support import BRAND, ROOT, compile_core, notices, resize_png, stage_web

MACHINES = {"x64":"x86_64","arm64":"aarch64"}
VERSION = "1.2.0.0"


def icon(folder: Path) -> None:
    sizes = (16,24,32,48,64,128,256)
    result = bytearray(struct.pack("<HHH",0,1,len(sizes)))
    entries = bytearray()
    for size in sizes:
        file = folder/f"icon{size}.png"
        resize_png(BRAND/"Icon.png",file,size)
        data = file.read_bytes()
        result += struct.pack("<BBBBHHII",size % 256,size % 256,0,0,1,32,len(data),
                              6 + 16*len(sizes) + len(entries))
        entries += data
    (folder/"Vey.ico").write_bytes(result+entries)


def compile_app(args, arch: str, work: Path) -> Path:
    triplet = MACHINES[arch]+"-w64-mingw32"
    compiler = triplet+"-clang++"
    lib,webview = deps(args.cache,arch,triplet,args.jobs)
    curl = args.cache/f"curl-{CURL_VERSION}"
    binaries = work/"payload"
    binaries.mkdir()
    icon(work)
    for item in ["Vey.manifest","Vey.rc"]:
        shutil.copy2(HERE/item,work/item)
    subprocess.run([triplet+"-windres","-I.", "-i","Vey.rc","-o","Vey.res.o","-O","coff"],cwd=work,check=True)
    flags = ["-DUNICODE","-D_UNICODE","-D_WIN32_WINNT=0x0A00","-DNTDDI_VERSION=0x0A000006",
             "-DCURL_STATICLIB","-I"+str(curl/"include"),"-I"+str(webview/"build/native/include")]
    objects = compile_core(compiler,args.build/arch,sorted((HERE/"src").glob("*.cpp")),flags,args.jobs)
    subprocess.run([compiler,"-static","-municode","-mwindows","-Wl,--gc-sections,--dynamicbase,--nxcompat",
                    "-Wl,--high-entropy-va","-s",*objects,work/"Vey.res.o",lib,"-lsapi","-lwindowscodecs","-lole32","-loleaut32",
                    "-luuid","-ldwmapi","-lshell32","-lgdi32","-ladvapi32","-lbcrypt","-lcrypt32","-lsecur32",
                    "-lws2_32","-liphlpapi","-o",binaries/"Vey.exe"],check=True)
    shutil.copy2(webview/"build/native"/arch/"WebView2Loader.dll",binaries/"WebView2Loader.dll")
    credits = binaries/"notices"
    notices(credits)
    shutil.copy2(curl/"COPYING",credits/"curl.txt")
    shutil.copy2(webview/"LICENSE.txt",credits/"WebView2.txt")
    llvm = Path(shutil.which(compiler)).parent.parent
    shutil.copy2(llvm/"LICENSE.TXT",credits/"LLVM-MinGW.txt")
    return binaries


def make_package(args, arch: str, work: Path, packages: Path) -> None:
    payload = compile_app(args,arch,work)
    stage_web(payload/"ui",False)
    label = f"Vey-{VERSION}-{arch}"
    with zipfile.ZipFile(args.output/(label+".zip"),"w",compression=zipfile.ZIP_DEFLATED) as package:
        for file in sorted(payload.rglob("*")):
            if file.is_file(): package.write(file,Path("Vey")/file.relative_to(payload))
    if args.portable_only: return
    manifest = (HERE/"AppxManifest.xml").read_text(encoding="utf-8")
    manifest = manifest.replace('ProcessorArchitecture="x64"',f'ProcessorArchitecture="{arch}"')
    (payload/"AppxManifest.xml").write_text(manifest,encoding="utf-8")
    for name,size in [("Small",44),("StoreLogo",50),("Tile",150)]:
        resize_png(BRAND/"Icon.png",payload/"Assets"/(name+".png"),size)
    package_path = packages/(label+".msix")
    subprocess.run([args.makemsix,"pack","-d",payload,"-p",package_path],check=True)
    unpacked = work/"verified"
    subprocess.run([args.makemsix,"unpack","-p",package_path,"-d",unpacked,"-ss"],check=True)
    for file in payload.rglob("*"):
        if file.is_file() and (unpacked/file.relative_to(payload)).read_bytes() != file.read_bytes():
            raise ValueError(f"Package round-trip failed for {file.name}")
    shutil.copy2(package_path,args.output/package_path.name)


def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("--build",type=Path,default=ROOT/".build/windows")
    p.add_argument("--output",type=Path,default=ROOT/".build/windows/dist")
    p.add_argument("--cache",type=Path,default=ROOT/".build/windows/dependencies")
    p.add_argument("--arch",nargs="+",choices=tuple(MACHINES),default=["x64","arm64"])
    p.add_argument("--makemsix",default="makemsix")
    p.add_argument("--portable-only",action="store_true")
    p.add_argument("--jobs",type=int,default=3)
    args=p.parse_args()
    for key in ("build","output","cache"):
        directory=getattr(args,key).resolve()
        directory.mkdir(exist_ok=True,parents=True)
        setattr(args,key,directory)
    with tempfile.TemporaryDirectory(dir=args.build) as temp:
        root = Path(temp)
        packages = root/"packages"
        packages.mkdir()
        for arch in dict.fromkeys(args.arch):
            work = root/arch
            work.mkdir()
            make_package(args,arch,work,packages)
        if len(set(args.arch)) > 1 and not args.portable_only:
            bundle = root/f"Vey-{VERSION}.msixbundle"
            package_bundle(args.makemsix,packages,bundle,VERSION)
            subprocess.run([args.makemsix,"unbundle","-p",bundle,"-d",root/"bundle",
                            "-ss","-extract-all","-sp","-sl"],check=True)
            with zipfile.ZipFile(bundle) as z:
                for file in packages.glob("*.msix"):
                    if z.read(file.name)!=file.read_bytes(): raise ValueError("Bundle mismatch")
            shutil.copy2(bundle,args.output/bundle.name)
    print(args.output)


if __name__=="__main__":
    main()
