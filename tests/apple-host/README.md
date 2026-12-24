# Apple context integration

Run `tests/apple-host/run.sh` on macOS with a working Swift toolchain, SQLite and Node.js. It compiles the actual host, C++ database, agent, tools and provider codecs and uses an isolated temporary database with the [five historical scenarios](../long-context/cases.json). The test exercises the real request-preparation code. It sends no requests, obtains no credentials and changes no account.

For each scenario it writes 225 synthetic messages, opens a page with only 80 messages, and tests 4,096, 24,576 and 65,536 input estimates. The active facts per question total 12. All three budgets must retain every necessary statement. An expired pin, a disabled note, a private-chat input and a record scoped to a different conversation must remain isolated. The negative cases also cover a false same-subject message in a different chat, a live summary with a truncated database page and clips ending in the middle of a multibyte character.

The noise sweep inserts 0, 4, 24, 36, 92 and 100 additional user entries before the recent page for the English and Chinese charge questions. They share the topic name but concern unrelated activities. It verifies what the model can see before decoding, not the quality of an answer. A sufficiently repetitive topic, a missing keyword or evidence beyond the scan budget can still cause a miss. See [context integration observations](../../docs/history-recovery.md).

The separate [observations.json](observations.json) records ten one-off streamed calls to a user-configured text service. It stores the synthetic integer target, the observed value, counters and completion flags. There is no automation to replay paid requests.
