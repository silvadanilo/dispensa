import io
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

from fetch_nomeatreviews import fetch, PHOTO

from nomeatreviews import calories, parse_page, quantity, rows, sitemap_entries, with_nutrition, with_scans

URL = "https://nomeatreviews.it/bocconi-test/"
ENTRY = {"url": URL, "slug": "bocconi-test", "lastmod": "2026-02-03"}
SITEMAP = f"""<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9"
                      xmlns:i="http://www.google.com/schemas/sitemap-image/1.1">
<url><loc><![CDATA[{URL}]]></loc><lastmod>2026-02-03</lastmod>
<i:image><i:loc>https://nomeatreviews.it/altro/</i:loc></i:image></url>
<url><loc>{URL}</loc></url>
<url><loc>https://nomeatreviews.it/articolo/</loc></url>
<url><loc>https://nomeatreviews.it/../segreto/</loc></url>
<url><loc>https://nomeatreviews.it/%2e%2e/</loc></url>
<url><loc>https://example.org/esterno/</loc></url>
</urlset>"""
BACK = "https://nomeatreviews.it/wp-content/uploads/bocconi-retro.webp"


def widget(contents):
    return f'<div class="elementor-widget-text-editor">{contents}</div>'


def panel(name, body):
    return f'<details><summary><span>{name}</span></summary>{widget(body)}</details>'


def gallery(url):
    return (f'<div class="elementor-widget-image-gallery"><a href="{url}">'
            '<img src="/anteprima.jpg"/></a></div>')


def page(contents):
    return f"""<link rel="canonical" href="{URL}">
<meta property="article:published_time" content="2025-03-04">
<meta property="article:modified_time" content="2026-02-02">
<header>{widget("Unità: 4 kg")}</header>
<div data-elementor-type="wp-post">
  <h1>Bocconi &amp; aromi</h1>
  {contents}
  <section class="wpr-grid">{gallery(BACK.replace("bocconi", "altro"))}</section>
  <div id="comments">{panel("Ingredienti", "Commento non pertinente")}</div>
  <h2>Opinione</h2>{widget("Unità: Non copiare questa recensione")}
</div>
<footer>{gallery(BACK.replace("bocconi", "altro"))}</footer>"""


SAMPLE = page(
    widget("<p><strong>Avvistati da:</strong><br>Negozio Prova</p>") +
    widget("<p><b>Unità:</b></p><p>220gr (2 pz da 110 gr)</p>") +
    widget("<p><b>Valore energetico per 100gr:</b><br>600 Kj / 143,5 Kcal</p>") +
    panel("Ingredienti", "<p>Acqua, <b>soia</b>, sale.</p><p>Può contenere latte.</p>") +
    panel("Conservazione", "Conservare in frigorifero. Dopo l’apertura consumare subito.") +
    panel("Metodo di preparazione", "Istruzioni non richieste") +
    gallery(BACK))


