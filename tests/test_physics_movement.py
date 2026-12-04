"""Verbatim velocity controller: preserve configured speed without position jumps."""
from pathlib import Path
import unittest
from lupa import LuaRuntime
from test_combat_movement import HARNESS

ROOT=Path(__file__).resolve().parents[1]
SOURCE=(ROOT/'src/01_core_state.lua').read_text(encoding='utf-8')
CODE=SOURCE[SOURCE.index('local function stepMovementCF('):SOURCE.index('local function snapCFrame(')]


class PhysicsMovementTests(unittest.TestCase):
    def setUp(self):
        self.lua=LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute(HARNESS+CODE+'''
S.ui.physicsMovement=true
TEST=applyMovementStep
''')

    def check(self,code):
        self.lua.execute(code)

    def test_speed_145_is_retained_with_zero_position_teleport(self):
        self.check('local start=hrp.Position;local expected=TEST(hrp,CFrame.new(start+vec(100,0,0)),1/60,145);assert(math.abs(hrp.AssemblyLinearVelocity.X-145)<1e-6);assert((hrp.Position-start).Magnitude==0);assert(math.abs((expected.Position-start).Magnitude-145/60)<1e-6);assert(maxWrite==0)')

    def test_engine_integrates_once_not_physics_plus_cframe(self):
        self.check('local start=hrp.Position;for i=1,600 do TEST(hrp,CFrame.new(10000,24,2.5),1/60,145);rawset(hrp,"_cf",CFrame.new(hrp.Position+hrp.AssemblyLinearVelocity/60))end;assert(math.abs(hrp.Position.X-start.X-1450)<1e-5);assert(maxWrite==0)')

    def test_diagonal_velocity_is_not_multiplied(self):
        self.check('TEST(hrp,CFrame.new(hrp.Position+vec(100,100,100)),1/60,80);assert(math.abs(hrp.AssemblyLinearVelocity.Magnitude-80)<1e-6);assert(maxWrite==0)')

    def test_final_remainder_cannot_overshoot(self):
        self.check('local p=hrp.Position;TEST(hrp,CFrame.new(p+vec(.1,0,0)),1/60,145);assert(math.abs(hrp.AssemblyLinearVelocity.X-6)<1e-6);assert(maxWrite==0)')

    def test_bad_delta_time_stops_instead_of_poisoning_velocity(self):
        self.check('for _,dt in ipairs({-1,0,0/0})do TEST(hrp,CFrame.new(hrp.Position+vec(100,0,0)),dt,145);assert(hrp.AssemblyLinearVelocity.Magnitude==0)end')

    def test_zero_distance_has_zero_velocity_and_upright_orientation(self):
        self.check('TEST(hrp,hrp.CFrame,1/60,145);assert(hrp.AssemblyLinearVelocity.Magnitude==0);assert(hrp.CFrame.UpVector.Y==1)')

    def test_old_profile_fallback_is_explicit(self):
        self.check('S.ui.physicsMovement=false;local p=hrp.Position;TEST(hrp,CFrame.new(p+vec(100,0,0)),1/60,80);assert(math.abs((hrp.Position-p).Magnitude-80/60)<1e-6)')

    def test_physics_engine_is_enabled_without_forcing_walking(self):
        self.assertRegex(SOURCE,r'physicsMovement\s*=\s*true')
        self.assertRegex(SOURCE,r'groundedMovement\s*=\s*false')


if __name__=='__main__':
    unittest.main()
