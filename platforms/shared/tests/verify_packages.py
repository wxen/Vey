#!/usr/bin/env python3
"""Independent archive and payload checks for local Windows and Android outputs."""
from __future__ import annotations

import argparse
import base64
import hashlib
from pathlib import Path, PurePosixPath
import struct
from xml.etree import ElementTree as ET
from zipfile import ZIP_STORED, ZipFile

ROOT = Path(__file__).resolve().parents[3]
UI = ROOT/"platforms/shared/ui"


def require(value, description):
    if not value:
        raise ValueError(description)


def check_members(archive: ZipFile):
    names=archive.namelist()
    require(len(set(names))==len(names),"Duplicate ZIP member")
    for name in names:
        path=PurePosixPath(name)
        require(not path.is_absolute() and ".." not in path.parts and "\\" not in name,"Unexpected ZIP path")
        require(not name.endswith((".proxy",".keystore",".p12",".jks",".pem",".key",".env")),
                "Unexpected provisioning file")
    require(archive.testzip() is None,"ZIP CRC mismatch")


def check_ui(archive: ZipFile, prefix: str):
    for name in ("index.html","app.js","app.css","words.js","transfer.js","transfer-ui.js"):
        require(archive.read(prefix+name)==(UI/name).read_bytes(),f"Different UI payload: {name}")


def data_offset(archive: ZipFile, member: str) -> int:
    entry=archive.getinfo(member)
    archive.fp.seek(entry.header_offset)
    header=archive.fp.read(30)
    require(header[:4]==b"PK\x03\x04","Missing local file header")
    a,b=struct.unpack_from("<HH",header,26)
    return entry.header_offset+30+a+b


def check_blocks(archive: ZipFile, expected: set[str]):
    root=ET.fromstring(archive.read("AppxBlockMap.xml"))
    require(root.get("HashMethod","").endswith("#sha256"),"Unexpected block map hash")
    seen=set()
    for item in root.findall("{*}File"):
        name=item.attrib["Name"].replace("\\","/")
        data=archive.read(name)
        seen.add(name)
        require(int(item.attrib["Size"])==len(data),"Inconsistent block map length")
        require(int(item.attrib["LfhSize"])==data_offset(archive,name)-archive.getinfo(name).header_offset,
                "Incorrect local header size")
        hashes=[base64.b64decode(b.attrib["Hash"],validate=True) for b in item.findall("{*}Block")]
        calculated=[hashlib.sha256(data[i:i+65536]).digest() for i in range(0,len(data),65536)]
        require(hashes==calculated,f"Wrong block map: {name}")
    require(seen==expected,"Unexpected scope in block map")


def check_elf(data: bytes, machine: int):
    require(data[:4]==b"\x7fELF" and data[5]==1,"Expected little-endian ELF")
    require(struct.unpack_from("<H",data,18)[0]==machine,"ELF architecture mismatch")
    wide=data[4]==2
    offset=struct.unpack_from("<Q" if wide else "<I",data,32 if wide else 28)[0]
    stride,count=struct.unpack_from("<HH",data,54 if wide else 42)
    loads=0
    for i in range(count):
        start=offset+i*stride
        if struct.unpack_from("<I",data,start)[0]!=1: continue
        loads+=1
        align=struct.unpack_from("<Q" if wide else "<I",data,start+(48 if wide else 28))[0]
        require(align>=16384,"ELF load segment below 16 KiB alignment")
    require(loads>0,"No ELF load segment")


def android(file: Path):
    with ZipFile(file) as z:
        check_members(z)
        check_ui(z,"assets/")
        for name in ("PRIVACY.md","PRIVACY.zh-CN.md","PRIVACY.ja.md"):
            require(z.read("assets/"+name)==(ROOT/name).read_bytes(),"Different privacy policy: "+name)
        machines={"arm64-v8a":183,"armeabi-v7a":40,"x86_64":62}
        for abi,machine in machines.items():
            member=f"lib/{abi}/libvey.so"
            require(z.getinfo(member).compress_type==ZIP_STORED,"Compressed native library")
            require(data_offset(z,member)%16384==0,"Native APK slice not page-aligned")
            check_elf(z.read(member),machine)
        require(b"app/wxen/vey/qa/" not in z.read("classes.dex"),"QA classes in shipping APK")
        for name in ("Vey","agents-sdk","ai-providers-sdk","mcp-tools-sdk","json","brand","Unicode"):
            require(z.getinfo(f"assets/notices/{name}.txt").file_size>0,"Missing Android notice")
    print("Android archive, production assets, native slices and 16 KiB alignment passed")


