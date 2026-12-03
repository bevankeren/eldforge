"""Run verbatim combat movement snippets in Lua with deterministic Roblox mocks.

Run: python -m unittest discover -s tests -p test_combat_movement.py -v
Requires lupa. These regressions do not claim server anti-cheat compatibility.
"""
from pathlib import Path
import unittest

from lupa import LuaRuntime

ROOT = Path(__file__).resolve().parents[1]
SOURCE = (ROOT / "src" / "02_combat_farm.lua").read_text(encoding="utf-8")
CORE = (ROOT / "src" / "01_core_state.lua").read_text(encoding="utf-8")


def section(text, start, end):
    return start + text.split(start, 1)[1].split(end, 1)[0]


HARNESS = r'''
math.clamp = function(v,a,b) return math.max(a,math.min(b,v)) end
local vm = {}
function vec(x,y,z) return setmetatable({X=x,Y=y,Z=z},vm) end
vm.__add=function(a,b) return vec(a.X+b.X,a.Y+b.Y,a.Z+b.Z) end
vm.__sub=function(a,b) return vec(a.X-b.X,a.Y-b.Y,a.Z-b.Z) end
vm.__mul=function(a,b) if type(a)=='number' then a,b=b,a end return vec(a.X*b,a.Y*b,a.Z*b) end
vm.__div=function(a,b) return vec(a.X/b,a.Y/b,a.Z/b) end
vm.__index=function(a,k)
    local m=math.sqrt(a.X*a.X+a.Y*a.Y+a.Z*a.Z)
    if k=='Magnitude' then return m end
    if k=='Unit' then return m>0 and vec(a.X/m,a.Y/m,a.Z/m) or vec(0,0,0) end
end
Vector3={new=vec,zero=vec(0,0,0),yAxis=vec(0,1,0)}
local cm={}
function cf(p,l) return setmetatable({Position=p,LookVector=l or vec(0,0,-1),RightVector=vec(1,0,0),UpVector=vec(0,1,0)},cm) end
CFrame={new=function(x,y,z) return cf(type(x)=='table' and x or vec(x or 0,y or 0,z or 0)) end,
    lookAt=function(a,b) return cf(a,(b-a).Unit) end}
cm.__sub=function(a,b) return cf(a.Position-b,a.LookVector) end
cm.__mul=function(a,b) return cf(a.Position+b.Position,b.LookVector) end
writes=0; maxWrite=0
local rm={__index=function(t,k)
    if k=='CFrame' then return t._cf end
    if k=='Position' then return t._cf.Position end
end,__newindex=function(t,k,v)
    if k=='CFrame' then
        local d=(v.Position-t._cf.Position).Magnitude
        writes=writes+1;maxWrite=math.max(maxWrite,d);rawset(t,'_cf',v)
    else rawset(t,k,v) end
end}
hrp=setmetatable({_cf=CFrame.new(0,24,2.5),Parent=true},rm)
hum={Parent=true,Health=100,MaxHealth=100,PlatformStand=false}
S={farm={enabled=true,posMode='Above',dist=24,bowChargeSec=1.35,skyHeal=true,healPct=35,resumePct=80},
    quests={autoStoryQuest=false},player={flyEnabled=false,flySpeed=80},ui={safeGlide=true,glideSpeed=145}}
CombatState={playerGuardPaused=false,inSkyHeal=false}
physics={};noclip={};moving=false;alive=true;fires=0;notices=0;warnings=0
EldforgeHub={Epoch=1,S=S,Combat=CombatState,
    isMoveActive=function()return moving end,
    setPhysicsHold=function(owner,on)
        physics[owner]=on and true or nil;hum.PlatformStand=next(physics)~=nil
    end,
    setNoclipOwner=function(owner,on)noclip[owner]=on and true or nil end}
function newMob(x,y,z)
    local m={pos=vec(x,y,z),Parent=true,alive=true}
    m.PrimaryPart={CFrame=CFrame.new(m.pos),IsA=function(_,c)return c=='BasePart'end}
    function m:FindFirstChild()return self.PrimaryPart end
    return m
end
function getHRP()return hrp end
function getHum()return hum end
function getModelPos(m)return m and m.pos end
function isMobAlive(m)return m and m.Parent and m.alive end
function isLocalAlive()return hum.Health>0 end
function isAliveEpoch()return alive end
function getMobDisplayName()return 'Slime' end
function getBallisticAimPos(m)return m and m.pos end
function fireCombatRotation()fires=fires+1 end
function regCleanup()end
function notify()notices=notices+1 end
function warn()warnings=warnings+1 end
Enum={RenderPriority={Character={Value=100}},KeyCode={W='W',S='S',A='A',D='D'}}
keys={};focused=false
UserInputService={GetFocusedTextBox=function()return focused and {} or nil end,
    IsKeyDown=function(_,key)return keys[key]==true end}
VirtualInputManager={SendKeyEvent=function(_,down,key)keys[key]=down end}
Workspace={CurrentCamera={CFrame=CFrame.new()}}
RunService={BindToRenderStep=function(_,_,_,fn)render=fn end,UnbindFromRenderStep=function()end}
task={wait=function()end}
'''

