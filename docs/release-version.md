# Update Vey release metadata

From the checkout root, preview a release with standard Python 3. The command prints the old and proposed values and lists the files that would change.

```sh
python3 -IB scripts/set_version.py --version 1.7.1 --build 21
```

To keep the marketing version, omit `--version`. A build-only update touches `project.yml`, the generated Xcode project and the Android manifest.

```sh
python3 -IB scripts/set_version.py --build 21
```

After reviewing the preview, repeat the chosen command with `--write`. Run the existing checker and inspect the diff before packaging.

```sh
python3 -IB scripts/set_version.py --version 1.7.1 --build 21 --write
python3 -IB scripts/check_versions.py
git diff
```

The command accepts three decimal version components without leading zeros. The major component is 1–65535, the minor and patch components are 0–65535, and the required build is 1–2100000000. Choose a build suitable for the intended release. The script does not consult a store or enforce release ordering.

A version change also updates the shared Settings label, MSIX identity, Windows assembly, Windows builder and Windows resource file. The Windows package revision stays zero. Release notes, SDK versions and dependency numbers are outside this command.

All eight files must agree before a write. If a setting is missing, ambiguous or inconsistent, review that file and run the preview again. The command stages replacements and backups, rechecks the inputs and replaces each changed file atomically. An ordinary replacement failure triggers rollback. A crash or power loss can interrupt a multi-file operation. Check the diff and any remaining `.set-version-*/old` copies before continuing.

Run `python3 -IB tests/release-version/test_set_version.py` to exercise the command and independent checker on disposable copies of the eight files.
