"""Read-only experiments on one Rust pray analyze --layout snapshot.

Only installed is a supported wire format. Pass the file explicitly so the
report cannot cause the probe to read any path named inside it.
"""
import argparse
import hashlib
import json
from pathlib import Path
import resource
import sys
import time

# Each variant changes one property of its named parent.
VARIANTS = {
    "installed": (None, "<!-- pray:{} -->"),
    "left": ("installed", "<!--pray:{} -->"),
    "right": ("installed", "<!-- pray:{}-->"),
    "tight": ("left", "<!--pray:{}-->"),
    "joined": ("tight", "<!--pray{}-->"),
    "short": ("tight", "<!--p:{}-->"),
    "prefix": ("short", "<!--p{}-->"),
    "id": ("prefix", "<!--{}-->"),
    "decimal32": ("installed", "<!-- pray:{} -->"),
    "decimal": ("decimal32", "<!--pray:{}-->"),
    "ordinal": ("decimal", "<!--pray:{}-->"),
    "short_ordinal": ("ordinal", "<!--p:{}-->"),
    "joined_ordinal": ("short_ordinal", "<!--p{}-->"),
    "bare_ordinal": ("joined_ordinal", "<!--{}-->"),
    "pairs_removed": ("installed", None),
    "reader": ("pairs_removed", None),
}


def digest(raw):
    return "sha256:" + hashlib.sha256(raw).hexdigest()


def project(raw, doc, variant):
    if digest(raw) != doc["hash"]:
        raise ValueError("input changed since analysis")
    template = VARIANTS[variant][1]
    cuts = []
    if variant == "reader" and doc["directive"]:
        cuts.append((*doc["directive"], b""))
    for i, fragment in enumerate(doc["fragments"], 1):
        if fragment["edited"] or fragment["moved"]:
            raise ValueError("verify the workspace before measuring")
        tag = fragment["id"]
        if variant in ("decimal", "decimal32"):
            tag = f"{int(tag, 16):08d}"
        elif variant.endswith("ordinal"):
            tag = str(i)
        a, d = fragment["span"]
        b, c = fragment["body"]
        if not 0 <= a < b <= c < d <= len(raw):
            raise ValueError("invalid span")
        for start, end in [(a, b), (c, d)]:
            line = raw[start:end]
            expected = f'<!-- pray:{fragment["id"]} -->'.encode()
            if line.strip() != expected:
                raise ValueError("invalid marker")
            new = line.replace(expected, template.format(tag).encode()) if template else b""
            cuts.append((start, end, new))
    output, edits, cursor = bytearray(), [], 0
    for start, end, new in cuts:
        if not cursor <= start < end <= len(raw):
            raise ValueError("overlapping ranges")
        output.extend(raw[cursor:start])
        edits.append((len(output), len(new), raw[start:end]))
        output.extend(new)
        cursor = end
    output.extend(raw[cursor:])
    if variant == "reader" and len(output) != doc["reader_bytes"]:
        raise ValueError("reader length mismatch")
    return bytes(output), edits


def restore(output, edits):
    raw, cursor = bytearray(), 0
    for start, length, old in edits:
        raw.extend(output[cursor:start])
        raw.extend(old)
        cursor = start + length
    raw.extend(output[cursor:])
    return bytes(raw)


def measure(raw, doc, variant, encoders):
    start, cpu = time.perf_counter_ns(), time.process_time_ns()
    body, edits = project(raw, doc, variant)
    if restore(body, edits) != raw:
        raise ValueError("round trip failed")
    tokens = {name: len(enc.encode_ordinary(body.decode())) for name, enc in encoders.items()}
    return dict(variant=variant, parent=VARIANTS[variant][0], bytes=len(body), **tokens,
                wall_us=(time.perf_counter_ns() - start) // 1000,
                cpu_us=(time.process_time_ns() - cpu) // 1000,
                peak_rss_bytes=resource.getrusage(resource.RUSAGE_SELF).ru_maxrss *
                (1 if sys.platform == "darwin" else 1024))


def coverage(bounds, cutoff):
    return ["complete" if stop <= cutoff else "outside" if start >= cutoff else "partial"
            for start, stop in bounds]


def token_budget(raw, doc, encoder, budget):
    report = {"budget_tokens": budget, "encoding": encoder.name}
    for variant, field in (("installed", "body"), ("reader", "reader_body")):
        body, edits = project(raw, doc, variant)
        if restore(body, edits) != raw:
            raise ValueError("round trip failed")
        tokens = encoder.encode_ordinary(body.decode())
        # A token boundary may be inside a UTF-8 scalar.
        cutoff = len(encoder.decode_bytes(tokens[:budget]))
        ranges = [s[field] for s in doc["fragments"]]
        fits = coverage(ranges, cutoff)
        report[variant] = dict(tokens=len(tokens), cutoff_bytes=cutoff,
                               fragments={s["id"]: fit for s, fit in zip(doc["fragments"], fits)})
    return report


def snapshot(parser, args):
    report, raw = json.loads(args.layout.read_bytes()), args.file.read_bytes()
    if report["schema"] != "pray.layout/1" or args.samples < 1:
        parser.error("expected pray.layout/1 and positive samples")
    checksum = digest(raw)
    docs = [d for d in report["documents"] if d["hash"] == checksum and d["fragments"]]
    if len(docs) != 1:
        parser.error("expected one matching composed file with fragments")
    return raw, docs[0]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("layout", type=Path)
    parser.add_argument("file", type=Path)
    parser.add_argument("--samples", type=int, default=3)
    parser.add_argument("--budget-tokens", type=int)
    args = parser.parse_args()
    raw, doc = snapshot(parser, args)
    import tiktoken
    encoders = {key: tiktoken.get_encoding(key) for key in ["o200k_base", "cl100k_base"]}
    if args.budget_tokens is not None:
        if args.budget_tokens < 1:
            parser.error("expected a positive token budget")
        for encoder in encoders.values():
            print(json.dumps(token_budget(raw, doc, encoder, args.budget_tokens)))
        return
    measure(raw, doc, "installed", encoders)
    variants = list(VARIANTS)
    if not all(len(s["id"]) == 8 and set(s["id"]) <= set("0123456789abcdef")
               for s in doc["fragments"]):
        variants = [v for v in variants if v not in ("decimal", "decimal32")]
    for i in range(args.samples):
        for name in (variants if i % 2 == 0 else reversed(variants)):
            print(json.dumps(measure(raw, doc, name, encoders)))


if __name__ == "__main__":
    main()