CHUNK = "\n".join([
    section(CORE, "local function stepMovementCF(", "local function snapCFrame("),
    "EldforgeHub.stepMovementCF=stepMovementCF",
    section(SOURCE, "    local function computeFarmTargetCF(", "    -- ONE COMBAT MOVEMENT WRITER"),
    section(SOURCE, "    local prevHoldActive = false", "    -- Ballistic aim helper"),
    section(SOURCE, '    local BIND_COMBAT_HOLD =', "    -- Sky Retreat Heal"),
    section(SOURCE, "    local function maybeSkyHeal()", "    -- Unified Combat Action Dispatcher"),
    section(SOURCE, "    local function stepCombatAgainst(target)", "    -- Main Mob & Boss Farm Loop"),
    "TEST={step=stepCombatAgainst,clear=clearCombatHold,reset=resetCombatMovement,heal=maybeSkyHeal}",
])


class CombatMovementTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute(HARNESS + CHUNK)

    def check(self, code):
        self.lua.execute(code)

    def test_arrival_remainder_is_not_a_snap(self):
        self.check("m=newMob(0,0,0);hrp.CFrame=CFrame.new(0,24,-1.99);maxWrite=0;TEST.step(m);render(1/60);assert(maxWrite<=80/60+1e-8)")

    def test_instant_travel_setting_does_not_disable_combat_bound(self):
        self.check("S.ui.safeGlide=false;m=newMob(1000,0,0);TEST.step(m);render(1/60);assert(maxWrite<=80/60+1e-8);assert(fires==0)")

    def test_retarget_does_not_write_or_yield(self):
        self.check("m=newMob(900,0,0);local before=writes;assert(TEST.step(m));assert(writes==before);assert(CombatState.holdTarget==m)")

    def test_dead_target_keeps_air_hold_until_reacquire(self):
        self.check("m=newMob(0,0,0);TEST.step(m);render(1/60);m.alive=false;TEST.clear(true);local before=hrp.Position;for i=1,120 do render(1/60) end;assert(hum.PlatformStand);assert(noclip.Combat);assert((hrp.Position-before).Magnitude<1e-8)")

    def test_sky_heal_uses_same_bounded_writer(self):
        self.check("hum.Health=20;waits=0;task.wait=function()for i=1,6 do render(1/60)end;waits=waits+1;if waits==3 then hum.Health=90 end end;local before=hrp.Position;assert(TEST.heal());assert(maxWrite<=80/60+1e-8);assert((hrp.Position-before).Magnitude<30);assert(hum.PlatformStand);assert(CombatState.retreatRecovering);assert(not CombatState.inSkyHeal)")

    def test_external_correction_continues_and_preserves_feature_flags(self):
        self.check("S.farm.fastM1=true;S.quests.autoStoryQuest=true;m=newMob(0,0,0);TEST.step(m);render(1/60);hrp.CFrame=CFrame.new(hrp.Position+vec(20,0,0));local actual=hrp.Position;local before=writes;render(1/60);assert(writes==before+1);assert(not CombatState.movement.blocked);assert(CombatState.movement.corrections==1);assert(S.farm.enabled and S.farm.fastM1 and S.quests.autoStoryQuest);assert(CombatState.holdTarget==m);assert((hrp.Position-actual).Magnitude<=80/60+1e-8)")

    def test_small_physics_drift_does_not_pause(self):
        self.check("m=newMob(0,0,0);TEST.step(m);render(1/60);hrp.CFrame=CFrame.new(hrp.Position+vec(1,0,0));render(1/60);assert(not CombatState.movement.blocked)")

    def test_repeated_corrections_continue_without_reset(self):
        self.check("m=newMob(0,0,0);TEST.step(m);render(1/60);for i=1,20 do hrp.CFrame=CFrame.new(hrp.Position+vec(20,0,0));local actual=hrp.Position;local before=writes;render(1/60);assert(writes==before+1);assert((hrp.Position-actual).Magnitude<=80/60+1e-8);assert(not CombatState.movement.blocked);assert(S.farm.enabled);assert(CombatState.holdTarget==m) end;assert(CombatState.movement.corrections==20)")

    def test_manual_stop_still_stops_after_correction(self):
        self.check("m=newMob(0,0,0);TEST.step(m);render(1/60);hrp.CFrame=CFrame.new(hrp.Position+vec(20,0,0));render(1/60);S.farm.enabled=false;S.quests.autoStoryQuest=false;local before=writes;render(1/60);assert(writes==before);assert(not physics.Combat);assert(not noclip.Combat)")

    def test_glide_owner_prevents_competing_combat_writer(self):
        self.check("m=newMob(0,0,0);TEST.step(m);render(1/60);EldforgeHub.setPhysicsHold('Glide',true);moving=true;local before=writes;render(1/60);assert(writes==before);assert(hum.PlatformStand);assert(not physics.Combat);assert(physics.Glide);assert(not TEST.step(m))")

    def test_fly_interrupts_retreat_without_losing_its_hold(self):
        self.check("hum.Health=20;task.wait=function()render(1/60);S.player.flyEnabled=true;EldforgeHub.setPhysicsHold('Fly',true)end;assert(TEST.heal());render(1/60);assert(hum.PlatformStand);assert(physics.Fly);assert(not physics.Combat)")

    def test_full_stop_releases_combat_only(self):
        self.check("m=newMob(0,0,0);TEST.step(m);render(1/60);EldforgeHub.setPhysicsHold('Fly',true);EldforgeHub.setNoclipOwner('Player',true);TEST.clear();assert(physics.Fly);assert(hum.PlatformStand);assert(noclip.Player);assert(not noclip.Combat);assert(CombatState.holdCF==nil)")

    def test_guard_failure_stops_before_any_automatic_movement(self):
        self.check("S.farm.movementGuard=true;EldforgeHub.ensureNamecallHook=function()return false end;m=newMob(100,0,0);TEST.step(m);local before=writes;render(1/60);assert(writes==before);assert(CombatState.movement.blocked);assert(not S.farm.enabled)")

    def test_guard_is_armed_before_motion_and_has_stop_grace(self):
        self.check("S.farm.movementGuard=true;local armed=false;EldforgeHub.ensureNamecallHook=function()armed=CombatState.movement.guardUntil>os.clock();return armed end;m=newMob(100,0,0);TEST.step(m);render(1/60);assert(armed);assert(not CombatState.movement.blocked);TEST.clear();assert(CombatState.movement.guardUntil>os.clock())")

    def test_streamed_distant_target_uses_guarded_transit_before_combat(self):
        self.check("S.farm.movementGuard=true;S.farm.posMode='Behind';S.farm.dist=7;EldforgeHub.getSurfaceTransitLeg=function()end;EldforgeHub.ensureNamecallHook=function()return true end;local trips=0;EldforgeHub.moveToCFrame=function(cf,instant)trips=trips+1;assert(not instant);assert(CombatState.holdTarget==nil);hrp.CFrame=cf;return true end;m=newMob(1200,0,0);TEST.step(m);assert(trips==1);assert(CombatState.holdTarget==m);assert(S.farm.dist==7)")

    def test_missing_guard_blocks_distant_approach_before_transit(self):
        self.check("S.farm.movementGuard=true;EldforgeHub.getSurfaceTransitLeg=function()end;EldforgeHub.ensureNamecallHook=function()return false end;EldforgeHub.moveToCFrame=function()error('must not move')end;m=newMob(1200,0,0);assert(not TEST.step(m));assert(CombatState.movement.blocked);assert(not S.farm.enabled)")

    def test_moving_target_cannot_reenter_long_direct_combat_path(self):
        self.check("S.farm.movementGuard=true;EldforgeHub.getSurfaceTransitLeg=function()end;EldforgeHub.ensureNamecallHook=function()return true end;EldforgeHub.moveToCFrame=function()return true end;m=newMob(1200,0,0);TEST.step(m);assert(CombatState.holdTarget==nil)")


if __name__ == '__main__':
    unittest.main()
