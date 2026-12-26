"""Experimental copies for measurement. Never use these bytes as write authority."""
from pathlib import PurePosixPath
import re

from marker_study import digest, project, restore


PROFILES = ("installed", "pairs", "end", "separator", "hash", "slash", "start", "counted",
            "index", "delta", "footer", "layout", "source", "count", "notice", "reader", "select")
SHORT = ("source", "notice", "count", "guide", "select")
GUIDE = b"Edit sources listed in `Prayfile`, then run `pray install`. See `Prayfile.lock`.\n\n"
BANNER = (b"\n# Agent context\n\n"
          b"Do not edit managed blocks in `AGENTS.md` or provisioned files under `.agents/`.\n"
          b"To change shared guidance, update `Prayfile` and run `pray install`.\n\n")
TAG = re.compile(rb"[a-z0-9]{8,16}")


def read_index(copy, profile, expected_hash):
    """The expected hash must come from an independent, trusted snapshot."""
    if digest(copy) != expected_hash or profile not in ("index", "delta", "footer"):
        raise ValueError("unrecognized snapshot")
    if profile == "footer":
        text, sep, line = copy.removesuffix(b"\n").rpartition(b"\n")
    else:
        line, sep, text = copy.partition(b"\n")
    prefix = f"<!-- pray-{profile}:1 ".encode()
    if not sep or not line.startswith(prefix) or not line.endswith(b" -->"):
        raise ValueError("invalid index")
    rows = {}
    cursor = 0
    for entry in line[len(prefix):-4].split(b" "):
        tag, offset, size = entry.split(b":")
        if not TAG.fullmatch(tag) or not offset.isdigit() or not size.isdigit():
            raise ValueError("invalid index entry")
        start = int(offset) + (0 if profile == "index" else cursor)
        stop = start + int(size)
        if tag in rows or not cursor <= start <= stop <= len(text):
            raise ValueError("ambiguous or invalid range")
        body = text[start:stop]
        body.decode("utf-8")
        rows[tag] = body
        cursor = stop
    return [(tag.decode("ascii"), body) for tag, body in rows.items()]


def directory(profile, spans):
    cursor, entries = 0, []
    for span in spans:
        start, stop = span["reader_body"]
        key = "" if profile == "layout" else span["id"] + ":"
        offset = start if profile == "index" else start - cursor
        entries.append(f"{key}{offset}:{stop - start}")
        cursor = stop
    return f"<!-- pray-{profile}:1 {' '.join(entries)} -->\n".encode()


def boundaries(profile, tag, size):
    marker = f"<!-- pray:{tag} -->"
    if profile in ("hash", "slash"):
        comment = "#" if profile == "hash" else "//"
        return f"{comment} pray:{tag}", f"{comment} /pray"
    if profile == "separator":
        return "<!-- -->", "<!-- -->"
    if profile == "end":
        return marker, "<!-- /pray -->"
    if profile == "start":
        return marker, ""
    if profile == "counted":
        return f"<!-- pray:{tag} {size} -->", ""
    return "", ""


def project_copy(raw, doc, profile, keep=(), short_banner=False):
    """Return copy and body ranges (UTF-8 bytes, half-open, in physical order)."""
    spans = doc["fragments"]
    tags = {s["id"] for s in spans}
    if not spans or len(tags) != len(spans) or any(not TAG.fullmatch(t.encode()) for t in tags):
        raise ValueError("expected unique canonical marker IDs")
    choices = SHORT if short_banner else PROFILES
    if profile not in choices or bool(keep) != (profile == "select") or set(keep) - tags:
        raise ValueError("select requires known IDs and is the only profile accepting --keep")
    directive_size = 0
    if doc["directive"]:
        a, b = doc["directive"]
        if not 0 <= a < b <= spans[0]["span"][0] or raw[a:b].strip() != b"<!-- pray:0 ignore-comments -->":
            raise ValueError("invalid directive")
        directive_size = b - a
    removed = directive_size
    text, edits = project(raw, doc, "reader")
    if restore(text, edits) != raw:
        raise ValueError("failed reconstruction")
    for s in spans:
        a, d = s["span"]
        b, c = s["body"]
        start, stop = s["reader_body"]
        if (start, stop) != (a - removed, a - removed + c - b) or text[start:stop] != raw[b:c]:
            raise ValueError("reader coordinates disagree")
        removed += b - a + d - c
    skip = 0
    if short_banner:
        header = raw[:directive_size]
        banner = BANNER.replace(b"\n", b"\r\n") if header.endswith(b"\r\n") else BANNER
        if (profile not in SHORT or PurePosixPath(doc["path"]).name != "AGENTS.md"
                or doc["directive"] != [0, directive_size] or not text.startswith(banner)
                or spans[0]["reader_body"][0] < len(banner)):
            raise ValueError("expected the stock AGENTS.md preamble")
        skip = len(banner)
    if profile == "installed":
        return raw, [s["body"] for s in spans]
    if profile == "pairs":
        a, b = doc["directive"] or (0, 0)
        return raw[:a] + raw[b:], [[n - directive_size for n in s["body"]] for s in spans]

    prefix = {"guide": GUIDE, "count": f"<!-- Prayfile.lock:{len(spans)} -->\n".encode(),
              "source": b"<!-- Prayfile.lock -->\n",
              "notice": b"<!-- Generated by pray -->\n"}.get(profile, b"")
    if short_banner and profile == "select":
        prefix = b"<!-- Prayfile.lock -->\n"
    suffix = b""
    if profile in ("index", "delta", "layout"):
        prefix = directory(profile, spans)
    if profile == "footer":
        suffix = b"\n" + directory(profile, spans)
    out, bounds, cursor = bytearray(prefix), [], skip
    keep = set(keep)
    for s in spans:
        start, stop = s["reader_body"]
        out.extend(text[cursor:start])
        if s["id"] in keep:
            a, d = s["span"]
            b, c = s["body"]
            opening, closing = raw[a:b], raw[c:d]
        else:
            left, right = boundaries(profile, s["id"], stop - start)
            opening = left.encode() + b"\n" if left else b""
            closing = right.encode() + b"\n" if right else b""
        out.extend(opening)
        bounds.append([len(out), len(out) + stop - start])
        out.extend(text[start:stop])
        out.extend(closing)
        cursor = stop
    out.extend(text[cursor:])
    out.extend(suffix)
    copy = bytes(out)
    if profile in ("index", "delta", "footer"):
        # Check serialization independently. This local digest does not attest origin.
        decoded = read_index(copy, profile, digest(copy))
        if decoded != [(s["id"], raw[slice(*s["body"])]) for s in spans]:
            raise ValueError("index does not recover the selected bodies")
    return copy, bounds
