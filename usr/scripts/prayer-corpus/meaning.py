"""Optional local Apple English encoder. The all-pairs matrix is for small studies only."""
import json
import resource
import subprocess
import sys
from collections import defaultdict
from time import perf_counter

import numpy as np

from study import CORPORA, HERE, TASKS, retrieve, snapshot, summary


def normalize(matrix):
    norms = np.linalg.norm(matrix, axis=1, keepdims=True)
    assert np.all(norms > 0) and np.isfinite(norms).all()
    return matrix / norms


def encode(binary, texts):
    response = subprocess.check_output([binary], input=json.dumps(texts).encode())
    header, payload = response.split(b"\n", 1)
    info = json.loads(header)
    assert info["items"] == len(texts)
    return normalize(np.frombuffer(payload, dtype=np.float32).reshape(len(texts), info["dimension"])), info


def clusters(rows, vectors, k=6):
    documents = defaultdict(set)
    for i, row in enumerate(rows):
        for doc, _ in row["at"]:
            documents[doc].add(i)
    keys = sorted(documents)
    means = normalize(np.array([vectors[sorted(documents[d])].mean(axis=0) for d in keys]))
    centers = means[:1]
    while len(centers) < k:
        i = (means @ centers.T).max(axis=1).argmin()
        centers = np.vstack((centers, means[i]))
    for _ in range(50):
        labels = (means @ centers.T).argmax(axis=1)
        updated = normalize(np.array([means[labels == i].mean(axis=0) for i in range(k)]))
        if np.array_equal(updated, centers):
            break
        centers = updated
    scores = means @ centers.T
    return [[keys[j] for j in np.argsort(-scores[:, i]) if labels[j] == i] for i in range(k)]


def analyze(binary, data):
    rows = data["rows"]
    texts = [row["text"] for row in rows]
    assert 6 <= len(rows) <= 5000
    matrix, info = encode(binary, texts + [q for _, _, q, *_ in TASKS])
    vectors, questions = matrix[:len(rows)], matrix[len(rows):]
    scores = vectors @ vectors.T
    candidates = [(int(i), int(j), float(scores[i, j]))
                  for i, j in zip(*np.where(np.tril(scores, -1) >= .9))]
    lexical = {(p["i"], p["j"]) for p in data["pairs"]}
    extra = sorted((p for p in candidates if p[:2] not in lexical), key=lambda p: -p[2])
    rankings = np.argsort(-(questions @ vectors.T), axis=1)
    hits = [any(task[1] in texts[i] for i in order[:5]) for order, task in zip(rankings, TASKS)]
    return dict(pairs=len(candidates), extra=extra, hits=hits,
                clusters=clusters(rows, vectors)), info


def timed(binary, data, key):
    start = perf_counter()
    before = resource.getrusage(resource.RUSAGE_CHILDREN)
    result, info = analyze(binary, data[key])
    after = resource.getrusage(resource.RUSAGE_CHILDREN)
    wall = perf_counter()-start
    return result, dict(wall=wall, encoder=info["seconds"],
                        encoder_cpu=after.ru_utime+after.ru_stime-before.ru_utime-before.ru_stime)


def calibration(binary):
    base = HERE.parents[2] / "testdata/shared/analysis/multilingual"
    cases = json.loads((base / "challenge.json").read_text())["en"]
    for row in json.loads((base / "pairs.json").read_text())["en"]:
        cases.extend([label, row[0], row[i]] for i, label in enumerate(
            ("equivalent", "conflict", "extension"), 1))
    vectors, info = encode(binary, [s for _, a, b in cases for s in (a, b)])
    by_label = defaultdict(list)
    for i, (label, _, _) in enumerate(cases):
        by_label[label].append(float(vectors[2*i] @ vectors[2*i+1]))
    return dict(revision=info["revision"], dimension=info["dimension"], scores=by_label)


if __name__ == "__main__":
    source, binary = sys.argv[1:]
    data = snapshot(source, lines=True)
    output = {"labels": calibration(binary)}
    timings = defaultdict(list)
    for turn in range(4):
        for key in reversed(CORPORA) if turn % 2 else CORPORA:
            result, sample = timed(binary, data, key)
            if turn:
                assert result == output[key]
                timings[key].append(sample)
            output[key] = result
        print("Completed pass", turn, file=sys.stderr, flush=True)
    for key in CORPORA:
        rows = data[key]["rows"]
        search = retrieve(rows)
        output[key]["lexical_hits"] = [any(e in s for s in search(q)) for _, e, q, *_ in TASKS]
        output[key]["eligible"] = sum(any(e in r["text"] for r in rows) for _, e, *_ in TASKS)
        output[key]["seconds"] = {name: summary([t[name] for t in timings[key]]) for name in sample}
    output["maxrss"] = resource.getrusage(resource.RUSAGE_SELF).ru_maxrss
    output["child_maxrss"] = resource.getrusage(resource.RUSAGE_CHILDREN).ru_maxrss
    print(json.dumps(output))
