"""Verify Auto Harvest herb filtering and Auto Guild Quest zone patrol rotation."""
from pathlib import Path
import unittest
from lupa import LuaRuntime

ROOT = Path(__file__).resolve().parents[1]
QUEST_SRC = (ROOT / "src/06_quests_activities.lua").read_text(encoding="utf-8")


class HarvestAndQuestPatrolTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute(
            r"""
            function makeVec(x, y, z)
                local v = { X = x or 0, Y = y or 0, Z = z or 0 }
                local mag = math.sqrt(v.X * v.X + v.Y * v.Y + v.Z * v.Z)
                v.Magnitude = mag
                return setmetatable(v, {
                    __index = function(t, k)
                        if k == "Unit" then
                            local m = t.Magnitude
                            if m < 1e-6 then return makeVec(0, 0, 0) end
                            return makeVec(t.X / m, t.Y / m, t.Z / m)
                        end
                    end,
                    __add = function(a, b) return makeVec(a.X + b.X, a.Y + b.Y, a.Z + b.Z) end,
                    __sub = function(a, b) return makeVec(a.X - b.X, a.Y - b.Y, a.Z - b.Z) end,
                    __mul = function(a, s)
                        if type(a) == "number" then return makeVec(s.X * a, s.Y * a, s.Z * a) end
                        return makeVec(a.X * s, a.Y * s, a.Z * s)
                    end,
                })
            end
            Vector3 = { new = makeVec }
            CFrame = {
                new = function(x, y, z)
                    if type(x) == "table" then return { Position = x } end
                    return { Position = makeVec(x or 0, y or 0, z or 0) }
                end,
                lookAt = function(a) return { Position = a } end,
            }
            local worldZones = {
                Zones = {
                    Viperstone = {
                        Poly = {
                            { -584, 875 }, { -584, 787 }, { -541, 689 }, { -497, 645 },
                            { -257, 842 }, { -137, 1169 }, { 256, 1464 }, { 245, 1846 },
                            { 169, 2010 }, { -224, 1944 }, { -410, 1879 }, { -432, 1780 },
                        },
                    },
                },
                Mobs = {
                    Viperstone = { { "Scorpion", 18, 22 }, { "Centipede", 22, 26 } },
                },
            }
            local herbData = {
                Herbs = {
                    moss = { Name = "Moss", Level = 1 },
                    glowcap = { Name = "Glowcap", Level = 10 },
                    emberthorn = { Name = "Emberthorn", Level = 20 },
                },
            }
            local function makeNode(name, attrs, pos)
                local inst = { Name = name, attrs = attrs or {}, pos = pos or makeVec(10, 0, 10), Parent = true }
                function inst:GetAttribute(k) return self.attrs[k] end
                function inst:IsA(cls) return cls == "Model" end
                function inst:GetPivot() return { Position = self.pos } end
                local pp = { Enabled = true, MaxActivationDistance = 8 }
                function pp:IsA(cls) return cls == "ProximityPrompt" end
                pp.Parent = {
                    IsA = function(_, cls) return cls == "BasePart" end,
                    Position = inst.pos,
                }
                function inst:FindFirstChildWhichIsA(cls)
                    if cls == "ProximityPrompt" then return pp end
                    return nil
                end
                return inst
            end
            herbNodesList = {
                makeNode("Herb_moss", { HerbId = "moss" }, makeVec(5, 0, 5)),
                makeNode("Herb_glowcap", { HerbId = "glowcap" }, makeVec(25, 0, 25)),
                makeNode("Herb_emberthorn", { HerbId = "emberthorn" }, makeVec(45, 0, 45)),
            }
            wildPointsList = {}
            local function makeFolder(childrenFn)
                return {
                    GetChildren = childrenFn,
                    FindFirstChild = function() return nil end,
                }
            end
            Workspace = {
                GetServerTimeNow = function() return 100 end,
                FindFirstChild = function(_, name)
                    if name == "HerbNodes" then
                        return makeFolder(function() return herbNodesList end)
                    elseif name == "Spawners" then
                        return {
                            FindFirstChild = function(_, sub)
                                if sub == "WildPoints" then
                                    return {
                                        GetChildren = function()
                                            return { { GetChildren = function() return wildPointsList end } }
                                        end,
                                    }
                                end
                                return nil
                            end,
                        }
                    end
                    return nil
                end,
            }
            ReplicatedStorage = {
                FindFirstChild = function(_, name)
                    if name == "RojoShared" then
                        return {
                            FindFirstChild = function(_, modName)
                                if modName == "WorldZones" then return { _mod = worldZones } end
                                if modName == "HerbData" then return { _mod = herbData } end
                                if modName == "ProfessionData" then return { _mod = { LevelFromXP = function() return 25 end } } end
                                return nil
                            end,
                        }
                    end
                    return nil
                end,
            }
            require = function(m) return m._mod end
            HttpService = { JSONDecode = function(_, s) return s end }
            LocalPlayer = {
                UserId = 1,
                GetAttribute = function(_, k)
                    if k == "ProfHerbalismLearned" then return true end
                    if k == "ProfHerbalismXP" then return 0 end
                    return nil
                end,
                FindFirstChild = function() return nil end,
            }
            task = { wait = function() end, spawn = function(f) return f end }
            math.clamp = function(v, lo, hi) return math.max(lo, math.min(hi, v)) end
            typeof = type

            travels = {}
            loops = {}
            hrpPos = makeVec(0, 0, 0)
            EldforgeHub = {
                S = {
                    ui = { safeGlide = false },
                    farm = { enabled = false },
                    quests = {
                        autoStoryQuest = false,
                        autoAcceptQuests = true,
                        autoInteractSpots = true,
                        autoTurnIn = true,
                        autoMiniEvents = true,
                        fallbackGuildLvl = true,
                        storyMode = "Guild Hunts Only",
                    },
                    gather = {
                        enabled = true,
                        mineEnabled = false,
                        chopEnabled = false,
                        harvestEnabled = true,
                        oreTargets = {},
                        treeTargets = {},
                        herbTargets = {},
                        herbs = true,
                        coinChests = false,
                        relicsDrops = false,
                        scanRange = 1500,
                        glideNodes = true,
                        stealthUnder = false,
                    },
                },
                ELD = {
                    ZONES = { { name = "Viperstone", center = makeVec(-200, 80, 1300) } },
                    BOSSES = { { id = "Centipede Boss", name = "Great Centipede", zone = "Viperstone", x = -250, z = 1700 } },
                },
                Combat = {},
                isAliveEpoch = function() return true end,
                regConn = function(c) return c end,
                regCleanup = function(c) return c end,
                spawnLoop = function(name, fn) loops[name] = fn end,
                getChar = function() return {} end,
                getHRP = function() return { Position = hrpPos } end,
                getModelPos = function(inst) return inst.pos end,
                isMobAlive = function() return false end,
                getMobDisplayName = function() return "" end,
                matchesMobType = function() return false end,
                getAllMobs = function() return {} end,
                isLocalAlive = function() return true end,
                getAddonRemote = function() return nil end,
                getPlayerDataFolder = function() return nil end,
                getStatVal = function() return 25 end,
                findGroundY = function(_, _, y) return y or 80 end,
                moveToCFrame = function(cf)
                    hrpPos = cf.Position
                    table.insert(travels, { x = cf.Position.X, z = cf.Position.Z })
                    return true
                end,
                triggerPrompt = function() return true end,
                notify = function() end,
                setPhysicsHold = function() end,
                setNoclipOwner = function() end,
            }
            """
        )
        self.lua.execute(QUEST_SRC)

    def test_harvest_filters_selected_herbs(self):
        self.lua.execute(
            """
            EldforgeHub.S.gather.herbTargets = { Glowcap = true, Emberthorn = true }
            loops.AutoGather()
            assert(#travels == 1)
            -- Closest selected herb is Glowcap at (25, 25), skipping closer Moss at (5, 5)
            assert(math.abs(travels[1].x - 25) < 6 and math.abs(travels[1].z - 25) < 6)
            """
        )

    def test_harvest_empty_herb_targets_allows_all_herbs(self):
        self.lua.execute(
            """
            EldforgeHub.S.gather.herbTargets = {}
            loops.AutoGather()
            assert(#travels == 1)
            -- Closest herb overall is Moss at (5, 5)
            assert(math.abs(travels[1].x - 5) < 6 and math.abs(travels[1].z - 5) < 6)
            """
        )

    def test_missing_guild_mob_patrols_multiple_zone_points_and_spawners(self):
        self.lua.execute(
            """
            wildPointsList = {
                {
                    Name = "Centipede",
                    GetAttribute = function(_, k) return k == "Mob" and "Centipede" or nil end,
                    GetPivot = function() return { Position = makeVec(-310, 80, 1620) } end,
                },
            }
            for i = 1, 4 do
                EldforgeHub.patrolMissingMob("Centipede", nil, nil, false)
            end
            assert(#travels == 4)
            -- First point uses streamed WildPoints spawner, subsequent hops sweep distinct points across Viperstone
            assert(travels[1].x == -310 and travels[1].z == 1620)
            local distinct = {}
            for _, t in ipairs(travels) do
                distinct[math.floor(t.x) .. "," .. math.floor(t.z)] = true
            end
            local count = 0
            for _ in pairs(distinct) do count = count + 1 end
            assert(count >= 3, "expected patrol to visit at least 3 distinct points, got " .. count)
            """
        )


if __name__ == "__main__":
    unittest.main()
