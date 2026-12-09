#!/usr/bin/env python3
"""Measures how often the suggestion bar offers the word being typed, with `KeyVoxTypingHarness bars`.

`make` turns sentences into bar probes: for every word of a sentence after its first, the text
before the cursor (the sentence up to the word, punctuation included) asks for the next word
before any letter of it is typed ("next"), after its first letter ("c1", words of two letters or
more) and after its first two ("c2", words of three letters or more), the letters lowercased.
`score` reads the bars `KeyVoxTypingHarness bars --ranked` wrote for them and counts a word
offered when the bar's words, best first and without the typed letters, hold it (lowercased, with
"’" read as "'"): next words in the top 1 and 3, completions in the top 1 and 2, the two words a
bar shows beside the typed letters. Given the bars of another run of the same probes, it adds the
difference with a 95% interval from a paired bootstrap over sentences, and it reports how long
the bars took, by kind.

    bar_probes.py make <sentences> <probes.json>
    KeyVoxTypingHarness bars --probes <probes.json> --output <bars.json> --language ru --ranked
    bar_probes.py score <probes.json> <bars.json> [--against <other-bars.json>]

Sentences are one a line, or JSON lines with a "text" field.
"""

import argparse
import collections
import json
import random
import re
import statistics

WORD = re.compile(r"[^\W\d_]+(?:['’][^\W\d_]+)*")
MEASURES = [("next", 1), ("next", 3), ("c1", 1), ("c1", 2), ("c2", 2)]


def normalized(word):
    return word.replace("’", "'").lower()


def sentences(path):
    with open(path, encoding="utf-8") as lines:
        for line in lines:
            line = line.strip()
            if line:
                yield json.loads(line)["text"] if line.startswith("{") else line


def make(sentences_path, probes_path):
    probes, keys = [], []
    for number, text in enumerate(sentences(sentences_path)):
        spans = [(match.start(), normalized(match.group())) for match in WORD.finditer(text)]
        for index in range(1, len(spans)):
            start, word = spans[index]
            letters = word.replace("'", "")
            for typed, kind in (("", "next"), (word[:1], "c1"), (word[:2], "c2")):
                if len(letters) < len(typed) + 1:
                    continue
                probes.append({"context": [], "prefix": "", "text": text[:start] + typed})
                keys.append({"sentence": number, "kind": kind, "word": word, "typed": typed})
    with open(probes_path, "w", encoding="utf-8") as out:
        json.dump(probes, out, ensure_ascii=False)
    with open(probes_path + ".keys", "w", encoding="utf-8") as out:
        json.dump(keys, out, ensure_ascii=False)
    print(f"{len(probes)} probes written to {probes_path}")


def hits(probes_path, bars_path):
    """For each probe, its key and the bar's words that count."""
    with open(probes_path + ".keys", encoding="utf-8") as keys_file, open(bars_path, encoding="utf-8") as bars_file:
        keys, bars = json.load(keys_file), json.load(bars_file)
    if len(keys) != len(bars):
        raise SystemExit(f"{bars_path} has {len(bars)} bars for {len(keys)} probes")
    rows = []
    for key, bar in zip(keys, bars):
        words = [normalized(item.strip('"“”«»„')) for item in bar["bar"]]
        if key["typed"]:
            words = [word for word in words if word != key["typed"]]
        rows.append((key, words, bar.get("milliseconds")))
    return rows


def rate(rows, kind, top):
    chosen = [(key, words) for key, words, _ in rows if key["kind"] == kind]
    return sum(key["word"] in words[:top] for key, words in chosen) / max(1, len(chosen)), len(chosen)


def difference(rows, others, kind, top, repetitions=2000):
    by_sentence = collections.defaultdict(list)
    for (key, words, _), (_, other_words, _) in zip(rows, others):
        if key["kind"] == kind:
            by_sentence[key["sentence"]].append((key["word"] in words[:top]) - (key["word"] in other_words[:top]))
    sentence_numbers = list(by_sentence)
    count = sum(len(values) for values in by_sentence.values())
    estimate = sum(sum(values) for values in by_sentence.values()) / count
    draws = random.Random(1)
    resampled = []
    for _ in range(repetitions):
        sample = [draws.choice(sentence_numbers) for _ in sentence_numbers]
        resampled.append(sum(sum(by_sentence[s]) for s in sample) / sum(len(by_sentence[s]) for s in sample))
    resampled.sort()
    return estimate, resampled[int(repetitions * 0.025)], resampled[int(repetitions * 0.975)]


def score(probes_path, bars_path, against):
    rows = hits(probes_path, bars_path)
    others = hits(probes_path, against) if against else None
    for kind, top in MEASURES:
        value, count = rate(rows, kind, top)
        line = f"{kind} top {top}: {100 * value:.1f}% of {count}"
        if others:
            other, _ = rate(others, kind, top)
            estimate, low, high = difference(rows, others, kind, top)
            line += f" (against {100 * other:.1f}%: {100 * estimate:+.1f} points, 95% {100 * low:+.1f} to {100 * high:+.1f})"
        print(line)
    for kind in ("next", "c1", "c2"):
        times = sorted(milliseconds for key, _, milliseconds in rows if key["kind"] == kind and milliseconds is not None)
        if times:
            p95 = times[round((len(times) - 1) * 0.95)]
            print(f"{kind} bars: {statistics.fmean(times):.2f} ms on average, {statistics.median(times):.2f} at the median, {p95:.2f} at the 95th percentile")


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    commands = parser.add_subparsers(dest="command", required=True)
    make_command = commands.add_parser("make")
    make_command.add_argument("sentences")
    make_command.add_argument("probes")
    score_command = commands.add_parser("score")
    score_command.add_argument("probes")
    score_command.add_argument("bars")
    score_command.add_argument("--against")
    arguments = parser.parse_args()
    if arguments.command == "make":
        make(arguments.sentences, arguments.probes)
    else:
        score(arguments.probes, arguments.bars, arguments.against)


if __name__ == "__main__":
    main()
