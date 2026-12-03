"""Verbatim bridge tests; no live movement or game remotes."""
from pathlib import Path
import unittest
from lupa import LuaRuntime

SOURCE = (Path(__file__).resolve().parents[1] / "src" / "08_player_esp_safety.lua").read_text(encoding="utf-8")
START = "    local function updateSnapbackPhysicsBridge()"
BRIDGE = START + SOURCE.split(START, 1)[1].split("    -- END SNAPBACK PHYSICS BRIDGE FUNCTION", 1)[0]

HARNESS = r'''
world={alive=true,localAlive=true,glide=false,calls={}}
S={farm={enabled=true,movementGuard=true},quests={autoStoryQuest=false},player={flyEnabled=false}}
EldforgeHub={Combat={movement={blocked=false},holdTarget={},playerGuardPaused=false}}
_G.__BeverlyMovementReportStats={}
function isAliveEpoch()return world.alive end
function isLocalAlive()return world.localAlive end
function isMoveActive()return world.glide end
function setPhysicsHold(owner,on)world.calls[#world.calls+1]={kind="physics",owner=owner,on=on}end
function setNoclipOwner(owner,on)world.calls[#world.calls+1]={kind="noclip",owner=owner,on=on}end
'''

class SnapbackPhysicsBridgeTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.update = self.lua.execute(HARNESS + BRIDGE + "\nreturn updateSnapbackPhysicsBridge")
        self.g = self.lua.globals()

    def active(self):
        self.update()
        calls = list(self.g.world.calls.values())[-2:]
        self.assertEqual([c.owner for c in calls], ["SnapbackGuard", "SnapbackGuard"])
        self.assertEqual([c.kind for c in calls], ["physics", "noclip"])
        return all(c.on for c in calls)

    def test_targeted_farm_uses_only_own_owners(self):
        self.assertTrue(self.active())
        self.assertTrue(self.g.S.farm.enabled)

    def test_stop_releases_bridge(self):
        self.g.S.farm.enabled = False
        self.assertFalse(self.active())

    def test_missing_target_does_not_change_normal_physics(self):
        self.g.EldforgeHub.Combat.holdTarget = None
        self.assertFalse(self.active())

    def test_quest_writer_is_supported(self):
        self.g.S.farm.enabled = False
        self.g.S.quests.autoStoryQuest = True
        self.assertTrue(self.active())

    def test_flight_owner_is_not_overridden(self):
        self.g.S.player.flyEnabled = True
        self.assertFalse(self.active())

    def test_glide_owner_is_not_overridden(self):
        self.g.world.glide = True
        self.assertFalse(self.active())

    def test_dead_character_releases_bridge(self):
        self.g.world.localAlive = False
        self.assertFalse(self.active())

    def test_disabled_guard_is_respected(self):
        self.g.S.farm.movementGuard = False
        self.assertFalse(self.active())

    def test_player_guard_pause_is_respected(self):
        self.g.EldforgeHub.Combat.playerGuardPaused = True
        self.assertFalse(self.active())

    def test_unload_releases_bridge(self):
        self.g.world.alive = False
        self.assertFalse(self.active())

    def test_movement_block_is_respected(self):
        self.g.EldforgeHub.Combat.movement.blocked = True
        self.assertFalse(self.active())

    def test_bridge_contains_no_position_speed_or_feature_writer(self):
        for forbidden in [".CFrame =", ".CFrame=", ".WalkSpeed", ".AssemblyLinearVelocity", "S.farm.enabled =", "S.farm.enabled="]:
            self.assertNotIn(forbidden, BRIDGE)

if __name__ == "__main__":
    unittest.main()
