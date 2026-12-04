"""Verbatim native movement regressions. Engine movement is not a script CFrame write."""
from pathlib import Path
import unittest
from lupa import LuaRuntime
from test_core_movement import CORE, MOCKS
from test_combat_movement import HARNESS as COMBAT_ENV, CHUNK as COMBAT_CODE
from test_snapback_physics_bridge import HARNESS as BRIDGE_ENV, BRIDGE
from test_flight_physics import FLIGHT_ENV, WRITER

ROOT = Path(__file__).resolve().parents[1]
NATIVE_ENV = r'''
    w.char.hum.WalkSpeed=10
    w.hrp.AssemblyLinearVelocity=vec(0,0,0)
    w.nativeCalls=0;w.moveStops=0;w.computes=0
    function w.char.hum:MoveTo(p) w.nativeGoal=p;w.nativeCalls=w.nativeCalls+1 end
    function w.char.hum:Move(v) w.nativeGoal=nil;w.moveStops=w.moveStops+1 end
    function engineStep()
        if w.nativeGoal and not w.stuck then
            local d=w.nativeGoal-w.hrp.Position
            if d.Magnitude>0 then
                local advance=d.Unit*math.min(d.Magnitude,10*w.dt)
                -- Physics simulation, deliberately outside the script-write ledger.
                rawset(w.hrp,'_cf',CFrame.new(w.hrp.Position+advance))
                w.hrp.AssemblyLinearVelocity=d.Unit*10
            end
        end
        if w.onWait then w.onWait() end
    end
    local pathService={CreatePath=function(_,options)
        w.pathOptions=options
        local p={Status='Success'}
        function p:ComputeAsync(a,b)
            w.computes=w.computes+1;self.a=a;self.b=b
            if w.onCompute then w.onCompute() end
            if w.pathError then error('fixture compute error') end
            if w.noPath then self.Status='NoPath' end
        end
        function p:GetWaypoints()
            if w.emptyPath then return {} end
            return {{Position=self.a},{Position=self.b,Action=w.jump and 'Jump' or 'Walk'}}
        end
        return p
    end}
'''


class GroundedMovementTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        mocks = MOCKS.replace('local env=setmetatable({', NATIVE_ENV+'\nlocal env=setmetatable({')
        mocks = mocks.replace('S=w.config,', '''S=w.config,
            game={GetService=function(_,name)assert(name=='PathfindingService');return pathService end},
            Enum={PathStatus={Success='Success'},PathWaypointAction={Jump='Jump'}},''')
        mocks = mocks.replace('w.time=w.time+w.dt;coroutine.yield()', 'w.time=w.time+w.dt;engineStep();coroutine.yield()')
        self.w, self.api, self.cf, self.v, *_ = self.lua.execute(mocks)(CORE, False)
        self.w.config.ui.groundedMovement = True
        self.lua.globals().w, self.lua.globals().api = self.w, self.api

    def move(self, distance=12, instant=False):
        handle = self.w.start(self.w, self.cf.new(distance, 0, 0), instant)
        self.w.finish(self.w, handle, 15000)
        return handle

    def test_native_mode_is_optional_not_forced_in_real_config(self):
        text = (ROOT/'src/01_core_state.lua').read_text(encoding='utf-8')
        self.assertRegex(text, r'groundedMovement\s*=\s*false')

    def test_arrives_without_cframe_velocity_speed_or_physics_override(self):
        handle = self.move()
        self.assertTrue(handle.result)
        self.assertEqual(len(self.w.hrp.writes), 0)
        self.assertEqual(self.w.char.hum.WalkSpeed, 10)
        self.assertFalse(self.w.char.hum.PlatformStand)
        self.assertTrue(self.w.char.parts[1].CanCollide)
        self.assertEqual(self.w.hub.MovementStatus.reason, 'ARRIVED')
        self.assertFalse(self.api.isMoveActive())

    def test_instant_setting_cannot_bypass_native_mode(self):
        self.assertTrue(self.move(15, True).result)
        self.assertEqual(len(self.w.hrp.writes), 0)
        self.assertGreater(self.w.nativeCalls, 1)

    def test_long_route_is_segmented_and_finishes(self):
        self.assertTrue(self.move(300).result)
        self.assertGreater(self.w.hub.MovementStatus.paths, 3)
        self.assertLessEqual(abs(self.w.hrp.Position.X-300), 2.5)
        self.assertEqual(len(self.w.hrp.writes), 0)

    def test_no_path_has_no_teleport_fallback_and_sets_retry_cooldown(self):
        self.w.noPath = True
        self.assertFalse(self.move().result)
        self.assertEqual(self.w.hub.MovementStatus.reason, 'NO_PATH')
        self.assertGreater(self.w.hub.GroundedMovementSafety.untilTime, self.w.time)
        computes = self.w.computes
        self.assertFalse(self.move().result)
        self.assertEqual(self.w.computes, computes)
        self.assertEqual(len(self.w.hrp.writes), 0)

    def test_compute_error_cleans_ownership(self):
        self.w.pathError = True
        self.assertFalse(self.move().result)
        self.assertFalse(self.api.isMoveActive())
        self.assertIn('fixture compute error', self.w.hub.MovementStatus.error)

    def test_empty_path_fails_instead_of_busy_looping(self):
        self.w.emptyPath = True
        self.assertFalse(self.move().result)
        self.assertEqual(self.w.computes, 1)
        self.assertEqual(self.w.hub.MovementStatus.reason, 'EMPTY_PATH')

    def test_stalled_path_has_bounded_replans(self):
        self.w.stuck = True
        self.assertFalse(self.move().result)
        self.assertEqual(self.w.computes, 3)
        self.assertEqual(self.w.hub.MovementStatus.reason, 'STALLED')
        self.assertLess(self.w.time, 10)

    def test_cancel_after_compute_prevents_first_walk_command(self):
        self.w.onCompute = self.api.cancelMove
        self.assertFalse(self.move().result)
        # cancel's one MoveTo(currentPosition) is a stop, not a waypoint command.
        self.assertLessEqual(self.w.nativeCalls, 1)
        self.assertEqual(self.w.hrp.Position.X, 0)
        self.assertFalse(self.api.isMoveActive())

    def test_cancel_in_flight_stops_and_returns_false(self):
        h = self.w.start(self.w, self.cf.new(40, 0, 0), False)
        self.api.cancelMove()
        calls = self.w.nativeCalls
        self.w.resume(self.w, h)
        self.assertFalse(h.result)
        self.assertEqual(calls, self.w.nativeCalls)
        self.assertFalse(self.api.isMoveActive())

    def test_character_change_invalidates_old_route(self):
        h = self.w.start(self.w, self.cf.new(40, 0, 0), False)
        self.w.swap(self.w, False)
        self.w.resume(self.w, h)
        self.assertFalse(h.result)
        self.assertFalse(self.api.isMoveActive())

    def test_external_displacement_stops_instead_of_chasing(self):
        h = self.w.start(self.w, self.cf.new(40, 0, 0), False)
        self.w.hrp.CFrame = self.cf.new(25, 0, 0)
        self.w.resume(self.w, h)
        self.assertFalse(h.result)
        self.assertEqual(self.w.hub.MovementStatus.reason, 'DISPLACEMENT_PAUSE')
        self.assertEqual(len(self.w.hrp.writes), 1)  # injected displacement only
        self.assertEqual(len(self.w.hub.GroundedMovementSafety.events), 1)

    def test_three_recent_displacements_latch_stop_across_requests(self):
        for _ in range(3):
            h = self.w.start(self.w, self.cf.new(self.w.hrp.Position.X+40, 0, 0), False)
            self.w.hrp.CFrame = self.cf.new(self.w.hrp.Position.X+20, 0, 0)
            self.w.resume(self.w, h)
            self.assertFalse(h.result)
            self.w.time += 2.1
        self.assertTrue(self.w.hub.GroundedMovementSafety.blocked)
        computes = self.w.computes
        self.assertFalse(self.move(200).result)
        self.assertEqual(self.w.computes, computes)

    def test_jump_uses_humanoid_not_teleport(self):
        self.w.jump = True
        self.assertTrue(self.move().result)
        self.assertTrue(self.w.char.hum.Jump)
        self.assertEqual(len(self.w.hrp.writes), 0)

    def test_mode_change_cancels_route(self):
        h = self.w.start(self.w, self.cf.new(40, 0, 0), False)
        self.w.config.ui.groundedMovement = False
        self.w.resume(self.w, h)
        self.assertFalse(h.result)
        self.assertFalse(self.api.isMoveActive())


class GroundedIntegrationTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)

    def combat(self, code):
        self.lua.execute(COMBAT_ENV+COMBAT_CODE+'''
EldforgeHub.isGroundedMovement=function()return true end
EldforgeHub.moveToCFrame=function(cf,instant,valid)walkCalls=(walkCalls or 0)+1;assert(not instant);assert(valid());return true end
''' + code)

    def test_combat_render_does_not_write_or_hover(self):
        self.combat("m=newMob(0,0,0);TEST.step(m);local before=writes;render(1/60);assert(writes==before);assert(not physics.Combat);assert(not noclip.Combat)")

    def test_distant_combat_uses_native_without_report_hook_dependency(self):
        self.combat("S.farm.movementGuard=true;EldforgeHub.ensureNamecallHook=function()error('must not install')end;m=newMob(100,0,0);TEST.step(m);assert(walkCalls==1);assert(writes==0)")

    def test_above_mode_projects_to_behind_and_sky_heal_cannot_fly(self):
        self.combat("S.farm.posMode='Above';m=newMob(0,0,0);TEST.step(m);assert(walkCalls==1);hum.Health=20;assert(not TEST.heal());assert(not CombatState.inSkyHeal)")

    def test_snapback_bridge_does_not_reintroduce_noclip(self):
        self.lua.execute(BRIDGE_ENV+BRIDGE+'''
EldforgeHub.isGroundedMovement=function()return true end
updateSnapbackPhysicsBridge()
for _,c in ipairs(world.calls)do assert(not c.on)end
''')

    def test_native_mode_prevents_flight_and_manual_noclip_writes(self):
        self.lua.execute(FLIGHT_ENV+WRITER+'''
EldforgeHub.isGroundedMovement=function()return true end
S.player.noclip=true;world.keys.W=true
updateFlightMovement(1/60)
assert(world.root.Position.Magnitude==0)
assert(not world.noclip.Player and not world.physics.Fly)
''')


if __name__ == '__main__':
    unittest.main()
