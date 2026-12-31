# Refresh selected SDKs

Run from the Vey checkout with a local Git workspace. Omit `--workspace` to use `../SDK`.

```sh
python3 scripts/vendor_sdks.py --workspace ../SDK --only agents-sdk --only mcp-tools-sdk
python3 scripts/vendor_sdks.py --check
```

Repeat `--only` for each SDK. The command reads only those source checkouts. Omitting the option refreshes all five SDKs. A clean snapshot uses the tracked license and source blobs at the recorded commit. Review the resulting files, notices and `vendor/sources.json` together. All reads are local.

`--check` always verifies the complete vendor tree and needs no SDK checkout. It cannot be combined with `--only`. During integration, `--local` permits uncommitted input and marks it `working-tree`. Without an explicit selection it skips absent checkouts. Use `--check --local` for that intermediate state. Repin the changed SDKs from reviewed commits and run a normal `--check` before release.

The existing snapshots must match the manifest, including unselected SDKs. Review local edits first. If a source file was intentionally retired, review its removal and its manifest entry together before retrying. The script never removes an obsolete source automatically. Run one writer at a time. Files are staged before replacement and the manifest is published last. Rollback on a write error is best effort and cannot protect against process termination or concurrent writers.

Run `python3 -IB tests/sdk-sync/test_vendor_sdks.py -v` for offline checks. The tests use temporary Git repositories and synthetic vendor files, including a substitute JSON header and its checksum in a private copy of the script.
