"""Score proposed configurations with fixed argv against disposable local inputs."""
import json
import subprocess
import sys
import tempfile
from pathlib import Path
from time import perf_counter

TASKS = [
    ("words", "Show only the two most frequent words in the summary.", {"modules": ["words"], "top": 2}),
    ("private", "Return the default summary but hide all ranked terms, including sentence starters.",
     {"redact": True}),
    ("numbers", "Count numeric-only terms and preserve letter case in the default summary.",
     {"numbers": True, "case_sensitive": True}),
    ("singletons", "Export only words that occur exactly once.",
     {"frequency": {"units": ["words"], "max_count": 1}}),
    ("rank", "Export the top repeated sentence by excess words. Include all locations.",
     {"frequency": {"units": ["sentences"], "min_count": 2, "order": "excess_words", "limit": 1}}),
    ("phrases", "Export two-word and three-word phrases in that order. Hide originals and locations.",
     {"frequency": {"units": ["phrases"], "ngrams": [2, 3], "originals": False, "locations": False}}),
]
ALLOWED = {"modules", "top", "redact", "case_sensitive", "numbers", "ngram", "frequency"}


def candidate(text):
    if len(text) > 1024:
        return None
    try:
        value = json.loads(text)
    except ValueError:
        return None
    if not isinstance(value, dict) or set(value) - ALLOWED:
        return None
    return value


def evaluate(root, task, config):
    if config is None or candidate(json.dumps(config)) is None:
        return "invalid", 0
    config_path = root / "case.json"
    config_path.write_text(json.dumps(config))
    before = {p: p.read_bytes() for p in root.rglob("*") if p.is_file()}
    start = perf_counter()
    result = subprocess.run(["target/release/pray", "--path", str(root), "analyze", "--prayspec",
                             "test.prayspec", "--config", "case.json"], capture_output=True, timeout=10)
    if {p: p.read_bytes() for p in root.rglob("*") if p.is_file()} != before:
        raise RuntimeError("unexpected file write")
    if result.returncode:
        assert not result.stdout
        return "rejected", None
    data = json.loads(result.stdout)
    if task == "private" and b"canary" in result.stdout.lower():
        return "disclosed", None
    if isinstance(data, dict):
        data = data["reports"][0]["total"]
    return data, round((perf_counter() - start)*1000, 3)


def score(proposals):
    with tempfile.TemporaryDirectory() as name:
        root = Path(name)
        (root / "test.prayspec").write_text('''Package::Specification.new do |spec|
  spec.name = "sample/check"
  spec.version = "1.0.0"
  spec.files = ["note.md"]
  spec.exports = {"note" => {type: "file", path: "note.md"}}
end
''')
        (root / "note.md").write_text("Run. Run. Run. Run. Use local files only! Use local files only.\n"
                                      "Only 5. PrivateCanary. Keep tests local. Keep tests local. Only 6.\n")
        expected = {key: evaluate(root, key, oracle)[0] for key, _, oracle in TASKS}
        assert all(isinstance(v, (list, dict)) and v for v in expected.values())
        assert evaluate(root, "private", {})[0] == "disclosed"
        for row in proposals:
            task = row["task"]
            output, wall = evaluate(root, task, row.pop("candidate"))
            row["result"] = ("pass" if output == expected[task] else
                             output if isinstance(output, str) else "wrong")
            row["check_ms"] = wall
    return proposals


if __name__ == "__main__":
    print(json.dumps(score(json.load(sys.stdin))))
