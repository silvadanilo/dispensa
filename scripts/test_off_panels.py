import unittest
from off_panels import jobs, other_codes, panel
from test_nutrition_photos import lines


class PanelTest(unittest.TestCase):
    def test_keep_traces_and_do_not_mix_in_serving_suggestions(self):
        result = panel(lines("Ingredienti: riso, sale.", "Può contenere latte.",
                             "Preparazione: aggiungere latte."))
        self.assertEqual(result["testo"], "riso, sale. Può contenere latte.")
        self.assertTrue(result["fine_esplicita"])
        self.assertEqual(result["stato"], "da verificare")

    def test_different_barcode_requires_review_and_leading_zero_is_preserved(self):
        photo = lines("8 007684 067414", "4 006381 333931")
        self.assertIn("4006381333931", other_codes(photo, "20685812"))
        self.assertNotIn("4006381333931", other_codes(photo, "04006381333931"))
        self.assertFalse(other_codes(lines("4006381333932"), "20685812"))

    def test_after_opening_is_not_unopened_storage(self):
        result = panel(lines("Ingredienti: riso.", "Dopo l’apertura conservare in luogo fresco e asciutto"))
        self.assertIsNone(result["conservazione"])

    def test_partial_or_ambiguous_panel_is_not_a_confirmed_list(self):
        self.assertFalse(panel(lines("Ingredienti: olio di"))["fine_esplicita"])
        self.assertNotIn("testo", panel(lines("Ingredienti: riso. Ingredienti: latte.")))
        self.assertNotIn("testo", panel(lines("Senza latte")))

    def test_only_requested_evidence_and_prioritize_stores(self):
        index = {"prodotti": [dict(ean=n, foto=[{"key": "ingredients_it"},
                                               {"key": "nutrition_it"}]) for n in "abc"]}
        rows = {n: dict(esito="da verificare", dettagli="ingredients", negozi_off="") for n in "abc"}
        rows["b"]["negozi_off"] = "Coop"
        rows["c"]["dettagli"] = "identity, nutrition"
        self.assertEqual([(x["ean"], k) for x, _, k in jobs(index, rows)],
                         [("b", "ingredients"), ("a", "ingredients")])
        self.assertEqual([k for _, _, k in jobs(index, rows, both=True)],
                         ["ingredients", "nutrition"] * 2)


if __name__ == "__main__":
    unittest.main()
