"""Execute the player module's verbatim physics snippets with shared-owner mocks.

Run: python -m unittest discover -s tests -p test_player_physics.py -v
Requires lupa; no Roblox client, remotes, or production state are used.
"""

from pathlib import Path
import re
import unittest

from lupa import LuaRuntime


SOURCE_PATH = Path(__file__).resolve().parents[1] / "src" / "08_player_esp_safety.lua"
SOURCE = SOURCE_PATH.read_text(encoding="utf-8")


def between(start, end):
    return SOURCE.split(start, 1)[1].split(end, 1)[0]


FALL = "    local fallExemptHum = nil" + between(
    "    local fallExemptHum = nil", "    -- 2. WALKSPEED"
)
PLAYER = "    local function setCharNoclip(state)" + between(
    "    local function setCharNoclip(state)", "    local origCamFov"
)
FLIGHT = between(
    "        -- AC-Safe CFrame Flight (Zero banned BodyVelocity/LinearVelocity movers!)",
    "        -- Visuals: FOV, Zoom, FullBright, No Screen Shake",
)


HARNESS = r'''
local vmt = {}
function vec(x, y, z) return setmetatable({X=x, Y=y, Z=z}, vmt) end
vmt.__add = function(a,b) return vec(a.X+b.X,a.Y+b.Y,a.Z+b.Z) end
vmt.__sub = function(a,b) return vec(a.X-b.X,a.Y-b.Y,a.Z-b.Z) end
vmt.__mul = function(a,b) return vec(a.X*b,a.Y*b,a.Z*b) end
vmt.__index = function(a,k)
    local m = math.sqrt(a.X*a.X+a.Y*a.Y+a.Z*a.Z)
    if k == 'Magnitude' then return m end
    if k == 'Unit' then return vec(a.X/m,a.Y/m,a.Z/m) end
end
Vector3 = {new=vec, zero=vec(0,0,0), yAxis=vec(0,1,0)}
CFrame = {lookAt=function(pos,goal) return {Position=pos,Goal=goal} end}
math.clamp = function(x,lo,hi) return math.max(lo,math.min(hi,x)) end
Enum = {Material={Air='Air'},RaycastFilterType={Exclude='Exclude'},KeyCode={}}
for _,key in ipairs({'W','S','D','A','Space','E','LeftControl','Q'}) do
    Enum.KeyCode[key] = key
end
RaycastParams = {new=function() return {} end}
Workspace = {Raycast=function() return {} end}
UserInputService = {IsKeyDown=function() return false end}
world = {
    hum={Health=100,Parent=true,PlatformStand=false,FloorMaterial='Air'},
    hrp={Position=vec(0,24,0),AssemblyLinearVelocity=vec(0,-60,0)},
    physics={},noclip={},collide=true,moving=false,cancels=0,events={},cleanups={}
}
camera = {CFrame={LookVector=vec(0,0,-1),RightVector=vec(1,0,0)}}
S = {player={noFallDmg=true,flyEnabled=false,noclip=false,flySpeed=80}}
function getChar() return {} end
function getHRP() return world.hrp end
function getHum() return world.hum end
function isAliveEpoch() return true end
function regCleanup(fn) table.insert(world.cleanups,fn) end
function setPhysicsHold(owner,on)
    table.insert(world.events,owner..':'..tostring(on))
    world.physics[owner] = on and true or nil
    world.hum.PlatformStand = next(world.physics) ~= nil
end
function setNoclipOwner(owner,on)
    world.noclip[owner] = on and true or nil
    world.collide = next(world.noclip) == nil
end
function isMoveActive() return world.moving end
RunService = {Heartbeat={Connect=function(_,fn) world.beat=fn; return {} end}}
EldforgeHub = {
    regConn=function() end,
    setPhysicsHold=setPhysicsHold,setNoclipOwner=setNoclipOwner,isMoveActive=isMoveActive,
    cancelMove=function()
        table.insert(world.events,'cancel')
        world.cancels=world.cancels+1
        world.moving=false
        setPhysicsHold('Glide',false)
    end,
}
'''


class PlayerPhysicsTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute(HARNESS)
        self.api = self.lua.execute(
            FALL + PLAYER + "\nreturn {\n"
            "frame=function(dt)\n"
            "local hrp,hum,cam=getHRP(),getHum(),camera\n"
            + FLIGHT + "\nend,\n"
            "release=releaseFallExemption,stop=stopFlightCleanly,noclip=setCharNoclip}\n"
        )
        self.g = self.lua.globals()

    def test_fall_cushion_releases_after_one_heartbeat(self):
        self.g.world.beat()
        self.assertTrue(self.g.world.physics.Fall)
        self.assertTrue(self.g.world.hum.PlatformStand)
        self.assertEqual(self.g.world.hrp.AssemblyLinearVelocity.Y, -15)
        self.g.world.beat()
        self.assertIsNone(self.g.world.physics.Fall)
        self.assertFalse(self.g.world.hum.PlatformStand)

    def test_fall_skips_existing_platform_stand(self):
        self.g.world.hum.PlatformStand = True
        self.g.world.beat()
        self.assertIsNone(self.g.world.physics.Fall)
        self.assertTrue(self.g.world.hum.PlatformStand)

    def test_fall_skips_active_glide(self):
        self.g.world.moving = True
        self.g.world.beat()
        self.assertIsNone(self.g.world.physics.Fall)

    def test_fall_release_preserves_new_combat_owner(self):
        self.g.world.beat()
        self.g.setPhysicsHold("Combat", True)
        self.api.release()
        self.assertIsNone(self.g.world.physics.Fall)
        self.assertTrue(self.g.world.physics.Combat)
        self.assertTrue(self.g.world.hum.PlatformStand)

    def test_fly_cancels_glide_once_before_owning_physics(self):
        self.g.world.moving = True
        self.g.setPhysicsHold("Glide", True)
        self.g.S.player.flyEnabled = True
        self.api.frame(1 / 60)
        self.api.frame(1 / 60)
        self.assertEqual(self.g.world.cancels, 1)
        events = list(self.g.world.events.values())
        self.assertLess(events.index("cancel"), events.index("Fly:true"))
        self.assertIsNone(self.g.world.physics.Glide)
        self.assertTrue(self.g.world.physics.Fly)
        self.assertTrue(self.g.world.hum.PlatformStand)
        self.assertTrue(self.g.world.noclip.Player)

    def test_fly_stop_does_not_release_combat_or_its_noclip(self):
        self.g.S.player.flyEnabled = True
        self.api.frame(1 / 60)
        self.g.setPhysicsHold("Combat", True)
        self.g.setNoclipOwner("Combat", True)
        self.g.S.player.flyEnabled = False
        self.api.frame(1 / 60)
        self.assertIsNone(self.g.world.physics.Fly)
        self.assertIsNone(self.g.world.noclip.Player)
        self.assertTrue(self.g.world.hum.PlatformStand)
        self.assertFalse(self.g.world.collide)

    def test_manual_noclip_stays_enabled_when_fly_stops(self):
        self.g.S.player.flyEnabled = True
        self.api.frame(1 / 60)
        self.g.S.player.flyEnabled = False
        self.g.S.player.noclip = True
        self.api.frame(1 / 60)
        self.assertTrue(self.g.world.noclip.Player)
        self.assertFalse(self.g.world.collide)
        self.g.S.player.noclip = False
        self.api.frame(1 / 60)
        self.assertIsNone(self.g.world.noclip.Player)
        self.assertTrue(self.g.world.collide)

    def test_cleanup_releases_only_player_owners(self):
        self.g.S.player.flyEnabled = True
        self.api.frame(1 / 60)
        self.g.setPhysicsHold("Combat", True)
        self.g.setNoclipOwner("Combat", True)
        for cleanup in self.g.world.cleanups.values():
            cleanup()
        self.assertIsNone(self.g.world.physics.Fly)
        self.assertIsNone(self.g.world.physics.Fall)
        self.assertIsNone(self.g.world.noclip.Player)
        self.assertTrue(self.g.world.hum.PlatformStand)
        self.assertFalse(self.g.world.collide)

    def test_player_has_no_private_collision_cache_or_raw_ps_writes(self):
        self.assertIsNone(re.search(r"\.PlatformStand\s*=", SOURCE))
        self.assertNotIn("origCollisionCache", SOURCE)


if __name__ == "__main__":
    unittest.main()
