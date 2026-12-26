import hashlib
import unittest

from marker_study import project, restore


class MarkerStudyTest(unittest.TestCase):
    def setUp(self):
        marker = b"<!-- pray:ab12cd34 -->"
        intro = b"local\n"
        directive = b"<!-- pray:0 ignore-comments -->\r\n"
        body = "Ääni\r\n".encode()
        self.raw = intro + directive + marker + b"\r\n" + body + marker
        a = len(intro + directive)
        b = a + len(marker) + 2
        self.doc = {"hash": "sha256:" + hashlib.sha256(self.raw).hexdigest(),
                    "directive": [len(intro), a], "reader_bytes": len(intro + body),
                    "fragments": [{"id": "ab12cd34", "span": [a, len(self.raw)],
                                   "body": [b, b + len(body)], "edited": False, "moved": False}]}

    def test_round_trip_preserves_local_text_and_line_endings(self):
        reader, edits = project(self.raw, self.doc, "reader")
        self.assertEqual(reader, "local\nÄäni\r\n".encode())
        self.assertEqual(restore(reader, edits), self.raw)
        compact, edits = project(self.raw, self.doc, "tight")
        self.assertEqual(compact, self.raw.replace(b"<!-- pray:", b"<!--pray:").replace(
            b"34 -->", b"34-->").replace(b"<!--pray:0", b"<!-- pray:0"))
        self.assertEqual(restore(compact, edits), self.raw)

    def test_short_ids_and_token_budget(self):
        from marker_study import coverage
        compatible, edits = project(self.raw, self.doc, "decimal32")
        tag = str(int("ab12cd34", 16)).encode()
        self.assertEqual(compatible, self.raw.replace(b"ab12cd34", tag))
        self.assertEqual(restore(compatible, edits), self.raw)
        out, edits = project(self.raw, self.doc, "bare_ordinal")
        self.assertIn(b"<!--1-->", out)
        self.assertEqual(restore(out, edits), self.raw)
        bounds = [[0, 4], [6, 11], [14, 17]]
        self.assertEqual(coverage(bounds, 6), ["complete", "outside", "outside"])
        self.assertEqual(coverage(bounds, 7), ["complete", "partial", "outside"])

    def test_mismatched_snapshot_and_changed_body_are_refused(self):
        with self.assertRaises(ValueError):
            project(self.raw + b"!", self.doc, "reader")
        self.doc["fragments"][0]["edited"] = True
        with self.assertRaises(ValueError):
            project(self.raw, self.doc, "reader")
