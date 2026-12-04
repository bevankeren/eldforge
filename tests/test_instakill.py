"""Verbatim recovery-only HP zero and farm liveness; no server kill-credit claim."""
from pathlib import Path
import unittest
from lupa import LuaRuntime
ROOT=Path(__file__).resolve().parents[1]
CORE_SRC=(ROOT/'src/01_core_state.lua').read_text(encoding='utf-8')
COMBAT_SRC=(ROOT/'src/02_combat_farm.lua').read_text(encoding='utf-8')
UI_SRC=(ROOT/'src/10_ui_builder.lua').read_text(encoding='utf-8')
RECOVERY=COMBAT_SRC.split('    -- RECOVERY-GATED HP ZERO:',1)[1].split('\n',1)[1].split('    -- END RECOVERY-GATED HP ZERO',1)[0]
AUTO='    spawnLoop("InstaKill", function()'+COMBAT_SRC.split('    spawnLoop("InstaKill", function()',1)[1].split('    local FAST_BURST_SKILL_PRIORITY',1)[0]
ALIVE='local function getMobHP(mob)'+CORE_SRC.split('local function getMobHP(mob)',1)[1].split('local function isBossModel',1)[0]
HARNESS=r"""
clock=10;serverNow=1000
os.clock=function()return clock end
math.clamp=function(v,a,b)return math.max(a,math.min(b,v))end
local vm={__sub=function(a,b)return {Magnitude=math.abs(a.x-b.x)}end}
function vec(x)return setmetatable({x=x},vm)end
function signal()
 local s={listeners={}}
 function s:Connect(fn)
  local c={active=true};function c:Disconnect()self.active=false end
  self.listeners[#self.listeners+1]={fn=fn,c=c};return c
 end
 function s:Fire()for _,l in ipairs(self.listeners)do if l.c.active then l.fn()end end end
 return s
end
epoch=true;alive=true;hrp={Position=vec(0)};mobs={};scans=0
folder={GetChildren=function()scans=scans+1;return mobs end}
Workspace={FindFirstChild=function()return folder end,GetServerTimeNow=function()return serverNow end}
S={farm={instaKill=true,enabled=false,instaKillRange=150,instaKillVis=false,instaKillThreshold=10,instaKillMode='Hybrid'},quests={autoStoryQuest=false}}
IKState={kills=0,attempts=0,autoTicks=0,recoveryWindows=0,recovery={},pendingHPZero={},events={},outcomes={},zeroWarnings={},skippedLocalZero=0,deathSignals=0,rewardSignals=0,unverified=0}
CombatState={}
stats={XP=100,Level=1}
EldforgeHub={InstaKill=IKState,regConn=function(c)return c end,getStatVal=function(k)return stats[k]end,QuestsState={storyDoneCount=0,guildDone=0}}
RunService={Heartbeat=signal()}
Players={GetPlayerFromCharacter=function(_,m)return m.player end}
function isAliveEpoch()return epoch end
function isLocalAlive()return alive end
function getHRP()return hrp end
function getModelPos(m)return m.pos end
function getMobOwnerPart(m)
 return {Position={Y=m.poseY or 0},CFrame={UpVector={Y=m.poseUp or 1}}}
end
function getAllMobs()return mobs end
function matchesMobType(m,w)return (m:GetAttribute('MobType')or m.Name)==w end
function getMobZoneName(m)return m:GetAttribute('WildZone')or ''end
function isBossModel(m)return m:GetAttribute('MobBoss')==true end
function regCleanup(fn)cleanup=fn end
function isMobOwned()error('ownership must not gate payload')end
function newMob(x,hp)
 local h={_hp=hp,MaxHealth=100,state='Running',StateChanged=signal(),writes=0}
 function h:GetState()return {Name=self.state}end
 setmetatable(h,{__index=function(t,k)if k=='Health'then return t._hp end end,
 __newindex=function(t,k,v)if k=='Health'then
  if t.reject then error('rejected HP write')end
  t.writes=t.writes+1;t._hp=v
  if t.deathEvent and v==0 then t.state='Dead';t.StateChanged:Fire()end
 else rawset(t,k,v)end end})
 local m={Name='Fixture',Parent=folder,pos=vec(x),attrs={},hum=h,signals={}}
 function m:IsA(c)return c=='Model'end
 function m:GetAttribute(k)return self.attrs[k]end
 function m:FindFirstChildOfClass()return self.hum end
 function m:GetAttributeChangedSignal(k)self.signals[k]=self.signals[k]or signal();return self.signals[k]end
 function m:set(k,v)self.attrs[k]=v;if self.signals[k]then self.signals[k]:Fire()end end
 return m
end
function state(m,name)m.hum.state=name;m.hum.StateChanged:Fire()end
function knock(m)m:set('SE_Stun',1)end
function recover(m)m:set('SE_Stun',0)end
ikHighlights={}
function clearIKHighlights()ikHighlights={}end
function spawnLoop(_,fn)autoTick=fn end
task={wait=function(sec)lastWait=sec end}
"""

