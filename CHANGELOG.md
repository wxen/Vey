# Changes

## 1.0.2 · 24 December 2026

- Windows and Android now re-encode one selected image locally, strip metadata, show a send preview and keep private directory tokens on their own origins.
- Added per-route disclosure, a four-model comparison panel, iPhone widgets, Live Activities and an explicit turn-by-turn speech path. Lock-screen status excludes chat text.
- Separated on-screen pagination from model context selection. Added note expiry and chat scopes. Improved lexical retrieval of earlier same-chat facts and recorded both gains and failures.
- Hardened cancellation around pending media, audio callbacks and temporary chat cleanup. Added an opt-in UI test with a local event-stream server.

## 1.0.1 · 24 December 2026

- Fixed Windows transport setup with a libcurl build that omits netrc support. Verified a live HTTPS catalog fetch and validated the fallback content host.
- Restricted the public Gitee catalog redirect to its HTTPS content origin and exact file path. Original credentials must not cross this boundary.
- Added appearance checks that relaunch after a system icon change, bounded voice capture and a second guard for stale attachment imports.

## 1.0.0 · 24 December 2026

- Introduced local chat, user-managed endpoints, agent loops, checked tools, scoped provider state, optional memory, research and language selection.
- Added the Apple, Windows and Android hosts, the SDK lock file, a static catalog and a set of original code-drawn app icons.
