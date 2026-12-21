"""Compare Pray rankings to ContractNLI evidence spans. Do not retain source or per-document IDs."""
import json
import subprocess
import sys
import tempfile
from collections import defaultdict
from pathlib import Path

from holdout import PLAN, verified


def corpus(source, root):
    labels = {}
    files = []
    (root / "docs").mkdir()
    for i, doc in enumerate(json.loads(source.read_text())["documents"]):
        path = f"docs/{i:03}.md"
        files.append(path)
        spans = [" ".join(doc["text"][a:b].splitlines()) for a, b in doc["spans"]]
        (root / path).write_text("\n".join(spans))
        labels[path] = [set() for _ in spans]
        for annotation in doc["annotation_sets"]:
            for name, result in annotation["annotations"].items():
                for index in result["spans"]:
                    labels[path][index].add((name, result["choice"]))
    (root / "sample.prayspec").write_text('''Package::Specification.new do |spec|
  spec.name = "sample/evidence"
  spec.version = "1.0.0"
  spec.files = %s
  spec.exports = {"notes" => {type: "folder", path: "docs"}}
end
''' % json.dumps(files))
    return labels


def describe(labels, locations):
    matches = defaultdict(set)
    for path, line in locations:
        for predicate, verdict in labels[path][line-1]:
            matches[predicate].add((path, verdict))
    shared = [items for items in matches.values() if len({path for path, _ in items}) > 1]
    return bool(shared), any(len({v for _, v in items}) > 1 for items in shared)


def segments(labels, root, order, minimum):
    config = {"frequency": {"units": ["sentences"], "min_count": PLAN["segment"]["min_count"],
                            "min_words": minimum, "order": order, "originals": False}}
    (root / "options.json").write_text(json.dumps(config))
    raw = subprocess.check_output(["target/release/pray", "--path", str(root), "analyze", "--prayspec",
                                   "sample.prayspec", "--config", "options.json"])
    rows = json.loads(raw)
    marked = [describe(labels, [(row["documents"][d]["path"], n) for d, n, *_ in row["locations"]])
              for row in rows]
    top = PLAN["segment"]["top"]
    return dict(groups=len(rows), evidence=sum(m for m, _ in marked), top=len(rows[:top]),
                useful=sum(m for m, _ in marked[:top]), opposing=sum(v for _, v in marked[:top]),
                different=sum(not row["literal_equal"] for row in rows[:top]),
                excess=sum(row["excess_words"] for row in rows[:top]))


def passages(labels, root):
    code = """
      import {readFileSync} from "node:fs";
      import {overlap,passages,literalDiff} from "./usr/scripts/prayer-corpus/passages.mjs";
      const paths=JSON.parse(readFileSync(0,"utf8"));
      const docs=paths.map(path=>({text:readFileSync(process.argv[1]+"/"+path,"utf8")}));
      const rows=passages(docs);
      const {pairs}=overlap(rows,4);
      const output=pairs.map(({i,j,jaccard,containment})=>{
        const {before,after}=literalDiff(rows[i].text,rows[j].text);
        return {jaccard,containment,changed:before!==after,a:rows[i].at,b:rows[j].at};
      });
      console.log(JSON.stringify(output));
    """
    pairs = json.loads(subprocess.check_output(["node", "--input-type=module", "-e", code, str(root)],
                                              input=json.dumps(list(labels)).encode()))
    paths = list(labels)
    for p in pairs:
        left = [(paths[d], n) for d, n in p["a"]]
        right = [(paths[d], n) for d, n in p["b"]]
        results = [describe(labels, [a, b]) for a in left for b in right if a[0] != b[0]]
        p.update(shared=any(m for m, _ in results), opposing=any(v for _, v in results))
        assert p["changed"]
    pairs.sort(key=lambda p: (-p["jaccard"], -p["containment"]))
    top = PLAN["passage"]["top"]
    extra = [p for p in pairs if p["jaccard"] < PLAN["passage"]["jaccard"]]
    return dict(pairs=len(pairs), extra=len(extra), useful_extra=sum(p["shared"] for p in extra),
                useful=sum(p["shared"] for p in pairs[:top]), opposing=sum(p["opposing"] for p in pairs[:top]))


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as name:
        root = Path(name)
        labels = corpus(verified(Path(sys.argv[1]))["contract.json"], root)
        result = {f"{order}_{n}": segments(labels, root, order, n)
                  for order in ["frequency", "excess_words"] for n in [1, PLAN["segment"]["min_words"]]}
        print(json.dumps(dict(documents=len(labels), rankings=result, passages=passages(labels, root))))
