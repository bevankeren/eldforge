"""Verbatim flight writer/ownership regressions, isolated from the game."""
from pathlib import Path
import unittest
from lupa import LuaRuntime
from test_core_movement import CORE, MOCKS

ROOT = Path(__file__).resolve().parents[1]
PLAYER = (ROOT / 'src/08_player_esp_safety.lua').read_text(encoding='utf-8')
WRITER = PLAYER.split('    -- FLIGHT PHYSICS WRITER:', 1)[1].split('\n', 1)[1].split('    -- END FLIGHT PHYSICS WRITER', 1)[0]

FLIGHT_ENV = r'''
math.clamp=function(v,a,b)return math.max(a,math.min(b,v))end
local mt={}
function vec(x,y,z)return setmetatable({X=x,Y=y,Z=z},mt)end
mt.__add=function(a,b)return vec(a.X+b.X,a.Y+b.Y,a.Z+b.Z)end
mt.__sub=function(a,b)return vec(a.X-b.X,a.Y-b.Y,a.Z-b.Z)end
mt.__mul=function(a,b)return vec(a.X*b,a.Y*b,a.Z*b)end
mt.__index=function(v,k)
 local m=math.sqrt(v.X*v.X+v.Y*v.Y+v.Z*v.Z)
 if k=='Magnitude'then return m elseif k=='Unit'then return vec(v.X/m,v.Y/m,v.Z/m)end
end
Vector3={zero=vec(0,0,0),yAxis=vec(0,1,0),new=vec}
CFrame={lookAt=function(p,q)return {Position=p,LookVector=(q-p).Unit}end}
local rootMT={__index=function(t,k)if k=='Position'then return t.CFrame.Position end end}
world={time=0,alive=true,keys={},physics={},noclip={},cancel=0}
world.root=setmetatable({Parent=true,CFrame=CFrame.lookAt(vec(0,0,0),vec(0,0,-1))},rootMT)
world.hum={Health=100}
world.camera={CFrame={LookVector=vec(0,0,-1),RightVector=vec(1,0,0)}}
S={player={flyEnabled=true,flySpeed=80,noclip=false}}
Workspace={CurrentCamera=world.camera}
Enum={KeyCode={W='W',S='S',D='D',A='A',Space='Space',E='E',LeftControl='LeftControl',Q='Q'}}
UserInputService={IsKeyDown=function(_,k)return world.keys[k]==true end}
function getChar()return {}end
function getHRP()return world.root end
function getHum()return world.hum end
function isAliveEpoch()return world.alive end
function setPhysicsHold(k,v)world.physics[k]=v end
function setNoclipOwner(k,v)world.noclip[k]=v end
function setCharNoclip(v)setNoclipOwner('Player',v)end
function releaseFallExemption()end
EldforgeHub={cancelMove=function()world.cancel=world.cancel+1 end}
local os={clock=function()return world.time end}
local prevFlyOn=false
local flightRoot,flightCommand,flightStartedAt=nil,nil,nil
flightStats={active=false,corrections=0,maxCorrection=0,history={}}
local function stopFlightCleanly()
 setPhysicsHold('Fly',false);setNoclipOwner('Fly',false)
 flightRoot,flightCommand,flightStartedAt=nil,nil,nil
 flightStats.active=false
end
'''


class FlightPhysicsTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.update = self.lua.execute(FLIGHT_ENV+WRITER+'\nreturn updateFlightMovement')
        self.g = self.lua.globals()

    def test_one_writer_registered_in_presimulation_not_render(self):
        self.assertEqual(PLAYER.count('RunService.PreSimulation:Connect(updateFlightMovement)'), 1)
        render=PLAYER.split('RunService:BindToRenderStep(',1)[1].split('-- Visuals:',1)[0]
        self.assertNotIn('hrp.CFrame =',render)

    def test_speed_and_diagonal_are_bounded(self):
        self.g.world["keys"].W=True
        self.g.world["keys"].D=True
        self.update(1/60)
        self.assertAlmostEqual(self.g.world.root.Position.Magnitude,80/60,places=6)
        self.assertEqual(self.g.world.cancel,1)

    def test_bad_dt_cannot_reverse_or_poison_position(self):
        self.g.world["keys"].W=True
        for dt in (-1,float('nan')):
            self.update(dt)
            self.assertAlmostEqual(self.g.world.root.Position.Magnitude,0)
        self.update(10)
        self.assertAlmostEqual(self.g.world.root.Position.Magnitude,4.8)

    def test_external_correction_rebases_without_disabling_flight(self):
        self.g.world["keys"].W=True
        self.update(1/60)
        self.lua.execute('world.root.CFrame=CFrame.lookAt(vec(0,0,200),vec(0,0,199))')
        self.update(1/60)
        self.assertTrue(self.g.S.player.flyEnabled)
        self.assertAlmostEqual(self.g.world.root.Position.Z,200-80/60)
        self.assertEqual(self.g.flightStats.corrections,1)
        self.assertEqual(self.g.flightStats.lastAction,'REBASE_CONTINUE')

    def test_long_flight_has_no_timeout_or_accumulating_translation(self):
        self.g.world["keys"].W=True
        for i in range(10800):
            self.g.world.time=i/60
            self.update(1/60)
        self.assertTrue(self.g.flightStats.active)
        self.assertGreater(self.g.flightStats.airSeconds,179)
        self.assertEqual(self.g.world.cancel,1)
        self.assertAlmostEqual(self.g.world.root.Position.Z,-14400,places=5)
        self.assertEqual(self.g.flightStats.corrections,0)

    def test_stop_keeps_manual_noclip_owner(self):
        self.g.S.player.noclip=True
        self.update(1/60)
        self.g.S.player.flyEnabled=False
        self.update(1/60)
        self.assertFalse(self.g.world.noclip.Fly)
        self.assertTrue(self.g.world.noclip.Player)
        self.assertFalse(self.g.world.physics.Fly)

    def test_death_releases_flight(self):
        self.update(1/60)
        self.g.world.hum.Health=0
        self.update(1/60)
        self.assertFalse(self.g.flightStats.active)
        self.assertFalse(self.g.world.physics.Fly)

    def test_root_replacement_does_not_count_as_a_snapback(self):
        self.update(1/60)
        self.lua.execute('world.root=setmetatable({Parent=true,CFrame=CFrame.lookAt(vec(100,0,0),vec(100,0,-1))},{__index=function(t,k)if k=="Position"then return t.CFrame.Position end end})')
        self.update(1/60)
        self.assertEqual(self.g.flightStats.corrections,0)


class SolverOwnershipTests(unittest.TestCase):
    def setUp(self):
        self.lua=LuaRuntime(unpack_returned_tuples=True)
        mocks=MOCKS.replace('return {setPhysicsHold=setPhysicsHold,','return {refreshMovementOwners=refreshMovementOwners,setPhysicsHold=setPhysicsHold,')
        self.world,self.api,*_=self.lua.execute(mocks)(CORE,False)

    def test_physics_and_collisions_reasserted_after_external_write(self):
        self.api.setPhysicsHold('Fly',True)
        self.api.setNoclipOwner('Fly',True)
        self.world.char.hum.PlatformStand=False
        self.world.char.parts[1].CanCollide=True
        self.api.refreshMovementOwners()
        self.assertTrue(self.world.char.hum.PlatformStand)
        self.assertFalse(self.world.char.parts[1].CanCollide)

    def test_reassertion_does_not_change_restoration_baseline(self):
        self.api.setNoclipOwner('Glide',True)
        for _ in range(60):
            self.world.char.parts[1].CanCollide=True
            self.api.refreshMovementOwners()
        self.api.setNoclipOwner('Glide',False)
        self.assertTrue(self.world.char.parts[1].CanCollide)
        self.assertFalse(self.world.char.parts[2].CanCollide)

    def test_idle_has_no_permanent_physics_hold(self):
        self.api.refreshMovementOwners()
        self.assertFalse(self.world.char.hum.PlatformStand)
        self.assertTrue(self.world.char.parts[1].CanCollide)


if __name__=='__main__':
    unittest.main()
