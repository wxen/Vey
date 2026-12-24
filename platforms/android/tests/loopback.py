#!/usr/bin/env python3
"""Exercise only the Android TLS transport in a disposable on-device process."""
from __future__ import annotations
import argparse
import os
from pathlib import Path
import secrets
import subprocess
import tempfile
import zipfile

HERE=Path(__file__).resolve().parent


def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("--serial",help="Optional adb serial. Otherwise use the single USB device.")
    args=p.parse_args()
    sdk=Path(os.getenv("ANDROID_HOME","."))
    jar=Path(os.getenv("ANDROID_JAR",sdk/"platforms/android-36/android.jar")).resolve()
    bt=Path(os.getenv("ANDROID_BUILD_TOOLS",sdk/"build-tools/36.0.0")).resolve()
    adb=["adb","-s",args.serial] if args.serial else ["adb","-d"]
    prefix="/data/local/tmp/vey-loopback-"+secrets.token_hex(10)
    with tempfile.TemporaryDirectory() as temp:
        root=Path(temp)
        classes=root/"classes"
        classes.mkdir()
        subprocess.run(["keytool","-genkeypair","-keyalg","RSA","-keysize","2048","-alias","tls",
            "-validity","2","-ext","SAN=IP:127.0.0.1","-dname","CN=localhost","-storetype","PKCS12",
            "-storepass","loopback-fixture","-J-Dkeystore.pkcs12.legacy","-keystore",root/"fixture.p12"],check=True)
        subprocess.run(["javac","--release","8","-encoding","UTF-8","-cp",jar,"-d",classes,
                        HERE.parent/"src/app/wxen/vey/Transport.java",HERE/"TransportTest.java"],check=True)
        subprocess.run([bt/"d8","--min-api","26","--lib",jar,"--output",root,
                        *sorted(classes.rglob("*.class"))],check=True)
        with zipfile.ZipFile(root/"fixture.jar","w") as z:z.write(root/"classes.dex","classes.dex")
        staged=[]
        try:
            for suffix in (".jar",".p12"):
                subprocess.run([*adb,"push",root/("fixture"+suffix),prefix+suffix],check=True,timeout=30)
                staged.append(prefix+suffix)
            subprocess.run([*adb,"shell","CLASSPATH="+prefix+".jar","app_process","/system/bin",
                            "app.wxen.vey.TransportTest",prefix+".p12"],check=True,timeout=90)
        finally:
            for remote in staged:
                subprocess.run([*adb,"shell","unlink",remote],check=True,timeout=15)


if __name__=="__main__":
    main()
