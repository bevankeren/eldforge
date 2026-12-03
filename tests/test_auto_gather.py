"""Unit tests for the reworked Auto Gather 2.0 engine and moveToCFrame settle fix."""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]
CORE_SRC = (ROOT / "src/01_core_state.lua").read_text(encoding="utf-8")
GATHER_SRC = (ROOT / "src/06_quests_activities.lua").read_text(encoding="utf-8")


class AutoGatherTests(unittest.TestCase):
    def test_movetocframe_arrival_tolerance_handles_float32_micro_drift(self):
        self.assertIn("if rem<=0.25 then", CORE_SRC)
        self.assertNotIn("if rem<=0.0001 then", CORE_SRC)

    def test_auto_gather_uses_prompt_world_pos_and_tier_filtering(self):
        self.assertIn("getPromptWorldPos", GATHER_SRC)
        self.assertIn("getBestGatherToolTier", GATHER_SRC)
        self.assertIn("canGatherNode", GATHER_SRC)
        self.assertIn("gd.CanGather", GATHER_SRC)
        self.assertIn("ProfHerbalismLearned", GATHER_SRC)

    def test_auto_gather_supports_underground_physics_hold_and_stall_blacklist(self):
        self.assertIn('setPhysicsHold("Gather"', GATHER_SRC)
        self.assertIn('setNoclipOwner("Gather"', GATHER_SRC)
        self.assertIn("gatherBlacklist", GATHER_SRC)
        self.assertIn("lastDropAt", GATHER_SRC)
        self.assertIn("gatherStatus", GATHER_SRC)


    def test_auto_gather_clears_hive_bees_with_fast_burst(self):
        combat_src = (ROOT / "src/02_combat_farm.lua").read_text(encoding="utf-8")
        self.assertIn("burstAttackTarget", combat_src)
        self.assertIn("FAST_BURST_SKILL_PRIORITY", combat_src)
        self.assertIn("(S.gather and S.gather.enabled)", combat_src)
        self.assertIn("findAggressiveHiveBees", GATHER_SRC)
        self.assertIn("clearHiveBeesIfAny", GATHER_SRC)

    def test_auto_gather_splits_mine_chop_harvest_with_target_filters(self):
        self.assertIn("mineEnabled", GATHER_SRC)
        self.assertIn("chopEnabled", GATHER_SRC)
        self.assertIn("harvestEnabled", GATHER_SRC)
        self.assertIn("oreDisplayName", GATHER_SRC)
        self.assertIn("treeCategoryName", GATHER_SRC)
        self.assertIn("hasSelectedFilter", GATHER_SRC)
        self.assertIn("collectGatherTargets(true)", GATHER_SRC)
        self.assertIn("RESOURCE_ZONE_ANCHORS", GATHER_SRC)
        self.assertIn("Need Tier", GATHER_SRC)


if __name__ == "__main__":
    unittest.main()
