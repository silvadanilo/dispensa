import json
import tempfile
import unittest
from pathlib import Path

import nutrition_photos as p
import nutrition_lookup as n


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

    def test_limits_and_multiple_columns_stay_unresolved(self):
        for changes in (("Proteine < 0,5 g",), ("Proteine 12 g 6 g",)):
            result = p.extract(lines(*self.table[:-1], *changes))
            self.assertIsNone(result["dati"]["proteine"])
            self.assertEqual(result["stato"], "da_rivedere")
        self.assertEqual(p.extract(lines("Peso netto 100 g", *self.table[1:]))["stato"], "da_rivedere")
        self.assertIsNone(p.extract(lines("Valori per 100 ml", *self.table))["base"])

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
