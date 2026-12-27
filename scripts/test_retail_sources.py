import csv
import json
from pathlib import Path
import sqlite3
import tempfile
import unittest

from off_retail import tigros, tigros_text_rows
from report_retail import paired, report
from retail_sources import csv_panel, package, rows, storage, table_fields, title_weight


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

    def test_csv_panel_retains_animal_words_and_drops_only_export_noise(self):
        self.assertIn("latte", csv_panel("Farina, <b>latte</b>, sale.</p>"))
        self.assertEqual(csv_panel("Riso; PuÃ² contenere uova"), "Riso; Può contenere uova")
        self.assertEqual(csv_panel("alimenti;prodotti alimentari;salsa;olive"), "")
        self.assertEqual(csv_panel("#N/A"), "")
        self.assertEqual(csv_panel("Acqua, zucchero <1%"), "Acqua, zucchero <1%")

    def test_refrigeration_after_opening_can_follow_the_instruction(self):
        self.assertEqual(storage("Da conservare in frigorifero dopo l'apertura."), "unknown")
        self.assertEqual(storage("Conservare in frigo una volta aperta."), "unknown")
        self.assertEqual(storage("Conservare nel frigorifero solo dopo l’apertura."), "unknown")
        self.assertEqual(storage("Conservare a temperatura ambiente. Conservare in frigo dopo l'apertura."), "pantry")
        self.assertEqual(storage("Conservare in frigorifero, prima e dopo l'apertura."), "fridge")
        self.assertEqual(storage("Conservare in frigorifero. Dopo l'apertura consumare subito."), "fridge")
        self.assertEqual(storage("Conservare in frigo. Conservare in frigo dopo l'apertura."), "fridge")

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
                        name="Pane", store="Coop", barcode="4006381333931")
            row = dict(observation=item, identity="known", status="known", catalog_ids=["a"],
                       reasons=["animal"], existing_stores=[])
            local = dict(item, barcode="0", external_id="store-item", store="Tigros")
            known_local = dict(row, observation=local, barcode=None, catalog_ids=["ref"])
            src.write_text((json.dumps(item) + "\n") * 2 + json.dumps(local) + "\n")
            preview.write_text((json.dumps(row) + "\n") * 2 + json.dumps(known_local) + "\n"
                               + json.dumps({"rows": 3}))
            report(src, preview, dest)
            with (dest / "associazioni.csv").open(encoding="utf-8-sig") as f:
                match, = csv.DictReader(f, delimiter=";")
                self.assertEqual(match["verifica_animale"], "verificare")
            with (dest / "esiti.csv").open(encoding="utf-8-sig") as f:
                self.assertEqual(list(csv.DictReader(f, delimiter=";"))[-1]["ean"], "")
            self.assertEqual(len((dest / "candidati.csv").read_text().splitlines()), 1)

    def test_split_sku_keeps_the_following_report_rows_aligned(self):
        item = dict(dataset="test", external_id="123", name="Due varianti", store="Coop", unit_inferred=True,
                    source="https://example.org/prodotto", barcode=None)
        other = dict(item, name="Altro", external_id="456")
        original = [json.dumps(item), json.dumps(other)]
        rows = [dict(input_index=0, observation=dict(item, name="A"),
                     assortment=dict(original=item["name"], values={})),
                dict(input_index=0, observation=dict(item, name="B", barcode="12345670"),
                     assortment=dict(original=item["name"], values={"kcal": 123})),
                dict(input_index=1, observation=other)]

        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory, "preview.jsonl")
            path.write_text("".join(json.dumps(x) + "\n" for x in rows + [{"rows": 3}]))
            items = [x for x, _ in paired(original, path)]
            self.assertEqual([x["name"] for x in items], ["A", "B", "Altro"])
            self.assertIsNone(items[0]["barcode"])
            self.assertFalse(items[1]["unit_inferred"])
            self.assertEqual((items[1]["barcode"], items[1]["kcal"]), ("12345670", 123))
            with self.assertRaises(ValueError):
                list(paired([json.dumps(dict(item, name="Diverso")), original[1]], path))
            with self.assertRaises(ValueError):
                list(paired(original[:1], path))

    def test_tigros_reads_local_label_as_one_panel_and_preserves_limits(self):
        label = dict(
            ingredienti_tigros="<ul><li>Acqua</li><li>Lenticchie</li></ul>",
            caratteristiche_tigros="Zuppa di lenticchie",
            conservazione_tigros="Conservare da 0 a +4°C. Dopo l’apertura consumare subito.",
            allergens="Può contenere: LATTE.",
            informazioni_nutrizionali_tigros=(
                "Valori nutrizionali medi per 100 g di prodotto. Energia 201 kJ/48 kcal; "
                "grassi 1,0 g, di cui acidi grassi saturi 0,1 g; carboidrati6,0 g, "
                "di cui zuccheri <0,5 g; fibre 2 g; proteine 3,5 g; sale 0,5 g."
            ),
        )
        card = dict(productId=12, itemUrl="/product/zuppa", name="Zuppa",
                    metaData=dict(product_description=dict(description_3_tigros="320 g",
                                                           ingredienti_tigros="Acqua, piselli"),
                                  product_description_forced=label))
        with tempfile.TemporaryDirectory() as d:
            p = Path(d) / "fixture.sqlite"
            with sqlite3.connect(p) as db:
                db.execute("CREATE TABLE schede(url, prodotto_json, letto_utc, errore)")
                db.execute("INSERT INTO schede VALUES (?,?,?,NULL)",
                           ("https://www.tigros.it" + card["itemUrl"], json.dumps(card), "2026"))
            item, = rows(p, "tigros")
        self.assertEqual(item["ingredients"], "Acqua; Lenticchie")
        self.assertEqual(item["sales_name"], label["caratteristiche_tigros"])
        self.assertEqual(item["allergens"], label["allergens"])
        self.assertEqual(item["storage"], "fridge")
        self.assertEqual(item["pack"], 320)
        self.assertEqual(item["nutrition_basis"], "100g")
        self.assertEqual((item["kcal"], item["fat"], item["protein"], item["carbs"]), (48, 1, 3.5, 6))
        self.assertEqual((item["fiber"], item["saturated"], item["salt"]), (2, 0.1, 0.5))
        self.assertIsNone(item["sugars"])

    def test_tigros_standard_panel_wins_and_never_takes_another_recipes_table(self):
        primary = dict(ingredients="Farina, uova", allergens="Contiene uova",
                       ingredienti_tigros="Semola, acqua")
        local = dict(ingredienti_tigros="Farina, acqua", conservazione_tigros="Temperatura ambiente",
                     informazioni_nutrizionali_tigros="Valori nutrizionali medi per 100 g: energia 190 kcal.")
        meta = dict(product_description=primary, product_description_forced=local)
        tables, panel, allergens, instructions = tigros(dict(metaData=meta))
        self.assertEqual((tables, panel, allergens, instructions), ([[]], "Farina, uova", "Contiene uova", ""))
        self.assertEqual(tigros(dict(metaData=dict(product_description={
            "ingredienti_tigros": "Semola, acqua", "allergeni_tigros": "Glutine"
        })))[1:3], ("Semola, acqua", "Glutine"))

    def test_tigros_inline_table_requires_unambiguous_basis(self):
        line = "Valori nutrizionali medi per 100 ml: energia 20 kcal, grassi 0 g, carboidrati 5 g, proteine 0 g."
        self.assertEqual(table_fields(tigros_text_rows(line), "1 l")["unit"], "ml")
        self.assertEqual(tigros_text_rows(line.replace("100 ml", "porzione")), [])
        self.assertEqual(tigros_text_rows(line.replace("100 ml", "100 g di prodotto sgocciolato")), [])
        self.assertEqual(tigros_text_rows(line + " " + line), [])
        self.assertEqual(tigros_text_rows(line + "; grassi 3 g"), [])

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
