"""Embed the MSIX SDK's flat-bundle payloads and validate with its independent reader.

The cross-platform writer currently implements only flat references. Keep the
SDK's identity, architecture, resources, versioning and dependency validation.
Record absolute payload byte ranges and store inner packages byte-for-byte.
"""
from __future__ import annotations
import base64
import hashlib
from pathlib import Path
import re
import subprocess
import xml.etree.ElementTree as ET
import zipfile

MANIFEST = "AppxMetadata/AppxBundleManifest.xml"


def package_bundle(tool: str, packages: Path, destination: Path, version: str) -> None:
    flat = destination.parent/"references.msixbundle"
    subprocess.run([tool,"bundle","-d",packages,"-p",flat,"-bv",version,"-fb"],check=True)
    with zipfile.ZipFile(flat) as src:
        manifest = src.read(MANIFEST)
        types = src.read("[Content_Types].xml")
    refs = ET.fromstring(manifest).findall("{*}Packages/{*}Package")
    names = [node.attrib["FileName"] for node in refs]
    if len(names) != len(set(names)) or set(names) != {p.name for p in packages.glob("*.msix")}:
        raise ValueError("MSIX SDK returned an incomplete bundle manifest")
    default = b'<Default ContentType="application/vnd.ms-appx" Extension="msix"/>'
    types = types.replace(b"</Types>",default + b"</Types>")
    with zipfile.ZipFile(destination,"w",compression=zipfile.ZIP_STORED) as z:
        for name in names:
            if not re.fullmatch(r"[A-Za-z0-9._-]+\.msix",name): raise ValueError("Use portable package names")
            z.write(packages/name,name)
            entry = z.getinfo(name)
            if entry.extra: raise ValueError("Unexpected ZIP header data")
            offset = entry.header_offset + 30 + len(name.encode("ascii"))
            old = f'FileName="{name}"'.encode()
            new = old + f' Offset="{offset}" Size="{entry.file_size}"'.encode()
            if manifest.count(old) != 1: raise ValueError("Missing package reference")
            manifest = manifest.replace(old,new)
        z.writestr(MANIFEST,manifest)
        header = 30 + len(MANIFEST.encode("ascii"))
        # Bundle block maps contain the bundle manifest only. Each embedded
        # application carries its own independent block map.
        file = ET.Element("File",Name=MANIFEST.replace("/","\\"),Size=str(len(manifest)),LfhSize=str(header))
        for pos in range(0,len(manifest),65536):
            digest = hashlib.sha256(manifest[pos:pos+65536]).digest()
            ET.SubElement(file,"Block",Hash=base64.b64encode(digest).decode("ascii"))
        block = ET.Element("BlockMap",xmlns="http://schemas.microsoft.com/appx/2010/blockmap",
                           HashMethod="http://www.w3.org/2001/04/xmlenc#sha256")
        block.append(file)
        z.writestr("AppxBlockMap.xml",ET.tostring(block,encoding="utf-8",xml_declaration=True))
        z.writestr("[Content_Types].xml",types)
    with destination.open("rb") as stream:
        for item in ET.fromstring(manifest).findall("{*}Packages/{*}Package"):
            a = item.attrib
            stream.seek(int(a["Offset"]))
            if stream.read(int(a["Size"])) != (packages / a["FileName"]).read_bytes():
                raise ValueError("Incorrect embedded byte range")
