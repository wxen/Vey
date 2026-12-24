# SPDX-License-Identifier: MIT
"""Bounds on substitution repairs over all optimal raw alignments."""


def aligned(raw, converted, reference, raw_edits):
    """Return extrema over equally good raw alignments, or None for a length change.

    Each DP cell holds cost, low/high repair count and low/high damage count.
    Only minimum-cost predecessor edges survive. The two intervals are marginal
    bounds and need not attain their endpoints on the same alignment.
    """
    if len(raw) != len(converted):
        return None
    previous = [(index, 0, 0, 0, 0) for index in range(len(reference) + 1)]
    for i, (original, replacement) in enumerate(zip(raw, converted), 1):
        current = [(i, 0, 0, 0, 0)]
        for j, target in enumerate(reference, 1):
            diag = previous[j - 1]
            good = int(original != target and replacement == target)
            bad = int(original == target and replacement != target)
            options = [
                (diag[0] + (original != target), diag[1] + good, diag[2] + good,
                 diag[3] + bad, diag[4] + bad),
                (previous[j][0] + 1, *previous[j][1:]),
                (current[-1][0] + 1, *current[-1][1:]),
            ]
            best = min(x[0] for x in options)
            eligible = [x for x in options if x[0] == best]
            current.append((
                best,
                min(x[1] for x in eligible), max(x[2] for x in eligible),
                min(x[3] for x in eligible), max(x[4] for x in eligible),
            ))
        previous = current
    total, min_help, max_help, min_harm, max_harm = previous[-1]
    if total != raw_edits:
        raise ValueError("Independent alignment disagrees with the recorded baseline")
    return dict(min_help=min_help, max_help=max_help, min_harm=min_harm, max_harm=max_harm)
