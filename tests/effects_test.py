"""Validate effect identities, lifetimes, targets and adjustment directions."""
from pathlib import Path
import importlib.util
import json
from tempfile import TemporaryDirectory
from unittest.mock import patch
import re
import unittest

CFG = Path(__file__).resolve().parents[1] / "source/effects/ZoneIndexer.cfg"


class EffectsTest(unittest.TestCase):
    def test_weapon_time_steps(self):
        spec = importlib.util.spec_from_file_location("weapon_effects", CFG.parents[2] / "tools/effects.py")
        effects = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(effects)
        blocks = re.findall(r"^(\w+) : struct.begin \{refurl=../EffectPrototypes.cfg;refkey=(\w+)\}\n(.*?)^struct.end$",
                            effects.weapon_timing_cfg().decode(), re.M | re.S)
        self.assertEqual(len(blocks), 24)
        rows = {sid: (parent, dict(line.strip().split(" = ", 1) for line in body.splitlines()))
                for sid, parent, body in blocks}
        for key, parent in {"reload_speed": "ReloadingTimeDecBy25", "ads_time": "AimingTimeDecBy50",
                            "equip_speed": "ShowEquipmentTimeEffectFast", "holster_speed": "HideEquipmentTimeEffectFast"}.items():
            self.assertNotIn(f"ZoneIndexer_WB_{key}_100", rows)
            for level in (50, 75, 125, 150, 175, 200):
                sid = f"ZoneIndexer_WB_{key}_{level}"
                record_parent, fields = rows[sid]
                self.assertEqual((record_parent, fields["SID"]), (parent, sid))
                self.assertEqual(fields["ValueMin"], fields["ValueMax"])
                self.assertEqual(fields["IsSaveable"], "false")
                self.assertEqual(fields["DuplicationType"], "EDuplicateResolveType::KeepNew")
                factor = 1 + float(fields["ValueMin"].removesuffix("%")) / 100
                self.assertAlmostEqual(1/factor if key == "reload_speed" else factor, level/100)

    def test_pack_receipt_covers_badge_and_binary(self):
        tool = CFG.parents[2] / "tools/effects.py"
        spec = importlib.util.spec_from_file_location("zone_effects", tool)
        effects = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(effects)
        member = "Stalker2/Content/Slate/ZoneIndexer/AttachmentScope.png"
        self.assertIn(member, effects.MEMBERS)
        with TemporaryDirectory() as tmp:
            output = Path(tmp) / "test.pak"
            output.write_bytes(b"test")
            badge = Path(tmp) / "scope.png"
            badge.write_bytes(b"one")
            with patch.dict(effects.MEMBERS, {member: badge}):
                receipt = output.with_suffix(".json")
                receipt.write_text(json.dumps(effects.receipt(output.read_bytes())))
                self.assertEqual(effects.verify(output), b"test")
                badge.write_bytes(b"two")
                with self.assertRaises(ValueError):
                    effects.verify(output)
                badge.write_bytes(b"one")
                output.write_bytes(b"changed")
                with self.assertRaises(ValueError):
                    effects.verify(output)

    def test_prototypes(self):
        expected = {
            "NoRecoil": ("RecoilTemplate", None),
            "NoSpread": ("DispersionTemplate", None),
            "NoHunger": ("AddRegenHungerPoints", None),
            "NoThirst": ("AddRegenHungerPoints", "EEffectType::RegenThirstPoints"),
            "NoRadiation": ("ProtectionAbsoluteRadiation9", None),
        }
        blocks = re.findall(
            r"^ZoneIndexer_(\w+) : struct.begin \{refurl=\.\./EffectPrototypes\.cfg;refkey=([^}]+)\}\n"
            r"(.*?)^struct.end$", CFG.read_text(), re.M | re.S)
        self.assertEqual(len(blocks), len(expected))
        self.assertEqual({name for name, _, _ in blocks}, set(expected))
        for name, parent, body in blocks:
            with self.subTest(name=name):
                fields = dict(line.strip().split(" = ", 1) for line in body.splitlines())
                self.assertEqual((parent, fields.get("Type")), expected[name])
                self.assertEqual(fields["SID"], "ZoneIndexer_" + name)
                self.assertEqual(fields["IsSaveable"], "false")
                self.assertEqual(fields["bIsPermanent"], "true")
                self.assertEqual(fields["DuplicationType"], "EDuplicateResolveType::KeepNew")
                value = "100.0" if name == "NoRadiation" else "-100%"
                self.assertEqual((fields["ValueMin"], fields["ValueMax"]), (value, value))


if __name__ == "__main__":
    unittest.main()
