"""Run from the root of a trusted checkout. Keep document contents in pipes."""
import json
import math
import re
import subprocess
from collections import Counter
from pathlib import Path
from statistics import median
from time import perf_counter, process_time

HERE = Path(__file__).parent
TASKS = json.loads((HERE / "tasks.json").read_text())
CORPORA = ("prayers", "workspace")


def snapshot(source, lines=False):
    code = """
        import {input} from './usr/scripts/prayer-corpus/inventory.mjs';
        const data = input(process.argv[1],'.');
    """
    if lines:
        code += """
        import {passages, overlap} from './usr/scripts/prayer-corpus/passages.mjs';
        for(const key of ['prayers','workspace']) {
            const rows = passages(data[key]);
            data[key] = {rows, pairs:overlap(rows,4).pairs};
        }
        """
    result = subprocess.check_output(["node", "--input-type=module", "-e",
                                      code + "process.stdout.write(JSON.stringify(data))", "--", source])
    return json.loads(result)


def summary(samples):
    return {"median": round(median(samples), 3),
            "p95": round(sorted(samples)[math.ceil(len(samples)*.95)-1], 3)}


def measure(action, repeats=5):
    result = action()
    wall, cpu = [], []
    for _ in range(repeats):
        start, clock = perf_counter(), process_time()
        result = action()
        wall.append((perf_counter()-start)*1000)
        cpu.append((process_time()-clock)*1000)
    return result, {"wall_ms": summary(wall), "cpu_ms": summary(cpu)}


def tokenize(data, filename):
    from tokenizers import Tokenizer
    encoder = Tokenizer.from_file(str(filename))

    def ids(text):
        return encoder.encode(text, add_special_tokens=False).ids

    source = set(doc["text"] for doc in data["prayers"])
    shared = [doc["text"] for doc in data["workspace"] if doc["text"] in source]
    results = {"shared_files": len(shared), "shared_tokens": sum(len(ids(s)) for s in shared)}
    for key in CORPORA:
        texts = [doc["text"] for doc in data[key]]
        counts, timings = measure(lambda: [len(ids(s)) for s in texts])
        results[key] = dict(timings, total=sum(counts), unique=sum(dict(zip(texts, counts)).values()),
                            joined=len(ids("\n\n".join(texts))), longest=max(counts))
    bundle = "\n\n".join(block["prayers"] for block in data["contexts"].values())
    entry = next(doc["text"] for doc in data["workspace"] if doc["path"] == "AGENTS.md")
    results["entry"] = len(ids(entry))
    results["bundle"] = len(ids(bundle))
    questions = [task[2] for task in TASKS]
    for key, texts in (("context_first", [bundle+"\n\n"+q for q in questions]),
                       ("question_first", [q+"\n\n"+bundle for q in questions])):
        sequences = [ids(s) for s in texts]
        results[key] = next((i for i, col in enumerate(zip(*sequences)) if len(set(col)) > 1),
                            min(map(len, sequences)))
    return results


def retrieve(docs):
    """Question-only BM25 over unique nonblank lines. No labels or choices in the query."""
    def terms(text):
        return re.findall(r"[^\W_]+", text.lower())

    rows = list(dict.fromkeys(line.strip() for doc in docs for line in doc["text"].splitlines()
                              if line.strip() and not line.startswith("<!-- pray:")))
    counts = [Counter(terms(row)) for row in rows]
    frequency = Counter(word for bag in counts for word in bag)
    average = sum(bag.total() for bag in counts) / len(rows)
    norms = [1.2*(.25+.75*bag.total()/average) for bag in counts]

    def search(question):
        weights = {word: math.log((len(rows)+1)/(frequency[word]+.5)) for word in terms(question)}
        scores = [sum(weight*bag[word]*2.2/(bag[word]+norm) for word, weight in weights.items()
                      if word in bag) for bag, norm in zip(counts, norms)]
        return [rows[i] for i in sorted(range(len(rows)), key=scores.__getitem__, reverse=True)[:5]]
    return search
