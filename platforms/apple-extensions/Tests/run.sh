#!/bin/sh
set -eu
cd "$(dirname "$0")/../../.."
root=platforms/apple-extensions
host=platforms/apple/Integrations/LiveStatus.swift
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

plutil -lint "$root"/Info.plist "$root"/Widgets/*.lproj/Localizable.strings
python3 - "$root" <<'PY'
from pathlib import Path
import json, plistlib, subprocess, sys

base = Path(sys.argv[1])
with (base / "Info.plist").open("rb") as handle:
    info = plistlib.load(handle)
assert info["NSExtension"]["NSExtensionPointIdentifier"] == "com.apple.widgetkit-extension"
keys = set()
for locale in ["en", "zh-Hans", "ja"]:
    table = base / "Widgets" / (locale + ".lproj") / "Localizable.strings"
    localized = json.loads(subprocess.check_output(["plutil", "-convert", "json", "-o", "-", str(table)]))
    assert len(localized) == 22 and all(localized.values())
    assert {"Waiting for reply text", "Needs your approval"} <= localized.keys()
    if keys:
        assert keys == set(localized)
    keys = set(localized)
print("All three widget locales have the same twenty-two keys.")
PY

for variant in public internal; do
    flag=
    if [ "$variant" = internal ]; then flag=-DVEY_INTERNAL; fi
    xcrun --sdk macosx swiftc -swift-version 5 -strict-concurrency=complete -warnings-as-errors \
        -target "$(uname -m)-apple-macosx14.0" -parse-as-library $flag \
        "$root"/Shared/*.swift "$host" "$root"/Tests/Checks.swift -o "$tmp/check"
    "$tmp/check"
    for sdk in iphoneos iphonesimulator; do
        target=arm64-apple-ios17.0
        if [ "$sdk" = iphonesimulator ]; then target=arm64-apple-ios17.0-simulator; fi
        xcrun --sdk "$sdk" swiftc -target "$target" -swift-version 5 -warnings-as-errors \
            -strict-concurrency=complete -parse-as-library -typecheck $flag \
            "$root"/Shared/*.swift "$host"
        xcrun --sdk "$sdk" swiftc -target "$target" -swift-version 5 -warnings-as-errors \
            -strict-concurrency=complete -parse-as-library -application-extension \
            -module-name VeyWidgets $flag "$root"/Shared/*.swift "$root"/Widgets/*.swift \
            -o "$tmp/$variant-$sdk"
        xcrun vtool -show-build "$tmp/$variant-$sdk" | grep -E 'platform| minos'
    done
done

if [ "$#" -eq 2 ] && [ "$1" = "--render" ]; then
    previews=$2
    mkdir -p "$previews"
    demo="$tmp/Preview.app/Contents"
    mkdir -p "$demo/MacOS" "$demo/Resources"
    cp -R "$root"/Widgets/*.lproj "$demo/Resources/"
    cat > "$demo/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key><string>local.widget.preview</string>
  <key>CFBundleExecutable</key><string>Render</string>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
</dict>
</plist>
EOF
    xcrun --sdk macosx swiftc -target "$(uname -m)-apple-macosx14.0" -swift-version 5 \
        -warnings-as-errors -parse-as-library "$root"/Shared/*.swift \
        "$root"/Widgets/ScriptMark.swift "$root"/Widgets/WidgetViews.swift \
        "$host" "$root"/Tests/Render.swift -o "$demo/MacOS/Render"
    for locale in en zh-Hans ja; do
        "$demo/MacOS/Render" "$previews" "$locale" light
        "$demo/MacOS/Render" "$previews" "$locale" dark large
    done
fi
