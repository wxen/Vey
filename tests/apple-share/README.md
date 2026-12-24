# Incoming draft tests

Run `tests/apple-share/run.sh` from the repository root. Xcode and Python 3 are required. The script links the existing document reader, image preparation code and local tool adapter. A disposable directory holds all test data. The target uses Swift 5 mode with complete concurrency checks and compiler warnings treated as errors.

The checks run on synthetic content. They do not call a model, fetch a web page, start another application, use a real clipboard, edit settings or invoke a system service menu. The test target does not simulate OS registration. See the [Apple sharing guide](../../docs/apple-sharing.md) for manual deployment checks.
