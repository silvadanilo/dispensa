import tempfile
import unittest
from pathlib import Path

import nutrition_lookup as n
import nutrition_photos as p


def lines(*texts):
    return [dict(text=text, x=.1, y=i * .05, height=.025, width=.7, confidence=.99)
            for i, text in enumerate(texts)]


class PhotosTest(unittest.TestCase):
    code = "4006381333931"
    table = ("Valori medi per 100 g", "Energia 1481 kJ / 349 kcal",
             "Grassi 2,0 g", "di cui saturi 0,7 g",
             "Carboidrati 67 g", "di cui zuccheri 3,6 g", "Proteine 12 g")

    def test_exact_units_and_values(self):
        result = p.extract(lines(*self.table))
        self.assertEqual(result["stato"], "proposta")
        self.assertEqual(result["dati"], dict(kcal=349, proteine=12, carboidrati=67, grassi=2))
        self.assertEqual(result["base"], "100 g")
        self.assertEqual(result["dettagli"], dict(saturi=0.7, zuccheri=3.6))

    def test_limits_and_multiple_columns_stay_unresolved(self):
        for changes in (("Proteine < 0,5 g",), ("Proteine 12 g 6 g",)):
            result = p.extract(lines(*self.table[:-1], *changes))
            self.assertIsNone(result["dati"]["proteine"])
            self.assertEqual(result["stato"], "da_rivedere")
        limited = p.extract(lines(*self.table[:-1], "Proteine < 0,5 g"))
        self.assertEqual(limited["limiti"], {"proteine": "< 0,5"})
        self.assertEqual(p.extract(lines("Peso netto 100 g", *self.table[1:]))["stato"], "da_rivedere")
        self.assertIsNone(p.extract(lines("Valori per 100 ml", *self.table))["base"])

    def test_geometric_columns_isolate_100g_and_ignore_ri_footnote(self):
        boxes = [
            dict(text="VALORI NUTRIZIONALI", x=.08, y=.08, width=.30, height=.04, confidence=.99),
            dict(text="PER 100g", x=.45, y=.12, width=.15, height=.04, confidence=.99),
            dict(text="PER PIADINA (75g)", x=.70, y=.12, width=.22, height=.04, confidence=.99),
            dict(text="Energia", x=.08, y=.20, width=.15, height=.04, confidence=.99),
            dict(text="1361", x=.43, y=.20, width=.08, height=.04, confidence=.99),
            dict(text="1021", x=.71, y=.20, width=.08, height=.04, confidence=.99),
            dict(text="323 kcal", x=.43, y=.25, width=.12, height=.04, confidence=.99),
            dict(text="242 kcal", x=.71, y=.25, width=.12, height=.04, confidence=.99),
            dict(text="Grassi", x=.08, y=.32, width=.12, height=.04, confidence=.99),
            dict(text="8,6 g", x=.43, y=.32, width=.10, height=.04, confidence=.99),
            dict(text="6,5 g", x=.71, y=.32, width=.10, height=.04, confidence=.99),
            dict(text="Carboidrati", x=.08, y=.40, width=.20, height=.04, confidence=.99),
            dict(text="51", x=.43, y=.40, width=.05, height=.04, confidence=.99),
            dict(text="38", x=.71, y=.40, width=.05, height=.04, confidence=.99),
            dict(text="Proteine", x=.08, y=.48, width=.16, height=.04, confidence=.99),
            dict(text="9,5 g", x=.43, y=.48, width=.10, height=.04, confidence=.99),
            dict(text="7,1 g", x=.71, y=.48, width=.10, height=.04, confidence=.99),
            dict(text="Sale", x=.08, y=.56, width=.10, height=.04, confidence=.99),
            dict(text="1,7 g", x=.43, y=.56, width=.10, height=.04, confidence=.99),
            dict(text="1,3 g", x=.71, y=.56, width=.10, height=.04, confidence=.99),
            dict(text="*Assunzioni di riferimento adulto medio (8400 kJ / 2000 kcal)", x=.08, y=.65, width=.80, height=.03, confidence=.99),
        ]
        result = p.extract(boxes)
        self.assertEqual(result["stato"], "proposta")
        self.assertEqual(result["base"], "100 g")
        self.assertEqual(result["kj"], 1361)
        self.assertEqual(result["dati"], dict(kcal=323, proteine=9.5, carboidrati=51, grassi=8.6))
        self.assertEqual(result["dettagli"], dict(sale=1.7))

    def test_inline_prose_and_prepared_warning(self):
        prose = lines(
            "DICHIARAZIONE NUTRIZIONALE",
            "Valori medi per 100 g: energia 1049 kJ, 245 kcal;",
            "grassi 0,9 g di cui acidi grassi saturi 0,2 g;",
            "carboidrati 14 g, di cui zuccheri 2,1 g; proteine 6,9 g; sale 15,7 g.",
        )
        # 4*(14+6.9)+9*0.9 = 91.7 vs 245 kcal -> check() flags energy/macro mismatch (polyols/organic acids), while reading all 4 numbers
        res = p.extract(prose)
        self.assertEqual(res["dati"], dict(kcal=245, proteine=6.9, carboidrati=14, grassi=0.9))
        self.assertEqual(res["dettagli"], dict(saturi=0.2, zuccheri=2.1, sale=15.7))
        broth = lines(
            "Valori medi per 100ml di brodo pronto",
            "Energia 15 kJ / 4 kcal",
            "Grassi 0,1 g",
            "Carboidrati 0,6 g",
            "Proteine 0,1 g",
        )
        self.assertEqual(p.extract(broth)["stato"], "da_rivedere")
        self.assertTrue(any("preparato" in w for w in p.extract(broth)["avvisi"]))

    def test_photo_metadata_and_revision_cache(self):
        images = [dict(key="nutrition_it", rev=7, imgid=3, sizes={"full": {"w": 800, "h": 600}}),
                  dict(key="front_it", rev=2, sizes={"full": {"w": 800, "h": 600}})]
        ref, = p.photo_refs(self.code, images, "it")
        self.assertTrue(ref["url"].endswith("/400/638/133/3931/nutrition_it.7.full.jpg"))
        calls = []
        def fetch(url):
            calls.append(url)
            return b"\xff\xd8\xfftest\xff\xd9"
        with tempfile.TemporaryDirectory() as folder:
            cache = Path(folder)
            path, hit, url = p.cached_image(self.code, ref, cache, fetch=fetch)
            self.assertFalse(hit)
            self.assertTrue(url.endswith("/400/638/133/3931/3.jpg"))
            self.assertEqual(p.cached_image(self.code, ref, cache, offline=True), (path, True, url))
            self.assertEqual(calls, [url])
            self.assertRaises(ValueError, p.cached_image, self.code, dict(ref, url="https://example.org"), cache)

    def test_lookup_index_skips_api(self):
        index = {"archivio": "test.parquet", "prodotti": [{"ean": self.code, "nome": "Test", "dati": {}, "foto": []}]}
        result = n.lookup(self.code, index=index, offline=True,
                          fetch=lambda _: self.fail("nessuna richiesta"))
        self.assertEqual(result["fonti"][0]["fonte"], "test.parquet")

    def test_geometry_rejoins_row(self):
        boxes = lines(*self.table)
        original = boxes.pop(2)
        boxes.extend([dict(original, text="Grassi", width=.15),
                      dict(original, text="2,0 g", x=.6, width=.2)])
        self.assertEqual(p.extract(boxes)["dati"]["grassi"], 2)


if __name__ == "__main__":
    unittest.main()
