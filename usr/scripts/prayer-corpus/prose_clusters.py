"""Exclude templates, program files and Markdown code blocks before local clustering."""
import json
import re
import sys
from collections import Counter
from pathlib import PurePosixPath

from meaning import clusters, encode
from study import CORPORA, snapshot


def split(docs):
    counts, files = Counter(), Counter()
    unique = {}
    for i, doc in enumerate(docs):
        path = PurePosixPath(doc["path"])
        kind = ("template" if "templates" in path.parts else
                "code" if path.suffix != ".md" else "prose")
        files[kind] += 1
        fence = None
        for line in doc["text"].splitlines():
            if not line.strip():
                continue
            if kind != "prose":
                counts[kind] += 1
                continue
            if fence:
                counts["code"] += 1
                if re.fullmatch(r" {0,3}" + fence[0] + "{" + str(len(fence)) + r",}\s*", line):
                    fence = None
                continue
            begin = re.match(r" {0,3}([~]{3,}|[`]{3,})", line)
            if begin:
                fence = begin[1]
                counts["code"] += 1
                continue
            if line.startswith(("    ", "\t")):
                counts["code"] += 1
                continue
            if line.strip().startswith("<!-- pray:"):
                continue
            counts["prose"] += 1
            if len(re.findall(r"[^\W_]+", line)) >= 12:
                unique.setdefault(line, set()).add(i)
    rows = [{"text": s, "at": [[i, 0] for i in sorted(ids)]} for s, ids in unique.items()]
    return rows, dict(files=files, lines=counts, eligible=len(rows))


if __name__ == "__main__":
    data = snapshot(sys.argv[1])
    groups = {name: split(data[name]) for name in CORPORA}
    terms = list(dict.fromkeys(r["text"] for rows, _ in groups.values() for r in rows))
    vectors, info = encode(sys.argv[2], terms)
    lookup = {s: i for i, s in enumerate(terms)}
    output = {"encoder": info}
    for name, (rows, report) in groups.items():
        labels = clusters(rows, vectors[[lookup[r["text"]] for r in rows]])
        report["sizes"] = list(map(len, labels))
        report["centers"] = [data[name][ids[0]]["path"] for ids in labels]
        output[name] = report
    print(json.dumps(output))
