import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

from esselunga_benchmark import check_meal, compare, imports, validate_snapshot
from retail_sources import esselunga_label, esselunga_photo


class EsselungaTest(unittest.TestCase):
    def test_assortment_preserves_repeated_sections_and_stops_trace_notice(self):
        item = dict(ingredients="", source="https://example.org/123")
        esselunga_label(item, "Informazioni — Vegano. Ingredienti biologici.\n"
                        "Ingredienti Sorbetto — Acqua, limone, può contenere latte\n"
                        "Ingredienti Sorbetto — Ananas, miele\n"
                        "Stile di vita — Vegetariano")
        self.assertNotIn("vegan_statement", item)
        self.assertEqual(item["ingredients"], "Acqua, limone, può contenere latte; Ananas, miele")
        self.assertEqual(item["source"], item["ingredients_source"])
        esselunga_label(item, "Stile di vita — Biologico, Idoneo ai vegani")
        self.assertEqual(item["vegan_statement"], "Adatto ai vegani")
        self.assertIn("miele", item["ingredients"])

    def test_retail_source_and_nonfood_claims(self):
        base = "https://images.services.esselunga.it/html/img_prodotti/esselunga/big/123.jpg"
        self.assertEqual(esselunga_photo("123", base + "?ref=x"), base)
        self.assertIsNone(esselunga_photo("124", base))
        self.assertIsNone(esselunga_photo("123", base.replace(".it/", ".it.example/")))
        for text, category in [("Provenienza — Calice vino rossoTemperatura di servizio", "Bevande / Vini"),
                               ("Informazioni — XYZ è un integratore alimentare", "Integratore alimentare")]:
            item = {"ingredients": ""}
            esselunga_label(item, "Stile di vita — Idoneo ai vegani\n" + text)
            self.assertEqual(item["category"], category)

    def test_review_must_cover_the_same_products_exactly_once(self):
        row = dict(row=1, code="012", fingerprint="xyz", verdict="U", table="M",
                   use="X", role="-", storage="?", reason="Composizione assente")
        source = dict(product_id="012", row=1, fingerprint="xyz")
        self.assertEqual(validate_snapshot([source], [row]), {"012": row})
        for invalid in ([], [row, row], [dict(row, fingerprint="abc")], [dict(row, row=2)]):
            with self.assertRaises(ValueError):
                validate_snapshot([source], invalid)

    def test_matching_uses_retail_id_even_when_a_scale_code_is_split(self):
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder)
            single, combined = path / "single", path / "combined"
            single.mkdir()
            combined.mkdir()
            original = dict(row=1, product_id="a", fingerprint="xyz", name="Kiwi")
            article = {"dataset": "esselunga", "external_id": "a", "nutrition_issue": "missing_table"}
            entry = dict(articles=[article], status="retail", usage="automatic", role="fruit",
                         storage="fridge", catalog_id="old")
            for directory, ref in [(single, "old"), (combined, "local")]:
                (directory / "audit.jsonl").write_text(json.dumps(dict(entry, catalog_id=ref)))
            before = dict(status="unknown", use="excluded", storage="unknown", table="M")
            j = dict(row=1, code="a", fingerprint="xyz", verdict="V", table="M", use="A", role="frutta",
                     storage="R", reason="Ortofrutta", detail=True, before=before)
            (path / "sol").write_text(json.dumps(j))
            trial = dict(id="local", strict_store="Esselunga", eligible=True,
                         dish=dict(steps=["Lava il kiwi."], items={"local": 90}, name="Frutta", amount=90))
            (path / "meals").write_text(json.dumps(trial))
            with patch("esselunga_benchmark.freeze", return_value=[original]):
                counts = compare(path / "db", path / "sol", single, path / "out.csv",
                                 meals=path / "meals", integrated=combined)
            self.assertEqual(counts["automatici"]["pasto"], 1)
            self.assertEqual(counts["passaggi"]["excluded > automatic"], 1)
            (combined / "audit.jsonl").write_text(json.dumps(dict(entry, role="recipe_only")))
            self.assertEqual(imports(combined)["a"]["use"], "manual")


    def test_store_proof_requires_real_amount_and_instructions(self):
        trial = dict(id="r", strict_store="Esselunga", eligible=True)
        dish = dict(steps=["Servi."], name="Frutta", items={"r": 150}, amount=150)
        check_meal(dict(trial, dish=dish))
        for invalid in (dict(dish, items={}), dict(dish, steps=[]), dict(dish, amount=0)):
            with self.assertRaises(ValueError):
                check_meal(dict(trial, dish=invalid))
        with self.assertRaises(ValueError):
            check_meal(dict(trial, dish=dish, strict_store="Lidl"))
