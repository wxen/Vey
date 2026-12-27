# SPDX-License-Identifier: MIT
"""Inspect the trusted, locally built Android ELF slices used by Vey."""
from __future__ import annotations

import hashlib
import os
from pathlib import Path
import re
import struct
import subprocess
from zipfile import ZIP_DEFLATED, ZipFile, ZipInfo

TARGETS = {"arm64-v8a": (2, 183), "armeabi-v7a": (1, 40), "x86_64": (2, 62)}


def require(ok, reason):
    if not ok:
        raise ValueError(reason)


def _notes(raw):
    offset = 0
    while offset < len(raw):
        require(offset + 12 <= len(raw), "Truncated note")
        name, desc, kind = struct.unpack_from("<III", raw, offset)
        offset += 12
        vendor = raw[offset:offset + name].rstrip(b"\0")
        offset += (name + 3) & ~3
        payload = raw[offset:offset + desc]
        offset += (desc + 3) & ~3
        require(offset <= len(raw), "Truncated note payload")
        yield vendor, kind, payload


def inspect(data, abi):
    """Read both the program and section views. Hash executable sections and PT_LOADs."""
    require(data[:4] == b"\x7fELF" and data[5:7] == b"\x01\x01", "Expected little-endian ELF")
    require(abi in TARGETS and data[4] == TARGETS[abi][0], "ELF class differs from ABI")
    wide = data[4] == 2
    header = struct.Struct("<HHIQQQIHHHHHH" if wide else "<HHIIIIIHHHHHH")
    ph = struct.Struct("<IIQQQQQQ" if wide else "<IIIIIIII")
    sh = struct.Struct("<IIQQQQIIQQ" if wide else "<IIIIIIIIII")
    kind, machine, _, entry, po, so, flags, hs, ps, pn, ss, sn, names = header.unpack_from(data, 16)
    require(kind == 3 and machine == TARGETS[abi][1], "Wrong library or ABI")
    require(ps == ph.size and ss == sh.size and hs == header.size + 16, "Unknown ELF header layout")
    require(0 < pn < 1024 and 0 < names < sn and po + pn * ps <= len(data) and
            so + sn * ss <= len(data), "Truncated or extended header tables")

    def block(offset, size):
        require(offset + size <= len(data), "Truncated ELF block")
        return data[offset:offset + size]

    def digest(raw):
        return hashlib.sha256(raw).hexdigest()

    # Objcopy moves the section directory and removes non-allocated sections.
    # Only e_shoff, e_shnum and e_shstrndx are excluded from the second hash.
    normalized = bytearray(data)
    if wide:
        normalized[40:48] = bytes(8)
        normalized[60:64] = bytes(4)
    else:
        normalized[32:36] = bytes(4)
        normalized[48:52] = bytes(4)
    loads, code, program_ids, section_ids, notes = [], {}, set(), set(), set()
    for i in range(pn):
        p = ph.unpack_from(data, po + ps * i)
        if wide:
            ty, bits, off, addr, physical, length, memory, align = p
        else:
            ty, off, addr, physical, length, memory, bits, align = p
        if ty == 1:
            require(length <= memory and align >= 16384 and (addr - off) % align == 0,
                    "Invalid Android page alignment")
            require(bits & 3 != 3, "Writable executable segment")
            loads.append({"header": list(p), "sha256": digest(block(off, length)),
                          "runtimeDigest": digest(normalized[off:off + length])})
        if ty == 4:
            for vendor, typ, value in _notes(block(off, length)):
                if vendor == b"GNU" and typ == 3:
                    program_ids.add(value.hex())
    sections = [sh.unpack_from(data, so + i * ss) for i in range(sn)]
    name_bytes = block(*sections[names][4:6])
    functions = 0
    debug, symbols = False, False
    for index, ty, bits, addr, off, size, link, _, _, step in sections:
        require(index < len(name_bytes), "Invalid section name offset")
        n = name_bytes[index:].split(b"\0", 1)[0].decode("ascii")
        if ty == 7:
            notes.add(n)
            for vendor, typ, value in _notes(block(off, size)):
                if vendor == b"GNU" and typ == 3:
                    section_ids.add(value.hex())
        if bits & 4 and size:
            require(bits & 2 and n not in code, "Unexpected executable section")
            code[n] = {"address": addr, "offset": off, "size": size, "sha256": digest(block(off, size))}
        if n.startswith((".debug", ".zdebug", ".gnu_debug", ".gnu.debug")):
            debug = True
        if ty == 2:
            symbols = True
            require(step == (24 if wide else 16) and size % step == 0 and link < len(sections),
                    "Invalid symbol table")
            sym = block(off, size)
            for pos in range(0, len(sym), step):
                info = sym[pos + (4 if wide else 12)]
                where = struct.unpack_from("<H", sym, pos + (6 if wide else 14))[0]
                if info & 15 == 2 and 0 < where < sn:
                    functions += 1
    require(bool(loads) and ".text" in code, "Missing native code")
    require(program_ids == section_ids and len(program_ids) <= 1, "Inconsistent GNU build IDs")
    return {"machine": machine, "gnuBuildId": next(iter(program_ids), None),
            "noteSections": sorted(notes), "hasDebug": debug, "hasSymtab": symbols,
            "definedFunctions": functions, "exec": code, "loads": loads, "sha256": digest(data)}

