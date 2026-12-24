#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Check all product versions against the Apple build manifest before packaging."""
from pathlib import Path
import re
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]
APPLE = (ROOT / "project.yml").read_text(encoding="utf-8")


def extract(pattern, source):
    match = re.search(pattern, source)
    if not match:
        raise SystemExit("Missing release version")
    return match[1]


version = extract(r'MARKETING_VERSION:\s*"([0-9]+[.][0-9]+[.][0-9]+)"', APPLE)
build = extract(r'CURRENT_PROJECT_VERSION:\s*"([0-9]+)"', APPLE)
win = ROOT / "platforms/windows"
package = ET.parse(win / "AppxManifest.xml").find("{*}Identity")
assembly = ET.parse(win / "Vey.manifest").find("{*}assemblyIdentity")
rc = (win / "Vey.rc").read_text(encoding="utf-8")
android = ET.parse(ROOT / "platforms/android/AndroidManifest.xml").getroot()
project = (ROOT / "Vey.xcodeproj/project.pbxproj").read_text(encoding="utf-8")
web = (ROOT / "platforms/shared/ui/app.js").read_text(encoding="utf-8")
ns = "{http://schemas.android.com/apk/res/android}"
checks = {
    "Xcode version": set(re.findall(r'MARKETING_VERSION = ([0-9.]+);', project)) == {version},
    "Xcode build": set(re.findall(r'CURRENT_PROJECT_VERSION = ([0-9]+);', project)) == {build},
    "Android version": android.get(ns+"versionName") == version,
    "Android build": android.get(ns+"versionCode") == build,
    "MSIX": package.get("Version") == version + ".0",
    "Windows assembly": assembly.get("version") == version + ".0",
    "Windows builder": ('VERSION = "' + version + '.0"') in (win / "build.py").read_text(encoding="utf-8"),
    "Windows resource": all(x + " " + version.replace(".", ",") + ",0" in rc for x in ("FILEVERSION","PRODUCTVERSION")),
    "Windows properties": ('"FileVersion", "'+version+'.0\\0"') in rc and ('"ProductVersion", "'+version+'\\0"') in rc,
    "Settings": '"Vey ' + version + ' · "' in web,
}
errors = [name for name,ok in checks.items() if not ok]
if errors:
    raise SystemExit("Release mismatch in " + ", ".join(errors))
print(f"Vey {version} ({build}) matched {len(checks)} release checks.")
