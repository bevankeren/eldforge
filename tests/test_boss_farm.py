"""Verify Bosses Only target filtering and Boss route cycling."""
from pathlib import Path
import unittest
from lupa import LuaRuntime

ROOT = Path(__file__).resolve().parents[1]
CORE = (ROOT / "src/01_core_state.lua").read_text(encoding="utf-8")
FARM = (ROOT / "src/02_combat_farm.lua").read_text(encoding="utf-8")

IDENTITY = CORE.split("-- Exact species identity", 1)[1].split("\n", 1)[1].split("-- END EXACT MOB IDENTITY", 1)[0]
PICK = FARM[FARM.index("    local function pickFarmTarget()") : FARM.index("    local function computeFarmTargetCF(")]
MOB_LOOP = FARM[FARM.index("    -- Main Mob & Boss Farm Loop") : FARM.index("    -- ========================================================================\n    -- INSTAKILL")]

SETUP = r"""
ELD = {
    MOB_NAMES = { "Bear", "Deer", "Werebear", "Dragon" },
    BOSSES = {
        { id = "Deer", name = "Stag King", x = 1050, z = 120 },
        { id = "Werebear", name = "Werebear (WB)", x = 1915, z = 1475 },
        { id = "Dragon", name = "Magma Dragon (WB)", x = -420, z = 850 },
    },
}
S = {
    farm = { enabled = true, mode = "Bosses Only", scanRange = 900, bossRoute = false, bossTargets = {}, fastM1 = false },
    quests = { autoStoryQuest = false },
}
CombatState = { playerGuardPaused = false }
EldforgeHub = { Combat = CombatState }
function EldforgeHub.findGroundY(x, z) return 42 end
CFrame = { new = function(x, y, z) return { x = x, y = y, z = z } end }
task = { wait = function() end }
math.clamp = function(v, lo, hi) return math.max(lo, math.min(hi, v)) end

travels = {}
candidates = {}
local loops = {}
function spawnLoop(name, fn) loops[name] = fn end
function getHRP() return { Position = {} } end
function getAllMobs() return candidates end
function getModelPos(m) return setmetatable({}, { __sub = function() return { Magnitude = m.distance } end }) end
function getMobHP() return 100, 100 end
function getMobZoneName() return "Fangwood" end
function isLocalAlive() return true end
function maybeSkyHeal() return false end
function clearCombatHold() CombatState.holdTarget = nil end
function stepCombatAgainst(m) CombatState.currentTarget = m end
function moveToCFrame(cf) table.insert(travels, { x = cf.x, y = cf.y, z = cf.z }) end
function isBossModel(m) return m:GetAttribute("MobBoss") == true end
function mob(name, attrs, distance)
    local m = { Name = name, attrs = attrs or {}, distance = distance or 10 }
    function m:GetAttribute(k) return self.attrs[k] end
    return m
end
"""


class BossFarmTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute(
            SETUP
            + IDENTITY
            + "\n"
            + PICK
            + "\n"
            + MOB_LOOP
            + "\nTEST = { pick = pickFarmTarget, step = loops.MobFarm }"
        )

    def test_bosses_only_with_empty_targets_allows_any_boss(self):
        self.lua.execute(
            """
            local regular = mob("Bear_1", { MobType = "Bear" }, 2)
            local boss = mob("Werebear_1", { MobType = "Werebear", MobBoss = true }, 50)
            candidates = { regular, boss }
            assert(TEST.pick() == boss)
            """
        )

    def test_bosses_only_filters_by_selected_boss_targets(self):
        self.lua.execute(
            """
            S.farm.bossTargets = { ["Stag King"] = true, ["Magma Dragon (WB)"] = true }
            local unselected = mob("Werebear_1", { MobType = "Werebear", MobBoss = true }, 5)
            local nonBoss = mob("Deer_1", { MobType = "Deer" }, 8)
            local dragon = mob("Dragon_1", { MobType = "Dragon", AddonBossName = "Magma Dragon [LVL 50]", MobBoss = true }, 120)
            candidates = { unselected, nonBoss, dragon }
            assert(TEST.pick() == dragon)

            candidates = { unselected, nonBoss }
            assert(TEST.pick() == nil)
            """
        )

    def test_live_eligible_target_stays_selected_even_if_another_is_closer(self):
        self.lua.execute('''
S.farm.instaKill=true
local current=mob('Werebear',{MobType='Werebear',MobBoss=true},100)
local closer=mob('Dragon',{MobType='Dragon',MobBoss=true},1)
CombatState.currentTarget=current;candidates={closer,current}
assert(TEST.pick()==current)
S.farm.bossTargets={['Magma Dragon']=true}
assert(TEST.pick()==closer)
candidates={};assert(TEST.pick()==nil)
''')

    def test_boss_route_cycles_through_selected_bosses(self):
        self.lua.execute(
            """
            S.farm.bossRoute = true
            S.farm.bossTargets = { ["Stag King"] = true, ["Magma Dragon (WB)"] = true }
            candidates = {}
            TEST.step()
            TEST.step()
            TEST.step()
            assert(#travels == 3)
            assert(travels[1].x == 1050 and travels[1].z == 120)
            assert(travels[2].x == -420 and travels[2].z == 850)
            assert(travels[3].x == 1050 and travels[3].z == 120)
            """
        )

    def test_missing_specific_mob_patrols_without_changing_selection(self):
        self.lua.execute('''
S.farm.mode='Specific Mob';S.farm.specificMob='Mosquito';candidates={}
local calls=0
EldforgeHub.patrolMissingMob=function(name,fallback,zone,instant)
 calls=calls+1;assert(name=='Mosquito' and fallback==nil and zone==nil and instant==false)
 assert(CombatState.approachActive);return true
end
TEST.step();assert(calls==1 and S.farm.specificMob=='Mosquito' and not CombatState.approachActive)
''')

    def test_present_specific_mob_is_attacked_without_patrol(self):
        self.lua.execute('''
S.farm.mode='Specific Mob';S.farm.specificMob='Bear'
local bear=mob('Bear',{MobType='Bear'},10);candidates={bear}
EldforgeHub.patrolMissingMob=function()error('must not patrol with target present')end
TEST.step();assert(CombatState.currentTarget==bear)
''')

    def test_missing_route_and_empty_selection_do_not_fake_travel(self):
        self.lua.execute('''
S.farm.mode='Specific Mob';S.farm.specificMob='Unknown';candidates={}
EldforgeHub.patrolMissingMob=function()return false end
TEST.step();assert(CombatState.currentTargetName=='No spawn route: Unknown')
S.farm.specificMob='';TEST.step();assert(CombatState.currentTargetName=='Select a specific mob')
''')

    def test_paused_or_disabled_farm_does_not_start_specific_patrol(self):
        self.lua.execute('''
S.farm.mode='Specific Mob';S.farm.specificMob='Bear';candidates={}
EldforgeHub.patrolMissingMob=function()error('unexpected patrol')end
CombatState.playerGuardPaused=true;TEST.step()
CombatState.playerGuardPaused=false;S.farm.enabled=false;TEST.step()
''')

    def test_patrol_error_releases_approach_flag_and_propagates(self):
        self.lua.execute('''
S.farm.mode='Specific Mob';S.farm.specificMob='Bear';candidates={}
EldforgeHub.patrolMissingMob=function()error('fixture route failed')end
local ok,err=pcall(TEST.step);assert(not ok and tostring(err):find('fixture route failed'))
assert(not CombatState.approachActive)
''')


if __name__ == "__main__":
    unittest.main()
