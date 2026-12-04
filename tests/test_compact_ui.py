"""Execute the real UI module against a small UI library contract stub."""
from pathlib import Path
import re
import unittest
from lupa import LuaRuntime

ROOT = Path(__file__).resolve().parents[1]
UI = (ROOT / 'src/10_ui_builder.lua').read_text(encoding='utf-8')
CORE = (ROOT / 'src/01_core_state.lua').read_text(encoding='utf-8')
STATE = CORE.split('local S = ', 1)[1].split('-- COLOR THEMES', 1)[0]
STATE = STATE[:STATE.rfind('-- ============================================================================')]

STUB = r'''
controls, buttons, tabs, labels = {}, {}, {}, {}
local function noop() end
local function node()
    return setmetatable({}, {__index=function(_,key)
        return function() return node() end
    end})
end
local function control(id, info, kind)
    assert(not controls[id], 'duplicate control '..id)
    local c = {info=info, Type=kind, Value=info.Default}
    if kind == 'Dropdown' and info.Multi then
        c.Value={}
        for _, label in ipairs(info.Default or {}) do c.Value[label]=true end
    end
    function c:SetValue(v) self.Value=v; if info.Callback then info.Callback(v) end end
    function c:SetValues(v) self.info.Values=v end
    function c:AddKeyPicker(k, i) return control(k,i,'KeyPicker') end
    controls[id]=c
    if kind == 'Toggle' then Library.Toggles[id]=c else Library.Options[id]=c end
    -- Deliberately emulate a library that calls callbacks during construction.
    if kind == 'Dropdown' and info.Multi and info.Callback then info.Callback(c.Value) end
    return c
end
local function box()
    local b=node()
    function b:AddToggle(id,i) return control(id,i,'Toggle') end
    function b:AddDropdown(id,i) return control(id,i,'Dropdown') end
    function b:AddSlider(id,i) assert(type(i.Default)=='number', id); return control(id,i,'Slider') end
    function b:AddInput(id,i) return control(id,i,'Input') end
    function b:AddLabel(text) local l={Text=text}; function l:SetText(v)self.Text=v end; labels[#labels+1]=l;return l end
    function b:AddButton(i) buttons[i.Text]=i.Func; return node() end
    function b:AddDependencyBox() return box() end
    return b
end
local function tab(name)
    local t=node(); tabs[#tabs+1]=name
    function t:AddLeftGroupbox() return box() end
    function t:AddRightGroupbox() return box() end
    return t
end
Library={Toggles={},Options={},ScreenGui=node()}
function Library:CreateWindow()
    local w=node()
    function w:AddCategory()
        local c=node(); function c:AddTab(name) return tab(name) end;return c
    end
    return w
end
UDim2={fromOffset=noop}; Enum={KeyCode={RightShift=1}}
RunService={RenderStepped={Connect=function()return node()end}}
LocalPlayer={GetAttribute=function()return nil end}
HttpService={}
task={wait=noop, cancel=noop, spawn=function(fn,...)return fn(...)end}
function warn(v) error(v) end
math.round=function(v)return math.floor(v+.5)end
PE={records={},learnedCount=0,catalogCount=300,totalBlocks=0,perfectBlocks=0,totalDodges=0,perfectDodges=0}
calls={reset=0,lighting=0,cancel=0,hold=0,travel=nil}
EldforgeHub={Library=Library,S=S,PE=PE,THEMES={Default={}},Toggles={},
    ELD={MOB_NAMES={'Slime'},ZONES={{name='Hearthvale'}},BOSSES={{name='Stag King'}},PLACES={{name='Dock'}},SERVICES={{name='Shop'}}},
    applyTheme=noop,isAliveEpoch=function()return true end,regConn=function(c)return c end,
    spawnLoop=function(_,fn) heartbeat=fn;return {} end,
    getPingSec=function()return .05 end,getStatVal=function()return 1 end,
    getEquippedToolInfo=function()return 'Sword' end,notify=noop,
    getStoryQuestOptions=function()return {'Quest'} end,getNPCList=function()return {'Bram'} end,
    ensureNamecallHook=noop,
    resetCombatMovement=function()calls.reset=calls.reset+1 end,
    cancelMove=function()calls.cancel=calls.cancel+1 end,clearCombatHold=function()calls.hold=calls.hold+1 end,
    setFullBrightEnabled=function(v)calls.lighting=calls.lighting+1;S.vis.fullBright=v end,
    teleportToPlace=function(v)calls.travel='place:'..v end,
    teleportToNPC=function(v)calls.travel='npc:'..v end,
}
'''


