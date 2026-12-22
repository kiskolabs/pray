"""One-token substitutions on explicitly supplied segments. No source path is opened."""
import argparse
import hashlib
import json
import math
import re
from pathlib import Path


def check(condition):
    if not condition:
        raise ValueError("Invalid study plan or measurement")


def content(text):
    check(isinstance(text, str) and text.strip() and len(text) <= 4096 and "<|" not in text)
    return text


def prepare(rules, encode):
    check(isinstance(rules, list) and 1 <= len(rules) <= 64)
    sources, originals, edits = [], [], []
    seen = set()
    for rule in rules:
        path, export = content(rule["path"]), rule["export"]
        if export is not None:
            content(export)
        line, column = rule["line"], rule["column"]
        check(all(type(n) is int and 1 <= n <= 8388608 for n in (line, column)))
        check((path, line, column) not in seen)
        seen.add((path, line, column))
        text = content(rule["text"])
        original, edit = text+"\n", content(rule["replacement"])+"\n"
        before, after = encode(original), encode(edit)
        check(len(before) == len(after) and sum(a != b for a, b in zip(before, after)) == 1)
        originals.append(original)
        edits.append(edit)
        sources.append(dict(path=path, export=export, line=line, column=column,
                            tokens=len(before), sha256=hashlib.sha256(text.encode()).hexdigest()))
    return sources, originals, edits


def measure(plan, encode, observe):
    order = plan["order"]
    check(order in ("AB", "BA"))
    report = content(plan["report"])
    sources, originals, edits = prepare(plan["rules"], encode)
    tasks = plan["tasks"]
    check(isinstance(tasks, list) and 1 <= len(tasks) <= 128)
    check(len({t["task"] for t in tasks}) == len(tasks))
    for task in tasks:
        check(re.fullmatch(r"[a-zA-Z0-9_.+-]{1,128}", task["task"]) and task["expected"] in ("A", "B"))
        content(task["question"])
    start = "<|im_start|>system\nUse the project rules. Answer with a single letter, " + " or ".join(order)+".\n"
    results = []
    for task in tasks:
        end = "<|im_end|>\n<|im_start|>user\n"+task["question"]+"<|im_end|>\n<|im_start|>assistant\n"

        def prompt(lines):
            parts = [start, *lines, end]
            ids = encode("".join(parts))
            check(len(ids) <= 2048 and ids == [n for part in parts for n in encode(part)])
            return ids

        ids = prompt(originals)
        before, weights = observe(ids, True)
        check(len(weights) == len(ids) and all(0 <= w <= 1 for w in weights))
        check(math.isclose(sum(weights), 1, abs_tol=1e-5))
        after, attention = [], []
        offset = len(encode(start))
        for i, source in enumerate(sources):
            stop = offset + source["tokens"]
            attention.append(sum(weights[offset:stop]))
            offset = stop
            changed = prompt([*originals[:i], edits[i], *originals[i+1:]])
            score, _ = observe(changed, False)
            after.append(score)
        check(all(0 <= score <= 1 for score in [before, *after]))
        results.append(dict(task=task["task"], expected=task["expected"], input=len(ids),
                            before=before, after=after, attention=attention))
    return dict(schema="pray.influence/1", report=report, order=order, rules=sources, tasks=results)


if __name__ == "__main__":
    from qwen_attention import load
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("checkpoint", type=Path)
    parser.add_argument("plan", type=Path)
    args = parser.parse_args()
    check(args.plan.is_file() and args.plan.stat().st_size <= 65536)
    plan = json.loads(args.plan.read_text(encoding="utf-8"))
    model, encode, observe = load(args.checkpoint.resolve(strict=True))
    print(json.dumps(dict(model=model, **measure(plan, encode, observe)), allow_nan=False, indent=2))
