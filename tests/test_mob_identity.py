"""Run exact-species matching and both real selectors, without live remotes."""
from pathlib import Path
import unittest
from lupa import LuaRuntime

ROOT=Path(__file__).resolve().parents[1]
CORE=(ROOT/'src/01_core_state.lua').read_text(encoding='utf-8')
FARM=(ROOT/'src/02_combat_farm.lua').read_text(encoding='utf-8')
QUEST=(ROOT/'src/06_quests_activities.lua').read_text(encoding='utf-8')
IDENTITY=CORE.split('-- Exact species identity',1)[1].split('\n',1)[1].split('-- END EXACT MOB IDENTITY',1)[0]
PICK=FARM[FARM.index('    local function pickFarmTarget()'):FARM.index('    local function computeFarmTargetCF(')]
FIGHT=QUEST[QUEST.index('    local function fightMobType('):QUEST.index('    -- Collect nearest spot')]
SETUP=r'''
ELD={MOB_NAMES={'Bear','Werebear','Mutant Bear','Buffalo','Spider','Elite Spider','Ape','King Kong','Goblin Warrior'},
 BOSSES={{id='Werebear',name='Werebear (WB)'},{id='Deer',name='Stag King'},{id='Boss Goblin',name='Goblin Warlord'}}}
EldforgeHub={}
function mob(name,attrs,distance)
 local m={Name=name,attrs=attrs or {},distance=distance or 10}
 function m:GetAttribute(k)return self.attrs[k]end
 return m
end
S={farm={mode='Specific Mob',specificMob='Bear',scanRange=900,enabled=false},quests={autoStoryQuest=true}}
CombatState={}
EldforgeHub.Combat=CombatState
cleared=0;travelled=0;attacked=nil
EldforgeHub.clearCombatHold=function()cleared=cleared+1;CombatState.holdTarget=nil end
EldforgeHub.stepCombatAgainst=function(m)attacked=m end
function getHRP()return {Position={}}end
function getAllMobs()return candidates end
function getMobDisplayName(m)return m:GetAttribute('AddonBossName')or m:GetAttribute('MobType')or m.Name end
function getModelPos(m)return setmetatable({},{__sub=function()return {Magnitude=m.distance}end})end
function getMobHP()return 100,100 end
function getMobZoneName()return 'Fangwood'end
function isBossModel(m)return m:GetAttribute('MobBoss')==true end
function resolveZoneCenterForMob()return nil end
function moveToCFrame()travelled=travelled+1 end
EldforgeHub.moveToCFrame=moveToCFrame
'''

class MobIdentityTests(unittest.TestCase):
    def setUp(self):
        self.lua=LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute(SETUP+IDENTITY+'\nEldforgeHub.matchesMobType=matchesMobType\n'+PICK+FIGHT+'\nTEST={match=matchesMobType,pick=pickFarmTarget,fight=fightMobType}')

    def check(self,code):self.lua.execute(code)

    def test_bear_does_not_match_werebear_or_mutant(self):
        self.check("assert(not TEST.match(mob('Werebear_12',{MobType='Werebear'}),'Bear'));assert(not TEST.match(mob('Mutant Bear_13',{MobType='Mutant Bear'}),'Bear'))")

    def test_boss_level_annotation_stays_its_own_species(self):
        self.check("local m=mob('Werebear_14293',{MobType='Werebear',AddonBossName='Werebear [LVL 50]'});assert(TEST.match(m,'Were Bear'));assert(not TEST.match(m,'Bear'));assert(TEST.match(m,'Werebear (WB)'))")

    def test_boss_name_vetoes_generic_family_and_plate(self):
        self.check("assert(not TEST.match(mob('Bear_12',{MobType='Bear',PlateName='Bear',AddonBossName='Werebear [LVL 50]'}),'Bear'))")

    def test_stag_alias_is_explicit_not_substring(self):
        self.check("assert(TEST.match(mob('Deer_4',{MobType='Deer'}),'Stag King'));assert(TEST.match(mob('Deer_4',{AddonBossName='Stag King [Lv. 10]'}),'Deer'))")

    def test_spawn_suffix_only_removed_from_model_fallback(self):
        self.check("assert(TEST.match(mob('Bear_14625',{}),'Bear'));assert(not TEST.match(mob('BearTrap_12',{}),'Bear'))")

    def test_identity_does_not_trust_a_misleading_plate(self):
        self.check("assert(not TEST.match(mob('Npc_1',{MobType='Werebear',PlateName='Bear'}),'Bear'))")

    def test_authoritative_species_beats_cosmetic_model_name(self):
        self.check("assert(TEST.match(mob('King Kong_1',{MobType='Ape'}),'Ape'));assert(not TEST.match(mob('Bear_1',{MobType='Werebear'}),'Bear'))")

    def test_mutant_cannot_be_canonicalized_to_regular_bear(self):
        self.check("assert(TEST.match(mob('Mutant Bear_1',{MobType='Mutant Bear'}),'mutant_bear'));assert(not TEST.match(mob('Mutant Bear_1',{MobType='Mutant Bear'}),'Bear'))")

    def test_other_prefix_species_remain_distinct(self):
        self.check("assert(not TEST.match(mob('Elite Spider_1',{MobType='Elite Spider'}),'Spider'));assert(not TEST.match(mob('Goblin Warrior_2',{MobType='Goblin Warrior'}),'Goblin'))")

    def test_pets_friendly_and_blank_targets_never_match(self):
        self.check("assert(not TEST.match(mob('Bear',{MobType='Bear',PetOwner=42}),'Bear'));assert(not TEST.match(mob('Bear',{MobType='Bear',AddonHPFriendly=true}),'Bear'));assert(not TEST.match(mob('Bear',{}),''))")

    def test_quest_picks_farther_regular_bear_over_near_werebear(self):
        self.check("were=mob('Werebear_1',{MobType='Werebear',AddonBossName='Werebear [LVL 50]'},5);bear=mob('Bear_2',{MobType='Bear'},100);candidates={were,bear};assert(TEST.fight('Bear'));assert(attacked==bear)")

    def test_quest_does_not_attack_when_only_werebear_exists(self):
        self.check("candidates={mob('Werebear_1',{MobType='Werebear'},1)};assert(not TEST.fight('Bear'));assert(attacked==nil)")

    def test_quest_drops_stale_wrong_hold_target(self):
        self.check("CombatState.holdTarget=mob('Werebear',{MobType='Werebear'});CombatState.currentTarget=CombatState.holdTarget;candidates={};TEST.fight('Bear');assert(cleared>=1 and CombatState.holdTarget==nil and CombatState.currentTarget==nil)")

    def test_specific_farm_cannot_select_wrong_bear(self):
        self.check("were=mob('Werebear',{MobType='Werebear'},1);bear=mob('Bear',{MobType='Bear'},100);candidates={were,bear};assert(TEST.pick()==bear);candidates={were};assert(TEST.pick()==nil)")

    def test_guild_hunt_uses_same_exact_filter(self):
        self.check("S.farm.mode='Guild Hunt / Bounty';CombatState.activeHuntMob='Bear';were=mob('Werebear',{MobType='Werebear'},1);bear=mob('Bear',{MobType='Bear'},100);candidates={were,bear};assert(TEST.pick()==bear)")

    def test_werebear_still_selectable_when_explicitly_requested(self):
        self.check("S.farm.specificMob='Werebear';were=mob('Werebear',{MobType='Werebear',AddonBossName='Werebear [LVL 50]'},100);candidates={mob('Bear',{MobType='Bear'},1),were};assert(TEST.pick()==were)")

if __name__=='__main__':unittest.main()
