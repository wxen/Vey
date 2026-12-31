# Vey architecture

Vey is a local application that delegates inference to explicitly configured services. It has no hosted account database or mandatory gateway. It keeps the chat interface and durable conversation independent of an individual vendor’s message layout.

## One turn

1. The host snapshots the selected conversation, provider configuration and permissions. Temporary chats skip durable history and memory. The host retains the original transcript when an input budget omits older messages.
2. The agents SDK selects effort, instructions and a bounded set of saved notes. The tools SDK ranks local capabilities and authorized MCP schemas. Data returned by a tool does not enter the privileged instruction layer.
3. The provider SDK translates the exchange to one native API. It can preserve provider-specific state in memory during a tool loop. That handle is scoped to one service, credential revision and request. It is destroyed when the exchange ends.
4. The platform resolves the credential late, verifies the destination, enforces the request budget and opens the requested network route. The SDK consumes actual streaming bytes. The host updates visible text and activity without storing private provider state.
5. A tool must have an issued identifier, a matching local binding and valid arguments. The host presents the destination and arguments before a remote or consequential action. Incremental dispatch is off by default and is limited to reversible local reads. Tool JSON becoming temporarily parseable is insufficient evidence of completion.
6. The host appends one matching result, then requests the next turn. Cancellation, a repeated call, output limits and tool budgets stop the loop. Partial responses are distinguishable from completed replies. The Apple execution ledger prevents duplicate dispatch across restart.
7. A final response is stored with its public metadata. Optionally the user can save a note, create a separate branch or generate a checkpoint. Only a selected memory model with the automatic memory setting enabled receives a post-turn extraction request.

## Formats and surfaces

- [Local store](../core/src/Store.cpp) implements transactional writes, tombstones, conflict ordering, paged reads, a bounded SQLite page cache and a persistent dispatch ledger. The Apple client owns durable chat state through [LocalStore](../platforms/apple/Storage/Store.swift). The [library](history-search.md) can scan saved message bodies in batches with a cursor. The shared C++ matcher finds literal UTF-8 ranges without copying the whole message. Searching does not give an agent access to a conversation.
- [Apple agent](../platforms/apple/Agent/Agent.swift), [HTTP and CONNECT](../platforms/apple/Network/Wire.swift), [connectors](../platforms/apple/Integrations/Connectors.swift), [media](../platforms/apple/Media) and [nearby sharing](../platforms/apple/Sync) connect platform capabilities to the C interfaces.
- [AppUI](https://github.com/wxen/app-ui-sdk/blob/26503088121098866560143e7eff4880526feee3/docs/replies.md) owns Apple reply boundaries, bounded markup, link styling and the local reading string. The client owns the stream buffer, row layout and audio lifecycle. Android and Windows reuse their existing rendered elements for speech. On all hosts, persistence and future turns retain the original source.
- [Shared native coordinator](../platforms/shared/native/engine.cpp) runs under both Android and Windows. The WebView renders packaged resources and delegates storage and network requests to the native host. The host verifies the expected WebView origin before delivering messages to the bridge.
- [Plugin protocol](https://github.com/wxen/vey-plugins/blob/main/docs/catalog.md) projects Agent Plugins manifests to a bounded JSON catalog. A new repository cannot issue an executable download, a prompt or an endpoint on the host’s behalf.
- [Request proxy reference](https://github.com/wxen/pathloom-chain) describes the independent HTTPS proxy service. A direct application route follows the device network. A proxy route authenticates the outer TLS connection and tunnels to the configured destination. Only an explicit setting can permit a direct retry after an authentication rejection at that tunnel. Origin and proxy credentials are distinct.

## Defaults, budgets and evidence

Single-model exchange is the default. Research is an explicit mode with separate workers and a parent response. A parent can process less input while the complete job consumes more. The optional descriptive model receives only public activity labels, outcomes and counts. It does not see hidden reasoning, raw API credentials or a forecast of actions that have not begun.

Always surface a change of service. Stop automatic replay after output, tool execution, a provider refusal, a credential denial or a TLS error. A user can start a new turn on a different model. Keep direct retry after proxy rejection disabled until a user explicitly requests it. Avoid retaining raw HTTP bodies in diagnostics.

See [agent controls](agent-controls.md) for local budgets and progress behavior. See [maintenance](maintenance.md) for dependency boundaries and release checks.
