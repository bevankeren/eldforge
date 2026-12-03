"""Startup policy tests; no live Roblox changes."""
from pathlib import Path
import unittest
from lupa import LuaRuntime

ROOT = Path(__file__).resolve().parents[1]
CORE = (ROOT / 'src/01_core_state.lua').read_text(encoding='utf-8')
UI = (ROOT / 'src/10_ui_builder.lua').read_text(encoding='utf-8')
START = '    local function enableAlwaysOnGuard()'
POLICY = START + UI.split(START, 1)[1].split('    -- END ALWAYS-ON GUARD POLICY', 1)[0]

class AlwaysOnGuardTests(unittest.TestCase):
    def test_guard_defaults_on(self):
        self.assertRegex(CORE, r'acReportGuard\s*=\s*true')

    def test_old_config_cannot_restore_guard_off(self):
        self.assertIn('"AcReportGuard"', UI.split('SaveManager:SetIgnoreIndexes(', 1)[1].split(')', 1)[0])

    def test_policy_runs_after_config_loading(self):
        self.assertGreater(UI.index(START), UI.index('SaveManager:LoadAutoloadConfig()'))

    def test_startup_enables_guard_without_enabling_features(self):
        lua = LuaRuntime(unpack_returned_tuples=True)
        run = lua.execute('''
S={player={acReportGuard=false},farm={enabled=false},quests={autoStoryQuest=false},gather={enabled=false}}
calls=0
Library={Toggles={AcReportGuard={SetValue=function(_,v)S.player.acReportGuard=v end}}}
EldforgeHub={ensureNamecallHook=function()calls=calls+1 end}
''' + POLICY + '\nreturn enableAlwaysOnGuard')
        run()
        g = lua.globals()
        self.assertTrue(g.S.player.acReportGuard)
        self.assertFalse(g.S.farm.enabled)
        self.assertFalse(g.S.quests.autoStoryQuest)
        self.assertFalse(g.S.gather.enabled)
        self.assertEqual(g.calls, 1)

    def test_policy_does_not_force_physics_or_movement(self):
        for token in ['PlatformStand', 'setPhysicsHold', 'setNoclipOwner', '.CFrame', 'glideSpeed', 'posMode']:
            self.assertNotIn(token, POLICY)

if __name__ == '__main__':
    unittest.main()
