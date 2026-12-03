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

if __name__=='__main__':unittest.main()
