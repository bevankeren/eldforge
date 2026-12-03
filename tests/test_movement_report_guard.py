"""Run the verbatim scoped movement-report installer in an isolated Lua VM.

The hook/filter mocks model function replacement and original-function returns.
No Roblox client, game remotes, or global metatable hooks are touched.
Run: python -m unittest discover -s tests -p test_movement_report_guard.py -v
"""

from pathlib import Path
from collections import Counter
import re
import unittest

from lupa import LuaRuntime


SOURCE_PATH = Path(__file__).resolve().parents[1] / "src" / "08_player_esp_safety.lua"
SOURCE = SOURCE_PATH.read_text(encoding="utf-8")
INSTALLER = "    local function ensureNamecallHook()" + SOURCE.split(
    "    local function ensureNamecallHook()", 1
)[1].split("    -- Hookless physical landing cushion", 1)[0]


HARNESS = r'''
world = {
    now=100, alive=true, registry={}, hooks={}, originals={}, hookCalls=0,
    restoreCalls=0, originalCalls={}, queries={}, filterError=nil, hookError=nil,
    badOriginal=nil, noFunctions=false,
}
os.clock = function() return world.now end
LocalPlayer = {Name='FixturePlayer',Character={Name='FixtureCharacter'}}
EldforgeHub = {
    S={farm={movementGuard=false},player={acReportGuard=false}},
    Combat={movement={guardUntil=0}},
    isAliveEpoch=function() return world.alive end,
}
function register(name, source, label)
    local fn
    local original = function(...)
        world.originalCalls[label] = (world.originalCalls[label] or 0) + 1
        return label, select('#', ...), ...
    end
    fn = function(...)
        if world.hooks[fn] then return world.hooks[fn](...) end
        return original(...)
    end
    world.originals[fn] = original
    table.insert(world.registry,{name=name,source=source,label=label,fn=fn})
    return fn
end
local prefix = 'Players.FixturePlayer.PlayerScripts.RojoClient.'
move = register('send',prefix..'MoveWatchK2611h','move')
stand = register('report',prefix..'StandStillK2511p','stand')
skip = register('skipChar',prefix..'StandStillK2511p','skip')
weapon = register('report',prefix..'WeaponFloatGuardK2511j','weapon')
driftSkip = register('skipChar',prefix..'DriftGuardK2511j','drift-skip')
driftReport = register('report',prefix..'DriftGuardK2511j','drift-report')
driftStuck = register('reportStuck',prefix..'DriftGuardK2511j','drift-stuck')
driftGhost = register('reportGhost',prefix..'DriftGuardK2511j','drift-ghost')

decoys = {
    register('send','Players.OtherPlayer.PlayerScripts.RojoClient.MoveWatchK2611h','other-player'),
    register('send',prefix..'MoveWatchK2611hExtra','source-suffix'),
    register('send','@'..prefix..'MoveWatchK2611h','source-prefix'),
    register('send',prefix..'OtherScript','other-script'),
    register('report',prefix..'StandStillK2511pExtra','stand-suffix'),
    register('helper',prefix..'MoveWatchK2611h','wrong-function-name'),
    register('skipChar','Players.OtherPlayer.PlayerScripts.RojoClient.StandStillK2511p','other-player-skip'),
    register('skipChar',prefix..'StandStillK2511pExtra','skip-source-suffix'),
    register('helper',prefix..'StandStillK2511p','skip-wrong-function-name'),
    register('report',prefix..'WeaponFloatGuardK2511jExtra','weapon-source-suffix'),
}
function filtergc(kind, options, returnOne)
    table.insert(world.queries,{kind=kind,name=options.Name,returnOne=returnOne})
    if world.filterError == options.Name then error('filter failure: '..options.Name) end
    local out={}
    if world.noFunctions then return out end
    for _,entry in ipairs(world.registry) do
        if entry.name == options.Name and entry.label ~= world.omitLabel then
            table.insert(out,entry.fn)
        end
    end
    return out
end
function debug.info(fn, mode)
    assert(mode == 's','only source inspection is expected')
    for _,entry in ipairs(world.registry) do
        if entry.fn == fn then return entry.source end
    end
    error('unknown function')
end
function hookfunction(fn, wrapper)
    local label, entryForFunction
    for _,entry in ipairs(world.registry) do
        if entry.fn == fn then label=entry.label; entryForFunction=entry end
    end
    if world.hookError == label then error('hook failure: '..label) end
    world.hookCalls=world.hookCalls+1
    world.hooks[fn]=wrapper
    if world.badOriginal == label then return nil end
    local original=world.originals[fn]
    if world.exposeOriginals and original and entryForFunction then
        local known=false
        for _,entry in ipairs(world.registry) do
            if entry.fn == original then known=true end
        end
        if not known then
            table.insert(world.registry,{
                name=entryForFunction.name,source=entryForFunction.source,
                label='original-'..label,fn=original,
            })
        end
    end
    return original
end
function restorefunction(fn)
    world.restoreCalls=world.restoreCalls+1
    world.hooks[fn]=nil
end
'''


class MovementReportGuardTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute(HARNESS)
        self.g = self.lua.globals()
        self.install = self.load_installer()

    def load_installer(self):
        return self.lua.execute(
            "local S=EldforgeHub.S\n"
            "local isAliveEpoch=EldforgeHub.isAliveEpoch\n"
            + INSTALLER + "\nreturn ensureNamecallHook"
        )

    @property
    def stats(self):
        return self.g.EldforgeHub.MovementReportStats

    def test_exact_source_and_function_name_only(self):
        self.assertTrue(self.install())
        self.assertEqual(self.g.world.hookCalls, 8)
        self.g.EldforgeHub.S.player.acReportGuard = True
        for fn in self.g.decoys.values():
            result = fn("payload")
            self.assertIsInstance(result, tuple)
            self.assertEqual(result[1:], (1, "payload"))
        self.assertEqual(self.stats.blocked, 0)
        queries = list(self.g.world.queries.values())
        self.assertEqual(Counter(q.name for q in queries), Counter(send=1, report=3, skipChar=2, reportStuck=1, reportGhost=1))
        self.assertTrue(all(q.kind == "function" and q.returnOne is False for q in queries))

    def test_inactive_original_passthrough_preserves_varargs_and_nil(self):
        self.assertTrue(self.install())
        self.assertEqual(self.g.move(7, None, "x"), ("move", 3, 7, None, "x"))
        self.assertEqual(self.g.stand(False, "y"), ("stand", 2, False, "y"))
        self.assertEqual(self.g.skip("char", None, "root"), ("skip", 3, "char", None, "root"))
        self.assertEqual(self.stats.blocked, 0)
        self.assertEqual(self.g.world.originalCalls.move, 1)

    def test_manual_active_suppresses_only_target_emitters(self):
        self.assertTrue(self.install())
        self.g.EldforgeHub.S.player.acReportGuard = True
        self.assertIsNone(self.g.move("report"))
        self.assertIsNone(self.g.stand("report"))
        self.assertEqual(self.stats.blocked, 2)
        self.assertEqual(self.stats.byScript["MoveWatchK2611h/send"], 1)
        self.assertEqual(self.stats.byScript["StandStillK2511p/report"], 1)
        self.assertIsNone(self.g.world.originalCalls.move)
        self.assertIsNone(self.g.world.originalCalls.stand)

    def test_active_skip_returns_true_without_calling_original(self):
        self.assertTrue(self.install())
        self.g.EldforgeHub.S.player.acReportGuard = True
        self.assertIs(self.g.skip("char", "humanoid", "root"), True)
        self.assertIsNone(self.g.world.originalCalls.skip)

    def test_skip_original_resumes_when_automatic_window_expires(self):
        self.assertTrue(self.install())
        self.g.EldforgeHub.S.farm.movementGuard = True
        self.g.EldforgeHub.Combat.movement.guardUntil = 110
        self.assertIs(self.g.skip("during"), True)
        self.g.world.now = 110
        self.assertEqual(self.g.skip("after", None), ("skip", 2, "after", None))

    def test_active_weapon_report_suppresses_local_owner_only(self):
        self.assertTrue(self.install())
        self.g.EldforgeHub.S.player.acReportGuard = True
        self.assertIsNone(self.g.weapon(self.g.LocalPlayer, "tool", "fix", "info"))
        self.assertIsNone(self.g.world.originalCalls.weapon)
        other = self.lua.eval("{Name='OtherPlayer'}")
        result = self.g.weapon(other, "tool", "fix", "info")
        self.assertEqual(result[:2], ("weapon", 4))
        self.assertTrue(self.lua.eval("function(a,b) return a==b end")(result[2], other))
        self.assertEqual(result[3:], ("tool", "fix", "info"))
        self.assertEqual(self.g.world.originalCalls.weapon, 1)

    def test_weapon_same_name_different_owner_still_passes_through(self):
        self.assertTrue(self.install())
        self.g.EldforgeHub.S.player.acReportGuard = True
        same_name = self.lua.eval("{Name='FixturePlayer'}")
        result = self.g.weapon(same_name, "tool", "fix", "info")
        self.assertEqual(result[:2], ("weapon", 4))
        self.assertEqual(self.stats.blocked, 0)

    def test_inactive_weapon_local_owner_preserves_original(self):
        self.assertTrue(self.install())
        result = self.g.weapon(self.g.LocalPlayer, "tool", None, "info")
        self.assertEqual(result[:2], ("weapon", 4))
        self.assertEqual(result[3:], ("tool", None, "info"))
        self.assertEqual(self.stats.blocked, 0)

    def test_absent_optional_weapon_closure_does_not_block_readiness(self):
        self.g.world.omitLabel = "weapon"
        self.assertTrue(self.install())
        self.assertEqual(self.g.world.hookCalls, 7)

    def test_absent_required_skip_closure_returns_false(self):
        self.g.world.omitLabel = "skip"
        self.assertFalse(self.install())
        self.assertIsNone(self.stats.installed["StandStillK2511p/skipChar"])

    def test_failed_required_skip_hook_returns_false(self):
        self.g.world.hookError = "skip"
        self.assertFalse(self.install())
        self.assertIn("hook failure: skip", self.stats.lastError)

    def test_automatic_scope_expires_at_guard_until(self):
        self.assertTrue(self.install())
        self.g.EldforgeHub.S.farm.movementGuard = True
        self.g.EldforgeHub.Combat.movement.guardUntil = 110
        self.assertIsNone(self.g.move("during"))
        self.g.world.now = 110
        self.assertEqual(self.g.move("expired"), ("move", 1, "expired"))
        self.assertEqual(self.stats.blocked, 1)

    def test_future_scope_does_not_override_disabled_movement_guard(self):
        self.assertTrue(self.install())
        self.g.EldforgeHub.Combat.movement.guardUntil = 110
        self.assertEqual(self.g.move("disabled"), ("move", 1, "disabled"))
        self.assertEqual(self.stats.blocked, 0)

    def test_dead_epoch_passes_through_even_when_manual_enabled(self):
        self.assertTrue(self.install())
        self.g.EldforgeHub.S.player.acReportGuard = True
        self.g.world.alive = False
        self.assertEqual(self.g.move("old-epoch"), ("move", 1, "old-epoch"))

    def test_manual_guard_works_without_combat_scope(self):
        self.assertTrue(self.install())
        self.g.EldforgeHub.Combat = None
        self.g.EldforgeHub.S.player.acReportGuard = True
        self.assertIsNone(self.g.move("manual"))

    def test_disabled_guard_after_activation_restores_passthrough(self):
        self.assertTrue(self.install())
        self.g.EldforgeHub.S.player.acReportGuard = True
        self.assertIsNone(self.g.move("blocked"))
        self.g.EldforgeHub.S.player.acReportGuard = False
        self.assertEqual(self.g.move("pass"), ("move", 1, "pass"))
        self.assertEqual(self.stats.blocked, 1)

    def test_repeated_install_is_singleton(self):
        self.assertTrue(self.install())
        self.assertTrue(self.install())
        self.assertEqual(self.g.world.hookCalls, 8)
        self.g.EldforgeHub.S.player.acReportGuard = True
        self.g.move("one-wrapper")
        self.assertEqual(self.stats.blocked, 1)

    def test_repeated_install_does_not_hook_enumerated_original_clones(self):
        self.g.world.exposeOriginals = True
        self.assertTrue(self.install())
        self.assertEqual(self.g.world.hookCalls, 8)
        clones = [entry for entry in self.g.world.registry.values()
                  if entry.label.startswith("original-")]
        self.assertEqual(len(clones), 8)
        self.assertTrue(self.install())
        self.assertTrue(self.install())
        self.assertEqual(self.g.world.hookCalls, 8)
        self.assertEqual(self.g.move("one-original"), ("move", 1, "one-original"))

    def test_preversion_registry_is_restored_once_and_counts_are_preserved(self):
        self.lua.execute("""
            _G.__BeverlyMovementReportHooks = {[move]='MoveWatchK2611h'}
            _G.__BeverlyMovementReportStats = {
                blocked=7,byScript={legacy=7},installed={stale=true},
            }
            world.hooks[move] = function() return 'legacy-wrapper' end
        """)
        self.assertTrue(self.install())
        self.assertEqual(self.g.world.restoreCalls, 1)
        self.assertEqual(self.g["__BeverlyMovementReportHookVersion"], 4)
        self.assertEqual(self.stats.blocked, 7)
        self.assertEqual(self.stats.byScript.legacy, 7)
        self.assertIsNone(self.stats.installed.stale)
        self.assertEqual(self.g.move("migrated"), ("move", 1, "migrated"))
        self.assertTrue(self.install())
        self.assertEqual(self.g.world.restoreCalls, 1)
        self.assertEqual(self.g.world.hookCalls, 8)

    def test_migration_does_not_reuse_stale_required_skip_readiness(self):
        self.lua.execute("""
            _G.__BeverlyMovementReportHookVersion = 1
            _G.__BeverlyMovementReportHooks = {}
            _G.__BeverlyMovementReportStats = {
                blocked=0,byScript={},installed={
                    ['MoveWatchK2611h/send']=true,
                    ['StandStillK2511p/skipChar']=true,
                },
            }
            world.omitLabel='skip'
        """)
        self.assertFalse(self.install())
        self.assertIsNone(self.stats.installed["StandStillK2511p/skipChar"])

    def test_reload_reuses_hooks_but_uses_new_state_callback(self):
        self.assertTrue(self.install())
        old_state = self.g.EldforgeHub.S
        self.g.EldforgeHub.S = self.lua.eval(
            "{farm={movementGuard=false},player={acReportGuard=true}}"
        )
        reload_install = self.load_installer()
        self.assertTrue(reload_install())
        old_state.player.acReportGuard = False
        self.assertIsNone(self.g.move("new-state"))
        self.assertEqual(self.g.world.hookCalls, 8)
        self.assertEqual(self.stats.blocked, 1)
        self.g.EldforgeHub.S.player.acReportGuard = False
        self.assertEqual(self.g.move("pass"), ("move", 1, "pass"))

    def test_glide_scope_covers_client_pull_without_farm_window(self):
        self.g.EldforgeHub.isMoveActive=self.lua.eval("function()return world.glideActive==true end")
        self.g.world.glideActive=True
        self.g.EldforgeHub.S.farm.movementGuard=True
        self.assertTrue(self.install())
        self.assertIs(self.g.skip("char","hum","root"),True)
        self.assertEqual(self.stats.scope,"glide")
        self.assertEqual(self.stats.pullChecksBypassed,1)
        self.assertIsNone(self.g.world.originalCalls.skip)

    def test_glide_end_restores_original_predicate(self):
        self.g.EldforgeHub.isMoveActive=self.lua.eval("function()return world.glideActive==true end")
        self.g.EldforgeHub.S.farm.movementGuard=True
        self.g.world.glideActive=True
        self.install()
        self.assertIs(self.g.skip("during"),True)
        self.g.world.glideActive=False
        self.assertEqual(self.g.skip("after"),("skip",1,"after"))

    def test_flight_scope_covers_client_pull_without_farm_window(self):
        self.g.EldforgeHub.S.farm.movementGuard=True
        self.g.EldforgeHub.S.player.flyEnabled=True
        self.assertTrue(self.install())
        self.assertIs(self.g.skip("flight"),True)
        self.assertEqual(self.stats.scope,"flight")
        self.g.EldforgeHub.S.player.flyEnabled=False
        self.assertEqual(self.g.skip("ground"),("skip",1,"ground"))

    def test_automatic_scope_does_not_override_guard_toggle(self):
        self.g.EldforgeHub.isMoveActive=self.lua.eval("function()return true end")
        self.g.EldforgeHub.S.player.flyEnabled=True
        self.assertTrue(self.install())
        self.assertEqual(self.g.skip("disabled"),("skip",1,"disabled"))
        self.assertEqual(self.stats.blocked,0)

    def test_unload_disarms_glide_and_flight_scope(self):
        self.g.EldforgeHub.isMoveActive=self.lua.eval("function()return true end")
        self.g.EldforgeHub.S.farm.movementGuard=True
        self.g.EldforgeHub.S.player.flyEnabled=True
        self.install()
        self.g.world.alive=False
        self.assertEqual(self.g.skip("unloaded"),("skip",1,"unloaded"))
        self.assertEqual(self.stats.blocked,0)

    def test_client_pull_and_report_counters_are_distinct(self):
        self.install()
        self.g.EldforgeHub.S.player.acReportGuard=True
        self.assertIs(self.g.skip("pull"),True)
        self.g.move("report")
        self.assertEqual(self.stats.pullChecksBypassed,1)
        self.assertEqual(self.stats.reportsSuppressed,1)
        self.assertEqual(self.stats.blocked,2)

    def test_ready_state_exists_before_automatic_movement(self):
        self.assertTrue(self.install())
        self.assertIs(self.stats.ready,True)
        self.assertEqual(self.g.skip("idle"),("skip",1,"idle"))

    def test_drift_skip_only_bypasses_current_character(self):
        self.install();self.g.EldforgeHub.S.player.acReportGuard=True
        self.assertIs(self.g.driftSkip(self.g.LocalPlayer.Character,"hum"),True)
        self.assertEqual(self.stats.byScript["DriftGuardK2511j/skipChar"],1)
        self.assertIsNone(self.g.world.originalCalls["drift-skip"])
        result=self.g.driftSkip("another-character","hum")
        self.assertEqual(result,("drift-skip",2,"another-character","hum"))

    def test_drift_reports_only_suppress_current_character(self):
        self.install();self.g.EldforgeHub.S.player.acReportGuard=True
        for name in ["driftReport","driftStuck","driftGhost"]:
            self.assertIsNone(self.g[name](self.g.LocalPlayer.Character,None,"root"))
        self.assertEqual(self.stats.reportsSuppressed,3)
        self.assertEqual(self.g.driftGhost("other",None),("drift-ghost",2,"other",None))

    def test_drift_idle_passthrough_preserves_arguments(self):
        self.install()
        result=self.g.driftGhost(self.g.LocalPlayer.Character,None,"tail")
        self.assertEqual(result[:2],("drift-ghost",3))
        self.assertEqual(result[3:],(None,"tail"))
        self.assertEqual(self.stats.blocked,0)

    def test_drift_glide_scope_releases_when_glide_ends(self):
        self.g.EldforgeHub.isMoveActive=self.lua.eval("function()return world.glideActive==true end")
        self.g.EldforgeHub.S.farm.movementGuard=True
        self.g.world.glideActive=True;self.install()
        self.assertIs(self.g.driftSkip(self.g.LocalPlayer.Character,"hum"),True)
        self.g.world.glideActive=False
        self.assertEqual(self.g.driftSkip("after"),("drift-skip",1,"after"))

    def test_drift_required_skip_missing_is_not_ready(self):
        self.g.world.omitLabel="drift-skip"
        self.assertFalse(self.install())
        self.assertIs(self.stats.ready,False)
        self.assertIs(self.stats.advancedReady,False)

    def test_drift_optional_report_missing_is_reported_as_partial(self):
        self.g.world.omitLabel="drift-ghost"
        self.assertTrue(self.install())
        self.assertIs(self.stats.advancedReady,False)

    def test_drift_advanced_ready_requires_all_four_closures(self):
        self.assertTrue(self.install())
        self.assertIs(self.stats.advancedReady,True)
        for key in ["skipChar","report","reportStuck","reportGhost"]:
            self.assertIs(self.stats.installed["DriftGuardK2511j/"+key],True)

    def test_drift_missing_character_never_suppresses_foreign_calls(self):
        self.install();self.g.EldforgeHub.S.player.acReportGuard=True
        self.g.LocalPlayer.Character=None
        self.assertEqual(self.g.driftGhost("other"),("drift-ghost",1,"other"))
        self.assertEqual(self.stats.blocked,0)

    def test_missing_filtergc_returns_false(self):
        self.g.filtergc = None
        self.assertFalse(self.install())
        self.assertEqual(self.g.world.hookCalls, 0)

    def test_missing_hookfunction_returns_false(self):
        self.g.hookfunction = None
        self.assertFalse(self.install())
        self.assertEqual(self.g.world.hookCalls, 0)

    def test_missing_restorefunction_returns_false_before_any_hook(self):
        self.g.restorefunction = None
        self.assertFalse(self.install())
        self.assertEqual(self.g.world.hookCalls, 0)
        self.assertEqual(len(self.g.world.queries), 0)
        self.assertEqual(self.g.move("untouched"), ("move", 1, "untouched"))

    def test_no_matching_closure_returns_false(self):
        self.g.world.noFunctions = True
        self.assertFalse(self.install())
        self.assertEqual(self.g.world.hookCalls, 0)

    def test_filter_failure_reports_false_and_error(self):
        self.g.world.filterError = "send"
        self.assertFalse(self.install())
        self.assertIn("filter failure", self.stats.lastError)
        self.assertIsNone(self.stats.installed.MoveWatchK2611h)

    def test_hook_failure_reports_false_and_error(self):
        self.g.world.hookError = "move"
        self.assertFalse(self.install())
        self.assertIn("hook failure", self.stats.lastError)
        self.assertEqual(self.g.move("unhooked"), ("move", 1, "unhooked"))

    def test_invalid_original_restores_target_and_returns_false(self):
        self.g.world.badOriginal = "move"
        self.assertFalse(self.install())
        self.assertEqual(self.g.world.restoreCalls, 1)
        self.assertIn("did not return its original", self.stats.lastError)
        self.assertEqual(self.g.move("restored"), ("move", 1, "restored"))

    def test_installer_does_not_install_global_metatable_hook(self):
        self.assertIsNone(re.search(r"\bhookmetamethod\s*\(", INSTALLER))
        self.assertNotIn("getnamecallmethod", INSTALLER)
        self.assertNotIn('"__namecall"', INSTALLER)
        self.assertNotIn("getrawmetatable", INSTALLER)


if __name__ == "__main__":
    unittest.main()
