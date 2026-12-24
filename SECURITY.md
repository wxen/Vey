# Reporting and handling security issues

Use [private vulnerability reporting on GitHub](https://github.com/wxen/Vey/security/advisories/new) when available. If private reporting is unavailable, request a private contact through a public issue without disclosing the sensitive details. Do not post credentials, chat content, proxy URLs, provider traces, personally identifying screenshots, signing materials or raw device logs.

Include the platform, build number, enabled integrations, expected behavior and a minimal synthetic case. If a provider secret was exposed, revoke it at its source first. Deleting a local record or a Git commit does not revoke a credential.

## Boundaries

- Only a configured service receives its own credentials. Model and connector requests cannot change a credential source. Application-layer routing is independent of a system VPN or transparent proxy.
- A configured proxy is strict by default. A direct retry is an explicit per-service choice restricted to rejection of the outer proxy authentication. Never downgrade a TLS failure.
- A catalog is a bounded data document. It cannot install device executables or register a credential destination. Users must enter gateway origins themselves. An arbitrary gateway may record their requests.
- Do not put secrets in prompts, skills, message text, memory entries or appearance JSON. Treat model output, tool schemas, web pages and synchronized content as external input. Review actions before granting them.
- Protect the device account. Saved files and exported chats can contain sensitive data. The threat model does not include a compromised operating system.
