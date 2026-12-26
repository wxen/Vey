# Apple context integration

Run `tests/apple-host/run.sh` on macOS with a working Swift toolchain, SQLite and Node.js. It compiles the actual host, C++ database, agent, tools and provider codecs and uses an isolated temporary database with the [five historical scenarios](../long-context/cases.json). The test exercises the real request-preparation code. It sends no requests, obtains no credentials and changes no account.

For each scenario it writes 225 synthetic messages, opens a page with only 80 messages, and tests 4,096, 24,576 and 65,536 input estimates. The active facts per question total 12. All three budgets must retain every necessary statement. An expired pin, a disabled note, a private-chat input and a record scoped to a different conversation must remain isolated. The negative cases also cover a false same-subject message in a different chat, a live summary with a truncated database page and clips ending in the middle of a multibyte character.

The noise sweep inserts 0, 4, 24, 36, 92 and 100 additional user entries before the recent page for the English and Chinese charge questions. They share the topic name but concern unrelated activities. It verifies what the model can see before decoding, not the quality of an answer. A sufficiently repetitive topic, a missing keyword or evidence beyond the scan budget can still cause a miss. See [context integration observations](../../docs/history-recovery.md).

The separate [observations.json](observations.json) records ten one-off streamed calls to a user-configured text service. It stores the synthetic integer target, the observed value, counters and completion flags. There is no automation to replay paid requests.

## Development regression cases

- [Initial notes](NoteChecks.swift) compares the SDK's final selection with the references attached to the reply. It covers local storage, legacy decoding, export projection, edits, changed scope, stale operations, disabled entries, missing records and changes to a background service or proxy during a request.

- [Research and notebook](ResearchChecks.swift) populates 710 notes and 74 documents. It checks older records outside the first page, tag and title searches, a scoped share picker, expiration, deletion and an unrelated document. It tests three scripts at each of three synthesis budgets, preserves the user question and both ends of each excerpt, and rejects incomplete or refused evidence.
- [Activity](ActivityChecks.swift) covers a real calculation, a repeated dispatch, permission denial, empty and successful document matches and a structured MCP error. It exercises cancellation before the second model starts, a late callback, supersession, unavailable descriptions and private chats. The description uses an injected in-memory closure.
- [Discovery](DiscoveryChecks.swift) exercises a stateless two-page MCP server, cache scope and invalidation, missing freshness, keyword selection in three languages, six available servers and a stalled seventh server. The fake transport handles real JSON-RPC requests without opening sockets.

- [Research plan](PlanChecks.swift) checks individual assignments, opt-outs, same-named sources, long multilingual excerpts, unknown labels, preflight limits and bounded review lifetime.

The fan-out fixture holds the initial responders until all three slots are busy. Nine responsive peers each return discovery metadata and two tool pages. A tenth peer stays pending beyond the normal eight-second deadline. The test checks 28 fixture requests, every tool and source in the nine complete catalogs, explicit cancellation of the slow peer, and no remaining tasks. It uses the product deadline and does not require a particular timer resolution from the host.
