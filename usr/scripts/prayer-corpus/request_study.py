"""Offline generation only. No shell, tool calls, task execution or answer keys in prompts."""
import argparse
import json
import os
import re
import sys
from pathlib import Path
from time import perf_counter

from repository_tasks import TASKS, candidate
from study import retrieve
from configuration_space import constrained


def combinations(shared, selections):
    contexts = {"shared": shared}
    for selection in selections:
        names = selection.split(",")
        key = "+".join(names)
        if key in contexts or len(names) != len(set(names)):
            raise ValueError("duplicate or reserved skill selection")
        parts = [shared]
        for name in names:
            if not re.fullmatch(r"[a-z0-9][a-z0-9-]{0,63}", name):
                raise ValueError("invalid skill name")
            path = Path(".agents/skills", name, "SKILL.md")
            if path.resolve() != path.absolute() or not path.is_file() or path.stat().st_size > 8388608:
                raise ValueError("expected local skill")
            parts.append(path.read_text(encoding="utf-8"))
        contexts[key] = "\n\n".join(parts)
    return contexts


def arms(selections=()):
    mandatory = Path("AGENTS.md").read_text()
    guide = Path("docs/text-analysis.md").read_text()
    privacy = guide.split("### Confidentiality and permission changes\n", 1)[1].split("\n## ", 1)[0]
    mandatory += "\n" + privacy
    systems = combinations(mandatory, selections)
    guide = guide.replace(privacy, "")
    start = guide.index("## Review a repeated instruction")
    end = guide.index("## Method selection")
    edited = guide[:start] + guide[end:]
    search = retrieve([{"text": guide}])
    for key, question, _ in TASKS:
        request = ("Write the configuration for pray analyze. " + question +
                   " Return exactly one compact JSON object. No Markdown, commands or explanations.")
        if selections:
            yield key, {name: [{"role": "system", "content": system},
                               {"role": "user", "content": request}] for name, system in systems.items()}
            continue
        suggestions = "\n".join(search(question))
        contexts = {}
        for arm, body in (("full", guide), ("edited", edited), ("retrieved", suggestions)):
            contexts[arm] = [{"role": "system", "content": mandatory},
                             {"role": "user", "content": "<reference>\n"+body+"\n</reference>\n"+request}]
        assert all(m[0]["content"] == mandatory for m in contexts.values())
        yield key, contexts


def run(model_dir, restrict, selections):
    os.environ.update(HF_HUB_OFFLINE="1", TRANSFORMERS_OFFLINE="1")
    import mlx.core as mx
    from mlx_lm import load, stream_generate
    from mlx_lm.sample_utils import make_sampler
    model, tokenizer = load(str(Path(model_dir).resolve(strict=True)), tokenizer_config={"trust_remote_code": False})
    results = []
    tasks = list(arms(selections))
    for repeat in range(3):
        for index, (key, contexts) in enumerate(tasks):
            order = list(contexts)
            start = (repeat+index) % len(order)
            for name in order[start:]+order[:start]:
                messages = contexts[name]
                prompt = tokenizer.apply_chat_template(messages, tokenize=False, add_generation_prompt=True)
                ids = tokenizer.encode(prompt, add_special_tokens=False)
                assert messages[0]["content"] in prompt and len(ids)+96 <= 32768
                seed = 1200 + repeat*len(tasks)+index
                mx.random.seed(seed)
                chunks = []
                sampler = make_sampler(temp=.2)
                if restrict:
                    sampler = constrained(tokenizer, sampler, mx)
                clock = perf_counter()
                for reply in stream_generate(model, tokenizer, prompt=ids, max_tokens=96,
                                             sampler=sampler):
                    chunks.append(reply.text)
                mx.synchronize()
                assert reply.prompt_tokens == len(ids)
                results.append(dict(task=key, arm=name, seed=seed, input=len(ids),
                                    generated=reply.generation_tokens, ms=round((perf_counter()-clock)*1000, 3),
                                    candidate=candidate("".join(chunks).strip())))
            print("finished", repeat, key, file=sys.stderr, flush=True)
    return results


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("checkpoint")
    parser.add_argument("--constrained", action="store_true")
    parser.add_argument("--skills", action="append", default=[], metavar="NAME[,NAME...]")
    args = parser.parse_args()
    print(json.dumps(run(args.checkpoint, args.constrained, args.skills)))
