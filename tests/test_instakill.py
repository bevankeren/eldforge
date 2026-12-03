"""Unit tests for the Bow & Burst DPS settings (1.4s full charge + strongShoot)."""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]
CORE_SRC = (ROOT / "src/01_core_state.lua").read_text(encoding="utf-8")
COMBAT_SRC = (ROOT / "src/02_combat_farm.lua").read_text(encoding="utf-8")
UI_SRC = (ROOT / "src/10_ui_builder.lua").read_text(encoding="utf-8")


class CombatDpsTests(unittest.TestCase):
    def test_bow_charge_defaults_to_full_power_1_4s_with_long_shot(self):
        self.assertIn("bowChargeSec   = 1.40", CORE_SRC)
        self.assertNotIn("bowQuickFinish", CORE_SRC)
        self.assertIn("bowLongShot", CORE_SRC)
        self.assertIn("BowChargeSec", UI_SRC)
        self.assertIn("BowLongShot", UI_SRC)
        self.assertNotIn("InstaKillEnabled", UI_SRC)

    def test_bow_rotation_keeps_strongshoot_and_original_reload_timing(self):
        self.assertIn('action = "strongShoot"', COMBAT_SRC)
        self.assertIn("CombatState._bowCooldownUntil = os.clock() + 0.80", COMBAT_SRC)
        self.assertIn("math.max(cdGap, 1.8)", COMBAT_SRC)
        self.assertNotIn('not (cat == "Bow" and (S.farm.autoAttack or S.farm.fastM1))', COMBAT_SRC)


if __name__ == "__main__":
    unittest.main()
