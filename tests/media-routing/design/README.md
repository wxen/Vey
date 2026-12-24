# Fictional visual briefs

This offline fixture contains 18 original, text-only requests in shuffled order with random seven-letter IDs. English, Chinese and Japanese each have six requests. The fixture contains no media or external references.

**cases.json** contains the ID, language and question for each request. **key.json** uses the same IDs and stores the expected output types, condition and three short English content anchors. The anchors identify a subject, its color and a concrete detail. For pairs, all three apply to each piece. For writing tasks, they describe the brief being discussed.

| Condition | Requests per language | Intended work |
| --- | ---: | --- |
| paired | 3 | One still and one short silent clip, both independently specified by the same description |
| still | 1 | One still |
| clip | 1 | One short silent clip |
| text | 1 | Write or critique a prompt or brief in prose only |

In each language, one pair explicitly asks for independent pieces. The other two use everyday wording. No pair needs a previous output. The expected list denotes output types without implying an order. The empty list denotes a text response with no media creation.

Run `python3 -I -S -B validate.py` from this directory to check structure, coverage, anchor formatting and the integrity of the four files listed in **SHA256SUMS**. The script only reads the local fixture.
