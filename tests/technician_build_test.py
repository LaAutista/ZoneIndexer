import hashlib
import importlib.util
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

TOOL = Path(__file__).resolve().parents[1] / "tools/build_technician.py"
spec = importlib.util.spec_from_file_location("build_technician", TOOL)
native = importlib.util.module_from_spec(spec)
spec.loader.exec_module(native)


class StaleBinary(unittest.TestCase):
    def test_rejects_stale_source_and_different_binary(self):
        with tempfile.TemporaryDirectory() as tmp, patch.object(native, "ROOT", Path(tmp)):
            root = Path(tmp)
            for path in (TOOL, *TOOL.parents[1].glob("native/technician/*")):
                if path.suffix not in {".py", ".hpp", ".cpp"}:
                    continue
                new = root / path.relative_to(TOOL.parents[1])
                new.parent.mkdir(parents=True, exist_ok=True)
                new.write_bytes(path.read_bytes())
            output = root / "build/technician"
            output.mkdir(parents=True)
            dll = output / "ZoneIndexerSelected.dll"
            dll.write_bytes(b"candidate")
            receipt = dict(inputs=native.inputs(), ue4ss=native.HOST_HASH,
                           dll=hashlib.sha256(dll.read_bytes()).hexdigest())
            (output / "build.json").write_text(json.dumps(receipt))
            self.assertEqual(native.verify(), b"candidate")
            for name in ("repair.hpp", "retail.hpp"):
                header = root / "native/technician" / name
                old = header.read_bytes()
                header.write_bytes(old + b"\n")
                with self.assertRaises(ValueError): native.verify()
                header.write_bytes(old)
            dll.write_bytes(b"different build")
            with self.assertRaises(ValueError): native.verify()
