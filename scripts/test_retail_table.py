import json
import unittest

from retail_table import nutrition, pack_size, record


def table(header="per 100 g di prodotto", extra_headers=()):
    return [["Informazioni nutrizionali", header, *extra_headers],
            ["Energia", "1430 kJ", *(["420 kJ"] * len(extra_headers))],
            ["", "342 kcal", *(["100 kcal"] * len(extra_headers))],
            ["Grassi", "2,0 g", *(["0,6 g"] * len(extra_headers))],
            ["di cui: acidi grassi saturi", "<0,1 g", *(["0 g"] * len(extra_headers))],
            ["Carboidrati", "69 g", *(["20 g"] * len(extra_headers))],
            ["di cui zuccheri", "0 g", *(["0 g"] * len(extra_headers))],
            ["Proteine", "12 g", *(["3 g"] * len(extra_headers))],
            ["Sale", "20 mg", *(["0 g"] * len(extra_headers))],
            ["Fibre", "6,5 g", *(["2 g"] * len(extra_headers))]]


def row(**overrides):
    fields = {"product_id": "0000123", "ean": "0012345678901", "name": "Pasta di prova", "brand": "Marchio",
              "category": "Dispensa", "subcategory": "Pasta", "ingredients": '["Semola", "Acqua"]',
              "allergens": "Contiene: glutine", "nutrition": json.dumps(table()),
              "quantity": "0,5", "unit_of_measure": "kg", "product_url": "https://example.test/product/123?tracking=private#top",
              "variable_weight": 0}
    return {**fields, **overrides}


class NutritionTest(unittest.TestCase):
    def test_selects_explicit_per_100_column_and_retains_limits_as_unknown(self):
        values, unit, issue = nutrition(table(extra_headers=("per porzione (30 g)", "%AR* per 100 g")), "g")
        self.assertEqual((unit, issue), ("g", None))
        self.assertEqual((values["kcal"], values["protein"], values["carbs"], values["fat"]), (342, 12, 69, 2))
        self.assertIsNone(values["saturated"])
        self.assertEqual(values["sugars"], 0)
        self.assertEqual(values["salt"], 0.02)

    def test_percentages_and_portions_are_never_used_as_per_100_values(self):
        data = table(header="per porzione (30g)", extra_headers=("%AR* per 100 g", "per 100 g"))
        values, unit, issue = nutrition(data, "g")
        self.assertEqual((unit, issue), ("g", None))
        self.assertEqual(values["kcal"], 100)
        self.assertEqual(values["carbs"], 20)
        self.assertEqual(nutrition(table("per porzione (30 g)"), "g")[2], "unknown_basis")

    def test_prefers_raw_over_cooked_column_and_uses_matching_unit_for_double_label(self):
        data = table("100 g di prodotto surgelato", ("100 g di prodotto cotto",))
        self.assertEqual(nutrition(data, "g")[0]["kcal"], 342)
        data = table("per 100 g", ("per 100 ml",))
        self.assertEqual(nutrition(data, "ml")[0]["kcal"], 100)
        self.assertEqual(nutrition(data, None)[2], "ambiguous")
        self.assertEqual(nutrition(table("100 g", ("100 g",)), "g")[2], "ambiguous")

    def test_prepared_and_drained_tables_are_flagged(self):
        self.assertEqual(nutrition(table("per 100 ml di infuso pronto"), "g")[2], "prepared_basis")
        self.assertEqual(nutrition(table("per 100 g dopo la preparazione"), "g")[2], "prepared_basis")
        self.assertEqual(nutrition(table("100 g sgocciolato"), "g")[2], "drained_basis")
        self.assertIsNone(nutrition(table("100 g non preparato"), "g")[2])

    def test_missing_and_conflicting_values_are_never_filled_from_other_column(self):
        data = table(extra_headers=("per porzione (30g)",))
        data[7][1] = "<0,1 g"
        values, _, issue = nutrition(data, "g")
        self.assertEqual(issue, "missing_macros")
        self.assertIsNone(values["protein"])
        data[7][1] = "12 g"
        data.append(["Proteine", "15 g", "1 g"])
        values, _, issue = nutrition(data, "g")
        self.assertEqual(issue, "ambiguous")
        self.assertIsNone(values["protein"])

    def test_missing_malformed_and_multiflavour_tables(self):
        self.assertEqual(nutrition(None, "g")[2], "missing_table")
        self.assertEqual(nutrition("[]", "g")[2], "missing_table")
        self.assertEqual(nutrition("bad JSON", "g")[2], "ambiguous")
        self.assertEqual(nutrition(table() + table(), "g")[2], "ambiguous")

    def test_energy_in_kilojoules_is_converted_without_using_macros(self):
        data = table()
        data[1][1] = "418,4 kJ"
        data[2][1] = ""
        self.assertEqual(nutrition(data, "g")[0]["kcal"], 100)

    def test_label_variants_and_separate_energy(self):
        data = table()
        data[1][0] = "¿Energía"
        data[3][0] = "Grassi, di cui:"
        data[5][0] = "Carboidrati totali:"
        data[7][0] = "Protiene"
        values, unit, issue = nutrition(data, "g")
        self.assertEqual((unit, issue), ("g", None))
        self.assertEqual((values["kcal"], values["protein"], values["carbs"], values["fat"]),
                         (342, 12, 69, 2))
        data[3][0] = "Grassi vegetali"
        self.assertEqual(nutrition(data, "g")[2], "missing_macros")

    def test_explicit_basis_in_footnote_or_reversed_header(self):
        data = table("Dichiarazione nutrizionale")
        data.append(["*Valori medi nutrizionali per 100g", ""])
        self.assertEqual(nutrition(data, "g")[1:], ("g", None))
        self.assertEqual(nutrition(table("g 100"), "g")[1:], ("g", None))
        self.assertEqual(nutrition(table("100 ml¹"), "ml")[1:], ("ml", None))
        self.assertEqual(nutrition(table("per porzione 100 g"), "g")[1:], ("g", None))
        self.assertEqual(nutrition(table("Valori medi per 100"), "g")[2], "unknown_basis")

    def test_ambiguous_or_prepared_basis_remains_flagged(self):
        self.assertEqual(nutrition(table("per 100 g di prodotto"), "ml")[2], "ambiguous")
        self.assertEqual(nutrition(table("100 g cotto"), "g")[2], "prepared_basis")
        self.assertEqual(nutrition(table("100 g", ("100 g",)), "g")[2], "ambiguous")
        self.assertEqual(nutrition(table("100 g", ("%AR* per 100 g",)), "g")[2], None)


