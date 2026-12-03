"""Unit tests for Auto Parry marker fallback, timing controls, learned samples, and View Hitbox."""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]
ANIM_SRC = (ROOT / "src/03_parry_anim_db.lua").read_text(encoding="utf-8")
RUNTIME_SRC = (ROOT / "src/04_parry_runtime.lua").read_text(encoding="utf-8")
UI_SRC = (ROOT / "src/10_ui_builder.lua").read_text(encoding="utf-8")


class ParrySystemTests(unittest.TestCase):
    def test_strike_markers_and_learned_median_exist(self):
        for marker in ("Spray", "Throw", "Roar", "impact"):
            self.assertIn(f"{marker} = true", ANIM_SRC)
        self.assertIn("function PE.getLearnedMedian", ANIM_SRC)
        self.assertIn("BOSS_TIMING_OVERRIDES", ANIM_SRC)
        for boss_id in ("90210047418922", "105560929899188", "91319999919787"):
            self.assertIn(boss_id, ANIM_SRC)
        self.assertIn("getBossOverrideHits", ANIM_SRC)
        self.assertIn("getBossOverrideHits", RUNTIME_SRC)
        self.assertIn("HerdCall", ANIM_SRC)
        self.assertIn("PE.passiveIds", RUNTIME_SRC)
        self.assertIn("Enum.AnimationPriority.Core", RUNTIME_SRC)

    def test_runtime_handles_marker_values_learned_fallback_and_visualizer(self):
        self.assertIn("local function parseStrikeValue", RUNTIME_SRC)
        self.assertIn("local function enqueueFallback", RUNTIME_SRC)
        self.assertIn("PE.getLearnedMedian", RUNTIME_SRC)
        self.assertIn("renderHitboxVisualizer", RUNTIME_SRC)
        self.assertIn("PE.clearHitboxViz", RUNTIME_SRC)
        self.assertIn("FluffyHitboxViz", RUNTIME_SRC)
        self.assertIn("S.parry.hitboxCheck == false", RUNTIME_SRC)

    def test_ui_exposes_view_hitbox_and_timing_sliders(self):
        for cid in ("ParryVisualizer", "ParryTimingOffset", "ParryLeadMs", "ParryHoldMs", "ParryHitboxPad"):
            self.assertIn(cid, UI_SRC)


if __name__ == "__main__":
    unittest.main()
