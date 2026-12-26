"""The research probe must preserve bodies and never trust stale coordinates."""
import unittest

from marker_study import digest
from reader_profiles import PROFILES, project_copy, read_index


def fixture():
    raw = bytearray(b"<!-- pray:0 ignore-comments -->\r\nlocal\r\n")
    clean = bytearray(b"local\r\n")
    fragments = []
    for tag, body in [("11111111", "Ääni\r\n".encode()), ("22222222", b"")]:
        marker = f"<!-- pray:{tag} -->".encode()
        a = len(raw)
        raw.extend(marker + b"\r\n")
        b = len(raw)
        raw.extend(body)
        raw.extend(marker)
        start = len(clean)
        clean.extend(body)
        fragments.append(dict(id=tag, span=[a, len(raw)], body=[b, b+len(body)],
                              reader_body=[start, len(clean)], moved=False, edited=False))
        if tag == "11111111":
            raw.extend(b"\r\ngap\r\n")
            clean.extend(b"gap\r\n")
            fragments[0]["span"][1] += 2
    return bytes(raw), dict(hash=digest(raw), directive=[0, 33], fragments=fragments,
                            reader_bytes=len(clean)), bytes(clean)


class ReaderProfilesTest(unittest.TestCase):
    def test_preserve_local_text_and_body_bytes(self):
        raw, doc, clean = fixture()
        for name in PROFILES:
            keep = ["11111111"] if name == "select" else []
            copy, bounds = project_copy(raw, doc, name, keep)
            self.assertIn(b"local\r\n", copy, name)
            self.assertIn(b"gap\r\n", copy, name)
            self.assertEqual([copy[a:b] for a, b in bounds], ["Ääni\r\n".encode(), b""], name)
            if name == "select":
                self.assertEqual(copy.count(b"pray:11111111"), 2)
                self.assertNotIn(b"22222222", copy)
        self.assertEqual(project_copy(raw, doc, "installed")[0], raw)
        self.assertEqual(project_copy(raw, doc, "reader")[0], clean)

    def test_inline_index_rejects_edits_moves_and_truncation(self):
        raw, doc, clean = fixture()
        for name in ("index", "delta", "footer"):
            copy, _ = project_copy(raw, doc, name)
            expected = [(s["id"], clean[a:b]) for s in doc["fragments"]
                        for a, b in [s["reader_body"]]]
            self.assertEqual(read_index(copy, name, digest(copy)), expected)
            for stale in (copy[:-1], copy.replace(b"gap", b"map"), b"new\n"+copy,
                          copy.replace(b"11111111", b"22222222")):
                with self.assertRaises(ValueError):
                    read_index(stale, name, digest(copy))
            duplicate = copy.replace(b"11111111", b"22222222")
            with self.assertRaises(ValueError):
                read_index(duplicate, name, digest(duplicate))

    def test_refuse_unknown_selection_and_drift(self):
        raw, doc, _ = fixture()
        for profile, keep in [("reader", ["11111111"]), ("select", ["absent"]), ("select", [])]:
            with self.assertRaises(ValueError):
                project_copy(raw, doc, profile, keep)
        for key in ("moved", "edited"):
            bad = dict(doc, fragments=[dict(doc["fragments"][0], **{key: True}), doc["fragments"][1]])
            with self.assertRaises(ValueError):
                project_copy(raw, bad, "index")
        doc["fragments"][0]["reader_body"][0] += 1
        with self.assertRaises(ValueError):
            project_copy(raw, doc, "index")

    def test_budget_counts_end_of_body_separately_from_complete_metadata(self):
        from profile_study import measure
        raw, doc, clean = fixture()
        row = measure(raw, doc, "footer", [], len(clean), {}, None)
        self.assertEqual(row["byte_fit"]["complete"], 2)
        self.assertFalse(row["byte_fit"]["fits"])
        self.assertNotIn("local", str(row))

    def test_only_selected_pairs_survive(self):
        raw, doc, _ = fixture()
        copy, _ = project_copy(raw, doc, "select", ["22222222"])
        self.assertEqual(copy.count(b"<!-- pray:22222222 -->"), 2)
        self.assertNotIn(b"11111111", copy)
        with self.assertRaises(ValueError):
            project_copy(raw + b"moved", doc, "notice")

    def test_count_hints_and_pairs_are_independent(self):
        raw, doc, clean = fixture()
        hinted, _ = project_copy(raw, doc, "count")
        self.assertEqual(hinted, b"<!-- Prayfile.lock:2 -->\n" + clean)
        paired, _ = project_copy(raw, doc, "pairs")
        self.assertEqual(paired, raw[33:])

    def test_do_not_silently_discard_ambiguous_snapshot(self):
        from marker_study import snapshot
        import json
        from argparse import Namespace
        from unittest.mock import Mock
        raw, doc, _ = fixture()
        layout = Mock()
        layout.read_bytes.return_value = json.dumps(dict(schema="pray.layout/1", documents=[doc, doc]))
        source = Mock()
        source.read_bytes.return_value = raw
        parser = Mock()
        parser.error.side_effect = ValueError()
        with self.assertRaises(ValueError):
            snapshot(parser, Namespace(file=source, layout=layout, samples=1))

    def test_short_banner_requires_exact_generated_preamble_and_keeps_local_text(self):
        raw, doc, clean = fixture()
        banner = (b"\r\n# Agent context\r\n\r\n"
                  b"Do not edit managed blocks in `AGENTS.md` or provisioned files under `.agents/`.\r\n"
                  b"To change shared guidance, update `Prayfile` and run `pray install`.\r\n\r\n")
        raw = raw[:33] + banner + raw[33:]
        doc.update(hash=digest(raw), path="AGENTS.md", reader_bytes=len(clean) + len(banner))
        for s in doc["fragments"]:
            for key in ("span", "body", "reader_body"):
                s[key] = [n + len(banner) for n in s[key]]
        out, bounds = project_copy(raw, doc, "source", short_banner=True)
        self.assertEqual(out, b"<!-- Prayfile.lock -->\n" + clean)
        self.assertEqual(out[slice(*bounds[0])], "Ääni\r\n".encode())
        guided, _ = project_copy(raw, doc, "guide", short_banner=True)
        self.assertIn(b"pray install", guided)
        self.assertIn(b"Prayfile.lock", guided)
        self.assertTrue(guided.endswith(clean))
        custom = raw.replace(b"Agent", b"Local")
        with self.assertRaises(ValueError):
            project_copy(custom, dict(doc, hash=digest(custom)), "source", short_banner=True)

    def test_anonymous_separators_surround_body_without_claiming_ids(self):
        raw, doc, _ = fixture()
        out, _ = project_copy(raw, doc, "separator")
        self.assertIn("<!-- -->\nÄäni\r\n<!-- -->\n".encode(), out)
        self.assertNotIn(b"11111111", out)
