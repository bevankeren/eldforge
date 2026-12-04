"""Execute the exact registered-callback guard against scoped connection fixtures."""
from pathlib import Path
import unittest
from lupa import LuaRuntime
from test_movement_report_guard import HARNESS as REPORT_ENV, INSTALLER

SRC = (Path(__file__).resolve().parents[1]/'src/08_player_esp_safety.lua').read_text(encoding='utf-8')
CODE = SRC.split('    -- BEGIN MOVEMENT CALLBACK GUARD',1)[1].split('    -- END MOVEMENT CALLBACK GUARD',1)[0]
ENV = r'''
world={now=0,active=true,alive=true,cleanup=nil,lists={},sources={},disabled=0,enabled=0}
EldforgeHub={};LocalPlayer={Name='FixturePlayer'}
RunService={PreSimulation='PreSimulation',PostSimulation='PostSimulation',Heartbeat='Heartbeat',RenderStepped='RenderStepped'}
os.clock=function()return world.now end
function isAliveEpoch()return world.alive end
function regCleanup(fn)world.cleanup=fn end
_G.__BeverlyMovementReportState=function()return world.active end
function getconnections(s)if world.errorSignal==s then error('fixture signal failure')end;return world.lists[s] or {}end
debug.info=function(fn,mode)assert(mode=='s');return world.sources[fn]end
function add(signal,name,enabled,source)
 local fn=function()end
 world.sources[fn]=source or ('Players.FixturePlayer.PlayerScripts.RojoClient.'..name)
 local c={Function=fn,Enabled=enabled~=false}
 function c:Disable()if self.failDisable then error('fixture disable failure')end;self.Enabled=false;world.disabled=world.disabled+1 end
 function c:Enable()self.Enabled=true;world.enabled=world.enabled+1 end
 world.lists[signal]=world.lists[signal] or {};table.insert(world.lists[signal],c)
 return c
end
stand=add('PreSimulation','StandStillK2511p')
post=add('PostSimulation','StandStillK2511p')
drift=add('PreSimulation','DriftGuardK2511j')
move=add('Heartbeat','MoveWatchK2611h')
other=add('Heartbeat','MovingSpeedHandler')
foreign=add('Heartbeat','StandStillK2511p',true,'Players.Other.PlayerScripts.RojoClient.StandStillK2511p')
suffix=add('Heartbeat','StandStillK2511pExtra')
'''


class MovementCallbackGuardTests(unittest.TestCase):
    def setUp(self):
        self.lua=LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute(ENV+CODE)
        self.g=self.lua.globals()
        self.update=self.g.EldforgeHub.updateMovementCallbackGuard

    def check(self,code):
        self.lua.execute(code)

    def test_real_registered_callbacks_are_disabled_not_just_named_helpers(self):
        self.assertTrue(self.update())
        self.check('assert(not stand.Enabled and not post.Enabled and not drift.Enabled and not move.Enabled);assert(world.disabled==4)')
        self.assertEqual(self.g.EldforgeHub.MovementCallbackStats.disabled,4)

    def test_other_scripts_foreign_players_and_similar_names_are_untouched(self):
        self.update()
        self.check('assert(other.Enabled and foreign.Enabled and suffix.Enabled)')

    def test_repeated_refresh_is_idempotent(self):
        self.update();self.update();self.update(True)
        self.assertEqual(self.g.world.disabled,4)

    def test_inactive_scope_restores_only_owned_connections(self):
        self.check("preDisabled=add('Heartbeat','DriftGuardK2511j',false)")
        self.update()
        self.g.world.active=False
        self.assertFalse(self.update())
        self.check('assert(stand.Enabled and post.Enabled and drift.Enabled and move.Enabled);assert(not preDisabled.Enabled);assert(other.Enabled)')

    def test_unload_restores_original_callbacks(self):
        self.update();self.g.world.cleanup()
        self.check('assert(stand.Enabled and post.Enabled and drift.Enabled and move.Enabled);assert(world.enabled==4)')

    def test_dead_epoch_releases_callbacks(self):
        self.update();self.g.world.alive=False
        self.assertFalse(self.update())
        self.assertTrue(self.g.stand.Enabled)

    def test_missing_executor_api_cannot_claim_ready(self):
        self.g.getconnections=None
        self.assertFalse(self.update())
        self.assertFalse(self.g.EldforgeHub.MovementCallbackStats.supported)

    def test_signal_scan_failure_cannot_claim_ready(self):
        self.g.world.errorSignal='RenderStepped'
        self.assertFalse(self.update())
        self.assertIn('fixture signal failure',self.g.EldforgeHub.MovementCallbackStats.lastError)

    def test_disable_failure_cannot_claim_ready(self):
        self.g.stand.failDisable=True
        self.assertFalse(self.update())
        self.assertTrue(self.g.stand.Enabled)

    def test_missing_guard_family_is_partial_not_ready(self):
        self.check("world.lists.Heartbeat={other,foreign,suffix}")
        self.assertFalse(self.update())

    def test_new_callback_is_discovered_and_disabled(self):
        self.update()
        self.check("replacement=add('Heartbeat','MoveWatchK2611h')")
        self.g.world.now=2.1
        self.assertTrue(self.update())
        self.assertFalse(self.g.replacement.Enabled)

    def test_removed_callbacks_cannot_leave_false_positive_coverage(self):
        self.update()
        self.check("world.lists.Heartbeat={other,foreign,suffix}")
        self.g.world.now=2.1
        self.assertFalse(self.update())
        self.assertEqual(self.g.EldforgeHub.MovementCallbackStats.discovered,3)

    def test_external_reenable_is_rearmed_without_rescanning(self):
        self.update();self.g.stand.Enabled=True
        self.assertTrue(self.update())
        self.assertFalse(self.g.stand.Enabled)

    def test_guard_does_not_modify_speed_positions_or_global_metatables(self):
        for token in ['.CFrame =','.WalkSpeed =','hookmetamethod','__namecall','FireServer','SetAttribute']:
            self.assertNotIn(token,CODE)

    def test_closure_hooks_alone_cannot_claim_full_readiness(self):
        lua=LuaRuntime(unpack_returned_tuples=True)
        install=lua.execute(REPORT_ENV+'''
EldforgeHub.updateMovementCallbackGuard=function()return false end
local S=EldforgeHub.S
local function isAliveEpoch()return world.alive end
''' + INSTALLER+'\nreturn ensureNamecallHook')
        self.assertFalse(install())
        stats=lua.globals().EldforgeHub.MovementReportStats
        self.assertTrue(stats.closureReady)
        self.assertFalse(stats.ready)


if __name__=='__main__':
    unittest.main()
