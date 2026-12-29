#!/usr/bin/env python3
"""Produce a signed APK without Gradle downloads or changes to the host SDK."""
from __future__ import annotations
import argparse
import getpass
import os
from pathlib import Path
import platform
import secrets
import shutil
import subprocess
import sys
import tempfile
import zipfile

HERE = Path(__file__).resolve().parent
sys.path.insert(0,str(HERE.parent/"shared"))
from build_support import BRAND, ROOT, compile_core, notices, resize_png, stage_web

ABIS = {"arm64-v8a":"aarch64-linux-android", "armeabi-v7a":"armv7a-linux-androideabi",
        "x86_64":"x86_64-linux-android"}


def toolchain() -> Path:
    ndk = Path(os.environ["ANDROID_NDK_HOME"]).resolve()
    tag = {"Darwin":"darwin-x86_64","Linux":"linux-x86_64","Windows":"windows-x86_64"}[platform.system()]
    return ndk / "toolchains/llvm/prebuilt" / tag / "bin"


def configure_symbols(args):
    if not args.native_symbols:
        if args.llvm_objcopy is not None:
            raise ValueError("Select native symbol support before specifying llvm-objcopy")
        return
    if getattr(args, "staging", False):
        raise ValueError("Use a production reference for symbol-enabled releases")
    name = "llvm-objcopy.exe" if os.name == "nt" else "llvm-objcopy"
    if args.llvm_objcopy is None:
        args.llvm_objcopy = toolchain() / name
    if not args.llvm_objcopy.is_file() or not os.access(args.llvm_objcopy, os.X_OK):
        raise ValueError("Select a trusted executable llvm-objcopy for native symbols")
    args.llvm_objcopy = args.llvm_objcopy.absolute()


def shared_objects(args, work: Path) -> list[tuple[Path,str]]:
    outputs = []
    for abi in args.abis:
        compiler = toolchain()/(ABIS[abi]+"26-clang++"+(".cmd" if os.name=="nt" else ""))
        objects = compile_core(compiler, args.build/abi,[HERE/"bridge.cpp"],
                               ["-fPIC","-D_FORTIFY_SOURCE=2","-fvisibility-inlines-hidden"],args.jobs)
        library = work/f"{abi}.so"
        keep = bool(getattr(args, "native_symbols", False))
        linked = work / (abi + "-linked.so") if keep else library
        symbol_flag = "-Wl,--build-id=sha1" if keep else "-s"
        subprocess.run([compiler,"-shared","-static-libstdc++","-Wl,--gc-sections,--exclude-libs,ALL",
                        "-Wl,-z,max-page-size=16384,-z,relro,-z,now,--no-undefined",
                        "-Wl,-soname,libvey.so",symbol_flag,*objects,"-o",linked],check=True)
        if keep:
            import native_symbols
            native_symbols.split(abi, linked, library, work / "symbols", args.llvm_objcopy)
        outputs.append((library,f"lib/{abi}/libvey.so"))
    return outputs


def generate_resources(work: Path) -> Path:
    root = work/"res"
    shutil.copytree(HERE/"res",root)
    for name, source, bg in [("ic_launcher","Mark","#161619"),("fold","FoldMark","#FFFEFB"),
                             ("bloom","BloomMark","#F25133")]:
        resize_png(BRAND/(source+".png"),root/"drawable-xxxhdpi"/(name+"_mark.png"),320)
        # Android 8+ adaptive icons have a 108dp canvas and a 66dp safe circle.
        (root/"drawable").mkdir(exist_ok=True)
        (root/"drawable"/(name+"_inset.xml")).write_text(
            '<inset xmlns:android="http://schemas.android.com/apk/res/android" '
            f'android:drawable="@drawable/{name}_mark" android:inset="14dp"/>')
        (root/"values"/(name+".xml")).write_text(
            f'<resources><color name="{name}_bg">{bg}</color></resources>')
        (root/"mipmap-anydpi-v26").mkdir(exist_ok=True)
        (root/"mipmap-anydpi-v26"/(name+".xml")).write_text(
            '<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">'
            f'<background android:drawable="@color/{name}_bg"/>'
            f'<foreground android:drawable="@drawable/{name}_inset"/></adaptive-icon>')
    return root