def windows(directory: Path):
    source=ET.parse(ROOT/"platforms/windows/AppxManifest.xml").find("{*}Identity")
    version=source.attrib["Version"]
    packages={}
    for arch,machine in {"x64":0x8664,"arm64":0xAA64}.items():
        prefix=directory/f"Vey-{version}-{arch}"
        file=Path(str(prefix)+".msix")
        packages[file.name]=file
        with ZipFile(file) as app, ZipFile(str(prefix)+".zip") as portable:
            check_members(app)
            check_members(portable)
            check_blocks(app,set(app.namelist())-{"AppxBlockMap.xml","[Content_Types].xml"})
            check_ui(app,"ui/")
            manifest=ET.fromstring(app.read("AppxManifest.xml"))
            identity=manifest.find("{*}Identity")
            for attr in ("Name","Publisher","Version"):
                require(identity.attrib[attr]==source.attrib[attr],"Identity mismatch")
            require(identity.attrib["ProcessorArchitecture"]==arch,"MSIX architecture mismatch")
            require({x.attrib["Language"] for x in manifest.findall("{*}Resources/{*}Resource")}==
                    {"en-US","zh-CN","ja-JP"},"Missing language")
            for name in ("Vey.exe","WebView2Loader.dll"):
                exe=app.read(name)
                off=struct.unpack_from("<I",exe,0x3c)[0]
                require(exe[off:off+4]==b"PE\x00\x00" and struct.unpack_from("<H",exe,off+4)[0]==machine,
                        "PE architecture mismatch")
            for name in portable.namelist():
                require(name.startswith("Vey/") and portable.read(name)==app.read(name[4:]),
                        "Portable payload differs from the MSIX")
            require({x for x in app.namelist() if x.lower().endswith((".dll",".exe"))}==
                    {"Vey.exe","WebView2Loader.dll"},"Unexpected test binary")
            for name in ("Vey","agents-sdk","ai-providers-sdk","mcp-tools-sdk","json","brand","Unicode","LLVM-MinGW",
                         "curl","WebView2"):
                require(app.getinfo(f"notices/{name}.txt").file_size>0,"Missing Windows notice")
        print(f"Windows {arch}: MSIX identity, languages, block map, PE, notices and portable equality passed")
    with ZipFile(directory/f"Vey-{version}.msixbundle") as bundle:
        check_members(bundle)
        manifest="AppxMetadata/AppxBundleManifest.xml"
        check_blocks(bundle,{manifest})
        xml=ET.fromstring(bundle.read(manifest))
        require(xml.find("{*}Identity").attrib["Version"]==version,"Incorrect bundle version")
        items=xml.findall("{*}Packages/{*}Package")
        require(len(items)==len(packages),"Package count mismatch")
        for item in items:
            name=item.attrib["FileName"]
            data=packages.pop(name).read_bytes()
            require(bundle.getinfo(name).compress_type==ZIP_STORED and bundle.read(name)==data,
                    "Embedded package mismatch")
            require(int(item.attrib["Size"])==len(data) and int(item.attrib["Offset"])==data_offset(bundle,name),
                    "Incorrect bundle byte ranges")
        require(not packages,"Missing architecture")
    print("Bundle metadata, embedded ranges and archive equality passed")


def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("--apk",type=Path)
    p.add_argument("--windows",type=Path)
    args=p.parse_args()
    if not args.apk and not args.windows: p.error("Specify --apk or --windows")
    if args.apk: android(args.apk)
    if args.windows: windows(args.windows)


if __name__=="__main__":
    main()
