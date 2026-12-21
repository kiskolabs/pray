"""A bounded output vocabulary shared across tasks. Never interpret generated commands."""
import json


def configurations():
    for name in ("words", "phrases", "duplicates", "sentences"):
        for n in (1, 2, 5, 10, 20):
            yield {"modules": [name], "top": n}
    for flag in (True, False):
        yield {"redact": flag}
        for case in (True, False):
            yield {"numbers": flag, "case_sensitive": case}
    for unit in ("words", "phrases", "sentences"):
        for field in ("max_count", "min_count", "limit"):
            for count in (1, 2, 3):
                yield {"frequency": {"units": [unit], field: count}}
        for order in ("frequency", "excess_words"):
            for limit in (1, 5):
                yield {"frequency": {"units": [unit], "min_count": 2, "order": order, "limit": limit}}
    for sizes in ([2], [3], [2, 3], [3, 4]):
        for locations in (False, True):
            for originals in (False, True):
                yield {"frequency": {"units": ["phrases"], "ngrams": sizes,
                                     "originals": originals, "locations": locations}}


def constrained(tokenizer, sample, mx):
    tree = {}
    for value in configurations():
        node = tree
        for token in tokenizer.encode(json.dumps(value, separators=(",", ":")), add_special_tokens=False):
            node = node.setdefault(token, {})
        assert not node
        node[tokenizer.eos_token_id] = {}
    current = tree

    def choose(scores):
        nonlocal current
        if not current:
            return mx.array([tokenizer.eos_token_id])
        allowed = mx.array(list(current))
        selected = allowed[sample(scores[:, allowed])]
        current = current[selected.item()]
        return selected
    return choose
