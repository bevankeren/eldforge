"""Exercise the real automatic rotations; no live game remotes or key hooks."""
import unittest
import test_weapon_equip as weapon_tests


class AutoSkillPolicyTests(unittest.TestCase):
    def setUp(self):
        self.h=weapon_tests.WeaponEquipTests()
        self.h.setUp()

    def predicate(self,setup='local _equipData={func={}}\n'):
        return self.h.lua.execute(setup+weapon_tests.POLICY+'\nreturn canAutoCastSkill')

    def test_leap_slash_uid_and_spelling_variants_are_blocked(self):
        allowed=self.predicate()
        for name in ('leap_slash','Leap Slash','LEAP-SLASH','leapSlash'):
            self.assertFalse(allowed(name),name)

    def test_other_skills_are_preserved_including_leap_smash(self):
        allowed=self.predicate()
        for name in ('cleave','counter','threefold_slash','leap_smash'):
            self.assertTrue(allowed(name),name)

    def test_display_name_blocks_a_different_internal_uid(self):
        allowed=self.predicate("local _equipData={func={getSkillData=function()return {Name='Leap Slash'}end}}\n")
        self.assertFalse(allowed('sword_skill_03'))

    def test_metadata_uid_is_also_checked(self):
        allowed=self.predicate("local _equipData={func={getSkillData=function()return {UID='leap_slash'}end}}\n")
        self.assertFalse(allowed('alias'))

    def test_lookup_failure_does_not_disable_unrelated_skills(self):
        allowed=self.predicate("local _equipData={func={getSkillData=function()error('not found')end}}\n")
        self.assertTrue(allowed('cleave'))

    def test_item_display_name_fallback(self):
        allowed=self.predicate("local _equipData={func={getSkillData=function()return nil end,get=function()return {DisplayName='Leap Slash'}end}}\n")
        self.assertFalse(allowed('alias'))

    def test_nested_metadata_title_and_tool_name_are_also_blocked(self):
        allowed=self.predicate("local _equipData={func={getSkillData=function()return {Metadata={Name='Leap Slash'}}end}}\n")
        self.assertFalse(allowed('alias_meta'))
        allowed2=self.predicate("local _equipData={func={}}\nadd('alias_tool',1,true).Name='Leap Slash'\n")
        self.assertFalse(allowed2('alias_tool'))

    def test_normal_auto_rotation_never_emits_leap_slash(self):
        sent=self.h.run_rotation(False,True,['leap_slash'],True,False)
        self.assertEqual(len(sent),0)

    def test_blocked_skill_does_not_stall_the_next_allowed_skill(self):
        sent=self.h.run_rotation(False,True,['leap_slash','cleave'],True,False)
        self.assertEqual(len(sent),1)
        self.assertEqual(sent[1].action,'cleave')
        self.assertIsNone(self.h.lua.globals().CombatState.lastSkillCastAt.leap_slash)

    def test_gather_burst_never_emits_leap_slash(self):
        sent=self.h.run_rotation(True,True,['leap_slash','cleave','counter'],True,False)
        self.assertEqual({sent[i].action for i in range(1,len(sent)+1)},{'cleave','counter'})

    def test_primary_attack_is_not_disabled_with_leap_slash(self):
        sent=self.h.run_rotation(False,True,['leap_slash'],True,True)
        self.assertEqual(len(sent),1)
        self.assertEqual(sent[1].action,'melee_attack')

    def test_weapon_art_cannot_bypass_the_same_policy(self):
        self.h.run_rotation(False,True,['cleave'],False,False)
        body='    local function fireCombatRotation(target)'+weapon_tests.SOURCE.split('    local function fireCombatRotation(target)',1)[1].split('    -- Fast M1 standalone pulse',1)[0]
        self.h.lua.execute("""
S.farm.autoWeaponArt=true
sent={}
LocalPlayer={GetAttribute=function(_,k)if k=='WA_Uid'then return 'leap_slash'elseif k=='WA_ReadyAt'then return 0 end end}
Workspace={GetServerTimeNow=function()return 10 end}
function getAddonRemote()return {FireServer=function()error('blocked weapon art was sent')end}end
local function ensureWeaponEquipped()return true,'iron_sword'end
"""+weapon_tests.POLICY+body+"\nfireCombatRotation({Parent=true})")
        self.assertEqual(len(self.h.lua.globals().sent),0)

    def test_manual_input_and_skill_data_are_not_modified(self):
        for name in ('hookfunction','SendKeyEvent','InputBegan','UnequipTools','ActivateTool'):
            self.assertNotIn(name,weapon_tests.POLICY)


