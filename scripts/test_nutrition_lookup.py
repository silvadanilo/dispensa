import json
import tempfile
import unittest
from pathlib import Path

import nutrition_lookup as n


class LookupTest(unittest.TestCase):
    code = "4006381333931"
    panel = """<h1>Prodotto test</h1>Code EAN : 4006381333931
    Taille d'une portion 9 g Calories 36 Matières grasses 0,7 g Glucides 6.1 g
    Sucres 0.2 g Protéines 1.1 g SUCRE 68.0g"""

    def test_label_transcriptions_are_not_shared_across_variants(self):
        self.assertIsNone(n.verified("8012666009886"))
        self.assertEqual(n.verified("8012666009893")["dati"]["kcal"], 409)
        dry = n.verified("8001300401407")
        self.assertEqual(dry["base"], "100 g")
        self.assertEqual(dry["dati"]["proteine"], 12)
        self.assertIn("/800/130/040/1407/", dry["fonte"])

    def test_review_uses_only_local_records_for_distinct_nutrition_gaps(self):
        rows = [dict(code="8012666009893", reasons=["nutrition", "panel"]),
                dict(code="8012666009893", reasons=["nutrition"]),
                dict(code="wrong", reasons=["nutrition"]),
                dict(code="8001300401407", reasons=["panel"])]
        results = list(n.lookup_queue(map(json.dumps, rows)))
        self.assertEqual(len(results), 2)
        self.assertEqual(results[0]["fonti"][0]["dati"]["kcal"], 409)
        self.assertIn("errore", results[1])

    def test_exact_code(self):
        for code in ("4006381333930", "00000000", "un codice"):
            with self.assertRaises(n.argparse.ArgumentTypeError):
                n.lookup(code, fetch=lambda _: self.fail("unexpected request"))
        with self.assertRaises(ValueError):
            n.foodfactor("12345670", self.panel)

    def test_estimates_and_conflicts(self):
        result = n.foodfactor(self.code, self.panel)
        self.assertEqual(result["dati"]["kcal"], 36)
        self.assertEqual(result["stima_100g"]["kcal"], 400)
        self.assertTrue(any("Zuccheri" in s for s in result["avvisi"]))
        with self.assertRaises(ValueError):
            n.foodfactor(self.code, self.panel.replace("9 g", "-"))
        missing = n.foodfactor(self.code, self.panel.replace("1.1 g", "N/A"))
        self.assertIsNone(missing["stima_100g"]["proteine"])

    def test_off_and_secondary_remain_separate(self):
        product = {"code": self.code, "product_name": "Bibita test",
                   "nutriments": {"energy-kcal_prepared_100g": 47, "fat_100g": 0}}
        pages = {n.OFF.format(self.code): json.dumps({"status": 1, "product": product}),
                 n.factor_url(self.code, "Bibita test"): self.panel.replace("9 g", "9 ml")}
        primary, secondary = n.lookup(self.code, fetch=pages.__getitem__)["fonti"]
        self.assertEqual(primary["dati"]["grassi"], 0)
        self.assertIsNone(primary["dati"]["kcal"])
        self.assertIn("stima_100ml", secondary)
        self.assertNotIn("stima_100g", secondary)

    def test_csv_limits_and_failure_are_visible(self):
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "shop.csv"
            path.write_text('ean,nome,base,proteine,limiti,qualita,url\n'
                            '4006381333931,Test,100g,0.5,"{""proteine"":""<0.5""}",ok,https://example.org\n')
            def unavailable(_):
                raise OSError("offline")
            records = n.lookup(self.code, catalogs=[path], fetch=unavailable)["fonti"]
        self.assertIsNone(records[0]["dati"]["proteine"])
        self.assertEqual(records[1]["errore"], "offline")


if __name__ == "__main__":
    unittest.main()
