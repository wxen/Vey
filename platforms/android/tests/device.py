#!/usr/bin/env python3
"""Run the installed development APK against a loopback TLS server on an existing test phone."""
from __future__ import annotations
import argparse
import base64
import hashlib
import os
from pathlib import Path
import re
import subprocess
import shutil
import tempfile
import zipfile

HERE = Path(__file__).resolve().parent
TEST = HERE/"instrumented"
APP = "app.wxen.vey"
INSTRUMENTATION = APP + ".qa"


def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("--build",type=Path,required=True,help="Build directory containing the local development identity")
    p.add_argument("--apk",type=Path,required=True,help="The exact APK already installed on the disposable test profile")
    p.add_argument("--output",type=Path,required=True,help="Private evidence directory")
    p.add_argument("--serial",help="Optional adb serial. Otherwise use the single USB device.")
    p.add_argument("--staging",action="store_true",help="Test the separate staging app")
    p.add_argument("--renderer-recovery",action="store_true",help="Simulate one renderer loss on an empty staging profile")
    args=p.parse_args()
    if args.renderer_recovery and not args.staging:
        p.error("--renderer-recovery is restricted to --staging")
    target=APP+".staging" if args.staging else APP
    sdk=Path(os.getenv("ANDROID_HOME","."))
    jar=Path(os.getenv("ANDROID_JAR",sdk/"platforms/android-36/android.jar")).resolve()
    bt=Path(os.getenv("ANDROID_BUILD_TOOLS",sdk/"build-tools/36.0.0")).resolve()
    keydir=args.build.resolve()/"signing"
    args.output.mkdir(parents=True,exist_ok=True)
    adb=["adb","-s",args.serial] if args.serial else ["adb","-d"]

    def shell(*parts:str)->str:
        return subprocess.check_output([*adb,"shell",*parts],text=True,timeout=20).strip()

    package=shell("pm","path",target).removeprefix("package:")
    if not re.fullmatch(r"/data/app/[a-zA-Z0-9/_=~.-]+/base\.apk",package):
        raise SystemExit("Install the local development APK on an empty test profile first.")
    if shell("sha256sum",package).split()[0] != hashlib.file_digest(args.apk.open("rb"),"sha256").hexdigest():
        raise SystemExit("The installed APK differs from the specified build.")
    if shell("pm","list","packages",INSTRUMENTATION):
        raise SystemExit("A test package already exists. It has not been changed.")
    with tempfile.TemporaryDirectory(dir=args.output) as tmp:
        root=Path(tmp)
        classes,assets=root/"classes",root/"assets"
        classes.mkdir()
        assets.mkdir()
        if args.staging:
            shutil.copy2(HERE.parents[1]/"shared/tests/transfer-device.js",assets/"transfer-device.js")
        subprocess.run(["keytool","-genkeypair","-keyalg","RSA","-keysize","2048","-alias","tls",
            "-validity","2","-ext","SAN=IP:127.0.0.1,DNS:qa.vey.invalid","-dname","CN=localhost","-storetype","PKCS12",
            "-storepass","loopback-fixture","-J-Dkeystore.pkcs12.legacy","-keystore",assets/"fixture.p12"],check=True)
        manifest=root/"AndroidManifest.xml"
        manifest.write_text((TEST/"AndroidManifest.xml").read_text().replace('android:targetPackage="'+APP+'"',
                            'android:targetPackage="'+target+'"'))
        subprocess.run([bt/"aapt2","link","-I",jar,"--manifest",manifest,
            "-A",assets,"-o",root/"qa.apk"],check=True)
        subprocess.run(["javac","--release","8","-encoding","UTF-8","-cp",jar,"-d",classes,
                        *sorted(TEST.glob("*.java"))],check=True)
        subprocess.run([bt/"d8","--min-api","26","--lib",jar,"--output",root,
                        *sorted(classes.rglob("*.class"))],check=True)
        with zipfile.ZipFile(root/"qa.apk","a") as z:z.write(root/"classes.dex","classes.dex")
        subprocess.run([bt/"zipalign","4",root/"qa.apk",root/"aligned.apk"],check=True)
        subprocess.run([bt/"apksigner","sign","--ks",keydir/"development.p12","--ks-key-alias","vey-dev",
                        "--ks-pass","file:"+str(keydir/"password"),"--out",root/"test.apk",root/"aligned.apk"],check=True)
        subprocess.run([*adb,"install","-t","--no-streaming",root/"test.apk"],check=True,timeout=45)
        try:
            extra=["-e","rendererRecovery","1"] if args.renderer_recovery else []
            result=subprocess.run([*adb,"shell","am","instrument","-w","-r",*extra,
                INSTRUMENTATION+"/.DeviceTest"],capture_output=True,text=True,timeout=180,check=True)
            data={}
            for line in result.stdout.splitlines():
                shot=re.fullmatch(r"INSTRUMENTATION_STATUS: veyImage=([A-Za-z0-9-]+):([A-Za-z0-9+/=]+)",line)
                if shot: data.setdefault(shot[1],[]).append(shot[2])
                elif line.startswith(("INSTRUMENTATION_STATUS: veyStage=","INSTRUMENTATION_RESULT: vey",
                                     "INSTRUMENTATION_CODE:","INSTRUMENTATION_FAILED:")):print(line)
            for name,parts in data.items():
                image=base64.b64decode("".join(parts),validate=True)
                if not image.startswith(b"\x89PNG") or b"IEND" not in image[-12:]:
                    raise ValueError("Incomplete screenshot from device")
                (args.output/(name+".png")).write_bytes(image)
            if "INSTRUMENTATION_RESULT: veyResult=pass" not in result.stdout:
                raise SystemExit("Device check did not complete. Inspect the test profile before retrying.")
        finally:
            subprocess.run([*adb,"uninstall",INSTRUMENTATION],check=True,timeout=30)


if __name__=="__main__":
    main()