def verify(abi, with_symbols, release):
    table = inspect(with_symbols, abi)
    body = inspect(release, abi)
    require(table["gnuBuildId"] and table["gnuBuildId"] == body["gnuBuildId"],
            "Missing or mismatched build ID")
    require(table["hasSymtab"] and table["definedFunctions"] > 0 and not body["hasSymtab"],
            "Expected one symbol library and one stripped release library")
    require(not body["hasDebug"] and not table["hasDebug"], "Unexpected debug sections")
    require(table["exec"] == body["exec"], "Executable section mismatch")
    for key in ("header", "runtimeDigest"):
        require([item[key] for item in table["loads"]] == [item[key] for item in body["loads"]],
                "Load segment mismatch")
    require(not re.search(rb"(?i)(?:/Users/|/home/|/private/var/|/tmp/|[A-Z]:[\\/]Users[\\/]"
                          rb"|[.]private/|-----BEGIN [^-]*PRIVATE KEY|VEY_ANDROID_STORE_PASSWORD"
                          rb"|(?:sk-|ghp_|xai-|AIza|github_pat_)[\w-]{20,})", with_symbols),
            "Review private paths or credentials before exporting symbols")
    return table["gnuBuildId"]


def split(abi, linked: Path, library: Path, root: Path, objcopy: Path):
    # Both outputs come from one link. Never guess or overwrite a build ID.
    table = root / abi / "libvey.so"
    table.parent.mkdir(parents=True, exist_ok=True)
    subprocess.run([objcopy, "--strip-debug", "--remove-section=.comment", linked, table], check=True)
    subprocess.run([objcopy, "--strip-all", table, library], check=True)
    original = inspect(linked.read_bytes(), abi)
    symbol = inspect(table.read_bytes(), abi)
    require(original["exec"] == symbol["exec"] and original["gnuBuildId"] == symbol["gnuBuildId"]
            and original["definedFunctions"] == symbol["definedFunctions"],
            "Symbol extraction changed code, build ID or function count")
    verify(abi, table.read_bytes(), library.read_bytes())


def write(bundle: Path, root: Path, destination: Path):
    # Deliberately external to the AAB. Never embed debug output in the installed app.
    sources = {abi + "/libvey.so": (root / abi / "libvey.so").read_bytes() for abi in TARGETS}
    destination.parent.mkdir(parents=True, exist_ok=True, mode=0o700)
    ids = set()
    with ZipFile(bundle) as release:
        for name, data in sources.items():
            abi = name.split("/")[0]
            ids.add(verify(abi, data, release.read("base/lib/" + name)))
    require(len(ids) == len(TARGETS), "Unexpected repeated build ID")
    fd = os.open(destination, os.O_RDWR | os.O_CREAT | os.O_EXCL, 0o600)
    try:
        with os.fdopen(fd, "w+b") as file:
            with ZipFile(file, "w") as out:
                for name, data in sorted(sources.items()):
                    entry = ZipInfo(name)
                    entry.external_attr = 0o100600 << 16
                    out.writestr(entry, data, compress_type=ZIP_DEFLATED)
            with ZipFile(file) as check:
                require(check.namelist() == sorted(sources)
                        and all(check.read(name) == data for name, data in sources.items()),
                        "Symbol ZIP readback mismatch")
    except BaseException:
        destination.unlink(missing_ok=True)
        raise
