# Account sign-in and gateway credentials

Status reviewed on 24 December 2026 UTC. A service login can establish who owns an account without granting the app model access. Keep an account session, a model authorization and a gateway API key separate. The receiver, allowed use and revocation path differ.

## Sub2API

The existing connector takes a user-supplied API root and a key issued by that gateway. Its [upstream web router](https://github.com/Wei-Shaw/sub2api/blob/main/frontend/src/router/index.ts) includes a key page and a sign-in screen. The [upstream key API](https://github.com/Wei-Shaw/sub2api/blob/main/frontend/src/api/keys.ts) operates in the gateway's own user session. A deployment can change its public site, paths and sign-in behavior.

On Apple devices install the provider connector, then configure your own gateway under **Services**. A standard HTTPS origin or its `/v1` root enables **Open gateway key manager**. Check the destination shown next to the button. The system browser opens the gateway's `/keys` page, where you can sign in and choose a gateway key. Return to the service editor and paste it into the secure field. A gateway hosted under another path or administrative domain requires its operator's key-management address. Windows and Android continue to accept the API key directly.

The app constructs this shortcut from the typed origin alone. It excludes embedded credentials, query strings, fragments, local-only profiles, removed plugins and custom paths. A browser visit uses its own network configuration and cookies. Vey's per-service proxy applies to requests sent by the app. Web sign-in never imports browser cookies, opens the keychain of another app, reads the clipboard automatically or forwards a consumer subscription session to the gateway.

The [settings checks](../tests/apple-settings/Checks.swift) cover eight accepted destinations and 18 exclusions, without launching a browser. We had no live gateway tenant for sign-in, account limits or revocation. No account or key was created for these tests.

## Separate OpenAI integration under consideration

[Sign in with ChatGPT for open-source applications](https://developers.openai.com/siwc/token-sharing-open-source) describes an authorization path for eligible accounts. The [registration flow](https://developers.openai.com/siwc/token-sharing-open-source/sign-in) distinguishes identity from plan usage and binds the authorization to the documented OpenAI API resource.

A future integration should use the system browser and an explicit, short-lived callback with the documented protections. Show the account and requested rights before use. Store returned credentials under a dedicated direct-service identity. [Renewal and sign-out](https://developers.openai.com/siwc/token-sharing-open-source/profiles-and-sessions) must stay bound to the right user, registered client and device. Never export the tokens to a connector, diagnostic trace, sync record, proxy credential or a user-supplied API root.

The [preview limitations](https://developers.openai.com/siwc/token-sharing-open-source/preview-limitations) affect request fields, streaming, tool grouping, context reconstruction and which hosted capabilities are supported. A working API-key request cannot simply be replayed with a different credential. Validate cancellation, wrong-account callbacks, revoked scopes, expirations, concurrent sessions, unsupported tools, rate limits and mobile browser return behavior before exposing this option. This flow has not been implemented or tested in Vey.

## Claude

Anthropic's [credential and third-party usage guidance](https://code.claude.com/docs/en/legal-and-compliance) distinguishes a person's use of Anthropic clients from third-party services. For a third-party client, use a supported [Claude API credential](https://platform.claude.com/docs/en/manage-claude/authentication) or an authorized cloud provider. Vey does not turn a Claude.ai subscription login into a gateway credential. Revisit an account-link option if Anthropic offers a documented integration for it.
