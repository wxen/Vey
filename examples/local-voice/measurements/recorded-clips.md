# Recorded Mandarin clips on the Mac companion

**24 December 2026 UTC.** The recorded-file route accepted the same eight public Mandarin items used for the [paired script study](zh-hans/README.md), with 317 normalized reference characters. This separate pass converted each test recording to mono 24 kHz AAC in an M4A container, using a 48 kbit/s target. The model and source credentials stayed on the test computer.

The test started each of the two ordinary local modes and two explicitly selected Simplified Chinese modes in the foreground. Every mode passed authenticated model discovery and shutdown. Each ordinary mode transcribed a speech-only fixture without creating an extra alternative. Each Chinese mode received all eight M4A recordings through the local HTTP adapter. No prompt, tool, microphone or playback was involved. No model provider received the recordings.

| CPU model | Raw errors | After conversion | Changed recordings | Median local HTTP time |
| --- | ---: | ---: | ---: | ---: |
| Tiny Q5_1 | 123 / 317 · 38.8% | 76 / 317 · 24.0% | 5 / 8 | 262 ms |
| Small Q5_1 | 70 / 317 · 22.1% | 32 / 317 · 10.1% | 4 / 8 | 1,240.5 ms |

The receiver in this experiment used the C++ provider parser compiled into the application. It read the rendered text from the first alternative. When the characters changed, the second alternative preserved the original. This test verified the adapter and parser boundary. It did not use the phone microphone, check the text field by visual inspection or time a real conversation.

The [earlier WAV comparison](zh-hans/README.md) used a different segmentation path. AAC encoding, resampling, gating and how adjacent segments are combined can all affect exact text. These are separate runs with shared source items. Display conversion can help match the reference writing system while leaving recognition errors intact. Do not interpret it as improved hearing or accuracy on names.

For adapter checks without a corpus, run `python -IB tests/test_script_display.py` in the parent directory. See the [measurement procedure](README.md) for corpus attribution, input order, word and character normalization. Source audio and transcripts are excluded from the repository.