def signing(args) -> tuple[dict,str,Path]:
    env = os.environ.copy()
    if args.keystore:
        if "VEY_ANDROID_STORE_PASSWORD" not in env:
            env["VEY_ANDROID_STORE_PASSWORD"] = getpass.getpass("Android key store password: ")
        return env,args.alias,args.keystore.resolve()
    # A locally generated development identity persists for upgrade testing only.
    root = args.build/"signing"
    root.mkdir(parents=True,mode=0o700,exist_ok=True)
    path, token = root/"development.p12",root/"password"
    if not path.exists():
        if not token.exists():
            with os.fdopen(os.open(token,os.O_WRONLY|os.O_CREAT|os.O_EXCL,0o600),"w") as file:
                file.write(secrets.token_urlsafe(36))
        subprocess.run(["keytool","-genkeypair","-storetype","PKCS12","-keystore",path,
                        "-storepass:file",token,"-alias","vey-dev","-keyalg","RSA","-keysize","3072",
                        "-validity","3650","-dname","CN=Vey Development"],check=True)
        path.chmod(0o600)
    env["VEY_ANDROID_STORE_PASSWORD"] = token.read_text().strip()
    return env,"vey-dev",path


def java_sources(work: Path, staging: bool, whisper: bool=False) -> list[Path]:
    files=sorted((HERE/"src").rglob("*.java"))
    if whisper:
        files.remove(HERE/"src/app/wxen/vey/RecordingDecoder.java")
        files.append(HERE/"whisper/RecordingDecoder.java")
    if not staging:
        return files
    # The suite needs both a simulated external origin and an actual local
    # service. Keep the test DNS override out of the production Java source.
    transport=HERE/"src/app/wxen/vey/Transport.java"
    raw=transport.read_text()
    target="new InetSocketAddress(target.getHost(), port(target))"
    if raw.count(target)!=1:
        raise RuntimeError("Update the isolated staging transport fixture")
    mapped='new InetSocketAddress("qa.vey.invalid".equals(target.getHost()) ? "127.0.0.1" : target.getHost(), port(target))'
    staged=work/"Transport.java"
    staged.write_text(raw.replace(target,mapped))
    return [f for f in files if f!=transport]+[staged,HERE/"tests/staging/TestImageProvider.java"]


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--build",type=Path,default=ROOT/".build/android")
    p.add_argument("--output",type=Path)
    p.add_argument("--staging",action="store_true",help="Use an isolated test package without replacing Vey")
    p.add_argument("--abis",nargs="+",choices=tuple(ABIS),default=["arm64-v8a","armeabi-v7a","x86_64"])
    p.add_argument("--jobs",type=int,default=3)
    p.add_argument("--local-whisper",type=Path,metavar="DIRECTORY",
                   help="Opt into offline saved-file transcription using the two pinned local inputs")
    p.add_argument("--keystore",type=Path)
    p.add_argument("--alias",default="vey")
    p.add_argument("--symbol-reference", action="store_true", dest="native_symbols",
                   help="Match the library layout of a bundle built with --native-symbols")
    p.add_argument("--llvm-objcopy", type=Path, help="Trusted llvm-objcopy for --symbol-reference")
    args = p.parse_args()
    if args.local_whisper and args.native_symbols:
        p.error("--local-whisper is an APK variant with no Play symbol reference")
    configure_symbols(args)
    args.build = args.build.resolve()
    args.build.mkdir(parents=True,exist_ok=True)
    default = "Vey-staging.apk" if args.staging else "Vey.apk" if args.keystore else "Vey-development.apk"
    if args.local_whisper:
        default=default.replace("Vey","Vey-whisper",1)
    output = (args.output or args.build/default).resolve()
    output.parent.mkdir(parents=True,exist_ok=True)
    sdk = Path(os.getenv("ANDROID_HOME","."))
    jar = Path(os.getenv("ANDROID_JAR",sdk/"platforms/android-36/android.jar")).resolve()
    bt = Path(os.getenv("ANDROID_BUILD_TOOLS",sdk/"build-tools/36.0.0")).resolve()

    def exe(name):
        ext = (".bat" if name in ("d8","apksigner") else ".exe") if os.name=="nt" else ""
        return bt/(name+ext)

    with tempfile.TemporaryDirectory(dir=args.build) as tmp:
        work = Path(tmp)
        if args.local_whisper:
            sys.path.insert(0,str(HERE))
            import local_whisper
            source,weights=local_whisper.prepare(args.local_whisper,work)
        libs = shared_objects(args,work)
        if args.local_whisper:
            for abi in args.abis:
                libs.append(local_whisper.library(source,abi,ABIS[abi],toolchain(),args.jobs))
        resources = generate_resources(work)
        assets = work/"assets"
        stage_web(assets,True)
        notices(assets/"notices")
        if args.local_whisper:
            local_whisper.notices(source,assets/"notices")
        subprocess.run([exe("aapt2"),"compile","--dir",resources,"-o",work/"res.zip"],check=True)
        manifest = HERE/"AndroidManifest.xml"
        if args.staging:
            data = manifest.read_text().replace('package="app.wxen.vey"','package="app.wxen.vey.staging"')
            data = data.replace('android:label="Vey"','android:label="Vey Staging"')
            data = data.replace("</application>",'<provider android:name="app.wxen.vey.qa.TestImageProvider" '
                                'android:authorities="app.wxen.vey.staging.image" android:exported="false"/></application>')
            data = data.replace('android:name=".MainActivity"','android:name="app.wxen.vey.MainActivity"')
            data = data.replace('android:targetActivity=".MainActivity"','android:targetActivity="app.wxen.vey.MainActivity"')
            manifest = work/"AndroidManifest.xml"
            manifest.write_text(data)
        subprocess.run([exe("aapt2"),"link","-I",jar,"--manifest",manifest,
                        "-A",assets,"--min-sdk-version","26","--target-sdk-version","36",
                        "-o",work/"base.apk",work/"res.zip"],check=True)
        classes = work/"classes"
        classes.mkdir()
        subprocess.run(["javac","--release","8","-encoding","UTF-8","-g:none","-cp",jar,
                        "-d",classes,
                        *java_sources(work,args.staging,bool(args.local_whisper))],check=True)
        subprocess.run([exe("d8"),"--min-api","26","--lib",jar,"--release","--output",work,
                        *sorted(classes.rglob("*.class"))],check=True)
        with zipfile.ZipFile(work/"base.apk","a") as package:
            package.write(work/"classes.dex","classes.dex",zipfile.ZIP_DEFLATED)
            if args.local_whisper:
                # Android openFd requires an uncompressed asset.
                package.write(weights,local_whisper.ASSET,zipfile.ZIP_STORED)
            for file,arc in libs:
                package.write(file,arc,zipfile.ZIP_STORED)
        subprocess.run([exe("zipalign"),"-P","16","4",work/"base.apk",work/"aligned.apk"],check=True)
        env,alias,key = signing(args)
        subprocess.run([exe("apksigner"),"sign","--ks",key,"--ks-key-alias",alias,
                        "--ks-pass","env:VEY_ANDROID_STORE_PASSWORD","--v4-signing-enabled","false",
                        "--out",work/"Vey.apk",work/"aligned.apk"],env=env,check=True)
        subprocess.run([exe("apksigner"),"verify","--verbose",work/"Vey.apk"],check=True)
        subprocess.run([exe("zipalign"),"-c","-P","16","4",work/"Vey.apk"],check=True)
        shutil.copyfile(work/"Vey.apk",output)
        print(output)


if __name__=="__main__":
    main()
