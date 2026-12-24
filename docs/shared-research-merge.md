# Long research reports on Windows and Android

The [shared coordinator](../platforms/shared/native/engine.cpp) keeps each completed report intact through 4,096 UTF-8 bytes. Above that limit it keeps up to 2,033 bytes from the start and 2,034 from the end, separated by `\n[excerpt shortened locally]\n` (29 bytes). Each cut moves inward to a UTF-8 code point boundary. A word or a combined character can still be split. The limit covers the report text. JSON escaping, source labels, instructions and the original question count separately against the request budget.

**Research details** flags only analyses shortened by a successful local merge. Refused and unfinished replies stay out. The merge keeps the question intact and leaves the approved source list unchanged. A label in the retained ending cannot authorize a citation.

## What reached synthesis

Six synthetic reports placed an initial figure, a correction and a final figure in different positions. The first three used repeated ASCII or CJK characters (6,066 bytes each). Three held-out variants used mixed scripts, emoji or JSON escapes (7,266 bytes each). The table counts markers in the resulting request body.

| Marker present | First 4,096 bytes | Beginning and end |
|---|---:|---:|
| Initial figure | 6/6 | 6/6 |
| Correction near the middle | 6/6 | 0/6 |
| Final figure | 0/6 | 6/6 |

**A correction confined to the middle can be lost.** These positions were chosen to expose that tradeoff. The counts measure text retention only. They cannot predict answer accuracy or provider behavior.

## Reproduce offline

From the repository root, run the following with C++17 and Node.js.

~~~sh
sh platforms/shared/tests/build.sh
node platforms/shared/tests/context.cjs
~~~

[Native checks](../platforms/shared/tests/engine.cpp) cover 4,095, 4,096, 4,097 and 65,536 bytes, every interior cut in two-, three- and four-byte characters, malformed UTF-8 and missing workers. [Renderer checks](../platforms/shared/tests/context.cjs) compare the prefix reference with the OpenAI-format request captured by an in-memory transport. They inspect the English, Chinese and Japanese review text in both host profiles. Each distinct report is counted once. No device or live provider is required.

## Follow-up

A [4,320-report study](../tests/research-excerpts/README.md) compared four alternatives that also preserve part of the middle. Each recovered the six middle corrections. Each also lost additional randomly located facts, increased the estimated token count in some cases, or both. The current rule keeps the two ends and identifies an omission. A user should check the original sources before relying on a long shortened report.
