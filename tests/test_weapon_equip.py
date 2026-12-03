"""Run the actual weapon equip helper with numeric skill Tools before slot E."""
from pathlib import Path
import unittest
from lupa import LuaRuntime

ROOT=Path(__file__).resolve().parents[1]
SOURCE=(ROOT/'src/02_combat_farm.lua').read_text(encoding='utf-8')
HELPER=SOURCE.split('    -- Equip the selected weapon slot',1)[1].split('\n',1)[1].split('    -- END WEAPON EQUIP HELPERS',1)[0]
POLICY=SOURCE.split('    -- AUTOMATIC SKILL POLICY',1)[1].split('    -- END AUTOMATIC SKILL POLICY',1)[0] if '    -- AUTOMATIC SKILL POLICY' in SOURCE else ''
MOCK=r'''
world={time=0,selected='copper_sword',tools={},calls=0,auto=true}
local function container(name)
 local c={Name=name}
 function c:GetChildren()local out={};for _,t in ipairs(world.tools)do if t.Parent==self then out[#out+1]=t end end;return out end
 return c
end
world.char=container('Character');world.backpack=container('Backpack')
function add(uid,key,instant,parent)
 local t={Name=uid,attrs={uid=uid,keybind=key,activateWithoutEquip=instant},Parent=parent or world.backpack}
 function t:IsA(kind)return kind=='Tool'end
 function t:GetAttribute(k)return self.attrs[k]end
 world.tools[#world.tools+1]=t;return t
end
function equip(_,tool)
 world.calls=world.calls+1;world.lastTool=tool
 if world.fail then error('equip rejected')end
 if world.pending then return end
 for _,t in ipairs(world.tools)do if t.Parent==world.char then t.Parent=world.backpack end end
 tool.Parent=world.char
end
world.hum={EquipTool=equip}
LocalPlayer={GetAttribute=function(_,k)if k=='EqWeapon'then return world.selected end end,
 FindFirstChildOfClass=function(_,k)if k=='Backpack'then return world.backpack end end}
function getChar()return world.char end
function getHum()return world.hum end
function getToolManager()if world.noManager then return nil end;return {equipTool=equip}end
local os={clock=function()return world.time end}
S={farm={autoEquip=true}}
EldforgeHub={}
ReplicatedStorage={Modules={Shared={Data={GameData={}}}}}
local items={copper_sword={Metadata={keybind='E',activateWithoutEquip=false}},battleaxe={Metadata={keybind='E',activateWithoutEquip=false}},other_sword={Metadata={keybind='E',activateWithoutEquip=false}}}
local skills={cleave={},threefold_slash={},leap_smash={}}
function require()return {func={get=function(uid)return items[uid]end,getSkillData=function(uid)return skills[uid]end}}end
'''

