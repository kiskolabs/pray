"""Compare default token boundaries across all clients using the same frozen external inputs."""
import json
import subprocess
import sys
import tempfile
from pathlib import Path

from holdout import external, verified

TOOLS = [["target/release/pray"], ["ruby", "rubygems/pray-cli/bin/pray"], ["node", "npmjs/pray-cli/bin/pray.js"]]


def compare(samples):
    with tempfile.TemporaryDirectory() as name:
        root = Path(name)
        (root / "docs").mkdir()
        paths = []
        for lang, items in samples.items():
            path = f"docs/{lang}.md"
            paths.append(path)
            (root / path).write_text("\n".join(items))
        (root / "sample.prayspec").write_text('''Package::Specification.new do |spec|
  spec.name = "sample/check"
  spec.version = "1.0.0"
  spec.files = %s
  spec.exports = {"notes" => {type: "folder", path: "docs"}}
end
''' % json.dumps(paths))
        args = ["--path", name, "analyze", "--prayspec", "sample.prayspec", "--frequency"]
        results = [json.loads(subprocess.check_output(tool + args)) for tool in TOOLS]
        return dict(rows=list(map(len, results)), equal=results[0] == results[1] == results[2])


if __name__ == "__main__":
    data = external(verified(Path(sys.argv[1])))
    texts = {lang: [r[0] for r in rows] for lang, rows in data["ud"].items()}
    for lang, rows in data["git"].items():
        texts[lang].extend(r[0] for r in rows)
    print(json.dumps(compare(texts)))
