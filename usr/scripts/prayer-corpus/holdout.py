"""Frozen external evaluation. Only file checksums and aggregate results belong in the repository."""
import hashlib
import json
import re
import sys
from pathlib import Path

FIXTURES = Path("testdata/shared/analysis/multilingual")
PLAN = json.loads((FIXTURES / "protocol.json").read_text())


def verified(root):
    paths = {}
    for entry in (FIXTURES / "heldout.sha256").read_text().splitlines():
        digest, name = entry.split()
        path = (FIXTURES if name == "protected-rules.json" else root) / name
        if hashlib.sha256(path.read_bytes()).hexdigest() != digest:
            raise ValueError(f"review changed source before scoring {name}")
        paths[name] = path
    return paths


def tokens(path):
    for block in path.read_text().split("\n\n"):
        lines = block.splitlines()
        text = next((s[9:] for s in lines if s.startswith("# text = ")), "")
        words = [s.split("\t") for s in lines if s and not s.startswith("#")]
        if not text or len(words) > 60 or any(not w[0].isdigit() for w in words):
            continue
        tests = {"imperative": "Mood=Imp" in block, "particle": any(w[3] == "PART" for w in words),
                 "abbreviation": "Abbr=Yes" in block or any(re.fullmatch(r"\w{1,4}\.", w[1]) for w in words),
                 "short": "Mood=Imp" in block and len(words) <= 6}
        tags = [key for key, yes in tests.items() if yes]
        if tags:
            yield [text, [w[1] for w in words], tags]


def git_messages(path):
    for block in path.read_text().split("\n\n"):
        if "#, fuzzy" in block:
            continue
        match = re.search(r'^msgid (".*")\nmsgstr (".*")$', block, re.M)
        if not match or not block.endswith(match[0]):
            continue
        src, target = map(json.loads, match.groups())
        if not target or "\n" in src + target:
            continue
        if re.search(r"\b(?:do not|never|must not|only|permission)\b", src, re.I) and "--" in src:
            flags = re.findall(r"--[a-z][a-z-]+", src)
            if flags:
                yield [target, flags]


def aligned(path):
    languages = PLAN["xnli"]["languages"]
    with path.open() as stream:
        for line in stream:
            row = json.loads(line)
            if row["language"] in languages:
                yield row


def external(paths):
    paws = PLAN["paws_x"]
    pairs = {}
    for lang in paws["languages"]:
        items = json.loads(paths[lang+".rows"].read_text())["rows"]
        assert [x["row_idx"] for x in items] == list(range(paws["length"]))
        pairs[lang] = [[x["row"][k] for k in ("sentence1", "sentence2", "label")] for x in items]
    data = list(aligned(paths["xnli.jsonl"]))
    cues = re.compile(r"\b(?:not|no|never|cannot|only|must|may|can|allowed|without)\b|n't\b", re.I)
    ids = {x["pairID"] for x in data if x["language"] == "en"
           and cues.findall(x["sentence1"].lower()) != cues.findall(x["sentence2"].lower())}
    nli = {lang: [[x["sentence1"], x["sentence2"], x["gold_label"]] for x in data
                  if x["pairID"] in ids and x["language"] == lang] for lang in PLAN["xnli"]["languages"]}
    assert all(len(rows) == len(ids) for rows in nli.values())
    return dict(paws=pairs, xnli=nli, rules=json.loads(paths["protected-rules.json"].read_text()),
                ud={k[:2]: list(tokens(p)) for k, p in paths.items() if k.endswith(".conllu")},
                git={k[:2]: list(git_messages(p)) for k, p in paths.items() if k.endswith(".po")})


if __name__ == "__main__":
    data = external(verified(Path(sys.argv[1])))
    with Path(sys.argv[2]).open("x") as output:
        json.dump(data, output)
    print({k: {lang: len(items) for lang, items in d.items()} for k, d in data.items() if isinstance(d, dict)})