class WeaponEquipTests(unittest.TestCase):
    def setUp(self):
        self.lua=LuaRuntime(unpack_returned_tuples=True)
        self.ensure=self.lua.execute(MOCK+HELPER+'\nreturn ensureWeaponEquipped')
        self.g=self.lua.globals()

    def run_lua(self,code):return self.lua.execute(code)

    def test_numeric_skills_before_weapon_never_selected(self):
        self.run_lua("add('cleave',2,true);add('leap_smash',3,true);sword=add('copper_sword','E',false)")
        self.assertEqual(self.ensure(),(True,'copper_sword'))
        self.run_lua("assert(world.lastTool==sword);assert(EldforgeHub.WeaponEquipStatus.keybind=='E')")

    def test_held_skill_does_not_count_as_equipped_weapon(self):
        self.run_lua("skill=add('threefold_slash',1,true,world.char);sword=add('copper_sword','E',false)")
        self.assertEqual(self.ensure(),(True,'copper_sword'))
        self.run_lua('assert(skill.Parent==world.backpack and sword.Parent==world.char)')

    def test_weapon_already_out_is_not_toggled_or_reequipped(self):
        self.run_lua("add('copper_sword','E',false,world.char)")
        for _ in range(10):self.assertEqual(self.ensure(),(True,'copper_sword'))
        self.assertEqual(self.g.world.calls,0)

    def test_selected_uid_wins_over_other_weapon(self):
        self.run_lua("add('other_sword','E',false,world.char);sword=add('copper_sword','R',false)")
        self.assertEqual(self.ensure(),(True,'copper_sword'))
        self.assertEqual(self.g.EldforgeHub.WeaponEquipStatus.keybind,'R')

    def test_combat_battleaxe_is_not_rejected_by_name_substring(self):
        self.run_lua("world.selected='battleaxe';add('battleaxe','E',false)")
        self.assertEqual(self.ensure(),(True,'battleaxe'))

    def test_missing_weapon_waits_without_equipping_a_skill(self):
        self.run_lua("add('cleave',2,true);add('threefold_slash',1,true)")
        self.assertFalse(self.ensure())
        self.assertEqual(self.g.world.calls,0)
        self.assertEqual(self.g.EldforgeHub.WeaponEquipStatus.state,'WAITING_TOOL')

    def test_skill_data_rejects_missing_activation_flag(self):
        self.run_lua("world.selected='cleave';add('cleave','E',nil)")
        self.assertFalse(self.ensure())
        self.assertEqual(self.g.world.calls,0)

    def test_no_selected_uid_uses_weapon_slot_not_numeric_slot(self):
        self.run_lua("world.selected=nil;add('threefold_slash',1,true);add('copper_sword','E',false)")
        self.assertEqual(self.ensure(),(True,'copper_sword'))

    def test_unarmed_fallback_is_preserved(self):
        self.run_lua("world.selected='brawler'")
        self.assertEqual(self.ensure(),(True,'brawler'))

    def test_auto_equip_off_does_not_block_a_manually_held_weapon(self):
        self.run_lua("S.farm.autoEquip=false;add('copper_sword','E',false,world.char)")
        self.assertEqual(self.ensure(),(True,'copper_sword'))

    def test_auto_equip_off_never_switches_skills(self):
        self.run_lua("S.farm.autoEquip=false;add('threefold_slash',1,true,world.char);add('copper_sword','E',false)")
        self.assertFalse(self.ensure())
        self.assertEqual(self.g.world.calls,0)

    def test_pending_equip_is_not_success_and_retries_are_throttled(self):
        self.run_lua("world.pending=true;sword=add('copper_sword','E',false)")
        self.assertFalse(self.ensure())
        self.g.world.time=.5
        self.assertFalse(self.ensure())
        self.assertEqual(self.g.world.calls,1)
        self.g.world.time=1.3
        self.assertFalse(self.ensure())
        self.assertEqual(self.g.world.calls,2)
        self.run_lua('sword.Parent=world.char')
        self.assertEqual(self.ensure(),(True,'copper_sword'))

    def test_manager_failure_cannot_be_reported_as_ready(self):
        self.run_lua("world.fail=true;add('copper_sword','E',false)")
        self.assertFalse(self.ensure())
        self.assertEqual(self.g.EldforgeHub.WeaponEquipStatus.state,'ERROR')

    def test_native_equip_fallback(self):
        self.run_lua("world.noManager=true;add('copper_sword','E',false)")
        self.assertEqual(self.ensure(),(True,'copper_sword'))

    def test_new_character_resets_pending_retry_window(self):
        self.run_lua("world.pending=true;add('copper_sword','E',false)")
        self.ensure()
        self.run_lua('world.char={GetChildren=function()return {}end};world.pending=false')
        self.assertEqual(self.ensure(),(True,'copper_sword'))
        self.assertEqual(self.g.world.calls,2)

    def test_both_rotation_paths_wait_for_verified_uid(self):
        normal=SOURCE.split('    local function fireCombatRotation(target)',1)[1].split('-- 1. Primary Attack',1)[0]
        burst=SOURCE.split('    local function burstAttackTarget(target)',1)[1].split('local skills =',1)[0]
        for text in (normal,burst):
            self.assertIn('local ready, uid = ensureWeaponEquipped()',text)
            self.assertIn('if not ready then return',text)
            self.assertNotIn('getEquippedToolInfo()',text)

    def run_rotation(self,burst,ready,skill_ids=None,auto_skills=False,auto_attack=True):
        start='    local function '+('burstAttackTarget' if burst else 'fireCombatRotation')+'(target)'
        end='    EldforgeHub.fireCombatRotation =' if burst else '    -- Fast M1 standalone pulse'
        body=start+SOURCE.split(start,1)[1].split(end,1)[0]
        setup='''
S={farm={autoAttack=AUTO_ATTACK,fastM1=false,autoHeavy=false,autoSkills=AUTO_SKILLS,autoWeaponArt=false,autoRaceSkill=false,autoSpirit=false,bowAutoAim=false,bowChargeSec=1.4}}
CombatState={movement={blocked=false},playerGuardPaused=false,lastFastM1At=0,lastSkillCastAt={}}
math.clamp=function(v,a,b)return math.max(a,math.min(b,v))end
sent={}
function getEvents()return {Combat={Fire=function(_,p)sent[#sent+1]=p end}}end
function isLocalAlive()return true end
function isMobAlive()return true end
function getEquippedToolInfo()error('must not use skill UID getter')end
function getWeaponCategory()return 'Melee'end
function getAimCFForTarget()return {Position={}}end
function getEquippedClassSkillList()return SKILL_IDS end
function stepCombatAgainst()end
local function ensureWeaponEquipped()return READY,'iron_sword'end
local FAST_BURST_SKILL_PRIORITY={cleave=1}
local os={clock=function()return 10 end}
EldforgeHub={}
'''.replace('READY','true' if ready else 'false').replace('AUTO_SKILLS','true' if auto_skills else 'false').replace('AUTO_ATTACK','true' if auto_attack else 'false').replace('SKILL_IDS','{'+','.join(repr(x) for x in (skill_ids or ['cleave']))+'}')
        fn=self.lua.execute(setup+POLICY+body+'\nreturn '+('burstAttackTarget' if burst else 'fireCombatRotation'))
        fn(self.lua.table_from({'Parent':True}))
        return self.lua.globals().sent

    def test_normal_rotation_emits_weapon_uid_not_skill_uid(self):
        sent=self.run_rotation(False,True)
        self.assertEqual(len(sent),1)
        self.assertEqual(sent[1].content,'iron_sword')
        self.assertEqual(sent[1].action,'melee_attack')

    def test_normal_rotation_emits_nothing_until_weapon_ready(self):
        self.assertEqual(len(self.run_rotation(False,False)),0)

    def test_burst_rotation_keeps_weapon_uid_for_skill_cast(self):
        sent=self.run_rotation(True,True)
        self.assertEqual(len(sent),1)
        self.assertEqual(sent[1].content,'iron_sword')
        self.assertEqual(sent[1].action,'cleave')

    def test_burst_rotation_emits_nothing_until_weapon_ready(self):
        self.assertEqual(len(self.run_rotation(True,False)),0)

if __name__=='__main__':unittest.main()
