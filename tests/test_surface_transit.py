"""Surface routing is measured from real ray hits; these are offline geometry fixtures."""
from pathlib import Path
import unittest
from lupa import LuaRuntime
from test_core_movement import CORE, MOCKS
ROOT=Path(__file__).resolve().parents[1]
class SurfaceTransitTests(unittest.TestCase):
    def setUp(self):
        self.lua=LuaRuntime(unpack_returned_tuples=True)
        mocks=MOCKS.replace('return {setPhysicsHold=setPhysicsHold,','return {getSurfaceTransitLeg=getSurfaceTransitLeg,setPhysicsHold=setPhysicsHold,')
        mocks=mocks.replace('local Vector3 = {new=vec,zero=vec(0,0,0)}','local Vector3 = {new=vec,zero=vec(0,0,0)}')
        mocks=mocks.replace('S=w.config,','S=w.config, Workspace={Raycast=function(_,origin,dir,rp) w.rayCount=(w.rayCount or 0)+1;w.rayOrigin=origin;return w.hit end}, RaycastParams={new=function()return {}end},Enum={RaycastFilterType={Exclude=1}},')
        self.w,self.api,self.cf,self.v,*_=self.lua.execute(mocks)(CORE,False)
        self.w.char.hum.HipHeight=2
        self.w.hrp.Size=self.v.new(2,2,1)
    def hit(self,y=0,normal_y=1):
        self.w.hit=self.lua.table_from({'Position':self.v.new(0,y,0),'Normal':self.v.new(0,normal_y,0)})
    def test_flat_ground_waypoint_is_32_studs_and_at_real_surface(self):
        self.hit(10)
        leg=self.api.getSurfaceTransitLeg(self.cf.new(0,13,0),self.cf.new(0,13,200))
        self.assertTrue(leg.surface)
        self.assertAlmostEqual(leg.cf.Position.Z,32)
        self.assertAlmostEqual(leg.cf.Position.Y,13)
    def test_cliff_rises_without_horizontal_wall_penetration(self):
        self.hit(80)
        leg=self.api.getSurfaceTransitLeg(self.cf.new(0,3,0),self.cf.new(0,83,200))
        self.assertTrue(leg.rise)
        self.assertFalse(leg.surface)
        self.assertAlmostEqual(leg.cf.Position.Z,0)
        self.assertAlmostEqual(leg.cf.Position.Y,85)
    def test_near_destination_keeps_exact_original_cframe(self):
        leg=self.api.getSurfaceTransitLeg(self.cf.new(0,3,0),self.cf.new(2,99,20))
        self.assertTrue(leg.final)
        self.assertAlmostEqual(leg.cf.Position.Y,99)
        self.assertIsNone(self.w.rayCount)
    def test_unstreamed_surface_is_not_claimed_as_ground(self):
        self.assertIsNone(self.api.getSurfaceTransitLeg(self.cf.new(),self.cf.new(0,0,200)))
    def test_steep_or_vertical_surface_is_not_a_landing(self):
        self.hit(10,.1)
        self.assertIsNone(self.api.getSurfaceTransitLeg(self.cf.new(),self.cf.new(0,0,200)))
    def test_follows_terrain_instead_of_final_target_altitude(self):
        self.hit(-80)
        leg=self.api.getSurfaceTransitLeg(self.cf.new(0,-77,0),self.cf.new(0,300,200))
        self.assertTrue(leg.surface)
        self.assertAlmostEqual(leg.cf.Position.Y,-77)
    def test_long_route_keeps_destination_and_releases_owners(self):
        self.hit(0)
        self.w.config.farm=self.lua.table_from({'movementGuard':True})
        handle=self.w.start(self.w,self.cf.new(0,3,400),False)
        self.w.finish(self.w,handle)
        self.assertTrue(handle.result)
        self.assertGreater(self.w.hub.MovementStatus.surfaceLegs,5)
        self.assertGreaterEqual(self.w.hub.MovementStatus.groundedPauses,1)
        self.assertAlmostEqual(self.w.hrp.Position.Z,400)
        self.assertFalse(self.w.char.hum.PlatformStand)
        self.assertTrue(self.w.char.parts[1].CanCollide)
    def test_cancel_during_landing_cannot_write_another_step(self):
        self.hit(0)
        self.w.config.farm=self.lua.table_from({'movementGuard':True})
        handle=self.w.start(self.w,self.cf.new(0,3,1000),False)
        for _ in range(200):
            self.w.resume(self.w,handle)
            if not self.w.char.hum.PlatformStand:
                break
        self.assertFalse(self.w.char.hum.PlatformStand)
        self.api.cancelMove()
        writes=len(self.w.hrp.writes)
        self.w.resume(self.w,handle)
        self.assertEqual(len(self.w.hrp.writes),writes)
        self.assertFalse(handle.result)
    def test_large_correction_learns_route_cap_without_changing_user_speed(self):
        self.hit(0)
        self.w.config.farm=self.lua.table_from({'movementGuard':True})
        destination=self.cf.new(0,3,400)
        handle=self.w.start(self.w,destination,False)
        self.w.hrp.CFrame=self.cf.new(60,3,0)
        self.w.resume(self.w,handle)
        self.assertEqual(self.w.hub.MovementStatus.largeCorrections,1)
        self.assertAlmostEqual(self.w.hub.MovementStatus.effectiveSpeed,72.5)
        self.assertEqual(self.w.config.ui.glideSpeed,145)
        self.api.cancelMove()
        self.w.resume(self.w,handle)
        replacement=self.w.start(self.w,destination,False)
        self.assertAlmostEqual(self.w.hub.MovementStatus.effectiveSpeed,72.5)
        self.api.cancelMove()
        self.w.resume(self.w,replacement)
    def test_route_profile_cache_is_bounded(self):
        self.hit(0)
        self.w.config.farm=self.lua.table_from({'movementGuard':True})
        for i in range(25):
            handle=self.w.start(self.w,self.cf.new(i*64,3,400),False)
            self.api.cancelMove()
            self.w.resume(self.w,handle)
        self.assertLessEqual(len(list(self.w.hub.TransitGuardProfiles.keys())),16)
if __name__=='__main__':unittest.main()
