import unittest

from retail_sources import csv_nutrition, table_fields


def label(kj, kcal, fat, carbs, protein, fiber="-"):
    return [
        ["Energia (kJ)", f"{kj} kJ"],
        ["Energia (kcal)", f"{kcal} kcal"],
        ["Grassi (g)", f"{fat} g"],
        ["Carboidrati (g)", f"{carbs} g"],
        ["Proteine (g)", f"{protein} g"],
        ["Fibre (g)", fiber],
    ]


class CsvEnergyTest(unittest.TestCase):
    def test_four_explicit_transpositions(self):
        for kj, kcal, fat, carbs, protein, fiber in [
            (613, 2535, "52,5", "8,8", "21,4", "9,9 g"),
            (559, 2324, "40", "30", "18", "3,5 g"),
            (373, 1561, "8,25", "77,14", "1,54", "4,20 g"),
            (416, 1740, "16,6", "64", "3,1", "-"),
        ]:
            with self.subTest(kj=kj, kcal=kcal):
                data = table_fields(label(kj, kcal, fat, carbs, protein, fiber), "40g")
                self.assertEqual(data["kcal"], kj)
                self.assertIsNone(data["nutrition_issue"])
                self.assertEqual(data["energy_correction"]["original_kcal"], kcal)
                self.assertEqual(data["energy_correction"]["original_kj"], kj)
                self.assertEqual(data["energy_correction"]["corrected_kj"], kcal)
                self.assertIn("invertite", data["nutrition_note"])
                self.assertTrue(data["unit_inferred"])

    def test_unconfirmed_energy_is_preserved(self):
        normal = label(1674, 400, "20", "45", "10")
        inverted = label(400, 1674, "20", "45", "10")
        for table, weight in [
            (normal, "250g"),
            (label(400, 1300, "20", "45", "10"), "250g"),
            (label(400, 1674, "1", "2", "3"), "250g"),
            (inverted[1:], "250g"),
            (inverted + [["Energia (kJ)", "420 kJ"]], "250g"),
            (inverted + [["Proteine (g)", "10 g"]], "250g"),
            (inverted + [["Energia per porzione", "400 kcal"]], "250g"),
            ([["", "per porzione 25 g"], *inverted], "250g"),
            ([["", "per 100 g preparato"], *inverted], "250g"),
            (inverted, "250ml"),
        ]:
            with self.subTest(table=table, weight=weight):
                self.assertNotIn("energy_correction", table_fields(table, weight))

    def test_upper_bounds_do_not_become_macronutrients(self):
        table = label(128, 30, "<0,5", "4,4", "<0,5")
        data = table_fields(table, "250g")
        self.assertEqual(data["macro_upper_bounds"], {"fat": 0.5, "protein": 0.5})
        self.assertIsNone(data["fat"])
        self.assertIsNone(data["protein"])
        self.assertEqual(data["nutrition_issue"], "missing_macros")
        self.assertEqual(data["carbs"], 4.4)

    def test_explicit_grams_in_heading_and_volume_only_pack(self):
        table = label(128, 30, "<0,5", "4,4", "1,5")
        table[2][1] = "<0,5"
        data = table_fields(table, "250ml")
        self.assertEqual(data["macro_upper_bounds"], {"fat": 0.5})
        self.assertIsNone(data["pack"])
        self.assertIsNone(data["fat"])
        table[2][0] = "Grassi"
        self.assertNotIn("macro_upper_bounds", table_fields(table, "250ml"))

    def test_ambiguous_bounds_are_not_recognized(self):
        for table, weight in [
            (label(128, 30, ">0,5", "4,4", "1,5"), "250g"),
            (label(128, 30, "<5", "4,4", "1,5"), "250g"),
            (label(128, 30, "<0,5", "4,4", "1,5") + [["Grassi (g)", "1 g"]], "250g"),
            ([["", "per porzione 25 g"], *label(128, 30, "<0,5", "4,4", "1,5")], "250g"),
        ]:
            with self.subTest(table=table, weight=weight):
                self.assertNotIn("macro_upper_bounds", table_fields(table, weight))


class CsvConflictTest(unittest.TestCase):
    def nutrition(self, ingredients="", salt="0", name="Snack", description="Snack"):
        row = {"nome": name, "descrizione": description, "peso": "100g", "ingredienti": ingredients}
        return csv_nutrition(row, label(1600, 380, 5, 74, 9) + [["Sale (g)", salt + " g"]])

    def test_percentages_must_be_flat_and_explicit(self):
        for text, salt in [("Semi di girasole, sale 10%", "0,1"),
                           ("Mais* 68,5%, piselli* 30,5%, sale", "12")]:
            self.assertEqual(self.nutrition(text, salt)["nutrition_issue"], "ambiguous")
        for panel in ["Mais (semi, sale 12%), olio", "Mais, sale 1%", "Mais 70%, farina, sale"]:
            self.assertIsNone(self.nutrition(panel)["nutrition_issue"])

    def test_ambiguous_source_never_invents_a_value(self):
        self.assertEqual(self.nutrition(name="Farro / Riso", description="Farro/Riso")["nutrition_issue"],
                         "ambiguous")
        row = {"nome": "Snack", "descrizione": "", "peso": "35g", "ingredienti": "Mais"}
        data = csv_nutrition(row, label(1600, 315, 5, 74, 9))
        self.assertEqual(data["nutrition_issue"], "ambiguous")
        self.assertEqual(data["kcal"], 315)
        self.assertIn("kJ", data["nutrition_note"])


if __name__ == "__main__":
    unittest.main()
