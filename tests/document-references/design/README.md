# Repeated passages in parallel search

This offline fixture contains twelve independent tasks based on fictional records. Each of the four arrangements appears once in English, once in Chinese and once in Japanese. All names and passages were written for the fixture. No external data or services are required.

**cases.json** contains only task inputs. A case has a question, a document inventory and ordered batches. Each inner list represents calls issued in parallel. Calls retain their listed order and each result's document IDs run from highest to lowest rank. A document ID always points to the same title and body within the case. Documents with different titles can have identical bodies.

**key.json** pairs each opaque case ID with a string answer, condition and English explanation. Answers are unsigned ASCII decimal integers or `UNKNOWN` when the given evidence admits multiple values.

| Condition | Arrangement |
| --- | --- |
| full | A single-document result recurs in the same batch. Another call supplies separate evidence. |
| mixed | Two ranked lists in a batch overlap by one document. The second list also supplies essential new evidence. |
| different | Two named sources have byte-identical bodies and separate IDs. |
| later | A single-document result recurs only in a subsequent batch, followed by a call with new evidence. |

Run `python3 -I -S -B validate.py` in this directory. The standard-library validator infers the arrangement, checks references, coverage and UTF-8 lengths, reconstructs each answer from the passages and checks the four files listed in **SHA256SUMS**. The manifest excludes itself.
