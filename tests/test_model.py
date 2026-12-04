import hashlib
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest


FETCH_MODEL = Path(__file__).resolve().parents[1] / "pkgs" / "fetch_model.py"


class ModelVerification(unittest.TestCase):
    def run_model(self, payload, *, verify_only=True, partial=False):
        expected = b"test checkpoint"
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            manifest = root / "manifest.json"
            manifest.write_text(
                json.dumps(
                    {
                        "repo": "example/model",
                        "revision": "fixed",
                        "files": [
                            {
                                "path": "quant/model.gguf",
                                "size": len(expected),
                                "sha256": hashlib.sha256(expected).hexdigest(),
                            }
                        ],
                    }
                )
            )
            directory = root / "model"
            directory.mkdir()
            if payload is not None:
                filename = "model.gguf.part" if partial else "model.gguf"
                (directory / filename).write_bytes(payload)
            command = [sys.executable, str(FETCH_MODEL), str(manifest), str(directory)]
            if verify_only:
                command.append("--verify-only")
            result = subprocess.run(
                command,
                capture_output=True,
                text=True,
            )
            return result, sorted(contents.name for contents in directory.iterdir())

    def test_accepts_verified_file(self):
        result, _ = self.run_model(b"test checkpoint")
        self.assertEqual(result.returncode, 0)

    def test_rejects_same_size_corruption(self):
        result, _ = self.run_model(b"best checkpoint")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("SHA-256 mismatch", result.stderr)

    def test_rejects_missing_shard_without_downloading(self):
        result, files = self.run_model(None)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("not a regular file", result.stderr)
        self.assertEqual(files, [])

    def test_publishes_a_verified_complete_partial(self):
        result, files = self.run_model(b"test checkpoint", verify_only=False, partial=True)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(files, [".fetch.lock", "model.gguf"])

    def test_never_publishes_a_failed_checksum(self):
        result, files = self.run_model(b"best checkpoint", verify_only=False, partial=True)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("SHA-256 mismatch", result.stderr)
        self.assertEqual(files, [".fetch.lock", "model.gguf.part"])


if __name__ == "__main__":
    unittest.main()