class ReviewTests(unittest.TestCase):
    def test_cache_uses_sitemap_revisions_and_ignores_external_links(self):
        class Client:
            requests = []

            def open(self, req, timeout):
                url = req.full_url
                self.requests.append(url)
                if url.endswith("robots.txt"):
                    return io.BytesIO(b"User-agent: *\nAllow: /")
                if url.endswith("post-sitemap.xml"):
                    return io.BytesIO(SITEMAP.encode())
                self.assert_expected(url)
                return io.BytesIO(b"<html>test</html>")

            @staticmethod
            def assert_expected(url):
                if url not in (URL, "https://nomeatreviews.it/articolo/"):
                    raise ValueError(url)

        client = Client()
        with tempfile.TemporaryDirectory() as directory, patch(
                "fetch_nomeatreviews.build_opener", return_value=client), patch(
                "fetch_nomeatreviews.time.sleep"):
            for _ in range(2):
                self.assertEqual(fetch(Path(directory)), 0)
        self.assertEqual(client.requests.count(URL), 1)
        self.assertEqual(client.requests.count("https://nomeatreviews.it/articolo/"), 1)
        self.assertTrue(PHOTO.fullmatch(BACK))
        for bad in ("../fake.jpg", "scan.webp?url=other", "folder/picture.webp"):
            self.assertFalse(PHOTO.fullmatch(BACK.replace("bocconi-retro.webp", bad)))

    def test_scans_keep_multiple_codes_for_review_without_creating_an_identity(self):
        single = dict(ENTRY, status="review", label_photo=BACK)
        ambiguous = dict(single, status="ambiguous_card")
        scan = {"file": "bocconi-test.webp", "candidates": ["12345670", "96385074", "12345671"]}
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "scan.jsonl"
            path.write_text(json.dumps(scan))
            first, second = with_scans([single, ambiguous], path)
            self.assertEqual(first["barcode_candidates"], ["12345670", "96385074"])
            self.assertNotIn("barcode", first)
            self.assertNotIn("barcode_candidates", second)
            path.write_text((json.dumps(scan) + "\n") * 2)
            with self.assertRaises(ValueError):
                list(with_scans([single], path))

    def test_ocr_is_independent_and_warns_about_unit_basis_and_energy(self):
        card = parse_page(SAMPLE, ENTRY)
        with tempfile.TemporaryDirectory() as directory, patch("nomeatreviews.recognize") as recognize:
            folder = Path(directory)
            missing, = with_nutrition([card], folder)
            self.assertEqual(missing["nutrition_error"], "missing_photo")
            image = folder / "photos" / "bocconi-test.webp"
            image.parent.mkdir()
            image.touch()
            for basis, energy, weight, expected in (
                    ("100 g", 143.5, None, "proposta"),
                    ("100 ml", 143.5, None, "da_rivedere"),
                    ("100 g", 143.5, "drained", "da_rivedere"),
                    ("100 g", 144.5, None, "da_rivedere")):
                parsed = {"base": basis, "base_peso": weight, "dati": {"kcal": energy},
                          "testo": ["resto della foto"], "righe": {}, "avvisi": [], "stato": "proposta"}
                recognize.return_value = ([], parsed, True)
                row, = with_nutrition([card], folder)
                self.assertEqual(row["kcal100"], 143.5)
                self.assertEqual(row["nutrition_candidate"]["stato"], expected)
                self.assertNotIn("testo", row["nutrition_candidate"])
                self.assertNotIn("kcal", row)
            recognize.side_effect = OSError()
            failed, = with_nutrition([card], folder)
            self.assertEqual(failed["nutrition_error"], "OSError")
            self.assertNotIn("nutrition_candidate", failed)
            self.assertEqual(failed["ingredients"], card["ingredients"])

    def test_sitemap_deduplicates_urls_and_ignores_images_and_unsafe_paths(self):
        items = list(sitemap_entries(io.StringIO(SITEMAP)))
        self.assertEqual(items, [ENTRY, dict(url="https://nomeatreviews.it/articolo/",
                                            slug="articolo", lastmod=None)])
        self.assertTrue(all(item["status"] == "missing_html" for item in rows(io.StringIO(SITEMAP))))

    def test_cached_html_matches_slug_and_never_grants_eligibility(self):
        with tempfile.TemporaryDirectory() as folder:
            Path(folder, "bocconi-test.html").write_text(SAMPLE, encoding="utf-8")
            card, missing = rows(io.StringIO(SITEMAP), folder)
        self.assertEqual(missing["status"], "missing_html")
        self.assertIsNone(missing["ingredients"])
        self.assertEqual(card["status"], "review")
        self.assertEqual(card["title"], "Bocconi & aromi")
        self.assertEqual(card["lastmod"], "2026-02-03")
        self.assertEqual(card["modified_at"], "2026-02-02")
        self.assertEqual(card["published_at"], "2025-03-04")
        self.assertEqual(card["store"], "Negozio Prova")
        self.assertEqual((card["pack_g"], card["piece_count"]), (220, 2))
        self.assertEqual(card["kcal100"], 143.5)
        self.assertEqual(card["ingredients"], "Acqua, soia, sale. Può contenere latte.")
        self.assertEqual(card["storage"], "fridge")
        self.assertEqual(card["label_photo"], BACK)
        self.assertNotIn("vegan", card)
        for text in ["Istruzioni", "Commento", "recensione"]:
            self.assertNotIn(text, json.dumps(card))

    def test_no_guess_from_article_body_related_products_or_wrong_cache(self):
        wrong = parse_page(SAMPLE.replace(URL, URL + "diverso/"), ENTRY)
        self.assertEqual(wrong["status"], "identity_conflict")
        self.assertIsNone(wrong["ingredients"])
        editorial = parse_page(page(widget("Nel mio piatto anche 750 kcal e un dessert")), ENTRY)
        self.assertEqual(editorial["status"], "missing_card")
        self.assertIsNone(editorial["label_photo"])
        for image in [BACK.replace("retro", "fronte"), BACK.replace("nomeatreviews.it", "example.org")]:
            self.assertIsNone(parse_page(SAMPLE.replace(BACK, image), ENTRY)["label_photo"])
        self.assertIsNone(parse_page(SAMPLE.replace(gallery(BACK), ""), ENTRY)["label_photo"])

    def test_multiple_recipes_have_separate_panels_without_one_shared_energy_or_image(self):
        data = page(widget("Unità: 90g") + widget("Energia per 100 g: 130 kcal") +
                    panel("Ingredienti gusto A", "Piselli") +
                    panel("Ingredienti gusto B", "Soia, uova") + gallery(BACK))
        card = parse_page(data, ENTRY)
        self.assertEqual(card["status"], "ambiguous_card")
        self.assertEqual([p["ingredients"] for p in card["ingredient_panels"]], ["Piselli", "Soia, uova"])
        for field in ("ingredients", "label_photo", "kcal100"):
            self.assertIsNone(card[field])

    def test_one_accordion_can_compare_multiple_flavours(self):
        mixed = page(widget("Unità: 2 x 80g") + panel(
            "Ingredienti", "<p><b>Versione A:</b> soia</p><p><strong>Versione B</strong>: uova</p>"))
        result = parse_page(mixed, ENTRY)
        self.assertEqual(result["status"], "ambiguous_card")
        self.assertEqual(result["ingredient_panels"], [
            {"label": "Versione A", "ingredients": "soia"},
            {"label": "Versione B", "ingredients": "uova"},
        ])
        self.assertIsNone(result["ingredients"])

    def test_food_safety_and_open_pack_storage_are_not_rewritten(self):
        data = page(widget("Acquistato da: Negozio") + panel("Ingredienti", "Uova, siero di latte") +
                    panel("Conservazione", "Dopo l'apertura conservare in frigo."))
        card = parse_page(data, ENTRY)
        self.assertEqual(card["ingredients"], "Uova, siero di latte")
        self.assertEqual(card["storage"], "unknown")
        self.assertIsNone(card["kcal100"])
        self.assertEqual(parse_page(data.replace("Dopo l'apertura conservare in frigo",
                                                 "Conservare in freezer"), ENTRY)["storage"], "frozen")

    def test_packages_and_servings_stay_distinct(self):
        self.assertEqual(quantity("200gr (8 pz)"), (200, 8))
        self.assertEqual(quantity("2 × 113 g (226 gr)"), (226, 2))
        self.assertEqual(quantity("210 g (3x70g)"), (210, 3))
        self.assertEqual(quantity("180 g (2 pezzi x 90 g)"), (180, 2))
        self.assertEqual(quantity("180 g (circa 10 pezzi)"), (180, None))
        self.assertEqual(quantity("1,5 kg"), (1500, None))
        self.assertEqual(quantity("12 pezzi"), (None, 12))
        self.assertEqual(quantity("200 g (2 porzioni)"), (200, None))
        for text in ["2 x 75 g 4 x 75 g", "2 x 125g (200 g)", "2,5 l", "100 ml", None]:
            self.assertEqual(quantity(text), (None, None))

    def test_only_explicit_unambiguous_energy_per_100_grams(self):
        self.assertEqual(calories("Energia per 100 grammi: 0 kcal"), 0)
        self.assertEqual(calories("Valore calorico per 100gr: 840 kJ / 200kcal"), 200)
        for text in ["Energia per 100 ml: 41 kcal", "Kcal per pezzo: 41",
                     "Energia per 100 g: 720 kJ", "Valore energetico per 100 g: 1080 Kcal / 256 KJ",
                     "Energia: 234 kcal", "Energia per porzione: 123 kcal",
                     "Energia per 100g: 30 kcal e 40 kcal", None]:
            self.assertIsNone(calories(text))


if __name__ == "__main__":
    unittest.main()
