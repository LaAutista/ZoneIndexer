"""Manager scan regression cases. Use only synthetic inventory IDs here."""
from pathlib import Path
import sys
import tempfile
import types
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
# Import the same scanner used in the manager's embedded Python, without a GUI.
package = types.ModuleType("zi_discovery_fixture")
package.__path__ = [str(ROOT / "manager/zone_indexer_discovery")]
sys.modules[package.__name__] = package
discovery = __import__(package.__name__ + ".discovery", fromlist=["refresh"])
catalog = discovery.catalog


class DiscoveryTests(unittest.TestCase):
    def test_managed_names(self):
        with tempfile.TemporaryDirectory() as tmp:
            mod = Path(tmp)/"User-renamed folder"
            mod.mkdir()
            self.assertEqual(catalog.managed_name(mod), "Unknown")
            meta = mod/"meta.ini"
            meta.write_text("invalid")
            self.assertEqual(catalog.managed_name(mod), "Unknown")
            meta.write_text("[General]\nmodid=23\n")
            self.assertEqual(catalog.managed_name(mod), mod.name)
            meta.write_text("[General]\nmodName=Example pack\n")
            self.assertEqual(catalog.managed_name(mod), "Example pack")

    def test_priority_and_cache_invalidation(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            base, mod, overwrite = [root/name for name in ("Indexer","Addon","overwrite")]
            data = base/discovery.DATA
            data.parent.mkdir(parents=True)
            data.write_text("-- fixture")
            pak = Path("Content/Paks/~mods/fixture.pak")
            for folder in (mod,base):
                (folder/pak).parent.mkdir(parents=True)
                (folder/pak).write_bytes(b"example")
            def scan(args):
                winners = catalog.managed_packages(args, ".pak")
                self.assertEqual(len(winners), 1)
                folder, path = winners[0]
                sid = "Fixture" + folder.name
                return {sid: dict(sid=sid, weight=1, origin=catalog.managed_name(folder))}, {}, None,None,None,None,None
            with patch.object(catalog, "compile_catalog", side_effect=scan) as scanner:
                def run(folders):
                    return discovery.refresh(root,folders,overwrite,root/"repak")
                self.assertTrue(run([base, mod]))
                self.assertFalse(run([base, mod]))
                overlay = overwrite/discovery.DATA
                self.assertIn('origin="Unknown"', overlay.read_text())
                (mod/"meta.ini").write_text("[General]\nname=Fixture author\n")
                self.assertTrue(run([base, mod]))
                self.assertIn('origin="Fixture author"', overlay.read_text())
                (mod/pak).write_bytes(b"revision")
                self.assertTrue(run([base,mod]))
                self.assertTrue(run([base]))
                self.assertNotIn("FixtureAddon", overlay.read_text())
                self.assertEqual(scanner.call_count,4)
                overlay.write_text("-- user-owned")
                with self.assertRaisesRegex(ValueError,"unmanaged"):
                    run([base])
                self.assertEqual(overlay.read_text(),"-- user-owned")
