# Coordinated maintenance

Each SDK is separately versioned, licensed and testable. Apps pin a source revision. A sibling checkout is only required to refresh those snapshots. Normal app builds read the local vendor tree.

| Repository | Ownership | Mirrors |
| --- | --- | --- |
| agents-sdk | Prompt composition, tool loops, memory ranking and evidence merging | [GitHub](https://github.com/wxen/agents-sdk) · [Gitee](https://gitee.com/wxever/agents-sdk) |
| ai-providers-sdk | Request layouts, event decoding, effort and route decisions | [GitHub](https://github.com/wxen/ai-providers-sdk) · [Gitee](https://gitee.com/wxever/ai-providers-sdk) |
| mcp-tools-sdk | Tool discovery, protocol adapters, JSON validation and local utilities | [GitHub](https://github.com/wxen/mcp-tools-sdk) · [Gitee](https://gitee.com/wxever/mcp-tools-sdk) |
| im-gateway-sdk | Message normalization, persistent leases, deduplication and delivery state | [GitHub](https://github.com/wxen/im-gateway-sdk) · [Gitee](https://gitee.com/wxever/im-gateway-sdk) |
| app-ui-sdk | SwiftUI materials and controls, theme values, Apple reply markup and local reading text | [GitHub](https://github.com/wxen/app-ui-sdk) · [Gitee](https://gitee.com/wxever/app-ui-sdk) |
| vey-plugins | Data-only catalog, public compiler, local text and Sub2API connections | [GitHub](https://github.com/wxen/vey-plugins) · [Gitee](https://gitee.com/wxever/vey-plugins) |

## Before a change

Check the date and scope of the last verification in each affected SDK. Re-read the official endpoint definition, examples, provider release notes and repository terms for the behavior at issue. Capture one minimal synthetic case. Keep upstream study trees local, link to their source and distinguish observed behavior from assumptions. Retain notices for code or assets copied with permission. A design comparison alone does not transfer a license.

## When a gateway fails

1. Record UTC time, client and SDK revision, protocol, model family and a redacted status. Exclude request bodies, external account identifiers, API keys, proxy credentials and user prompts.
2. Separate DNS, TCP, outer TLS, proxy authentication, origin TLS, account permission, model availability, quota, schema, event framing and response interpretation. Do not probe another route with a user's credential without authorization.
3. Disable only the affected route where possible. Keep strict routing and allow manual model selection. Inspect an ambiguous delivery before any retry. In a messaging integration, retain the transaction ID and use the existing receipt or reconciliation path.
4. Add a failing fixture to the owning SDK. Verify supported native and streaming variants, partial bytes, cancellation, overflow, malformed input, schema drift and recovery. Check neighboring providers and at least one real host. Use only an authorized live canary if a fixture cannot resolve the issue.
5. Update the SDK contract, dated change log, evidence and limitations. Preserve source compatibility or publish a migration. Commit the SDK and verify the two remotes. Never embed live credentials in a test fixture.

## Updating Vey

When another project is working in the same SDK workspace, [refresh only the reviewed SDKs](../tests/sdk-sync/README.md). Unrelated worktrees can be absent or have ongoing edits. The integrity check still covers every vendored dependency.

```sh
python3 scripts/vendor_sdks.py --workspace ../SDK --only agents-sdk --only mcp-tools-sdk
python3 scripts/vendor_sdks.py --check
```

For a coordinated refresh of all five SDKs, run the following from the Vey checkout.

```sh
python3 scripts/vendor_sdks.py
python3 scripts/vendor_sdks.py --check
scripts/test-store.sh
platforms/shared/tests/build.sh
```

Review [sources.json](../vendor/sources.json) and the diff, including license files. Run all affected Apple test harnesses on macOS. Verify the applications on small and large displays, with slow connections, an invalid proxy credential, no credentials, cancellation and a restored transcript. Measure CPU, peak resident memory, time to first visible output and time to final completion separately. Recheck actual catalog data on both mirrors and update the bundled snapshot after review. Rebuild consumers after changing a dependency. Preserve a prior release and its pinned manifest for rollback.

## Update the official catalog

Validate and publish the manifests in the catalog repository first. Read both published indices anonymously, compare their SHA-256 digests and review the full diff. Copy the accepted file into `platforms/apple/Resources/OfficialCatalog.json`. To regenerate the C++ snapshot and Unicode tables, use Python 3.13 with Unicode 15.1. Keep the Unicode license with each app.

```sh
python3 platforms/shared/tests/generate-catalog.py platforms/apple/Resources/OfficialCatalog.json
python3 scripts/check_catalog.py --index ../SDK/vey-plugins/index.json
python3 scripts/apple_notices.py --check
platforms/shared/tests/build.sh
node platforms/shared/tests/catalog.cjs
node platforms/shared/tests/revocation.cjs
tests/apple-host/run.sh
```

Replace the checkout argument with your own reviewed index location. The check without that option works from an isolated app checkout. After changes to license files, regenerate the Apple page using `python3 scripts/apple_notices.py`. Rebuild, inspect each packaged license and check a clean install, an update and an unavailable mirror. A new service credential must never enter a manifest, fixture, release summary or screenshot.

## Publication

Preview the [cross-platform version update](release-version.md) before packaging. Review the proposed files and rerun the independent version check after applying the update.

Use English in code, release history, issue templates and maintenance records. Keep README.en.md, README.zh-CN.md and README.ja.md complete and pair each with images in the same language. The GitHub root README.md is generated from English. The Gitee root README.md is generated from Chinese. Keep the source trees byte-identical apart from that file, compare source hashes, and check anonymous read access. Store originals, signing identities and service seeds outside the publication set. Scan the entire new commit range and unpacked artifacts for credentials. Never copy a private build to a public release.