class RecoveryInstaKillTests(unittest.TestCase):
    def setUp(self):
        self.lua=LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute(HARNESS+RECOVERY+AUTO+ALIVE+'; testAlive=isMobAlive')

    def check(self,s):self.lua.execute(s)

    def test_standing_never_writes_even_with_full_hp_and_auto_on(self):
        self.check('m=newMob(5,100);mobs={m};for i=1,20 do autoTick();clock=clock+.05 end;assert(m.hum.Health==100 and IKState.attempts==0)')

    def test_initial_getting_up_without_prior_knock_is_not_a_trigger(self):
        self.check('m=newMob(5,100);m.hum.state="GettingUp";mobs={m};autoTick();autoTick();assert(IKState.attempts==0)')

    def test_stun_arms_without_writes_and_release_triggers_event(self):
        self.check('m=newMob(5,100);mobs={m};autoTick();knock(m);autoTick();assert(IKState.attempts==0 and m.hum.Health==100);recover(m);assert(IKState.attempts==1 and m.hum.Health==0 and IKState.recoveryWindows==1)')

    def test_getting_up_edge_after_physics_triggers(self):
        self.check('m=newMob(5,100);mobs={m};autoTick();state(m,"Physics");assert(IKState.attempts==0);state(m,"GettingUp");assert(IKState.attempts==1)')

    def test_ragdoll_release_triggers(self):
        self.check('m=newMob(5,100);mobs={m};autoTick();m:set("Ragdoll",true);assert(IKState.attempts==0);m:set("Ragdoll",false);assert(IKState.attempts==1)')

    def test_quad_stun_uses_server_epoch_for_release(self):
        self.check('m=newMob(5,100);mobs={m};m.attrs.QA_StunUntil=1001;autoTick();assert(IKState.attempts==0);serverNow=1001.01;clock=11.01;autoTick();assert(IKState.attempts==1)')

    def test_burst_is_limited_to_ten_and_does_not_repeat_after_window(self):
        self.check('m=newMob(5,100);mobs={m};autoTick();knock(m);recover(m);for i=1,9 do m.hum.Health=100;clock=10+i*.061;RunService.Heartbeat:Fire() end;assert(IKState.attempts==10);clock=11;autoTick();clock=12;autoTick();assert(IKState.attempts==10 and IKState.kills==0 and not IKState.lastAttemptResult.killCreditVerified)')

    def test_reknock_starts_a_new_window_only_after_new_recovery(self):
        self.check('m=newMob(5,100);mobs={m};autoTick();knock(m);recover(m);clock=11;autoTick();m.hum.Health=100;knock(m);assert(IKState.attempts==1);recover(m);assert(IKState.attempts==2 and IKState.recoveryWindows==2)')

    def test_new_knock_inside_burst_cancels_writes_until_next_recovery(self):
        self.check('m=newMob(5,100);mobs={m};autoTick();knock(m);recover(m);clock=10.07;knock(m);autoTick();assert(IKState.attempts==1);m.hum.Health=100;recover(m);assert(IKState.attempts==2 and IKState.recoveryWindows==2)')

    def test_lift_starts_burst_while_stun_is_still_active(self):
        self.check('''
m=newMob(5,100);mobs={m};autoTick();knock(m)
clock=10.02;RunService.Heartbeat:Fire();clock=10.04;RunService.Heartbeat:Fire()
assert(IKState.attempts==0)
m.poseY=.13;clock=10.06;RunService.Heartbeat:Fire();assert(IKState.attempts==0)
m.poseY=.20;clock=10.08;RunService.Heartbeat:Fire()
assert(IKState.attempts==1 and m:GetAttribute('SE_Stun')==1 and m.hum.state=='Running')
assert(IKState.lastTrigger=='Early pose rise (stun still active)')
''')

    def test_straightening_starts_burst_without_waiting_for_star_clear(self):
        self.check('''
m=newMob(5,100);m.poseUp=0;mobs={m};autoTick();knock(m)
clock=10.02;RunService.Heartbeat:Fire();clock=10.04;RunService.Heartbeat:Fire()
m.poseUp=.40;clock=10.06;RunService.Heartbeat:Fire()
m.poseUp=.55;clock=10.08;RunService.Heartbeat:Fire()
assert(IKState.attempts==1 and m:GetAttribute('SE_Stun')==1)
''')

    def test_motion_without_knock_or_without_settling_does_not_trigger(self):
        self.check('''
m=newMob(5,100);mobs={m};autoTick()
for i=1,5 do clock=10+i*.02;m.poseY=i*.2;autoTick()end
assert(IKState.attempts==0)
knock(m)
for i=6,12 do clock=10+i*.02;m.poseY=i*.2;RunService.Heartbeat:Fire()end
assert(IKState.attempts==0)
''')

    def test_ragdoll_release_and_gettingup_do_not_wait_for_stun_clear(self):
        self.check('''
m=newMob(5,100);mobs={m};autoTick();knock(m);m:set('Ragdoll',true)
m:set('Ragdoll',false);assert(IKState.attempts==1 and m:GetAttribute('SE_Stun')==1)
EldforgeHub.resetInstaKillRecovery();m.hum.Health=100;autoTick();state(m,'GettingUp')
assert(IKState.attempts==2 and m:GetAttribute('SE_Stun')==1)
''')

    def test_burst_covers_later_click_but_stops_at_deadline(self):
        self.check('m=newMob(5,100);mobs={m};autoTick();knock(m);recover(m);m.hum.Health=100;clock=10.30;RunService.Heartbeat:Fire();assert(IKState.attempts==2);m.hum.Health=100;clock=10.651;RunService.Heartbeat:Fire();assert(IKState.attempts==2)')

    def test_duplicate_same_frame_callbacks_do_not_fake_rising_samples(self):
        self.check('''
m=newMob(5,100);mobs={m};autoTick();knock(m)
clock=10.02;RunService.Heartbeat:Fire();clock=10.04;RunService.Heartbeat:Fire()
m.poseY=.2;clock=10.06;RunService.Heartbeat:Fire()
for i=1,10 do RunService.Heartbeat:Fire()end
assert(IKState.attempts==0)
''')

    def test_farming_only_processes_current_target(self):
        self.check('m=newMob(5,100);n=newMob(6,100);mobs={m,n};S.farm.enabled=true;CombatState.currentTarget=m;autoTick();knock(n);recover(n);assert(IKState.attempts==0);knock(m);recover(m);assert(IKState.attempts==1 and n.hum.Health==100)')

    def test_farm_with_no_current_target_never_kills_others(self):
        self.check('m=newMob(5,100);mobs={m};S.farm.enabled=true;autoTick();knock(m);recover(m);assert(IKState.attempts==0)')

    def test_losing_farm_target_cannot_fall_back_to_old_ik_lease(self):
        self.check('m=newMob(5,100);mobs={m};S.farm.enabled=true;CombatState.currentTarget=m;autoTick();knock(m);CombatState.currentTarget=nil;recover(m);assert(IKState.attempts==0 and m.hum.Health==100 and IKState.activeTarget==nil)')

    def test_own_hp_zero_does_not_mean_dead_to_farm(self):
        self.check('m=newMob(5,100);mobs={m};autoTick();knock(m);recover(m);assert(m.hum.Health==0 and testAlive(m))')

    def test_confirmed_death_and_removal_override_pending_write(self):
        self.check('m=newMob(5,100);mobs={m};autoTick();knock(m);recover(m);m.attrs.Died=true;assert(not testAlive(m));m.attrs.Died=nil;m.attrs.AddonBossDead=true;assert(not testAlive(m));m.attrs.AddonBossDead=nil;m.attrs.AddonHP=0;m.attrs.AddonMaxHP=100;assert(not testAlive(m));m.attrs.AddonHP=nil;m.Parent=nil;assert(not testAlive(m))')

    def test_unrelated_zero_hp_and_replaced_humanoid_are_not_masked(self):
        self.check('m=newMob(5,0);assert(not testAlive(m));m=newMob(5,100);mobs={m};autoTick();knock(m);recover(m);m.hum=newMob(1,0).hum;assert(not testAlive(m) and IKState.pendingHPZero[m]==nil)')

    def test_error_rolls_back_pending_and_does_not_claim_write(self):
        self.check('m=newMob(5,100);m.hum.reject=true;mobs={m};autoTick();knock(m);recover(m);assert(IKState.attempts==1 and IKState.lastAttemptResult.errors==1 and IKState.lastAttemptResult.written==0 and IKState.pendingHPZero[m]==nil and m.hum.Health==100)')

    def test_local_death_event_does_not_reenter_write_or_drop_liveness(self):
        self.check('m=newMob(5,100);m.hum.deathEvent=true;mobs={m};autoTick();knock(m);recover(m);assert(m.hum.writes==1 and testAlive(m) and IKState.attempts==1)')

    def test_toggle_off_clears_observers_and_cancels_window(self):
        self.check('m=newMob(5,100);mobs={m};autoTick();knock(m);S.farm.instaKill=false;autoTick();recover(m);assert(IKState.attempts==0 and next(IKState.recovery)==nil and lastWait==.05)')

    def test_inactive_or_dead_local_character_never_writes(self):
        self.check('m=newMob(5,100);mobs={m};epoch=false;autoTick();assert(IKState.attempts==0);epoch=true;alive=false;autoTick();assert(IKState.attempts==0 and scans==0)')

    def test_filters_players_pets_friendly_and_range(self):
        self.check('a=newMob(5,100);a.player=true;b=newMob(5,100);b.attrs.PetOwner=1;c=newMob(5,100);c.attrs.AddonHPFriendly=true;d=newMob(151,100);mobs={a,b,c,d};autoTick();for _,m in ipairs(mobs)do knock(m);recover(m);assert(m.hum.Health==100)end;assert(IKState.attempts==0)')

    def test_two_recovering_mobs_do_not_both_get_written(self):
        self.check('a=newMob(5,100);b=newMob(6,100);mobs={a,b};autoTick();knock(a);knock(b);recover(a);recover(b);assert(a.hum.Health==0 and b.hum.Health==100 and IKState.attempts==1 and IKState.activeTarget==a)')

    def test_zero_hp_before_tracking_is_skipped_without_restoration(self):
        self.check('a=newMob(5,0);b=newMob(6,100);mobs={a,b};autoTick();knock(a);recover(a);autoTick();assert(a.hum.Health==0 and a.hum.writes==0 and IKState.activeTarget==b and IKState.skippedLocalZero==1 and IKState.pendingHPZero[a]==nil)')

    def test_already_zero_after_our_attempt_is_not_rewritten(self):
        self.check('m=newMob(5,100);mobs={m};autoTick();knock(m);recover(m);for i=1,12 do clock=10+i*.05;RunService.Heartbeat:Fire()end;assert(m.hum.writes==1 and IKState.attempts==1 and m.hum.Health==0)')

    def test_selected_species_is_respected_even_when_farm_is_off(self):
        self.check('S.farm.mode="Specific Mob";S.farm.specificMob="Lizard";a=newMob(1,100);a.attrs.MobType="Mosquito";b=newMob(10,100);b.attrs.MobType="Lizard";mobs={a,b};autoTick();assert(IKState.activeTarget==b);knock(a);recover(a);knock(b);recover(b);assert(a.hum.Health==100 and b.hum.Health==0)')

    def test_external_onlymob_argument_cannot_bypass_single_target_lease(self):
        self.check('a=newMob(5,100);b=newMob(6,100);mobs={a,b};autoTick();knock(a);knock(b);r=EldforgeHub.killNearbyNPCs(b);assert(r.attempted==0 and b.hum.Health==100 and IKState.activeTarget==a)')

    def test_reward_and_death_evidence_remain_unattributed(self):
        self.check('m=newMob(5,100);mobs={m};autoTick();knock(m);recover(m);stats.XP=109;m.attrs.Died=true;autoTick();r=EldforgeHub.getInstaKillReport();assert(r.deathSignals==1 and r.rewardSignals==1 and not r.killCreditVerified and IKState.kills==0)')

    def test_reward_alone_does_not_become_a_confirmed_kill(self):
        self.check('m=newMob(5,100);mobs={m};autoTick();knock(m);recover(m);stats.XP=109;autoTick();r=EldforgeHub.getInstaKillReport();assert(r.rewardSignals==1 and r.deathSignals==0 and not r.killCreditVerified)')

    def test_observation_continues_after_auto_toggle_off(self):
        self.check('m=newMob(5,100);mobs={m};autoTick();knock(m);recover(m);S.farm.instaKill=false;stats.XP=109;m.attrs.Died=true;autoTick();assert(IKState.rewardSignals==1 and IKState.deathSignals==1 and IKState.attempts==1)')

    def test_unverified_timeout_does_not_restore_hp_or_poison_next_mob(self):
        self.check('a=newMob(5,100);b=newMob(6,100);mobs={a,b};autoTick();knock(a);recover(a);clock=12.01;autoTick();assert(IKState.unverified==1 and a.hum.Health==0 and a.hum.writes==1 and b.hum.Health==100 and IKState.activeTarget==b)')

    def test_event_report_is_bounded_and_has_no_instance_fields(self):
        self.check('for i=1,160 do m=newMob(5,100);m.Name="Fixture"..i;mobs={m};autoTick();EldforgeHub.resetInstaKillRecovery()end;r=EldforgeHub.getInstaKillReport();assert(#r.events==128 and r.events[1].kind=="TARGET_SELECTED" and type(r.events[1].target)=="string" and not r.killCreditVerified)')

    def test_guard_pause_suppresses_attempts(self):
        self.check('m=newMob(5,100);mobs={m};CombatState.playerGuardPaused=true;autoTick();knock(m);recover(m);assert(IKState.attempts==0 and m.hum.Health==100)')

    def test_bundle_and_payload_are_exact_and_attack_path_is_decoupled(self):
        self.assertIn(RECOVERY,(ROOT/'main.lua').read_text(encoding='utf-8'))
        self.assertIn('pcall(function() hum.Health = 0 end)',RECOVERY)
        self.assertNotIn('ChangeState',RECOVERY)
        self.assertNotIn('tryInstaKill(target)',COMBAT_SRC)
        self.assertNotIn('preferOwnership',COMBAT_SRC)
        self.assertIn('Waits for an observed knock/stun then recovery.',UI_SRC)

    def test_stagger_attributes_arm_and_release_recovery(self):
        self.check('m=newMob(5,100);mobs={m};autoTick();m:set("Stagger",true);autoTick();assert(IKState.attempts==0);m:set("Stagger",false);assert(IKState.attempts==1 and m.hum.Health==0)')

    def test_simulation_radius_claim_activates_with_instakill_alone(self):
        claim_block = COMBAT_SRC.split('    local function claimSimulationRadius()', 1)[1].split('    local function tryInstaKill', 1)[0]
        self.assertIn('S.farm.instaKill or S.farm.instaKillVis', claim_block)
        self.assertNotIn('if not S.farm.instaKillVis then return end', claim_block)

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



if __name__=='__main__':unittest.main()
