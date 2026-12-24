# Offline transfer interchange

Run `tests/apple-transfer/run.sh` on macOS with Xcode, Python 3.10+, Node.js 20+ and SQLite. No iCloud sign-in, model, live API credential or test device is required.

The SQLite fixture uses two disposable stores. It checks independent copies on repeated import, source changes after review, disabled and restricted notes, missing or invalid fields, the real file reader and rejected symbolic links. The interoperability fixture exchanges six synthetic messages in each direction with the independent Web Crypto implementation, including mixed languages, multiple notes and large messages. The two directions also cover 44 rejected attempts. A successful interchange validates the profile for these examples. It is not an independent security audit.

Only the final test bridge receives generated fixture keys. It requires input and output pipes or sockets. The normal Apple application never includes this bridge.