class RecordTest(unittest.TestCase):
    def test_record_and_pack_preserve_declared_units_and_source(self):
        result = record(row(), ["dispensa", "pasta-riso"])
        self.assertEqual(result["source"], "https://example.test/product/123")
        self.assertEqual(result["external_id"], "0000123")
        self.assertEqual(result["barcode"], "0012345678901")
        self.assertEqual(result["ingredients"], "Semola, Acqua")
        self.assertEqual(result["allergens"], "Contiene: glutine")
        self.assertEqual(result["category"], "Dispensa / Pasta")
        self.assertEqual(result["menus"], ["dispensa", "pasta-riso"])
        self.assertEqual(result["pack"], 500)
        self.assertEqual(pack_size(row(unit_of_measure="cl", quantity="20"), "ml", None), 200)
        self.assertIsNone(pack_size(row(variable_weight=1), "g", None))
        self.assertIsNone(pack_size(row(variable_weight=None), "g", None))
        self.assertIsNone(pack_size(row(unit_of_measure="pz", quantity="4"), "g", None))
        self.assertIsNone(pack_size(row(unit_of_measure="ml", quantity="500"), "g", None))
        self.assertIsNone(pack_size(row(), "g", "drained_basis"))

    def test_structured_allergens_and_malformed_ingredient_panel(self):
        item = record(row(ingredients='["Semola",', allergens='{"Contiene":"Glutine","Potrebbe contenere":["Latte","Soia"]}'), [])
        self.assertEqual(item["ingredients"], "")
        self.assertFalse(item["ingredients_checked"])
        self.assertEqual(item["allergens"], "Contiene: Glutine; Potrebbe contenere: Latte, Soia")

    def test_incomplete_card_keeps_id_and_null_unknowns(self):
        item = record(row(ean=None, nutrition=None, ingredients=None, quantity="3", unit_of_measure="pz"), [])
        self.assertEqual(item["external_id"], "0000123")
        self.assertIsNone(item["barcode"])
        self.assertEqual(item["ingredients"], "")
        self.assertEqual(item["nutrition_issue"], "missing_table")
        for key in ("pack", "unit", "kcal", "protein", "carbs", "fat", "saturated", "sugars", "fiber", "salt"):
            self.assertIsNone(item[key])
