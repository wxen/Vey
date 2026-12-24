"""Check extension isolation and host pairing in the generated Xcode project."""
import json
from pathlib import Path
import plistlib
import subprocess

root = Path(__file__).resolve().parents[3]
project = root / "Vey.xcodeproj" / "project.pbxproj"
raw = subprocess.check_output(["plutil", "-convert", "json", "-o", "-", str(project)])
objects = json.loads(raw)["objects"]
targets = {x["name"]: x for x in objects.values() if x.get("isa") == "PBXNativeTarget"}


def phases(target, kind):
    return [objects[key] for key in targets[target]["buildPhases"] if objects[key]["isa"] == kind]


def members(target, kind):
    for phase in phases(target, kind):
        for member in phase["files"]:
            yield objects[objects[member]["fileRef"]]


def settings(target):
    config = objects[targets[target]["buildConfigurationList"]]
    return [objects[key]["buildSettings"] for key in config["buildConfigurations"]]


with (root / "platforms/apple/Resources/App.plist").open("rb") as handle:
    app = plistlib.load(handle)
assert app.get("NSSupportsLiveActivities") is True
assert any("$(URL_SCHEME)" in entry["CFBundleURLSchemes"] for entry in app["CFBundleURLTypes"])
assert not phases("VeyMac", "PBXCopyFilesBuildPhase") or not any(
    str(ref.get("path", "")).endswith(".appex") for ref in members("VeyMac", "PBXCopyFilesBuildPhase")
)
for host, extension, bundle, family, scheme in [
    ("Vey", "VeyWidgets", "app.wxen.vey.widgets", "1,2", "vey"),
    ("VeyInternal", "VeyInternalWidgets", "app.wxen.vey.internal.widgets", "1", "vey-internal")
]:
    assert targets[extension]["productType"] == "com.apple.product-type.app-extension"
    copies = [phase for phase in phases(host, "PBXCopyFilesBuildPhase") if str(phase["dstSubfolderSpec"]) == "13"]
    products = [objects[objects[k]["fileRef"]]["path"] for phase in copies for k in phase["files"]]
    assert products == [extension+".appex"], (host, products)
    host_sources = {ref["path"] for ref in members(host, "PBXSourcesBuildPhase")}
    assert {"LiveStatus.swift", "VeyActivity.swift"}.issubset(host_sources)
    sources = {ref["path"] for ref in members(extension, "PBXSourcesBuildPhase")}
    assert sources == {"ActivityWidget.swift", "QuickActions.swift", "ScriptMark.swift",
                       "VeyActivity.swift", "VeyWidgets.swift", "WidgetViews.swift"}, sources
    assert not phases(extension, "PBXShellScriptBuildPhase")
    resources = list(members(extension, "PBXResourcesBuildPhase"))
    assert len(resources) == 1 and resources[0]["name"] == "Localizable.strings"
    assert {objects[key]["name"] for key in resources[0]["children"]} == {"en","zh-Hans","ja"}
    for config in settings(host):
        assert config["URL_SCHEME"] == scheme
        assert ("VEY_INTERNAL" in config.get("SWIFT_ACTIVE_COMPILATION_CONDITIONS", "")) == (host=="VeyInternal")
    for config in settings(extension):
        assert config["PRODUCT_BUNDLE_IDENTIFIER"] == bundle
        assert config["TARGETED_DEVICE_FAMILY"] == family
        assert config["INFOPLIST_FILE"] == "platforms/apple-extensions/Info.plist"
        assert config["SKIP_INSTALL"] == "YES" and config["APPLICATION_EXTENSION_API_ONLY"] == "YES"
        assert config["SWIFT_OBJC_BRIDGING_HEADER"] == ""
        assert ("VEY_INTERNAL" in config.get("SWIFT_ACTIVE_COMPILATION_CONDITIONS", "")) == (host=="VeyInternal")
    print(f"{host} embeds only {extension}.appex with isolated widget sources and localization resources")

# The public phone and tablet share one target. Neither the widgets nor the
# desktop package should contain hidden alternatives to the primary mark.
for host in ("Vey", "VeyInternal", "VeyMac", "VeyWidgets", "VeyInternalWidgets"):
    paths = {Path(ref.get("path", "")).name for ref in members(host, "PBXResourcesBuildPhase")}
    selectable = host in ("Vey", "VeyInternal")
    assert ("PhoneIcons.xcassets" in paths) == selectable, (host, paths)
    for cfg in settings(host):
        names = cfg.get("ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES", "")
        if isinstance(names, str):
            names = names.split()
        assert set(names) == ({"Fold", "Bloom"} if selectable else set()), (host, names)
        if selectable:
            assert cfg["ASSETCATALOG_COMPILER_APPICON_NAME"] == "AppIcon"
        if host == "VeyMac":
            assert cfg["ASSETCATALOG_COMPILER_APPICON_NAME"] == "MacIcon"
catalog = root / "platforms/apple"
assert {f.name for f in (catalog / "PhoneIcons.xcassets").iterdir() if f.is_dir()} == {
    "Fold.appiconset", "Bloom.appiconset", "PreviewFold.imageset", "PreviewBloom.imageset"}
assert not any("Fold" in f.name or "Bloom" in f.name for f in (catalog / "Assets.xcassets").rglob("*"))
assert (catalog / "Assets.xcassets/AppIcon.appiconset/icon.png").read_bytes() == (root / "brand/Icon.png").read_bytes()
print("Script is the primary mark. Only phone and tablet app targets include Fold and Bloom.")