class CompactUITests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute('S = '+STATE)
        self.lua.execute(STUB)
        self.lua.execute(UI)
        self.assertIsNone(self.lua.globals()._G.__EldforgeUIErr)

    def run_lua(self, code):
        return self.lua.execute(code)

    def test_compact_budget_and_engine_values_unchanged(self):
        self.assertEqual(UI.count(':AddToggle('), 23)
        self.assertEqual(UI.count(':AddSlider('), 16)
        self.assertNotIn('Beverly Hub', UI)
        self.assertNotIn('compact-1', UI)
        self.assertNotIn('Movement guard', UI)
        self.assertNotIn('Uses observed strike cues', UI)
        self.run_lua('assert(#tabs==9); assert(S.farm.dist==7); assert(S.ui.glideSpeed==145); assert(S.player.acReportGuard); assert(not S.farm.enabled); assert(not S.player.flyEnabled); assert(controls.ParryVisualizer~=nil); assert(controls.ParryTimingOffset~=nil); assert(controls.ParryLeadMs~=nil); assert(controls.ParryHoldMs~=nil); assert(controls.ParryHitboxPad~=nil); assert(controls.PreferHuntTarget~=nil)')

    def test_all_flag_fields_exist_and_are_boolean(self):
        # A misspelled field must not quietly become a new setting.
        for state, entries in re.findall(r'bindFlags\([^\n]*?S\.(\w+),\s*\{(.*?)\}\s*(?:,|\))', UI, re.S):
            for field in re.findall(r'\{\s*"[^"]+",\s*"([^"]+)"', entries):
                self.run_lua(f'assert(type(S.{state}.{field})=="boolean", "{state}.{field}")')

    def test_auto_kill_toggle_and_range_are_wired_without_enabling_farm(self):
        self.run_lua('''
assert(not S.farm.instaKill)
controls.AutoInstaKill:SetValue(true)
assert(S.farm.instaKill and not S.farm.enabled)
controls.InstaKillRange:SetValue(75)
assert(S.farm.instaKillRange==75)
controls.AutoInstaKill:SetValue(false)
assert(not S.farm.instaKill)
assert(buttons['Kill Nearby NPCs (Manual)']==nil)
''')

    def test_every_multi_default_matches_current_state(self):
        self.run_lua('''
assert(controls.FarmActions.Value.Primary)
assert(controls.HarvestTargets.Value.Herbs==S.gather.herbs or (not controls.HarvestTargets.Value.Herbs and not S.gather.herbs))
assert(controls.ParryTargets.Value.Mobs and controls.ParryTargets.Value.Players)
for _, c in pairs(controls) do
 if c.info.Multi then
  for _, label in ipairs(c.info.Default) do assert(type(label)=='string' and c.Value[label]) end
 end
end
''')

    def test_attack_gather_split_and_hidename_selections(self):
        self.run_lua('''
controls.FarmActions:SetValue({Primary=true,Skills=true})
assert(S.farm.autoAttack and S.farm.autoSkills and S.farm.autoEquip and not S.farm.autoHeavy)
controls.MineEnabled:SetValue(true)
assert(S.gather.mineEnabled and S.gather.enabled)
controls.MineOres:SetValue({["Iron Ore"]=true,["Mithril Ore"]=true})
assert(S.gather.oreTargets["Iron Ore"] and S.gather.oreTargets["Mithril Ore"] and not S.gather.oreTargets["Copper Ore"])
controls.ChopEnabled:SetValue(true)
controls.ChopTrees:SetValue({Pine=true})
assert(S.gather.chopEnabled and S.gather.treeTargets.Pine and not S.gather.treeTargets.Oak)
controls.MineEnabled:SetValue(false)
controls.ChopEnabled:SetValue(false)
assert(not S.gather.enabled)
controls.HarvestEnabled:SetValue(true)
controls.HarvestTargets:SetValue({["Coin chests"]=true})
controls.HarvestHerbs:SetValue({Glowcap=true,Emberthorn=true})
assert(S.gather.harvestEnabled and S.gather.enabled and S.gather.coinChests and not S.gather.herbs)
assert(S.gather.herbTargets.Glowcap and S.gather.herbTargets.Emberthorn and not S.gather.herbTargets.Moss)
controls.HarvestEnabled:SetValue(false)
assert(not S.gather.enabled)
controls.HideName:SetValue(true)
assert(S.ui.hideName)
heartbeat()
assert(labels[#labels-1].Text:find("Hidden"))
''')

    def test_parry_filters_invert_ignore_flags(self):
        self.run_lua('controls.ParryTargets:SetValue({Mobs=true}); assert(not S.parry.ignoreMobs and S.parry.ignorePlayers); controls.ParryTargets:SetValue({}); assert(S.parry.ignoreMobs and S.parry.ignorePlayers)')

    def test_jump_override_keeps_numeric_height(self):
        self.run_lua('local height=S.player.jumpHeight; controls.MovementOverrides:SetValue({["Jump height"]=true}); assert(S.player.jhEnabled and type(S.player.jumpHeight)=="number" and S.player.jumpHeight==height)')

    def test_fullbright_restore_callback(self):
        self.run_lua('controls.CameraOptions:SetValue({["Full bright"]=true}); controls.CameraOptions:SetValue({}); assert(calls.lighting==2 and not S.vis.fullBright)')

    def test_travel_category_and_dispatch(self):
        self.run_lua('controls.TravelKind:SetValue("Boss"); assert(controls.TravelDestination.Value=="Stag King"); buttons.Travel(); assert(calls.travel=="place:Stag King"); controls.TravelKind:SetValue("NPC"); buttons.Travel(); assert(calls.travel=="npc:Bram")')

    def test_master_stop_and_fast_m1_callbacks(self):
        self.run_lua('controls.FarmEnabled:SetValue(true); controls.FastM1:SetValue(true); controls.FarmEnabled:SetValue(false); assert(calls.reset==2 and calls.cancel==1 and calls.hold==1)')

    def test_heartbeat_runs_without_missing_controls(self):
        self.run_lua('heartbeat(); assert(labels[1].Text:find("Target"))')

    def test_config_migration_and_new_value_precedence(self):
        migration = UI.split('    -- Translate old toggle profiles',1)[1].split('\n',1)[1].split('    -- END COMPACT CONFIG MIGRATION',1)[0]
        fn=self.lua.execute(migration+'\nlegacyBindings={AutoAttackM1={id="FarmActions",label="Primary"}, ParryIgnoreMobs={id="ParryTargets",label="Mobs",inverse=true}}; return migrateCompactConfig')
        old=self.lua.eval('{objects={{idx="AutoAttackM1",type="Toggle",value=false},{idx="ParryIgnoreMobs",type="Toggle",value=true},{idx="SafeGlide",type="Toggle",value=false}}}')
        migrated=fn(old)
        self.lua.globals().migrated=migrated
        self.run_lua('local seen={};for _,o in ipairs(migrated.objects)do seen[o.idx]=o end;assert(not seen.FarmActions.value.Primary);assert(not seen.ParryTargets.value.Mobs);assert(seen.TravelStyle.value=="Direct")')
        new=self.lua.eval('{objects={{idx="AutoAttackM1",type="Toggle",value=false},{idx="FarmActions",type="Dropdown",value={Primary=true},multi=true}}}')
        self.assertEqual(len(fn(new).objects),2)


if __name__ == '__main__':
    unittest.main()
