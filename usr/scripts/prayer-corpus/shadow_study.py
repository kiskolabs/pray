"""Measure optional comparison bases from a trusted pray.layout/1 report.

No storage, merge or ownership decisions. Only the Rust CLI parses destinations.
The caller supplies a trusted checkout and previous lock identity for comparison.
"""
import argparse
from dataclasses import dataclass
import json
from pathlib import Path
import re
import zlib

from marker_study import digest, snapshot
from reader_profiles import TAG


@dataclass(frozen=True)
class View:
    identity: tuple
    gaps: tuple
    spans: tuple


def view(raw, doc):
    if digest(raw) != doc["hash"] or not doc["fragments"]:
        raise ValueError("expected a matching composed document")
    keys, gaps, spans, seen = [], [], [], set()
    cursor = 0
    for row in doc["fragments"]:
        start, stop = row["span"]
        tag = row["id"]
        if tag in seen or not TAG.fullmatch(tag.encode()) or not cursor <= start < stop <= len(raw):
            raise ValueError("ambiguous layout")
        seen.add(tag)
        keys.append((tag, row["package"], row["export"]))
        gaps.append(raw[cursor:start])
        spans.append(raw[start:stop])
        cursor = stop
    gaps.append(raw[cursor:])
    return View((doc["path"], tuple(keys)), tuple(gaps), tuple(spans))


def index(frame, scope):
    return scope, frame.identity, tuple(map(digest, frame.gaps)), tuple(map(digest, frame.spans))


def change(old, disk, new):
    if old == disk:
        return "unchanged" if old == new else "source"
    if disk == new:
        return "same change"
    return "disk" if old == new else "diverged"


def compare(record, scope, disk, new):
    """Compare exact paired spans. The proposed render does not own the gaps."""
    if record is None or record[:2] != (scope, disk.identity) or new.identity != disk.identity:
        return None
    _, _, gaps, spans = record
    return {
        "gaps": [i for i, (old, now) in enumerate(zip(gaps, disk.gaps, strict=True))
                 if old != digest(now)],
        "spans": [change(old, digest(now), digest(after))
                  for old, now, after in zip(spans, disk.spans, new.spans, strict=True)],
    }


def recover(gaps, donor, expected):
    """Try exact reconstruction in memory. The digest is independently supplied."""
    pieces = [part for pair in zip(gaps[:-1], donor.spans, strict=True) for part in pair]
    raw = b"".join([*pieces, gaps[-1]])
    if digest(raw) != expected:
        raise ValueError("no exact reconstruction")
    return raw


def sizes(raw, doc):
    frame = view(raw, doc)
    if recover(frame.gaps, frame, doc["hash"]) != raw:
        raise ValueError("round trip failed")
    # Compare payloads only. All candidates share the ordered identity and scope.
    _, _, gaps, spans = index(frame, None)
    words = re.findall(r"\w+|[^\w\s]+|\s+", raw.decode())
    lexical = json.dumps(words, separators=(",", ":"), ensure_ascii=False).encode()
    if "".join(json.loads(lexical)).encode() != raw:
        raise ValueError("lexical round trip failed")
    payloads = {
        "snapshot": raw,
        "lexical": lexical,
        "binary_hashes": b"".join(bytes.fromhex(h.removeprefix("sha256:")) for h in gaps + spans),
        "gaps": json.dumps([part.decode() for part in frame.gaps],
                           separators=(",", ":"), ensure_ascii=False).encode(),
    }
    return {"fragments": len(spans), "outside_bytes": sum(map(len, frame.gaps)),
            "payload_bytes": {k: len(v) for k, v in payloads.items()},
            "zlib_bytes": {k: len(zlib.compress(v)) for k, v in payloads.items()}}


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("layout", type=Path)
    parser.add_argument("file", type=Path)
    parser.set_defaults(samples=1)
    print(json.dumps(sizes(*snapshot(parser, parser.parse_args()))))
