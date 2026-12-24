# Changes

## 1.0.1 · 24 December 2026

- Fixed Windows transport setup with a libcurl build that omits netrc support. Verified a live HTTPS catalog fetch and validated the fallback content host.
- Restricted the public Gitee catalog redirect to its HTTPS content origin and exact file path. Original credentials must not cross this boundary.
- Added appearance checks that relaunch after a system icon change, bounded voice capture and a second guard for stale attachment imports.

## 1.0.0 · 24 December 2026

- Introduced local chat, user-managed endpoints, agent loops, checked tools, scoped provider state, optional memory, research and language selection.
- Added the Apple, Windows and Android hosts, the SDK lock file, a static catalog and a set of original code-drawn app icons.