EQUIPPED_SKILL_LIST = (
    weapon_tests.SOURCE
    .split('    -- EQUIPPED SKILL LIST', 1)[1]
    .split('    -- END EQUIPPED SKILL LIST', 1)[0]
)


class EquippedSkillListTests(unittest.TestCase):
    def _build_env(self, ecs_skills, learned_skills, backpack_tools=None, char_tools=None, known_skills=None, gamedata_broken=False):
        lua = weapon_tests.LuaRuntime(unpack_returned_tuples=True)
        known = known_skills if known_skills is not None else ['crescent_wind', 'fatal_slash', 'iaido', 'tornado', 'cleave', 'leap_smash']
        lua.execute('''
local function makeVal(name, val)
    return {
        Name = name,
        Value = val,
        IsA = function(_, cls) return cls == 'ValueBase' or cls == 'StringValue' end,
    }
end
local function makeFolder(name, children)
    local f = { Name = name, _children = children or {} }
    function f:GetChildren() return self._children end
    function f:FindFirstChild(k)
        for _, c in ipairs(self._children) do
            if c.Name == k then return c end
        end
        return nil
    end
    return f
end
local function makeTool(uid, keybind, activateWithoutEquip)
    local attrs = { uid = uid, keybind = keybind, activateWithoutEquip = activateWithoutEquip }
    return {
        Name = uid,
        IsA = function(_, cls) return cls == 'Tool' end,
        GetAttribute = function(_, k) return attrs[k] end,
    }
end
_ENV_BUILD = { makeVal = makeVal, makeFolder = makeFolder, makeTool = makeTool }
''')
        g = lua.globals()
        make_val = g._ENV_BUILD.makeVal
        make_folder = g._ENV_BUILD.makeFolder
        make_tool = g._ENV_BUILD.makeTool

        eq_children = []
        if ecs_skills is not None:
            eq_children.append(make_folder('EquippedClassSkills', lua.table_from([make_val(s, s) for s in ecs_skills])))
        if learned_skills is not None:
            eq_children.append(make_folder('LearnedSkills', lua.table_from([make_val(s, s) for s in learned_skills])))
        g._test_pd = make_folder('PlayerData', lua.table_from([make_folder('Equipment', lua.table_from(eq_children))])) if (ecs_skills is not None or learned_skills is not None) else None
        g._test_bp = make_folder('Backpack', lua.table_from([make_tool(*t) for t in (backpack_tools or [])]))
        g._test_ch = make_folder('Character', lua.table_from([make_tool(*t) for t in (char_tools or [])]))
        g._test_known = lua.table_from({s: True for s in known})
        g._test_gd_broken = bool(gamedata_broken)

        lua.execute('''
function getPlayerDataFolder() return _test_pd end
function getChar() return _test_ch end
LocalPlayer = {
    FindFirstChildOfClass = function(_, cls)
        if cls == 'Backpack' then return _test_bp end
        return nil
    end
}
ReplicatedStorage = { Modules = { Shared = { Data = { GameData = {} } } } }
function require()
    if _test_gd_broken then error('GameData unavailable') end
    return {
        func = {
            getSkillData = function(uid)
                if _test_known[uid] then return { Name = uid } end
                return nil
            end
        }
    }
end
''' + EQUIPPED_SKILL_LIST + '\n_getEquippedClassSkillList = getEquippedClassSkillList\n')
        return lua

    def test_uses_only_equipped_class_skills_and_ignores_learned_skills(self):
        lua = self._build_env(
            ecs_skills=['crescent_wind', 'fatal_slash', 'iaido', 'tornado'],
            learned_skills=['tornado', 'iaido', 'leap_smash', 'cleave', 'crescent_wind', 'fatal_slash', 'threefold_slash', 'counter'],
        )
        res = lua.execute('return _getEquippedClassSkillList()')
        self.assertEqual([res[i] for i in range(1, len(res) + 1)], ['crescent_wind', 'fatal_slash', 'iaido', 'tornado'])

    def test_empty_equipped_class_skills_returns_empty_without_falling_back_to_learned(self):
        lua = self._build_env(
            ecs_skills=[],
            learned_skills=['cleave', 'leap_smash'],
            backpack_tools=[('cleave', 1, True)],
        )
        res = lua.execute('return _getEquippedClassSkillList()')
        self.assertEqual(len(res), 0)

    def test_missing_equipped_folder_falls_back_only_to_equipped_skill_tools(self):
        lua = self._build_env(
            ecs_skills=None,
            learned_skills=['cleave', 'leap_smash'],
            backpack_tools=[
                ('fatal_slash', 1, True),
                ('heal_potion', 5, True),
                ('pale_katana', 'E', False),
            ],
            char_tools=[('tornado', 2, True)],
            known_skills=['fatal_slash', 'tornado', 'cleave', 'leap_smash'],
        )
        res = lua.execute('return _getEquippedClassSkillList()')
        self.assertEqual([res[i] for i in range(1, len(res) + 1)], ['fatal_slash', 'tornado'])

    def test_missing_gamedata_fallback_checks_numeric_keybind_only(self):
        lua = self._build_env(
            ecs_skills=None,
            learned_skills=None,
            backpack_tools=[('iaido', 3, True), ('pale_katana', 'E', False)],
            gamedata_broken=True,
        )
        res = lua.execute('return _getEquippedClassSkillList()')
        self.assertEqual([res[i] for i in range(1, len(res) + 1)], ['iaido'])

    def test_source_no_longer_reads_learned_skills_or_item_catalog_in_skill_list(self):
        self.assertNotIn('LearnedSkills', EQUIPPED_SKILL_LIST)
        self.assertNotIn('getSkillCatalog', weapon_tests.SOURCE)

    def test_combat_rotations_with_real_skill_list_never_cast_unequipped_skills(self):
        lua = self._build_env(
            ecs_skills=['fatal_slash', 'tornado'],
            learned_skills=['fatal_slash', 'tornado', 'cleave', 'leap_smash', 'threefold_slash', 'counter'],
        )
        normal = (
            '    local function fireCombatRotation(target)'
            + weapon_tests.SOURCE.split('    local function fireCombatRotation(target)', 1)[1].split('    -- Fast M1 standalone pulse', 1)[0]
        )
        burst = (
            '    local function burstAttackTarget(target)'
            + weapon_tests.SOURCE.split('    local function burstAttackTarget(target)', 1)[1].split('    EldforgeHub.canAutoCastSkill =', 1)[0]
        )
        lua.execute('''
S = { farm = { autoAttack = false, fastM1 = false, autoHeavy = false, autoSkills = true, skillInterval = 0.2, autoWeaponArt = false, autoRaceSkill = false, autoSpirit = false, bowAutoAim = false, bowChargeSec = 1.4 } }
CombatState = { movement = { blocked = false }, playerGuardPaused = false, lastFastM1At = 0, lastSkillCastAt = {} }
math.clamp = function(v, a, b) return math.max(a, math.min(b, v)) end
sent = {}
function getEvents() return { Combat = { Fire = function(_, p) sent[#sent + 1] = p end } } end
function isLocalAlive() return true end
function isMobAlive() return true end
function getWeaponCategory() return 'Melee' end
function getAimCFForTarget() return { Position = {} } end
function stepCombatAgainst() end
local function ensureWeaponEquipped() return true, 'pale_katana' end
local FAST_BURST_SKILL_PRIORITY = { cleave = 1, tornado = 2, fatal_slash = 3 }
local os = { clock = function() return 10 end }
EldforgeHub = {}
local getEquippedClassSkillList = _getEquippedClassSkillList
''' + weapon_tests.POLICY + normal + '\n' + burst + '''
fireCombatRotation({ Parent = true })
CombatState.lastSkillCastAt = {}
burstAttackTarget({ Parent = true })
''')
        sent = lua.globals().sent
        actions = [sent[i].action for i in range(1, len(sent) + 1)]
        self.assertEqual(set(actions), {'fatal_slash', 'tornado'})


if __name__=='__main__':unittest.main()
