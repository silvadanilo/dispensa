import contextlib
import io
import json
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

import sol


class ArchiveTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        root = Path(temp.name)
        paths = patch.multiple(sol, ROOT=root, OUT=root / "priv/sol", WORK=root / "tmp/sol")
        paths.start()
        self.addCleanup(paths.stop)
        self.file = root / "priv/catalog.json"
        self.file.parent.mkdir()
        self.product = dict(ingredients="Soia", kcal=100, protein=10, fat=0, carbs=15)
        self.line = "7 8 9 8 8 9 8 6 7 pronto 100 1 2 0 1 nessuno sodo media Soia al naturale"

    def run_cmd(self, *args, data=""):
        output = io.StringIO()
        with patch("sys.stdin", io.StringIO(data)), contextlib.redirect_stdout(output):
            sol.main(*args)
        return output.getvalue()

    def test_resume_and_revision(self):
        products = [dict(self.product, id=str(i)) for i in range(51)]
        products += [dict(self.product, id="empty", ingredients=" "), dict(self.product, id="na", fat=None)]
        self.file.write_text(json.dumps(products))
        self.assertEqual(self.run_cmd("prepare"), "0001\n0002\n")
        self.run_cmd("save", 2, data="1 " + self.line)
        self.run_cmd("save", 2, data="1 " + self.line)
        with self.assertRaises(ValueError):
            self.run_cmd("save", 2, data="1 " + self.line.replace("sodo", "morbido"))
        self.assertEqual(self.run_cmd("prepare"), "0001\n")
        with self.assertRaises(ValueError):
            self.run_cmd("save", 1, data=("1 " + self.line + "\n") * 50)
        self.run_cmd("save", 1, data="\n".join(f"{i} {self.line}" for i in range(1, 51)))
        exported = json.loads(self.run_cmd("export"))["products"]
        self.assertEqual(len(exported), 51)
        self.assertEqual(exported["1"]["totale_50_30_20"], 7.7)
        self.assertEqual(exported["1"]["per_porzione"]["fat"], 0)
        self.assertIsNone(exported["1"]["per_100_kcal"]["salt"])
        self.assertEqual(self.run_cmd("prepare"), "")
        products[1]["protein"] = 11
        self.file.write_text(json.dumps(products))
        self.assertEqual(self.run_cmd("prepare"), "0003\n")
        with self.assertRaises(ValueError):
            self.run_cmd("save", 1)
        with self.assertRaises(SystemExit):
            self.run_cmd("check")
        self.run_cmd("save", 3, data="1 " + self.line)
        self.run_cmd("check")

    def test_invalid_values(self):
        for value in ("nan", "-1", "11"):
            with self.assertRaises(ValueError):
                sol.parse("1 " + value + self.line[1:])
        with self.assertRaises(ValueError):
            sol.parse("1 " + self.line.replace("100 1 2", "100 3 2"))

    def test_zero_energy(self):
        _, row = sol.parse("1 " + self.line)
        product = dict(self.product, kcal=0, protein=0, carbs=0)
        self.assertIsNone(sol.enrich(row, [product.get(k) for k in sol.FIELDS])["per_100_kcal"])


if __name__ == "__main__":
    unittest.main()
