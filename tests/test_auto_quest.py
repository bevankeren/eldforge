"""Unit tests for the reworked Eldforge Auto Quest engine in src/06_quests_activities.lua."""
from pathlib import Path
import unittest
from lupa import LuaRuntime

ROOT = Path(__file__).resolve().parents[1]
QUEST_SRC = (ROOT / "src/06_quests_activities.lua").read_text(encoding="utf-8")


class AutoQuestTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)

    def _compile_harness(self, setup_lua=""):
        code = f"""
        function makeVec(x, y, z)
            return setmetatable({{ X = x or 0, Y = y or 0, Z = z or 0, Magnitude = 0 }}, {{
                __sub = function(a, b)
                    local dx, dy, dz = a.X - b.X, a.Y - b.Y, a.Z - b.Z
                    return {{ Magnitude = math.sqrt(dx*dx + dy*dy + dz*dz) }}
                end,
            }})
        end
        Vector3 = {{ new = makeVec }}
        CFrame = {{
            new = function(x, y, z)
                if type(x) == "table" then return {{ Position = x }} end
                return {{ Position = makeVec(x or 0, y or 0, z or 0) }}
            end,
            lookAt = function(a) return {{ Position = a }} end,
        }}
        Workspace = {{
            FindFirstChild = function() return nil end,
            GetServerTimeNow = function() return 100 end,
        }}
        ReplicatedStorage = {{ FindFirstChild = function() return nil end }}
        HttpService = {{ JSONDecode = function(_, s) return s end }}
        LocalPlayer = {{
            UserId = 1,
            GetAttribute = function() return false end,
            FindFirstChild = function() return nil end,
        }}
        task = {{ wait = function() end, spawn = function(f) return f end }}
        math.clamp = function(v, lo, hi) return math.max(lo, math.min(hi, v)) end
        typeof = type
        EldforgeHub = {{
            S = {{
                ui = {{ safeGlide = false }},
                farm = {{ enabled = false }},
                quests = {{
                    autoStoryQuest = false,
                    autoAcceptQuests = true,
                    autoInteractSpots = true,
                    autoTurnIn = true,
                    autoMiniEvents = true,
                    fallbackGuildLvl = true,
                    storyMode = "Auto All (Tutorial + Story + Guild)",
                }},
            }},
            ELD = {{ ZONES = {{}}, BOSSES = {{}} }},
            Combat = {{}},
            isAliveEpoch = function() return true end,
            regConn = function(c) return c end,
            regCleanup = function(c) return c end,
            spawnLoop = function() end,
            getChar = function() return {{}} end,
            getHRP = function() return {{ Position = makeVec(0, 0, 0) }} end,
            getModelPos = function() return nil end,
            isMobAlive = function() return false end,
            getMobDisplayName = function() return "" end,
            getAllMobs = function() return {{}} end,
            isLocalAlive = function() return true end,
            getAddonRemote = function() return nil end,
            getPlayerDataFolder = function() return nil end,
            getStatVal = function() return 10 end,
            findGroundY = function(_, _, y) return y or 0 end,
            moveToCFrame = function() return true end,
            triggerPrompt = function() return true end,
            notify = function() end,
        }}
        {setup_lua}
        """
        self.lua.execute(code)

    def test_reworked_source_uses_dlg_quest_and_arrival_guard(self):
        self.assertIn("dlg.Quest or dlg.QuestId or specificQuestId", QUEST_SRC)
        self.assertIn("activeQuestStepMap", QUEST_SRC)
        self.assertIn("arePrereqsMet", QUEST_SRC)
        self.assertIn("handleLearnObjective", QUEST_SRC)
        self.assertIn("handleBrewObjective", QUEST_SRC)
        self.assertIn("handleInteractObjective", QUEST_SRC)
        self.assertIn("handleEventObjective", QUEST_SRC)
        self.assertIn('lastKind == "Done"', QUEST_SRC)
        self.assertIn('herb_honeycomb    = { kind = "Herb", target = "Herb_honeycomb" }', QUEST_SRC)

    def test_module_loads_cleanly_in_lua_stub(self):
        self._compile_harness()
        self.lua.execute(QUEST_SRC)
        qs = self.lua.globals().EldforgeHub.QuestsState
        self.assertEqual(qs.storyQuestName, "Idle")
        self.assertTrue(callable(self.lua.globals().EldforgeHub.acceptSpecificStoryQuest))
        self.assertTrue(callable(self.lua.globals().EldforgeHub.completeTutorialStepNow))

    def test_accept_specific_story_quest_uses_dlg_quest_and_travel_checks(self):
        setup = """
        called = {}
        local sqFn = {
            IsA = function(_, cls) return cls == "RemoteFunction" end,
            InvokeServer = function(_, cmd, arg1)
                table.insert(called, { cmd = cmd, arg = arg1 })
                if cmd == "Talk" then
                    return { Kind = "Offer", Quest = "RookieKit", Title = "A Rookie's Kit" }
                elseif cmd == "Accept" then
                    return { Ok = true }
                elseif cmd == "Markers" then
                    return true
                end
            end,
        }
        EldforgeHub.getAddonRemote = function(name)
            if name == "SideQuestsFn" then return sqFn end
            return nil
        end
        EldforgeHub.getHRP = function()
            return { Position = { X = 1696.7, Y = -18.8, Z = 343.5 } }
        end
        -- Stub Vector3 subtraction / Magnitude
        local function makeVec(x, y, z)
            return setmetatable({ X = x, Y = y, Z = z }, {
                __sub = function(a, b)
                    local dx, dy, dz = a.X - b.X, a.Y - b.Y, a.Z - b.Z
                    return { Magnitude = math.sqrt(dx*dx + dy*dy + dz*dz) }
                end,
            })
        end
        Vector3.new = makeVec
        CFrame.new = function(x, y, z)
            if type(x) == "table" then return { Position = x } end
            return { Position = makeVec(x or 0, y or 0, z or 0) }
        end
        EldforgeHub.getHRP = function() return { Position = makeVec(1696.7, -18.8, 343.5) } end
        ReplicatedStorage.FindFirstChild = function(_, n)
            if n == "RojoShared" then
                return {
                    FindFirstChild = function(_, m)
                        if m == "SideQuestData" then return { __mock = true } end
                    end
                }
            end
        end
        local oldRequire = require
        require = function(m)
            if type(m) == "table" and m.__mock then
                return {
                    Order = { "RookieKit" },
                    Quests = { RookieKit = { Id = "RookieKit", Name = "A Rookie's Kit", Giver = "Greta Ashford", MinLevel = 4 } },
                    Spots = {},
                }
            end
            return oldRequire(m)
        end
        """
        self._compile_harness(setup)
        self.lua.execute(QUEST_SRC)
        self.lua.execute('EldforgeHub.acceptSpecificStoryQuest("01. [Lv.4] A Rookie\'s Kit (RookieKit)")')
        called = self.lua.globals().called
        cmds = [(called[i].cmd, called[i].arg) for i in range(1, len(called) + 1)]
        self.assertIn(("Talk", "Greta Ashford"), cmds)
        self.assertIn(("Accept", "RookieKit"), cmds)

    def test_guild_board_options_and_easiest_first_scoring(self):
        self.assertIn("getGuildHuntOptions", QUEST_SRC)
        self.assertIn("Auto (Easiest)", QUEST_SRC)
        self.assertIn("preferHuntTarget", QUEST_SRC)
        self.assertIn("h.Available ~= false", QUEST_SRC)
        setup = """
        EldforgeHub.getAddonRemote = function(name)
            if name == "GuildBoardFn" then
                return {
                    IsA = function(_, c) return c == "RemoteFunction" end,
                    InvokeServer = function(_, op)
                        if op == "State" then
                            return {
                                Rank = "F", Done = 0, Total = 5,
                                Hunts = {
                                    { Id = "F_Calf", Mob = "Calf", Level = 5, Count = 6, Status = "open", Available = true },
                                    { Id = "F_Slime", Mob = "Slime", Level = 1, Count = 6, Status = "open", Available = true },
                                }
                            }
                        end
                    end
                }
            end
        end
        """
        self._compile_harness(setup)
        self.lua.execute(QUEST_SRC)
        opts = self.lua.execute("return EldforgeHub.getGuildHuntOptions()")
        vals = [opts[i] for i in range(1, len(opts) + 1)]
        self.assertEqual(vals[0], "Auto (Easiest)")
        self.assertIn("F_Slime · Slime (Lv.1)", vals)
        self.assertIn("F_Calf · Calf (Lv.5)", vals)


if __name__ == "__main__":
    unittest.main()
