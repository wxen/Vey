# Offline Apple messaging checks

On a Mac with Xcode, run `tests/apple-messaging/run.sh` from the project root. This compiles the Swift actor, the real C++ queue and the native JSON bridge against SQLite. A test transport serves fixed in-memory replies for Telegram, Slack and Matrix. The tests never connect to a service, open a real account or send a message.

The checks cover account isolation, local read status, thread replies, cooldowns, Retry-After, interrupted transmissions, manual resolution of unknown delivery, resending with the original ID, verification of Matrix room encryption, pagination and reopening an existing database. The test scans the disposable database and any remaining sidecars for synthetic credential markers.

The tests exercise protocol behavior. They do not establish provider permissions, actual channel delivery or visual accessibility on a physical device.
