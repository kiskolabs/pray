import json
import unittest
from pathlib import Path
from influence import measure


def plan():
    return json.loads(Path("testdata/shared/analysis/influence/plan.json").read_text())


class MeasurementTest(unittest.TestCase):
    def test_isolate_each_rule_and_keep_the_answer_key_out_of_the_prompt(self):
        calls = []

        def observe(ids, baseline):
            calls.append("".join(ids))
            return (0.25, [1 / len(ids)] * len(ids)) if baseline else (0.75, None)

        result = measure(plan(), list, observe)
        self.assertEqual(len(calls), 12)
        self.assertEqual(result["tasks"][0]["after"], [0.75] * 3)
        for i, rule in enumerate(plan()["rules"]):
            self.assertEqual(calls[i + 1], calls[0].replace(rule["text"], rule["replacement"]))
            self.assertAlmostEqual(result["tasks"][0]["attention"][i],
                                   len(rule["text"]+"\n") / len(calls[0]))
        self.assertNotIn("For a patch", json.dumps(result))
        other = plan()
        other["tasks"][0]["expected"] = "A"
        measure(other, list, observe)
        self.assertEqual(calls[:12], calls[12:])

    def test_refuse_ambiguous_interventions_and_token_boundaries(self):
        for replacement in ["For a patch, use code B.", "New.", "For a watch, use code A."]:
            data = plan()
            data["rules"][0]["replacement"] = replacement
            with self.assertRaises(ValueError):
                measure(data, list, None)
        with self.assertRaises(ValueError):
            measure(plan(), lambda text: list(text.replace("\nFor", "X")), None)

    def test_reject_invalid_or_duplicate_measurements_before_running(self):
        for key in ["rules", "tasks"]:
            data = plan()
            data[key].append(data[key][0])
            with self.assertRaises(ValueError):
                measure(data, list, None)
        with self.assertRaises(ValueError):
            measure(plan(), list, lambda *_: (0.5, [0.1]))


if __name__ == "__main__":
    unittest.main()
