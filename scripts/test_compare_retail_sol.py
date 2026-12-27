import contextlib
import csv
import io
import json
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

import compare_retail_sol as compare


class CompareRetailSolTest(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.csv = self.root / "source.csv"
        self.judgments = self.root / "judgments.txt"
        self.benchmark = self.root / "benchmark.jsonl"
        self.report = self.root / "report.jsonl"
        self.rows = [
            dict.fromkeys(compare.FIELDS, "") | {
                "negozio": "eurospin", "codice": "123", "nome": "Ceci",
                "ingredienti": "ceci", "descrizione": "Ceci secchi", "tabella": "[]",
            },
            dict.fromkeys(compare.FIELDS, "") | {
                "negozio": "eurospin", "codice": "456", "nome": "Pasta al latte",
                "ingredienti": "latte",
                "tabella": '[["Energia (kcal)", "100 kcal"], ["Grassi (g)", "< 0,1 g"], ["Proteine (g)", "0 g"], ["Carboidrati (g)", "20 g"]]',
            },
        ]
        self.count = patch.object(compare, "COUNT", 2)
        self.count.start()
        self.addCleanup(self.count.stop)
        self.write_csv()
        self.judgments.write_text("1 V M A D legumi ceci secchi\n2 N P X ? - contiene latte\n")
        compare.build_benchmark(self.csv, [self.judgments], self.benchmark)

    def write_csv(self, price="1"):
        with self.csv.open("w", newline="") as file:
            writer = csv.DictWriter(file, fieldnames=[*compare.FIELDS, "prezzo"])
            writer.writeheader()
            writer.writerows(row | {"prezzo": price} for row in self.rows)

    def import_output(self, name, automatic):
        directory = self.root / name
        directory.mkdir()
        key = compare.article_id("123")
        card = {"id": key, "name": "Ceci", "article_codes": ["123"],
                "roles": [["legume", "legumi"]] if automatic else [],
                "storage": "pantry", "ingredients": "ceci", "unit": "g"}
        variant = card | {"id": "public-8017596126009", "barcode": "8017596126009",
                          "roles": [["legume", "legumi"]]}
        audit = [
            {"id": key, "status": "retail", "name": "Ceci"},
            {"id": compare.article_id("456"), "status": "animal", "name": "Pasta al latte"},
            {"id": variant["barcode"], "status": "retail", "name": "Ceci"},
        ]
        compare.write_jsonl(directory / "audit.jsonl", audit)
        for filename, rows in [("retail", [card, variant]), ("pending", []), ("updates", [])]:
            (directory / (filename + ".json")).write_text(json.dumps(rows))
        return directory

    def test_comparison_keeps_barcode_variant_separate(self):
        before = self.import_output("before", False)
        after = self.import_output("after", True)
        self.write_csv(price="2")  # Price changes do not alter the nutrition fingerprint.
        with contextlib.redirect_stdout(io.StringIO()):
            rows = compare.compare(self.csv, self.benchmark, before, after, self.report)
        self.assertEqual(rows, compare.read_jsonl(self.report))
        self.assertEqual(rows[0]["before"]["primary"]["classification"], "manual")
        self.assertEqual(rows[0]["before"]["variants"][0]["classification"], "automatic")
        self.assertEqual(rows[0]["after"]["primary"]["classification"], "automatic")
        self.assertTrue(rows[0]["changed"])
        self.assertTrue(rows[0]["after_matches_use"])
        self.assertFalse(rows[1]["changed"])
        self.assertTrue(rows[1]["source"]["ingredients_present"])
        self.assertTrue(rows[1]["source"]["table_present"])
        self.assertEqual(rows[1]["source"]["table_availability"], "P")
        self.assertTrue(rows[1]["source"]["macros_readable"]["protein"])
        self.assertFalse(rows[1]["source"]["macros_readable"]["fat"])
        self.assertIsNone(rows[1]["after"]["primary"]["ingredients_present"])
        self.assertIsNone(rows[1]["after_matches_storage"])
        self.assertIsNone(rows[1]["after_matches_table"])
        self.assertTrue(rows[1]["after_matches_verdict"])
        self.assertTrue(rows[1]["source_matches_table_availability"])
        self.assertEqual(compare.outcome_counts(rows, "after_matches_table"),
                         {"matches": 0, "differs": 1, "unavailable": 1, "compared": 1})

    def test_meals_must_match_the_role_store_and_variant(self):
        before, after = self.import_output("before", False), self.import_output("after", True)
        meals = self.root / "meals.jsonl"
        report = self.root / "review.md"
        trials = [{"id": key, "eligible": True, "manual": False, "reused": False, "role": "legume",
                   "strict_store": "Eurospin", "dish": {"amount": 90, "items": {key: 90},
                                                        "unit": "g", "steps": ["Cuoci"], "name": "Zuppa"}}
                  for key in [compare.article_id("123"), "public-8017596126009"]]
        compare.write_jsonl(meals, trials)
        with contextlib.redirect_stdout(io.StringIO()):
            rows = compare.compare(self.csv, self.benchmark, before, after, self.report, meals, report)
        self.assertEqual(rows[0]["after"]["variants"][0]["trial"]["name"], "Zuppa")
        self.assertEqual(report.read_text().count("Zuppa (90 g)"), 2)
        for override in [{"strict_store": "Tigros"}, {"role": "bread"}, {"reused": True}]:
            compare.write_jsonl(meals, [trials[0], trials[1] | override])
            with self.assertRaisesRegex(ValueError, "incompatible Eurospin trial"):
                compare.attach_meals(rows, meals)

    def test_table_quality_is_distinct_from_availability(self):
        source = self.rows[1] | {"tabella": '[["Energia (kJ)", "100 kJ"]]'}
        details = compare.source_details(source)
        self.assertTrue(details["table_present"])
        self.assertFalse(details["macros_readable"]["kcal"])
        self.assertEqual(details["table_availability"], "P")
        self.assertEqual(compare.importer_table({"nutrition_issue": "ambiguous"}), "D")
        self.assertEqual(compare.importer_table({"nutrition_issue": "missing_table"}), "M")
        self.assertIsNone(compare.importer_table(None))
        self.assertEqual(compare.importer_verdict("destination"), "X")
        self.assertEqual(compare.importer_verdict("unknown"), "U")

    def test_fingerprint_detects_description_and_table_changes(self):
        original = compare.fingerprint(self.rows[0])
        for field in ("descrizione", "tabella"):
            modified = self.rows[0] | {field: "changed"}
            self.assertNotEqual(original, compare.fingerprint(modified))
        self.rows[0]["descrizione"] = "changed"
        self.write_csv()
        with self.assertRaisesRegex(ValueError, "fingerprint mismatch"):
            compare.compare(self.csv, self.benchmark, self.root, self.root, self.report)

    def test_rejects_duplicate_judgments(self):
        self.judgments.write_text("1 V M A D legumi ceci secchi\n" * 2)
        with self.assertRaisesRegex(ValueError, "Duplicate key"):
            compare.build_benchmark(self.csv, [self.judgments], self.benchmark)

    def test_rejects_incomplete_primary_coverage(self):
        directory = self.import_output("before", True)
        audit_path = directory / "audit.jsonl"
        rows = compare.read_jsonl(audit_path)
        compare.write_jsonl(audit_path, [rows[0], rows[2]])
        with self.assertRaisesRegex(ValueError, "Missing primary"):
            compare.read_import(directory, self.rows)


if __name__ == "__main__":
    unittest.main()
