import argparse
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

import culinary_local


class CulinaryLocalTest(unittest.TestCase):
    def test_checkpoint_resume_without_external_calls(self):
        with tempfile.TemporaryDirectory() as work:
            root = Path(work)
            args = argparse.Namespace(requests=root / "request.jsonl", responses=root / "response.jsonl",
                                      prompt=root / "prompt.txt", port=11434, model="fixture", timeout=1, retries=0)
            requests = [{"id": f"food-{i}", "fingerprint": str(i) * 64} for i in range(2)]
            args.requests.write_text("\n".join(json.dumps(row) for row in requests) + "\n")
            args.prompt.write_text("test")
            calls = []

            def fake(_port, _model, _prompt, request, _timeout):
                calls.append(request["id"])
                if request == requests[1] and calls.count("food-1") == 1:
                    raise ValueError("bad JSON")
                return dict(request, roles=[], state="ignoto", technique=None,
                            missing=["state"], evidence=[], confidence="low")

            with patch.object(culinary_local, "api", side_effect=AssertionError("unexpected real API call")):
                self.assertEqual(culinary_local.process(args, caller=fake, model_check=lambda *_: None), 1)
                self.assertEqual(len(culinary_local.read_rows(args.responses)), 1)
                self.assertEqual(culinary_local.process(args, caller=fake, model_check=lambda *_: None), 0)
                self.assertEqual(calls, ["food-0", "food-1", "food-1"])
                self.assertEqual(culinary_local.process(args, caller=fake, model_check=lambda *_: None), 0)
                self.assertEqual(len(culinary_local.read_rows(args.responses)), 2)
                requests[0]["fingerprint"] = "f" * 64
                args.requests.write_text("\n".join(json.dumps(row) for row in requests) + "\n")
                with self.assertRaisesRegex(ValueError, "obsoleta"):
                    culinary_local.process(args, caller=fake, model_check=lambda *_: None)

    def test_reject_cloud_model_without_external_calls(self):
        with patch.object(culinary_local, "api", side_effect=AssertionError("unexpected real API call")):
            with self.assertRaisesRegex(ValueError, "non cloud"):
                culinary_local.check_model(11434, "test:cloud", 1)
            with self.assertRaisesRegex(ValueError, "non cloud"):
                culinary_local.check_model(11434, "remote.example/test", 1)

    def test_require_installed_local_model(self):
        with patch.object(culinary_local, "api", return_value={"models": [{"name": "fixture:latest"}]}):
            culinary_local.check_model(11434, "fixture", 1)
            with self.assertRaisesRegex(ValueError, "non presente"):
                culinary_local.check_model(11434, "absent", 1)


if __name__ == "__main__":
    unittest.main()
