"""Unit tests for the Bow & Burst DPS improvements and clean combat backend."""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]
CORE_SRC = (ROOT / "src/01_core_state.lua").read_text(encoding="utf-8")
COMBAT_SRC = (ROOT / "src/02_combat_farm.lua").read_text(encoding="utf-8")
UI_SRC = (ROOT / "src/10_ui_builder.lua").read_text(encoding="utf-8")


class CombatDpsTests(unittest.TestCase):
    def test_bow_full_power_charge_quick_finish_and_long_shot_exist(self):
        self.assertIn("bowChargeSec   = 1.02", CORE_SRC)
        self.assertIn("bowQuickFinish = true", CORE_SRC)
        self.assertIn("bowLongShot", CORE_SRC)
        self.assertIn("BowChargeSec", UI_SRC)
        self.assertIn("BowLongShot", UI_SRC)
        self.assertNotIn("InstaKillEnabled", UI_SRC)

    def test_bow_rotation_weaves_strongshoot_reload_and_fast_recovery(self):
        self.assertIn('action = "strongShoot"', COMBAT_SRC)
        self.assertIn('action = "reload"', COMBAT_SRC)
        self.assertIn("CombatState._bowCooldownUntil = os.clock() + 0.52", COMBAT_SRC)
        self.assertIn("if (now - last) >= cdGap then", COMBAT_SRC)
        self.assertNotIn('not (cat == "Bow" and (S.farm.autoAttack or S.farm.fastM1))', COMBAT_SRC)


if __name__ == "__main__":
    unittest.main()
