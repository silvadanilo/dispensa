"""Run in the DuckDB environment of off_italia.py."""
import unittest
from off_italia import normalize
from select_off import storage, concern, label_concern
from off_retail import nutrition
from report_off import safe


class ImportTest(unittest.TestCase):
    def test_retail_table_needs_one_explicit_basis_and_complete_macros(self):
        table = [["", "per 100 g", "per porzione"], ["Energia", "418 kJ / 100 kcal", "20 kcal"],
                 ["Grassi", "0 g"], ["Carboidrati", "22,5 g"], ["Proteine", "2 g"]]
        unit, values = nutrition([table])
        self.assertEqual(unit, "g")
        self.assertEqual(values["fat_100g"], 0)
        self.assertEqual(values["carbohydrates_100g"], 22.5)
        self.assertNotIn("salt_100g", values)
        self.assertIsNone(nutrition([table, table]))
        self.assertIsNone(nutrition([table[:-1]]))
        table[0][1] = "100 g preparati"
        self.assertIsNone(nutrition([table]))

    def test_ingredient_in_the_name_does_not_prove_the_form(self):
        for name, role in [("Snack di ceci", "pasta"), ("Salsa per cous cous", "warm_grain")]:
            self.assertTrue(label_concern(dict(name=name, roles=[[role]])))

    def row(self):
        return dict(
            lang="fr", product_name=[dict(lang="fr", text="Farina")],
            generic_name=[dict(lang="it", text="Farina di grano tenero")],
            ingredients_text=[dict(lang="de", text="Milch"), dict(lang="it", text="Farina")],
            brands="Test", stores_tags=["Coop Italia", "Biocoop", "Coop"],
            no_nutrition_data=False, nutriments=[
                {"name": "fat", "100g": 0}, {"name": "proteins", "100g": None},
                {"name": "vitamin-b12", "100g": 0.0000001}
            ]
        )

    def test_languages_stores_and_missing_values(self):
        r = normalize(self.row())
        self.assertEqual(r["shops"], ["Coop"])
        self.assertEqual(r["product_name"], "Farina")
        self.assertEqual(r["generic_name"], "Farina di grano tenero")
        self.assertEqual(r["ingredients_text_all"], ["Farina", "Milch"])
        self.assertEqual(r["nutriments"], {"fat_100g": 0, "vitamin-b12_100g": 0.0000001})
        r = self.row()
        r["no_nutrition_data"] = True
        self.assertEqual(normalize(r)["nutriments"], {})

    def test_conflicting_measurements(self):
        r = self.row()
        r["nutriments"].append({"name": "fat", "100g": 7})
        self.assertTrue(normalize(r)["conflict"])

    def test_couscous_needs_a_known_form(self):
        food = {"roles": [["couscous", "cous cous"]], "name": "Cous cous"}
        self.assertEqual(storage(food, []), {"storage": "unknown"})
        food["staple_type"] = "dry_couscous"
        self.assertEqual(storage(food, []), {
            "storage": "pantry", "storage_source": "culinary_form", "storage_estimated": True
        })

    def test_panel_storage_and_impossible_semolina(self):
        food = dict(name="Fusilli", roles=[["pasta"]], evidence="ingredients",
                    ingredients="Semoule de blé dur", protein=0)
        self.assertTrue(concern(food))
        food = dict(name="Corn flakes", roles=[["cereal"]])
        self.assertEqual(storage(food, [], panels=True)["storage"], "pantry")
        self.assertEqual(storage(food, ["en:chilled-foods"], panels=True)["storage"], "fridge")

    def test_storage_and_conflicts(self):
        f = {"name": "Piselli", "roles": [["cook_veg", "piselli"]]}
        self.assertEqual(storage(f, []), {"storage": "unknown"})
        for tag, value in [("en:frozen-foods", "frozen"), ("en:canned-foods", "pantry"),
                           ("en:chilled-foods", "fridge")]:
            result = storage(f, [tag])
            self.assertEqual(result["storage"], value)
            self.assertTrue(result["storage_estimated"])
        self.assertEqual(storage(f, ["en:canned-foods", "en:frozen-foods"]), {"storage": "unknown"})
        f.update(name="Pasta fresca", roles=[["pasta", "pasta"]])
        self.assertEqual(storage(f, []), {"storage": "unknown"})
        f.update(name="Riso", roles=[["rice", "riso"]])
        self.assertEqual(storage(f, [])["storage_source"], "culinary_form")

    def test_salt_depends_on_product_and_csv_is_safe(self):
        f = {"name": "Pomodori", "roles": [["sundried_tomato", "pomodori"]],
             "salt": 22.7, "evidence": "ingredients"}
        self.assertIsNone(concern(f))
        self.assertEqual(safe(" =1+1"), "' =1+1")


if __name__ == "__main__":
    unittest.main()
