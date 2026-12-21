import unittest
from pathlib import Path
from request_study import arms


class ContextTest(unittest.TestCase):
    def test_skill_combinations_keep_shared_rules_and_order(self):
        names = ["claims-audit", "change-review,claims-audit"]
        for _, cases in arms(names):
            self.assertEqual(list(cases), ["shared", "claims-audit", "change-review+claims-audit"])
            shared = cases["shared"][0]["content"]
            self.assertTrue(shared.startswith(Path("AGENTS.md").read_text()))
            self.assertIn("A rule absent from search results still applies", shared)
            for key, messages in cases.items():
                self.assertEqual(messages[1], cases["shared"][1])
                expected = [shared]
                if key != "shared":
                    for name in key.split("+"):
                        expected.append(Path(".agents/skills", name, "SKILL.md").read_text())
                self.assertEqual(messages[0]["content"], "\n\n".join(expected))

    def test_reject_invalid_arms(self):
        for names in [["../bad"], ["claims-audit,claims-audit"], ["claims-audit"] * 2, ["shared"]]:
            with self.assertRaises(ValueError):
                list(arms(names))


if __name__ == "__main__":
    unittest.main()
