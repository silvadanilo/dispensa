import csv
import json
from pathlib import Path
import sqlite3
import tempfile
import unittest

from report_retail import report
from retail_sources import package, rows, storage, table_fields, title_weight


class SourcesTest(unittest.TestCase):
    def test_missing_basis_does_not_convert_a_pack_or_replace_a_serving(self):
        data = [["Energia (kcal)", "320 kcal"], ["Proteine", "10 g"],
                ["Grassi", "0 g"], ["Carboidrati", "70 g"]]
        result = table_fields(data, "2 x 250 g")
        self.assertEqual(result["unit"], "g")
        self.assertTrue(result["unit_inferred"])
        self.assertEqual(result["pack"], 500)
        self.assertEqual(result["fat"], 0)
        self.assertIsNone(result["fiber"])
        self.assertIsNone(table_fields(data, "1 l")["pack"])
        self.assertEqual(table_fields([["", "per 100 ml"], *data], "1 l")["unit"], "ml")
        self.assertEqual(table_fields([["", "porzione 40 g"], *data], None)["nutrition_issue"],
                         "unknown_basis")
        empty = table_fields([], "250 g")
        self.assertEqual(empty["unit"], "g")
        self.assertIsNone(empty["kcal"])
        self.assertEqual(empty["nutrition_issue"], "missing_table")

    def test_storage_and_packages(self):
        self.assertEqual(package(title_weight("Succo 3 x 20 cl")), ("ml", 600))
        self.assertEqual(storage("Dopo l'apertura conservare in frigorifero"), "unknown")
        self.assertEqual(storage("Conservare in frigorifero"), "fridge")
        self.assertEqual(storage("Surgelato a -18°C"), "frozen")
        self.assertEqual(storage("Conservare in luogo fresco e asciutto"), "pantry")

    def test_csv_uses_separate_ids_and_no_personal_query_string(self):
        with tempfile.TemporaryDirectory() as d:
            for key, host in [("fresh", "www.amazon.it"), ("eurospin", "www.eurospin.com")]:
                r = dict(codice="12345678", ean="", nome="Tofu", marca="Test", peso="2 x 125 g",
                         tabella="[]", ingredienti="soia", allergeni="", descrizione="", categorie="[]",
                         prezzo="3,59 €", zona="principale", rilevato="2026-12-27", offerta="",
                         negozio=key, url="https://" + host + "/prodotto/12345678?tracking=test")
                p = Path(d) / "shop.csv"
                with p.open("w", newline="") as f:
                    writer = csv.DictWriter(f, fieldnames=r)
                    writer.writeheader()
                    writer.writerow(r)
                item, = rows(p, key)
                self.assertEqual(item["dataset"], key)
                self.assertIsNone(item["barcode"])
                self.assertNotIn("?", item["source"])
                self.assertEqual(item["offers"][0]["price"], "3.59")
                self.assertEqual(item["pack"], 250)

    def test_known_matches_do_not_create_products_or_duplicate_store_pairs(self):
        with tempfile.TemporaryDirectory() as d:
            src, preview, dest = [Path(d) / key for key in ("source", "review", "csv")]
            item = dict(external_id="test", dataset="fixture", source="https://example.test/item",
                        name="Pane", store="Coop")
            row = dict(observation=item, identity="known", status="known", catalog_ids=["a"],
                       reasons=["animal"], existing_stores=[])
            src.write_text((json.dumps(item) + "\n") * 2)
            preview.write_text((json.dumps(row) + "\n") * 2 + json.dumps({"rows": 2}))
            report(src, preview, dest)
            with (dest / "associazioni.csv").open(encoding="utf-8-sig") as f:
                match, = csv.DictReader(f, delimiter=";")
                self.assertEqual(match["verifica_animale"], "verificare")
            self.assertEqual(len((dest / "candidati.csv").read_text().splitlines()), 1)

    def test_tigros_only_keeps_public_photos_from_the_retailer(self):
        with tempfile.TemporaryDirectory() as d:
            p = Path(d) / "fixtures.sqlite"
            with sqlite3.connect(p) as db:
                db.execute("CREATE TABLE schede(url, prodotto_json, letto_utc, errore)")
                for i, host in enumerate(["www.tigros.it", "example.test"]):
                    card = dict(productId=i, barcode="0", itemUrl=f"/product/{i}", name="Riso",
                                mediaURL=f"https://{host}/photo2/rice.jpg?tracking=1")
                    db.execute("INSERT INTO schede VALUES (?,?,?,NULL)",
                               ("https://www.tigros.it" + card["itemUrl"], json.dumps(card), "2026"))
            local, external = rows(p, "tigros")
            self.assertEqual(local["label_photo"], "https://www.tigros.it/photo2/rice.jpg")
            self.assertNotIn("label_photo", external)

    def test_sqlite_is_read_only_and_ignores_redirects(self):
        with tempfile.TemporaryDirectory() as d:
            p = Path(d) / "fixture #.sqlite"
            with self.assertRaises(sqlite3.OperationalError):
                list(rows(p, "carrefour"))
            self.assertFalse(p.exists())
            with sqlite3.connect(p) as db:
                db.execute("CREATE TABLE schede(url,scheda,acquisita_utc,codice,stato)")
                card = dict(nome="Pane", ean=None, sezioni=[], tabelle=[], denominazione="Pane di grano",
                            dichiarazioni=["Adatto ai vegani"])
                for status in ["ok", "redirect"]:
                    db.execute("INSERT INTO schede VALUES (?,?,?,?,?)",
                               ("https://www.carrefour.it/p/pane/123.html", json.dumps(card), "2026", "123", status))
            before = p.read_bytes()
            item, = rows(p, "carrefour")
            self.assertIsNone(item["barcode"])
            self.assertEqual(item["sales_name"], "Pane di grano")
            self.assertEqual(item["vegan_statement"], "Adatto ai vegani")
            self.assertEqual(p.read_bytes(), before)
