"""Isolated regressions for verbatim core Luau; no live game or remotes.

Run: python -m unittest discover -s tests -p test_core_movement.py -v
Requires the locally installed lupa package.
"""

from pathlib import Path
import unittest

from lupa import LuaRuntime


ROOT = Path(__file__).resolve().parents[1]
SOURCE = (ROOT / "src" / "01_core_state.lua").read_text(encoding="utf-8")
CORE = SOURCE[SOURCE.index("local _moveToken"):SOURCE.index("local function moveToXZ")]

MOCKS = r"""
math.clamp = function(value, low, high) return math.max(low, math.min(high, value)) end
local vectorMT = {}
local function vec(x, y, z) return setmetatable({X=x,Y=y,Z=z}, vectorMT) end
vectorMT.__add = function(a,b) return vec(a.X+b.X,a.Y+b.Y,a.Z+b.Z) end
vectorMT.__sub = function(a,b) return vec(a.X-b.X,a.Y-b.Y,a.Z-b.Z) end
vectorMT.__mul = function(a,b)
    if type(a)=="number" then a,b=b,a end
    return vec(a.X*b,a.Y*b,a.Z*b)
end
vectorMT.__index = function(v,key)
    local magnitude = math.sqrt(v.X*v.X+v.Y*v.Y+v.Z*v.Z)
    if key=="Magnitude" then return magnitude end
    if key=="Unit" then return vec(v.X/magnitude,v.Y/magnitude,v.Z/magnitude) end
end
local Vector3 = {new=vec,zero=vec(0,0,0)}
local function cf(position,look)
    return {_type="CFrame",Position=position,LookVector=look,UpVector=vec(0,1,0)}
end
local CFrame = {}
function CFrame.new(x,y,z)
    return cf(type(x)=="table" and x or vec(x or 0,y or 0,z or 0),vec(0,0,-1))
end
function CFrame.lookAt(position,target)
    local look=(target-position).Unit
    -- The real API would tilt UpVector for a nonhorizontal look.
    local upY=math.sqrt(math.max(0,1-look.Y*look.Y))
    local result=cf(position,look)
    result.UpVector=vec(0,upY,0)
    return result
end
local function signal()
    local s={callbacks={}}
    function s:Connect(fn)
        table.insert(self.callbacks,fn)
        return {Disconnect=function() end}
    end
    function s:Fire(...) for _,fn in ipairs(self.callbacks) do fn(...) end end
    return s
end
local function humanoid(ps) return {Parent=true,PlatformStand=ps,Health=100} end
local function part(collide)
    return {Parent=true,CanCollide=collide,IsA=function(_,name) return name=="BasePart" end}
end
local function character(ps)
    local c={hum=humanoid(ps),parts={part(true),part(false)}}
    function c:GetDescendants() return self.parts end
    return c
end
local function newRig(source,initialPS)
    local w={time=0,dt=1/60,alive=true,cleanups={},char=character(initialPS)}
    w.hrp=setmetatable({_cf=CFrame.new(),Parent=true,writes={}}, {
        __index=function(t,k)
            if k=="CFrame" then return rawget(t,"_cf") end
            if k=="Position" then return rawget(t,"_cf").Position end
        end,
        __newindex=function(t,k,v)
            if k=="CFrame" then
                table.insert(t.writes,{before=t._cf,after=v})
                rawset(t,"_cf",v)
            else rawset(t,k,v) end
        end,
    })
    w.player={CharacterAdded=signal(),CharacterRemoving=signal()}
    w.hub={}
    w.config={ui={safeGlide=true,glideSpeed=145}}
    local env=setmetatable({
        Vector3=Vector3,CFrame=CFrame,LocalPlayer=w.player,EldforgeHub=w.hub,
        S=w.config,
        getChar=function() return w.char end,
        getHum=function(c) return (c or w.char).hum end,
        getHRP=function() return w.hrp end,
        isAliveEpoch=function() return w.alive end,
        regConn=function(c) return c end,
        regCleanup=function(fn) table.insert(w.cleanups,fn) end,
        typeof=function(v) return type(v)=="table" and v._type or type(v) end,
        os={clock=function() return w.time end},
        RunService={Heartbeat={Wait=function() w.time=w.time+w.dt;coroutine.yield() end}},
    },{__index=_G})
    local exports=[[
        return {setPhysicsHold=setPhysicsHold,setNoclipOwner=setNoclipOwner,
            isMoveActive=isMoveActive,stepMovementCF=stepMovementCF,
            moveToCFrame=moveToCFrame,cancelMove=cancelMove}
    ]]
    local fn=assert(load(source..exports,"@src/01_core_state.lua","t",env))
    local api=fn()
    function w:start(target,instant)
        local handle={result=nil}
        handle.thread=coroutine.create(function() handle.result=api.moveToCFrame(target,instant) end)
        local ok,err=coroutine.resume(handle.thread);assert(ok,err)
        return handle
    end
    function w:resume(handle)
        if coroutine.status(handle.thread)=="dead" then return false end
        local ok,err=coroutine.resume(handle.thread);assert(ok,err)
        return coroutine.status(handle.thread)~="dead"
    end
    function w:finish(handle,limit)
        for i=1,(limit or 2000) do if not self:resume(handle) then return end end
        error("bounded test did not finish")
    end
    function w:swap(ps)
        local previous=self.char
        self.player.CharacterRemoving:Fire(previous)
        self.char=character(ps)
        self.player.CharacterAdded:Fire(self.char)
        return previous
    end
    return w,api,CFrame,Vector3,cf
end
return newRig
"""


class CoreMovementTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.world, self.api, self.cf, self.vec, self.make_cf = self.lua.execute(MOCKS)(CORE, False)

    def test_physics_restores_only_after_last_owner_and_is_idempotent(self):
        hum = self.world.char.hum
        self.api.setPhysicsHold("Farm", True)
        self.api.setPhysicsHold("Farm", True)
        self.api.setPhysicsHold("Fly", True)
        self.api.setPhysicsHold("Farm", False)
        self.assertTrue(hum.PlatformStand)
        self.api.setPhysicsHold("Fly", False)
        self.assertFalse(hum.PlatformStand)

    def test_original_true_physics_baseline_is_preserved(self):
        self.world.char.hum.PlatformStand = True
        self.api.setPhysicsHold("Fly", True)
        self.api.setPhysicsHold("Fly", False)
        self.assertTrue(self.world.char.hum.PlatformStand)

    def test_humanoid_replacement_restores_each_humanoid_baseline(self):
        old = self.world.char.hum
        self.api.setPhysicsHold("Farm", True)
        self.world.char.hum = self.lua.table_from(
            {"Parent": True, "PlatformStand": False, "Health": 100}
        )
        self.api.setPhysicsHold("Farm", True)
        self.assertFalse(old.PlatformStand)
        self.assertTrue(self.world.char.hum.PlatformStand)
        self.api.setPhysicsHold("Farm", False)
        self.assertFalse(self.world.char.hum.PlatformStand)

    def test_noclip_handoff_preserves_original_part_baselines(self):
        parts = self.world.char.parts
        self.api.setNoclipOwner("Farm", True)
        self.api.setNoclipOwner("Fly", True)
        self.api.setNoclipOwner("Farm", False)
        self.assertFalse(parts[1].CanCollide)
        self.api.setNoclipOwner("Fly", False)
        self.assertTrue(parts[1].CanCollide)
        self.assertFalse(parts[2].CanCollide)

    def test_character_swap_restores_old_and_does_not_touch_new_baseline(self):
        self.api.setPhysicsHold("Farm", True)
        self.api.setNoclipOwner("Farm", True)
        old = self.world.swap(self.world, True)
        self.assertFalse(old.hum.PlatformStand)
        self.assertTrue(old.parts[1].CanCollide)
        self.assertTrue(self.world.char.hum.PlatformStand)
        self.api.setPhysicsHold("Farm", True)
        self.api.setPhysicsHold("Farm", False)
        self.assertTrue(self.world.char.hum.PlatformStand)

    def test_character_change_is_detected_without_signals(self):
        self.api.setPhysicsHold("Farm", True)
        self.api.setNoclipOwner("Farm", True)
        old = self.world.char
        self.world.char = self.lua.table_from({"hum": old.hum, "parts": old.parts})
        self.assertFalse(self.api.isMoveActive())
        self.assertFalse(old.hum.PlatformStand)
        self.assertTrue(old.parts[1].CanCollide)

    def test_unload_restores_all_owners(self):
        self.api.setPhysicsHold("Farm", True)
        self.api.setPhysicsHold("Fly", True)
        self.api.setNoclipOwner("Farm", True)
        for cleanup in self.world.cleanups.values():
            cleanup()
        self.assertFalse(self.world.char.hum.PlatformStand)
        self.assertTrue(self.world.char.parts[1].CanCollide)
        self.assertFalse(self.api.isMoveActive())

    def test_step_is_bounded_even_inside_old_arrival_radius(self):
        current, target = self.cf.new(), self.cf.new(4.49, 0, 0)
        result = self.api.stepMovementCF(current, target, 1 / 60, 80)
        self.assertAlmostEqual(result.Position.X, 80 / 60)
        capped = self.api.stepMovementCF(current, target, 9, 10)
        self.assertAlmostEqual(capped.Position.X, 0.6)
        negative = self.api.stepMovementCF(current, target, -1, 80)
        self.assertAlmostEqual(negative.Position.X, 0)

    def test_vertical_travel_and_vertical_target_rotation_stay_upright(self):
        target = self.make_cf(self.vec.new(0, 100, 0), self.vec.new(0, -1, 0))
        result = self.api.stepMovementCF(self.cf.new(), target, 0.05, 80)
        self.assertAlmostEqual(result.Position.Y, 4)
        self.assertAlmostEqual(result.LookVector.Y, 0)
        self.assertAlmostEqual(result.UpVector.Y, 1)

    def test_short_moves_are_bounded_even_when_safe_glide_setting_is_off(self):
        self.world.config.ui.safeGlide = False
        a = self.world.start(self.world, self.cf.new(8, 0, 0), False)
        self.assertLess(self.world.hrp.Position.X, 8)
        self.world.finish(self.world, a)
        self.assertTrue(a.result)
        self.assertAlmostEqual(self.world.hrp.Position.X, 8)
        self.assertFalse(self.world.char.hum.PlatformStand)

    def test_overlapping_glides_do_not_release_replacement(self):
        a = self.world.start(self.world, self.cf.new(100, 0, 0), False)
        b = self.world.start(self.world, self.cf.new(200, 0, 0), False)
        self.world.resume(self.world, a)
        self.assertFalse(a.result)
        self.assertTrue(self.api.isMoveActive())
        self.assertTrue(self.world.char.hum.PlatformStand)
        self.assertFalse(self.world.char.parts[1].CanCollide)
        self.world.finish(self.world, b)
        self.assertTrue(b.result)
        self.assertFalse(self.api.isMoveActive())
        self.assertFalse(self.world.char.hum.PlatformStand)
        self.assertTrue(self.world.char.parts[1].CanCollide)

    def test_cancel_releases_glide_but_preserves_other_owner(self):
        self.api.setPhysicsHold("Farm", True)
        self.api.setNoclipOwner("Farm", True)
        a = self.world.start(self.world, self.cf.new(100, 0, 0), False)
        self.api.cancelMove()
        self.world.resume(self.world, a)
        self.assertFalse(a.result)
        self.assertFalse(self.api.isMoveActive())
        self.assertTrue(self.world.char.hum.PlatformStand)
        self.assertFalse(self.world.char.parts[1].CanCollide)
        self.api.setPhysicsHold("Farm", False)
        self.api.setNoclipOwner("Farm", False)
        self.assertFalse(self.world.char.hum.PlatformStand)
        self.assertTrue(self.world.char.parts[1].CanCollide)

    def test_long_travel_does_not_stop_at_eighteen_seconds(self):
        a = self.world.start(self.world, self.cf.new(10000, 0, 0), False)
        self.world.finish(self.world, a, 6000)
        self.assertTrue(a.result)
        self.assertAlmostEqual(self.world.hrp.Position.X, 10000)
        self.assertGreater(self.world.time, 18)
        self.assertFalse(self.world.char.hum.PlatformStand)
        for write in self.world.hrp.writes.values():
            before, after = write.before.Position, write.after.Position
            distance = sum((after[k]-before[k])**2 for k in ("X","Y","Z"))**0.5
            self.assertLessEqual(distance,145/60+1e-6)

    def test_repeated_snapbacks_keep_same_goal_then_arrive(self):
        a = self.world.start(self.world, self.cf.new(1000,0,0),False)
        for i in range(1400):
            if i % 10 == 0:
                self.world.hrp.CFrame=self.cf.new(0,0,0)
            self.world.resume(self.world,a)
        self.assertIsNone(a.result)
        self.assertTrue(self.api.isMoveActive())
        self.assertGreater(self.world.time,18)
        self.world.finish(self.world,a,1500)
        self.assertTrue(a.result)
        self.assertAlmostEqual(self.world.hrp.Position.X,1000)

    def test_manual_cancel_still_stops_during_snapback_retry(self):
        a=self.world.start(self.world,self.cf.new(1000,0,0),False)
        for _ in range(60):
            self.world.hrp.CFrame=self.cf.new(0,0,0)
            self.world.resume(self.world,a)
        self.api.cancelMove()
        self.world.resume(self.world,a)
        self.assertFalse(a.result)
        self.assertFalse(self.api.isMoveActive())
        self.assertFalse(self.world.char.hum.PlatformStand)
        self.assertTrue(self.world.char.parts[1].CanCollide)

    def test_correction_during_arrival_settle_resumes_same_goal(self):
        a=self.world.start(self.world,self.cf.new(10,0,0),False)
        for _ in range(10):
            if abs(self.world.hrp.Position.X-10)<1e-6:
                break
            self.world.resume(self.world,a)
        self.assertIsNone(a.result)
        self.world.hrp.CFrame=self.cf.new(0,0,0)
        self.world.finish(self.world,a,100)
        self.assertTrue(a.result)
        self.assertAlmostEqual(self.world.hrp.Position.X,10)

    def test_forced_instant_handoff_cancels_old_coroutine(self):
        a = self.world.start(self.world, self.cf.new(100, 0, 0), False)
        b = self.world.start(self.world, self.cf.new(300, 0, 0), True)
        self.world.resume(self.world, a)
        self.assertFalse(a.result)
        self.assertTrue(b.result)
        self.assertAlmostEqual(self.world.hrp.Position.X, 300)
        self.assertFalse(self.world.char.hum.PlatformStand)
        self.assertTrue(self.world.char.parts[1].CanCollide)


if __name__ == "__main__":
    unittest.main()
