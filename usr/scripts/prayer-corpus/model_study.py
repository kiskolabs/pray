"""Offline, constrained multiple-choice evaluation with rotated answer positions."""
import json
import os
import resource
import sys
from pathlib import Path
from time import perf_counter, process_time

from study import CORPORA, TASKS, measure, retrieve, snapshot, summary, tokenize


def variants(data):
    contexts = data["contexts"]
    bundle = "\n\n".join(block["prayers"] for block in contexts.values())
    entry = next(doc["text"] for doc in data["workspace"] if doc["path"] == "AGENTS.md")
    result = {"none": [""]*len(TASKS), "oracle": [], "bundle": [bundle]*len(TASKS),
              "entry": [entry]*len(TASKS)}
    for name, evidence, *_ in TASKS:
        block = contexts[name]
        assert block["prayers"] == block["workspace"]
        assert evidence in block["prayers"] and evidence in entry
        result["oracle"].append(block["prayers"])
    timings = {}
    for key in CORPORA:
        search, build = measure(lambda: retrieve(data[key]))
        selections, query = measure(lambda: [search(q) for _, _, q, *_ in TASKS])
        timings[key] = {"index": build, "batch": query}
        result[key] = ["\n".join(rows) for rows in selections]
        result[key+"_reverse"] = ["\n".join(reversed(rows)) for rows in selections]
    return result, timings


def prompt(context, task, rotation):
    _, _, question, options, _ = task
    choices = options[rotation:] + options[:rotation]
    answers = "\n".join(f"{letter}. {text}" for letter, text in zip("ABCD", choices))
    return ("Use the reference if relevant. Answer with one letter A, B, C or D only.\n"
            f"<reference>\n{context}\n</reference>\n{question}\n{answers}\nAnswer:")


def evaluate(directory, cases):
    import mlx.core as mx
    from mlx_lm import load
    from mlx_lm.generate import generate_step

    model, tokenizer = load(str(directory), tokenizer_config={"trust_remote_code": False})
    letters = [tokenizer.encode(c, add_special_tokens=False) for c in "ABCD"]
    assert all(len(ids) == 1 for ids in letters)
    indices = mx.array([ids[0] for ids in letters])

    def predict(content):
        start, clock = perf_counter(), process_time()
        rendered = tokenizer.apply_chat_template([dict(role="user", content=content)],
                                                 tokenize=False, add_generation_prompt=True)
        ids = tokenizer.encode(rendered, add_special_tokens=False)
        _, scores = next(generate_step(mx.array(ids), model, max_tokens=1))
        choice = int(mx.argmax(scores[indices]).item())
        mx.synchronize()
        return dict(tokens=len(ids), choice=choice, wall_ms=round((perf_counter()-start)*1000, 3),
                    cpu_ms=round((process_time()-clock)*1000, 3))

    results = {key: [] for key in cases}
    for texts in cases.values():
        predict(prompt(texts[0], TASKS[0], 0))
    keys = list(cases)
    for r in range(4):
        for i, task in enumerate(TASKS):
            shift = (r*len(TASKS)+i) % len(keys)
            order = keys[shift:] + keys[:shift]
            for key in reversed(order) if r % 2 else order:
                context = cases[key][i]
                row = predict(prompt(context, task, r))
                results[key].append(dict(row, task=i, rotation=r, evidence=task[1] in context,
                                         correct=(row["choice"]+r) % 4 == task[4]))
        print("Completed rotation", r, file=sys.stderr, flush=True)
    return results


def summarize(rows):
    return dict(correct=sum(x["correct"] for x in rows), evidence=sum(x["evidence"] for x in rows[:len(TASKS)]),
                total_input=sum(x["tokens"] for x in rows), per_task=[
                    sum(x["correct"] for x in rows if x["task"] == i) for i in range(len(TASKS))],
                **{k: summary([x[k] for x in rows]) for k in ("wall_ms", "cpu_ms", "tokens")})


if __name__ == "__main__":
    os.environ.update(HF_HUB_OFFLINE="1", TRANSFORMERS_OFFLINE="1")
    source, directory, oss = sys.argv[1:]
    directory = Path(directory).resolve(strict=True)
    data = snapshot(source)
    counts = {"qwen": tokenize(data, directory / "tokenizer.json"), "oss": tokenize(data, oss)}
    cases, timings = variants(data)
    rows = evaluate(directory, cases)
    print(json.dumps(dict(tokenizers=counts, retrieval=timings, rows=rows,
                          results={k: summarize(v) for k, v in rows.items()},
                          maxrss=resource.getrusage(resource.RUSAGE_SELF).ru_maxrss)))
