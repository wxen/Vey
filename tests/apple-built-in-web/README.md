# Opt-in public web check on an Apple host

This one-off observation ran on 24 December 2026 UTC using an isolated macOS host with no configured model service, search API key, saved account or proxy. It used the client tool selector, built-in reader, HTML extraction, public-link review, destination checks and request counters. It submitted no user content to a model. This check does not measure whether a model chooses to browse.

| Operation | Public request | Recorded outcome |
| --- | --- | --- |
| Read | [MCP tools specification](https://modelcontextprotocol.io/specification/2026-07-28/server/tools) | HTTP 200. Both the tool discovery and invocation method names were present. |
| Search | DuckDuckGo HTML search for `Model Context Protocol tools specification` | HTTP 200. A result pointed to the official specification site. |

Both operations were presented for review. The first attempt was declined before any dispatch. The second approved the exact synthetic payload for the expected domain. Each operation issued one network request without a fallback. The [receipt](observation.json) contains byte counts, selection names, timings and checks. No page text is stored. The selector also offered a calculator on the reading task. No calculation was requested.

## Run manually

The following test makes two real HTTPS requests. The search provider and site can observe the device's network address and the public request. No proxy or alternate credential is configured by the fixture. Endpoints can change, throttle or refuse requests. Do not put this test on an automated schedule. The normal integration tests stay offline.

```sh
bash tests/apple-built-in-web/run.sh "$PWD/.web-observation" --live-public-links
```

Use macOS with Xcode and a fresh output directory. Inspect `web-check.json` for `toolCompleted`, `matchedPublicTarget` and HTTP status separately. A successful request does not guarantee useful results. A local-only chat keeps network tools unavailable. Use local documents when no network is allowed.
