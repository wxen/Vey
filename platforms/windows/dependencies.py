"""Build an HTTP-only static libcurl and stage Microsoft's WebView2 runtime loader."""
from __future__ import annotations

import hashlib
import os
from pathlib import Path
import shutil
import subprocess
import tarfile
import urllib.request
import zipfile

CURL_VERSION = "8.24.0"
CURL_HASH = "fc2186817a3966cc99567da5d7284bcd5ed0538d654a634f666ebeeeebe4b174"
WEBVIEW_VERSION = "1.0.4402.50"
WEBVIEW_HASH = "ce932a5fc2e49a050839434eec3d31f8ff0b7cb8e2ffcc79cb541b256f4b1f2b"


def fetch(path: Path, url: str, checksum: str) -> None:
    if not path.exists():
        with urllib.request.urlopen(url, timeout=90) as response, path.open("wb") as file:
            shutil.copyfileobj(response, file)
    if hashlib.file_digest(path.open("rb"), "sha256").hexdigest() != checksum:
        raise RuntimeError(f"Dependency integrity check failed: {path.name}")


def deps(cache: Path, arch: str, triplet: str, jobs: int) -> tuple[Path, Path]:
    cache.mkdir(parents=True, exist_ok=True)
    archive, nuget = cache / f"curl-{CURL_VERSION}.tar.xz", cache / f"webview2-{WEBVIEW_VERSION}.zip"
    fetch(archive, f"https://curl.se/download/{archive.name}", CURL_HASH)
    fetch(nuget, "https://api.nuget.org/v3-flatcontainer/microsoft.web.webview2/"
          f"{WEBVIEW_VERSION}/microsoft.web.webview2.{WEBVIEW_VERSION}.nupkg", WEBVIEW_HASH)
    webview = nuget.with_suffix("")
    with zipfile.ZipFile(nuget) as z:
        for name in ["LICENSE.txt", "build/native/include/WebView2.h", f"build/native/{arch}/WebView2Loader.dll"]:
            z.extract(name, webview)
    src = cache / f"curl-{CURL_VERSION}"
    if not (src / "CMakeLists.txt").is_file():
        with tarfile.open(archive, "r:xz") as tar:
            tar.extractall(cache, filter="data")
    build = cache / f"curl-{CURL_VERSION}-{arch}"
    if not (build / "lib/libcurl.a").is_file():
        opts = {
            "CMAKE_SYSTEM_NAME": "Windows", "CMAKE_SYSTEM_PROCESSOR": triplet.split("-")[0],
            "CMAKE_BUILD_TYPE": "MinSizeRel", "CMAKE_C_COMPILER": f"{triplet}-clang",
            "CMAKE_RC_COMPILER": f"{triplet}-windres", "CMAKE_FIND_ROOT_PATH_MODE_LIBRARY": "ONLY",
            "CMAKE_FIND_ROOT_PATH_MODE_INCLUDE": "ONLY", "CMAKE_FIND_ROOT_PATH_MODE_PACKAGE": "ONLY",
            "CMAKE_DISABLE_FIND_PACKAGE_PkgConfig": "ON",
            "CURL_USE_SCHANNEL": "ON", "CURL_USE_OPENSSL": "OFF", "BUILD_SHARED_LIBS": "OFF",
            "BUILD_STATIC_LIBS": "ON", "CURL_USE_LIBPSL": "OFF", "CURL_USE_LIBSSH2": "OFF",
            "BUILD_CURL_EXE": "OFF", "BUILD_TESTING": "OFF", "BUILD_EXAMPLES": "OFF",
            "BUILD_LIBCURL_DOCS": "OFF", "BUILD_MISC_DOCS": "OFF", "CURL_ZLIB": "OFF",
            "CURL_BROTLI": "OFF", "CURL_ZSTD": "OFF", "USE_NGHTTP2": "OFF",
        }
        for name in ("DICT FILE FTP GOPHER IMAP LDAP LDAPS MQTT POP3 RTSP SMB SMTP TELNET TFTP "
                     "COOKIES HSTS ALTSVC DOH KERBEROS_AUTH NEGOTIATE_AUTH AWS NETRC").split():
            opts[f"CURL_DISABLE_{name}"] = "ON"
        subprocess.run(["cmake", "-S", src, "-B", build, "-G", "Ninja",
                        *[f"-D{k}={v}" for k, v in opts.items()]], check=True)
        subprocess.run(["cmake", "--build", build, "--parallel", str(jobs)], check=True)
    assert (build / "lib/libcurl.a").is_file()
    return build / "lib/libcurl.a", webview
