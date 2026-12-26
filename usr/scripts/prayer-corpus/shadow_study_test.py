"""Research fixtures use the built Rust CLI in disposable, offline projects."""
import json
from pathlib import Path
import re
import subprocess
import tempfile
import unittest

from marker_study import digest
from shadow_study import compare, index, recover, sizes, view

CLI = Path("target/debug/pray").resolve()


def remove_pairs(raw):
    return b"".join(line for line in raw.splitlines(True) if not line.startswith(b"<!-- pray:"))


@unittest.skipUnless(CLI.is_file(), "build pray-cli first")
class ShadowStudyTest(unittest.TestCase):
    def pray(self, *args, status=0):
        proc = subprocess.run([CLI, "--path", self.root, *args], capture_output=True,
                              env={"HOME": str(self.root), "PRAY_NO_VERSION_CHECK": "1",
                                   "PRAY_OFFLINE": "1"}, timeout=10)
        self.assertEqual(proc.returncode, status, args)
        return proc.stdout

    def layout(self):
        return json.loads(self.pray("analyze", "--layout"))["documents"][0]

    def compose(self, first, second):
        self.recipe.write_text('prayfile "1"\ncompose "AGENTS.md", header: false do\n'
                               f'  pray "./{first}.md"\n  pray "./{second}.md"\nend\n')

    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.target = self.root / "AGENTS.md"
        self.lock = self.root / "Prayfile.lock"
        self.recipe = self.root / "Prayfile"
        self.compose("a", "b")
        for path in ("a.md", "b.md"):
            (self.root / path).write_text("Check.\n")
        self.pray("install", "--offline")
        self.target.write_bytes(b"First.\n" + self.target.read_bytes() + b"Tail.\n")
        self.pray("install", "--offline")
        self.pray("verify", "--strict")
        self.accepted = self.target.read_bytes()
        self.doc = self.layout()
        self.scope = ("checkout-a", digest(self.lock.read_bytes()))
        self.base = view(self.accepted, self.doc)
        self.saved = index(self.base, self.scope)

    def test_punctuation_passes_verify_and_drift_but_changes_one_gap(self):
        changed = self.accepted.replace(b"First.", b"First?")
        self.target.write_bytes(changed)
        self.pray("verify", "--strict")
        self.pray("drift")
        current = self.layout()
        self.assertEqual(current["fragments"], self.doc["fragments"])
        self.assertEqual(re.findall(rb"\w+", changed), re.findall(rb"\w+", self.accepted))
        work = view(changed, current)
        result = compare(self.saved, self.scope, work, self.base)
        self.assertEqual(result, {"gaps": [0], "spans": ["unchanged", "unchanged"]})
        self.assertNotIn("First", str(result))
        self.assertEqual(self.scope[1], digest(self.lock.read_bytes()))
        self.assertEqual(self.target.read_bytes(), changed)

    def test_lossless_tokens_and_storage_tradeoff_with_large_local_text(self):
        measured = sizes(self.accepted, self.doc)
        self.assertEqual(measured["outside_bytes"], len(b"First.\n\nTail.\n"))
        payload = measured["payload_bytes"]
        self.assertGreater(payload["lexical"], payload["snapshot"])
        self.assertLess(payload["gaps"], payload["binary_hashes"])
        large = self.accepted + ("Règle.\r\n" * 1000).encode()
        self.target.write_bytes(large)
        current = self.layout()
        payload = sizes(large, current)["payload_bytes"]
        self.assertGreater(payload["gaps"], payload["binary_hashes"])
        self.assertEqual(payload["snapshot"], len(large))
        result = compare(self.saved, self.scope, view(large, current), self.base)
        self.assertEqual(result["gaps"], [2])

    def test_source_update_and_output_edit_on_equal_bodies(self):
        self.target.write_bytes(self.accepted.replace(b"Check.", b"Local.", 1))
        work = view(self.target.read_bytes(), self.layout())
        self.pray("verify", "--strict", status=6)
        self.assertEqual(compare(self.saved, self.scope, work, self.base)["spans"], ["disk", "unchanged"])
        (self.root / "a.md").write_text("New.\n")
        (self.root / "b.md").write_text("Other.\n")
        self.pray("install", "--offline", status=5)
        self.target.write_bytes(self.accepted)
        self.pray("install", "--offline")
        new = view(self.target.read_bytes(), self.layout())
        self.assertEqual(compare(self.saved, self.scope, work, new)["spans"], ["diverged", "source"])
        self.assertEqual(compare(self.saved, self.scope, new, new)["spans"], ["same change"] * 2)

    def test_gap_recovery_requires_exact_donor_and_accepted_bytes(self):
        self.target.write_bytes(b"Moved\n" + self.accepted)
        current = view(self.target.read_bytes(), self.layout())
        self.pray("verify", "--strict", status=6)
        self.assertEqual(recover(self.base.gaps, current, self.doc["hash"]), self.accepted)
        self.target.write_bytes(self.accepted.replace(b"Check.", b"Changed.", 1))
        with self.assertRaises(ValueError):
            recover(self.base.gaps, view(self.target.read_bytes(), self.layout()), self.doc["hash"])
        with self.assertRaises(ValueError):
            recover(current.gaps, current, self.doc["hash"])

    def test_discarded_stale_and_reordered_history_cannot_claim_a_match(self):
        for record, scope in [(None, self.scope), (self.saved, ("checkout-b", self.scope[1])),
                              (self.saved, ("checkout-a", "other-lock"))]:
            self.assertIsNone(compare(record, scope, self.base, self.base))
        with self.assertRaises(ValueError):
            view(self.accepted + b"!", self.doc)
        other = dict(self.doc, path="OTHER.md")
        self.assertIsNone(compare(self.saved, self.scope, view(self.accepted, other), self.base))
        for key in ("id", "package", "export"):
            stale = json.loads(json.dumps(self.doc))
            stale["fragments"][1][key] = stale["fragments"][0]["id"]
            if key == "id":
                with self.assertRaises(ValueError):
                    view(self.accepted, stale)
            else:
                self.assertIsNone(compare(self.saved, self.scope, self.base, view(self.accepted, stale)))
        self.compose("b", "a")
        self.pray("install", "--offline")
        self.assertIsNone(compare(self.saved, self.scope, self.base, view(self.target.read_bytes(), self.layout())))

    def test_missing_boundaries_do_not_allow_lexical_reattribution(self):
        stripped = remove_pairs(self.accepted)
        self.target.write_bytes(stripped)
        self.pray("verify", "--strict", status=6)
        self.pray("analyze", "--layout", status=6)
        self.assertEqual(stripped.count(b"Check."), 2)
        self.assertEqual(self.target.read_bytes(), stripped)

    def test_same_markerless_edit_has_two_different_owners(self):
        first = self.doc["fragments"][0]
        copies, reports = [], []
        for offset in (first["span"][0], first["body"][0]):
            raw = self.accepted[:offset] + b"Check.\n" + self.accepted[offset:]
            self.target.write_bytes(raw)
            doc = self.layout()
            copies.append(remove_pairs(raw))
            reports.append(compare(self.saved, self.scope, view(raw, doc), self.base))
        self.assertEqual(copies[0], copies[1])
        self.assertEqual(reports[0], {"gaps": [0], "spans": ["unchanged", "unchanged"]})
        self.assertEqual(reports[1], {"gaps": [], "spans": ["disk", "unchanged"]})
