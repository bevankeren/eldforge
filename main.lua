-- ============================================================================
-- FLUFFY HUB: ELDFORGE — 01 CORE STATE, LOADER, THEMES, GLIDE ENGINE & DATA
-- ============================================================================
local PlaceCheck = (game.GameId == 9256885673) or (game.PlaceId == 102667004801396)
if not PlaceCheck then
    warn(("[FluffyHub Eldforge] Unexpected GameId/PlaceId (%s / %s); proceeding cautiously."):format(tostring(game.GameId), tostring(game.PlaceId)))
end

-- Remove the previous standalone experiment before loading the new full hub.
do
    local e = type(getgenv)=="function" and getgenv() or _G
    if type(e.EldforgeParry)=="table" and type(e.EldforgeParry.Unload)=="function" then pcall(function() e.EldforgeParry:Unload() end) end
    e.EldforgeParry=nil
end
-- Unload previous instance cleanly if re-executed
do
    local prev = rawget(_G, "EldforgeHub") or rawget(shared, "EldforgeHub")
    if type(prev) == "table" and type(prev.Unload) == "function" then
        pcall(prev.Unload)
        task.wait(0.1)
    end
end

local EPOCH = ((rawget(_G, "__BeverlyEldforgeEpoch") or 0) + 1)
_G.__BeverlyEldforgeEpoch = EPOCH
_G.__EldforgeBootId = type(getthreadidentity) == "function" and getthreadidentity() or -1
if type(setthreadidentity) == "function" then
    pcall(setthreadidentity, 8)
end

local Players               = game:GetService("Players")
local RunService            = game:GetService("RunService")
local Workspace             = game:GetService("Workspace")
local ReplicatedStorage     = game:GetService("ReplicatedStorage")
local UserInputService      = game:GetService("UserInputService")
local TweenService          = game:GetService("TweenService")
local Lighting              = game:GetService("Lighting")
local HttpService           = game:GetService("HttpService")
local CollectionService     = game:GetService("CollectionService")
local TeleportService       = game:GetService("TeleportService")
local ProximityPromptService= game:GetService("ProximityPromptService")
local VirtualInputManager   = game:GetService("VirtualInputManager")
local Stats                 = game:GetService("Stats")
local CoreGui               = game:GetService("CoreGui")

local LocalPlayer = Players.LocalPlayer
if not LocalPlayer then
    Players:GetPropertyChangedSignal("LocalPlayer"):Wait()
    LocalPlayer = Players.LocalPlayer
end

-- Clean orphaned BeverlyLIB / Hub GUIs across CoreGui & PlayerGui
local function purgeOrphanGuis()
    local names = {
        BeverlyParryHud = true,
        BeverlyEldforgeParry = true,
        BeverlyRadarGui = true,
        BeverlyLockBanner = true,
        BeverlyBossAlert = true,
    }
    for _, root in ipairs({ CoreGui, LocalPlayer:FindFirstChild("PlayerGui") }) do
        if root then
            for _, ch in ipairs(root:GetChildren()) do
                if names[ch.Name] then
                    pcall(function() ch:Destroy() end)
                elseif ch:IsA("ScreenGui") and (ch:GetAttribute("FluffyHubOwner") == "Eldforge" or ch:GetAttribute("BeverlyHubOwner") == "Eldforge" or ch.Name == "BeverlyLib" or ch.Name == "Obsidian") then
                    pcall(function() ch:Destroy() end)
                end
            end
        end
    end
end
purgeOrphanGuis()

-- Load BeverlyLIB & SaveManager
local LIB_URL = "https://raw.githubusercontent.com/bevankeren/BeverlyLIB/main/Library.lua"
local SM_URL  = "https://raw.githubusercontent.com/bevankeren/BeverlyLIB/main/addons/SaveManager.lua"

local function safeFetchCode(url, fallbackPath, cacheKey)
    if cacheKey and type(_G[cacheKey]) == "string" and #_G[cacheKey] > 200 then
        return _G[cacheKey]
    end
    local ok, src = pcall(function() return game:HttpGet(url) end)
    if ok and type(src) == "string" and #src > 200 then
        if cacheKey then _G[cacheKey] = src end
        return src
    end
    if type(isfile) == "function" and type(readfile) == "function" and fallbackPath and isfile(fallbackPath) then
        local okF, fsrc = pcall(readfile, fallbackPath)
        if okF and type(fsrc) == "string" and #fsrc > 200 then
            if cacheKey then _G[cacheKey] = fsrc end
            return fsrc
        end
    end
    return nil
end

local libSrc = safeFetchCode(LIB_URL, "BeverlyLIB/Library.lua", "__BeverlyLIBSrcCache")
assert(libSrc, "[FluffyHub Eldforge] Failed to load UI Library.lua")
local Library = loadstring(libSrc)()
assert(type(Library) == "table", "[FluffyHub Eldforge] UI Library returned invalid table")

local smSrc = safeFetchCode(SM_URL, "BeverlyLIB/addons/SaveManager.lua", "__BeverlySMSrcCache")
local SaveManager = nil
if smSrc then
    local okSm, mod = pcall(function() return loadstring(smSrc)() end)
    if okSm and type(mod) == "table" then
        SaveManager = mod
    end
end

-- ============================================================================
-- GLOBAL HUB TABLE & LIFECYCLE MANAGEMENT
-- ============================================================================
local EldforgeHub = {
    Version     = "1.0",
    Epoch       = EPOCH,
    Unloaded    = false,
    Connections = {},
    Threads     = {},
    Cleanups    = {},
    Toggles     = {},
    Library     = Library,
    SaveManager = SaveManager,
    Window      = nil,
}
_G.EldforgeHub = EldforgeHub
shared.EldforgeHub = EldforgeHub

local function isAliveEpoch()
    return (not EldforgeHub.Unloaded) and (_G.__BeverlyEldforgeEpoch == EPOCH)
end

local function regConn(conn)
    if conn then
        table.insert(EldforgeHub.Connections, conn)
    end
    return conn
end

local function regCleanup(fn)
    if type(fn) == "function" then
        table.insert(EldforgeHub.Cleanups, fn)
    end
end

local function spawnLoop(name, fn)
    local th = task.spawn(function()
        while isAliveEpoch() do
            local ok, err = pcall(fn)
            if not ok then
                warn(("[Eldforge %s] %s"):format(tostring(name), tostring(err)))
                task.wait(0.5)
            end
            task.wait()
        end
    end)
    table.insert(EldforgeHub.Threads, th)
    return th
end

-- ============================================================================
-- STATE TABLE (S)
-- ============================================================================
local S = {
    version = "1.0",
    farm = {
        enabled        = false,
        mode           = "Nearest Mob", -- Nearest Mob | Specific Mob | Selected Zone | Bosses Only | Guild Hunt / Bounty
        specificMob    = "Slime",
        selectedZone   = "Hearthvale",
        posMode        = "Behind",      -- Behind | Above | Below | Stand Front
        dist           = 7,
        scanRange      = 900,
        autoAttack     = true,
        fastM1         = false,
        fastM1Rate     = 0.14,
        bowAutoAim     = true,
        bowChargeSec   = 1.40,
        bowLongShot    = false,
        movementGuard  = true,
        autoHeavy      = true,
        autoSkills     = true,
        skillInterval  = 0.45,
        autoWeaponArt  = true,
        autoRaceSkill  = true,
        autoSpirit     = true,
        autoEquip      = true,
        skyHeal        = true,
        healPct        = 35,
        resumePct      = 80,
        instaKill      = false,
        instaKillMode  = "Hybrid",      -- Hybrid | HP Zero | Void Drop
        instaKillThreshold = 85,
        instaKillRange = 150,
        instaKillRecoveryWindow = 0.65, -- bounded coverage, not a measured server window
        instaKillRetryInterval = 0.06,
        instaKillMaxAttempts = 10,
        instaKillVis   = false,
        bossRoute      = false,
        bossTargets    = {},
    },
    parry = {
        enabled        = false,
        mode           = "Block & Perfect", -- Block & Perfect | Dodge Only | Block Then Dodge | Smart (Cue+Evade)
        range          = 26,
        timingOffset   = 0.00,
        reactionDelay  = 0.00,
        holdMs         = 200,
        recordRange = 100, leadMs = 55, recording = true, learnFromHits = false, hitboxPadding = 1, verticalTolerance = 8,
        smartEvade     = true,
        faceAttacker   = true,
        multiAttacker  = true,
        predictVel     = true,
        pingComp       = true,
        hitboxCheck    = true,
        autoClash      = false,
        clashRate      = 24,
        autoQte        = false,
        qteInstant     = true,
        visualizer     = false,
        logHud         = false,
        verboseLog     = false,
        persistCal     = true,
        ignoreMobs     = false,
        ignorePlayers  = false,
    },
    lockon = {
        enabled        = false,
        camLock        = true,
        faceTarget     = false,
        skillAim       = true,
        airPitch       = true,
        pool           = "Mobs & Players", -- Mobs & Players | Mobs Only | Players Only | Bosses Only
        priority       = "Cursor",         -- Cursor | Distance | Lowest HP
        aimPart        = "HumanoidRootPart", -- HumanoidRootPart | Head | Torso
        predict        = true,
        pingComp       = true,
        smooth         = 0.42,
        fovRadius      = 260,
        maxDist        = 350,
        losCheck       = false,
        ignoreFriends  = true,
        ignoreGuild    = false,
        showHighlight  = true,
        showReticle    = true,
        showTracer     = false,
        showFov        = false,
        showBanner     = true,
    },
    prog = {
        autoStats      = false,
        statPriority   = "Balanced", -- Balanced | Strength | Stamina | Intellect | Agility | Spirit
        statReserve    = 0,
        autoHealItem   = false,
        healItemPct    = 45,
    },
    quests = {
        autoStoryQuest    = false,
        storyMode         = "Everything",
        autoAcceptQuests  = true,
        autoInteractSpots = true,
        autoTurnIn        = true,
        autoMiniEvents    = true,
        fallbackGuildLvl  = true,
        autoGuildBoard    = false,
        autoAcceptPromo   = true,
        preferHuntType    = "All Available", -- All Available | Non-Boss Only | Boss Only
        preferHuntTarget  = "Auto (Easiest)",
        autoBossBounty    = false,
        bountyLoop        = false,
        autoTutorialReg   = false,
    },
    gather = {
        enabled        = false,
        mineEnabled    = false,
        chopEnabled    = false,
        harvestEnabled = false,
        oreTargets     = {},
        treeTargets    = {},
        herbTargets    = {},
        trees          = true,
        ores           = true,
        herbs          = true,
        coinChests     = true,
        relicsDrops    = true,
        scanRange      = 1500,
        glideNodes     = true,
        stealthUnder   = false,
    },
    fish = {
        enabled        = false,
        autoEquipRod   = true,
        autoCast       = true,
        autoReel       = true,
        locationMode   = "Nearest Water", -- Nearest Water | Hearthvale Dock | Jade Lake
    },
    player = {
        wsEnabled      = false,
        walkSpeed      = 32,
        jhEnabled      = false,
        jumpHeight     = 14,
        flyEnabled     = false,
        flySpeed       = 80,
        noclip         = false,
        infStamina     = true,
        noDashCd       = false,
        noFallDmg      = true,
        acReportGuard  = true,
        instantPrompts = false,
        clickTp        = false,
        tpBackOnDeath  = false,
        antiAfk        = true,
    },
    guard = {
        playerGuard    = false,
        guardRange     = 90,
        nearbyRetreat  = false,
        retreatRange   = 60,
        retreatAction  = "Sky Retreat", -- Sky Retreat | Hearthvale Safe | Server Hop
        staffDetect    = true,
        staffAction    = "Notify",      -- Notify | Sky Hide | Server Hop
        webhookEnabled = false,
        webhookUrl     = "",
        webhookEvents  = { Staff = true, Boss = true, Death = true, Drop = false },
    },
    esp = {
        enabled        = false,
        players        = true,
        farPlayers     = true,
        mobs           = true,
        bosses         = true,
        chests         = true,
        resources      = false,
        npcs           = false,
        boxes          = true,
        names          = true,
        healthBar      = true,
        distance       = true,
        tracers        = false,
        chams          = false,
        maxDist        = 1500,
        bossNotifier   = true,
        radarHud       = false,
        radarRange     = 600,
    },
    vis = {
        fullBright     = false,
        noShake        = false,
        fovEnabled     = false,
        fov            = 80,
        infZoom        = false,
        fpsBoost       = false,
    },
    ui = {
        theme          = "Graphite Silver",
        bgOpacity      = 0.08,
        notifySide     = "Right",
        safeGlide      = true,
        groundedMovement = false,
        physicsMovement = true,
        glideSpeed     = 145,
        hideName       = false,
    },
}

-- ============================================================================
-- COLOR THEMES (PARITY WITH FOUR BLUES + BEVERLYLIB)
-- ============================================================================
local THEMES = {
    ["Graphite Silver"] = {
        Background = Color3.fromRGB(16, 17, 20), Main = Color3.fromRGB(22, 24, 29),
        Card = Color3.fromRGB(28, 30, 36), Accent = Color3.fromRGB(210, 214, 224),
        Outline = Color3.fromRGB(48, 52, 62), FontColor = Color3.fromRGB(238, 240, 246),
        MutedFont = Color3.fromRGB(150, 156, 170),
    },
    ["Moss + Lime"] = {
        Background = Color3.fromRGB(13, 18, 15), Main = Color3.fromRGB(19, 26, 21),
        Card = Color3.fromRGB(25, 34, 27), Accent = Color3.fromRGB(163, 230, 53),
        Outline = Color3.fromRGB(45, 62, 50), FontColor = Color3.fromRGB(236, 245, 238),
        MutedFont = Color3.fromRGB(145, 168, 150),
    },
    ["Legacy Mono"] = {
        Background = Color3.fromRGB(12, 12, 12), Main = Color3.fromRGB(18, 18, 18),
        Card = Color3.fromRGB(26, 26, 26), Accent = Color3.fromRGB(245, 245, 245),
        Outline = Color3.fromRGB(46, 46, 46), FontColor = Color3.fromRGB(240, 240, 240),
        MutedFont = Color3.fromRGB(152, 152, 152),
    },
    ["Obsidian Rose"] = {
        Background = Color3.fromRGB(18, 14, 18), Main = Color3.fromRGB(25, 19, 24),
        Card = Color3.fromRGB(33, 25, 31), Accent = Color3.fromRGB(244, 114, 182),
        Outline = Color3.fromRGB(62, 42, 56), FontColor = Color3.fromRGB(248, 236, 244),
        MutedFont = Color3.fromRGB(172, 142, 162),
    },
    ["Nordic Slate"] = {
        Background = Color3.fromRGB(15, 19, 25), Main = Color3.fromRGB(21, 27, 35),
        Card = Color3.fromRGB(28, 35, 45), Accent = Color3.fromRGB(125, 211, 252),
        Outline = Color3.fromRGB(48, 60, 76), FontColor = Color3.fromRGB(234, 242, 250),
        MutedFont = Color3.fromRGB(142, 162, 184),
    },
    ["Catppuccin Mocha"] = {
        Background = Color3.fromRGB(24, 24, 37), Main = Color3.fromRGB(30, 30, 46),
        Card = Color3.fromRGB(41, 42, 61), Accent = Color3.fromRGB(203, 166, 247),
        Outline = Color3.fromRGB(69, 71, 90), FontColor = Color3.fromRGB(205, 214, 244),
        MutedFont = Color3.fromRGB(147, 153, 178),
    },
    ["Midnight Espresso"] = {
        Background = Color3.fromRGB(20, 15, 12), Main = Color3.fromRGB(28, 21, 17),
        Card = Color3.fromRGB(37, 28, 23), Accent = Color3.fromRGB(245, 158, 11),
        Outline = Color3.fromRGB(66, 49, 39), FontColor = Color3.fromRGB(248, 238, 228),
        MutedFont = Color3.fromRGB(176, 152, 134),
    },
    ["Deep Ocean"] = {
        Background = Color3.fromRGB(10, 18, 28), Main = Color3.fromRGB(14, 25, 38),
        Card = Color3.fromRGB(20, 34, 52), Accent = Color3.fromRGB(56, 189, 248),
        Outline = Color3.fromRGB(36, 62, 92), FontColor = Color3.fromRGB(228, 244, 255),
        MutedFont = Color3.fromRGB(130, 166, 198),
    },
    ["Strawberry Milk"] = {
        Background = Color3.fromRGB(26, 18, 22), Main = Color3.fromRGB(34, 24, 29),
        Card = Color3.fromRGB(44, 31, 38), Accent = Color3.fromRGB(251, 146, 178),
        Outline = Color3.fromRGB(78, 52, 64), FontColor = Color3.fromRGB(255, 240, 245),
        MutedFont = Color3.fromRGB(190, 154, 168),
    },
}

local function applyTheme(themeName)
    local t = THEMES[themeName] or THEMES["Graphite Silver"]
    S.ui.theme = THEMES[themeName] and themeName or "Graphite Silver"
    pcall(function()
        if type(Library.Scheme) == "table" then
            Library.Scheme.BackgroundColor = t.Background
            Library.Scheme.MainColor       = t.Main
            Library.Scheme.AccentColor     = t.Accent
            Library.Scheme.OutlineColor    = t.Outline
            Library.Scheme.FontColor       = t.FontColor
            Library.Scheme.DarkColor       = t.Background
            Library.Scheme.WhiteColor      = t.FontColor
            if type(Library.UpdateColorsUsingRegistry) == "function" then
                Library:UpdateColorsUsingRegistry()
            end
        end
    end)
end

local function notify(title, text, dur)
    pcall(function()
        Library:Notify({
            Title = tostring(title or "Eldforge"),
            Description = tostring(text or ""),
            Time = tonumber(dur) or 3.5,
        })
    end)
end

-- ============================================================================
-- ELDFORGE STATIC WORLD & COMBAT DATA
-- ============================================================================
local ELD = {
    GROUP_ID  = 739905547,
    ADMIN_IDS = { [0] = true, [-1] = true, [-2] = true, [635246103] = true, [11217036752] = true },
    PERFECT_BLOCK_INTERVAL = 0.15,
    PERFECT_DODGE_INTERVAL = 0.20,
    ZONES = {
        { name = "Hearthvale",    display = "Hearthvale (Lv 1-10)",    level = {1, 10},  center = Vector3.new(1780, 25, 200) },
        { name = "GoblinWarrens", display = "Goblin Warrens (10-20)",  level = {10, 20}, center = Vector3.new(1300, 15, -800) },
        { name = "Fangwood",      display = "Fangwood (Lv 10-20)",     level = {10, 20}, center = Vector3.new(1350, 50, 1150) },
        { name = "Viperstone",    display = "Viperstone (Lv 20-30)",   level = {20, 30}, center = Vector3.new(-200, 80, 1300) },
        { name = "Gloomfen",      display = "Gloomfen (Lv 30-40)",     level = {30, 40}, center = Vector3.new(-1430, 80, -300) },
        { name = "HydraLair",     display = "Hydra's Lair (Lv 40)",    level = {40, 40}, center = Vector3.new(-1860, 40, -640) },
        { name = "Bonegrave",     display = "Bonegrave (Lv 40-50)",    level = {40, 50}, center = Vector3.new(-1020, 80, -1750) },
    },
    BOSSES = {
        { id = "Deer",           name = "Stag King",          level = 10, zone = "Hearthvale",    x = 1050,  z = 120 },
        { id = "Boss Goblin",    name = "Goblin Warlord",     level = 20, zone = "GoblinWarrens", x = 1300,  z = -850 },
        { id = "Mossback",       name = "Mossback",           level = 18, zone = "Fangwood",      x = 1090,  z = 960 },
        { id = "Mutant Bear",    name = "Mutant Bear",        level = 20, zone = "Fangwood",      x = 1520,  z = 1240 },
        { id = "Greyhowl",       name = "Greyhowl",           level = 22, zone = "Fangwood",      x = 1776,  z = 1880 },
        { id = "Centipede Boss", name = "Great Centipede",    level = 30, zone = "Viperstone",    x = -250,  z = 1700 },
        { id = "Bloodmother",    name = "Bloodmother",        level = 33, zone = "Gloomfen",      x = -2040, z = 228 },
        { id = "Snake",          name = "Hydra",              level = 40, zone = "HydraLair",     x = -1860, z = -640 },
        { id = "Werebear",       name = "Werebear (WB)",      level = 50, zone = "Fangwood",      x = 1915,  z = 1475 },
        { id = "Dragon",         name = "Magma Dragon (WB)",  level = 50, zone = "Viperstone",    x = -420,  z = 850 },
        { id = "Golem",          name = "Colossus (WB)",      level = 50, zone = "Gloomfen",      x = -1116, z = -1268 },
        { id = "Skeleton King",  name = "Skeleton King (WB)", level = 50, zone = "Bonegrave",     x = -1015, z = -1790 },
    },
    PLACES = {
        { name = "Hearthvale",           x = 1800,  z = 200 },
        { name = "Elderbough",           x = -1430, z = -230 },
        { name = "Goblin Camp",          x = 1520,  z = -800 },
        { name = "Copper Hollow",        x = 1800,  z = -554 },
        { name = "Mossback Hollow",      x = 1090,  z = 960 },
        { name = "Mossroot Grotto",      x = 1020,  z = 900 },
        { name = "Werebear Den",         x = 1993,  z = 1318 },
        { name = "Greyhowl's Den",       x = 1650,  z = 1780 },
        { name = "Great Centipede Cave", x = 590,   z = 1490 },
        { name = "Silvervein Mine",      x = -339,  z = 1874 },
        { name = "Jade Lake",            x = -575,  z = 930 },
        { name = "Wilds Camp",           x = -612,  z = 1082 },
        { name = "Seer's Hut",           x = -816,  z = 105 },
        { name = "Glimmerdeep Cavern",   x = -1171, z = -252 },
        { name = "Bloodmother's Cave",   x = -2100, z = 172 },
        { name = "Bonegrave Tunnel",     x = -980,  z = -1590 },
        { name = "Varn Estate",          x = 2790,  z = 95 },
    },
    SERVICES = {
        { name = "Adventurers' Guild",    x = 1650,  z = 345 },
        { name = "Vault (Hearthvale)",    x = 1642,  z = 403 },
        { name = "Sutz's Forge",          x = 1757,  z = 217 },
        { name = "Sutz's Shop",           x = 1752,  z = 142 },
        { name = "Chapel",                x = 1820,  z = 405 },
        { name = "Hearth Inn",            x = 1661,  z = 79 },
        { name = "Stable",                x = 2147,  z = 77 },
        { name = "Old Corvin (Alchemy)",  x = 1790,  z = 217 },
        { name = "Dorn (Mining)",         x = 1736,  z = 197 },
        { name = "Bjorn (Woodcutting)",   x = 1721,  z = 95 },
        { name = "Fern (Herbalism)",      x = 1810,  z = 114 },
        { name = "Nils (Fishing Dock)",   x = 1938,  z = 41 },
        { name = "Hollis's Farm",         x = 1997,  z = 156 },
        { name = "Trainers' Field",       x = 2083,  z = 320 },
        { name = "Guild Post (Elderbough)",x = -1463,z = -208 },
        { name = "Rune Carver",           x = -1431, z = -296 },
        { name = "Vault (Elderbough)",    x = -1467, z = -391 },
        { name = "Expedition Gate",       x = -2194, z = -1244 },
    },
    MOB_NAMES = {
        "Slime", "Raccoon", "Calf",
        "Boar", "Wolf", "Buffalo", "Tiger", "Bear",
        "Goblin Warrior", "Goblin Archer", "Goblin Mage", "Goblin Brute",
        "Scorpion", "Centipede",
        "Mosquito", "Mantis", "Lizard", "King Kong", "Bog Toad", "Marsh Croc",
        "Spider", "Elite Spider",
        "Deer", "Boss Goblin", "Mossback", "Mutant Bear", "Greyhowl",
        "Centipede Boss", "Bloodmother", "Snake", "Werebear", "Dragon", "Golem", "Skeleton King", "Shellbreaker",
    },
}

-- ============================================================================
-- CHARACTER, DATA, REMOTE & WORLD HELPERS
-- ============================================================================
local function getChar()
    return LocalPlayer and LocalPlayer.Character
end

local function getHRP(char)
    char = char or getChar()
    if not char then return nil end
    return char:FindFirstChild("HumanoidRootPart") or char.PrimaryPart
end

local function getHum(char)
    char = char or getChar()
    if not char then return nil end
    return char:FindFirstChildOfClass("Humanoid")
end

local function getModelPos(model)
    if not model then return nil end
    if model:IsA("BasePart") then return model.Position end
    local hrp = model:FindFirstChild("HumanoidRootPart") or model.PrimaryPart
    if hrp and hrp:IsA("BasePart") then return hrp.Position end
    local anyPart = model:FindFirstChildWhichIsA("BasePart")
    if anyPart then return anyPart.Position end
    local ok, pv = pcall(function() return model:GetPivot() end)
    return ok and pv.Position or nil
end

local function getMobHP(mob)
    if not mob then return 0, 0 end
    local aHp = mob:GetAttribute("AddonHP")
    local aMax = mob:GetAttribute("AddonMaxHP")
    if type(aHp) == "number" and type(aMax) == "number" and aMax > 0 then
        return aHp, aMax
    end
    local hum = mob:FindFirstChildOfClass("Humanoid")
    if hum then
        return hum.Health, hum.MaxHealth
    end
    return 0, 0
end

local function isPetModel(model)
    if not model then return false end
    if model:GetAttribute("PetOwner") ~= nil or model:GetAttribute("TameBy") ~= nil then
        return true
    end
    return false
end

local function isMobAlive(mob)
    if not mob or not mob.Parent then return false end
    if mob.Name:sub(1, 8) == "Hurtbox_" then return false end
    if mob:GetAttribute("Died") == true or mob:GetAttribute("AddonBossDead") == true then return false end
    if isPetModel(mob) then return false end
    -- A client HP-zero attempt is not a server-confirmed kill. Keep the same
    -- farm target while its server death flags/AddonHP/removal are unresolved.
    local ik = EldforgeHub.InstaKill
    local pending = ik and ik.pendingHPZero and ik.pendingHPZero[mob]
    if pending then
        local attemptedHum = mob:FindFirstChildOfClass("Humanoid")
        if attemptedHum == pending.hum and attemptedHum and attemptedHum.Health <= 0 then
            local addonHP = mob:GetAttribute("AddonHP")
            if type(addonHP) ~= "number" or addonHP > 0 then
                return getModelPos(mob) ~= nil
            end
        else
            ik.pendingHPZero[mob] = nil
        end
    end
    local hp, maxHp = getMobHP(mob)
    if maxHp > 0 and hp <= 0 then return false end
    local hum = mob:FindFirstChildOfClass("Humanoid")
    if hum and hum.Health <= 0 and not (type(mob:GetAttribute("AddonHP")) == "number" and mob:GetAttribute("AddonHP") > 0) then
        return false
    end
    return getModelPos(mob) ~= nil
end

local function isBossModel(mob)
    if not mob then return false end
    if mob:GetAttribute("MobBoss") == true or mob:GetAttribute("SideBoss") == true or mob:GetAttribute("QuestBoss") == true or mob:GetAttribute("AddonBossBar") == true then
        return true
    end
    local mt = tostring(mob:GetAttribute("MobType") or mob.Name)
    for _, b in ipairs(ELD.BOSSES) do
        if b.id == mt or b.name == mt then return true end
    end
    return false
end

local function getMobDisplayName(mob)
    if not mob then return "Unknown" end
    return tostring(mob:GetAttribute("AddonBossName") or mob:GetAttribute("MobType") or mob.Name)
end

-- Exact species identity shared by farm and quest selectors. Never substring-match species.
local function normalizeMobType(value, modelName)
    if type(value) ~= "string" then return nil end
    value = value:lower()
    value = value:gsub("%s*%[%s*lvl?%.?%s*%d+%s*%]", "")
        :gsub("%s*%(%s*lvl?%.?%s*%d+%s*%)", "")
        :gsub("%s*%[%s*level%s*%d+%s*%]", "")
    if modelName then value = value:gsub("_%d+$", "") end
    value = value:gsub("[^%w]", "")
    return value ~= "" and value or nil
end
local mobTypeAliases = {}
for _, name in ipairs(ELD.MOB_NAMES or {}) do
    local key = normalizeMobType(name)
    if key then mobTypeAliases[key] = key end
end
for _, boss in ipairs(ELD.BOSSES or {}) do
    local key, label = normalizeMobType(boss.id), normalizeMobType(boss.name)
    local plainLabel = type(boss.name) == "string" and normalizeMobType(boss.name:gsub("%s*%(%s*WB%s*%)%s*$", "")) or nil
    if key then
        mobTypeAliases[key] = key
        if label then mobTypeAliases[label] = key end
        if plainLabel then mobTypeAliases[plainLabel] = key end
    end
end
local function matchesMobType(mob, wanted)
    if not mob then return false end
    if mob:GetAttribute("PetOwner") ~= nil or mob:GetAttribute("TameBy") ~= nil
        or mob:GetAttribute("AddonHPFriendly") == true then return false end
    local expected = normalizeMobType(wanted)
    if not expected then return false end
    expected = mobTypeAliases[expected] or expected
    -- A named boss overrides a generic family/type or a misleading plate label.
    for _, attribute in ipairs({ "AddonBossName", "SideBoss" }) do
        local identity = normalizeMobType(mob:GetAttribute(attribute))
        if identity then return (mobTypeAliases[identity] or identity) == expected end
    end
    -- Replicated species IDs win over decorative model/plate names.
    for _, attribute in ipairs({ "MobType", "NPCType", "NPCFamily" }) do
        local identity = normalizeMobType(mob:GetAttribute(attribute))
        if identity then return (mobTypeAliases[identity] or identity) == expected end
    end
    local modelIdentity = normalizeMobType(mob.Name, true)
    if modelIdentity and mobTypeAliases[modelIdentity] then
        return mobTypeAliases[modelIdentity] == expected
    end
    local plateIdentity = normalizeMobType(mob:GetAttribute("PlateName"))
    if plateIdentity then return (mobTypeAliases[plateIdentity] or plateIdentity) == expected end
    return modelIdentity == expected
end
-- END EXACT MOB IDENTITY

local function getAllMobs(maxDist)
    local out = {}
    local myPos = getHRP() and getHRP().Position
    local mobsFolder = Workspace:FindFirstChild("Mobs")
    if not mobsFolder then return out end
    for _, mob in ipairs(mobsFolder:GetChildren()) do
        if mob:IsA("Model") and isMobAlive(mob) then
            local p = getModelPos(mob)
            if p then
                local d = myPos and (p - myPos).Magnitude or 0
                if not maxDist or d <= maxDist then
                    table.insert(out, mob)
                end
            end
        end
    end
    return out
end

local function isLocalAlive()
    local char = getChar()
    local hum = getHum(char)
    local hrp = getHRP(char)
    return char ~= nil and hrp ~= nil and hum ~= nil and hum.Health > 0
end

local function getPingSec()
    local ok, ms = pcall(function()
        return Stats.Network.ServerStatsItem["Data Ping"]:GetValue()
    end)
    if ok and type(ms) == "number" and ms >= 0 and ms < 5000 then
        return ms / 1000
    end
    return 0.05
end

-- Safe lazy module/remote accessors
local _cacheMods = {}
local function getEvents()
    if _cacheMods.Events then return _cacheMods.Events end
    local ok, ev = pcall(function()
        return require(ReplicatedStorage.Modules.Shared.Network.Events)
    end)
    if ok and type(ev) == "table" then _cacheMods.Events = ev end
    return _cacheMods.Events
end

local function getAddonRemote(name)
    local ea = ReplicatedStorage:FindFirstChild("EldforgeAddons")
    local rem = ea and ea:FindFirstChild("Remotes")
    return rem and rem:FindFirstChild(name)
end

local function getToolManager()
    if _cacheMods.ToolManager then return _cacheMods.ToolManager end
    local ok, tm = pcall(function()
        return require(ReplicatedStorage.Modules.Shared.Managers.ToolManager)
    end)
    if ok and type(tm) == "table" then _cacheMods.ToolManager = tm end
    return _cacheMods.ToolManager
end

local function getPlayerDataFolder()
    local gd = ReplicatedStorage:FindFirstChild("GameData")
    local pd = gd and gd:FindFirstChild("PlayerData")
    return pd and pd:FindFirstChild(tostring(LocalPlayer.UserId))
end

local function getStatVal(name)
    local pd = getPlayerDataFolder()
    local st = pd and pd:FindFirstChild("Stats")
    local v = st and st:FindFirstChild(name)
    return v and v:IsA("ValueBase") and v.Value or nil
end

local function getEquippedToolInfo()
    local tm = getToolManager()
    if tm and type(tm.getEquippedTool) == "function" then
        local ok, info = pcall(tm.getEquippedTool, LocalPlayer)
        if ok and type(info) == "table" and type(info.uid) == "string" and info.uid ~= "" then
            return info.uid, info.metadata
        end
    end
    local char = getChar()
    if char then
        local tool = char:FindFirstChildOfClass("Tool")
        if tool then
            local tUid = tool:GetAttribute("uid") or tool:GetAttribute("UID") or LocalPlayer:GetAttribute("EqWeapon") or tool.Name
            return tostring(tUid), nil
        end
    end
    local attrUid = LocalPlayer:GetAttribute("EqWeapon")
    if type(attrUid) == "string" and attrUid ~= "" then
        return attrUid, nil
    end
    return nil, nil
end

local function getWeaponCategory(uid)
    uid = tostring(uid or ""):lower()
    if uid == "" then return "None" end
    if uid:find("bow") or uid:find("crossbow") then return "Bow" end
    if uid:find("staff") or uid:find("scepter") or uid:find("wand") or uid:find("tome") then return "Staff" end
    if uid:find("magnum") or uid:find("gun") or uid:find("pistol") or uid:find("rifle") or uid:find("musket") then return "Gun" end
    if uid:find("fist") or uid:find("gauntlet") or uid:find("cestus") or uid:find("claw") or uid == "brawler" then return "Brawler" end
    return "Melee"
end

-- ============================================================================
-- RAYCAST GROUND & AC-SAFE SMOOTH CFRAME GLIDE ENGINE
-- (Never leaves LinearVelocity / BodyVelocity on Character so DriftGuard stays 100% clean)
-- ============================================================================
local function findGroundY(x, z, startY)
    local rp = RaycastParams.new()
    rp.FilterType = Enum.RaycastFilterType.Exclude
    local excl = {}
    local char = getChar()
    if char then table.insert(excl, char) end
    local mobs = Workspace:FindFirstChild("Mobs")
    if mobs then table.insert(excl, mobs) end
    local chars = Workspace:FindFirstChild("Characters")
    if chars then table.insert(excl, chars) end
    rp.FilterDescendantsInstances = excl
    local yTop = math.max(tonumber(startY) or 500, 350)
    local res = Workspace:Raycast(Vector3.new(x, yTop, z), Vector3.new(0, -1800, 0), rp)
    if res then
        return res.Position.Y + 4
    end
    return 45
end

local _moveToken, _moveActive = 0, false
local _nativeHum = nil
local _nativeGate = { untilTime = 0, blocked = false, events = {} }
EldforgeHub.GroundedMovementSafety = _nativeGate
local function isGroundedMovement()
    return S.ui and S.ui.groundedMovement == true
end
local function stopNativeMovement()
    local hum = _nativeHum
    _nativeHum = nil
    if hum and hum.Parent then
        pcall(function()
            hum:Move(Vector3.zero, false)
            local root = getHRP()
            if getHum() == hum and root then hum:MoveTo(root.Position) end
        end)
    end
end
local _movementCharacter = getChar()
local _physicsOwners, _physicsBaselines = {}, {}
local _noclipOwners, _noclipBaselines = {}, {}

local function clearMovementOwners()
    stopNativeMovement()
    if EldforgeHub.MovementStatus then EldforgeHub.MovementStatus.active=false; EldforgeHub.MovementStatus.reason="CHARACTER_OR_UNLOAD" end
    _moveToken = _moveToken + 1
    _moveActive = false
    for hum, state in pairs(_physicsBaselines) do
        if hum.Parent then pcall(function() hum.PlatformStand = state.baseline end) end
    end
    for part, baseline in pairs(_noclipBaselines) do
        if part.Parent then pcall(function() part.CanCollide = baseline end) end
    end
    _physicsOwners, _physicsBaselines = {}, {}
    _noclipOwners, _noclipBaselines = {}, {}
end

local function syncMovementCharacter()
    local char = getChar()
    if char ~= _movementCharacter then
        clearMovementOwners()
        _movementCharacter = char
    end
    return char
end

local function releasePhysicsOwner(owner)
    local hum = _physicsOwners[owner]
    if not hum then return end
    _physicsOwners[owner] = nil
    local state = _physicsBaselines[hum]
    if not state then return end
    state.owners[owner] = nil
    if next(state.owners) == nil then
        if hum.Parent then hum.PlatformStand = state.baseline end
        _physicsBaselines[hum] = nil
    elseif hum.Parent then
        hum.PlatformStand = true
    end
end

local function setPhysicsHold(owner, on)
    if type(owner) ~= "string" or owner == "" then return false end
    local char = syncMovementCharacter()
    if not on then
        releasePhysicsOwner(owner)
        return true
    end
    if not isAliveEpoch() then return false end
    local hum = char and getHum(char)
    if not hum then return false end
    if _physicsOwners[owner] ~= hum then
        releasePhysicsOwner(owner)
        local state = _physicsBaselines[hum]
        if not state then
            state = { baseline = hum.PlatformStand, owners = {} }
            _physicsBaselines[hum] = state
        end
        state.owners[owner] = true
        _physicsOwners[owner] = hum
    end
    hum.PlatformStand = true
    return true
end

local function setNoclipOwner(owner, on)
    if type(owner) ~= "string" or owner == "" then return false end
    local char = syncMovementCharacter()
    if on then
        if not char or not isAliveEpoch() then return false end
        _noclipOwners[owner] = true
    else
        _noclipOwners[owner] = nil
    end
    if next(_noclipOwners) == nil then
        for part, baseline in pairs(_noclipBaselines) do
            if part.Parent then pcall(function() part.CanCollide = baseline end) end
        end
        _noclipBaselines = {}
    elseif char then
        for _, part in ipairs(char:GetDescendants()) do
            if part:IsA("BasePart") then
                if _noclipBaselines[part] == nil then
                    _noclipBaselines[part] = part.CanCollide
                end
                part.CanCollide = false
            end
        end
    end
    return true
end

-- Keep ownership true at the actual solver boundary, not only at render/heartbeat.
-- Another character script can restore collisions between those phases.
local function refreshMovementOwners()
    local char = syncMovementCharacter()
    if not char or not isAliveEpoch() then return end
    for hum, state in pairs(_physicsBaselines) do
        if hum.Parent and next(state.owners) ~= nil then hum.PlatformStand = true end
    end
    local owner = next(_noclipOwners)
    if owner then setNoclipOwner(owner, true) end
end
if RunService.PreSimulation then
    regConn(RunService.PreSimulation:Connect(refreshMovementOwners))
end

local function isMoveActive()
    syncMovementCharacter()
    return _moveActive
end

local function cancelMove()
    stopNativeMovement()
    if EldforgeHub.MovementStatus then EldforgeHub.MovementStatus.active=false; EldforgeHub.MovementStatus.reason="CANCELLED" end
    _moveToken = _moveToken + 1
    _moveActive = false
    setPhysicsHold("Glide", false)
    setNoclipOwner("Glide", false)
end

regCleanup(clearMovementOwners)
regConn(LocalPlayer.CharacterRemoving:Connect(function(char)
    if char == _movementCharacter then
        clearMovementOwners()
        _movementCharacter = nil
    end
end))
regConn(LocalPlayer.CharacterAdded:Connect(function(char)
    if char ~= _movementCharacter then
        clearMovementOwners()
        _movementCharacter = char
    end
end))

-- Pure bounded translation with horizontal orientation, including vertical travel.
local function stepMovementCF(currentCF, targetCF, dt, speed)
    local stepDt = math.clamp(tonumber(dt) or 0, 0, 0.06)
    local stepSpeed = math.max(tonumber(speed) or 0, 0)
    if stepDt ~= stepDt then stepDt = 0 end
    if stepSpeed ~= stepSpeed or stepSpeed == math.huge then stepSpeed = 0 end
    local diff = targetCF.Position - currentCF.Position
    local distance = diff.Magnitude
    local position = currentCF.Position
    if distance > 0 then
        position = position + diff * (math.min(distance, stepSpeed * stepDt) / distance)
    end
    local look = targetCF.LookVector
    local flat = Vector3.new(look.X, 0, look.Z)
    if flat.Magnitude < 0.0001 then
        look = currentCF.LookVector
        flat = Vector3.new(look.X, 0, look.Z)
    end
    if flat.Magnitude < 0.0001 then flat = Vector3.new(0, 0, -1) end
    return CFrame.lookAt(position, position + flat.Unit)
end

-- Keep displacement and replicated velocity consistent without teleporting position.
-- The fallback is retained for old fixtures/configs that do not opt into physics travel.
local function applyMovementStep(root, targetCF, dt, speed)
    local nextCF = stepMovementCF(root.CFrame, targetCF, dt, speed)
    if S.ui and S.ui.physicsMovement then
        local stepDt = tonumber(dt) or 0
        if stepDt ~= stepDt then stepDt = 0 end
        stepDt = math.clamp(stepDt, 0, 0.06)
        local delta = nextCF.Position-root.Position
        root.AssemblyAngularVelocity = Vector3.zero
        root.CFrame = CFrame.lookAt(root.Position, root.Position+nextCF.LookVector)
        root.AssemblyLinearVelocity = stepDt>0 and delta/stepDt or Vector3.zero
    else
        root.CFrame = nextCF
    end
    return nextCF
end

local function snapCFrame(cf)
    local char = getChar()
    local hrp = getHRP(char)
    if not hrp then return false end
    hrp.AssemblyLinearVelocity = Vector3.zero
    hrp.AssemblyAngularVelocity = Vector3.zero
    hrp.CFrame = cf
    return true
end

-- Guarded long travel follows sampled world surfaces instead of tunnelling through
-- hills on a single ascending chord. This is real geometry, not a grounded flag.
local function getSurfaceTransitLeg(currentCF, targetCF)
    local rp = RaycastParams.new()
    rp.FilterType = Enum.RaycastFilterType.Exclude
    rp.FilterDescendantsInstances = { getChar() }
    rp.RespectCanCollide = true
    local delta = targetCF.Position - currentCF.Position
    local flat = Vector3.new(delta.X, 0, delta.Z)
    if flat.Magnitude <= 32 then return { cf = targetCF, surface = false, final = true } end
    local point = currentCF.Position + flat.Unit * 32
    local top = math.max(currentCF.Position.Y, targetCF.Position.Y) + 384
    local hit = Workspace:Raycast(Vector3.new(point.X, top, point.Z), Vector3.new(0, -1200, 0), rp)
    if not hit or hit.Normal.Y < 0.5 then return nil end
    local hum, root = getHum(), getHRP()
    local clearance = hum and root and (hum.HipHeight + root.Size.Y * 0.5) or 3
    clearance = math.clamp(clearance, 2.5, 5)
    local y = hit.Position.Y + clearance
    -- Cliffs rise vertically in clear near-side space before moving over the edge.
    -- Both legs still pass through stepMovementCF, so no coordinate jump is added.
    if y > currentCF.Position.Y + 10 then
        point = Vector3.new(currentCF.Position.X, y + 2, currentCF.Position.Z)
        return { cf = CFrame.lookAt(point, point + flat.Unit), surface = false, rise = true }
    end
    point = Vector3.new(point.X, y, point.Z)
    return { cf = CFrame.lookAt(point, point + flat.Unit), surface = true }
end
-- END SURFACE TRANSIT PLANNER

local transitProfiles, transitProfileOrder = {}, {}
EldforgeHub.TransitGuardProfiles = transitProfiles
-- Native travel: normal collisions, game-owned speed, real pathfinding and jumping.
-- No position/velocity writes, spoofed attributes, or report suppression are needed.
local function moveGroundedToCFrame(targetCF, stillWanted)
    if _nativeGate.blocked or os.clock() < _nativeGate.untilTime then return false end
    clearMovementOwners()
    local char, root, hum = getChar(), getHRP(), getHum()
    if not char or not root or not hum or hum.Health <= 0 then return false end
    local tok, started = _moveToken, os.clock()
    _moveActive, _nativeHum = true, hum
    local status = { active = true, route = "GROUNDED_PATH", corrections = 0, paths = 0 }
    EldforgeHub.MovementStatus = status
    local goal = targetCF.Position
    local function valid()
        return tok == _moveToken and isAliveEpoch() and isGroundedMovement()
            and getChar() == char and getHRP() == root and getHum() == hum
            and hum.Parent and hum.Health > 0 and (not stillWanted or stillWanted())
    end
    local function finish(reason, success)
        status.active, status.reason = false, reason
        if tok == _moveToken then
            _moveActive = false
            stopNativeMovement()
            if not success then _nativeGate.untilTime = os.clock() + 2 end
        end
        return success == true and tok == _moveToken and isAliveEpoch()
    end
    local function near(a, b)
        local d = a - b
        return Vector3.new(d.X, 0, d.Z).Magnitude <= 2.5 and math.abs(d.Y) <= 6
    end
    local replans = 0
    local deadline = started + math.clamp((goal-root.Position).Magnitude / math.max(hum.WalkSpeed, 1) * 2 + 15, 20, 180)
    while valid() and os.clock() < deadline do
        if near(root.Position, goal) then return finish("ARRIVED", true) end
        local delta = goal-root.Position
        local segment = delta.Magnitude > 96 and root.Position+delta.Unit*96 or goal
        local path
        local ok, err = pcall(function()
            path = game:GetService("PathfindingService"):CreatePath({
                AgentRadius = 2.5, AgentHeight = 6, AgentCanJump = true, WaypointSpacing = 4,
            })
            path:ComputeAsync(root.Position, segment)
        end)
        if not valid() then return finish("CANCELLED", false) end
        if not ok or path.Status ~= Enum.PathStatus.Success then
            status.error = not ok and tostring(err) or tostring(path.Status)
            return finish("NO_PATH", false)
        end
        status.paths = status.paths + 1
        local waypoints = path:GetWaypoints()
        if #waypoints == 0 then return finish("EMPTY_PATH", false) end
        local stalled = false
        for _, waypoint in ipairs(waypoints) do
            if not valid() then return finish("CANCELLED", false) end
            if not near(root.Position, waypoint.Position) then
                if waypoint.Action == Enum.PathWaypointAction.Jump then hum.Jump = true end
                hum:MoveTo(waypoint.Position)
                local lastCommand, progressAt = os.clock(), os.clock()
                local best = (root.Position-waypoint.Position).Magnitude
                local previous, observedAt = root.Position, os.clock()
                local previousSpeed = root.AssemblyLinearVelocity.Magnitude
                while valid() and not near(root.Position, waypoint.Position) do
                    RunService.Heartbeat:Wait()
                    if not valid() then return finish("CANCELLED", false) end
                    local now, actual = os.clock(), root.Position
                    local elapsed = math.max(0, now-observedAt)
                    local jump = (actual-previous).Magnitude
                    local allowed = math.max(8, hum.WalkSpeed*elapsed*3+2, previousSpeed*elapsed*2+2)
                    if jump > allowed then
                        status.corrections = status.corrections + 1
                        status.lastDisplacement = jump
                        local recent = {}
                        for _, t in ipairs(_nativeGate.events) do if now-t <= 15 then recent[#recent+1] = t end end
                        recent[#recent+1] = now
                        _nativeGate.events = recent
                        _nativeGate.blocked = #recent >= 3
                        return finish(_nativeGate.blocked and "DISPLACEMENT_STOP" or "DISPLACEMENT_PAUSE", false)
                    end
                    previous, observedAt, previousSpeed = actual, now, root.AssemblyLinearVelocity.Magnitude
                    local remaining = (actual-waypoint.Position).Magnitude
                    if remaining < best-0.4 then best, progressAt = remaining, now end
                    if now-progressAt > 3 or now >= deadline then stalled = true; break end
                    if now-lastCommand >= 0.5 then hum:MoveTo(waypoint.Position); lastCommand = now end
                end
                if stalled then break end
            end
        end
        if stalled then
            replans = replans + 1
            if replans > 2 then return finish("STALLED", false) end
        else
            -- A successful compute can still produce a route ending before its goal.
            if not near(root.Position, segment) then return finish("INCOMPLETE_PATH", false) end
        end
    end
    return finish(valid() and "TIMEOUT" or "CANCELLED", false)
end

local function moveToCFrame(targetCF, forceInstant, stillWanted)
    if typeof(targetCF) ~= "CFrame" then return false end
    if type(EldforgeHub.releaseFallExemption) == "function" then
        EldforgeHub.releaseFallExemption()
    end
    local char = getChar()
    local hrp = getHRP(char)
    local hum = getHum(char)
    if not hrp or not hum then return false end

    -- Instant/snap requests must also revoke an in-flight glide.
    cancelMove()
    -- Grounded mode deliberately overrides instant/glide preferences, including old configs.
    if isGroundedMovement() then return moveGroundedToCFrame(targetCF, stillWanted) end
    if forceInstant then
        return snapCFrame(targetCF)
    end

    local tok = _moveToken
    local speed = math.clamp(tonumber(S.ui.glideSpeed) or 145, 45, 420)
    local moveHum = hum
    if not setPhysicsHold("Glide", true) or not setNoclipOwner("Glide", true) then
        setPhysicsHold("Glide", false)
        setNoclipOwner("Glide", false)
        return false
    end
    _moveActive = true
    local completed = false
    local lastT = os.clock()
    local lastCommandedCF, stableArrivalAt = nil, nil
    local surfaceTravel = S.farm and S.farm.movementGuard and (targetCF.Position - hrp.Position).Magnitude > 80
    local transitLeg, lastSurfacePause = nil, os.clock()
    local profileKey = string.format("%.0f:%.0f:%.0f", targetCF.Position.X / 32, targetCF.Position.Y / 32, targetCF.Position.Z / 32)
    local profile = surfaceTravel and transitProfiles[profileKey] or nil
    if surfaceTravel and not profile then
        profile = { corrections = 0 }
        transitProfiles[profileKey] = profile
        table.insert(transitProfileOrder, profileKey)
        if #transitProfileOrder > 16 then transitProfiles[table.remove(transitProfileOrder, 1)] = nil end
    end
    if profile and profile.speedCap then speed = math.min(speed, profile.speedCap) end
    EldforgeHub.MovementStatus = {active=true, target={x=targetCF.Position.X,y=targetCF.Position.Y,z=targetCF.Position.Z}, corrections=0, largeCorrections=0, maxExternalDisplacement=0, surfaceLegs=0, groundedPauses=0, effectiveSpeed=speed}

    while isAliveEpoch() and tok == _moveToken do
        char = getChar()
        hrp = getHRP(char)
        hum = getHum(char)
        if not hrp or not hum or hum ~= moveHum or hum.Health <= 0 then break end
        setPhysicsHold("Glide", true)
        setNoclipOwner("Glide", true)
        hrp.AssemblyLinearVelocity = Vector3.zero
        hrp.AssemblyAngularVelocity = Vector3.zero

        local now = os.clock()
        local dt = now - lastT
        lastT = now

        local diff = targetCF.Position - hrp.Position
        local rem = diff.Magnitude
        if lastCommandedCF then
            local correction=(hrp.Position-lastCommandedCF.Position).Magnitude
            EldforgeHub.MovementStatus.maxExternalDisplacement = math.max(EldforgeHub.MovementStatus.maxExternalDisplacement, correction)
            if correction > 8 then
                EldforgeHub.MovementStatus.largeCorrections = EldforgeHub.MovementStatus.largeCorrections + 1
                if profile then
                    profile.corrections = profile.corrections + 1
                    local minimum = math.clamp(tonumber(hum.WalkSpeed) or 16, 16, 48)
                    profile.speedCap = math.max(minimum, speed * 0.5)
                    speed = math.min(speed, profile.speedCap)
                    EldforgeHub.MovementStatus.effectiveSpeed = speed
                    EldforgeHub.MovementStatus.adaptation = "CORRECTION_SPEED_BACKOFF"
                end
            end
            if correction>0.5 then
                EldforgeHub.MovementStatus.corrections=EldforgeHub.MovementStatus.corrections+1
                EldforgeHub.MovementStatus.lastCorrection=correction
                stableArrivalAt=nil
                if correction > 8 then transitLeg = nil end
            end
        end
        if rem<=0.25 then
            stableArrivalAt=stableArrivalAt or now
            if now-stableArrivalAt>=0.25 then completed=true; break end
        else
            stableArrivalAt=nil
        end
        local stepTarget = targetCF
        if surfaceTravel and rem > 0.25 then
            if not transitLeg or (transitLeg.cf.Position - hrp.Position).Magnitude < 0.6 then
                if transitLeg and transitLeg.surface and now - lastSurfacePause >= 1.2 then
                    -- A real brief landing resets unsupported travel; feature toggles stay on.
                    setPhysicsHold("Glide", false)
                    setNoclipOwner("Glide", false)
                    local landingStart, groundedAt = os.clock(), nil
                    repeat
                        RunService.Heartbeat:Wait()
                        local aliveHum = getHum(getChar())
                        if aliveHum ~= moveHum or not aliveHum or aliveHum.Health <= 0 then break end
                        local grounded = not aliveHum.PlatformStand
                            and (not Enum.Material or aliveHum.FloorMaterial ~= Enum.Material.Air)
                        groundedAt = grounded and (groundedAt or os.clock()) or nil
                    until (groundedAt and os.clock() - groundedAt >= 0.22)
                        or os.clock() - landingStart >= 0.85 or tok ~= _moveToken or not isAliveEpoch()
                    if groundedAt and os.clock() - groundedAt >= 0.22 then
                        EldforgeHub.MovementStatus.confirmedLandings = (EldforgeHub.MovementStatus.confirmedLandings or 0) + 1
                    end
                    if tok ~= _moveToken or not isAliveEpoch() or getHum(getChar()) ~= moveHum or moveHum.Health <= 0 then break end
                    hrp = getHRP(getChar())
                    if not hrp then break end
                    setPhysicsHold("Glide", true)
                    setNoclipOwner("Glide", true)
                    EldforgeHub.MovementStatus.groundedPauses = EldforgeHub.MovementStatus.groundedPauses + 1
                    lastSurfacePause, lastT, lastCommandedCF = os.clock(), os.clock(), nil
                    dt = 0
                end
                transitLeg = getSurfaceTransitLeg(hrp.CFrame, targetCF)
                if transitLeg then
                    EldforgeHub.MovementStatus.surfaceLegs = EldforgeHub.MovementStatus.surfaceLegs + 1
                    EldforgeHub.MovementStatus.route = transitLeg.rise and "CLIFF_RISE" or "SURFACE"
                else
                    EldforgeHub.MovementStatus.route = "DIRECT_NO_SURFACE"
                end
            end
            if transitLeg then stepTarget = transitLeg.cf end
        end
        lastCommandedCF = applyMovementStep(hrp, stepTarget, dt, speed)
        EldforgeHub.MovementStatus.engine = S.ui.physicsMovement and "PHYSICS_VELOCITY" or "CFRAME"
        if RunService.PreSimulation then RunService.PreSimulation:Wait() else RunService.Heartbeat:Wait() end
    end

    -- A cancelled coroutine must never restore over its replacement's state.
    if tok == _moveToken then
        if EldforgeHub.MovementStatus then EldforgeHub.MovementStatus.active=false end
        _moveActive = false
        setPhysicsHold("Glide", false)
        setNoclipOwner("Glide", false)
        if tok == _moveToken and hrp and hrp.Parent then
            hrp.AssemblyLinearVelocity = Vector3.zero
        end
    end
    return completed and tok == _moveToken and isAliveEpoch()
end

local function moveToXZ(x, z, forceInstant)
    local y = findGroundY(x, z, 650)
    return moveToCFrame(CFrame.new(x, y, z), forceInstant)
end

-- Helper to trigger a ProximityPrompt safely (instant OR sustained hold for Trees/Ores)
local function triggerPrompt(pp, holdSecs)
    if not pp or not pp:IsA("ProximityPrompt") or not pp.Enabled then return false end
    if type(fireproximityprompt) == "function" then
        pcall(fireproximityprompt, pp)
        if not holdSecs or holdSecs <= 0.05 then
            return true
        end
    end
    pcall(function() pp:InputHoldBegin() end)
    if holdSecs and holdSecs > 0 then
        task.wait(holdSecs)
    else
        task.wait(math.min(pp.HoldDuration or 0.1, 0.6) + 0.06)
    end
    pcall(function() pp:InputHoldEnd() end)
    return true
end

EldforgeHub.S              = S
EldforgeHub.isGroundedMovement = isGroundedMovement
EldforgeHub.resetGroundedMovement = function()
    _nativeGate.blocked, _nativeGate.untilTime, _nativeGate.events = false, 0, {}
end
EldforgeHub.clearMovementOwners = clearMovementOwners
EldforgeHub.ELD            = ELD
EldforgeHub.THEMES         = THEMES
EldforgeHub.applyTheme     = applyTheme
EldforgeHub.notify         = notify
EldforgeHub.isAliveEpoch   = isAliveEpoch
EldforgeHub.regConn        = regConn
EldforgeHub.regCleanup     = regCleanup
EldforgeHub.spawnLoop      = spawnLoop
EldforgeHub.getChar        = getChar
EldforgeHub.getHRP         = getHRP
EldforgeHub.getHum         = getHum
EldforgeHub.getModelPos    = getModelPos
EldforgeHub.getMobHP       = getMobHP
EldforgeHub.isMobAlive     = isMobAlive
EldforgeHub.isBossModel    = isBossModel
EldforgeHub.getMobDisplayName = getMobDisplayName
EldforgeHub.matchesMobType    = matchesMobType
EldforgeHub.getAllMobs      = getAllMobs
EldforgeHub.isLocalAlive   = isLocalAlive
EldforgeHub.getPingSec     = getPingSec
EldforgeHub.getEvents      = getEvents
EldforgeHub.getAddonRemote = getAddonRemote
EldforgeHub.getToolManager = getToolManager
EldforgeHub.getPlayerDataFolder = getPlayerDataFolder
EldforgeHub.getStatVal     = getStatVal
EldforgeHub.getEquippedToolInfo = getEquippedToolInfo
EldforgeHub.getWeaponCategory   = getWeaponCategory
EldforgeHub.findGroundY    = findGroundY
EldforgeHub.cancelMove     = cancelMove
EldforgeHub.setPhysicsHold = setPhysicsHold
EldforgeHub.setNoclipOwner  = setNoclipOwner
EldforgeHub.refreshMovementOwners = refreshMovementOwners
EldforgeHub.getSurfaceTransitLeg = getSurfaceTransitLeg
EldforgeHub.isMoveActive   = isMoveActive
EldforgeHub.stepMovementCF = stepMovementCF
EldforgeHub.applyMovementStep = applyMovementStep
EldforgeHub.snapCFrame     = snapCFrame
EldforgeHub.moveToCFrame   = moveToCFrame
EldforgeHub.moveToXZ       = moveToXZ
EldforgeHub.triggerPrompt  = triggerPrompt

-- ============================================================================
-- FLUFFY HUB: ELDFORGE — 02 COMBAT, MOB/BOSS FARM, SKILLS & INSTAKILL
-- ============================================================================
do
    local S              = EldforgeHub.S
    local ELD            = EldforgeHub.ELD
    local isAliveEpoch   = EldforgeHub.isAliveEpoch
    local spawnLoop      = EldforgeHub.spawnLoop
    local regCleanup     = EldforgeHub.regCleanup
    local getChar        = EldforgeHub.getChar
    local getHRP         = EldforgeHub.getHRP
    local getHum         = EldforgeHub.getHum
    local getModelPos    = EldforgeHub.getModelPos
    local getMobHP       = EldforgeHub.getMobHP
    local isMobAlive     = EldforgeHub.isMobAlive
    local isBossModel    = EldforgeHub.isBossModel
    local getMobDisplayName = EldforgeHub.getMobDisplayName
    local matchesMobType = EldforgeHub.matchesMobType
    local getAllMobs      = EldforgeHub.getAllMobs
    local isLocalAlive   = EldforgeHub.isLocalAlive
    local getEvents      = EldforgeHub.getEvents
    local getAddonRemote = EldforgeHub.getAddonRemote
    local getToolManager = EldforgeHub.getToolManager
    local getPlayerDataFolder = EldforgeHub.getPlayerDataFolder
    local getEquippedToolInfo = EldforgeHub.getEquippedToolInfo
    local getWeaponCategory   = EldforgeHub.getWeaponCategory
    local moveToCFrame   = EldforgeHub.moveToCFrame
    local cancelMove     = EldforgeHub.cancelMove
    local notify         = EldforgeHub.notify

    -- Runtime status shared across modules
    EldforgeHub.Combat = EldforgeHub.Combat or {
        currentTarget      = nil,
        holdTarget         = nil,
        holdCF             = nil,
        retreatCF          = nil,
        retreatRecovering  = false,
        combatAimPos       = nil,
        currentTargetName  = "None",
        activeHuntMob      = nil,   -- Populated by 06 Guild Board / Boss Bounty
        activeBountyMob    = nil,
        playerGuardPaused  = false, -- Populated by 08 PlayerGuard
        inSkyHeal          = false,
        killsSession       = 0,
        lastSkillCastAt    = {},
        lastFastM1At       = 0,
        lastHeavyAt        = 0,
        _bowBusy           = false,
        _bowCooldownUntil  = 0,
    }
    local CombatState = EldforgeHub.Combat

    -- EQUIPPED SKILL LIST
    -- Only cast skills that are actually equipped (EquippedClassSkills, or active skill Tools if PlayerData is absent).
    local _skillGameData = nil
    local function isEquippedSkillTool(tool)
        if not tool or type(tool.IsA) ~= "function" or not tool:IsA("Tool") then return nil end
        if type(tool.GetAttribute) ~= "function" or tool:GetAttribute("activateWithoutEquip") ~= true then
            return nil
        end
        local skName = tool:GetAttribute("uid") or tool:GetAttribute("UID")
        if type(skName) ~= "string" or skName == "" then return nil end
        if not _skillGameData and ReplicatedStorage ~= nil then
            local ok, data = pcall(function() return require(ReplicatedStorage.Modules.Shared.Data.GameData) end)
            if ok and type(data) == "table" then _skillGameData = data end
        end
        local getSkillData = _skillGameData and type(_skillGameData.func) == "table" and _skillGameData.func.getSkillData
        if type(getSkillData) == "function" then
            local ok, skill = pcall(getSkillData, skName)
            if ok then
                return skill ~= nil and skName or nil
            end
        end
        return type(tool:GetAttribute("keybind")) == "number" and skName or nil
    end

    local function getEquippedClassSkillList()
        local list, seen = {}, {}
        local function addSkill(skName)
            if type(skName) == "string" and skName ~= "" and not seen[skName] then
                seen[skName] = true
                table.insert(list, skName)
            end
        end
        local pd = type(getPlayerDataFolder) == "function" and getPlayerDataFolder() or nil
        local eq = pd and pd:FindFirstChild("Equipment")
        local ecs = eq and eq:FindFirstChild("EquippedClassSkills")
        if ecs then
            for _, v in ipairs(ecs:GetChildren()) do
                local skName = v:IsA("ValueBase") and (v.Value ~= nil and tostring(v.Value) or "") or v.Name
                addSkill(skName)
            end
            return list
        end
        local bp = LocalPlayer and type(LocalPlayer.FindFirstChildOfClass) == "function"
            and LocalPlayer:FindFirstChildOfClass("Backpack") or nil
        local ch = type(getChar) == "function" and getChar() or nil
        for _, loc in ipairs({ bp, ch }) do
            if loc and type(loc.GetChildren) == "function" then
                for _, tool in ipairs(loc:GetChildren()) do
                    addSkill(isEquippedSkillTool(tool))
                end
            end
        end
        return list
    end
    -- END EQUIPPED SKILL LIST

    -- Equip the selected weapon slot (E here), never the first numeric skill Tool.
    local _lastEquipTry, _equipCharacter, _equipUID = -math.huge, nil, nil
    local _equipData = nil
    local equipStatus = { state = "IDLE", attempts = 0 }
    EldforgeHub.WeaponEquipStatus = equipStatus

    local function weaponToolIdentity(tool, selectedUID)
        if not tool or not tool:IsA("Tool") or tool:GetAttribute("activateWithoutEquip") == true then return nil end
        local uid = tool:GetAttribute("uid") or tool:GetAttribute("UID")
        if type(uid) ~= "string" or uid == "" then return nil end
        if not _equipData then
            local ok, data = pcall(function() return require(ReplicatedStorage.Modules.Shared.Data.GameData) end)
            if ok and type(data) == "table" then _equipData = data end
        end
        local item, skill = nil, nil
        if _equipData and type(_equipData.func) == "table" then
            if type(_equipData.func.getSkillData) == "function" then
                local ok, result = pcall(_equipData.func.getSkillData, uid)
                if ok then skill = result end
            end
            if type(_equipData.func.get) == "function" then
                local ok, result = pcall(_equipData.func.get, uid)
                if ok then item = result end
            end
        end
        if skill then return nil end
        local metadata = type(item) == "table" and item.Metadata or nil
        if metadata and metadata.activateWithoutEquip == true then return nil end
        if selectedUID ~= "" then
            if uid == selectedUID then return uid end
            return nil
        end
        -- No selected UID: only accept the game's dedicated weapon slot, not a guessed name.
        local slot = tool:GetAttribute("keybind") or (metadata and metadata.keybind)
        if slot == "E" and (tool:GetAttribute("activateWithoutEquip") == false
            or (metadata and metadata.activateWithoutEquip == false)) then return uid end
        return nil
    end

    local function ensureWeaponEquipped()
        local char = getChar()
        if not char then equipStatus.state = "NO_CHARACTER"; return false end
        local selectedUID = LocalPlayer:GetAttribute("EqWeapon")
        if type(selectedUID) ~= "string" then selectedUID = "" end
        equipStatus.expectedUID = selectedUID
        for _, tool in ipairs(char:GetChildren()) do
            local uid = weaponToolIdentity(tool, selectedUID)
            if uid then
                equipStatus.state, equipStatus.uid = "READY", uid
                equipStatus.keybind = tool:GetAttribute("keybind")
                equipStatus.lastError = nil
                return true, uid
            end
        end
        local backpack = LocalPlayer:FindFirstChildOfClass("Backpack")
        local candidate, candidateUID = nil, nil
        if backpack then
            for _, tool in ipairs(backpack:GetChildren()) do
                local uid = weaponToolIdentity(tool, selectedUID)
                if uid then candidate, candidateUID = tool, uid; break end
            end
        end
        if selectedUID == "brawler" or (selectedUID == "" and not candidate) then
            equipStatus.state, equipStatus.uid = "UNARMED", "brawler"
            return true, "brawler"
        end
        if not S.farm.autoEquip then equipStatus.state = "DISABLED"; return false end
        if not candidate then equipStatus.state = "WAITING_TOOL"; return false end
        if _equipCharacter ~= char or _equipUID ~= candidateUID then
            _equipCharacter, _equipUID, _lastEquipTry = char, candidateUID, -math.huge
        end
        equipStatus.uid, equipStatus.keybind = candidateUID, candidate:GetAttribute("keybind")
        if os.clock() - _lastEquipTry < 1.2 then equipStatus.state = "PENDING"; return false end
        _lastEquipTry = os.clock()
        equipStatus.attempts = equipStatus.attempts + 1
        local ok, err = pcall(function()
            local tm = getToolManager()
            if tm and type(tm.equipTool) == "function" then
                tm.equipTool(LocalPlayer, candidate)
            else
                local hum = getHum(char)
                assert(hum, "No humanoid")
                hum:EquipTool(candidate)
            end
        end)
        if not ok then equipStatus.state, equipStatus.lastError = "ERROR", tostring(err); return false end
        -- EquipTool returning without an error is not proof that the weapon is held.
        if candidate.Parent == char and weaponToolIdentity(candidate, selectedUID) then
            equipStatus.state, equipStatus.lastError = "READY", nil
            return true, candidateUID
        end
        equipStatus.state = "PENDING"
        return false
    end
    -- END WEAPON EQUIP HELPERS

    -- AUTOMATIC SKILL POLICY
    -- Applies only to hub casts, never to the game's manual hotbar/keybinds.
    local AUTO_DISABLED_SKILLS = { leapslash = true }
    local function autoSkillKey(value)
        return type(value) == "string" and value:lower():gsub("[^%w]", "") or ""
    end
    local function isDisabledSkillTable(tbl)
        if type(tbl) ~= "table" then return false end
        for _, field in ipairs({ "UID", "uid", "Id", "id", "Name", "name", "DisplayName", "displayName", "Title", "title" }) do
            if AUTO_DISABLED_SKILLS[autoSkillKey(tbl[field])] then return true end
        end
        if type(tbl.Metadata) == "table" then
            for _, field in ipairs({ "UID", "uid", "Id", "id", "Name", "name", "DisplayName", "displayName", "Title", "title" }) do
                if AUTO_DISABLED_SKILLS[autoSkillKey(tbl.Metadata[field])] then return true end
            end
        end
        return false
    end
    local _addonSkillData = nil
    local function canAutoCastSkill(skillId)
        if type(skillId) ~= "string" or skillId == "" then return false end
        if AUTO_DISABLED_SKILLS[autoSkillKey(skillId)] then return false end
        if not _equipData and ReplicatedStorage ~= nil then
            local ok, data = pcall(function() return require(ReplicatedStorage.Modules.Shared.Data.GameData) end)
            if ok and type(data) == "table" then _equipData = data end
        end
        local functions = _equipData and _equipData.func
        if type(functions) == "table" then
            for _, name in ipairs({ "getSkillData", "get" }) do
                if type(functions[name]) == "function" then
                    local ok, data = pcall(functions[name], skillId)
                    if ok and isDisabledSkillTable(data) then return false end
                end
            end
        end
        if _addonSkillData == nil and ReplicatedStorage and type(ReplicatedStorage.FindFirstChild) == "function" then
            local ea = ReplicatedStorage:FindFirstChild("EldforgeAddons")
            local sd = ea and type(ea.FindFirstChild) == "function" and ea:FindFirstChild("SkillData")
            if sd then
                local ok, tbl = pcall(require, sd)
                _addonSkillData = (ok and type(tbl) == "table") and tbl or false
            else
                _addonSkillData = false
            end
        end
        if type(_addonSkillData) == "table" and isDisabledSkillTable(_addonSkillData[skillId]) then
            return false
        end
        local bp = LocalPlayer and type(LocalPlayer.FindFirstChildOfClass) == "function" and LocalPlayer:FindFirstChildOfClass("Backpack") or nil
        local ch = type(getChar) == "function" and getChar() or nil
        for _, loc in ipairs({ bp, ch }) do
            if loc and type(loc.GetChildren) == "function" then
                for _, tool in ipairs(loc:GetChildren()) do
                    if type(tool.IsA) == "function" and tool:IsA("Tool") and type(tool.GetAttribute) == "function" then
                        local tUid = tool:GetAttribute("uid") or tool:GetAttribute("UID")
                        if tUid == skillId then
                            if AUTO_DISABLED_SKILLS[autoSkillKey(tool.Name)]
                                or AUTO_DISABLED_SKILLS[autoSkillKey(tool:GetAttribute("Name"))]
                                or AUTO_DISABLED_SKILLS[autoSkillKey(tool:GetAttribute("DisplayName"))]
                                or AUTO_DISABLED_SKILLS[autoSkillKey(tool:GetAttribute("Title"))] then
                                return false
                            end
                        end
                    end
                end
            end
        end
        return true
    end
    -- END AUTOMATIC SKILL POLICY

    -- Helper: check if mob belongs to selected zone via WorldZones.ZoneAt or bounding distance
    local _zoneMod = nil
    local function getMobZoneName(mob)
        local wzAttr = mob:GetAttribute("WildZone")
        if type(wzAttr) == "string" and wzAttr ~= "" then return wzAttr end
        local pos = getModelPos(mob)
        if not pos then return "" end
        if _zoneMod == nil then
            local rs = ReplicatedStorage:FindFirstChild("RojoShared")
            local wz = rs and rs:FindFirstChild("WorldZones")
            if wz then
                local ok, mod = pcall(require, wz)
                _zoneMod = (ok and type(mod) == "table") and mod or false
            else
                _zoneMod = false
            end
        end
        if type(_zoneMod) == "table" and type(_zoneMod.ZoneAt) == "function" then
            local ok, zn = pcall(_zoneMod.ZoneAt, pos)
            if ok and type(zn) == "string" then return zn end
        end
        local bestZ, bestD = "", math.huge
        for _, z in ipairs(ELD.ZONES) do
            local d = (pos - z.center).Magnitude
            if d < bestD then bestD = d; bestZ = z.name end
        end
        return bestZ
    end

    local hasNetOwner = type(isnetworkowner) == "function"
    local hasSetHidden = type(sethiddenproperty) == "function"
    local hasGetHidden = type(gethiddenproperty) == "function"
    local hasSetSim = type(setsimulationradius) == "function"

    local function getMobOwnerPart(mob)
        if not mob or not mob.Parent then return nil end
        return mob:FindFirstChild("HumanoidRootPart")
            or mob.PrimaryPart
            or mob:FindFirstChild("Torso")
            or mob:FindFirstChild("UpperTorso")
            or mob:FindFirstChild("Head")
            or mob:FindFirstChildWhichIsA("BasePart")
    end

    local function isMobOwned(mob)
        if not hasNetOwner then return false end
        local part = getMobOwnerPart(mob)
        if not (part and part:IsA("BasePart") and not part.Anchored) then
            return false
        end
        local okOw, resOw = pcall(isnetworkowner, part)
        return okOw and resOw == true
    end

    -- Target Scorer
    local function pickFarmTarget()
        local hrp = getHRP()
        if not hrp then return nil end
        local myPos = hrp.Position
        local maxRange = tonumber(S.farm.scanRange) or 900
        local mode = S.farm.mode

        local desiredName = nil
        if mode == "Specific Mob" then
            desiredName = tostring(S.farm.specificMob or ""):lower()
        elseif mode == "Guild Hunt / Bounty" then
            local qm = CombatState.activeBountyMob or CombatState.activeHuntMob
            if type(qm) == "string" and qm ~= "" then
                desiredName = qm:lower()
            end
        end

        local selectedBosses = nil
        if mode == "Bosses Only" and type(S.farm.bossTargets) == "table" then
            for key, enabled in pairs(S.farm.bossTargets) do
                if enabled == true and type(key) == "string" and key ~= "" then
                    selectedBosses = selectedBosses or {}
                    table.insert(selectedBosses, key)
                end
            end
        end

        local bestMob, bestScore = nil, math.huge
        for _, mob in ipairs(getAllMobs(maxRange)) do
            local allowed = true
            if mode == "Bosses Only" then
                allowed = isBossModel(mob)
                if allowed and selectedBosses then
                    allowed = false
                    for _, bossKey in ipairs(selectedBosses) do
                        if matchesMobType(mob, bossKey) then
                            allowed = true
                            break
                        end
                    end
                end
            elseif mode == "Selected Zone" then
                allowed = (getMobZoneName(mob):lower() == tostring(S.farm.selectedZone or ""):lower())
            elseif desiredName and desiredName ~= "" then
                allowed = matchesMobType(mob, desiredName)
            end

            if allowed then
                -- Keep a still-eligible target; ownership changes and local HP-zero
                -- attempts must not cause the farm to bounce between live mobs.
                if mob == CombatState.currentTarget then return mob end
                local mPos = getModelPos(mob)
                if mPos then
                    local dist = (mPos - myPos).Magnitude
                    local hp, maxHp = getMobHP(mob)
                    local hpBonus = (maxHp > 0) and ((hp / maxHp) * 15) or 0
                    local score = dist + hpBonus
                    if score < bestScore then
                        bestScore = score
                        bestMob = mob
                    end
                end
            end
        end
        return bestMob
    end

    -- Farm position geometry: keep the character upright at every offset.
    local function computeFarmTargetCF(mob)
        local mPos = getModelPos(mob)
        if not mPos then return nil end
        local mHrp = mob:FindFirstChild("HumanoidRootPart") or mob.PrimaryPart
        local look = (mHrp and mHrp:IsA("BasePart")) and mHrp.CFrame.LookVector or Vector3.new(0, 0, -1)
        local flatLook = Vector3.new(look.X, 0, look.Z)
        flatLook = (flatLook.Magnitude > 0.05) and flatLook.Unit or Vector3.new(0, 0, -1)

        local dist = math.clamp(tonumber(S.farm.dist) or 7, 2, 45)
        if S.farm.bowLongShot then
            local eqUid = getEquippedToolInfo() or LocalPlayer:GetAttribute("EqWeapon")
            if EldforgeHub.getWeaponCategory(eqUid) == "Bow" then
                dist = math.max(dist, 42)
            end
        end
        local posMode = S.farm.posMode
        if EldforgeHub.isGroundedMovement and EldforgeHub.isGroundedMovement()
            and (posMode == "Above" or posMode == "Below") then posMode = "Behind" end
        local standPos
        if posMode == "Above" then
            -- Tiny horizontal offset keeps lookAt upright & prevents straight-down singularity
            standPos = mPos - flatLook * 2.5 + Vector3.new(0, dist, 0)
        elseif posMode == "Below" then
            standPos = mPos - flatLook * 2.0 - Vector3.new(0, dist, 0)
        elseif posMode == "Stand Front" then
            standPos = mPos + flatLook * dist
        else -- "Behind"
            standPos = mPos - flatLook * dist
        end
        local aimHoriz = Vector3.new(mPos.X, standPos.Y, mPos.Z)
        if (aimHoriz - standPos).Magnitude < 0.05 then
            return CFrame.new(standPos)
        end
        return CFrame.lookAt(standPos, aimHoriz)
    end

    -- ========================================================================
    -- ONE COMBAT MOVEMENT WRITER, SHARED PHYSICS OWNERSHIP
    -- ========================================================================
    local prevHoldActive = false
    local lastWrittenCF, lastWrittenRoot = nil, nil
    local reportGuardReady = false
    CombatState.movement = {
        blocked = false, corrections = 0, maxStepStuds = 0,
        maxExternalDisplacement = 0, history = {}, guardUntil = 0,
    }
    local function setFarmNoclip(on)
        EldforgeHub.setNoclipOwner("Combat", on)
    end

    local function releaseCombatHover()
        setFarmNoclip(false)
        EldforgeHub.setPhysicsHold("Combat", false)
    end

    local function clearCombatHold(keepPosition)
        CombatState.holdTarget = nil
        CombatState.combatAimPos = nil
        if keepPosition and prevHoldActive then return end
        CombatState.holdCF = nil
        CombatState.retreatCF = nil
        CombatState.retreatRecovering = false
        lastWrittenCF, lastWrittenRoot = nil, nil
        releaseCombatHover()
        if prevHoldActive then
            prevHoldActive = false
            if not S.player.flyEnabled and not CombatState.inSkyHeal then
                local hrp = getHRP()
                if hrp and hrp.Parent then hrp.AssemblyLinearVelocity = Vector3.zero end
            end
        end
    end
    regCleanup(function()
        clearCombatHold()
    end)

    local function resetCombatMovement()
        if EldforgeHub.resetGroundedMovement then EldforgeHub.resetGroundedMovement() end
        CombatState.movement.blocked = false
        reportGuardReady = false
        lastWrittenCF, lastWrittenRoot = nil, nil
    end

    local function resumeCombatMovementAfterCorrection(displacement, actual, expected)
        local movement = CombatState.movement
        movement.blocked = false
        movement.corrections = movement.corrections + 1
        local function xyz(v) return { x = v.X, y = v.Y, z = v.Z } end
        table.insert(movement.history, {
            time = os.clock(), displacement = displacement,
            actual = xyz(actual), expected = xyz(expected),
        })
        if #movement.history > 16 then table.remove(movement.history, 1) end
        -- Keep feature toggles and the intended target. Rebase the single writer on actual position.
        movement.lastAction = "CONTINUE_AFTER_CORRECTION"
        lastWrittenCF, lastWrittenRoot = nil, nil
        -- A displacement is evidence, not an identified server guard or kick counter.
        warn(("[Eldforge Movement] Continuing after external displacement: %.2f studs"):format(displacement))
        pcall(function()
            if type(writefile) == "function" and type(makefolder) == "function" then
                makefolder("BeverlyHub")
                makefolder("BeverlyHub/Eldforge")
                writefile("BeverlyHub/Eldforge/movement-last.json", HttpService:JSONEncode(movement))
            end
        end)
        if not movement.lastNoticeAt or os.clock()-movement.lastNoticeAt>5 then
            movement.lastNoticeAt=os.clock()
            notify("Movement continuing", "Position corrected; same target retained and bounded movement resumed.", 3)
        end
    end

    local function armCombatMovementGuard()
            CombatState.movement.guardUntil = os.clock() + 10
            if EldforgeHub.MovementCallbackStats and not EldforgeHub.MovementCallbackStats.ready then reportGuardReady=false end
            if not reportGuardReady then
                reportGuardReady = type(EldforgeHub.ensureNamecallHook) == "function" and EldforgeHub.ensureNamecallHook()
                if not reportGuardReady then
                    CombatState.movement.blocked = true
                    CombatState.movement.pauseReason = "movement report guard unavailable"
                    S.farm.enabled, S.farm.fastM1, S.quests.autoStoryQuest = false, false, false
                    clearCombatHold()
                    notify("Movement paused", "Movement report guard could not be installed; no automatic movement started.", 7)
                    return false
                end
            end
        return true
    end

    -- Ballistic aim helper with velocity lead + Eldforge bow gravity drop (-35) compensation
    local function getBallisticAimPos(target, chargeSec)
        local tPos = getModelPos(target)
        if not tPos then return nil end
        local aimBase = tPos + Vector3.new(0, 0.85, 0)
        local tPart = target:FindFirstChild("HumanoidRootPart") or target.PrimaryPart
        local hrp = getHRP()
        if tPart and tPart:IsA("BasePart") and hrp then
            local dist = (aimBase - hrp.Position).Magnitude
            local cFrac = math.clamp((tonumber(chargeSec) or 1.35) / 1.4, 0, 1)
            local arrowSpd = 80 + (400 - 80) * cFrac
            local flightT = math.clamp(dist / arrowSpd, 0.01, 0.45)
            local vel = tPart.AssemblyLinearVelocity
            if vel.Magnitude < 140 then
                aimBase = aimBase + Vector3.new(vel.X * flightT, vel.Y * flightT * 0.4, vel.Z * flightT)
            end
            -- Gravity compensation: Eldforge arrows have Acceleration = Vector3.new(0, -35, 0)
            local uid = getEquippedToolInfo()
            if EldforgeHub.getWeaponCategory(uid or LocalPlayer:GetAttribute("EqWeapon")) == "Bow" then
                aimBase = aimBase + Vector3.new(0, 0.5 * 35 * (flightT * flightT), 0)
            end
        end
        return aimBase
    end

    -- Fallback nearest-enemy aim when Bow Auto-Aim is enabled outside Farm/Quest
    local function findManualBowAimPos()
        local hrp = getHRP()
        if not hrp then return nil end
        local best, bestD = nil, 220
        for _, m in ipairs(getAllMobs(220)) do
            local p = getModelPos(m)
            if p then
                local d = (p - hrp.Position).Magnitude
                if d < bestD then bestD = d; best = m end
            end
        end
        return best and getBallisticAimPos(best, S.farm.bowChargeSec) or nil
    end

    local BIND_COMBAT_HOLD = "BeverlyEldforgeCombatHold_" .. tostring(EldforgeHub.Epoch)
    RunService:BindToRenderStep(BIND_COMBAT_HOLD, Enum.RenderPriority.Character.Value + 2, function(dt)
        if not isAliveEpoch() then return end
        if EldforgeHub.isGroundedMovement and EldforgeHub.isGroundedMovement() then
            releaseCombatHover()
            prevHoldActive = false
            lastWrittenCF, lastWrittenRoot = nil, nil
            return
        end
        local wantActive = (S.farm.enabled or S.quests.autoStoryQuest or (S.gather and S.gather.enabled))
            and (not CombatState.playerGuardPaused)
            and (not S.player.flyEnabled)
            and (not CombatState.movement.blocked)
            and (not EldforgeHub.isMoveActive())
            and (CombatState.holdTarget ~= nil or CombatState.holdCF ~= nil or CombatState.retreatCF ~= nil)

        if not wantActive or not isLocalAlive() then
            if prevHoldActive then clearCombatHold() end
            return
        end

        local hrp = getHRP()
        local hum = getHum()
        if CombatState.holdTarget and not isMobAlive(CombatState.holdTarget) then
            CombatState.holdTarget = nil
            CombatState.combatAimPos = nil
        end
        local destCF = CombatState.retreatCF
            or (CombatState.holdTarget and computeFarmTargetCF(CombatState.holdTarget))
            or CombatState.holdCF
        if not hrp or not hum or not destCF then return end

        if S.farm.movementGuard and not armCombatMovementGuard() then return end

        if lastWrittenRoot == hrp and lastWrittenCF then
            local displacement = (hrp.Position - lastWrittenCF.Position).Magnitude
            CombatState.movement.maxExternalDisplacement = math.max(CombatState.movement.maxExternalDisplacement, displacement)
            if displacement > 8 then
                resumeCombatMovementAfterCorrection(displacement, hrp.Position, lastWrittenCF.Position)
            end
        end

        prevHoldActive = true
        if CombatState.retreatRecovering and CombatState.holdTarget
            and math.abs(destCF.Position.Y - hrp.Position.Y) < 3 then
            CombatState.retreatRecovering = false
        end
        local hoverMode = CombatState.inSkyHeal or CombatState.retreatRecovering
            or S.farm.posMode == "Above" or S.farm.posMode == "Below"
        if hoverMode then
            if type(EldforgeHub.releaseFallExemption) == "function" then
                EldforgeHub.releaseFallExemption()
            end
            EldforgeHub.setPhysicsHold("Combat", true)
            setFarmNoclip(true)
        else
            releaseCombatHover()
        end
        hrp.AssemblyLinearVelocity = Vector3.zero
        hrp.AssemblyAngularVelocity = Vector3.zero

        -- Combat always uses bounded steps, even if the general instant-travel option is enabled.
        local speed = math.min(math.clamp(tonumber(S.ui.glideSpeed) or 145, 5, 380),
            math.clamp(tonumber(S.player.flySpeed) or 80, 5, 350))
        local nextCF = EldforgeHub.stepMovementCF(hrp.CFrame, destCF, dt, speed)
        CombatState.movement.maxStepStuds = math.max(CombatState.movement.maxStepStuds, (nextCF.Position - hrp.Position).Magnitude)
        if EldforgeHub.applyMovementStep then
            nextCF = EldforgeHub.applyMovementStep(hrp, destCF, dt, speed)
        else
            hrp.CFrame = nextCF
        end
        lastWrittenCF, lastWrittenRoot = nextCF, hrp
        CombatState.holdCF = nextCF

        CombatState.combatAimPos = CombatState.holdTarget and getBallisticAimPos(CombatState.holdTarget, S.farm.bowChargeSec) or nil
    end)
    regCleanup(function()
        pcall(function() RunService:UnbindFromRenderStep(BIND_COMBAT_HOLD) end)
    end)

    -- Sky Retreat Heal
    local function maybeSkyHeal()
        if EldforgeHub.isGroundedMovement and EldforgeHub.isGroundedMovement() then return false end
        if not S.farm.skyHeal then return false end
        local hum = getHum()
        local hrp = getHRP()
        if not hum or not hrp or hum.MaxHealth <= 0 then return false end
        local pct = (hum.Health / hum.MaxHealth) * 100
        if pct > (tonumber(S.farm.healPct) or 35) then
            CombatState.inSkyHeal = false
            return false
        end

        CombatState.inSkyHeal = true
        CombatState.holdTarget = nil
        CombatState.retreatCF = CFrame.new(hrp.Position + Vector3.new(0, 135, 0)) * (hrp.CFrame - hrp.Position)
        local resumeAt = tonumber(S.farm.resumePct) or 80
        while isAliveEpoch() and S.farm.enabled and S.farm.skyHeal
            and not CombatState.playerGuardPaused and not S.player.flyEnabled
            and not CombatState.movement.blocked and not EldforgeHub.isMoveActive() do
            hum = getHum()
            hrp = getHRP()
            if not hum or not hrp or hum.Health <= 0 then break end
            if ((hum.Health / hum.MaxHealth) * 100) >= resumeAt then
                break
            end
            -- RenderStepped owns the entire ascent/hold; this loop only checks health.
            task.wait(0.1)
        end
        CombatState.inSkyHeal = false
        CombatState.retreatCF = nil
        CombatState.retreatRecovering = true
        return true
    end

    -- Unified Combat Action Dispatcher across Weapons / Bows / Staffs / Brawler / Spirit / Race / Art
    local _playerAimAns = nil
    local function pushPlayerAim(aimVec)
        if not aimVec then return end
        if _playerAimAns == nil then
            local rem = getAddonRemote("PlayerAimStream")
            _playerAimAns = rem or false
        end
        if typeof(_playerAimAns) == "Instance" and (_playerAimAns:IsA("RemoteEvent") or _playerAimAns:IsA("UnreliableRemoteEvent")) then
            pcall(function() _playerAimAns:FireServer(aimVec) end)
        end
    end

    local function getAimCFForTarget(target, chargeSec)
        local pos = getBallisticAimPos(target, chargeSec)
        if pos then
            return CFrame.new(pos)
        end
        local hrp = getHRP()
        return hrp and (hrp.CFrame * CFrame.new(0, 0, -25)) or CFrame.new()
    end

    local function fireCombatRotation(target)
        if not target or not isLocalAlive() or CombatState.movement.blocked or CombatState.playerGuardPaused then return end
        local Events = getEvents()
        if not Events or not Events.Combat then return end

        local ready, uid = ensureWeaponEquipped()
        if not ready then return end
        local cat = getWeaponCategory(uid)
        local chargeSec = math.clamp(tonumber(S.farm.bowChargeSec) or 1.40, 0.45, 1.50)
        local aimCF = getAimCFForTarget(target, chargeSec)
        CombatState.combatAimPos = aimCF.Position
        if S.farm.bowAutoAim then
            pushPlayerAim(aimCF.Position)
        end
        local now = os.clock()

        -- 1. Primary Attack (Bow / Staff / Gun / Melee)
        if S.farm.autoAttack or S.farm.fastM1 then
            local baseRate = (cat == "Bow") and 0.65 or 0.32
            local rate = S.farm.fastM1 and math.clamp(tonumber(S.farm.fastM1Rate) or 0.14, 0.05, 0.6) or baseRate
            if cat == "Bow" then
                if (not CombatState._bowBusy) and now >= (CombatState._bowCooldownUntil or 0) then
                    CombatState._bowBusy = true
                    CombatState.lastFastM1At = now
                    pcall(function()
                        Events.Combat:Fire({ action = "fire", content = uid, args = { doAction = "hold", mouseHit = aimCF } })
                    end)
                    task.delay(chargeSec, function()
                        if isAliveEpoch() then
                            local freshCF = (target and target.Parent and isMobAlive(target)) and getAimCFForTarget(target, chargeSec) or aimCF
                            local aimActive = isLocalAlive() and (S.farm.fastM1
                                or ((S.farm.enabled or S.quests.autoStoryQuest or (S.gather and S.gather.enabled)) and CombatState.holdTarget == target))
                            if aimActive then
                                CombatState.combatAimPos = freshCF.Position
                                if S.farm.bowAutoAim then
                                    pushPlayerAim(freshCF.Position)
                                end
                            end
                            pcall(function()
                                Events.Combat:Fire({ action = "fire", content = uid, args = { doAction = "release", mouseHit = freshCF } })
                            end)
                        end
                        -- Wait for the starter bow's 0.75 s reload, including in Fast M1 mode.
                        CombatState._bowCooldownUntil = os.clock() + 0.80
                        CombatState._bowBusy = false
                    end)
                end
            elseif (now - CombatState.lastFastM1At) >= rate then
                CombatState.lastFastM1At = now
                if cat == "Staff" or cat == "Gun" then
                    pcall(function()
                        Events.Combat:Fire({ action = "fire", content = uid, args = { mouseHit = aimCF } })
                    end)
                else
                    pcall(function()
                        Events.Combat:Fire({ action = "melee_attack", content = uid })
                    end)
                end
            end
        end

        -- 2. Heavy / Critical / Staff Special / Bow StrongShoot (never interrupt active Bow charge!)
        if S.farm.autoHeavy and (not CombatState._bowBusy)
            and (cat ~= "Bow" or now >= (CombatState._bowCooldownUntil or 0))
            and (now - CombatState.lastHeavyAt) >= 2.2 then
            CombatState.lastHeavyAt = now
            pcall(function()
                if cat == "Bow" then
                    Events.Combat:Fire({ action = "strongShoot", content = uid, args = { state = "startup", mouseHit = aimCF } })
                    CombatState._bowCooldownUntil = math.max(CombatState._bowCooldownUntil or 0, now + 0.18)
                elseif cat == "Staff" then
                    Events.Combat:Fire({ action = "plasma_beam", content = uid })
                else
                    local hum = getHum()
                    local isAir = hum and (hum.FloorMaterial == Enum.Material.Air)
                    Events.Combat:Fire({ action = isAir and "aerial_attack" or "critical_attack", content = uid })
                end
            end)
        end

        -- 3. Class & Weapon Skills
        if S.farm.autoSkills then
            local skills = getEquippedClassSkillList()
            local cdGap = math.clamp(tonumber(S.farm.skillInterval) or 0.45, 0.15, 5.0)
            for _, skId in ipairs(skills) do
                local last = CombatState.lastSkillCastAt[skId] or 0
                if canAutoCastSkill(skId) and (now - last) >= math.max(cdGap, 1.8) then
                    CombatState.lastSkillCastAt[skId] = now
                    pcall(function()
                        Events.Combat:Fire({ action = skId, content = uid, args = { mouseHit = aimCF } })
                    end)
                    break -- Fire one skill per pulse cleanly
                end
            end
        end

        -- 4. Weapon Art (when WA_Uid exists & WA_ReadyAt <= serverTime)
        if S.farm.autoWeaponArt then
            local waUid = LocalPlayer:GetAttribute("WA_Uid")
            local waReady = tonumber(LocalPlayer:GetAttribute("WA_ReadyAt")) or 0
            local srvNow = Workspace:GetServerTimeNow()
            if type(waUid) == "string" and waUid ~= "" and canAutoCastSkill(waUid) and srvNow >= waReady then
                local waRem = getAddonRemote("WeaponArt")
                if waRem then
                    pcall(function()
                        waRem:FireServer("cast", { aim = aimCF.Position })
                    end)
                end
            end
        end

        -- 5. Race Skill (e.g. Dragonborn Breath)
        if S.farm.autoRaceSkill then
            local rsAttr = LocalPlayer:GetAttribute("RaceSkill")
            local rsReady = tonumber(LocalPlayer:GetAttribute("RaceSkillReadyAt")) or 0
            local srvNow = Workspace:GetServerTimeNow()
            if rsAttr == "Dragonborn" and srvNow >= rsReady then
                local rsRem = getAddonRemote("RaceSkill")
                local hrp = getHRP()
                if rsRem and hrp then
                    local dir = (aimCF.Position - hrp.Position)
                    dir = (dir.Magnitude > 0.05) and dir.Unit or hrp.CFrame.LookVector
                    pcall(function() rsRem:FireServer("Breath", dir) end)
                end
            end
        end

        -- 6. Forge Spirit Companion Attack
        if S.farm.autoSpirit and LocalPlayer:GetAttribute("FS_Summoned") == true then
            local addonIn = getAddonRemote("AddonInput")
            if addonIn then
                pcall(function() addonIn:FireServer("Spirit", "m1", aimCF.Position) end)
            end
        end
    end

    -- Fast M1 standalone pulse (even when Farm toggle is off, if user only enables Fast M1!)
    spawnLoop("FastM1", function()
        if not S.farm.fastM1 or S.farm.enabled or CombatState.movement.blocked or CombatState.playerGuardPaused then
            task.wait(0.15)
            return
        end
        if not isLocalAlive() then task.wait(0.2); return end
        local target = CombatState.currentTarget or pickFarmTarget()
        if target then
            fireCombatRotation(target)
        end
        task.wait(math.clamp(tonumber(S.farm.fastM1Rate) or 0.14, 0.05, 0.5))
    end)

    -- Unified combat step helper shared by BOTH MobFarm (02) AND AutoStoryQuest (06)
    local function stepCombatAgainst(target)
        if not (S.farm.enabled or S.quests.autoStoryQuest) or CombatState.playerGuardPaused
            or (S.player.flyEnabled and not (EldforgeHub.isGroundedMovement and EldforgeHub.isGroundedMovement()))
            or CombatState.movement.blocked or EldforgeHub.isMoveActive() then
            clearCombatHold()
            return false
        end
        if not target or not isMobAlive(target) or not isLocalAlive() then
            clearCombatHold()
            return false
        end
        CombatState.currentTarget = target
        CombatState.currentTargetName = getMobDisplayName(target)
        local hrp = getHRP()
        local destCF = computeFarmTargetCF(target)
        if EldforgeHub.isGroundedMovement and EldforgeHub.isGroundedMovement() then
            releaseCombatHover()
            CombatState.holdTarget = target
            if not hrp or not destCF then return false end
            if (destCF.Position-hrp.Position).Magnitude > 4 then
                local arrived = EldforgeHub.moveToCFrame(destCF, false, function()
                    return (S.farm.enabled or S.quests.autoStoryQuest) and not CombatState.playerGuardPaused
                        and isMobAlive(target)
                end)
                if not arrived then return false end
            end
            hrp = getHRP()
            destCF = computeFarmTargetCF(target)
            if hrp and destCF and (destCF.Position-hrp.Position).Magnitude <= 8 then fireCombatRotation(target) end
            return true
        end
        -- A streamed mob can be thousands of studs away. Do not let the close-range
        -- combat writer cut a long unsupported chord through the map to reach it.
        if S.farm.movementGuard and hrp and destCF and (destCF.Position - hrp.Position).Magnitude > 80
            and type(EldforgeHub.getSurfaceTransitLeg) == "function" then
            if not armCombatMovementGuard() then return false end
            clearCombatHold()
            CombatState.approachActive = true
            local targetPos = getModelPos(target)
            local arrived = targetPos and EldforgeHub.moveToCFrame(CFrame.new(targetPos), false)
            CombatState.approachActive = false
            if not arrived or not isAliveEpoch() or not isMobAlive(target)
                or not (S.farm.enabled or S.quests.autoStoryQuest) then return false end
            hrp = getHRP()
            destCF = computeFarmTargetCF(target)
            if not hrp or not destCF then return false end
            if (destCF.Position - hrp.Position).Magnitude > 80 then return true end
        end
        -- Close-range target geometry, offsets and attack scheduling stay unchanged.
        CombatState.holdTarget = target
        if hrp and destCF and (destCF.Position - hrp.Position).Magnitude <= 8 then
            fireCombatRotation(target)
        end
        return true
    end

    -- Main Mob & Boss Farm Loop
    spawnLoop("MobFarm", function()
        if not S.farm.enabled or CombatState.playerGuardPaused then
            CombatState.currentTarget = nil
            CombatState.currentTargetName = "Idle"
            if not S.quests.autoStoryQuest then
                clearCombatHold()
            end
            task.wait(0.2)
            return
        end
        if not isLocalAlive() then
            clearCombatHold()
            task.wait(0.3)
            return
        end
        if maybeSkyHeal() then
            clearCombatHold(true)
            return
        end

        local target = pickFarmTarget()
        if not target then
            clearCombatHold(true)
            CombatState.currentTarget = nil
            CombatState.currentTargetName = "Scanning..."
            -- A specific species may be outside the scan radius or not streamed.
            -- Reuse the verified spawner/zone patrol instead of waiting forever.
            if S.farm.mode == "Specific Mob" then
                local wanted = tostring(S.farm.specificMob or "")
                if wanted == "" then
                    CombatState.currentTargetName = "Select a specific mob"
                    task.wait(0.25)
                elseif type(EldforgeHub.patrolMissingMob) ~= "function" then
                    CombatState.currentTargetName = "Waiting patrol service: " .. wanted
                    task.wait(0.25)
                else
                    CombatState.currentTargetName = "Seeking -> " .. wanted
                    CombatState.approachActive = true
                    local ok, foundRoute = pcall(EldforgeHub.patrolMissingMob, wanted, nil, nil, false)
                    CombatState.approachActive = false
                    if not ok then error(foundRoute) end
                    if not foundRoute then
                        CombatState.currentTargetName = "No spawn route: " .. wanted
                        task.wait(0.5)
                    end
                end
            -- If Boss Route active and selected boss coords known, cycle through them!
            elseif S.farm.bossRoute and type(S.farm.bossTargets) == "table" then
                local routeBosses = {}
                for _, b in ipairs(ELD.BOSSES or {}) do
                    if S.farm.bossTargets[b.id] == true or S.farm.bossTargets[b.name] == true then
                        table.insert(routeBosses, b)
                    end
                end
                if #routeBosses > 0 then
                    CombatState.bossRouteIdx = ((tonumber(CombatState.bossRouteIdx) or 0) % #routeBosses) + 1
                    local b = routeBosses[CombatState.bossRouteIdx]
                    CombatState.currentTargetName = "Traveling -> " .. b.name
                    local y = EldforgeHub.findGroundY(b.x, b.z, 550)
                    moveToCFrame(CFrame.new(b.x, y, b.z), false)
                    task.wait(0.5)
                else
                    task.wait(0.25)
                end
            elseif S.farm.mode == "Guild Hunt / Bounty" then
                local qm = CombatState.activeBountyMob or CombatState.activeHuntMob
                if type(qm) == "string" and qm ~= "" and type(EldforgeHub.patrolMissingMob) == "function" then
                    EldforgeHub.patrolMissingMob(qm, nil, nil, false)
                else
                    task.wait(0.25)
                end
            else
                task.wait(0.25)
            end
            return
        end

        stepCombatAgainst(target)
        task.wait(S.farm.fastM1 and math.clamp(tonumber(S.farm.fastM1Rate) or 0.14, 0.05, 0.25) or 0.14)
    end)

    -- ========================================================================
    -- INSTAKILL & OWNERSHIP VISUALIZER (Replicated cleanly from Four Blues)
    -- ========================================================================
    local ikHighlights = {}
    local function clearIKHighlights()
        for mob, hl in pairs(ikHighlights) do
            pcall(function() hl:Destroy() end)
            ikHighlights[mob] = nil
        end
    end
    regCleanup(clearIKHighlights)

    local function countHighlights()
        local c = 0
        for _ in pairs(ikHighlights) do c = c + 1 end
        return c
    end

    local IKState = {
        kills = 0,
        ownedNearby = 0,
        totalNearby = 0,
        status = "Off",
        lastSimPulseAt = 0,
        autoTicks = 0,
        attempts = 0,
        recoveryWindows = 0,
        events = {},
        zeroWarnings = setmetatable({}, { __mode = "k" }),
        outcomes = setmetatable({}, { __mode = "k" }),
        skippedLocalZero = 0,
        deathSignals = 0,
        rewardSignals = 0,
        unverified = 0,
        recovery = setmetatable({}, { __mode = "k" }),
        pendingHPZero = setmetatable({}, { __mode = "k" }),
    }
    EldforgeHub.InstaKill = IKState

    -- RECOVERY-GATED HP ZERO: the payload is exactly the source's Health = 0.
    -- Source users choose recovery timing manually; this observer automates it.
    -- Initial GettingUp alone is NOT evidence: a prior knock/stun must be seen.
    local function logInstaKill(kind, mob, detail)
        local event = { at = os.clock(), kind = kind, target = mob and mob.Name or nil, detail = detail }
        table.insert(IKState.events, event)
        if #IKState.events > 128 then table.remove(IKState.events, 1) end
    end

    local function snapshotInstaKillRewards()
        local out = {}
        if type(EldforgeHub.getStatVal) == "function" then
            for _, key in ipairs({ "XP", "Level" }) do
                local ok, value = pcall(EldforgeHub.getStatVal, key)
                if ok and type(value) == "number" and value == value then out[key] = value end
            end
        end
        local qs = EldforgeHub.QuestsState
        if qs then
            out.story = tonumber(qs.storyDoneCount)
            out.guild = tonumber(qs.guildDone)
        end
        return out
    end

    local function pollInstaKillOutcomes()
        local now = os.clock()
        local rewards = snapshotInstaKillRewards()
        for mob, outcome in pairs(IKState.outcomes) do
            local addonHP = mob:GetAttribute("AddonHP")
            local death = mob:GetAttribute("Died") == true or mob:GetAttribute("AddonBossDead") == true
                or (type(addonHP) == "number" and addonHP <= 0 and (tonumber(mob:GetAttribute("AddonMaxHP")) or 0) > 0)
            if death and not outcome.deathObserved then
                outcome.deathObserved = true
                IKState.deathSignals = IKState.deathSignals + 1
                logInstaKill("DEATH_SIGNAL", mob, "Death flag/AddonHP observed; not proof of attack attribution")
            end
            if not outcome.rewardObserved and now <= outcome.deadline then
                local changes = {}
                for _, key in ipairs({ "XP", "Level", "story", "guild" }) do
                    if type(outcome.before[key]) == "number" and type(rewards[key]) == "number"
                        and rewards[key] > outcome.before[key] then changes[key] = rewards[key] - outcome.before[key] end
                end
                if next(changes) then
                    outcome.rewardObserved = true
                    IKState.rewardSignals = IKState.rewardSignals + 1
                    logInstaKill("REWARD_CHANGE_UNATTRIBUTED", mob, changes)
                end
            end
            if not mob.Parent and not outcome.removalObserved then
                outcome.removalObserved = true
                logInstaKill("REMOVED_UNVERIFIED", mob, "Removal may be streaming/despawn, not kill confirmation")
            end
            if now > outcome.deadline then
                if not outcome.deathObserved then
                    IKState.unverified = IKState.unverified + 1
                    logInstaKill("UNVERIFIED", mob, "No death evidence in observation window; local HP is not restored")
                end
                IKState.outcomes[mob] = nil
            end
        end
    end

    function EldforgeHub.getInstaKillReport()
        return {
            version = "single-target-v1", status = IKState.status,
            activeTarget = IKState.activeTarget and IKState.activeTarget.Name or nil,
            attempts = IKState.attempts, skippedLocalZero = IKState.skippedLocalZero,
            deathSignals = IKState.deathSignals, rewardSignals = IKState.rewardSignals,
            unverified = IKState.unverified, killCreditVerified = false, events = IKState.events,
        }
    end

    local function matchesInstaKillSelection(mob)
        local mode = S.farm.mode
        if mode == "Specific Mob" then
            return matchesMobType(mob, tostring(S.farm.specificMob or ""))
        elseif mode == "Selected Zone" then
            return getMobZoneName(mob):lower() == tostring(S.farm.selectedZone or ""):lower()
        elseif mode == "Guild Hunt / Bounty" then
            local wanted = CombatState.activeBountyMob or CombatState.activeHuntMob
            return type(wanted) == "string" and wanted ~= "" and matchesMobType(mob, wanted)
        elseif mode == "Bosses Only" then
            if not isBossModel(mob) then return false end
            local selected = false
            for key, enabled in pairs(S.farm.bossTargets or {}) do
                if enabled then
                    selected = true
                    if matchesMobType(mob, key) then return true end
                end
            end
            return not selected
        end
        return true
    end

    local function checkInstaKillCandidate(mob, folder, origin, range)
        if not mob or mob.Parent ~= folder or not mob:IsA("Model") or Players:GetPlayerFromCharacter(mob)
            or mob:GetAttribute("Died") == true or mob:GetAttribute("AddonBossDead") == true
            or mob:GetAttribute("PetOwner") ~= nil or mob:GetAttribute("TameBy") ~= nil
            or mob:GetAttribute("AddonHPFriendly") == true or not matchesInstaKillSelection(mob) then return nil end
        local hum = mob:FindFirstChildOfClass("Humanoid")
        local pos = getModelPos(mob)
        if not hum or not pos or (pos - origin).Magnitude > range then return nil end
        local addonHP = mob:GetAttribute("AddonHP")
        if type(addonHP) == "number" and addonHP <= 0 then return nil end
        return hum, (pos - origin).Magnitude
    end

    local function warnInstaKillLocalZero(mob)
        if not IKState.zeroWarnings[mob] then
            IKState.zeroWarnings[mob] = true
            IKState.skippedLocalZero = IKState.skippedLocalZero + 1
            local own = IKState.pendingHPZero[mob] ~= nil
            logInstaKill("LOCAL_ZERO_SKIPPED", mob, own and "Our previous local write: no duplicate zero or HP restoration"
                or "HP already 0; source unknown; no write or HP restoration")
        end
    end

    local function resetInstaKillRecovery()
        for mob, record in pairs(IKState.recovery) do
            for _, connection in ipairs(record.connections) do connection:Disconnect() end
            IKState.recovery[mob] = nil
        end
        IKState.activeTarget = nil
    end
    EldforgeHub.resetInstaKillRecovery = resetInstaKillRecovery
    regCleanup(resetInstaKillRecovery)

    -- Early-pose cue: only after a knock has been observed and the down pose
    -- has settled. Rising/straightening can precede SE_Stun clearing (video).
    local function sampleInstaKillRise(mob, record, now, down)
        local part = getMobOwnerPart(mob)
        if not part then return false end
        local y, up = part.Position.Y, part.CFrame.UpVector.Y
        if type(y) ~= "number" or type(up) ~= "number" then return false end
        if not record.poseAt then
            record.poseAt, record.poseY, record.poseUp = now, y, up
            record.lowY, record.lowUp = y, up
            record.settledSamples, record.riseSamples = 0, 0
            return false
        end
        local dt = now - record.poseAt
        if dt < 0.01 then return false end -- callbacks within one frame are not extra samples
        local dy = y - record.poseY
        local du = up - record.poseUp
        if down and not record.recovering then
            if math.abs(dy) <= 0.04 and math.abs(du) <= 0.04 then
                record.settledSamples = record.settledSamples + 1
            end
            record.lowY = math.min(record.lowY, y)
            record.lowUp = math.min(record.lowUp, up)
        end
        local lift = y - record.lowY
        local straighten = up - record.lowUp
        local lifting = lift >= 0.12 and dy > 0.005 and dy / dt <= 18
        local straightening = straighten >= 0.20 and du > 0.01 and up >= 0.35
        if record.settledSamples >= 2 and (lifting or straightening) then
            record.riseSamples = record.riseSamples + 1
        else
            record.riseSamples = 0
        end
        record.poseAt, record.poseY, record.poseUp = now, y, up
        return record.riseSamples >= 2
    end

    local function observeInstaKillRecovery(mob, hum, record)
        local now = os.clock()
        local state = hum:GetState().Name
        local stun = tonumber(mob:GetAttribute("SE_Stun")) or 0
        local stunUntil = tonumber(mob:GetAttribute("QA_StunUntil")) or 0
        local stagger = mob:GetAttribute("Stagger")
        local staggered = mob:GetAttribute("Staggered")
        local staggerUntil = tonumber(mob:GetAttribute("StaggerUntil")) or 0
        local ragdoll = mob:GetAttribute("Ragdoll") == true
        local srvNow = Workspace:GetServerTimeNow()
        local isStaggered = stagger == true or (type(stagger) == "number" and stagger > 0)
            or staggered == true or (type(staggered) == "number" and staggered > 0)
            or staggerUntil > srvNow
        local down = ragdoll or stun > 0 or stunUntil > srvNow or isStaggered
            or state == "Ragdoll" or state == "FallingDown" or state == "Physics"
        local gettingUpEdge = record.lastState ~= nil and record.lastState ~= "GettingUp" and state == "GettingUp"
        local ragdollRelease = record.lastRagdoll == true and not ragdoll
        local newKnock = down and record.lastDown == false
        local earlyRise = false
        if record.armed and not record.waitForClear then
            earlyRise = sampleInstaKillRise(mob, record, now, down)
        end
        record.lastDown, record.lastState, record.lastRagdoll = down, state, ragdoll
        if record.recovering and newKnock then
            record.recovering, record.remaining, record.armed = false, 0, true
            record.waitForClear, record.poseAt = false, nil
        elseif record.armed and not record.waitForClear and (gettingUpEdge or ragdollRelease or earlyRise or not down) then
            local window = tonumber(S.farm.instaKillRecoveryWindow) or 0.65
            if window ~= window then window = 0.65 end
            local limit = tonumber(S.farm.instaKillMaxAttempts) or 10
            if limit ~= limit then limit = 10 end
            record.armed = false
            record.windowUntil = now + math.clamp(window, 0.1, 1.0)
            record.remaining = math.floor(math.clamp(limit, 1, 16))
            record.nextAttemptAt = now
            record.recovering = true
            record.trigger = gettingUpEdge and "GettingUp edge"
                or ragdollRelease and "Ragdoll release"
                or earlyRise and "Early pose rise (stun still active)" or "Stun release"
            IKState.lastTrigger, IKState.lastTriggerAt = record.trigger, now
            IKState.recoveryWindows = IKState.recoveryWindows + 1
        elseif down and not record.recovering and not record.waitForClear then
            if not record.armed then record.poseAt = nil end
            record.armed = true
            sampleInstaKillRise(mob, record, now, down)
        end
        if record.recovering and now > record.windowUntil then
            record.recovering, record.remaining = false, 0
            record.waitForClear = down
        end
        if record.waitForClear then
            record.armed = false
            if not down then record.waitForClear, record.poseAt = false, nil end
        end
        return record.recovering and record.remaining > 0 and now >= record.nextAttemptAt
    end

    local function killNearbyNPCs(onlyMob)
        pollInstaKillOutcomes()
        local result = { attempted = 0, written = 0, errors = 0, skippedLocalZero = 0, killCreditVerified = false }
        if not isAliveEpoch() or not S.farm.instaKill then
            result.status = "Off"
        elseif CombatState.playerGuardPaused or (CombatState.movement and CombatState.movement.blocked) then
            result.status = "Paused with farm guard"
        elseif not isLocalAlive() or not getHRP() then
            result.status = "Waiting character"
        else
            local origin = getHRP().Position
            local range = tonumber(S.farm.instaKillRange) or 150
            if range ~= range then range = 150 end
            range = math.clamp(range, 20, 500)
            local folder = Workspace:FindFirstChild("Mobs")
            local farming = S.farm.enabled or S.quests.autoStoryQuest
            local target
            if farming then target = CombatState.currentTarget else target = IKState.activeTarget end
            local hum = checkInstaKillCandidate(target, folder, origin, range)
            if hum and hum.Health <= 0 then
                warnInstaKillLocalZero(target)
                if not IKState.outcomes[target] then hum, target = nil, nil end
            end
            if not hum and not farming then
                local bestDistance = math.huge
                target = nil
                for _, mob in ipairs(folder and folder:GetChildren() or {}) do
                    local candidate, distance = checkInstaKillCandidate(mob, folder, origin, range)
                    if candidate then
                        if candidate.Health <= 0 then
                            warnInstaKillLocalZero(mob)
                        elseif distance < bestDistance then
                            target, hum, bestDistance = mob, candidate, distance
                        end
                    end
                end
            end
            if hum and target then
                -- Public/old watcher calls cannot force another target into the lease.
                if onlyMob and onlyMob ~= target then
                    result.status = "Ignored stale/non-selected target callback"
                    return result
                end
                if IKState.activeTarget ~= target then
                    for mob, old in pairs(IKState.recovery) do
                        for _, connection in ipairs(old.connections) do connection:Disconnect() end
                        IKState.recovery[mob] = nil
                    end
                    IKState.activeTarget = target
                    logInstaKill("TARGET_SELECTED", target, "One target only; recovery required")
                end
                local record = IKState.recovery[target]
                if not record or record.hum ~= hum then
                    if record then
                        for _, connection in ipairs(record.connections) do connection:Disconnect() end
                    end
                    record = { hum = hum, connections = {}, remaining = 0 }
                    IKState.recovery[target] = record
                    local function changed()
                        if isAliveEpoch() and S.farm.instaKill then killNearbyNPCs(target) end
                    end
                    table.insert(record.connections, hum.StateChanged:Connect(changed))
                    for _, attribute in ipairs({ "Ragdoll", "SE_Stun", "QA_StunUntil", "Stagger", "Staggered", "StaggerUntil" }) do
                        table.insert(record.connections, target:GetAttributeChangedSignal(attribute):Connect(changed))
                    end
                end
                local shouldWrite = observeInstaKillRecovery(target, hum, record)
                if shouldWrite and hum.Health > 0 then
                    record.remaining = record.remaining - 1
                    local interval = tonumber(S.farm.instaKillRetryInterval) or 0.06
                    if interval ~= interval then interval = 0.06 end
                    record.nextAttemptAt = os.clock() + math.clamp(interval, 0.03, 0.2)
                    -- An actual positive->zero transition only. A repeated zero is
                    -- not counted as another attempt and never restored to fake HP.
                    local previousPending = IKState.pendingHPZero[target]
                    local newOutcome = IKState.outcomes[target] == nil
                    if newOutcome then
                        IKState.outcomes[target] = { before = snapshotInstaKillRewards(), deadline = os.clock() + 2.0 }
                    end
                    IKState.pendingHPZero[target] = { hum = hum }
                    result.attempted = 1
                    local beforeHP = hum.Health
                    local ok, err = pcall(function() hum.Health = 0 end)
                    if ok then
                        result.written = 1
                        IKState.lastWriteMob, IKState.lastWriteAt = target.Name, os.clock()
                        IKState.lastWriteTrigger = record.trigger
                        logInstaKill("HP_ZERO_ATTEMPT", target, { beforeHP = beforeHP, trigger = record.trigger, state = hum:GetState().Name })
                    else
                        IKState.pendingHPZero[target] = previousPending
                        if newOutcome then IKState.outcomes[target] = nil end
                        result.errors, result.lastError = 1, tostring(err)
                        logInstaKill("WRITE_ERROR", target, result.lastError)
                    end
                elseif hum.Health <= 0 then
                    warnInstaKillLocalZero(target)
                    result.skippedLocalZero = 1
                end
                result.status = result.attempted > 0 and "HP-zero attempted; outcome unverified"
                    or hum.Health <= 0 and "Local HP 0: no duplicate write; outcome unverified"
                    or "One target: waiting knock/stun -> recovery"
            else
                IKState.activeTarget = nil
                result.status = farming and "Waiting eligible farm target"
                    or "No eligible positive-HP target (zero-HP NPCs skipped)"
            end
        end
        IKState.lastAttemptResult = result
        IKState.attempts = IKState.attempts + result.attempted
        IKState.status = result.status
        return result
    end
    EldforgeHub.killNearbyNPCs = killNearbyNPCs
    EldforgeHub.regConn(RunService.Heartbeat:Connect(function()
        if not isAliveEpoch() or not S.farm.instaKill then return end
        local mob = IKState.activeTarget
        local record = mob and IKState.recovery[mob]
        if mob and mob.Parent and record and (record.armed or record.recovering) then killNearbyNPCs(mob) end
    end))
    -- END RECOVERY-GATED HP ZERO

    local function claimSimulationRadius()
        if not (S.farm.instaKill or S.farm.instaKillVis) then return end
        local now = os.clock()
        if (now - IKState.lastSimPulseAt) < 0.10 then return end
        IKState.lastSimPulseAt = now
        if hasSetHidden then
            pcall(sethiddenproperty, LocalPlayer, "MaximumSimulationRadius", 1000)
            local maxSim = 1000
            if hasGetHidden then
                local okMax, curMax = pcall(gethiddenproperty, LocalPlayer, "MaximumSimulationRadius")
                if okMax and type(curMax) == "number" and curMax > 0 then
                    maxSim = math.min(1000, curMax)
                end
            end
            local okSim = pcall(sethiddenproperty, LocalPlayer, "SimulationRadius", 1000)
            if not okSim or maxSim < 1000 then
                pcall(sethiddenproperty, LocalPlayer, "SimulationRadius", maxSim)
            end
        end
        if hasSetSim then
            pcall(setsimulationradius, 1000, 1000)
        end
    end

    local function tryInstaKill(mob)
        if not S.farm.instaKill or not mob or not mob.Parent then return false end
        local result = killNearbyNPCs(mob)
        return result.written > 0 -- local write only, never a confirmed kill
    end

    local function syncIKHighlights(entries)
        if not S.farm.instaKillVis then
            if next(ikHighlights) ~= nil then
                clearIKHighlights()
            end
            return
        end

        table.sort(entries, function(a, b)
            if a.owned ~= b.owned then return a.owned end
            return a.dist < b.dist
        end)

        local activeSet = {}
        local limit = math.min(#entries, 24)
        for i = 1, limit do
            local e = entries[i]
            local mob = e.mob
            activeSet[mob] = true
            local hl = ikHighlights[mob]
            if not hl or not hl.Parent or hl.Adornee ~= mob then
                if hl then pcall(function() hl:Destroy() end) end
                local okNew, newHl = pcall(function()
                    local h = Instance.new("Highlight")
                    h.Name = "FluffyIKOwned"
                    h.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
                    h.OutlineTransparency = 0
                    h.Adornee = mob
                    h.Parent = mob
                    return h
                end)
                if okNew and newHl then
                    ikHighlights[mob] = newHl
                    hl = newHl
                else
                    hl = nil
                end
            end
            if hl then
                if e.owned then
                    hl.FillColor = Color3.fromRGB(0, 255, 110)
                    hl.OutlineColor = Color3.fromRGB(0, 255, 110)
                    hl.FillTransparency = 0.65
                else
                    hl.FillColor = Color3.fromRGB(255, 45, 45)
                    hl.OutlineColor = Color3.fromRGB(255, 25, 25)
                    hl.FillTransparency = 0.80
                end
                hl.Enabled = true
            end
        end

        for mob, hl in pairs(ikHighlights) do
            if not activeSet[mob] or not mob.Parent then
                pcall(function() hl:Destroy() end)
                ikHighlights[mob] = nil
            end
        end
    end

    EldforgeHub.regConn(RunService.Heartbeat:Connect(function()
        if isAliveEpoch() and (S.farm.instaKill or S.farm.instaKillVis) then
            claimSimulationRadius()
        end
    end))

    spawnLoop("InstaKill", function()
        pollInstaKillOutcomes() -- collect pending evidence even after the toggle is off
        if not S.farm.instaKill and not S.farm.instaKillVis then
            if next(ikHighlights) ~= nil then clearIKHighlights() end
            IKState.status = "Off"
            IKState.ownedNearby = 0
            IKState.totalNearby = 0
            if next(IKState.recovery) ~= nil then resetInstaKillRecovery() end
            task.wait(0.05)
            return
        end
        if S.farm.instaKill then
            IKState.autoTicks = (IKState.autoTicks or 0) + 1
            IKState.autoLastResult = killNearbyNPCs()
        end
        -- Ownership is optional visualization only; never an HP-zero prerequisite.
        if S.farm.instaKillVis and isLocalAlive() then
            local hrp = getHRP()
            local entries, ownedCount = {}, 0
            if hrp then
                for _, mob in ipairs(getAllMobs(150)) do
                    local part = getMobOwnerPart(mob)
                    if part then
                        local owned = isMobOwned(mob)
                        if owned then ownedCount = ownedCount + 1 end
                        table.insert(entries, { mob = mob, dist = (part.Position - hrp.Position).Magnitude, owned = owned })
                    end
                end
            end
            syncIKHighlights(entries)
            IKState.ownedNearby = ownedCount
            IKState.totalNearby = #entries
        elseif next(ikHighlights) ~= nil then
            clearIKHighlights()
        end
        for mob, record in pairs(IKState.recovery) do
            if not mob.Parent then
                for _, connection in ipairs(record.connections) do connection:Disconnect() end
                IKState.recovery[mob] = nil
                IKState.pendingHPZero[mob] = nil
            end
        end
        task.wait(0.05)
    end)

    local FAST_BURST_SKILL_PRIORITY = {
        rain_of_arrows = 1,
        arrow_barrage = 2,
        arrow_burst = 3,
        threefold_slash = 1,
        tornado = 2,
        crescent_wind = 3,
        fireball = 1,
        lightning_bolt = 2,
        smite = 1,
        shuriken_volley = 1,
        string_lash = 1,
        fist_flurry = 1,
        bear_trap = 90,
    }

    -- Fast-skill burst rotation for clearing small/annoying spawns (e.g., hive bees) before resuming gather
    local function burstAttackTarget(target)
        if not target or not isMobAlive(target) or not isLocalAlive() or CombatState.movement.blocked or CombatState.playerGuardPaused then
            return false
        end
        stepCombatAgainst(target)
        local Events = getEvents()
        if not Events or not Events.Combat then return true end

        local ready, uid = ensureWeaponEquipped()
        if not ready then return false end
        local aimCF = getAimCFForTarget(target, 0.5)
        CombatState.combatAimPos = aimCF.Position
        if S.farm.bowAutoAim then pushPlayerAim(aimCF.Position) end

        local skills = getEquippedClassSkillList()
        table.sort(skills, function(a, b)
            return (FAST_BURST_SKILL_PRIORITY[a] or 10) < (FAST_BURST_SKILL_PRIORITY[b] or 10)
        end)
        local now = os.clock()
        for _, skId in ipairs(skills) do
            if canAutoCastSkill(skId) and (FAST_BURST_SKILL_PRIORITY[skId] or 10) < 50 then
                local last = CombatState.lastSkillCastAt[skId] or 0
                if (now - last) >= 0.45 then
                    CombatState.lastSkillCastAt[skId] = now
                    pcall(function()
                        Events.Combat:Fire({ action = skId, content = uid, args = { mouseHit = aimCF } })
                    end)
                end
            end
        end
        return true
    end

    EldforgeHub.canAutoCastSkill = canAutoCastSkill
    EldforgeHub.fireCombatRotation = fireCombatRotation
    EldforgeHub.tryInstaKill       = tryInstaKill
    EldforgeHub.clearIKHighlights  = clearIKHighlights
    EldforgeHub.burstAttackTarget  = burstAttackTarget
    EldforgeHub.stepCombatAgainst  = stepCombatAgainst
    EldforgeHub.clearCombatHold    = clearCombatHold
    EldforgeHub.resetCombatMovement = resetCombatMovement
    EldforgeHub.computeFarmTargetCF = computeFarmTargetCF
    EldforgeHub.findManualBowAimPos = findManualBowAimPos
    EldforgeHub.pickFarmTarget     = pickFarmTarget
    EldforgeHub.ensureWeaponEquipped = ensureWeaponEquipped
    EldforgeHub.getMobZoneName     = getMobZoneName
end

-- ELDFORGE: Fourblues telemetry/queue architecture, Eldforge catalog & protocol.
-- Logging functions below are ported from fourblues/src/03_parry_anim_db.lua.
do
	local S = EldforgeHub.S
	local PE = {
		animDb = {},
		passiveIds = {},
		catalogCount = 0,
		catalogReady = false,
		learned = {},
		learnedLocked = {},
		learnedCount = 0,
		calDirty = false,
		lastCalSaveAt = 0,
		clips = {},
		loading = {},
		pending = {},
		activeAnims = setmetatable({}, { __mode = "k" }),
		nextPendingId = 0,
		nextTrackId = 0,
		logs = {},
		logSeq = 0,
		logDirty = true,
		hudDirty = true,
		records = {},
		recordSeq = 0,
		lastPingMs = 0,
		lastActionText = "Idle",
		lastHitboxInfo = "",
		lastDefendCtx = nil,
		totalBlocks = 0,
		perfectBlocks = 0,
		totalDodges = 0,
		perfectDodges = 0,
		totalMisses = 0,
		stats = {
			parry = 0,
			evade = 0,
			block = 0,
			hit = 0,
			defBlock = 0,
			defDodge = 0,
			skip = 0,
			deltaSumMs = 0,
			deltaCount = 0,
		},
	}
	EldforgeHub.PE = PE
	S._parryEngine = PE
	local MAX_LOGS = 200
	local CAL_PATH = "BeverlyHub/Eldforge/parry_cal_v2.json"
	local function shortName(model)
		if type(model) == "string" then
			return model
		end
		return model and model.Name or "Global"
	end
	local function pushLog(evType, attacker, source, info)
		if type(info) == "string" then
			info = { note = info }
		end
		if evType == "SKIP" and not S.parry.logSkips then
			return
		end
		PE.logSeq = PE.logSeq + 1
		local st = PE.stats
		if evType == "PARRY" then
			st.parry = st.parry + 1
		elseif evType == "EVADE" then
			st.evade = st.evade + 1
		elseif evType == "BLOCK" then
			st.block = st.block + 1
		elseif evType == "HIT" then
			st.hit = st.hit + 1
		elseif evType == "DEF_BLK" then
			st.defBlock = st.defBlock + 1
		elseif evType == "DEF_DDG" then
			st.defDodge = st.defDodge + 1
		elseif evType == "SKIP" then
			st.skip = st.skip + 1
		end

		local dMs = info and info.deltaMs or nil
		if type(dMs) == "number" and (evType == "PARRY" or evType == "BLOCK" or evType == "HIT") then
			st.deltaSumMs = st.deltaSumMs + dMs
			st.deltaCount = st.deltaCount + 1
		end

		local rec = {
			seq = PE.logSeq,
			ts = os.date("%H:%M:%S"),
			clk = math.floor(os.clock() * 1000) / 1000,
			ev = evType,
			att = shortName(attacker),
			src = tostring(source or "-"),
			animId = info and info.animId or "-",
			tPos = info and info.tPos or nil,
			tLen = info and info.tLen or nil,
			tSpd = info and info.tSpd or nil,
			frac = info and info.frac or nil,
			deltaMs = dMs,
			dist = info and info.dist or nil,
			fwd = info and info.fwd or nil,
			side = info and info.side or nil,
			hb = info and info.hb or "-",
			ping = PE.lastPingMs,
			mySt = info and info.mySt or "-",
			note = info and info.note or nil,
		}
		table.insert(PE.logs, rec)
		if #PE.logs > MAX_LOGS then
			table.remove(PE.logs, 1)
		end
		PE.logDirty = true
		PE.hudDirty = true
		rec.kind = evType
	end
	PE.pushLog = pushLog

	function PE.formatLogLine(rec)
		local dStr = rec.deltaMs and string.format(" d:%+dms", math.floor(rec.deltaMs + 0.5)) or ""
		local posStr = (rec.tPos and rec.tLen) and string.format(" @%.2f/%.2f", rec.tPos, rec.tLen) or ""
		local geoStr = rec.dist and string.format(" r:%.1f(f:%.1f,s:%.1f)", rec.dist, rec.fwd or 0, rec.side or 0) or ""
		local noteStr = rec.note and (" [" .. tostring(rec.note) .. "]") or ""
		return string.format(
			"[%s] %-7s | %s | %s%s%s%s | %dms%s",
			rec.ts,
			rec.ev,
			rec.att,
			rec.src,
			dStr,
			posStr,
			geoStr,
			rec.ping or 0,
			noteStr
		)
	end

	function PE.getLogSummaryText()
		local st = PE.stats
		local totalImpacts = st.parry + st.block + st.hit
		local perfRate = (totalImpacts > 0) and math.floor((st.parry / totalImpacts) * 100 + 0.5) or 0
		local avgDelta = (st.deltaCount > 0) and math.floor((st.deltaSumMs / st.deltaCount) + 0.5) or 0
		return string.format(
			"Perf:%d (%d%%) | Blk:%d | Hit:%d | Ev:%d | AvgΔ:%+dms | Logs:%d",
			st.parry,
			perfRate,
			st.block,
			st.hit,
			st.evade,
			avgDelta,
			#PE.logs
		)
	end

	function PE.getRecentLogsText(maxRows)
		local n = #PE.logs
		if n == 0 then
			return "No combat events logged yet."
		end
		local count = math.min(n, maxRows or 10)
		local lines = {}
		for i = n, n - count + 1, -1 do
			table.insert(lines, PE.formatLogLine(PE.logs[i]))
		end
		return table.concat(lines, "\n")
	end

	function PE.clearLogs()
		table.clear(PE.logs)
		PE.logSeq = 0
		PE.stats.parry = 0
		PE.stats.evade = 0
		PE.stats.block = 0
		PE.stats.hit = 0
		PE.stats.defBlock = 0
		PE.stats.defDodge = 0
		PE.stats.skip = 0
		PE.stats.deltaSumMs = 0
		PE.stats.deltaCount = 0
		PE.logDirty = true
	end

	function PE.exportLogsJSON()
		local payload = {
			game = "Eldforge",
			schema = 2,
			recorder = PE.records,
			exportedAt = os.date("%Y-%m-%d %H:%M:%S"),
			pingMs = PE.lastPingMs,
			settings = {
				leadMs = S.parry.leadMs,
				holdMs = S.parry.holdMs,
				range = S.parry.range,
				hitboxCheck = S.parry.hitboxCheck,
				predictVelocity = S.parry.predictVelocity,
				pingComp = S.parry.pingComp,
			},
			stats = PE.stats,
			learnedCount = PE.learnedCount,
			learned = PE.learned,
			logs = PE.logs,
		}
		local ok, encoded = pcall(HttpService.JSONEncode, HttpService, payload)
		return ok and encoded or "{}"
	end

	function PE.saveLogsToFile()
		if type(writefile) ~= "function" then
			return false, "writefile unavailable"
		end
		local json = PE.exportLogsJSON()
		local fname = "BeverlyHub/Eldforge/parry_log_latest.json"
		local ok, err = pcall(function()
			if type(makefolder) == "function" and type(isfolder) == "function" then
				if not isfolder("BeverlyHub") then
					makefolder("BeverlyHub")
				end
				if not isfolder("BeverlyHub/Eldforge") then
					makefolder("BeverlyHub/Eldforge")
				end
			end
			writefile(fname, json)
		end)
		return ok, ok and fname or tostring(err)
	end

	local function jsonSafe(value, seen, depth)
		local kind = typeof(value)
		if kind == "Vector3" then
			return { x = value.X, y = value.Y, z = value.Z }
		end
		if kind == "CFrame" then
			return { value:GetComponents() }
		end
		if kind == "Color3" then
			return { r = value.R, g = value.G, b = value.B }
		end
		if kind == "Instance" then
			return value:GetFullName()
		end
		if type(value) == "number" then
			return value == value and math.abs(value) < math.huge and value or tostring(value)
		end
		if type(value) == "table" then
			if seen[value] or depth > 8 then
				return "RECURSIVE_OR_DEPTH_LIMIT"
			end
			seen[value] = true
			local out = {}
			for k, v in pairs(value) do
				out[k] = jsonSafe(v, seen, depth + 1)
			end
			seen[value] = nil
			return out
		end
		if type(value) == "string" or type(value) == "boolean" or value == nil then
			return value
		end
		return tostring(value)
	end
	function PE.capture(kind, fields)
		if type(fields) == "table" and type(fields.dist) == "number" and fields.dist > (S.parry.recordRange or 100) then
			return
		end
		if not S.parry.recording then
			return
		end
		PE.recordSeq = PE.recordSeq + 1
		fields = jsonSafe(fields or {}, {}, 0)
		fields.seq, fields.kind, fields.clock = PE.recordSeq, kind, os.clock()
		fields.serverTime = Workspace:GetServerTimeNow()
		fields.placeVersion = game.PlaceVersion
		table.insert(PE.records, fields)
		if #PE.records > 1200 then
			table.remove(PE.records, 1)
		end
	end
	function PE.extractAnimDigits(raw)
		return tostring(raw or ""):match("%d+")
	end
	local function passive(name)
		name = tostring(name or ""):lower()
		for _, word in ipairs({
			"idle",
			"walk",
			"run",
			"sprint",
			"jump",
			"fall",
			"climb",
			"swim",
			"sit",
			"stance",
			"death",
			"fidget",
			"equip",
			"reload",
			"clash",
			"stagger",
			"block",
			"hitreact",
			"sleep",
			"dormant",
			"flinch",
			"rise",
		}) do
			if name:find(word, 1, true) then
				return true
			end
		end
		return false
	end
	PE.isPassiveAnimName = passive
	local function register(animation, category, owner)
		if not animation:IsA("Animation") then
			return
		end
		local id = PE.extractAnimDigits(animation.AnimationId)
		if not id or id == "0" then
			return
		end
		if passive(animation.Name) then
			PE.passiveIds[id] = true
			return
		end
		if PE.animDb[id] then
			PE.animDb[id].owners[owner] = true
			return
		end
		PE.animDb[id] = {
			id = id,
			name = animation.Name,
			owner = owner,
			owners = { [owner] = true },
			category = category,
			source = animation:GetFullName(),
			timingSource = "UNRESOLVED",
			hits = {},
			cueOnly = true,
		}
		PE.catalogCount = PE.catalogCount + 1
	end
	function PE.buildAnimCatalog()
		local assets = ReplicatedStorage:FindFirstChild("Assets")
		local animations = assets and assets:FindFirstChild("Animations")
		if animations then
			for _, category in ipairs({ "Actions", "Running", "Combat", "Dash", "CharacterAnimations" }) do
				local root = animations:FindFirstChild(category)
				if root then
					for _, animation in ipairs(root:GetDescendants()) do
						if animation:IsA("Animation") then
							local pid = PE.extractAnimDigits(animation.AnimationId)
							if pid then
								PE.passiveIds[pid] = true
							end
						end
					end
				end
			end
			for _, category in ipairs({ "Mobs", "Weapons" }) do
				local root = animations:FindFirstChild(category)
				if root then
					for _, owner in ipairs(root:GetChildren()) do
						for _, animation in ipairs(owner:GetDescendants()) do
							register(animation, category, owner.Name)
						end
					end
				end
			end
		end
		local addons = ReplicatedStorage:FindFirstChild("EldforgeAddons")
		if addons then
			for _, name in ipairs({ "SkillAnimations", "SkillAnimationsUpper" }) do
				local root = addons:FindFirstChild(name)
				if root then
					for _, a in ipairs(root:GetDescendants()) do
						register(a, "Skill", a.Parent.Name)
					end
				end
			end
		end
		PE.catalogReady = true
	end
	PE.STRIKE_MARKERS = {
		Hit = true,
		Slam = true,
		Claw = true,
		Slash = true,
		Cleave = true,
		Punch = true,
		PunchB = true,
		Impact = true,
		impact = true,
		AxeSlash = true,
		Uppercut = true,
		Sweep = true,
		Shatter = true,
		Spray = true,
		Throw = true,
		Roar = true,
		Shoot = true,
		Fire = true,
		Lunge = true,
		Bite = true,
		Stomp = true,
		Spin = true,
		Kick = true,
		Strike = true,
		Blow = true,
		Release = true,
	}
	PE.TELEGRAPH_MARKERS = { Telegraph = true }
	-- Verified hit timings & unscaled hitboxes for markerless boss animations (e.g. Stag King / Deer)
	PE.BOSS_TIMING_OVERRIDES = {
		["90210047418922"] = { -- Deer (Stag King) Stomp: HerdCall hits @1.65s, RoyalStomp @1.13s (AoE unblockable -> Dodge)
			{ at = 1.13, castKey = "RoyalStomp", marker = "RoyalStomp", actionType = "Dodge", forceDodge = true, geo = { shape = "circle", range = 17, offset = 0 } },
			{ at = 1.65, castKey = "HerdCall", marker = "HerdCall", actionType = "Dodge", forceDodge = true, geo = { shape = "circle", range = 17, offset = 0 } },
			{ at = 1.13, marker = "Stomp", actionType = "Dodge", forceDodge = true, geo = { shape = "circle", range = 17, offset = 0 } },
		},
		["105560929899188"] = { -- Deer (Stag King) Stampede / AntlerCharge (lane -> Dodge)
			{ at = 2.30, marker = "Stampede", actionType = "Dodge", forceDodge = true, geo = { shape = "lane", range = 34, width = 12, offset = 0 } },
		},
		["91319999919787"] = { -- Deer (Stag King) HeadButt (PowerClashData T=0.60s)
			{ at = 0.60, marker = "HeadButt", geo = { shape = "cone", range = 16, angle = 135, offset = 0 } },
		},
		["110477559227153"] = { -- Skeleton King Hollow Cleave (PowerClashData T=0.35s)
			{ at = 0.35, marker = "HollowCleave", geo = { shape = "cone", range = 18, angle = 150, offset = 0 } },
		},
		["100612050613050"] = { -- Golem Slam (PowerClashData T=0.91s)
			{ at = 0.91, marker = "GolemSlam", actionType = "Dodge", forceDodge = true, geo = { shape = "circle", range = 18, offset = 0 } },
		},
	}
	function PE.getBossOverrideHits(animId, actor)
		local list = PE.BOSS_TIMING_OVERRIDES[animId]
		if not list or #list == 0 then
			return nil
		end
		local ck = actor and actor:GetAttribute("MobCastKey")
		local matched = {}
		for _, h in ipairs(list) do
			if h.castKey and h.castKey == ck then
				matched[#matched + 1] = h
			end
		end
		if #matched > 0 then
			return matched
		end
		local fallback = {}
		for _, h in ipairs(list) do
			if not h.castKey then
				fallback[#fallback + 1] = h
			end
		end
		return #fallback > 0 and fallback or { list[1] }
	end
	function PE.getLearnedMedian(ownerName, castKey, animId)
		if not animId then
			return nil, 0
		end
		local k1 = tostring(ownerName or "") .. "|" .. tostring(castKey or "") .. "|" .. tostring(animId)
		local k2 = tostring(ownerName or "") .. "||" .. tostring(animId)
		local sample = PE.learned[k1] or PE.learned[k2]
		if not sample then
			local suffix = "|" .. tostring(animId)
			for k, s in pairs(PE.learned) do
				if type(k) == "string" and k:sub(-#suffix) == suffix and type(s) == "table" and s.values and #s.values > 0 then
					sample = s
					break
				end
			end
		end
		local vals = sample and sample.values
		if type(vals) ~= "table" or #vals == 0 then
			return nil, 0
		end
		local copy = {}
		for i, v in ipairs(vals) do
			if type(v) == "number" and v > 0.05 then
				copy[#copy + 1] = v
			end
		end
		if #copy == 0 then
			return nil, 0
		end
		table.sort(copy)
		local mid = math.floor((#copy + 1) / 2)
		return copy[mid], #copy
	end
	function PE.requestClip(id)
		if PE.clips[id] ~= nil or PE.loading[id] then
			return
		end
		PE.loading[id] = true
		task.spawn(function()
			local ok, result = pcall(function()
				local clip = game:GetService("AnimationClipProvider"):GetAnimationClipAsync("rbxassetid://" .. id)
				local markers = {}
				if clip:IsA("KeyframeSequence") then
					for _, key in ipairs(clip:GetKeyframes()) do
						for _, marker in ipairs(key:GetMarkers()) do
							markers[#markers + 1] = { at = key.Time, name = marker.Name, value = marker.Value }
						end
					end
				end
				table.sort(markers, function(a, b)
					return a.at < b.at
				end)
				local hits, telegraph = {}, nil
				for _, m in ipairs(markers) do
					if m.name == "Telegraph" then
						telegraph = m
					end
					if PE.STRIKE_MARKERS[m.name] then
						local previous = hits[#hits]
						if not previous or math.abs(previous.at - m.at) > 0.025 then
							hits[#hits + 1] = {
								at = m.at,
								marker = m.name,
								value = m.value,
								telegraph = telegraph and telegraph.value or nil,
							}
						end
					end
				end
				return { markers = markers, hits = hits, source = "CLIENT_CLIP_CUE_NOT_SERVER_DAMAGE" }
			end)
			PE.loading[id] = nil
			if not EldforgeHub.isAliveEpoch() then
				return
			end
			if ok then
				PE.clips[id] = result
				local entry = PE.animDb[id]
				if entry then
					entry.hits = result.hits
					entry.timingSource = result.source
				end
			else
				PE.pushLog("CLIP", "Asset", id, { note = tostring(result) })
			end
		end)
	end
	function PE.recordOutcome(id, kind)
		if kind == "BLOCK" then
			PE.totalBlocks = PE.totalBlocks + 1
		elseif kind == "DODGE" then
			PE.totalDodges = PE.totalDodges + 1
		elseif kind == "PERFECT_BLOCK" then
			PE.perfectBlocks = PE.perfectBlocks + 1
		elseif kind == "PERFECT_DODGE" then
			PE.perfectDodges = PE.perfectDodges + 1
		elseif kind == "MISS" then
			PE.totalMisses = PE.totalMisses + 1
		end
		PE.hudDirty = true
	end
	local function folder()
		if type(makefolder) == "function" and type(isfolder) == "function" then
			if not isfolder("BeverlyHub") then
				makefolder("BeverlyHub")
			end
			if not isfolder("BeverlyHub/Eldforge") then
				makefolder("BeverlyHub/Eldforge")
			end
		end
	end
	function PE.flushCalibrations(force)
		if not S.parry.persistCal or not PE.calDirty or type(writefile) ~= "function" then
			return
		end
		if not force and os.clock() - PE.lastCalSaveAt < 5 then
			return
		end
		local ok = pcall(function()
			folder()
			writefile(
				CAL_PATH,
				HttpService:JSONEncode({ schema = 2, placeVersion = game.PlaceVersion, samples = PE.learned })
			)
		end)
		if ok then
			PE.calDirty = false
			PE.lastCalSaveAt = os.clock()
		end
	end
	function PE.resetCalibrations()
		table.clear(PE.learned)
		table.clear(PE.learnedLocked)
		PE.learnedCount = 0
		PE.calDirty = true
		PE.flushCalibrations(true)
		PE.pushLog("CAL", "System", "Reset", { note = "Cleared empirical samples" })
	end
	function PE.loadCalibrations()
		if type(isfile) ~= "function" or type(readfile) ~= "function" or not isfile(CAL_PATH) then
			return
		end
		local ok, data = pcall(function()
			return HttpService:JSONDecode(readfile(CAL_PATH))
		end)
		if
			ok
			and type(data) == "table"
			and data.schema == 2
			and data.placeVersion == game.PlaceVersion
			and type(data.samples) == "table"
		then
			for key, sample in pairs(data.samples) do
				if
					type(key) == "string"
					and type(sample) == "table"
					and type(sample.values) == "table"
					and #sample.values <= 20
				then
					local valid = true
					for _, v in ipairs(sample.values) do
						if type(v) ~= "number" or v ~= v or v < 0 or v > 30 then
							valid = false
						end
					end
					if valid then
						PE.learned[key] = sample
						PE.learnedCount = PE.learnedCount + 1
					end
				end
			end
		end
	end
	PE.buildAnimCatalog()
	PE.loadCalibrations()
	PE.pushLog(
		"INIT",
		"Engine",
		"Fourblues -> Eldforge",
		{ note = tostring(PE.catalogCount) .. " animation candidates; recorder active" }
	)
	EldforgeHub.regCleanup(function()
		PE.flushCalibrations(true)
	end)
end

-- ELDFORGE: Fourblues pending-threat queue + Eldforge-specific transports/cues.
-- enqueueThreat is ported from fourblues/src/04_parry_runtime.lua.
do
	local S, PE = EldforgeHub.S, EldforgeHub.PE
	local isAliveEpoch, regConn, regCleanup, spawnLoop =
		EldforgeHub.isAliveEpoch, EldforgeHub.regConn, EldforgeHub.regCleanup, EldforgeHub.spawnLoop
	local getChar, getHRP, getHum, getModelPos =
		EldforgeHub.getChar, EldforgeHub.getHRP, EldforgeHub.getHum, EldforgeHub.getModelPos
	local getEvents, getAddonRemote = EldforgeHub.getEvents, EldforgeHub.getAddonRemote
	local notify = EldforgeHub.notify
	local tracks, models, folders = {}, {}, {}
	local lastPress, nextDefense, blockUID, blockChar = 0, 0, nil, nil
	local releaseAt, manualF = 0, UserInputService:IsKeyDown(Enum.KeyCode.F)
	local faceTarget, faceUntil, faceHum, oldAutoRotate = nil, 0, nil, nil
	local healthConn
	local function vec(v)
		return v and { x = v.X, y = v.Y, z = v.Z } or nil
	end
	local function root(model)
		return model
			and (
				model:FindFirstChild("HumanoidRootPart")
				or model:FindFirstChild("RootPart", true)
				or model.PrimaryPart
			)
	end
	local function owner(model)
		return model:GetAttribute("MobType") or model:GetAttribute("NPCType") or model.Name
	end
	local function allowed(model)
		if not model or not model.Parent or model == getChar() then
			return false
		end
		local hum = model:FindFirstChildOfClass("Humanoid")
		if hum and hum.Health <= 0 or model:GetAttribute("Died") == true then
			return false
		end
		local player = Players:GetPlayerFromCharacter(model)
		if player then
			return not S.parry.ignorePlayers
		end
		return not S.parry.ignoreMobs
			and (
				model:GetAttribute("NPC") == true
				or model.Parent == Workspace:FindFirstChild("Mobs")
				or model:GetAttribute("AddonBoss") == true
			)
	end
	local function ping()
		local ok, v = pcall(LocalPlayer.GetNetworkPing, LocalPlayer)
		local n = ok and math.clamp(v, 0, 0.3) or 0
		PE.lastPingMs = math.floor(n * 1000 + 0.5)
		return n
	end
	local function facing(model)
		local r = root(model)
		if not r then
			return nil
		end
		local v = r.CFrame.LookVector
		local custom = model:GetAttribute("MobForward")
		if typeof(custom) == "Vector3" then
			v = r.CFrame:VectorToWorldSpace(custom)
		end
		v = Vector3.new(v.X, 0, v.Z)
		return v.Magnitude > 0.001 and v.Unit or nil
	end
	local function coordinates(model)
		local a, m, f = root(model), getHRP(), facing(model)
		if not a or not m or not f then
			return nil
		end
		local d = m.Position - a.Position
		local right = Vector3.new(-f.Z, 0, f.X)
		return {
			dist = d.Magnitude,
			fwd = d:Dot(f),
			side = d:Dot(right),
			height = d.Y,
			attackerPosition = vec(a.Position),
			localPosition = vec(m.Position),
			attackerVelocity = vec(a.AssemblyLinearVelocity),
			localVelocity = vec(m.AssemblyLinearVelocity),
		}
	end
	local function context(state)
		local c = state and coordinates(state.actor) or {}
		c = c or {}
		local char = getChar()
		c.animId = state and state.id or nil
		c.actor = state and state.actor.Name or nil
		c.owner = state and owner(state.actor) or nil
		c.castKey = state and state.actor:GetAttribute("MobCastKey") or nil
		c.tPos = state and state.track.TimePosition or nil
		c.tLen = state and state.track.Length or nil
		c.tSpd = state and state.track.Speed or nil
		c.pingMs = math.floor(ping() * 1000 + 0.5)
		c.block = char and char:GetAttribute("Block") or false
		c.manualF = manualF
		c.health = getHum() and getHum().Health or nil
		return c
	end
	local function releaseFace()
		if faceHum and faceHum.Parent and oldAutoRotate ~= nil then
			faceHum.AutoRotate = oldAutoRotate
		end
		faceTarget, faceHum, oldAutoRotate = nil, nil, nil
	end
	local function fireBlock(toggle, uid)
		local events = getEvents()
		if not events or not events.Combat then
			return false
		end
		events.Combat:Fire({ action = "block", content = uid, args = { toggle = toggle } })
		return true
	end
	local function releaseBlock()
		if blockUID then
			if blockChar == getChar() and not manualF then
				pcall(fireBlock, false, blockUID)
			end
			blockUID, blockChar = nil, nil
		end
		releaseFace()
	end
	local function face(model, untilAt)
		if not S.parry.faceAttacker then
			return
		end
		local hum = getHum()
		if hum and not faceHum then
			faceHum, oldAutoRotate = hum, hum.AutoRotate
			hum.AutoRotate = false
		end
		faceTarget, faceUntil = model, untilAt
	end
	local function executeDefense(item, now)
		local char = getChar()
		local hum = getHum()
		if
			not char
			or not hum
			or hum.Health <= 0
			or char:GetAttribute("Ragdoll") == true
			or char:GetAttribute("Grab") == true
			or char:GetAttribute("PowerClash") == true
		then
			return false
		end
		if now < nextDefense or manualF then
			return false
		end
		local action = item.actionType
		if S.parry.mode == "Dodge Only" then
			action = "Dodge"
		end
		if action == "Dodge" then
			local ev = getEvents()
			if not ev or not ev.Server then
				return false
			end
			releaseBlock()
			local sent = pcall(function()
				ev.Server:Fire("CombatServer", "Dash", {})
			end)
			if not sent then
				return false
			end
			nextDefense = now + 0.38
			PE.recordOutcome(item.animId, "DODGE")
			PE.pushLog(
				"DEF_DDG",
				item.attacker,
				item.source,
				{ animId = item.animId, hb = item.geometrySource, note = "Eldforge Dash packet" }
			)
		else
			local info, uid
			local ok, tool = pcall(function()
				return require(ReplicatedStorage.Modules.Shared.Managers.ToolManager).getEquippedTool(LocalPlayer)
			end)
			if ok and type(tool) == "table" then
				info = tool
				uid = tool.uid
			end
			if not uid then
				return false
			end
			if char:GetAttribute("Block") == true and not blockUID then
				return false
			end
			if blockUID then
				-- Fresh guard covers only impacts inside this existing hold; don't spam block.
				return item.hitAt <= releaseAt
			end
			local sent, result = pcall(fireBlock, true, uid)
			if not sent or not result then
				return false
			end
			blockUID, blockChar = uid, char
			lastPress = now
			releaseAt = now + math.clamp((S.parry.holdMs or 200) / 1000, 0.06, 0.38)
			nextDefense = now + 0.16
			PE.recordOutcome(item.animId, "BLOCK")
			local c = coordinates(item.attacker) or {}
			c.animId, c.hb, c.note = item.animId, item.geometrySource, "Eldforge Events.Combat block"
			PE.pushLog("DEF_BLK", item.attacker, item.source, c)
			face(item.attacker, releaseAt)
		end
		PE.lastDefendCtx =
			{ at = now, attacker = item.attacker, animId = item.animId, source = item.source, impactAt = item.hitAt }
		S.parry.parryingUntil = releaseAt
		PE.capture("DEFENSE", {
			action = action,
			animId = item.animId,
			actor = item.attacker and item.attacker.Name,
			expectedImpact = item.hitAt,
			source = item.source,
			geometrySource = item.geometrySource,
		})
		return true
	end
	local function enqueueThreat(spec)
		if not isAliveEpoch() or not S.parry.enabled then
			return nil
		end
		local now = os.clock()
		local attacker = spec.attacker
		local prio = spec.priority or 1

		if attacker then
			for i = #PE.pending, 1, -1 do
				local ex = PE.pending[i]
				if not ex.cancelled and ex.attacker == attacker then
					if prio >= 2 and ((ex.priority or 1) <= 1 or ex.isFallback) then
						ex.cancelled = true
					else
						local dt = math.abs((ex.hitAt or now) - (spec.hitAt or now))
						if
							spec.attackId
							and ex.attackId == spec.attackId
							and (not spec.laneKey or ex.laneKey == spec.laneKey)
						then
							if prio >= (ex.priority or 1) then
								ex.hitAt = spec.hitAt
								if ex.forceDodge or spec.forceDodge then
									ex.forceDodge = true
									ex.actionType = "Dodge"
								else
									ex.actionType = spec.actionType
								end
								ex.source = spec.source
								ex.priority = prio
								ex.holdUntil = spec.holdUntil or ex.holdUntil
								if spec.gtSnapshot then
									ex.gtSnapshot = spec.gtSnapshot
								end
								if spec.hasGroundGeo then
									ex.range = spec.range or ex.range
									ex.aoe = spec.aoe == true
									ex.requireFacing = spec.requireFacing ~= false
								end
								ex.holdSec = spec.holdSec or ex.holdSec
							end
							return ex
						elseif spec.fromTelegraph and ex.isMultiFollowup and dt <= 0.35 then
							ex.hitAt = spec.hitAt
							if ex.forceDodge or spec.forceDodge then
								ex.forceDodge = true
								ex.actionType = "Dodge"
							else
								ex.actionType = spec.actionType
							end
							if spec.gtSnapshot then
								ex.gtSnapshot = spec.gtSnapshot
							end
							return ex
						elseif
							dt <= 1.25
							and not (spec.laneKey and ex.laneKey)
							and not (spec.fixedPos and ex.fixedPos)
						then
							if prio > (ex.priority or 1) then
								-- Preserve exact AnimID hitbox geometry, dash metadata & multi-hit chain when upgrading!
								if not spec.hasGroundGeo and ex.animId then
									ex.hitAt = spec.hitAt
									if ex.forceDodge or spec.forceDodge then
										ex.forceDodge = true
										ex.actionType = "Dodge"
									elseif spec.fromTelegraph then
										ex.actionType = spec.actionType
									elseif ex.actionType ~= "Dodge" then
										ex.actionType = spec.actionType
									end
									ex.source = spec.source .. "(" .. tostring(ex.animName or ex.animId) .. ")"
									ex.priority = prio
									ex.holdSec = spec.holdSec or ex.holdSec
									ex.holdUntil = spec.holdUntil or ex.holdUntil
									return ex
								end
								if ex.multiHitsLeft and ex.multiHitsLeft > 1 and not spec.multiHits then
									spec.multiHits = ex.multiHitsLeft
									spec.multiInterval = ex.multiInterval
									spec.multiIntervals = ex.multiIntervals
								end
								if ex.isDashMove and not spec.isDashMove then
									spec.isDashMove = true
								end
								if ex.forceDodge then
									spec.forceDodge = true
									spec.actionType = "Dodge"
								end
								spec.dashSpeed = spec.dashSpeed or ex.dashSpeed
								spec.dashMaxDur = spec.dashMaxDur or ex.dashMaxDur
								spec.contactRange = spec.contactRange or ex.contactRange
								spec.chargeReleaseDelay = spec.chargeReleaseDelay or ex.chargeReleaseDelay
								ex.cancelled = true
							elseif prio < (ex.priority or 1) then
								return ex
							elseif ex.animId and spec.animId and ex.animId == spec.animId and dt <= 0.22 then
								return ex
							end
						end
					end
				end
			end
		end

		PE.nextPendingId = PE.nextPendingId + 1
		local item = {
			id = PE.nextPendingId,
			attacker = attacker,
			attackId = spec.attackId,
			laneKey = spec.laneKey,
			lane = spec.lane,
			fixedPos = spec.fixedPos,
			animId = spec.animId,
			animName = spec.animName,
			track = spec.track,
			hitFrac = spec.hitFrac,
			animStartedAt = spec.animStartedAt or now,
			fallbackSec = spec.fallbackSec or 0.35,
			hitAt = spec.hitAt or (now + (spec.fallbackSec or 0.35)),
			createdAt = now,
			actionType = spec.actionType or "Block",
			forceDodge = spec.forceDodge == true,
			source = spec.source or "Unknown",
			priority = prio,
			isFallback = spec.isFallback == true,
			fromTelegraph = spec.fromTelegraph == true,
			gtSnapshot = spec.gtSnapshot,
			holdUntil = spec.holdUntil,
			range = spec.range,
			width = spec.width,
			lunge = spec.lunge or 1.6,
			isDashMove = spec.isDashMove == true,
			dashSpeed = spec.dashSpeed,
			dashMaxDur = spec.dashMaxDur,
			contactRange = spec.contactRange,
			dashTracking = false,
			dashStartAt = nil,
			dashExpireAt = nil,
			isChargeSkill = spec.isChargeSkill == true,
			chargeReleaseDelay = spec.chargeReleaseDelay,
			isProjCast = spec.isProjCast == true,
			deferToProjWhenCharged = spec.deferToProjWhenCharged == true,
			projVel = spec.projVel,
			wasCharging = false,
			wasCritCharging = false,
			aoe = spec.aoe == true,
			requireFacing = spec.requireFacing ~= false,
			holdSec = spec.holdSec,
			multiHitsLeft = math.max(1, spec.multiHits or 1),
			multiInterval = spec.multiInterval or 0,
			multiIntervals = spec.multiIntervals,
			multiHitStep = 1,
			isMultiFollowup = spec.isMultiFollowup == true,
			cancelled = false,
		}
		table.insert(PE.pending, item)
		return item
	end
	PE.enqueueThreat = enqueueThreat

	-- Eldforge cue grammar, mirrored from MobFx.Handlers.Telegraph.
	-- These dimensions are labeled VFX/telegraph evidence, never server-hitbox proof.
	local function parseCue(raw, scale)
		if type(raw) ~= "string" then
			return nil
		end
		local p = string.split(raw, "|")
		local shape = p[1]
		if shape ~= "circle" and shape ~= "lane" and shape ~= "cone" then
			return nil
		end
		local range = tonumber(p[2])
		local duration = tonumber(shape == "circle" and p[3] or p[4])
		if not range or range <= 0 or not duration or duration <= 0 then
			return nil
		end
		local g = { shape = shape, range = range * scale, offset = 0, duration = duration }
		if shape == "lane" then
			g.width = tonumber(p[3])
			if not g.width or g.width <= 0 then
				return nil
			end
			g.width = g.width * scale
		elseif shape == "cone" then
			g.angle = tonumber(p[3])
			if not g.angle or g.angle <= 0 or g.angle > 360 then
				return nil
			end
		else
			g.offset = (tonumber(p[4]) or 0) * scale
		end
		return g
	end
	PE.parseCue = parseCue
	local function inside(g, fwd, side, height, padding)
		if not g or math.abs(height) > (S.parry.verticalTolerance or 8) then
			return false
		end
		fwd = fwd - (g.offset or 0)
		local d = math.sqrt(fwd * fwd + side * side)
		if g.shape == "circle" then
			return d <= g.range + padding
		end
		if g.shape == "lane" then
			return fwd >= -padding and fwd <= g.range + padding and math.abs(side) <= g.width / 2 + padding
		end
		if g.shape == "cone" then
			return d <= g.range + padding
				and (d <= padding or fwd / math.max(d, 0.001) >= math.cos(math.rad(g.angle / 2)))
		end
		return false
	end
	PE.insideCue = inside
	local function parseStrikeValue(hit, scale)
		local raw = type(hit and hit.value) == "string" and hit.value or ""
		local marker = tostring(hit and hit.marker or "")
		local p = string.split(raw, "|")
		local n2 = tonumber(p[2])
		local n3 = tonumber(p[3])
		local s = scale or 1

		if n2 and n2 > 0 then
			if n3 and n3 > 0 and n3 <= 360 then
				return { shape = "cone", range = n2 * s + 1.5, angle = n3, offset = 0 }
			end
			if p[3] == "arrow" or marker == "Throw" or marker == "Shoot" or marker == "Fire" then
				return { shape = "lane", range = n2 * s, width = 4.5 * s, offset = 0 }
			end
			if marker == "Slam" or marker == "Roar" or marker == "Stomp" or marker == "Shatter" or marker == "Spin" then
				return { shape = "circle", range = math.max(n2 * s, 5.5), offset = 0 }
			end
			return { shape = "cone", range = math.max(n2 * s + 3.0, 8.5), angle = 145, offset = 0 }
		end
		return { shape = "cone", range = 9.0 * s, angle = 140, offset = 0 }
	end

	local function threatInside(item, eta)
		if not allowed(item.attacker) then
			return false
		end
		local a, m, f = root(item.attacker), getHRP(), facing(item.attacker)
		if not a or not m or not f then
			return false
		end
		local horizon = S.parry.predictVel and math.clamp(eta, 0, 0.16) or 0
		local origin = item.origin or a.Position
		local forward = item.direction or f
		local right = Vector3.new(-forward.Z, 0, forward.X)
		local delta = m.Position + m.AssemblyLinearVelocity * horizon - origin
		if not item.origin then
			delta = delta - a.AssemblyLinearVelocity * horizon
		end
		if delta.Magnitude > (S.parry.range or 26) + ((item.geometry and item.geometry.range) or 0) then
			return false
		end
		if S.parry.hitboxCheck == false then
			return math.abs(delta.Y) <= (S.parry.verticalTolerance or 8)
		end
		return inside(item.geometry, delta:Dot(forward), delta:Dot(right), delta.Y, S.parry.hitboxPadding or 1)
	end
	local function enqueue(state, hit, index)
		if not S.parry.enabled or state.done[index] then
			return
		end
		local scale = tonumber(state.actor:GetAttribute("SizeScale")) or 1
		local g = hit.geo
		local geoSrc = "BOSS_TIMING_TABLE"
		if not g then
			g = parseCue(hit.telegraph, scale)
			geoSrc = "CLIENT_TELEGRAPH_CUE"
		end
		if not g then
			g = parseStrikeValue(hit, scale)
			geoSrc = "MARKER_VALUE_GEO"
		end
		local speed = state.track.Speed
		if speed <= 0 then
			return
		end
		local eta = (hit.at - state.track.TimePosition) / speed
		if eta < -0.025 then
			return
		end
		local key = tostring(state.serial) .. "|" .. index
		local item = enqueueThreat({
			attacker = state.actor,
			track = state.track,
			animId = state.id,
			animName = state.name,
			attackId = key,
			laneKey = key,
			hitAt = os.clock() + eta,
			priority = (geoSrc == "CLIENT_TELEGRAPH_CUE" or geoSrc == "BOSS_TIMING_TABLE") and 3 or 2,
			hasGroundGeo = true,
			range = g.range,
			source = state.name .. ":" .. hit.marker,
			actionType = hit.actionType or "Block",
			forceDodge = hit.forceDodge == true,
		})
		if item then
			item.state, item.strike, item.markerAt = state, index, hit.at
			item.geometry, item.geometrySource = g, geoSrc
		end
	end
	local function enqueueFallback(state)
		if not S.parry.enabled or state.done["fb"] then
			return
		end
		local speed = state.track.Speed
		if speed <= 0 then
			return
		end
		local scale = tonumber(state.actor:GetAttribute("SizeScale")) or 1
		local ownerName = owner(state.actor)
		local castKey = state.actor:GetAttribute("MobCastKey")
		local learnedAt = PE.getLearnedMedian(ownerName, castKey, state.id)
		local targetAt, prio, geoSrc, isFb
		if learnedAt then
			targetAt = learnedAt
			prio = 2
			geoSrc = "EMPIRICAL_LEARNED"
			isFb = false
		else
			local isPlr = Players:GetPlayerFromCharacter(state.actor) ~= nil
			local entry = PE.animDb[state.id]
			if not isPlr and (not entry or (entry.category ~= "Weapons" and entry.category ~= "Skill")) then
				return
			end
			local len = state.track.Length
			if not len or len <= 0.1 then
				len = 0.55
			end
			targetAt = math.clamp(len * 0.42, 0.18, 0.55)
			prio = 1
			geoSrc = "PLAYER_FALLBACK"
			isFb = true
		end
		local eta = (targetAt - state.track.TimePosition) / speed
		if eta < -0.025 then
			return
		end
		local key = tostring(state.serial) .. "|fb"
		local g = { shape = "cone", range = 10.0 * scale, angle = 140, offset = 0 }
		local item = enqueueThreat({
			attacker = state.actor,
			track = state.track,
			animId = state.id,
			animName = state.name,
			attackId = key,
			laneKey = key,
			hitAt = os.clock() + eta,
			priority = prio,
			isFallback = isFb,
			hasGroundGeo = true,
			range = g.range,
			source = state.name .. ":" .. (isFb and "fb" or "cal"),
			actionType = "Block",
		})
		if item then
			item.state, item.strike, item.markerAt = state, "fb", targetAt
			item.geometry, item.geometrySource = g, geoSrc
		end
	end
	local function hookTrack(model, track)
		if tracks[track] or not track.Animation then
			return
		end
		local prio = track.Priority
		if prio == Enum.AnimationPriority.Core or prio == Enum.AnimationPriority.Idle or prio == Enum.AnimationPriority.Movement then
			return
		end
		local id = PE.extractAnimDigits(track.Animation.AnimationId)
		if not id or id == "0" or (PE.passiveIds and PE.passiveIds[id]) then
			return
		end
		local entry = PE.animDb[id]
		if not entry then
			local trackName = tostring(track.Name or "")
			local animName = tostring(track.Animation.Name or "")
			if PE.isPassiveAnimName and (PE.isPassiveAnimName(trackName) or PE.isPassiveAnimName(animName)) then
				PE.passiveIds[id] = true
				return
			end
			local resolvedName = (trackName ~= "" and trackName ~= "Animation") and trackName or (animName ~= "" and animName or "Attack")
			local isPlr = Players:GetPlayerFromCharacter(model) ~= nil
			if not isPlr and model.Parent ~= Workspace:FindFirstChild("Mobs") and model:GetAttribute("NPC") ~= true then
				return
			end
			entry = { name = resolvedName, owner = owner(model), category = isPlr and "Weapons" or "Mobs" }
		end
		PE.nextTrackId = PE.nextTrackId + 1
		local state = {
			serial = PE.nextTrackId,
			actor = model,
			track = track,
			id = id,
			name = entry.name,
			startedAt = os.clock(),
			done = {},
			conns = {},
			lastPos = track.TimePosition,
		}
		tracks[track] = state
		PE.activeAnims[model] = state
		PE.requestClip(id)
		PE.capture("ANIM_START", context(state))
		local markerNames = { Telegraph = true, ChargeStart = true, ChargeEnd = true }
		for marker in pairs(PE.STRIKE_MARKERS) do
			markerNames[marker] = true
		end
		for marker in pairs(markerNames) do
			local markerName = marker
			state.conns[#state.conns + 1] = track:GetMarkerReachedSignal(markerName):Connect(function(value)
				local c = context(state)
				c.marker, c.value = markerName, value
				PE.capture("MARKER", c)
			end)
		end
		state.conns[#state.conns + 1] = track.Stopped:Connect(function()
			PE.capture("ANIM_STOP", context(state))
			for _, c in ipairs(state.conns) do
				c:Disconnect()
			end
			tracks[track] = nil
			if PE.activeAnims[model] == state then
				PE.activeAnims[model] = nil
			end
		end)
	end
	local function unhookModel(model)
		local bucket = models[model]
		if bucket then
			for _, c in ipairs(bucket.conns) do
				c:Disconnect()
			end
			models[model] = nil
		end
		for track, state in pairs(tracks) do
			if state.actor == model then
				for _, c in ipairs(state.conns) do
					c:Disconnect()
				end
				tracks[track] = nil
			end
		end
		PE.activeAnims[model] = nil
	end
	local function hookModel(model)
		if not model:IsA("Model") or model == getChar() or models[model] then
			return
		end
		local bucket = { conns = {}, animators = {} }
		models[model] = bucket
		local function bind(a)
			if not a:IsA("Animator") or bucket.animators[a] then
				return
			end
			bucket.animators[a] = true
			bucket.conns[#bucket.conns + 1] = a.AnimationPlayed:Connect(function(t)
				hookTrack(model, t)
			end)
			for _, t in ipairs(a:GetPlayingAnimationTracks()) do
				hookTrack(model, t)
			end
		end
		for _, a in ipairs(model:GetDescendants()) do
			bind(a)
		end
		bucket.conns[#bucket.conns + 1] = model.DescendantAdded:Connect(bind)
		for _, attribute in ipairs({ "MobCastAt", "MobTeleFol", "MobTeleOv", "MobTeleAt" }) do
			local key = attribute
			bucket.conns[#bucket.conns + 1] = model:GetAttributeChangedSignal(key):Connect(function()
				PE.capture("CAST_OR_TELEGRAPH", {
					actor = model.Name,
					owner = owner(model),
					castKey = model:GetAttribute("MobCastKey"),
					field = key,
					value = model:GetAttribute(key),
					position = vec(getModelPos(model)),
				})
			end)
		end
	end
	local function hookFolder(folder)
		if folders[folder] then
			return
		end
		folders[folder] = true
		for _, m in ipairs(folder:GetChildren()) do
			hookModel(m)
		end
		regConn(folder.ChildAdded:Connect(hookModel))
		regConn(folder.ChildRemoved:Connect(unhookModel))
	end
	for _, name in ipairs({ "Mobs", "Characters", "EldforgeAddonsTrials" }) do
		local f = Workspace:FindFirstChild(name)
		if f then
			hookFolder(f)
		end
	end
	regConn(Workspace.ChildAdded:Connect(function(f)
		if f.Name == "Mobs" or f.Name == "Characters" or f.Name == "EldforgeAddonsTrials" then
			hookFolder(f)
		end
	end))
	local function recordImpact(kind, amount)
		local candidates = {}
		for _, state in pairs(tracks) do
			if state.track.IsPlaying and allowed(state.actor) then
				local c = context(state)
				if c.dist and c.dist <= (S.parry.range or 26) then
					candidates[#candidates + 1] = c
				end
			end
		end
		PE.capture(kind, {
			amount = amount,
			candidates = candidates,
			ambiguous = #candidates ~= 1,
			health = getHum() and getHum().Health,
			localPosition = vec(getHRP() and getHRP().Position),
			pingMs = PE.lastPingMs,
		})
		-- Data remain empirical, never treated as exact server hitbox boundaries.
		if #candidates == 1 and (kind == "PERFECT_BLOCK" or S.parry.learnFromHits and kind == "DAMAGE") then
			local c = candidates[1]
			if c.tPos and c.tPos > 0.05 then
				local key = c.owner .. "|" .. tostring(c.castKey or "") .. "|" .. c.animId
				local sample = PE.learned[key]
				if not sample then
					sample = { values = {}, source = "EMPIRICAL_OBSERVATION", serverVerified = false }
					PE.learned[key] = sample
					PE.learnedCount = PE.learnedCount + 1
				end
				if #sample.values < 20 then
					table.insert(sample.values, c.tPos)
					PE.calDirty = true
				end
			end
		end
		local cand = candidates[1]
		local dMs = nil
		if PE.lastDefendCtx and (os.clock() - PE.lastDefendCtx.at) < 1.2 and type(PE.lastDefendCtx.impactAt) == "number" then
			dMs = (os.clock() - PE.lastDefendCtx.impactAt) * 1000
		end
		PE.pushLog(
			kind == "DAMAGE" and "HIT" or kind,
			cand and cand.owner or "LocalPlayer",
			cand and cand.castKey or kind,
			{
				animId = cand and cand.animId or "-",
				tPos = cand and cand.tPos or nil,
				tLen = cand and cand.tLen or nil,
				dist = cand and cand.dist or nil,
				deltaMs = dMs,
				note = tostring(amount or "") .. " cand=" .. #candidates,
			}
		)
	end
	local function watchHealth(char)
		releaseBlock()
		table.clear(PE.pending)
		if healthConn then
			healthConn:Disconnect()
			healthConn = nil
		end
		task.spawn(function()
			local h = char:WaitForChild("Humanoid", 5)
			if not h or not isAliveEpoch() or getChar() ~= char then
				return
			end
			local previous = h.Health
			healthConn = h.HealthChanged:Connect(function(hp)
				if hp < previous then
					recordImpact("DAMAGE", previous - hp)
				end
				previous = hp
			end)
		end)
	end
	if getChar() then
		watchHealth(getChar())
	end
	regConn(LocalPlayer.CharacterAdded:Connect(watchHealth))
	local events = getEvents()
	if events and events.Client then
		regConn(events.Client:Connect(function(kind, path, target)
			if kind ~= "Effects" or type(path) ~= "string" or target ~= getChar() then
				return
			end
			if path:find("PerfectBlock", 1, true) then
				PE.recordOutcome(nil, "PERFECT_BLOCK")
				recordImpact("PERFECT_BLOCK")
			elseif path:find("PerfectDodge", 1, true) then
				PE.recordOutcome(nil, "PERFECT_DODGE")
				recordImpact("PERFECT_DODGE")
			elseif path:find("BreakBlock", 1, true) then
				PE.recordOutcome(nil, "MISS")
				recordImpact("GUARD_BREAK")
			end
		end))
	end
	local addon = getAddonRemote("AddonFx")
	if addon then
		regConn(addon.OnClientEvent:Connect(function(kind, actor, sub, data)
			if kind ~= "Skill" or actor ~= "Boss" or type(data) ~= "table" then
				return
			end
			local fields = {
				sub = sub,
				castId = data.castId,
				position = vec(data.position or data.from),
				duration = data.duration,
				radius = data.radius,
				length = data.length or data.len,
				width = data.width,
			}
			PE.capture("ADDON_BOSS_CUE", fields)
			-- No caster inference, default radii, warning fraction or fabricated projectile ETA.
		end))
	end
	regConn(UserInputService.InputBegan:Connect(function(input, processed)
		if input.KeyCode == Enum.KeyCode.F then
			manualF = true
			releaseFace()
			PE.capture("MANUAL_GUARD", { pressed = true })
		end
		if input.KeyCode == Enum.KeyCode.F6 and not processed and not UserInputService:GetFocusedTextBox() then
			S.parry.enabled = not S.parry.enabled
			local toggle = EldforgeHub.Library.Toggles and EldforgeHub.Library.Toggles.ParryEnabled
			if toggle and type(toggle.SetValue) == "function" then
				toggle:SetValue(S.parry.enabled)
			end
		end
	end))
	regConn(UserInputService.InputEnded:Connect(function(input)
		if input.KeyCode == Enum.KeyCode.F then
			manualF = false
			PE.capture("MANUAL_GUARD", { pressed = false })
		end
	end))
	-- 3D LIVE PARRY HITBOX VISUALIZER (View Hitbox)
	local vizFolder, vizParts, vizLabels = nil, {}, {}
	local function clearHitboxViz()
		PE.vizCount = 0
		if vizFolder then
			pcall(function() vizFolder:Destroy() end)
			vizFolder = nil
		end
		table.clear(vizParts)
		table.clear(vizLabels)
	end
	PE.clearHitboxViz = clearHitboxViz

	local function ensureVizFolder()
		local cam = Workspace.CurrentCamera
		if not cam then return nil end
		if vizFolder and vizFolder.Parent == cam then return vizFolder end
		local ex = cam:FindFirstChild("FluffyHitboxViz")
		if ex then pcall(function() ex:Destroy() end) end
		vizFolder = Instance.new("Folder")
		vizFolder.Name = "FluffyHitboxViz"
		vizFolder.Parent = cam
		table.clear(vizParts)
		table.clear(vizLabels)
		return vizFolder
	end

	local function acquireVizPart(idx, shapeEnum, cf, size, color, trans)
		local folder = ensureVizFolder()
		if not folder then return nil end
		local p = vizParts[idx]
		if not p or not p.Parent then
			p = Instance.new("Part")
			p.Name = "HB_" .. tostring(idx)
			p.Anchored = true
			p.CanCollide = false
			p.CanTouch = false
			p.CanQuery = false
			p.CastShadow = false
			p.Material = Enum.Material.ForceField
			p.TopSurface = Enum.SurfaceType.Smooth
			p.BottomSurface = Enum.SurfaceType.Smooth
			local sb = Instance.new("SelectionBox")
			sb.Name = "Outline"
			sb.LineThickness = 0.04
			sb.SurfaceTransparency = 1
			sb.Adornee = p
			sb.Parent = p
			p.Parent = folder
			vizParts[idx] = p
		end
		if p.Shape ~= shapeEnum then p.Shape = shapeEnum end
		p.Size = size
		p.CFrame = cf
		p.Color = color
		p.Transparency = trans
		local sb = p:FindFirstChild("Outline")
		if sb then
			sb.Color3 = color
			sb.Transparency = 0.15
		end
		return p
	end

	local function acquireVizLabel(idx, worldPos, text, color)
		local folder = ensureVizFolder()
		if not folder then return nil end
		local h = vizLabels[idx]
		if not h or not h.Parent then
			h = Instance.new("Part")
			h.Name = "HBL_" .. tostring(idx)
			h.Anchored = true
			h.CanCollide = false
			h.CanTouch = false
			h.CanQuery = false
			h.CastShadow = false
			h.Transparency = 1
			h.Size = Vector3.new(0.2, 0.2, 0.2)
			local bb = Instance.new("BillboardGui")
			bb.Name = "Tag"
			bb.Size = UDim2.fromOffset(240, 24)
			bb.StudsOffset = Vector3.new(0, 2.4, 0)
			bb.AlwaysOnTop = true
			bb.MaxDistance = 140
			local lbl = Instance.new("TextLabel")
			lbl.Name = "Txt"
			lbl.BackgroundColor3 = Color3.fromRGB(12, 14, 20)
			lbl.BackgroundTransparency = 0.35
			lbl.Size = UDim2.fromScale(1, 1)
			lbl.Font = Enum.Font.GothamBold
			lbl.TextSize = 11
			lbl.TextStrokeTransparency = 0.4
			lbl.Parent = bb
			local cor = Instance.new("UICorner")
			cor.CornerRadius = UDim.new(0, 4)
			cor.Parent = lbl
			bb.Parent = h
			h.Parent = folder
			vizLabels[idx] = h
		end
		h.Position = worldPos
		local bb = h:FindFirstChild("Tag")
		local lbl = bb and bb:FindFirstChild("Txt")
		if bb and lbl then
			bb.Enabled = true
			lbl.Text = text
			lbl.TextColor3 = color
		end
		return h
	end

	local function renderHitboxVisualizer(now)
		if not S.parry.visualizer then
			if vizFolder then clearHitboxViz() end
			return
		end
		local myHrp = getHRP()
		if not myHrp then
			if vizFolder then clearHitboxViz() end
			return
		end
		local entries = {}
		local seenTracks = {}
		for _, item in ipairs(PE.pending) do
			if not item.cancelled and item.geometry and allowed(item.attacker) then
				if item.track then seenTracks[item.track] = true end
				table.insert(entries, {
					attacker = item.attacker,
					origin = item.origin,
					direction = item.direction,
					geometry = item.geometry,
					eta = item.hitAt - now,
					label = tostring(item.source or item.animName or "Attack"),
				})
			end
		end
		for track, state in pairs(tracks) do
			if not seenTracks[track] and track.IsPlaying and track.Speed > 0 and allowed(state.actor) then
				local overrideHits = PE.getBossOverrideHits and PE.getBossOverrideHits(state.id, state.actor)
				local clip = PE.clips[state.id]
				local hit = (overrideHits and overrideHits[1]) or (clip and clip.hits and clip.hits[1])
				local scale = tonumber(state.actor:GetAttribute("SizeScale")) or 1
				local g, eta, lbl
				if hit then
					g = hit.geo or parseCue(hit.telegraph, scale) or parseStrikeValue(hit, scale)
					eta = (hit.at - track.TimePosition) / track.Speed
					lbl = state.name .. ":" .. hit.marker
				else
					local med = PE.getLearnedMedian(owner(state.actor), state.actor:GetAttribute("MobCastKey"), state.id)
					if med then
						g = { shape = "cone", range = 10 * scale, angle = 140, offset = 0 }
						eta = (med - track.TimePosition) / track.Speed
						lbl = state.name .. ":cal"
					end
				end
				if g and eta and eta >= -0.1 and eta <= 3.0 then
					table.insert(entries, {
						attacker = state.actor,
						geometry = g,
						eta = eta,
						label = lbl,
					})
				end
			end
		end

		local pIdx, lIdx = 0, 0
		local pad = tonumber(S.parry.hitboxPadding) or 1
		local maxVisRange = (S.parry.range or 26) + 25
		local drawCap = math.min(#entries, 12)
		for i = 1, drawCap do
			local e = entries[i]
			local a, f = root(e.attacker), facing(e.attacker)
			if a and f then
				local origin = e.origin or a.Position
				local forward = e.direction or f
				local dist = (myHrp.Position - origin).Magnitude
				local g = e.geometry
				if dist <= maxVisRange + g.range then
					local right = Vector3.new(-forward.Z, 0, forward.X)
					local delta = myHrp.Position - origin
					local inHitbox = S.parry.hitboxCheck == false and (math.abs(delta.Y) <= (S.parry.verticalTolerance or 8) and dist <= g.range + pad)
						or inside(g, delta:Dot(forward), delta:Dot(right), delta.Y, pad)
					local color = inHitbox and Color3.fromRGB(255, 65, 65)
						or (e.eta <= 0.55 and Color3.fromRGB(255, 175, 45) or Color3.fromRGB(60, 235, 130))
					local r = math.max(1, g.range + pad)
					if g.shape == "circle" then
						local center = origin + forward * (g.offset or 0) - Vector3.new(0, 1.8, 0)
						pIdx = pIdx + 1
						acquireVizPart(pIdx, Enum.PartType.Cylinder, CFrame.new(center) * CFrame.Angles(0, 0, math.rad(90)), Vector3.new(0.45, r * 2, r * 2), color, 0.72)
					elseif g.shape == "lane" then
						local w = (g.width or 6) + pad * 2
						local center = origin + forward * (r * 0.5) - Vector3.new(0, 1.4, 0)
						pIdx = pIdx + 1
						acquireVizPart(pIdx, Enum.PartType.Block, CFrame.lookAt(center, center + forward), Vector3.new(w, 1.0, r), color, 0.72)
					else
						local halfAng = math.rad(math.clamp(g.angle or 135, 25, 300) * 0.5)
						local stepAng = halfAng * 0.62
						local stripW = math.max(1.8, r * 0.36)
						for _, ang in ipairs({ -stepAng, 0, stepAng }) do
							local dir = (CFrame.Angles(0, ang, 0) * forward)
							local center = origin + dir * (r * 0.5) - Vector3.new(0, 1.6, 0)
							pIdx = pIdx + 1
							acquireVizPart(pIdx, Enum.PartType.Block, CFrame.lookAt(center, center + dir), Vector3.new(stripW, 0.45, r), color, 0.75)
						end
					end
					lIdx = lIdx + 1
					local msLeft = math.max(0, math.floor((e.eta or 0) * 1000))
					local tag = ("%s | %s r%.0f | %dms | %s"):format(e.label, g.shape, r, msLeft, inHitbox and "IN" or "OUT")
					acquireVizLabel(lIdx, origin + Vector3.new(0, 3.5, 0), tag, color)
				end
			end
		end
		PE.vizCount = lIdx
		for k = pIdx + 1, #vizParts do
			local p = vizParts[k]
			if p and p.Parent then
				p.Transparency = 1
				local sb = p:FindFirstChild("Outline")
				if sb then sb.Transparency = 1 end
			end
		end
		for k = lIdx + 1, #vizLabels do
			local h = vizLabels[k]
			local bb = h and h:FindFirstChild("Tag")
			if bb then bb.Enabled = false end
		end
	end

	regConn(RunService.RenderStepped:Connect(function()
		local now = os.clock()
		renderHitboxVisualizer(now)
		if not faceTarget then
			return
		end
		if manualF or not S.parry.enabled or now >= faceUntil then
			releaseFace()
			return
		end
		local r, a = getHRP(), root(faceTarget)
		if not r or not a then
			releaseFace()
			return
		end
		local look = Vector3.new(a.Position.X, r.Position.Y, a.Position.Z)
		if (look - r.Position).Magnitude > 0.1 then
			r.CFrame = CFrame.lookAt(r.Position, look)
		end
	end))
	local nextSample = 0
	regConn(RunService.Heartbeat:Connect(function()
		if not isAliveEpoch() then
			return
		end
		local now = os.clock()
		if blockUID and (not S.parry.enabled or now >= releaseAt or blockChar ~= getChar()) then
			releaseBlock()
		end
		local observedPing = ping()
		local net = S.parry.pingComp and observedPing or 0
		for track, state in pairs(tracks) do
			if track.IsPlaying and allowed(state.actor) then
				if track.TimePosition + 0.05 < state.lastPos then
					table.clear(state.done)
				end
				state.lastPos = track.TimePosition
				local overrideHits = PE.getBossOverrideHits and PE.getBossOverrideHits(state.id, state.actor)
				local clip = PE.clips[state.id]
				if overrideHits and #overrideHits > 0 then
					for i, hit in ipairs(overrideHits) do
						enqueue(state, hit, i)
					end
				elseif clip and clip.hits and #clip.hits > 0 then
					for i, hit in ipairs(clip.hits) do
						enqueue(state, hit, i)
					end
				else
					enqueueFallback(state)
				end
				if S.parry.recording and now >= nextSample then
					local c = context(state)
					if c.dist and c.dist <= S.parry.range then
						PE.capture("TRACK_SAMPLE", c)
					end
				end
			end
		end
		if now >= nextSample then
			nextSample = now + 0.05
		end
		local chosen
		for i = #PE.pending, 1, -1 do
			local item = PE.pending[i]
			if item.track and item.markerAt and item.track.Speed > 0 then
				item.hitAt = now + (item.markerAt - item.track.TimePosition) / item.track.Speed
			end
			if
				not S.parry.enabled
				or item.cancelled
				or not item.attacker
				or not allowed(item.attacker)
				or not item.track
				or not item.track.IsPlaying
				or item.track.Speed <= 0
				or now > item.hitAt + 0.025
			then
				if item.state then
					item.state.done[item.strike] = true
				end
				table.remove(PE.pending, i)
			else
				local eta = item.hitAt - now
				local lead = (S.parry.leadMs or 55) / 1000
					+ net
					- (S.parry.timingOffset or 0)
					- (S.parry.reactionDelay or 0)
				if
					eta <= lead
					and threatInside(item, math.max(eta, 0))
					and (not chosen or item.hitAt < chosen.hitAt)
				then
					chosen = item
				end
			end
		end
		if chosen and executeDefense(chosen, now) then
			chosen.cancelled = true
			chosen.state.done[chosen.strike] = true
		end
	end))
	function PE.status()
		local count, active = 0, 0
		for _ in pairs(models) do
			count = count + 1
		end
		for _ in pairs(tracks) do
			active = active + 1
		end
		return {
			version = S.version,
			enabled = S.parry.enabled,
			recording = S.parry.recording,
			catalog = PE.catalogCount,
			watched = count,
			activeTracks = active,
			pending = #PE.pending,
			recorderEvents = #PE.records,
			blocking = blockUID ~= nil,
			attempts = PE.totalBlocks,
			perfect = PE.perfectBlocks,
		}
	end
	function PE.selfTest()
		local cases = {}
		local function check(name, pass)
			cases[#cases + 1] = { name = name, passed = pass == true }
		end
		local lane = parseCue("lane|20|6|0.8", 1)
		check("per-cue dimensions", lane and lane.range == 20 and lane.width == 6)
		check("invalid cue rejected", parseCue("lane|x|6|0.8", 1) == nil)
		check("missing width rejected", parseCue("lane|20|x|0.8", 1) == nil)
		check("unknown geometry rejected", parseCue("unknown|20|6|0.8", 1) == nil)
		check("lane inside", inside(lane, 10, 2, 0, 0))
		check("lane outside", not inside(lane, 10, 8, 0, 0))
		check("lane behind", not inside(lane, -3, 0, 0, 0))
		local circle = parseCue("circle|7|0.8|3", 1)
		check("circle offset", inside(circle, 9, 0, 0, 0) and not inside(circle, -9, 0, 0, 0))
		local q, enabled = PE.pending, S.parry.enabled
		PE.pending = {}
		S.parry.enabled = true
		local actor = {}
		enqueueThreat({ attacker = actor, attackId = "a", laneKey = "a", priority = 2, hitAt = 10, source = "A" })
		enqueueThreat({ attacker = actor, attackId = "a", laneKey = "a", priority = 3, hitAt = 11, source = "B" })
		check("Fourblues priority upgrade", #PE.pending == 1 and PE.pending[1].hitAt == 11)
		enqueueThreat({
			attacker = actor,
			attackId = "b",
			laneKey = "b",
			priority = 2,
			hitAt = 11.1,
			source = "Second strike",
		})
		check("multi-hit lane preserved", #PE.pending == 2)
		PE.pending = q
		S.parry.enabled = enabled
		local passed = 0
		for _, c in ipairs(cases) do
			if c.passed then
				passed = passed + 1
			end
		end
		return { passed = passed, total = #cases, cases = cases }
	end
	regCleanup(function()
		releaseBlock()
		clearHitboxViz()
		if healthConn then
			healthConn:Disconnect()
		end
		for model in pairs(models) do
			unhookModel(model)
		end
		table.clear(PE.pending)
	end)
	-- Existing Eldforge-native PowerClash, QteKit and telemetry HUD adapters:
	-- AUTO POWERCLASH & AUTO QTEKIT SOLVER
	-- ========================================================================
	spawnLoop("AutoClash", function()
		if not S.parry.autoClash or not isLocalAlive() then
			task.wait(0.25)
			return
		end
		local pg = LocalPlayer:FindFirstChild("PlayerGui")
		local pcGui = pg and pg:FindFirstChild("PowerClashUI")
		local char = getChar()
		local isClashing = (pcGui and pcGui.Enabled == true) or (char and char:GetAttribute("PowerClash") == true)
		if isClashing then
			local rem = ReplicatedStorage:FindFirstChild("PowerClashRemote")
			if rem then
				pcall(function()
					rem:FireServer("Mash")
				end)
				PE.hudDirty = true
			end
			local rate = math.clamp(tonumber(S.parry.clashRate) or 24, 5, 45)
			task.wait(1 / rate)
		else
			task.wait(0.15)
		end
	end)

	-- Wrap RojoClient.QteKit.Run cleanly + restore on Unload
	do
		local rc = LocalPlayer.PlayerScripts:FindFirstChild("RojoClient")
		local qteMod = rc and rc:FindFirstChild("QteKit")
		if qteMod then
			local ok, QteKit = pcall(require, qteMod)
			if ok and type(QteKit) == "table" and type(QteKit.Run) == "function" then
				local origRun = QteKit.Run
				QteKit.Run = function(opts)
					if not isAliveEpoch() or not S.parry.autoQte then
						return origRun(opts)
					end
					local cnt = (type(opts) == "table" and tonumber(opts.Count)) or 3
					PE.pushLog(
						"QTE",
						"QteKit",
						type(opts) == "table" and tostring(opts.Title or "Prompt") or "Prompt",
						("Auto x%d"):format(cnt)
					)
					if S.parry.qteInstant then
						if type(opts) == "table" and type(opts.OnStep) == "function" then
							for i = 1, cnt do
								pcall(opts.OnStep, i, true)
								task.wait(0.06)
							end
						else
							task.wait(0.15)
						end
						return true
					end
					-- Realistic fallback: let QteKit show briefly then solve step callbacks
					return origRun(opts)
				end
				regCleanup(function()
					pcall(function()
						QteKit.Run = origRun
					end)
				end)
			end
		end
	end

	-- ========================================================================
	-- FLOATING DRAGGABLE MILLISECOND COMBAT LOG HUD (BeverlyParryHud)
	-- ========================================================================
	local parryHudGui, statsLbl, logLinesFrame, rowLabels = nil, nil, nil, {}
	local function ensureParryHud()
		if parryHudGui and parryHudGui.Parent then
			return parryHudGui
		end
		local parent = pcall(function()
			return CoreGui.Name
		end) and CoreGui or LocalPlayer:WaitForChild("PlayerGui")
		local sg = Instance.new("ScreenGui")
		sg.Name = "BeverlyParryHud"
		sg.ResetOnSpawn = false
		sg.IgnoreGuiInset = true
		sg.DisplayOrder = 45
		sg.Enabled = (S.parry.logHud == true)
		sg:SetAttribute("FluffyHubOwner", "Eldforge")
		sg.Parent = parent

		local frame = Instance.new("Frame")
		frame.Name = "Main"
		frame.Size = UDim2.fromOffset(390, 225)
		frame.Position = UDim2.new(0, 18, 0.5, -110)
		frame.BackgroundColor3 = Color3.fromRGB(16, 17, 21)
		frame.BackgroundTransparency = 0.08
		frame.BorderSizePixel = 0
		frame.Parent = sg
		Instance.new("UICorner", frame).CornerRadius = UDim.new(0, 8)
		local stroke = Instance.new("UIStroke", frame)
		stroke.Color = Color3.fromRGB(52, 56, 68)
		stroke.Thickness = 1

		local topBar = Instance.new("Frame")
		topBar.Size = UDim2.new(1, 0, 0, 28)
		topBar.BackgroundColor3 = Color3.fromRGB(24, 26, 33)
		topBar.BorderSizePixel = 0
		topBar.Parent = frame
		Instance.new("UICorner", topBar).CornerRadius = UDim.new(0, 8)

		local title = Instance.new("TextLabel")
		title.BackgroundTransparency = 1
		title.Position = UDim2.fromOffset(10, 0)
		title.Size = UDim2.new(0.6, 0, 1, 0)
		title.Font = Enum.Font.GothamBold
		title.Text = "PARRY TELEMETRY · ELDFORGE"
		title.TextSize = 11
		title.TextColor3 = Color3.fromRGB(230, 234, 244)
		title.TextXAlignment = Enum.TextXAlignment.Left
		title.Parent = topBar

		local function mkBtn(txt, xOff, w, cb)
			local b = Instance.new("TextButton")
			b.Size = UDim2.fromOffset(w, 20)
			b.Position = UDim2.new(1, xOff, 0, 4)
			b.BackgroundColor3 = Color3.fromRGB(38, 42, 52)
			b.BorderSizePixel = 0
			b.Font = Enum.Font.GothamMedium
			b.Text = txt
			b.TextSize = 10
			b.TextColor3 = Color3.fromRGB(215, 220, 232)
			b.Parent = topBar
			Instance.new("UICorner", b).CornerRadius = UDim.new(0, 4)
			b.Activated:Connect(cb)
		end

		mkBtn("Export", -136, 44, function()
			local ok = PE.saveLogsToFile()
			if type(setclipboard) == "function" then
				pcall(setclipboard, PE.exportLogsJSON())
			end
			notify("Parry Telemetry", ok and "Exported JSON to workspace + clipboard" or "Copied JSON to clipboard", 3)
		end)
		mkBtn("Reset", -88, 42, function()
			PE.resetCalibrations()
		end)
		mkBtn("Clear", -42, 36, function()
			table.clear(PE.logs)
			PE.hudDirty = true
		end)

		-- Draggable header
		do
			local dragging, dragStart, startPos = false, nil, nil
			regConn(topBar.InputBegan:Connect(function(inp)
				if inp.UserInputType == Enum.UserInputType.MouseButton1 then
					dragging = true
					dragStart = inp.Position
					startPos = frame.Position
				end
			end))
			regConn(UserInputService.InputChanged:Connect(function(inp)
				if dragging and inp.UserInputType == Enum.UserInputType.MouseMovement then
					local d = inp.Position - dragStart
					frame.Position =
						UDim2.new(startPos.X.Scale, startPos.X.Offset + d.X, startPos.Y.Scale, startPos.Y.Offset + d.Y)
				end
			end))
			regConn(UserInputService.InputEnded:Connect(function(inp)
				if inp.UserInputType == Enum.UserInputType.MouseButton1 then
					dragging = false
				end
			end))
		end

		statsLbl = Instance.new("TextLabel")
		statsLbl.Position = UDim2.fromOffset(10, 31)
		statsLbl.Size = UDim2.new(1, -20, 0, 18)
		statsLbl.BackgroundTransparency = 1
		statsLbl.Font = Enum.Font.Code
		statsLbl.TextSize = 11
		statsLbl.TextColor3 = Color3.fromRGB(163, 230, 53)
		statsLbl.TextXAlignment = Enum.TextXAlignment.Left
		statsLbl.Text = "Blk:0  PerfB:0  Dodg:0  PerfD:0  Cal:0"
		statsLbl.Parent = frame

		logLinesFrame = Instance.new("ScrollingFrame")
		logLinesFrame.Position = UDim2.fromOffset(8, 52)
		logLinesFrame.Size = UDim2.new(1, -16, 1, -60)
		logLinesFrame.BackgroundColor3 = Color3.fromRGB(12, 13, 16)
		logLinesFrame.BorderSizePixel = 0
		logLinesFrame.ScrollBarThickness = 3
		logLinesFrame.CanvasSize = UDim2.fromOffset(0, 0)
		logLinesFrame.AutomaticCanvasSize = Enum.AutomaticSize.Y
		logLinesFrame.Parent = frame
		Instance.new("UICorner", logLinesFrame).CornerRadius = UDim.new(0, 5)
		local lay = Instance.new("UIListLayout", logLinesFrame)
		lay.Padding = UDim.new(0, 2)

		for i = 1, 14 do
			local r = Instance.new("TextLabel")
			r.Size = UDim2.new(1, -6, 0, 15)
			r.BackgroundTransparency = 1
			r.Font = Enum.Font.Code
			r.TextSize = 10
			r.TextColor3 = Color3.fromRGB(205, 210, 224)
			r.TextXAlignment = Enum.TextXAlignment.Left
			r.TextTruncate = Enum.TextTruncate.AtEnd
			r.Text = ""
			r.Parent = logLinesFrame
			rowLabels[i] = r
		end

		parryHudGui = sg
		return sg
	end

	regCleanup(function()
		if parryHudGui then
			pcall(function()
				parryHudGui:Destroy()
			end)
		end
	end)

	spawnLoop("ParryHudSync", function()
		if S.parry.logHud then
			local hud = ensureParryHud()
			hud.Enabled = true
			if PE.hudDirty then
				PE.hudDirty = false
				if statsLbl then
					statsLbl.Text = ("Blk:%d  PerfB:%d  Dodg:%d  PerfD:%d  Cal:%d  Anims:%d"):format(
						PE.totalBlocks,
						PE.perfectBlocks,
						PE.totalDodges,
						PE.perfectDodges,
						PE.learnedCount,
						PE.catalogCount
					)
				end
				for i, lbl in ipairs(rowLabels) do
					local entry = PE.logs[#PE.logs - i + 1]
					lbl.Text = entry and PE.formatLogLine(entry) or ""
					if entry then
						if entry.kind == "PERF-B" or entry.kind == "PERF-D" then
							lbl.TextColor3 = Color3.fromRGB(163, 230, 53)
						elseif entry.kind == "BREAK" then
							lbl.TextColor3 = Color3.fromRGB(248, 113, 113)
						elseif entry.kind == "TELE" or entry.kind == "CAST" then
							lbl.TextColor3 = Color3.fromRGB(251, 191, 36)
						else
							lbl.TextColor3 = Color3.fromRGB(205, 210, 224)
						end
					end
				end
			end
		elseif parryHudGui and parryHudGui.Parent then
			parryHudGui.Enabled = false
		end
		PE.flushCalibrations(false)
		task.wait(0.12)
	end)
end

-- ============================================================================
-- FLUFFY HUB: ELDFORGE — 05 LOCK-ON AIM ENGINE & AUTO PROGRESSION / HEAL
-- ============================================================================
do
    local S              = EldforgeHub.S
    local isAliveEpoch   = EldforgeHub.isAliveEpoch
    local regConn        = EldforgeHub.regConn
    local regCleanup     = EldforgeHub.regCleanup
    local spawnLoop      = EldforgeHub.spawnLoop
    local getChar        = EldforgeHub.getChar
    local getHRP         = EldforgeHub.getHRP
    local getHum         = EldforgeHub.getHum
    local getModelPos    = EldforgeHub.getModelPos
    local getMobHP       = EldforgeHub.getMobHP
    local isMobAlive     = EldforgeHub.isMobAlive
    local isBossModel    = EldforgeHub.isBossModel
    local getMobDisplayName = EldforgeHub.getMobDisplayName
    local getAllMobs      = EldforgeHub.getAllMobs
    local isLocalAlive   = EldforgeHub.isLocalAlive
    local getPingSec     = EldforgeHub.getPingSec
    local getEvents      = EldforgeHub.getEvents
    local getAddonRemote = EldforgeHub.getAddonRemote
    local getStatVal     = EldforgeHub.getStatVal
    local notify         = EldforgeHub.notify

    local LockState = {
        target = nil,
        targetName = "None",
        aimPos = nil,
    }
    EldforgeHub.LockState = LockState

    local hasDrawing = (type(Drawing) == "table" or type(Drawing) == "function")
    local fovCircle, tracerLine, reticleSq = nil, nil, nil
    if hasDrawing then
        pcall(function()
            fovCircle = Drawing.new("Circle")
            fovCircle.Visible = false
            fovCircle.Thickness = 1.4
            fovCircle.NumSides = 48
            fovCircle.Color = Color3.fromRGB(210, 214, 224)
            fovCircle.Transparency = 0.75
            fovCircle.Filled = false

            tracerLine = Drawing.new("Line")
            tracerLine.Visible = false
            tracerLine.Thickness = 1.4
            tracerLine.Color = Color3.fromRGB(163, 230, 53)
            tracerLine.Transparency = 0.85

            reticleSq = Drawing.new("Square")
            reticleSq.Visible = false
            reticleSq.Thickness = 1.6
            reticleSq.Color = Color3.fromRGB(251, 191, 36)
            reticleSq.Transparency = 0.9
            reticleSq.Filled = false
        end)
    end

    local lockHighlight = nil
    local function clearLockVisuals()
        if lockHighlight then pcall(function() lockHighlight:Destroy() end); lockHighlight = nil end
        if fovCircle then pcall(function() fovCircle.Visible = false end) end
        if tracerLine then pcall(function() tracerLine.Visible = false end) end
        if reticleSq then pcall(function() reticleSq.Visible = false end) end
    end
    regCleanup(function()
        if lockHighlight then pcall(function() lockHighlight:Destroy() end) end
        for _, d in ipairs({ fovCircle, tracerLine, reticleSq }) do
            if d then pcall(function() d:Remove() end) end
        end
    end)

    -- Compact Lock-On Target Banner HUD
    local bannerGui, bannerTitle, bannerHpFill = nil, nil, nil
    local function ensureBanner()
        if bannerGui and bannerGui.Parent then return bannerGui end
        local parent = pcall(function() return CoreGui.Name end) and CoreGui or LocalPlayer:WaitForChild("PlayerGui")
        local sg = Instance.new("ScreenGui")
        sg.Name = "BeverlyLockBanner"
        sg.ResetOnSpawn = false
        sg.Enabled = false
        sg:SetAttribute("FluffyHubOwner", "Eldforge")
        sg.Parent = parent

        local f = Instance.new("Frame")
        f.AnchorPoint = Vector2.new(0.5, 0)
        f.Position = UDim2.new(0.5, 0, 0, 14)
        f.Size = UDim2.fromOffset(250, 42)
        f.BackgroundColor3 = Color3.fromRGB(16, 17, 21)
        f.BackgroundTransparency = 0.12
        f.BorderSizePixel = 0
        f.Parent = sg
        Instance.new("UICorner", f).CornerRadius = UDim.new(0, 7)
        Instance.new("UIStroke", f).Color = Color3.fromRGB(55, 60, 72)

        bannerTitle = Instance.new("TextLabel")
        bannerTitle.Position = UDim2.fromOffset(8, 3)
        bannerTitle.Size = UDim2.new(1, -16, 0, 20)
        bannerTitle.BackgroundTransparency = 1
        bannerTitle.Font = Enum.Font.GothamBold
        bannerTitle.TextSize = 12
        bannerTitle.TextColor3 = Color3.fromRGB(238, 240, 246)
        bannerTitle.Text = "Locked Target"
        bannerTitle.Parent = f

        local bg = Instance.new("Frame")
        bg.Position = UDim2.fromOffset(8, 27)
        bg.Size = UDim2.new(1, -16, 0, 7)
        bg.BackgroundColor3 = Color3.fromRGB(36, 38, 46)
        bg.BorderSizePixel = 0
        bg.Parent = f
        Instance.new("UICorner", bg).CornerRadius = UDim.new(0, 4)

        bannerHpFill = Instance.new("Frame")
        bannerHpFill.Size = UDim2.fromScale(1, 1)
        bannerHpFill.BackgroundColor3 = Color3.fromRGB(239, 68, 68)
        bannerHpFill.BorderSizePixel = 0
        bannerHpFill.Parent = bg
        Instance.new("UICorner", bannerHpFill).CornerRadius = UDim.new(0, 4)

        bannerGui = sg
        return sg
    end
    regCleanup(function()
        if bannerGui then pcall(function() bannerGui:Destroy() end) end
    end)

    -- ========================================================================
    -- TARGET SELECTION & AIM PREDICTION
    -- ========================================================================
    local function getAimPartInst(model)
        if not model then return nil end
        local pref = S.lockon.aimPart
        if pref == "Head" then
            return model:FindFirstChild("Head") or model:FindFirstChild("HumanoidRootPart") or model.PrimaryPart
        elseif pref == "Torso" then
            return model:FindFirstChild("UpperTorso") or model:FindFirstChild("Torso") or model:FindFirstChild("HumanoidRootPart") or model.PrimaryPart
        end
        return model:FindFirstChild("HumanoidRootPart") or model.PrimaryPart or model:FindFirstChild("Head") or model:FindFirstChildWhichIsA("BasePart")
    end

    local function isTargetValid(model)
        if not model or not model.Parent or model == getChar() then return false end
        local plr = Players:GetPlayerFromCharacter(model)
        local pool = S.lockon.pool
        if plr then
            if pool == "Mobs Only" or pool == "Bosses Only" then return false end
            if S.lockon.ignoreFriends then
                local okFr, isFr = pcall(function() return LocalPlayer:IsFriendsWith(plr.UserId) end)
                if okFr and isFr then return false end
            end
            if S.lockon.ignoreGuild then
                local myG = LocalPlayer:GetAttribute("GuildId") or LocalPlayer:GetAttribute("Guild")
                local thG = plr:GetAttribute("GuildId") or plr:GetAttribute("Guild")
                if myG and myG ~= "" and myG == thG then return false end
            end
            local hum = model:FindFirstChildOfClass("Humanoid")
            if not hum or hum.Health <= 0 then return false end
            return getAimPartInst(model) ~= nil
        else
            if pool == "Players Only" then return false end
            if not isMobAlive(model) then return false end
            if pool == "Bosses Only" and not isBossModel(model) then return false end
            return getAimPartInst(model) ~= nil
        end
    end

    local function hasLineOfSight(part)
        if not S.lockon.losCheck or not part then return true end
        local cam = Workspace.CurrentCamera
        if not cam then return true end
        local rp = RaycastParams.new()
        rp.FilterType = Enum.RaycastFilterType.Exclude
        rp.FilterDescendantsInstances = { getChar(), part.Parent }
        local dir = part.Position - cam.CFrame.Position
        local hit = Workspace:Raycast(cam.CFrame.Position, dir, rp)
        return hit == nil
    end

    local function pickLockTarget()
        local hrp = getHRP()
        local cam = Workspace.CurrentCamera
        if not hrp or not cam then return nil end

        local mouseLoc = UserInputService:GetMouseLocation()
        local maxD = tonumber(S.lockon.maxDist) or 350
        local fovR = tonumber(S.lockon.fovRadius) or 260
        local prio = S.lockon.priority

        local candidates = {}
        local pool = S.lockon.pool
        if pool ~= "Players Only" then
            for _, m in ipairs(getAllMobs(maxD)) do
                table.insert(candidates, m)
            end
        end
        if pool ~= "Mobs Only" and pool ~= "Bosses Only" then
            for _, plr in ipairs(Players:GetPlayers()) do
                if plr ~= LocalPlayer and plr.Character then
                    table.insert(candidates, plr.Character)
                end
            end
        end

        local bestModel, bestScore = nil, math.huge
        for _, model in ipairs(candidates) do
            if isTargetValid(model) then
                local part = getAimPartInst(model)
                if part and hasLineOfSight(part) then
                    local dist = (part.Position - hrp.Position).Magnitude
                    if dist <= maxD then
                        local score = dist
                        if prio == "Cursor" then
                            local sp, onScr = cam:WorldToViewportPoint(part.Position)
                            if not onScr then
                                score = nil
                            else
                                local pixD = (Vector2.new(sp.X, sp.Y) - mouseLoc).Magnitude
                                if pixD > fovR then score = nil else score = pixD end
                            end
                        elseif prio == "Lowest HP" then
                            local hp = select(1, getMobHP(model))
                            score = hp + dist * 0.05
                        end
                        if score and score < bestScore then
                            bestScore = score
                            bestModel = model
                        end
                    end
                end
            end
        end
        return bestModel
    end

    local function getPredictedPosition(model)
        local part = getAimPartInst(model)
        if not part then return nil end
        local pos = part.Position
        if S.lockon.predict then
            local hrp = getHRP()
            local dist = hrp and (pos - hrp.Position).Magnitude or 30
            local lead = math.clamp(dist / 160, 0.02, 0.35) + (S.lockon.pingComp and getPingSec() * 0.55 or 0)
            local vel = part.AssemblyLinearVelocity
            if vel.Magnitude < 160 then
                pos = pos + Vector3.new(vel.X * lead, S.lockon.airPitch and vel.Y * lead * 0.5 or 0, vel.Z * lead)
            end
        end
        return pos
    end

    -- BowCenterAim-safe singleton hook on MouseHitUtil (NO game.__index hook, ZERO recursion, ZERO reload stacking!)
    do
        local mhuMod = ReplicatedStorage:FindFirstChild("Modules")
            and ReplicatedStorage.Modules:FindFirstChild("Shared")
            and ReplicatedStorage.Modules.Shared:FindFirstChild("Common")
            and ReplicatedStorage.Modules.Shared.Common:FindFirstChild("MouseHitUtil")
        if mhuMod then
            local ok, mhu = pcall(require, mhuMod)
            if ok and type(mhu) == "table" and type(mhu.GetMouseHit) == "function" then
                if type(_G.__BeverlyCleanMouseHitFn) ~= "function" then
                    _G.__BeverlyCleanMouseHitFn = function()
                        local lpMouse = Players.LocalPlayer and Players.LocalPlayer:GetMouse()
                        return lpMouse and lpMouse.Hit or CFrame.new()
                    end
                end

                -- Store dynamic callback used by singleton wrapper so re-executions never stack hooks
                _G.__BeverlyMouseHitRedirect = function(origFn, ...)
                    if isAliveEpoch() then
                        if S.lockon.enabled and S.lockon.skillAim and LockState.aimPos then
                            return CFrame.new(LockState.aimPos)
                        end
                        local uid = EldforgeHub.getEquippedToolInfo() or LocalPlayer:GetAttribute("EqWeapon")
                        if S.farm.bowAutoAim and EldforgeHub.getWeaponCategory(uid) == "Bow" then
                            local cs = EldforgeHub.Combat
                            if cs and cs.combatAimPos and (S.farm.enabled or S.quests.autoStoryQuest or S.farm.fastM1) then
                                return CFrame.new(cs.combatAimPos)
                            elseif type(EldforgeHub.findManualBowAimPos) == "function" then
                                local mPos = EldforgeHub.findManualBowAimPos()
                                if mPos then
                                    return CFrame.new(mPos)
                                end
                            end
                        end
                    end
                    if type(origFn) == "function" then
                        return origFn(...)
                    end
                    return _G.__BeverlyCleanMouseHitFn()
                end

                if _G.__BeverlyMHUInstalled ~= 3 then
                    _G.__BeverlyMHUInstalled = 3
                    local wrappedUpval = false
                    -- Prefer hooking BowCenterAim wrapper's GetMouseHit upvalue (NOT centerHit!) so mhu.GetMouseHit == wrapper stays untouched
                    if type(debug) == "table" and type(debug.getupvalues) == "function" and type(debug.setupvalue) == "function" then
                        pcall(function()
                            local fnSrc = debug.info and tostring(debug.info(mhu.GetMouseHit, "s") or "") or ""
                            if fnSrc:find("BowCenterAim", 1, true) then
                                local uvs = debug.getupvalues(mhu.GetMouseHit)
                                local targetIdx, baseFn = nil, nil
                                -- First pass: specifically locate MouseHitUtil's real GetMouseHit upvalue
                                for idx, uv in pairs(uvs) do
                                    if type(uv) == "function" then
                                        local uvSrc = debug.info and tostring(debug.info(uv, "s") or "") or ""
                                        if uvSrc:find("MouseHitUtil", 1, true) then
                                            targetIdx = idx
                                            baseFn = uv
                                            break
                                        end
                                    end
                                end
                                -- Second pass fallback if already replaced in same session
                                if not targetIdx then
                                    local highestLoadIdx = nil
                                    for idx, uv in pairs(uvs) do
                                        if type(uv) == "function" then
                                            local uvSrc = debug.info and tostring(debug.info(uv, "s") or "") or ""
                                            if uvSrc:find("loadstring", 1, true) and (not highestLoadIdx or idx > highestLoadIdx) then
                                                highestLoadIdx = idx
                                            end
                                        end
                                    end
                                    if highestLoadIdx then
                                        targetIdx = highestLoadIdx
                                        baseFn = _G.__BeverlyCleanMouseHitFn
                                    end
                                end
                                if targetIdx and baseFn then
                                    debug.setupvalue(mhu.GetMouseHit, targetIdx, function(...)
                                        local cb = _G.__BeverlyMouseHitRedirect
                                        if type(cb) == "function" then
                                            return cb(baseFn, ...)
                                        end
                                        return baseFn(...)
                                    end)
                                    wrappedUpval = true
                                end
                            end
                        end)
                    end
                    if not wrappedUpval then
                        local origFn = mhu.GetMouseHit
                        mhu.GetMouseHit = function(...)
                            local cb = _G.__BeverlyMouseHitRedirect
                            if type(cb) == "function" then
                                return cb(origFn, ...)
                            end
                            return origFn(...)
                        end
                    end
                end
            end
        end
    end

    -- Native PlayerAim streams every 0.05 s and otherwise overwrites the combat aim.
    -- Redirect its source too, using the same dynamic callback as MouseHitUtil.
    if type(filtergc) == "function" and type(hookfunction) == "function" then
        _G.__BeverlyPlayerAimHooks = _G.__BeverlyPlayerAimHooks or {}
        local okAimHook, aimHookErr = pcall(function()
            for _, fn in ipairs(filtergc("function", { Name = "currentAim" }, false)) do
                local src = debug.info(fn, "s")
                if type(src) == "string" and src:find("RojoClient.PlayerAim", 1, true)
                    and not _G.__BeverlyPlayerAimHooks[fn] then
                    local original
                    original = hookfunction(fn, function(...)
                        local redirect = _G.__BeverlyMouseHitRedirect
                        if type(redirect) == "function" then
                            local hit = redirect(function() return nil end)
                            if typeof(hit) == "CFrame" then return hit.Position end
                        end
                        return original(...)
                    end)
                    _G.__BeverlyPlayerAimHooks[fn] = true
                end
            end
        end)
        if not okAimHook then warn("[Eldforge PlayerAim] " .. tostring(aimHookErr)) end
    end

    -- Lock-On RenderStep
    local BIND_NAME = "BeverlyEldforgeLockOn_" .. tostring(EldforgeHub.Epoch)
    RunService:BindToRenderStep(BIND_NAME, Enum.RenderPriority.Camera.Value + 2, function()
        if not isAliveEpoch() then return end
        local cam = Workspace.CurrentCamera
        local mouseLoc = UserInputService:GetMouseLocation()

        if fovCircle then
            fovCircle.Visible = (S.lockon.enabled and S.lockon.showFov) == true
            if fovCircle.Visible then
                fovCircle.Position = mouseLoc
                fovCircle.Radius = tonumber(S.lockon.fovRadius) or 260
            end
        end

        if not S.lockon.enabled or not isLocalAlive() then
            LockState.target = nil
            LockState.aimPos = nil
            clearLockVisuals()
            if bannerGui then bannerGui.Enabled = false end
            return
        end

        if LockState.target and not isTargetValid(LockState.target) then
            LockState.target = nil
        end
        if not LockState.target then
            LockState.target = pickLockTarget()
        end

        local target = LockState.target
        if not target then
            LockState.targetName = "Scanning..."
            LockState.aimPos = nil
            if lockHighlight then pcall(function() lockHighlight:Destroy() end); lockHighlight = nil end
            if tracerLine then tracerLine.Visible = false end
            if reticleSq then reticleSq.Visible = false end
            if bannerGui then bannerGui.Enabled = false end
            return
        end

        local aimPos = getPredictedPosition(target)
        LockState.aimPos = aimPos
        LockState.targetName = getMobDisplayName(target)

        local hrp = getHRP()
        if hrp and aimPos then
            if (aimPos - hrp.Position).Magnitude > (tonumber(S.lockon.maxDist) or 350) then
                LockState.target = nil
                return
            end
            if S.lockon.faceTarget then
                local flat = Vector3.new(aimPos.X, hrp.Position.Y, aimPos.Z)
                if (flat - hrp.Position).Magnitude > 0.3 then
                    hrp.CFrame = CFrame.lookAt(hrp.Position, flat)
                end
            end
            if S.lockon.camLock and cam then
                local desired = CFrame.lookAt(cam.CFrame.Position, aimPos)
                cam.CFrame = cam.CFrame:Lerp(desired, math.clamp(tonumber(S.lockon.smooth) or 0.42, 0.08, 1))
            end
        end

        -- Highlight
        if S.lockon.showHighlight then
            if not lockHighlight or lockHighlight.Parent ~= target then
                if lockHighlight then pcall(function() lockHighlight:Destroy() end) end
                local hl = Instance.new("Highlight")
                hl.Name = "BeverlyLockHL"
                hl.FillColor = Color3.fromRGB(251, 191, 36)
                hl.OutlineColor = Color3.fromRGB(255, 255, 255)
                hl.FillTransparency = 0.72
                hl.OutlineTransparency = 0.1
                hl.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
                hl.Parent = target
                lockHighlight = hl
            end
        elseif lockHighlight then
            pcall(function() lockHighlight:Destroy() end); lockHighlight = nil
        end

        -- Tracer & Reticle
        if cam and aimPos and (S.lockon.showTracer or S.lockon.showReticle) then
            local sp, onScr = cam:WorldToViewportPoint(aimPos)
            if tracerLine then
                tracerLine.Visible = (S.lockon.showTracer and onScr) == true
                if tracerLine.Visible then
                    tracerLine.From = Vector2.new(cam.ViewportSize.X * 0.5, cam.ViewportSize.Y * 0.5)
                    tracerLine.To = Vector2.new(sp.X, sp.Y)
                end
            end
            if reticleSq then
                reticleSq.Visible = (S.lockon.showReticle and onScr) == true
                if reticleSq.Visible then
                    reticleSq.Size = Vector2.new(26, 26)
                    reticleSq.Position = Vector2.new(sp.X - 13, sp.Y - 13)
                end
            end
        else
            if tracerLine then tracerLine.Visible = false end
            if reticleSq then reticleSq.Visible = false end
        end

        -- Banner HUD
        if S.lockon.showBanner then
            local b = ensureBanner()
            b.Enabled = true
            local hp, maxHp = getMobHP(target)
            local dist = (hrp and aimPos) and math.floor((aimPos - hrp.Position).Magnitude) or 0
            local lv = target:GetAttribute("MobLevel")
            local lvTxt = lv and ("Lv." .. tostring(lv) .. " ") or ""
            bannerTitle.Text = ("%s%s · %dm"):format(lvTxt, LockState.targetName, dist)
            if maxHp > 0 then
                bannerHpFill.Size = UDim2.fromScale(math.clamp(hp / maxHp, 0, 1), 1)
            end
        elseif bannerGui then
            bannerGui.Enabled = false
        end
    end)

    regCleanup(function()
        pcall(function() RunService:UnbindFromRenderStep(BIND_NAME) end)
    end)

    function EldforgeHub.toggleLockOnTarget()
        S.lockon.enabled = not S.lockon.enabled
        if not S.lockon.enabled then
            LockState.target = nil
        else
            LockState.target = pickLockTarget()
        end
        if EldforgeHub.Toggles.LockEnabled and EldforgeHub.Toggles.LockEnabled.SetValue then
            pcall(function() EldforgeHub.Toggles.LockEnabled:SetValue(S.lockon.enabled) end)
        end
    end

    -- ========================================================================
    -- AUTO STAT POINTS & AUTO FOOD / POTION HEALING
    -- ========================================================================
    local STAT_NAMES = { "Strength", "Stamina", "Intellect", "Agility", "Spirit" }
    local balancedIdx = 1

    spawnLoop("AutoProgression", function()
        if S.prog.autoStats and isAliveEpoch() then
            local pts = tonumber(getStatVal("SkillPoints")) or 0
            local reserve = tonumber(S.prog.statReserve) or 0
            if pts > reserve then
                local Events = getEvents()
                if Events and Events.Server then
                    local statName = S.prog.statPriority
                    if statName == "Balanced" then
                        statName = STAT_NAMES[balancedIdx]
                        balancedIdx = (balancedIdx % #STAT_NAMES) + 1
                    end
                    pcall(function()
                        Events.Server:Fire("StatsServer", "UpgradeStat", { statName = statName, amount = 1 })
                    end)
                    task.wait(0.22)
                end
            end
        end

        if S.prog.autoHealItem and isLocalAlive() then
            local hum = getHum()
            if hum and hum.MaxHealth > 0 and ((hum.Health / hum.MaxHealth) * 100) <= (tonumber(S.prog.healItemPct) or 45) then
                -- Try QuickSlots attribute first via QuickUse RemoteFunction, then Fishing Foods
                local qs = tostring(LocalPlayer:GetAttribute("QuickSlots") or "")
                local firstId = qs:match("([^;,]+)")
                local used = false
                if firstId and firstId ~= "" then
                    local qu = getAddonRemote("QuickUse")
                    if qu and qu:IsA("RemoteFunction") then
                        local ok = pcall(function() return qu:InvokeServer("Use", firstId) end)
                        used = ok
                    end
                end
                if not used then
                    local fishRem = getAddonRemote("Fishing")
                    if fishRem and fishRem:IsA("RemoteFunction") then
                        local okF, foods = pcall(function() return fishRem:InvokeServer("Foods") end)
                        if okF and type(foods) == "table" then
                            for id, info in pairs(foods) do
                                local cnt = type(info) == "table" and (info.Count or info.Qty or 0) or (tonumber(info) or 0)
                                if cnt > 0 then
                                    pcall(function() fishRem:InvokeServer("Eat", id) end)
                                    break
                                end
                            end
                        end
                    end
                end
                task.wait(1.2)
            end
        end
        task.wait(0.45)
    end)
end

-- ============================================================================
-- FLUFFY HUB: ELDFORGE — 06 AUTO STORY QUESTS, GUILD BOARD, BOUNTY & GATHER
-- ============================================================================
do
    local S                  = EldforgeHub.S
    local ELD                = EldforgeHub.ELD
    local isAliveEpoch       = EldforgeHub.isAliveEpoch
    local regConn            = EldforgeHub.regConn
    local spawnLoop          = EldforgeHub.spawnLoop
    local getChar            = EldforgeHub.getChar
    local getHRP             = EldforgeHub.getHRP
    local getModelPos        = EldforgeHub.getModelPos
    local isMobAlive         = EldforgeHub.isMobAlive
    local getMobDisplayName  = EldforgeHub.getMobDisplayName
    local matchesMobType     = EldforgeHub.matchesMobType
    local getAllMobs          = EldforgeHub.getAllMobs
    local isLocalAlive       = EldforgeHub.isLocalAlive
    local getAddonRemote     = EldforgeHub.getAddonRemote
    local getPlayerDataFolder= EldforgeHub.getPlayerDataFolder
    local getStatVal         = EldforgeHub.getStatVal
    local findGroundY        = EldforgeHub.findGroundY
    local moveToCFrame       = EldforgeHub.moveToCFrame
    local triggerPrompt      = EldforgeHub.triggerPrompt
    local notify             = EldforgeHub.notify

    EldforgeHub.QuestsState = {
        guildRank       = "?",
        guildDone       = 0,
        guildTotal      = 0,
        activeHuntText  = "None",
        bountyText      = "None",
        tutorialStep    = "?",
        registered      = false,
        storyQuestName  = "Idle",
        storyObjText    = "None",
        storyDoneCount  = 0,
        storyTotalCount = 27,
        chestsLooted    = 0,
        nodesGathered   = 0,
        gatherStatus    = "Idle",
    }
    local QS = EldforgeHub.QuestsState

    -- Known item drop / resource / craft sources for HaveItem quest objectives
    local ITEM_SOURCE_MAP = {
        slime_gel         = { kind = "Mob",  target = "Slime" },
        raccoon_tail      = { kind = "Mob",  target = "Raccoon" },
        wolf_fang         = { kind = "Mob",  target = "Wolf" },
        goblin_ear        = { kind = "Mob",  target = "Goblin Warrior" },
        boar_hide         = { kind = "Mob",  target = "Boar" },
        bear_pelt         = { kind = "Mob",  target = "Bear" },
        mosquito_needle   = { kind = "Mob",  target = "Mosquito" },
        mantis_blade      = { kind = "Mob",  target = "Mantis" },
        elite_silk        = { kind = "Mob",  target = "Elite Spider" },
        pine_log          = { kind = "Tree", target = "pine" },
        herb_moss         = { kind = "Herb", target = "Herb_moss" },
        herb_vitalcap     = { kind = "Herb", target = "Herb_vitalcap" },
        herb_pineroot     = { kind = "Herb", target = "Herb_pineroot" },
        herb_glowcap      = { kind = "Herb", target = "Herb_glowcap" },
        herb_cotton       = { kind = "Herb", target = "Herb_cotton" },
        herb_emberthorn   = { kind = "Herb", target = "Herb_emberthorn" },
        herb_honeycomb    = { kind = "Herb", target = "Herb_honeycomb" },
        potion_heal_minor = { kind = "Brew", target = "potion_heal_minor" },
        potion_antidote   = { kind = "Brew", target = "potion_antidote" },
        potion_stamina    = { kind = "Brew", target = "potion_stamina" },
        potion_heal       = { kind = "Brew", target = "potion_heal" },
    }

    -- Zone / NPC coordinate fallback table if NPC isn't streamed yet
    local NPC_ZONE_FALLBACK = {
        ["Bram the Guildmaster"]    = Vector3.new(1656.5, -35.9, 374.6),
        ["Old Corvin"]              = Vector3.new(1790.5, -78.3, 217.1),
        ["Fern Mossgrove"]          = Vector3.new(1810.4, -72.6, 114.0),
        ["Captain Halvard"]         = Vector3.new(1670.1, -36.1, 319.9),
        ["Tobin the Stable Master"] = Vector3.new(2147.5, -80.3, 77.9),
        ["Nils Netmender"]          = Vector3.new(1938.2, -75.7, 41.8),
        ["Greta Ashford"]           = Vector3.new(1696.7, -18.8, 343.5),
        ["Joren Thorne"]            = Vector3.new(1695.1, -18.0, 404.4),
        ["Farmer Hollis"]           = Vector3.new(1997.0, -80.5, 156.0),
        ["Dorn Stonebeard"]         = Vector3.new(1769.7, -78.1, 189.9),
        ["Bjorn Timberfell"]        = Vector3.new(1721.5, -76.9, 95.4),
        ["Scout Wren"]              = Vector3.new(1313.3, -85.6, -358.0),
        ["Hunter Kael"]             = Vector3.new(1316.9, 37.0, 567.4),
        ["Rook the Trapper"]        = Vector3.new(1310.9, 36.3, 555.7),
        ["Hayato the Ronin"]        = Vector3.new(1377.0, -12.0, 330.0),
        ["Foreman Gritt"]           = Vector3.new(33.0, 55.5, 1562.0),
        ["Corran Vale"]             = Vector3.new(-1463.3, 744.9, -208.5),
        ["Mother Hesper"]           = Vector3.new(-822.3, 90.7, 104.0),
        ["Gravekeeper Mott"]        = Vector3.new(-1158.0, 78.2, -1676.0),
    }

    local MOB_ZONE_FALLBACK = {
        slime           = "Hearthvale",
        raccoon         = "Hearthvale",
        calf            = "Hearthvale",
        ["big gloop"]   = "Hearthvale",
        goblin          = "GoblinWarrens",
        boar            = "Fangwood",
        wolf            = "Fangwood",
        bear            = "Fangwood",
        tiger           = "Fangwood",
        buffalo         = "Fangwood",
        deer            = "Fangwood",
        mossback        = "Fangwood",
        ["mutant bear"] = "Fangwood",
        greyhowl        = "Fangwood",
        werebear        = "Fangwood",
        scorpion        = "Viperstone",
        centipede       = "Viperstone",
        dragon          = "Viperstone",
        mosquito        = "Gloomfen",
        mantis          = "Gloomfen",
        lizard          = "Gloomfen",
        toad            = "Gloomfen",
        ape             = "Gloomfen",
        ["king kong"]   = "Gloomfen",
        ["marsh croc"]  = "Gloomfen",
        bloodmother     = "Gloomfen",
        golem           = "Gloomfen",
        snake           = "HydraLair",
        hydra           = "HydraLair",
        spider          = "Bonegrave",
        skeleton        = "Bonegrave",
    }

    -- Cache RojoShared.SideQuestData & ProfessionData cleanly
    local _sqData, _profData = nil, nil
    local function getSideQuestData()
        if _sqData ~= nil then return _sqData end
        local rs = ReplicatedStorage:FindFirstChild("RojoShared")
        local m = rs and rs:FindFirstChild("SideQuestData")
        if m then
            local ok, tbl = pcall(require, m)
            _sqData = (ok and type(tbl) == "table") and tbl or false
        else
            _sqData = false
        end
        return _sqData
    end

    local function getProfessionData()
        if _profData ~= nil then return _profData end
        local rs = ReplicatedStorage:FindFirstChild("RojoShared")
        local m = rs and rs:FindFirstChild("ProfessionData")
        if m then
            local ok, tbl = pcall(require, m)
            _profData = (ok and type(tbl) == "table") and tbl or false
        else
            _profData = false
        end
        return _profData
    end

    function EldforgeHub.getStoryQuestOptions()
        local out = {}
        local sqd = getSideQuestData()
        if type(sqd) == "table" and type(sqd.Order) == "table" and type(sqd.Quests) == "table" then
            QS.storyTotalCount = #sqd.Order
            for i, qid in ipairs(sqd.Order) do
                local q = sqd.Quests[qid]
                if q then
                    table.insert(out, ("%02d. [Lv.%d] %s (%s)"):format(i, tonumber(q.MinLevel) or 1, tostring(q.Name or qid), tostring(qid)))
                end
            end
        end
        return out
    end

    -- SideQuests.OnClientEvent marker + active-step cache
    local activeNpcMarkers = {}
    local activeQuestStepMap = {}
    local markersVersion = 0
    local lastMarkersPoll = 0
    do
        local sqEv = getAddonRemote("SideQuests")
        if sqEv and sqEv:IsA("RemoteEvent") then
            regConn(sqEv.OnClientEvent:Connect(function(kind, payload, stepMap)
                if not isAliveEpoch() then return end
                if kind == "Markers" and type(payload) == "table" then
                    activeNpcMarkers = payload
                    if type(stepMap) == "table" then
                        activeQuestStepMap = stepMap
                    end
                    markersVersion = markersVersion + 1
                elseif kind == "QuestDone" then
                    QS.storyObjText = "Quest Completed!"
                    lastMarkersPoll = 0
                end
            end))
        end
    end

    local function refreshSideQuestMarkers(forceWait)
        local sqFn = getAddonRemote("SideQuestsFn")
        if not sqFn or not sqFn:IsA("RemoteFunction") then return false end
        local prevVer = markersVersion
        lastMarkersPoll = os.clock()
        local ok = pcall(function() return sqFn:InvokeServer("Markers") end)
        if not ok then return false end
        if forceWait then
            local t0 = os.clock()
            while isAliveEpoch() and markersVersion == prevVer and (os.clock() - t0) < 0.65 do
                task.wait(0.05)
            end
        end
        return true
    end

    local function findPromptIn(inst, preferredName)
        if not inst then return nil end
        if inst:IsA("ProximityPrompt") then return inst end
        if preferredName then
            local exact = inst:FindFirstChild(preferredName, true)
            if exact and exact:IsA("ProximityPrompt") then return exact end
        end
        return inst:FindFirstChildWhichIsA("ProximityPrompt", true)
    end

    local function dismissSideQuestModal()
        local pg = LocalPlayer and LocalPlayer:FindFirstChild("PlayerGui")
        local sqGui = pg and pg:FindFirstChild("SideQuests")
        if sqGui then
            for _, ch in ipairs(sqGui:GetChildren()) do
                if ch:IsA("Frame") and ch.Visible and ch.Name ~= "GloopStir" then
                    ch.Visible = false
                end
            end
        end
    end

    local function getLiveNpc(npcName)
        local inter = Workspace:FindFirstChild("Interactive")
        local npcs = inter and inter:FindFirstChild("NPCs")
        local npc = npcs and npcs:FindFirstChild(npcName)
        if npc then
            local ok, pv = pcall(function() return npc:GetPivot() end)
            if ok and pv then return npc, pv end
        end
        return nil, nil
    end

    local function computeGroundedNpcApproach(pv)
        local npcPos = pv.Position
        local frontPos = (pv * CFrame.new(0, 0, -4.0)).Position
        local gy = findGroundY(frontPos.X, frontPos.Z, npcPos.Y + 8)
        if math.abs(gy - npcPos.Y) > 10 then
            gy = npcPos.Y + 0.5
        end
        local standPos = Vector3.new(frontPos.X, gy, frontPos.Z)
        local lookPos = Vector3.new(npcPos.X, gy, npcPos.Z)
        if (lookPos - standPos).Magnitude < 0.2 then
            return CFrame.new(standPos)
        end
        return CFrame.lookAt(standPos, lookPos)
    end

    -- Move reliably within SideQuest / Dialogue interaction range
    local function travelToNPC(npcName, maxDist)
        if type(EldforgeHub.clearCombatHold) == "function" then
            EldforgeHub.clearCombatHold()
        end
        local limit = tonumber(maxDist) or 12.0
        local npc, pv = getLiveNpc(npcName)
        local targetPos = pv and pv.Position or NPC_ZONE_FALLBACK[npcName]
        if not targetPos then return false, nil end

        local approachCF = pv and computeGroundedNpcApproach(pv) or CFrame.new(targetPos.X, findGroundY(targetPos.X, targetPos.Z, targetPos.Y + 12), targetPos.Z)
        moveToCFrame(approachCF, not S.ui.safeGlide)
        task.wait(0.15)

        -- Re-check after streaming in; finish close approach if still outside server Talk radius
        npc, pv = getLiveNpc(npcName)
        local hrp = getHRP()
        if pv and hrp and (hrp.Position - pv.Position).Magnitude > math.min(limit - 1.0, 10.0) then
            moveToCFrame(computeGroundedNpcApproach(pv), not S.ui.safeGlide)
            task.wait(0.12)
            hrp = getHRP()
        end
        local finalRef = pv and pv.Position or targetPos
        local arrived = hrp ~= nil and (hrp.Position - finalRef).Magnitude <= limit
        return arrived, npc
    end

    -- ========================================================================
    -- AUTO GUILD BOARD & BOSS BOUNTY
    -- ========================================================================
    local lastGuildPoll = 0
    local lastBountyPoll = 0

    local function formatHuntOption(h)
        local id = tostring(h.Id or "")
        local mob = tostring(h.Mob or h.Target or id)
        local lv = tonumber(h.Level)
        local tag = h.Boss and ("Boss Lv." .. tostring(lv or "?")) or ("Lv." .. tostring(lv or "?"))
        return ("%s · %s (%s)"):format(id, mob, tag)
    end

    local function buildHuntOptionsFromList(hunts)
        local opts = { "Auto (Easiest)" }
        local seen = { ["Auto (Easiest)"] = true }
        for _, h in ipairs(type(hunts) == "table" and hunts or {}) do
            if type(h) == "table" and h.Id and h.Status ~= "locked" and h.Status ~= "soon" and h.Available ~= false then
                local label = formatHuntOption(h)
                if not seen[label] then
                    seen[label] = true
                    table.insert(opts, label)
                end
            end
        end
        return opts
    end

    function EldforgeHub.getGuildHuntOptions()
        local gbFn = getAddonRemote("GuildBoardFn")
        if gbFn and gbFn:IsA("RemoteFunction") then
            local ok, st = pcall(function() return gbFn:InvokeServer("State") end)
            if ok and type(st) == "table" and type(st.Hunts) == "table" then
                return buildHuntOptionsFromList(st.Hunts)
            end
        end
        local rs = ReplicatedStorage:FindFirstChild("RojoShared")
        local gbdMod = rs and rs:FindFirstChild("GuildBoardData")
        if gbdMod then
            local ok, gbd = pcall(require, gbdMod)
            if ok and type(gbd) == "table" and type(gbd.Hunts) == "table" then
                local rank = tostring(LocalPlayer:GetAttribute("GuildRank") or "F")
                return buildHuntOptionsFromList(gbd.Hunts[rank] or {})
            end
        end
        return { "Auto (Easiest)" }
    end

    local lastHuntOptsSig = ""
    local function pollGuildBoard(forceAccept)
        local gbFn = getAddonRemote("GuildBoardFn")
        if not gbFn or not gbFn:IsA("RemoteFunction") then return nil end

        local ok, st = pcall(function() return gbFn:InvokeServer("State") end)
        if not ok or type(st) ~= "table" then return nil end

        QS.guildRank  = tostring(st.Rank or "?")
        QS.guildDone  = tonumber(st.Done) or 0
        QS.guildTotal = tonumber(st.Total) or 0

        local hunts = type(st.Hunts) == "table" and st.Hunts or {}
        if type(EldforgeHub.onGuildHuntOptions) == "function" then
            local opts = buildHuntOptionsFromList(hunts)
            local sig = table.concat(opts, "|")
            if sig ~= lastHuntOptsSig then
                lastHuntOptsSig = sig
                pcall(EldforgeHub.onGuildHuntOptions, opts)
            end
        end

        if type(st.Promo) == "table" then
            if st.Promo.Status == "active" then
                local pm = tostring(st.Promo.Mob or "")
                EldforgeHub.Combat.activeHuntMob = pm
                QS.activeHuntText = "PROMO: " .. pm
                return pm, st
            elseif st.Promo.Status == "ready" and (S.quests.autoAcceptPromo or forceAccept) then
                local okP, resP = pcall(function() return gbFn:InvokeServer("AcceptPromo") end)
                if okP and resP then
                    notify("Guild Board", "Accepted Promotion Trial: " .. tostring(st.Promo.Mob), 4)
                    EldforgeHub.Combat.activeHuntMob = tostring(st.Promo.Mob or "")
                    QS.activeHuntText = "PROMO: " .. tostring(st.Promo.Mob or "")
                    return tostring(st.Promo.Mob or ""), st
                end
            end
        end

        for _, h in ipairs(hunts) do
            if type(h) == "table" and h.Status == "active" then
                local hm = tostring(h.Mob or h.Target or "")
                EldforgeHub.Combat.activeHuntMob = hm
                QS.activeHuntText = ("%s (%d/%d)"):format(hm, tonumber(h.Progress) or 0, tonumber(h.Count) or 1)
                return hm, st
            end
        end

        EldforgeHub.Combat.activeHuntMob = nil
        QS.activeHuntText = "Idle"

        local eligible = {}
        for _, h in ipairs(hunts) do
            if type(h) == "table"
                and h.Available ~= false
                and (h.Status == "open" or h.Status == "available" or h.Status == "ready" or h.Status == nil)
                and h.Status ~= "done" and h.Status ~= "locked" and h.Status ~= "soon" then
                table.insert(eligible, h)
            end
        end

        local bestHunt = nil
        local wanted = tostring(S.quests.preferHuntTarget or "Auto (Easiest)")
        if wanted ~= "" and wanted ~= "Auto (Easiest)" then
            local wantedId = wanted:match("^(.-)%s*·") or wanted
            for _, h in ipairs(eligible) do
                if tostring(h.Id or "") == wantedId or tostring(h.Mob or "") == wanted or tostring(h.Mob or "") == wantedId then
                    bestHunt = h
                    break
                end
            end
        end

        if not bestHunt then
            local pref = S.quests.preferHuntType
            local bestScore = math.huge
            for _, h in ipairs(eligible) do
                local allow = true
                if pref == "Non-Boss Only" and h.Boss then allow = false end
                if pref == "Boss Only" and not h.Boss then allow = false end
                if allow then
                    local score = (h.Boss and 10000 or 0) + (tonumber(h.Level) or 99) * 100 + (tonumber(h.Count) or 10)
                    if score < bestScore then
                        bestScore = score
                        bestHunt = h
                    end
                end
            end
        end

        if bestHunt and bestHunt.Id then
            local okA = pcall(function() return gbFn:InvokeServer("Accept", bestHunt.Id) end)
            if okA then
                local hm = tostring(bestHunt.Mob or bestHunt.Id)
                EldforgeHub.Combat.activeHuntMob = hm
                QS.activeHuntText = "Accepted: " .. hm
                notify("Guild Board", "Accepted Hunt: " .. hm, 3)
                return hm, st
            end
        end
        return nil, st
    end

    local function pollBossBounty()
        local bbFn = getAddonRemote("BossBountyFn")
        if not bbFn or not bbFn:IsA("RemoteFunction") then return end

        local ok, st = pcall(function() return bbFn:InvokeServer("State") end)
        if not ok or type(st) ~= "table" then return end

        if st.state == "claim" then
            pcall(function() return bbFn:InvokeServer("Claim") end)
            notify("Boss Bounty", "Claimed Boss Bounty reward!", 4)
            EldforgeHub.Combat.activeBountyMob = nil
            QS.bountyText = "Claimed"
        elseif st.state == "offer" then
            local okA, res = pcall(function() return bbFn:InvokeServer("Accept") end)
            if okA and type(res) == "table" then
                local mob = tostring(res.mob or res.boss or st.mob or "")
                EldforgeHub.Combat.activeBountyMob = (mob ~= "") and mob or nil
                QS.bountyText = "Accepted: " .. (mob ~= "" and mob or "Bounty")
                notify("Boss Bounty", "Accepted Boss Bounty: " .. tostring(mob), 3.5)
            end
        elseif st.state == "active" then
            local mob = tostring(st.mob or st.boss or "")
            EldforgeHub.Combat.activeBountyMob = (mob ~= "") and mob or nil
            QS.bountyText = mob ~= "" and ("Active: " .. mob) or "Active"
        else
            EldforgeHub.Combat.activeBountyMob = nil
            QS.bountyText = tostring(st.state or "Cooldown")
        end
    end

    -- ========================================================================
    -- AUTO STORY & SIDE QUEST ENGINE HELPERS (REWORKED)
    -- ========================================================================
    local npcSkipUntil = {}
    local nodeSkipUntil = {}

    local function getCompletedSideQuestSet()
        local done = {}
        local count = 0
        local pd = getPlayerDataFolder()
        local ap = pd and pd:FindFirstChild("AddonProgress")
        local side = ap and ap:FindFirstChild("Side")
        local doneFolder = side and side:FindFirstChild("Done")
        if doneFolder then
            for _, v in ipairs(doneFolder:GetChildren()) do
                done[v.Name] = true
                count = count + 1
            end
        end
        QS.storyDoneCount = count
        return done
    end

    local function parseSideQuestIdFromTypeId(typeId, folderName)
        local raw = tostring(typeId or folderName or "")
        local qid = raw:match("^Side_([^_]+)_%d+")
        if qid then return qid end
        local qid2 = raw:match("^Side_([^_]+)")
        return qid2
    end

    local function getActiveQuestState()
        local activeIds = {}
        local objs = {}
        for qid, stepNum in pairs(activeQuestStepMap) do
            if stepNum then activeIds[qid] = true end
        end

        local pd = getPlayerDataFolder()
        local qf = pd and pd:FindFirstChild("Quests")
        if not qf then return activeIds, objs end

        local sqd = getSideQuestData()
        for _, qFolder in ipairs(qf:GetChildren()) do
            local isComp = qFolder:FindFirstChild("IsCompleted")
            local statusVal = qFolder:FindFirstChild("Status")
            local ratingVal = qFolder:FindFirstChild("Rating")
            local typeIdVal = qFolder:FindFirstChild("TypeId")
            local nameVal = qFolder:FindFirstChild("Name")
            local reqVal = qFolder:FindFirstChild("RequirementsJSON")

            local isDone = (isComp and isComp:IsA("BoolValue") and isComp.Value == true)
                or (statusVal and statusVal:IsA("StringValue") and statusVal.Value == "Completed")

            local typeId = typeIdVal and typeIdVal:IsA("StringValue") and typeIdVal.Value or qFolder.Name
            local isSide = (ratingVal and ratingVal:IsA("StringValue") and ratingVal.Value == "Side")
                or tostring(typeId):sub(1, 5) == "Side_"

            if not isDone and isSide then
                local qid = parseSideQuestIdFromTypeId(typeId, qFolder.Name)
                if qid then activeIds[qid] = true end

                if reqVal and reqVal:IsA("StringValue") then
                    local ok, reqs = pcall(HttpService.JSONDecode, HttpService, reqVal.Value)
                    if ok and type(reqs) == "table" then
                        local qMeta = (type(sqd) == "table" and sqd.Quests and qid) and sqd.Quests[qid] or nil
                        local pendingNonTalk = 0
                        local parsed = {}
                        for idx, obj in ipairs(reqs) do
                            if type(obj) == "table" then
                                local prog = tonumber(obj.Progress) or 0
                                local goal = math.max(tonumber(obj.Goal) or tonumber(obj.Amount) or 1, 1)
                                local kind = tostring(obj.Type or "KillEnemy")
                                local doneObj = (obj.Completed == true) or (prog >= goal)
                                if not doneObj then
                                    if kind ~= "Talk" then
                                        pendingNonTalk = pendingNonTalk + 1
                                    end
                                    table.insert(parsed, {
                                        questId        = qid,
                                        questFolder    = qFolder.Name,
                                        questName      = tostring((nameVal and nameVal.Value) or (qMeta and qMeta.Name) or qFolder.Name),
                                        zone           = qMeta and qMeta.Zone or nil,
                                        giver          = qMeta and qMeta.Giver or nil,
                                        objIndex       = idx,
                                        kind           = kind,
                                        target         = tostring(obj.Target or ""),
                                        text           = tostring(obj.Text or obj.Target or qFolder.Name),
                                        prog           = prog,
                                        goal           = goal,
                                        take           = obj.Take == true,
                                    })
                                end
                            end
                        end
                        for _, entry in ipairs(parsed) do
                            entry.nonTalkRemaining = pendingNonTalk
                            table.insert(objs, entry)
                        end
                    end
                end
            end
        end
        return activeIds, objs
    end

    local _worldZonesData = nil
    local function getWorldZonesData()
        if _worldZonesData ~= nil then return _worldZonesData end
        local rs = ReplicatedStorage and ReplicatedStorage:FindFirstChild("RojoShared")
        local wz = rs and rs:FindFirstChild("WorldZones")
        if wz then
            local ok, mod = pcall(require, wz)
            _worldZonesData = (ok and type(mod) == "table") and mod or false
        else
            _worldZonesData = false
        end
        return _worldZonesData
    end

    local function normalizeMobKey(s)
        if type(s) ~= "string" then return "" end
        return s:lower():gsub("_%d+$", ""):gsub("[^%w]", "")
    end

    local function pointInPolyXZ(x, z, poly)
        if type(poly) ~= "table" or #poly < 3 then return false end
        local inside = false
        local j = #poly
        for i = 1, #poly do
            local xi, zi = poly[i][1], poly[i][2]
            local xj, zj = poly[j][1], poly[j][2]
            if ((zi > z) ~= (zj > z)) and (x < (xj - xi) * (z - zi) / ((zj - zi) ~= 0 and (zj - zi) or 1e-9) + xi) then
                inside = not inside
            end
            j = i
        end
        return inside
    end

    local function resolveZoneNameForMob(mobTypeName, preferredZone)
        if type(preferredZone) == "string" and preferredZone ~= "" then
            return preferredZone
        end
        local normTarget = normalizeMobKey(mobTypeName)
        if type(ELD.BOSSES) == "table" then
            for _, b in ipairs(ELD.BOSSES) do
                if normalizeMobKey(b.id) == normTarget or normalizeMobKey(b.name) == normTarget then
                    return b.zone
                end
            end
        end
        local wz = getWorldZonesData()
        if type(wz) == "table" and type(wz.Mobs) == "table" then
            for zName, mobList in pairs(wz.Mobs) do
                if type(mobList) == "table" then
                    for _, entry in ipairs(mobList) do
                        local mName = type(entry) == "table" and entry[1] or entry
                        if normalizeMobKey(mName) == normTarget then
                            return zName
                        end
                    end
                end
            end
        end
        local low = tostring(mobTypeName or ""):lower()
        for key, zn in pairs(MOB_ZONE_FALLBACK) do
            if low == key or low:find(key, 1, true) then
                return zn
            end
        end
        return nil
    end

    local function resolveZoneCenterForMob(mobTypeName, preferredZone)
        local normTarget = normalizeMobKey(mobTypeName)
        if type(ELD.BOSSES) == "table" then
            for _, b in ipairs(ELD.BOSSES) do
                if normalizeMobKey(b.id) == normTarget or normalizeMobKey(b.name) == normTarget then
                    return Vector3.new(b.x, findGroundY(b.x, b.z, 550), b.z)
                end
            end
        end
        local zoneName = resolveZoneNameForMob(mobTypeName, preferredZone)
        if zoneName and type(ELD.ZONES) == "table" then
            for _, z in ipairs(ELD.ZONES) do
                if z.name == zoneName then
                    return Vector3.new(z.center.X, findGroundY(z.center.X, z.center.Z, 500), z.center.Z)
                end
            end
        end
        return nil
    end

    local function appendUniqueXZPoint(list, x, y, z, minGap)
        local gapSq = (minGap or 120) ^ 2
        for _, p in ipairs(list) do
            local dx, dz = p.X - x, p.Z - z
            if (dx * dx + dz * dz) < gapSq then
                return false
            end
        end
        table.insert(list, Vector3.new(x, y, z))
        return true
    end

    local function buildZonePatrolPoints(zoneName, fallbackCenter)
        local pts = {}
        local wz = getWorldZonesData()
        local zInfo = (type(wz) == "table" and type(wz.Zones) == "table" and zoneName) and wz.Zones[zoneName] or nil
        local poly = zInfo and zInfo.Poly
        if type(poly) == "table" and #poly >= 3 then
            local minX, maxX, minZ, maxZ = math.huge, -math.huge, math.huge, -math.huge
            local sumX, sumZ = 0, 0
            for _, v in ipairs(poly) do
                local vx, vz = v[1], v[2]
                if vx < minX then minX = vx end
                if vx > maxX then maxX = vx end
                if vz < minZ then minZ = vz end
                if vz > maxZ then maxZ = vz end
                sumX = sumX + vx
                sumZ = sumZ + vz
            end
            local cx, cz = sumX / #poly, sumZ / #poly
            local baseY = fallbackCenter and fallbackCenter.Y or 80
            if pointInPolyXZ(cx, cz, poly) then
                appendUniqueXZPoint(pts, cx, baseY, cz, 220)
            elseif fallbackCenter then
                appendUniqueXZPoint(pts, fallbackCenter.X, fallbackCenter.Y, fallbackCenter.Z, 220)
            end
            for _, fx in ipairs({ 0.2, 0.4, 0.6, 0.8 }) do
                for _, fz in ipairs({ 0.2, 0.4, 0.6, 0.8 }) do
                    local px = minX + (maxX - minX) * fx
                    local pz = minZ + (maxZ - minZ) * fz
                    if pointInPolyXZ(px, pz, poly) then
                        appendUniqueXZPoint(pts, px, baseY, pz, 230)
                    end
                end
            end
            if #pts < 4 then
                for _, v in ipairs(poly) do
                    local mx, mz = (cx + v[1]) * 0.5, (cz + v[2]) * 0.5
                    if pointInPolyXZ(mx, mz, poly) then
                        appendUniqueXZPoint(pts, mx, baseY, mz, 200)
                    end
                end
            end
            if #pts > 2 then
                local atan2Fn = math.atan2 or math.atan
                table.sort(pts, function(a, b)
                    return atan2Fn(a.Z - cz, a.X - cx) < atan2Fn(b.Z - cz, b.X - cx)
                end)
            end
            return pts
        end
        if fallbackCenter then
            local cx, cy, cz = fallbackCenter.X, fallbackCenter.Y, fallbackCenter.Z
            local step = 220
            appendUniqueXZPoint(pts, cx, cy, cz, 50)
            appendUniqueXZPoint(pts, cx + step, cy, cz + step, 50)
            appendUniqueXZPoint(pts, cx - step, cy, cz + step, 50)
            appendUniqueXZPoint(pts, cx - step, cy, cz - step, 50)
            appendUniqueXZPoint(pts, cx + step, cy, cz - step, 50)
        end
        return pts
    end

    local mobPatrolState = { key = nil, idx = 0 }
    local function buildPatrolPointsForMob(mobTypeName, fallbackPos, preferredZone)
        local pts = {}
        local normTarget = normalizeMobKey(mobTypeName)
        if fallbackPos then
            appendUniqueXZPoint(pts, fallbackPos.X, fallbackPos.Y, fallbackPos.Z, 80)
        end
        if type(ELD.BOSSES) == "table" then
            for _, b in ipairs(ELD.BOSSES) do
                if normalizeMobKey(b.id) == normTarget or normalizeMobKey(b.name) == normTarget then
                    appendUniqueXZPoint(pts, b.x, findGroundY(b.x, b.z, 550), b.z, 50)
                    return pts
                end
            end
        end

        local spawners = Workspace and Workspace:FindFirstChild("Spawners")
        local wildPts = spawners and spawners:FindFirstChild("WildPoints")
        if wildPts and normTarget ~= "" then
            for _, folder in ipairs(wildPts:GetChildren()) do
                for _, pt in ipairs(folder:GetChildren()) do
                    local rawMob = tostring((pt.GetAttribute and pt:GetAttribute("Mob")) or pt.Name or "")
                    if normalizeMobKey(rawMob) == normTarget then
                        local okP, pv = pcall(function() return pt:GetPivot() end)
                        local pos = (okP and pv and pv.Position) or getModelPos(pt)
                        if pos then
                            appendUniqueXZPoint(pts, pos.X, pos.Y, pos.Z, 90)
                        end
                    end
                end
            end
        end

        local zoneName = resolveZoneNameForMob(mobTypeName, preferredZone)
        local zoneCenter = resolveZoneCenterForMob(mobTypeName, zoneName)
        for _, zp in ipairs(buildZonePatrolPoints(zoneName, zoneCenter)) do
            appendUniqueXZPoint(pts, zp.X, zp.Y, zp.Z, 220)
        end
        return pts
    end

    local function patrolMissingMob(mobTypeName, fallbackPos, preferredZone, useInstant)
        local pts = buildPatrolPointsForMob(mobTypeName, fallbackPos, preferredZone)
        if #pts == 0 then return false end
        local key = tostring(mobTypeName or ""):lower() .. "|" .. tostring(preferredZone or "")
        if mobPatrolState.key ~= key then
            mobPatrolState.key = key
            mobPatrolState.idx = 0
        end
        mobPatrolState.idx = (mobPatrolState.idx % #pts) + 1
        local dest = pts[mobPatrolState.idx]
        if EldforgeHub.Combat then
            EldforgeHub.Combat.currentTargetName = ("Patrolling -> %s (%d/%d)"):format(tostring(mobTypeName), mobPatrolState.idx, #pts)
        end
        local gy = findGroundY(dest.X, dest.Z, (dest.Y or 80) + 250)
        moveToCFrame(CFrame.new(dest.X, gy, dest.Z), useInstant == true)
        task.wait(0.45)
        return true
    end
    EldforgeHub.patrolMissingMob = patrolMissingMob

    -- Find and fight a specific mob by MobType / Name / PlateName / SideBoss cleanly
    local function fightMobType(mobTypeName, fallbackPos, preferredZone)
        if not mobTypeName or mobTypeName == "" then return false end
        local combat = EldforgeHub.Combat
        if combat and combat.holdTarget and not matchesMobType(combat.holdTarget, mobTypeName) then
            if type(EldforgeHub.clearCombatHold) == "function" then EldforgeHub.clearCombatHold() end
            combat.currentTarget, combat.currentTargetName = nil, "Searching: " .. mobTypeName
        end
        local hrp = getHRP()
        if not hrp then return false end

        local bestMob, bestD = nil, math.huge
        for _, m in ipairs(getAllMobs(3000)) do
            local isFriendly = m:GetAttribute("PetOwner") ~= nil or m:GetAttribute("AddonHPFriendly") == true
            if not isFriendly then
                local matched = matchesMobType(m, mobTypeName)
                if matched then
                    local p = getModelPos(m)
                    if p then
                        local d = (p - hrp.Position).Magnitude
                        if d < bestD then bestD = d; bestMob = m end
                    end
                end
            end
        end

        if not bestMob then
            if not S.farm.enabled and type(EldforgeHub.clearCombatHold) == "function" then
                EldforgeHub.clearCombatHold()
            end
            if type(EldforgeHub.patrolMissingMob) == "function" then
                EldforgeHub.patrolMissingMob(mobTypeName, fallbackPos, preferredZone, not S.ui.safeGlide)
            else
                local dest = fallbackPos or resolveZoneCenterForMob(mobTypeName, preferredZone)
                if dest then
                    local gy = findGroundY(dest.X, dest.Z, dest.Y + 250)
                    moveToCFrame(CFrame.new(dest.X, gy, dest.Z), not S.ui.safeGlide)
                end
            end
            return false
        end

        if type(EldforgeHub.stepCombatAgainst) == "function" then
            EldforgeHub.stepCombatAgainst(bestMob)
        elseif type(EldforgeHub.fireCombatRotation) == "function" then
            EldforgeHub.fireCombatRotation(bestMob)
        end
        return true
    end

    -- Collect nearest spot from Workspace._SideQuestSpots (optionally filtered by group name)
    local function handleSideQuestSpots(preferredGroup)
        local spots = Workspace:FindFirstChild("_SideQuestSpots")
        if not spots then return false end
        local hrp = getHRP()
        if not hrp then return false end

        local prefLow = preferredGroup and preferredGroup ~= "" and preferredGroup:lower() or nil
        local bestModel, bestPP, bestD = nil, nil, math.huge
        for _, child in ipairs(spots:GetChildren()) do
            local matchGroup = (not prefLow) or child.Name:lower():find(prefLow, 1, true) ~= nil
            if matchGroup then
                local pp = findPromptIn(child)
                local p = getModelPos(child)
                if p and pp and pp.Enabled then
                    local d = (p - hrp.Position).Magnitude
                    if d < bestD then bestD = d; bestModel = child; bestPP = pp end
                end
            end
        end

        if bestModel and bestPP then
            if not S.farm.enabled and type(EldforgeHub.clearCombatHold) == "function" then
                EldforgeHub.clearCombatHold()
            end
            local p = getModelPos(bestModel)
            local gy = findGroundY(p.X, p.Z, p.Y + 12)
            if math.abs(gy - p.Y) > 10 then gy = p.Y + 1.5 end
            moveToCFrame(CFrame.new(p.X, gy, p.Z) * CFrame.new(0, 0, 2.5), not S.ui.safeGlide)
            task.wait(0.15)
            triggerPrompt(bestPP, math.min(bestPP.HoldDuration or 0.5, 1.8))
            task.wait(0.2)
            return true
        end
        return false
    end

    -- Talk & handle Offer / Begin / Turn-in (Done) seamlessly with arrival verification
    local function talkAndAcceptSideQuest(npcName, specificQuestId, allowAccept, allowBegin)
        local sqFn = getAddonRemote("SideQuestsFn")
        if not sqFn or not sqFn:IsA("RemoteFunction") then return false, "No SideQuestsFn" end

        local canAccept = S.quests.autoAcceptQuests
        if allowAccept ~= nil then canAccept = allowAccept == true end
        local canBegin = S.quests.autoMiniEvents
        if allowBegin ~= nil then canBegin = allowBegin == true end

        local arrived, npc = travelToNPC(npcName)
        if not arrived then
            return false, "Could not reach " .. tostring(npcName)
        end

        local anyAction = false
        local lastKind = "None"
        for _turn = 1, 3 do
            local ok, dlg = pcall(function() return sqFn:InvokeServer("Talk", npcName) end)
            if (not ok or type(dlg) ~= "table" or dlg.Kind == "None") then
                task.wait(0.25)
                ok, dlg = pcall(function() return sqFn:InvokeServer("Talk", npcName) end)
            end
            if not ok or type(dlg) ~= "table" then
                return anyAction, anyAction and "Done" or "Talk failed"
            end

            lastKind = tostring(dlg.Kind or "None")
            if lastKind == "Offer" then
                if not canAccept then
                    return anyAction, "Accept disabled"
                end
                local qid = dlg.Quest or dlg.QuestId or specificQuestId
                if qid then
                    local okA, resA = pcall(function() return sqFn:InvokeServer("Accept", qid) end)
                    if okA and type(resA) == "table" and (resA.Ok or resA.ok) then
                        anyAction = true
                        npcSkipUntil[npcName] = nil
                        notify("Auto Quest", "Accepted: " .. tostring(dlg.Title or qid), 3)
                        refreshSideQuestMarkers(true)
                        task.wait(0.18)
                    else
                        return anyAction, "Accept rejected: " .. tostring(resA and resA.Text or qid)
                    end
                else
                    return anyAction, "Missing Quest id"
                end
            elseif lastKind == "Begin" then
                if not canBegin then
                    return anyAction, "Mini-event disabled"
                end
                local qid = dlg.Quest or dlg.QuestId or specificQuestId
                if qid then
                    local okB, resB = pcall(function() return sqFn:InvokeServer("Begin", qid) end)
                    if okB and type(resB) == "table" and (resB.Ok or resB.ok) then
                        anyAction = true
                        npcSkipUntil[npcName] = nil
                        notify("Auto Quest", "Started: " .. tostring(dlg.Title or qid), 3)
                        refreshSideQuestMarkers(true)
                        return true, "Started " .. tostring(qid)
                    else
                        return anyAction, "Begin rejected"
                    end
                else
                    return anyAction, "Missing Begin Quest id"
                end
            elseif lastKind == "Done" then
                anyAction = true
                npcSkipUntil[npcName] = nil
                dismissSideQuestModal()
                notify("Auto Quest", "Completed: " .. tostring(dlg.Title or npcName), 3)
                refreshSideQuestMarkers(true)
                task.wait(0.2)
                -- Loop again so if NPC immediately offers the next step/quest, we pick it up seamlessly
            else
                -- Close-range fallback: if SideQuestPrompt is enabled, trigger it once
                if not anyAction and npc then
                    local sqPrompt = findPromptIn(npc, "SideQuestPrompt")
                    if sqPrompt and sqPrompt.Enabled then
                        triggerPrompt(sqPrompt, 0)
                        task.wait(0.25)
                        dismissSideQuestModal()
                        refreshSideQuestMarkers(true)
                    end
                end
                break
            end
        end

        return anyAction, anyAction and "Handled" or lastKind
    end

    -- Learn a profession (Herbalism, Alchemy, Mining, Woodcutting) via NPC DialogueServer
    local function handleLearnObjective(profName)
        if not profName or profName == "" then return false end
        if LocalPlayer:GetAttribute("Prof" .. profName .. "Learned") == true then
            return true
        end

        local profData = getProfessionData()
        local info = type(profData) == "table" and profData.Info and profData.Info[profName]
        local trainerName = info and info.Trainer
        local trainerId = info and info.TrainerId
        if not trainerName or not trainerId then return false end

        QS.storyObjText = ("Learning %s from %s"):format(profName, trainerName)
        local arrived, npc = travelToNPC(trainerName, 6.5)
        if not arrived or not npc then return false end

        local talkPP = findPromptIn(npc, "TalkPrompt") or findPromptIn(npc)
        if not talkPP or not talkPP.Enabled then return false end

        triggerPrompt(talkPP, 0)
        local pg = LocalPlayer:FindFirstChild("PlayerGui")
        local hud = pg and pg:FindFirstChild("HUD")
        local dlgFrame = hud and hud:FindFirstChild("Root") and hud.Root:FindFirstChild("GameplayHUD") and hud.Root.GameplayHUD:FindFirstChild("Dialogue")

        local t0 = os.clock()
        while isAliveEpoch() and (os.clock() - t0) < 1.8 do
            if dlgFrame and dlgFrame.Visible then break end
            task.wait(0.05)
        end

        local Events = type(EldforgeHub.getEvents) == "function" and EldforgeHub.getEvents() or nil
        if not Events then
            local net = ReplicatedStorage:FindFirstChild("Modules") and ReplicatedStorage.Modules:FindFirstChild("Shared") and ReplicatedStorage.Modules.Shared:FindFirstChild("Network") and ReplicatedStorage.Modules.Shared.Network:FindFirstChild("Events")
            if net then
                local okE, tblE = pcall(require, net)
                if okE then Events = tblE end
            end
        end
        if Events and Events.Server and type(Events.Server.Fire) == "function" then
            pcall(function()
                Events.Server:Fire("DialogueServer", "SelectOption", { NpcId = trainerId, OptionIndex = 1 })
            end)
        end

        local t1 = os.clock()
        while isAliveEpoch() and (os.clock() - t1) < 2.0 do
            if LocalPlayer:GetAttribute("Prof" .. profName .. "Learned") == true then
                break
            end
            task.wait(0.1)
        end

        if Events and Events.Server and type(Events.Server.Fire) == "function" then
            pcall(function()
                Events.Server:Fire("DialogueServer", "SelectOption", { NpcId = trainerId, OptionIndex = 2 })
            end)
        end
        if dlgFrame and dlgFrame.Visible then
            pcall(function() dlgFrame.Visible = false end)
        end
        return LocalPlayer:GetAttribute("Prof" .. profName .. "Learned") == true
    end

    local gatherQuestNode
    local handleHaveItemObjective

    -- Brew required potions at the Alchemy Cauldron (auto-learning Alchemy & gathering missing herbs!)
    local function handleBrewObjective(potionId, needAmount)
        local alch = getAddonRemote("Alchemy")
        if not alch or not alch:IsA("RemoteFunction") then return false end

        local ok, info = pcall(function() return alch:InvokeServer("Info") end)
        if not ok or type(info) ~= "table" then return false end

        if not info.Learned then
            if not handleLearnObjective("Alchemy") then return false end
            ok, info = pcall(function() return alch:InvokeServer("Info") end)
            if not ok or type(info) ~= "table" or not info.Learned then return false end
        end

        local recipe = nil
        for _, r in ipairs(info.Recipes or {}) do
            if r.Id == potionId then recipe = r; break end
        end
        if not recipe then return false end

        if (tonumber(recipe.Can) or 0) >= 1 and not recipe.Locked then
            if not S.farm.enabled and type(EldforgeHub.clearCombatHold) == "function" then
                EldforgeHub.clearCombatHold()
            end
            local cauldronPos = Vector3.new(1792, -78, 212)
            local brewPP = nil
            local mapModel = Workspace:FindFirstChild("Map")
            if mapModel then
                local pp = mapModel:FindFirstChild("BrewPrompt", true)
                if pp and pp:IsA("ProximityPrompt") then
                    brewPP = pp
                    local p = getModelPos(pp.Parent)
                    if p then cauldronPos = p end
                end
            end
            local gy = findGroundY(cauldronPos.X, cauldronPos.Z, cauldronPos.Y + 12)
            if math.abs(gy - cauldronPos.Y) > 10 then gy = cauldronPos.Y + 1 end
            moveToCFrame(CFrame.new(cauldronPos.X + 3, gy, cauldronPos.Z + 3), not S.ui.safeGlide)
            if brewPP then
                local hrp = getHRP()
                if hrp and (hrp.Position - cauldronPos).Magnitude > 10 then
                    moveToCFrame(CFrame.new(cauldronPos + Vector3.new(0, 1.5, 3)), not S.ui.safeGlide)
                end
            end

            local count = math.min(math.max(tonumber(needAmount) or 1, 1), tonumber(recipe.Can) or 1, tonumber(info.Max) or 10)
            QS.storyObjText = ("Brewing %dx %s"):format(count, tostring(recipe.Name or potionId))
            local okB, resB = pcall(function() return alch:InvokeServer("Brew", potionId, count) end)
            if okB and type(resB) == "table" and resB.Ok ~= false then
                local waitSecs = (tonumber(recipe.Time) or 2.5) * count + 0.6
                local t0 = os.clock()
                while isAliveEpoch() and S.quests.autoStoryQuest and (os.clock() - t0) < waitSecs do
                    task.wait(0.25)
                end
                return true
            end
            return false
        end

        -- Missing ingredients: gather the first missing ingredient automatically!
        for _, ing in ipairs(recipe.Ingredients or {}) do
            if (tonumber(ing.Have) or 0) < (tonumber(ing.Need) or 1) then
                QS.storyObjText = ("Need %s for %s"):format(tostring(ing.Name or ing.Id), tostring(recipe.Name or potionId))
                return handleHaveItemObjective(ing.Id)
            end
        end
        return false
    end

    gatherQuestNode = function(kind, targetName)
        local hrpNow = getHRP()
        local myPos = hrpNow and hrpNow.Position
        if not myPos then return false end

        if kind == "Herb" and LocalPlayer:GetAttribute("ProfHerbalismLearned") == false then
            handleLearnObjective("Herbalism")
        end

        local folder = (kind == "Herb") and Workspace:FindFirstChild("HerbNodes")
            or (Workspace:FindFirstChild("Spawners") and Workspace.Spawners:FindFirstChild("Resources") and Workspace.Spawners.Resources:FindFirstChild("Trees"))
        if not folder then return false end

        local now = os.clock()
        local tLow = tostring(targetName or ""):lower()
        local bestNode, bestPP, bestD = nil, nil, math.huge
        for _, node in ipairs(folder:GetChildren()) do
            if (nodeSkipUntil[node] or 0) <= now then
                local hp = tonumber(node:GetAttribute("Health"))
                if not hp or hp > 0 then
                    local pp = findPromptIn(node)
                    local p = getModelPos(node)
                    local nameMatch = (tLow == "" or node.Name:lower():find(tLow, 1, true) ~= nil)
                    if pp and pp.Enabled and p and nameMatch then
                        local d = (p - myPos).Magnitude
                        if d < bestD then bestD = d; bestNode = node; bestPP = pp end
                    end
                end
            end
        end
        -- Fallback to any tree if specific tree name (e.g. pine) isn't streamed nearby
        if not bestNode and kind == "Tree" and tLow ~= "" then
            for _, node in ipairs(folder:GetChildren()) do
                if (nodeSkipUntil[node] or 0) <= now then
                    local hp = tonumber(node:GetAttribute("Health"))
                    if not hp or hp > 0 then
                        local pp = findPromptIn(node)
                        local p = getModelPos(node)
                        if pp and pp.Enabled and p then
                            local d = (p - myPos).Magnitude
                            if d < bestD then bestD = d; bestNode = node; bestPP = pp end
                        end
                    end
                end
            end
        end

        if not bestNode or not bestPP then return false end
        if not S.farm.enabled and type(EldforgeHub.clearCombatHold) == "function" then
            EldforgeHub.clearCombatHold()
        end
        local nPos = getModelPos(bestNode)
        local gy = findGroundY(nPos.X, nPos.Z, nPos.Y + 12)
        if math.abs(gy - nPos.Y) > 10 then gy = nPos.Y + 1.5 end
        moveToCFrame(CFrame.new(nPos.X, gy, nPos.Z) * CFrame.new(0, 0, 2.5), not S.ui.safeGlide)
        task.wait(0.12)

        if kind == "Tree" then
            pcall(function() bestPP:InputHoldBegin() end)
            local t0 = os.clock()
            while isAliveEpoch() and S.quests.autoStoryQuest and bestNode.Parent do
                local hp = tonumber(bestNode:GetAttribute("Health"))
                if (hp and hp <= 0) or not bestPP.Enabled or (os.clock() - t0) > 10 then break end
                task.wait(0.25)
            end
            pcall(function() bestPP:InputHoldEnd() end)
        else
            local okP = triggerPrompt(bestPP, math.min((bestPP.HoldDuration or 0.5) + 0.1, 2.2))
            if not okP then
                nodeSkipUntil[bestNode] = os.clock() + 8
            end
        end
        task.wait(0.2)
        return true
    end

    handleHaveItemObjective = function(itemId, needQty, zoneHint)
        local src = ITEM_SOURCE_MAP[itemId]
        if not src then return false end
        if src.kind == "Brew" then
            return handleBrewObjective(src.target, needQty or 1)
        elseif src.kind == "Mob" then
            return fightMobType(src.target, nil, zoneHint)
        elseif src.kind == "Herb" or src.kind == "Tree" then
            return gatherQuestNode(src.kind, src.target)
        end
        return false
    end

    local function handleInteractObjective(obj)
        if handleSideQuestSpots(obj.target) then
            return true
        end
        local sqd = getSideQuestData()
        local spotDef = type(sqd) == "table" and sqd.Spots and sqd.Spots[obj.target]
        if type(spotDef) == "table" and type(spotDef.Points) == "table" and #spotDef.Points > 0 then
            local hrp = getHRP()
            local pt = nil
            if spotDef.Ordered then
                local idx = math.clamp((tonumber(obj.prog) or 0) + 1, 1, #spotDef.Points)
                pt = spotDef.Points[idx]
            elseif hrp then
                local bestD = math.huge
                for _, cand in ipairs(spotDef.Points) do
                    local d = (cand - hrp.Position).Magnitude
                    if d < bestD then bestD = d; pt = cand end
                end
            else
                pt = spotDef.Points[1]
            end
            if typeof(pt) == "Vector3" then
                if not S.farm.enabled and type(EldforgeHub.clearCombatHold) == "function" then
                    EldforgeHub.clearCombatHold()
                end
                local gy = findGroundY(pt.X, pt.Z, pt.Y + 12)
                if math.abs(gy - pt.Y) > 10 then gy = pt.Y + 1.5 end
                moveToCFrame(CFrame.new(pt.X, gy, pt.Z), not S.ui.safeGlide)
                task.wait(0.25)
                if handleSideQuestSpots(obj.target) then
                    return true
                end
                -- Try direct SideQuestsFn Interact if spot is active server-side
                local sqFn = getAddonRemote("SideQuestsFn")
                if sqFn and sqFn:IsA("RemoteFunction") then
                    local idx = spotDef.Ordered and math.clamp((tonumber(obj.prog) or 0) + 1, 1, #spotDef.Points) or 1
                    pcall(function() return sqFn:InvokeServer("Interact", obj.target, idx) end)
                end
                return true
            end
        end
        return false
    end

    local function findBeeCatchRing(beeBody)
        local pg = LocalPlayer and LocalPlayer:FindFirstChild("PlayerGui")
        local sh = pg and pg:FindFirstChild("SideHearth")
        if not sh then return nil end
        for _, d in ipairs(sh:GetChildren()) do
            if d:IsA("BillboardGui") and d.Name == "CatchRing" and d.Adornee == beeBody then
                return d
            end
        end
        return nil
    end

    local function handleEventObjective(obj)
        local target = obj.target
        if target == "BigGloop" then
            local sqFolder = ReplicatedStorage:FindFirstChild("EldforgeAddons") and ReplicatedStorage.EldforgeAddons:FindFirstChild("SideQuests")
            local gloopUp = sqFolder and sqFolder:GetAttribute("GloopUp") == true
            if gloopUp then
                QS.storyObjText = "Slaying Big Gloop!"
                return fightMobType("Big Gloop", Vector3.new(2070, -73.5, 170), "Hearthvale")
            else
                local stir = sqFolder and tonumber(sqFolder:GetAttribute("GloopStir")) or 0
                local need = sqFolder and tonumber(sqFolder:GetAttribute("GloopNeed")) or 40
                QS.storyObjText = ("Stirring Big Gloop (%d/%d slimes)"):format(stir, need)
                return fightMobType("Slime", Vector3.new(1900, -78, 140), "Hearthvale")
            end
        elseif target == "MossbackDown" then
            return fightMobType("Mossback", Vector3.new(1090, -80, 960), "Fangwood")
        elseif target == "HutApe" then
            return fightMobType("Ape", Vector3.new(-816, 77, 105), "Gloomfen")
        elseif target == "BeeCaught" then
            local fx = Workspace:FindFirstChild("_SideHearthFx")
            local hrp = getHRP()
            if fx and hrp then
                local bestBee, bestPP, bestBody, bestD = nil, nil, nil, math.huge
                for _, ch in ipairs(fx:GetChildren()) do
                    if ch:IsA("Model") and ch.Name == "Bee" then
                        local pp = ch:FindFirstChild("CatchPrompt", true)
                        local body = ch.PrimaryPart or ch:FindFirstChild("Body")
                        if pp and pp:IsA("ProximityPrompt") and body and body:IsA("BasePart") then
                            local d = (body.Position - hrp.Position).Magnitude
                            if d < bestD then bestD = d; bestBee = ch; bestPP = pp; bestBody = body end
                        end
                    end
                end
                if bestBee and bestPP and bestBody then
                    if not S.farm.enabled and type(EldforgeHub.clearCombatHold) == "function" then
                        EldforgeHub.clearCombatHold()
                    end
                    local bPos = bestBody.Position
                    local gy = findGroundY(bPos.X, bPos.Z, bPos.Y + 10)
                    moveToCFrame(CFrame.new(bPos.X, gy, bPos.Z), not S.ui.safeGlide)
                    local ring = findBeeCatchRing(bestBody)
                    local t0 = os.clock()
                    while isAliveEpoch() and S.quests.autoStoryQuest and bestBee.Parent and (os.clock() - t0) < 2.4 do
                        local hrpNow = getHRP()
                        if hrpNow then
                            hrpNow.AssemblyLinearVelocity = Vector3.zero
                            if (hrpNow.Position - bestBody.Position).Magnitude > 7.5 then
                                hrpNow.CFrame = CFrame.new(bestBody.Position.X, hrpNow.Position.Y, bestBody.Position.Z)
                            end
                        end
                        local moving = ring and ring:FindFirstChild("Moving")
                        local scaleX = moving and moving:IsA("GuiObject") and moving.Size.X.Scale or nil
                        if bestPP.Enabled and (not scaleX or (scaleX >= 0.34 and scaleX <= 0.54)) then
                            triggerPrompt(bestPP, 0)
                            task.wait(0.2)
                            return true
                        end
                        task.wait(0.05)
                    end
                    return true
                end
            end
            -- No bees flying yet: harvest a honeycomb hive to spawn them
            return gatherQuestNode("Herb", "Herb_honeycomb")
        end
        return false
    end

    local function scoreObjective(obj)
        local k = obj.kind
        if k == "Talk" then
            if obj.nonTalkRemaining == 0 and S.quests.autoTurnIn then
                return 1
            end
            return 99
        elseif k == "Learn" then
            local profData = getProfessionData()
            return (type(profData) == "table" and profData.Info and profData.Info[obj.target]) and 2 or 99
        elseif k == "Interact" then
            if not S.quests.autoInteractSpots then return 99 end
            local sqd = getSideQuestData()
            local hasSpot = (type(sqd) == "table" and sqd.Spots and sqd.Spots[obj.target] ~= nil)
            local liveSpots = Workspace:FindFirstChild("_SideQuestSpots")
            if liveSpots then
                local tLow = obj.target:lower()
                for _, ch in ipairs(liveSpots:GetChildren()) do
                    if ch.Name:lower():find(tLow, 1, true) then hasSpot = true; break end
                end
            end
            return hasSpot and 3 or 99
        elseif k == "Brew" then
            return 4
        elseif k == "KillEnemy" or k == "KillMob" or k == "Kill" then
            return 5
        elseif k == "HaveItem" or k == "Collect" then
            return ITEM_SOURCE_MAP[obj.target] and 5 or 99
        elseif k == "Event" then
            if obj.target == "BigGloop" then
                local sqFolder = ReplicatedStorage:FindFirstChild("EldforgeAddons") and ReplicatedStorage.EldforgeAddons:FindFirstChild("SideQuests")
                return (sqFolder and sqFolder:GetAttribute("GloopUp") == true) and 4 or 6
            elseif obj.target == "MossbackDown" or obj.target == "HutApe" or obj.target == "BeeCaught" then
                return 5
            end
            return 99
        end
        return 99
    end

    local function pickBestObjective(objs)
        local best, bestScore = nil, 98
        for _, obj in ipairs(objs) do
            local s = scoreObjective(obj)
            if s < bestScore then
                bestScore = s
                best = obj
            end
        end
        return best, bestScore
    end

    local function arePrereqsMet(q, doneMap)
        if type(q.Requires) ~= "table" then return true end
        for _, reqId in ipairs(q.Requires) do
            if not doneMap[reqId] then
                return false
            end
        end
        return true
    end

    local function pickNextEligibleStoryQuest(doneMap, activeMap, sqd, myLv, now)
        if type(sqd) ~= "table" or type(sqd.Order) ~= "table" or type(sqd.Quests) ~= "table" then
            return nil, nil
        end
        local hrp = getHRP()
        local myPos = hrp and hrp.Position
        local bestOfferQid, bestOfferQ, bestOfferDist = nil, nil, math.huge
        local fallbackQid, fallbackQ = nil, nil

        for _, qid in ipairs(sqd.Order) do
            local q = sqd.Quests[qid]
            if q and not doneMap[qid] and not activeMap[qid] and myLv >= (tonumber(q.MinLevel) or 1) and arePrereqsMet(q, doneMap) then
                local giver = tostring(q.Giver or "")
                local skipAt = npcSkipUntil[giver] or 0
                local mark = activeNpcMarkers[giver]
                local blockedByMark = (mark == "low" or mark == "chat")
                if giver ~= "" and skipAt <= now and not blockedByMark then
                    if mark ~= nil and mark ~= "low" and mark ~= "chat" then
                        local _, pv = getLiveNpc(giver)
                        local pos = pv and pv.Position or NPC_ZONE_FALLBACK[giver]
                        local d = (myPos and pos) and (pos - myPos).Magnitude or 9999
                        if d < bestOfferDist then
                            bestOfferDist = d
                            bestOfferQid = qid
                            bestOfferQ = q
                        end
                    elseif not fallbackQ then
                        fallbackQid = qid
                        fallbackQ = q
                    end
                end
            end
        end

        if bestOfferQ then return bestOfferQid, bestOfferQ end
        return fallbackQid, fallbackQ
    end

    function EldforgeHub.acceptSpecificStoryQuest(optionLabel)
        local qid = tostring(optionLabel or ""):match("%(([^%)]+)%)$") or tostring(optionLabel or "")
        local sqd = getSideQuestData()
        local q = sqd and sqd.Quests and sqd.Quests[qid]
        if not q then
            notify("Story Quest", "Select a valid Story Quest first", 3)
            return
        end
        local ok, msg = talkAndAcceptSideQuest(q.Giver, q.Id or qid, true, true)
        if not ok then
            notify("Story Quest", ("%s (%s): %s"):format(tostring(q.Name), tostring(q.Giver), tostring(msg)), 4)
        end
    end

    function EldforgeHub.completeTutorialStepNow()
        local adv = getAddonRemote("AdventurerFn")
        if not adv then
            notify("Tutorial", "AdventurerFn remote not found", 3)
            return
        end
        local okS, st = pcall(function() return adv:InvokeServer("State") end)
        if okS and type(st) == "table" then
            QS.tutorialStep = tostring(st.tutorial or "?")
            QS.registered   = st.registered == true
            if not st.registered or st.tutorial == "toBram" then
                travelToNPC("Bram the Guildmaster")
                pcall(function() adv:InvokeServer("Register") end)
                notify("Tutorial", "Registered with Bram the Guildmaster!", 3)
            elseif st.tutorial == "toBoard" then
                pollGuildBoard(true)
            else
                pcall(function() adv:InvokeServer("Done") end)
                notify("Tutorial", "Triggered AdventurerFn Done!", 3)
            end
        end
    end

    -- Legacy alias kept cleanly
    EldforgeHub.registerTutorialGuildNow = EldforgeHub.completeTutorialStepNow

    -- Main Auto Story Quest & Guild / Bounty Coordination Loop
    local lastStoryNpcCheck = 0

    spawnLoop("StoryAndGuildLoop", function()
        local now = os.clock()

        -- 1. Independent Guild Board / Boss Bounty toggles (if enabled directly)
        if S.quests.autoGuildBoard and not S.quests.autoStoryQuest then
            if (now - lastGuildPoll) >= 4.0 then
                lastGuildPoll = now
                pollGuildBoard(false)
            end
        elseif not S.quests.autoGuildBoard and not S.quests.autoStoryQuest then
            EldforgeHub.Combat.activeHuntMob = nil
        end

        if S.quests.autoBossBounty then
            if (now - lastBountyPoll) >= 5.0 then
                lastBountyPoll = now
                pollBossBounty()
            end
        else
            EldforgeHub.Combat.activeBountyMob = nil
        end

        -- 2. Master Auto Story / Main Quest Loop
        if not S.quests.autoStoryQuest or EldforgeHub.Combat.playerGuardPaused then
            if not S.quests.autoStoryQuest then
                QS.storyQuestName = "Idle"
                QS.storyObjText = "Off"
            end
            if not S.farm.enabled and type(EldforgeHub.clearCombatHold) == "function" then
                EldforgeHub.clearCombatHold()
            end
            task.wait(0.4)
            return
        end
        if not isLocalAlive() then
            if not S.farm.enabled and type(EldforgeHub.clearCombatHold) == "function" then
                EldforgeHub.clearCombatHold()
            end
            task.wait(0.3)
            return
        end

        local mode = S.quests.storyMode
        local allowTutorial = (mode == "Everything" or mode == "Auto All (Tutorial + Story + Guild)" or mode == "Tutorial Only")
        local allowStory    = (mode == "Everything" or mode == "Auto All (Tutorial + Story + Guild)" or mode == "Story & Side Quests" or mode == "Story / Side Quests Only")
        local allowGuild    = (mode == "Everything" or mode == "Auto All (Tutorial + Story + Guild)" or mode == "Guild Hunts Only")

        -- Phase A: Tutorial / Adventurer Onboarding (Lion Brando -> Bram -> Guild Board)
        if allowTutorial then
            local adv = getAddonRemote("AdventurerFn")
            if adv and adv:IsA("RemoteFunction") then
                local okA, stA = pcall(function() return adv:InvokeServer("State") end)
                if okA and type(stA) == "table" then
                    QS.tutorialStep = tostring(stA.tutorial or "done")
                    QS.registered   = stA.registered == true
                    if QS.tutorialStep ~= "done" then
                        QS.storyQuestName = "Tutorial: " .. QS.tutorialStep
                        if (not QS.registered) or QS.tutorialStep == "toBram" then
                            QS.storyObjText = "Registering at Bram the Guildmaster"
                            travelToNPC("Bram the Guildmaster")
                            pcall(function() adv:InvokeServer("Register") end)
                            task.wait(0.5)
                            return
                        elseif QS.tutorialStep == "toBoard" then
                            if not S.farm.enabled and type(EldforgeHub.clearCombatHold) == "function" then
                                EldforgeHub.clearCombatHold()
                            end
                            QS.storyObjText = "Accepting 1st Guild Board Hunt"
                            moveToCFrame(CFrame.new(1650, findGroundY(1650, 345, 300), 345), not S.ui.safeGlide)
                            pollGuildBoard(true)
                            task.wait(0.6)
                            return
                        elseif QS.tutorialStep == "finishing" then
                            QS.storyObjText = "Finishing Tutorial..."
                            pcall(function() adv:InvokeServer("Done") end)
                            task.wait(0.5)
                            return
                        end
                    end
                end
            end
        end

        if mode == "Tutorial Only" then
            task.wait(0.6)
            return
        end

        -- Keep NPC quest markers fresh periodically
        if allowStory and (now - lastMarkersPoll) >= 4.0 then
            refreshSideQuestMarkers(false)
        end

        -- Phase B: Active Quests from PlayerData.Quests (prioritize ready Turn-ins -> Learn -> Interact -> Brew -> Combat/Gather -> Events)
        local activeMap, activeObjs = getActiveQuestState()
        if allowStory and #activeObjs > 0 then
            local obj = pickBestObjective(activeObjs)
            if obj then
                QS.storyQuestName = obj.questName
                QS.storyObjText   = ("%s: %s (%d/%d)"):format(obj.kind, obj.text, obj.prog, obj.goal)

                if obj.kind == "Talk" and S.quests.autoTurnIn then
                    local okTurn = talkAndAcceptSideQuest(obj.target, obj.questId, S.quests.autoAcceptQuests, S.quests.autoMiniEvents)
                    if not okTurn then
                        npcSkipUntil[obj.target] = os.clock() + 10
                    end
                    task.wait(0.35)
                    return
                elseif obj.kind == "Learn" then
                    handleLearnObjective(obj.target)
                    task.wait(0.25)
                    return
                elseif obj.kind == "Interact" and S.quests.autoInteractSpots then
                    if handleInteractObjective(obj) then
                        task.wait(0.25)
                        return
                    end
                elseif obj.kind == "Brew" then
                    if handleBrewObjective(obj.target, math.max(obj.goal - obj.prog, 1)) then
                        task.wait(0.25)
                        return
                    end
                elseif obj.kind == "KillEnemy" or obj.kind == "KillMob" or obj.kind == "Kill" then
                    fightMobType(obj.target, nil, obj.zone)
                    task.wait(0.14)
                    return
                elseif obj.kind == "HaveItem" or obj.kind == "Collect" then
                    if handleHaveItemObjective(obj.target, math.max(obj.goal - obj.prog, 1), obj.zone) then
                        task.wait(0.14)
                        return
                    end
                elseif obj.kind == "Event" then
                    if handleEventObjective(obj) then
                        task.wait(0.14)
                        return
                    end
                end
            end
        end

        -- Phase C: Opportunistic nearby _SideQuestSpots (for quests using world spots)
        if allowStory and S.quests.autoInteractSpots and handleSideQuestSpots(nil) then
            QS.storyQuestName = "Side Quest Spot"
            QS.storyObjText = "Interacting with quest spot"
            task.wait(0.25)
            return
        end

        -- Phase D: Eligible Next Story / Side Quest (Marker-guided + Prerequisite/Active filtered)
        if allowStory and S.quests.autoAcceptQuests then
            local doneMap = getCompletedSideQuestSet()
            local sqd = getSideQuestData()
            local myLv = tonumber(getStatVal("Level")) or 0
            if (now - lastStoryNpcCheck) >= 2.5 then
                lastStoryNpcCheck = now
                local qid, q = pickNextEligibleStoryQuest(doneMap, activeMap, sqd, myLv, now)
                if qid and q then
                    QS.storyQuestName = tostring(q.Name or qid)
                    QS.storyObjText   = "Talking to " .. tostring(q.Giver)
                    local accepted, reason = talkAndAcceptSideQuest(q.Giver, qid, true, S.quests.autoMiniEvents)
                    if accepted then
                        task.wait(0.3)
                        return
                    else
                        npcSkipUntil[tostring(q.Giver)] = os.clock() + 20
                        QS.storyObjText = ("%s: %s"):format(tostring(q.Giver), tostring(reason))
                    end
                end
            end
        end

        -- Phase E: Guild Board Hunt (when mode includes Guild OR fallback leveling when side quests locked/unready)
        if allowGuild or (S.quests.fallbackGuildLvl and (mode == "Story & Side Quests" or mode == "Story / Side Quests Only")) then
            if (now - lastGuildPoll) >= 4.0 or not EldforgeHub.Combat.activeHuntMob then
                lastGuildPoll = now
                pollGuildBoard(true)
            end
            if EldforgeHub.Combat.activeHuntMob and EldforgeHub.Combat.activeHuntMob ~= "" then
                QS.storyQuestName = "Guild Hunt"
                QS.storyObjText   = QS.activeHuntText
                fightMobType(EldforgeHub.Combat.activeHuntMob)
                task.wait(0.12)
                return
            end
        end

        if not S.farm.enabled and type(EldforgeHub.clearCombatHold) == "function" then
            EldforgeHub.clearCombatHold()
        end
        task.wait(0.35)
    end)

    -- ========================================================================
    -- AUTO GATHER 2.0 (TREES, ORES, HERBS, COIN CHESTS, RELICS & SATCHELS)
    -- ========================================================================
    local gatherBlacklist = {}
    local _gatherData, _herbData = nil, nil

    local function getGatherData()
        if _gatherData ~= nil then return _gatherData end
        local rs = ReplicatedStorage:FindFirstChild("RojoShared")
        local m = rs and rs:FindFirstChild("GatherData")
        if m then
            local ok, tbl = pcall(require, m)
            _gatherData = (ok and type(tbl) == "table") and tbl or false
        else
            _gatherData = false
        end
        return _gatherData
    end

    local function getHerbData()
        if _herbData ~= nil then return _herbData end
        local rs = ReplicatedStorage:FindFirstChild("RojoShared")
        local m = rs and rs:FindFirstChild("HerbData")
        if m then
            local ok, tbl = pcall(require, m)
            _herbData = (ok and type(tbl) == "table") and tbl or false
        else
            _herbData = false
        end
        return _herbData
    end

    local function getPromptWorldPos(pp, inst)
        if pp and pp.Parent then
            local p = pp.Parent
            if p:IsA("Attachment") then return p.WorldPosition end
            if p:IsA("BasePart") then return p.Position end
            if p:IsA("Model") then
                local ok, pv = pcall(function() return p:GetPivot() end)
                if ok and pv then return pv.Position end
            end
        end
        return getModelPos(inst)
    end

    local function getBestGatherToolTier(kind)
        local gd = getGatherData()
        local toolTierMap = type(gd) == "table" and gd.ToolTier or nil
        if type(toolTierMap) ~= "table" then return 5 end

        local bestTier = 0
        local pd = getPlayerDataFolder()
        local eq = pd and pd:FindFirstChild("Equipment")
        local hidden = eq and eq:FindFirstChild("HiddenTools")
        local slotName = (kind == "Tree") and "Axe" or "Pickaxe"
        local slotVal = hidden and hidden:FindFirstChild(slotName)
        local inv = pd and pd:FindFirstChild("Inventory")

        if slotVal and slotVal:IsA("StringValue") and slotVal.Value ~= "" and inv then
            local item = inv:FindFirstChild(slotVal.Value)
            local uid = item and item:FindFirstChild("uid") and item.uid.Value
            if uid and toolTierMap[uid] ~= nil then
                bestTier = math.max(bestTier, tonumber(toolTierMap[uid]) or 0)
            end
        end

        if inv then
            local pattern = (kind == "Tree") and "axe" or "pick"
            for _, item in ipairs(inv:GetChildren()) do
                local isEq = item:FindFirstChild("isEquip")
                local uidV = item:FindFirstChild("uid")
                if isEq and isEq:IsA("BoolValue") and isEq.Value and uidV and uidV:IsA("StringValue") then
                    if uidV.Value:lower():find(pattern, 1, true) and toolTierMap[uidV.Value] ~= nil then
                        bestTier = math.max(bestTier, tonumber(toolTierMap[uidV.Value]) or 0)
                    end
                end
            end
        end

        local pattern = (kind == "Tree") and "axe" or "pick"
        for _, loc in ipairs({ LocalPlayer:FindFirstChild("Backpack"), getChar() }) do
            if loc then
                for _, t in ipairs(loc:GetChildren()) do
                    local tLow = t.Name:lower()
                    if tLow:find(pattern, 1, true) and toolTierMap[t.Name] ~= nil then
                        bestTier = math.max(bestTier, tonumber(toolTierMap[t.Name]) or 0)
                    end
                end
            end
        end
        return bestTier
    end

    local function oreDisplayName(inst)
        local nLow = tostring(inst and inst.Name or ""):lower()
        if nLow:find("copper", 1, true) then return "Copper Ore", 1
        elseif nLow:find("iron", 1, true) then return "Iron Ore", 2
        elseif nLow:find("silver", 1, true) then return "Silver Ore", 3
        elseif nLow:find("mithril", 1, true) then return "Mithril Ore", 4
        elseif nLow:find("eldrite", 1, true) then return "Eldrite Ore", 5
        else return "Rock", 0 end
    end

    local function treeCategoryName(inst)
        local tid = tostring((inst and inst:GetAttribute("TreeId")) or (inst and inst.Name) or ""):lower()
        if tid:find("pine", 1, true) then return "Pine"
        elseif tid:find("forest", 1, true) or tid:find("swamp_small", 1, true) then return "Elderwood"
        elseif tid:find("ancient", 1, true) or tid:find("swamp_big", 1, true) then return "Ancient"
        else return "Oak" end
    end

    local HERB_DISPLAY_NAMES = {
        moss       = "Moss",
        cotton     = "Cotton",
        vitalcap   = "Vitalcap",
        honeycomb  = "Honeycomb",
        pineroot   = "Pineroot",
        glowcap    = "Glowcap",
        emberthorn = "Emberthorn",
    }

    local function herbDisplayName(inst)
        local hid = tostring((inst and inst:GetAttribute("HerbId")) or (inst and tostring(inst.Name):gsub("^Herb_", "")) or ""):lower()
        if HERB_DISPLAY_NAMES[hid] then return HERB_DISPLAY_NAMES[hid] end
        local hd = getHerbData()
        local meta = type(hd) == "table" and hd.Herbs and hd.Herbs[hid]
        if type(meta) == "table" and type(meta.Name) == "string" and meta.Name ~= "" then
            return meta.Name
        end
        return hid ~= "" and (hid:sub(1, 1):upper() .. hid:sub(2)) or "Herb"
    end

    local function hasSelectedFilter(map)
        if type(map) ~= "table" then return false end
        for _, v in pairs(map) do
            if v then return true end
        end
        return false
    end

    local function canGatherNode(kind, inst)
        if kind == "Herb" then
            if hasSelectedFilter(S.gather.herbTargets) then
                local disp = herbDisplayName(inst)
                if not S.gather.herbTargets[disp] then
                    return false, nil
                end
            end
            if LocalPlayer:GetAttribute("ProfHerbalismLearned") == false then
                return false, "Learn Herbalism"
            end
            local hd = getHerbData()
            local herbId = tostring(inst:GetAttribute("HerbId") or inst.Name:gsub("^Herb_", "")):lower()
            local herbMeta = type(hd) == "table" and hd.Herbs and hd.Herbs[herbId]
            local reqLv = herbMeta and tonumber(herbMeta.Level) or 1
            if reqLv > 1 then
                local profData = getProfessionData()
                local xp = tonumber(LocalPlayer:GetAttribute("ProfHerbalismXP")) or 0
                local curLv = (type(profData) == "table" and type(profData.LevelFromXP) == "function")
                    and (select(1, profData.LevelFromXP(xp)) or 1)
                    or 1
                if curLv < reqLv then
                    return false, "Need Herb Lv." .. tostring(reqLv)
                end
            end
            return true, nil
        elseif kind == "Tree" or kind == "Ore" then
            if kind == "Ore" and hasSelectedFilter(S.gather.oreTargets) then
                local disp = oreDisplayName(inst)
                if not S.gather.oreTargets[disp] then
                    return false, nil
                end
            elseif kind == "Tree" and hasSelectedFilter(S.gather.treeTargets) then
                local cat = treeCategoryName(inst)
                if not S.gather.treeTargets[cat] then
                    return false, nil
                end
            end

            local gd = getGatherData()
            if type(gd) ~= "table" or type(gd.CanGather) ~= "function" then
                return true, nil
            end
            local myTier = getBestGatherToolTier(kind)
            local nodeTier = 0
            if kind == "Tree" then
                local tid = tostring(inst:GetAttribute("TreeId") or inst.Name)
                nodeTier = tonumber(gd.TreeTier and gd.TreeTier[tid]) or 1
            else
                local _, tier = oreDisplayName(inst)
                nodeTier = tier
            end
            local okCan, allowed = pcall(gd.CanGather, myTier, nodeTier)
            if okCan and allowed == false then
                local needToolTier = math.max(1, nodeTier - 1)
                local toolLabel = (kind == "Tree") and "Axe" or "Pickaxe"
                return false, ("Need Tier %d+ %s (now Tier %d)"):format(needToolTier, toolLabel, myTier)
            end
            return true, nil
        end
        return true, nil
    end

    local function setGatherStealth(on)
        if EldforgeHub.isGroundedMovement and EldforgeHub.isGroundedMovement() then on = false end
        if type(EldforgeHub.setPhysicsHold) == "function" then
            EldforgeHub.setPhysicsHold("Gather", on == true)
        end
        if type(EldforgeHub.setNoclipOwner) == "function" then
            EldforgeHub.setNoclipOwner("Gather", on == true)
        end
    end
    if type(EldforgeHub.regCleanup) == "function" then
        EldforgeHub.regCleanup(function() setGatherStealth(false) end)
    end

    local function findAggressiveHiveBees()
        local out = {}
        local hrp = getHRP()
        local myPos = hrp and hrp.Position
        local myUid = LocalPlayer and LocalPlayer.UserId
        if not myPos then return out end

        for _, m in ipairs(getAllMobs(140)) do
            local mt = tostring(m:GetAttribute("MobType") or m:GetAttribute("NPCType") or ""):lower()
            if mt == "bee" or m.Name:lower():find("^bee_") then
                local owner = m:GetAttribute("BeeOwner")
                local p = getModelPos(m)
                if p and ((myUid and owner == myUid) or (p - myPos).Magnitude <= 75) then
                    table.insert(out, { mob = m, dist = (p - myPos).Magnitude })
                end
            end
        end
        table.sort(out, function(a, b) return a.dist < b.dist end)
        return out
    end

    local function clearHiveBeesIfAny(waitSpawnSecs)
        if (waitSpawnSecs or 0) > 0 then
            local tWait = os.clock()
            while isAliveEpoch() and S.gather.enabled and not EldforgeHub.Combat.playerGuardPaused and (os.clock() - tWait) < waitSpawnSecs do
                if #findAggressiveHiveBees() > 0 then break end
                task.wait(0.08)
            end
        end

        local startAt = os.clock()
        local killed = 0
        while isAliveEpoch() and S.gather.enabled and not EldforgeHub.Combat.playerGuardPaused and (os.clock() - startAt) < 16 do
            local list = findAggressiveHiveBees()
            local first = list[1]
            if not first then break end
            setGatherStealth(false)
            local bee = first.mob
            QS.gatherStatus = ("Killing Bee (%d left)"):format(#list)
            local beeStart = os.clock()
            while isAliveEpoch() and S.gather.enabled and not EldforgeHub.Combat.playerGuardPaused and isMobAlive(bee) and (os.clock() - beeStart) < 10 do
                if type(EldforgeHub.burstAttackTarget) == "function" then
                    EldforgeHub.burstAttackTarget(bee)
                elseif type(EldforgeHub.stepCombatAgainst) == "function" then
                    EldforgeHub.stepCombatAgainst(bee)
                end
                task.wait(0.12)
            end
            if not isMobAlive(bee) then
                killed = killed + 1
            end
        end
        if killed > 0 or (EldforgeHub.Combat and EldforgeHub.Combat.holdTarget ~= nil) then
            if not S.farm.enabled and not S.quests.autoStoryQuest and type(EldforgeHub.clearCombatHold) == "function" then
                EldforgeHub.clearCombatHold()
            end
        end
        return killed
    end

    local RESOURCE_ZONE_ANCHORS = {
        Oak = { Vector3.new(1704, -75, 136) },
        Pine = { Vector3.new(1304, -74, 237), Vector3.new(1103, 52, 623) },
        Elderwood = { Vector3.new(-750, 86, -400) },
        Ancient = { Vector3.new(-1291, 88, -1120) },
        Rock = { Vector3.new(1940, -72, 84) },
        ["Copper Ore"] = { Vector3.new(1807, -76, -447) },
        ["Iron Ore"] = { Vector3.new(1274, -70, -72) },
        ["Silver Ore"] = { Vector3.new(1462, -48, -224) },
        ["Mithril Ore"] = { Vector3.new(-240, 60, 1884) },
        ["Eldrite Ore"] = { Vector3.new(-1048, 84, -221) },
        Moss            = { Vector3.new(1768, -64, 324), Vector3.new(1367, -85, 104) },
        Cotton          = { Vector3.new(1450, -78, 70), Vector3.new(970, -88, 85) },
        Vitalcap        = { Vector3.new(1504, -81, -63), Vector3.new(1686, 54, 849) },
        Honeycomb       = { Vector3.new(1915, -83, 121), Vector3.new(1760, -81, -45) },
        Pineroot        = { Vector3.new(1007, 50, 667), Vector3.new(1640, 66, 998) },
        Glowcap         = { Vector3.new(1431, 52, -468), Vector3.new(1300, 15, -800) },
        Emberthorn      = { Vector3.new(-276, 92, 877), Vector3.new(-200, 80, 1300) },
    }
    local lastTierWarnAt = 0
    local gatherAnchorIdx = 0

    local function collectGatherTargets(ignoreScanRange)
        local myPos = getHRP() and getHRP().Position
        if not myPos then return {}, nil end
        local maxD = ignoreScanRange and math.huge or (tonumber(S.gather.scanRange) or 1500)
        local now = os.clock()
        local list = {}
        local skipReason = nil

        local function pushNode(inst, kind, pp, isHoldResource, priorityBonus)
            if (gatherBlacklist[inst] or 0) > now then return end
            local pos = getPromptWorldPos(pp, inst)
            if not pos then return end
            local d = (pos - myPos).Magnitude
            if d > maxD then return end

            local allowed, reason = canGatherNode(kind, inst)
            if not allowed then
                skipReason = skipReason or reason
                return
            end

            local score = d + (priorityBonus or 0)
            -- Strongly favor finishing clusters within 120 studs instead of cross-map ping-pong
            if d <= 120 then
                score = score - 90
            end
            -- Prefer partially damaged nodes so we finish them instead of abandoning
            local hp = tonumber(inst:GetAttribute("Health"))
            if isHoldResource and hp and hp > 0 and hp <= 25 then
                score = score - 25
            end
            table.insert(list, {
                inst = inst,
                kind = kind,
                pos = pos,
                dist = d,
                score = score,
                prompt = pp,
                isHold = isHoldResource,
            })
        end

        if S.gather.harvestEnabled and S.gather.relicsDrops then
            for _, folderName in ipairs({ "RelicSpawns", "RaidSatchelDrops" }) do
                local f = Workspace:FindFirstChild(folderName)
                if f then
                    for _, item in ipairs(f:GetChildren()) do
                        local pp = findPromptIn(item)
                        if (pp and pp.Enabled) or item:IsA("BasePart") then
                            pushNode(item, folderName, pp, false, -350)
                        end
                    end
                end
            end
        end

        if S.gather.harvestEnabled and S.gather.coinChests then
            local decor = Workspace:FindFirstChild("EldforgeAddonsDecor")
            local chests = decor and decor:FindFirstChild("GoblinCoinChests")
            if chests then
                local srvNow = Workspace:GetServerTimeNow()
                for _, ch in ipairs(chests:GetChildren()) do
                    local readyAt = tonumber(ch:GetAttribute("ChestReadyAt")) or 0
                    if readyAt <= srvNow then
                        local pp = findPromptIn(ch)
                        if pp and pp.Enabled then
                            pushNode(ch, "CoinChest", pp, false, -140)
                        end
                    end
                end
            end
        end

        if S.gather.harvestEnabled and S.gather.herbs then
            local hf = Workspace:FindFirstChild("HerbNodes")
            if hf then
                for _, node in ipairs(hf:GetChildren()) do
                    local pp = findPromptIn(node)
                    if pp and pp.Enabled then
                        pushNode(node, "Herb", pp, false, -45)
                    end
                end
            end
        end

        local spawners = Workspace:FindFirstChild("Spawners")
        local res = spawners and spawners:FindFirstChild("Resources")
        if res then
            if S.gather.mineEnabled then
                local ores = res:FindFirstChild("Ores")
                if ores then
                    for _, ore in ipairs(ores:GetChildren()) do
                        local hp = tonumber(ore:GetAttribute("Health"))
                        if not hp or hp > 0 then
                            local pp = findPromptIn(ore)
                            if pp and pp.Enabled then
                                pushNode(ore, "Ore", pp, true, -10)
                            end
                        end
                    end
                end
            end
            if S.gather.chopEnabled then
                local trees = res:FindFirstChild("Trees")
                if trees then
                    for _, tr in ipairs(trees:GetChildren()) do
                        local hp = tonumber(tr:GetAttribute("Health"))
                        if not hp or hp > 0 then
                            local pp = findPromptIn(tr)
                            if pp and pp.Enabled then
                                pushNode(tr, "Tree", pp, true, 0)
                            end
                        end
                    end
                end
            end
        end

        table.sort(list, function(a, b) return a.score < b.score end)
        return list, skipReason
    end

    local function getTreeGatherParts(target)
        if target._treeParts then return target._treeParts end
        local parts = {}
        if target.inst:IsA("BasePart") then parts[1] = target.inst end
        for _, part in ipairs(target.inst:GetDescendants()) do
            if part:IsA("BasePart") and part.CanCollide then parts[#parts + 1] = part end
        end
        target._treeParts = parts
        return parts
    end

    local function treeBodyPadding()
        local root = getHRP()
        local size = root and root.Size
        return size and math.max(2.25, math.max(size.X,size.Y,size.Z)*0.5+0.75) or 2.25
    end

    local function isTreeGatherPositionClear(target, position)
        local pad = treeBodyPadding()
        for _, part in ipairs(getTreeGatherParts(target)) do
            if part.Parent and part.CanCollide then
                local p = part.CFrame:PointToObjectSpace(position)
                local half = part.Size * 0.5
                if math.abs(p.X) <= half.X + pad and math.abs(p.Y) <= half.Y + pad and math.abs(p.Z) <= half.Z + pad then return false end
            end
        end
        return true
    end

    local function treeStandDistance(target, promptPos, direction, y, preferred)
        local intervals = {}
        local pad = treeBodyPadding()
        for _, part in ipairs(getTreeGatherParts(target)) do
            if part.Parent and part.CanCollide then
                local o = part.CFrame:PointToObjectSpace(Vector3.new(promptPos.X,y,promptPos.Z))
                local d = part.CFrame:VectorToObjectSpace(direction)
                local half = part.Size * 0.5
                local enter, leave, intersects = -math.huge, math.huge, true
                for _, axis in ipairs({"X","Y","Z"}) do
                    local extent = half[axis] + pad
                    if math.abs(d[axis]) < 1e-8 then
                        if math.abs(o[axis]) > extent then intersects = false; break end
                    else
                        local a,b = (-extent-o[axis])/d[axis], (extent-o[axis])/d[axis]
                        if a > b then a,b=b,a end
                        enter,leave = math.max(enter,a),math.min(leave,b)
                        if enter > leave then intersects = false; break end
                    end
                end
                if intersects and leave >= 0 then intervals[#intervals+1] = {enter,leave} end
            end
        end
        table.sort(intervals,function(a,b)return a[1]<b[1]end)
        local distance = preferred
        for _, interval in ipairs(intervals) do
            if distance >= interval[1]-1e-5 and distance <= interval[2]+1e-5 then distance = interval[2]+0.2 end
        end
        return distance
    end

    local function computeTreeGatherStandCF(target, promptPos, maxAct, preferred)
        local root = getHRP()
        local toward = root and Vector3.new(root.Position.X-promptPos.X,0,root.Position.Z-promptPos.Z) or Vector3.new(0,0,1)
        if toward.Magnitude < 0.05 then toward = Vector3.new(0,0,1) end
        toward = toward.Unit
        local cached = target._treeStandCF
        if cached and (cached.Position-promptPos).Magnitude <= maxAct-0.6 and isTreeGatherPositionClear(target,cached.Position) then
            local offset = cached.Position-promptPos
            if offset.X*toward.X+offset.Z*toward.Z > 0 then return cached end
        end
        local hum = type(EldforgeHub.getHum)=="function" and EldforgeHub.getHum() or nil
        local groundOffset = math.max(3,(hum and hum.HipHeight or 0)+(root and root.Size and root.Size.Y*0.5 or 1))
        local rp = RaycastParams.new()
        rp.FilterType = Enum.RaycastFilterType.Exclude
        rp.FilterDescendantsInstances = {getChar(),target.inst}
        rp.RespectCanCollide = true
        local function groundY(x,z)
            -- Never stand on the tree's own roots, branches or canopy.
            local hit = Workspace:Raycast(Vector3.new(x,promptPos.Y+12,z),Vector3.new(0,-1200,0),rp)
            if hit and hit.Normal.Y >= 0.45 then return hit.Position.Y+groundOffset end
            return nil
        end
        local best,bestScore
        for i=0,7 do
            local angle = i*math.pi/4
            local c,s = math.cos(angle),math.sin(angle)
            local dir = Vector3.new(toward.X*c-toward.Z*s,0,toward.X*s+toward.Z*c)
            local distance,y = preferred,nil
            for _=1,3 do
                y = groundY(promptPos.X+dir.X*distance,promptPos.Z+dir.Z*distance)
                if not y then break end
                local nextDistance = treeStandDistance(target,promptPos,dir,y,preferred)
                if math.abs(nextDistance-distance)<0.05 then distance=nextDistance;break end
                distance = nextDistance
            end
            if y then
                y = groundY(promptPos.X+dir.X*distance,promptPos.Z+dir.Z*distance)
                if y then
                    local position = Vector3.new(promptPos.X+dir.X*distance,y,promptPos.Z+dir.Z*distance)
                    if (position-promptPos).Magnitude <= maxAct-0.8 and isTreeGatherPositionClear(target,position) then
                        local score = root and (position-root.Position).Magnitude or distance
                        if not bestScore or score<bestScore then
                            best,bestScore = CFrame.lookAt(position,Vector3.new(promptPos.X,y,promptPos.Z)),score
                        end
                    end
                end
            end
        end
        target._treeStandCF = best
        return best
    end

    local function computeGatherStandCF(target)
        local grounded = EldforgeHub.isGroundedMovement and EldforgeHub.isGroundedMovement()
        local pp = target.prompt
        local maxAct = (pp and pp.MaxActivationDistance) or 8
        local safeDist = math.clamp(maxAct * 0.55, 2.2, 4.8)
        local p = getPromptWorldPos(pp,target.inst) or target.pos
        if target.kind=="Tree" and (grounded or not S.gather.stealthUnder) then
            return computeTreeGatherStandCF(target,p,maxAct,safeDist)
        end
        if S.gather.stealthUnder and not grounded then
            return CFrame.new(p.X, p.Y - math.min(4.2, safeDist), p.Z)
        end
        local hrp = getHRP()
        local dir = hrp and Vector3.new(hrp.Position.X - p.X, 0, hrp.Position.Z - p.Z) or Vector3.new(0, 0, 1)
        if dir.Magnitude < 0.05 then dir = Vector3.new(0, 0, 1) end
        dir = dir.Unit
        local standXZ = p + dir * safeDist
        local gy = findGroundY(standXZ.X, standXZ.Z, p.Y + 10)
        if math.abs(gy - p.Y) > 8 then
            gy = p.Y + 0.5
        end
        local standPos = Vector3.new(standXZ.X, gy, standXZ.Z)
        return CFrame.lookAt(standPos, Vector3.new(p.X, gy, p.Z))
    end
    EldforgeHub.computeGatherStandCF = computeGatherStandCF
    EldforgeHub.isTreeGatherPositionClear = isTreeGatherPositionClear

    spawnLoop("AutoGather", function()
        S.gather.enabled = (S.gather.mineEnabled == true) or (S.gather.chopEnabled == true) or (S.gather.harvestEnabled == true)
        if not S.gather.enabled or EldforgeHub.Combat.playerGuardPaused then
            setGatherStealth(false)
            QS.gatherStatus = S.gather.enabled and "Paused" or "Idle"
            task.wait(0.35)
            return
        end
        if not isLocalAlive() then
            setGatherStealth(false)
            QS.gatherStatus = "Dead / Respawning"
            task.wait(0.3)
            return
        end

        -- Kill any angry hive bees chasing us BEFORE chopping trees / mining / moving to next node
        if #findAggressiveHiveBees() > 0 then
            clearHiveBeesIfAny(0)
            task.wait(0.1)
            return
        end

        local nodes, skipReason = collectGatherTargets(false)
        if #nodes == 0 and not skipReason then
            -- Cross-map fallback: travel even > 1500 studs to reach filtered trees/ores (Pine, Mithril, Eldrite, etc.)
            nodes, skipReason = collectGatherTargets(true)
        end
        local target = nodes[1]
        if not target then
            setGatherStealth(false)
            if skipReason then
                QS.gatherStatus = "Waiting (" .. skipReason .. ")"
                if (os.clock() - lastTierWarnAt) >= 15 and skipReason:find("Need Tier", 1, true) then
                    lastTierWarnAt = os.clock()
                    notify("Auto Gather", skipReason, 4)
                end
                task.wait(0.6)
                return
            end

            -- StreamingEnabled fallback: move toward a known biome anchor matching selected tree/ore filters
            local anchors = {}
            if S.gather.chopEnabled and hasSelectedFilter(S.gather.treeTargets) then
                for cat, on in pairs(S.gather.treeTargets) do
                    if on and RESOURCE_ZONE_ANCHORS[cat] then
                        for _, pos in ipairs(RESOURCE_ZONE_ANCHORS[cat]) do table.insert(anchors, pos) end
                    end
                end
            end
            if S.gather.mineEnabled and hasSelectedFilter(S.gather.oreTargets) then
                for ore, on in pairs(S.gather.oreTargets) do
                    if on and RESOURCE_ZONE_ANCHORS[ore] then
                        for _, pos in ipairs(RESOURCE_ZONE_ANCHORS[ore]) do table.insert(anchors, pos) end
                    end
                end
            end
            if S.gather.harvestEnabled and S.gather.herbs and hasSelectedFilter(S.gather.herbTargets) then
                for herb, on in pairs(S.gather.herbTargets) do
                    if on and RESOURCE_ZONE_ANCHORS[herb] then
                        for _, pos in ipairs(RESOURCE_ZONE_ANCHORS[herb]) do table.insert(anchors, pos) end
                    end
                end
            end
            if #anchors > 0 then
                gatherAnchorIdx = (gatherAnchorIdx % #anchors) + 1
                local anchorPos = anchors[gatherAnchorIdx]
                local hrpCur = getHRP()
                if hrpCur and (hrpCur.Position - anchorPos).Magnitude > 140 then
                    QS.gatherStatus = ("Traveling -> biome (%.0fm)"):format((hrpCur.Position - anchorPos).Magnitude)
                    local gy = findGroundY(anchorPos.X, anchorPos.Z, anchorPos.Y + 40)
                    moveToCFrame(CFrame.new(anchorPos.X, gy + 2, anchorPos.Z), not S.gather.glideNodes)
                    task.wait(0.4)
                    return
                end
            end

            QS.gatherStatus = "Scanning (no nodes)"
            task.wait(0.6)
            return
        end

        if not S.farm.enabled and not S.quests.autoStoryQuest and type(EldforgeHub.clearCombatHold) == "function" then
            EldforgeHub.clearCombatHold()
        end

        QS.gatherStatus = ("Moving -> %s (%.0fm)"):format(tostring(target.inst.Name), target.dist)
        local destCF = computeGatherStandCF(target)
        if not destCF then
            gatherBlacklist[target.inst] = os.clock()+20
            QS.gatherStatus = "No safe position outside tree"
            setGatherStealth(false)
            task.wait(0.2)
            return
        end
        local okMove = moveToCFrame(destCF, not S.gather.glideNodes)
        if not okMove or not S.gather.enabled or not target.inst.Parent then
            setGatherStealth(false)
            task.wait(0.15)
            return
        end

        local livePos = getPromptWorldPos(target.prompt, target.inst)
        local maxAct = (target.prompt and target.prompt.MaxActivationDistance) or 8
        local hrpNow = getHRP()
        local treeOutside = target.kind=="Tree" and (EldforgeHub.isGroundedMovement() or not S.gather.stealthUnder)
        if livePos and hrpNow and ((hrpNow.Position - livePos).Magnitude > (maxAct - 0.3)
            or (treeOutside and not isTreeGatherPositionClear(target,hrpNow.Position))) then
            -- Re-snap closer if target shifted slightly
            local retryCF = computeGatherStandCF(target)
            if retryCF then moveToCFrame(retryCF, not S.gather.glideNodes) end
            hrpNow = getHRP()
            livePos = getPromptWorldPos(target.prompt, target.inst)
            if not retryCF or (livePos and hrpNow and ((hrpNow.Position - livePos).Magnitude > maxAct
                or (treeOutside and not isTreeGatherPositionClear(target,hrpNow.Position)))) then
                gatherBlacklist[target.inst] = os.clock() + 15
                setGatherStealth(false)
                task.wait(0.1)
                return
            end
        end

        if S.gather.stealthUnder then
            setGatherStealth(true)
        else
            setGatherStealth(false)
        end

        if target.prompt and target.prompt.Parent and target.prompt.Enabled then
            local pp = target.prompt
            if target.isHold then
                local startHp = tonumber(target.inst:GetAttribute("Health")) or 20
                local lastHp = startHp
                local t0 = os.clock()
                local lastDropAt = t0
                pcall(function() pp:InputHoldBegin() end)
                while isAliveEpoch() and S.gather.enabled and not EldforgeHub.Combat.playerGuardPaused and target.inst.Parent do
                    local hpNow = tonumber(target.inst:GetAttribute("Health"))
                    local now = os.clock()
                    if hpNow and hpNow <= 0 then break end
                    if not pp.Enabled then break end
                    if hpNow and hpNow < lastHp then
                        lastHp = hpNow
                        lastDropAt = now
                    end
                    QS.gatherStatus = ("%s %s (%d HP)"):format(target.kind == "Ore" and "Mining" or "Chopping", target.inst.Name, math.ceil(hpNow or 0))
                    -- Stall guard: if node takes no damage for 4.2s, abort & blacklist
                    if (now - lastDropAt) > 4.2 or (now - t0) > 45 then
                        if lastHp >= startHp then
                            gatherBlacklist[target.inst] = now + 30
                        end
                        break
                    end
                    local hrp = getHRP()
                    local curPos = getPromptWorldPos(pp, target.inst) or target.pos
                    if hrp then
                        if S.gather.stealthUnder and not EldforgeHub.isGroundedMovement() then
                            hrp.AssemblyLinearVelocity = Vector3.zero
                            hrp.AssemblyAngularVelocity = Vector3.zero
                        end
                        if (hrp.Position - curPos).Magnitude > (maxAct - 0.6)
                            or (treeOutside and not isTreeGatherPositionClear(target,hrp.Position)) then
                            local recoveryCF = computeGatherStandCF(target)
                            if not recoveryCF then gatherBlacklist[target.inst]=now+20;break end
                            if treeOutside or EldforgeHub.isGroundedMovement() then
                                if not moveToCFrame(recoveryCF,not S.gather.glideNodes) then break end
                            else
                                hrp.CFrame = recoveryCF
                            end
                        end
                    end
                    task.wait(0.18)
                end
                pcall(function() pp:InputHoldEnd() end)
                local endHp = tonumber(target.inst:GetAttribute("Health"))
                if not target.inst.Parent or not pp.Enabled or (endHp and endHp < startHp) then
                    QS.nodesGathered = QS.nodesGathered + 1
                else
                    gatherBlacklist[target.inst] = os.clock() + 20
                end
            else
                QS.gatherStatus = ("Gathering %s"):format(target.inst.Name)
                local holdDur = math.min((pp.HoldDuration or 0.35) + 0.15, 3.0)
                triggerPrompt(pp, holdDur)
                task.wait(0.12)
                -- Verify collection; if prompt still enabled, try pure hold once
                if target.inst.Parent and pp.Parent and pp.Enabled then
                    pcall(function() pp:InputHoldBegin() end)
                    local t0 = os.clock()
                    while isAliveEpoch() and S.gather.enabled and target.inst.Parent and pp.Parent and pp.Enabled and (os.clock() - t0) < (holdDur + 0.4) do
                        if S.gather.stealthUnder then
                            local hrp = getHRP()
                            if hrp then
                                hrp.AssemblyLinearVelocity = Vector3.zero
                                hrp.AssemblyAngularVelocity = Vector3.zero
                            end
                        end
                        task.wait(0.1)
                    end
                    pcall(function() pp:InputHoldEnd() end)
                end
                local collected = (not target.inst.Parent)
                    or (not pp.Parent)
                    or (not pp.Enabled)
                    or (target.kind == "CoinChest" and (tonumber(target.inst:GetAttribute("ChestReadyAt")) or 0) > Workspace:GetServerTimeNow())
                if collected then
                    if target.kind == "CoinChest" then
                        QS.chestsLooted = QS.chestsLooted + 1
                    else
                        QS.nodesGathered = QS.nodesGathered + 1
                        local herbId = tostring(target.inst:GetAttribute("HerbId") or ""):lower()
                        if target.kind == "Herb" and (herbId == "honeycomb" or target.inst.Name:lower():find("honeycomb", 1, true)) then
                            setGatherStealth(false)
                            clearHiveBeesIfAny(0.9)
                        end
                    end
                else
                    gatherBlacklist[target.inst] = os.clock() + 20
                end
            end
        elseif target.inst:IsA("BasePart") and type(firetouchinterest) == "function" then
            local hrp = getHRP()
            if hrp then
                pcall(firetouchinterest, hrp, target.inst, 0)
                task.wait(0.05)
                pcall(firetouchinterest, hrp, target.inst, 1)
                QS.nodesGathered = QS.nodesGathered + 1
            end
        else
            gatherBlacklist[target.inst] = os.clock() + 15
        end

        setGatherStealth(false)
        task.wait(0.12)
    end)

    function EldforgeHub.collectAllReadyCoinChestsNow()
        local hrp = getHRP()
        if not hrp then return end
        local origCF = hrp.CFrame
        local decor = Workspace:FindFirstChild("EldforgeAddonsDecor")
        local chests = decor and decor:FindFirstChild("GoblinCoinChests")
        if not chests then
            notify("Coin Chests", "GoblinCoinChests folder not found", 3)
            return
        end
        local srvNow = Workspace:GetServerTimeNow()
        local count = 0
        for _, ch in ipairs(chests:GetChildren()) do
            if not isAliveEpoch() then break end
            local readyAt = tonumber(ch:GetAttribute("ChestReadyAt")) or 0
            local pp = findPromptIn(ch)
            if readyAt <= srvNow and pp and pp.Enabled then
                local pos = getPromptWorldPos(pp, ch)
                if pos then
                    local gy = findGroundY(pos.X, pos.Z, pos.Y + 8)
                    if math.abs(gy - pos.Y) > 8 then gy = pos.Y + 0.5 end
                    moveToCFrame(CFrame.new(pos.X, gy, pos.Z + 2), not S.ui.safeGlide)
                    task.wait(0.1)
                    triggerPrompt(pp, math.min((pp.HoldDuration or 0.5) + 0.15, 1.5))
                    count = count + 1
                    QS.chestsLooted = QS.chestsLooted + 1
                    task.wait(0.12)
                end
            end
        end
        moveToCFrame(origCF, not S.ui.safeGlide)
        notify("Coin Chests", ("Sweep finished: looted %d ready chests!"):format(count), 4)
    end
end

-- ============================================================================
-- FLUFFY HUB: ELDFORGE — 07 AUTO FISHING & WORLD TELEPORTS
-- ============================================================================
do
    local S              = EldforgeHub.S
    local ELD            = EldforgeHub.ELD
    local isAliveEpoch   = EldforgeHub.isAliveEpoch
    local regConn        = EldforgeHub.regConn
    local spawnLoop      = EldforgeHub.spawnLoop
    local getChar        = EldforgeHub.getChar
    local getHRP         = EldforgeHub.getHRP
    local getHum         = EldforgeHub.getHum
    local isLocalAlive   = EldforgeHub.isLocalAlive
    local getAddonRemote = EldforgeHub.getAddonRemote
    local findGroundY    = EldforgeHub.findGroundY
    local moveToCFrame   = EldforgeHub.moveToCFrame
    local moveToXZ       = EldforgeHub.moveToXZ
    local notify         = EldforgeHub.notify

    EldforgeHub.FishState = {
        catches      = 0,
        lastFishName = "None",
        isWaitingBite= false,
        status       = "Idle",
    }
    local FS = EldforgeHub.FishState

    local WATER_SPOTS = {
        ["Hearthvale Dock"] = Vector3.new(1948, 12, 34),
        ["Jade Lake"]       = Vector3.new(-575, 42, 930),
    }

    local function findNearestWaterSurface(originPos, maxRadius)
        if not originPos then return nil end
        local rp = RaycastParams.new()
        rp.FilterType = Enum.RaycastFilterType.Include
        rp.FilterDescendantsInstances = { Workspace.Terrain }
        rp.IgnoreWater = false

        local step = 8
        for r = 8, (maxRadius or 64), step do
            for a = 0, 7 do
                local ang = a * (math.pi / 4)
                local testXZ = originPos + Vector3.new(math.cos(ang) * r, 35, math.sin(ang) * r)
                local res = Workspace:Raycast(testXZ, Vector3.new(0, -120, 0), rp)
                if res and res.Material == Enum.Material.Water then
                    return res.Position
                end
            end
        end
        return nil
    end

    -- Track seen reel tokens so QteKit + FishingEvent listener never double-invoke
    local seenTokens = {}
    local fishEv = getAddonRemote("FishingEvent")
    if fishEv and fishEv:IsA("RemoteEvent") then
        regConn(fishEv.OnClientEvent:Connect(function(kind, payload)
            if not isAliveEpoch() then return end
            if kind == "Reel" and type(payload) == "table" and payload.Token then
                FS.isWaitingBite = false
                if S.fish.enabled and S.fish.autoReel and not seenTokens[payload.Token] then
                    seenTokens[payload.Token] = true
                    FS.status = "Reeling..."
                    local fishFn = getAddonRemote("Fishing")
                    if fishFn and fishFn:IsA("RemoteFunction") then
                        task.spawn(function()
                            task.wait(0.18)
                            local ok, res = pcall(function() return fishFn:InvokeServer("Reel", payload.Token, true) end)
                            if ok and type(res) == "table" and res.Caught then
                                FS.catches = FS.catches + 1
                                FS.lastFishName = tostring(res.Name or res.Kind or "Catch")
                                FS.status = "Caught " .. FS.lastFishName
                            else
                                FS.status = "Idle"
                            end
                        end)
                    end
                end
            end
        end))
    end

    spawnLoop("AutoFish", function()
        if not S.fish.enabled then
            FS.isWaitingBite = false
            FS.status = "Idle"
            task.wait(0.35)
            return
        end
        if not isLocalAlive() then task.wait(0.3); return end

        local fishFn = getAddonRemote("Fishing")
        if not fishFn or not fishFn:IsA("RemoteFunction") then
            FS.status = "No Fishing remote"
            task.wait(1)
            return
        end

        local hrp = getHRP()
        local char = getChar()
        local hum = getHum(char)
        if not hrp or not hum then task.wait(0.2); return end

        -- Ensure weapon tool isn't blocking rod toggle
        if S.fish.autoEquipRod and LocalPlayer:GetAttribute("RodOutK0212i") ~= true then
            if char:FindFirstChildOfClass("Tool") then
                pcall(hum.UnequipTools, hum)
                task.wait(0.15)
            end
            pcall(function() fishFn:InvokeServer("Rod", true) end)
            task.wait(0.25)
        end

        if S.fish.autoCast and not FS.isWaitingBite then
            local waterPos = findNearestWaterSurface(hrp.Position, 64)
            if not waterPos then
                local spotKey = S.fish.locationMode
                local targetSpot = WATER_SPOTS[spotKey] or WATER_SPOTS["Hearthvale Dock"]
                FS.status = "Traveling to water..."
                moveToCFrame(CFrame.new(targetSpot + Vector3.new(0, 4, 0)), not S.ui.safeGlide)
                task.wait(0.25)
                waterPos = findNearestWaterSurface(getHRP() and getHRP().Position or targetSpot, 64)
            end

            if waterPos then
                -- Face water & cast
                hrp = getHRP()
                if hrp then
                    local lookFlat = Vector3.new(waterPos.X, hrp.Position.Y, waterPos.Z)
                    if (lookFlat - hrp.Position).Magnitude > 1 then
                        hrp.CFrame = CFrame.lookAt(hrp.Position, lookFlat)
                    end
                end
                local okC, resC = pcall(function() return fishFn:InvokeServer("Cast", waterPos) end)
                if okC and type(resC) == "table" and resC.Ok then
                    FS.isWaitingBite = true
                    FS.status = "Waiting for bite..."
                    -- Safety timeout reset if bite packet missed
                    task.delay(14, function()
                        if isAliveEpoch() and FS.isWaitingBite then
                            FS.isWaitingBite = false
                        end
                    end)
                else
                    FS.status = (type(resC) == "table" and resC.Error) and tostring(resC.Error) or "Cast retry..."
                end
            else
                FS.status = "No water nearby"
            end
        end

        task.wait(0.6)
    end)

    -- ========================================================================
    -- WORLD NAVIGATION / TELEPORTS API (Zones, Landmarks, Services, Bosses, NPCs)
    -- ========================================================================
    function EldforgeHub.teleportToPlace(name)
        for _, z in ipairs(ELD.ZONES) do
            if z.name == name or z.display == name then
                moveToXZ(z.center.X, z.center.Z, not S.ui.safeGlide)
                notify("Teleport", "Arrived at Zone: " .. z.name, 2.5)
                return true
            end
        end
        for _, p in ipairs(ELD.PLACES) do
            if p.name == name then
                moveToXZ(p.x, p.z, not S.ui.safeGlide)
                notify("Teleport", "Arrived at " .. p.name, 2.5)
                return true
            end
        end
        for _, sv in ipairs(ELD.SERVICES) do
            if sv.name == name then
                moveToXZ(sv.x, sv.z, not S.ui.safeGlide)
                notify("Teleport", "Arrived at " .. sv.name, 2.5)
                return true
            end
        end
        for _, b in ipairs(ELD.BOSSES) do
            if b.name == name or b.id == name then
                moveToXZ(b.x, b.z, not S.ui.safeGlide)
                notify("Teleport", "Arrived at Boss: " .. b.name, 2.5)
                return true
            end
        end
        return false
    end

    function EldforgeHub.getNPCList()
        local out = {}
        local inter = Workspace:FindFirstChild("Interactive")
        local npcs = inter and inter:FindFirstChild("NPCs")
        if npcs then
            for _, npc in ipairs(npcs:GetChildren()) do
                table.insert(out, npc.Name)
            end
            table.sort(out)
        end
        return out
    end

    function EldforgeHub.teleportToNPC(npcName)
        local inter = Workspace:FindFirstChild("Interactive")
        local npcs = inter and inter:FindFirstChild("NPCs")
        local npc = npcs and npcs:FindFirstChild(npcName)
        if npc then
            local ok, pv = pcall(function() return npc:GetPivot() end)
            if ok and pv then
                moveToCFrame(pv * CFrame.new(0, 0, -4.5), not S.ui.safeGlide)
                notify("NPC Teleport", "Moved to " .. npcName, 2.5)
                return true
            end
        end
        notify("NPC Teleport", "NPC not streamed/found: " .. tostring(npcName), 3)
        return false
    end
end

-- ============================================================================
-- FLUFFY HUB: ELDFORGE — 08 PLAYER MODS, AC SAFETY, GUARD & DRAWING ESP
-- ============================================================================
do
    local S              = EldforgeHub.S
    local ELD            = EldforgeHub.ELD
    local isAliveEpoch   = EldforgeHub.isAliveEpoch
    local regConn        = EldforgeHub.regConn
    local regCleanup     = EldforgeHub.regCleanup
    local spawnLoop      = EldforgeHub.spawnLoop
    local getChar        = EldforgeHub.getChar
    local getHRP         = EldforgeHub.getHRP
    local getHum         = EldforgeHub.getHum
    local getModelPos    = EldforgeHub.getModelPos
    local getMobHP       = EldforgeHub.getMobHP
    local isMobAlive     = EldforgeHub.isMobAlive
    local isBossModel    = EldforgeHub.isBossModel
    local getMobDisplayName = EldforgeHub.getMobDisplayName
    local getAllMobs      = EldforgeHub.getAllMobs
    local isLocalAlive   = EldforgeHub.isLocalAlive
    local moveToCFrame   = EldforgeHub.moveToCFrame
    local setPhysicsHold = EldforgeHub.setPhysicsHold
    local setNoclipOwner = EldforgeHub.setNoclipOwner
    local isMoveActive   = EldforgeHub.isMoveActive
    local notify         = EldforgeHub.notify

    -- ========================================================================
    -- 1. SCOPED CLIENT MOVEMENT REPORT GUARD + FALL EXEMPT CUSHION
    -- Keep the legacy public function name; never replace game.__namecall.
    -- ========================================================================
    -- Registered callbacks may inline skip/report helpers. Hooking named helpers alone
    -- does not prevent those callback bodies from pulling the root or sending reports.
    -- Only exact, observed local guard sources are managed; other game code is untouched.
    -- BEGIN MOVEMENT CALLBACK GUARD
    local callbackEntries, callbackLastScan = {}, -math.huge
    local callbackStats = { supported=false, ready=false, active=false, disabled=0, discovered=0, byScript={} }
    EldforgeHub.MovementCallbackStats = callbackStats
    local function restoreMovementCallbacks()
        for _, entry in ipairs(callbackEntries) do
            if entry.owned then
                local ok, err = pcall(function() entry.connection:Enable() end)
                if ok then entry.owned=false else callbackStats.lastError=tostring(err) end
            end
        end
        callbackStats.active, callbackStats.ready, callbackStats.disabled = false, false, 0
    end
    local function updateMovementCallbackGuard(forceScan)
        local active = isAliveEpoch() and type(_G.__BeverlyMovementReportState)=="function"
            and _G.__BeverlyMovementReportState() == true
        callbackStats.active = active
        callbackStats.supported = type(getconnections)=="function"
        if not callbackStats.supported then restoreMovementCallbacks(); return false end
        local now = os.clock()
        if forceScan or now-callbackLastScan>=2 then
            callbackLastScan = now
            callbackStats.scanComplete=true
            local seen = {}
            local prefix = "Players."..LocalPlayer.Name..".PlayerScripts.RojoClient."
            local sources = {
                [prefix.."StandStillK2511p"]="StandStillK2511p",
                [prefix.."DriftGuardK2511j"]="DriftGuardK2511j",
                [prefix.."MoveWatchK2611h"]="MoveWatchK2611h",
            }
            for _, signalName in ipairs({"PreSimulation","PostSimulation","Heartbeat","RenderStepped"}) do
                local ok, connections = pcall(function() return getconnections(RunService[signalName]) end)
                if not ok then
                    callbackStats.lastError=tostring(connections)
                    callbackStats.scanComplete=false
                else
                    for _, connection in ipairs(connections) do
                        local inspected, inspectionError = pcall(function()
                            local fn = connection.Function
                            if type(fn)~="function" then return end
                            local source = debug.info(fn,"s")
                            local guard = sources[source]
                            if not guard then return end
                            local existing
                            for _, entry in ipairs(callbackEntries) do
                                if entry.fn==fn and entry.signal==signalName then existing=entry;break end
                            end
                            if existing then
                                existing.connection=connection
                                seen[existing]=true
                            elseif type(connection.Enabled)=="boolean" then
                                local entry={connection=connection,fn=fn,signal=signalName,
                                    guard=guard,wasEnabled=connection.Enabled,owned=false}
                                callbackEntries[#callbackEntries+1]=entry
                                seen[entry]=true
                            end
                        end)
                        if not inspected then callbackStats.lastError=tostring(inspectionError);callbackStats.scanComplete=false end
                    end
                end
            end
            local retained = {}
            for _, entry in ipairs(callbackEntries) do
                if seen[entry] then retained[#retained+1]=entry
                elseif entry.owned then pcall(function() entry.connection:Enable() end) end
            end
            callbackEntries=retained
        end
        local disabled, discovered, byScript, allDisabled = 0, 0, {}, true
        for _, entry in ipairs(callbackEntries) do
            local ok, err = pcall(function()
                discovered=discovered+1
                if active and entry.wasEnabled then
                    if entry.connection.Enabled then
                        entry.owned=true
                        entry.connection:Disable()
                    end
                    if entry.connection.Enabled then allDisabled=false;return end
                    disabled=disabled+1
                    byScript[entry.guard]=(byScript[entry.guard] or 0)+1
                elseif not active and entry.owned then
                    entry.connection:Enable()
                    entry.owned=false
                end
            end)
            if not ok then allDisabled=false;callbackStats.lastError=tostring(err) end
        end
        callbackStats.disabled,callbackStats.discovered,callbackStats.byScript=disabled,discovered,byScript
        callbackStats.ready=active and callbackStats.scanComplete and allDisabled and (byScript.StandStillK2511p or 0)>0
            and (byScript.DriftGuardK2511j or 0)>0 and (byScript.MoveWatchK2611h or 0)>0
        callbackStats.lastUpdate=now
        local reportStats=_G.__BeverlyMovementReportStats
        if reportStats then reportStats.ready=callbackStats.ready end
        return callbackStats.ready
    end
    EldforgeHub.updateMovementCallbackGuard=updateMovementCallbackGuard
    regCleanup(restoreMovementCallbacks)
    -- END MOVEMENT CALLBACK GUARD

    local function ensureNamecallHook()
        _G.__BeverlyMovementReportState = function()
            if EldforgeHub.isGroundedMovement and EldforgeHub.isGroundedMovement() then
                local nativeStats = _G.__BeverlyMovementReportStats
                if nativeStats then nativeStats.scope = "grounded-native" end
                return false
            end
            local movement = EldforgeHub.Combat and EldforgeHub.Combat.movement
            local glide = type(EldforgeHub.isMoveActive)=="function" and EldforgeHub.isMoveActive() or false
            local flight = S.player.flyEnabled == true
            local farmWindow = movement and os.clock() < (movement.guardUntil or 0) or false
            local automatic = S.farm.movementGuard and (glide or flight or farmWindow)
            local stats = _G.__BeverlyMovementReportStats
            if stats then
                stats.scope = S.player.acReportGuard and "manual" or (automatic and (glide and "glide" or flight and "flight" or "farm-grace") or "inactive")
            end
            return isAliveEpoch() and (S.player.acReportGuard or automatic)
        end
        if type(filtergc) ~= "function" or type(hookfunction) ~= "function" or type(restorefunction) ~= "function" then return false end
        if _G.__BeverlyMovementReportHookVersion ~= 4 then
            for fn in pairs(_G.__BeverlyMovementReportHooks or {}) do pcall(restorefunction, fn) end
            _G.__BeverlyMovementReportHooks = {}
            if _G.__BeverlyMovementReportStats then _G.__BeverlyMovementReportStats.installed = {} end
            _G.__BeverlyMovementReportHookVersion = 4
        end
        _G.__BeverlyMovementReportHooks = _G.__BeverlyMovementReportHooks or {}
        _G.__BeverlyMovementReportStats = _G.__BeverlyMovementReportStats or { blocked = 0, byScript = {}, installed = {} }
        local hooks, stats = _G.__BeverlyMovementReportHooks, _G.__BeverlyMovementReportStats
        local prefix = "Players." .. LocalPlayer.Name .. ".PlayerScripts.RojoClient."
        for _, entry in ipairs({
            { "send", "MoveWatchK2611h", "report" },
            { "report", "StandStillK2511p", "report" },
            { "skipChar", "StandStillK2511p", "skip" },
            { "report", "WeaponFloatGuardK2511j", "weapon" },
            -- Verified DriftGuard paths: skip prevents the local velocity latch; reports are local-character scoped.
            { "skipChar", "DriftGuardK2511j", "character-skip" },
            { "report", "DriftGuardK2511j", "character-report" },
            { "reportStuck", "DriftGuardK2511j", "character-report" },
            { "reportGhost", "DriftGuardK2511j", "character-report" },
        }) do
            local name, guardName, mode = entry[1], entry[2], entry[3]
            local ok, err = pcall(function()
                for _, fn in ipairs(filtergc("function", { Name = name }, false)) do
                    if debug.info(fn, "s") == prefix .. guardName and not hooks[fn] then
                        local original
                        original = hookfunction(fn, function(...)
                            local state = _G.__BeverlyMovementReportState
                            local owner = mode == "weapon" and select(1, ...) or nil
                            local characterScoped = mode == "character-skip" or mode == "character-report"
                            local currentChar = LocalPlayer.Character
                            local ownCharacter = not characterScoped or (currentChar ~= nil and select(1, ...) == currentChar)
                            if type(state) == "function" and state() and ownCharacter and (mode ~= "weapon" or owner == LocalPlayer) then
                                stats.blocked = stats.blocked + 1
                                local key = guardName .. "/" .. name
                                stats.byScript[key] = (stats.byScript[key] or 0) + 1
                                if mode == "skip" or mode == "character-skip" then
                                    stats.pullChecksBypassed = (stats.pullChecksBypassed or 0) + 1
                                    return true
                                end
                                stats.reportsSuppressed = (stats.reportsSuppressed or 0) + 1
                                return nil
                            end
                            if type(original) == "function" then return original(...) end
                        end)
                        if type(original) ~= "function" then
                            if type(restorefunction) == "function" then pcall(restorefunction, fn) end
                            error("report hook did not return its original function")
                        end
                        hooks[fn] = guardName
                        hooks[original] = guardName .. "/original"
                        stats.installed[guardName] = true
                        stats.installed[guardName .. "/" .. name] = true
                    end
                end
            end)
            if not ok then stats.lastError = tostring(err) end
        end
        stats.advancedReady = stats.installed["DriftGuardK2511j/skipChar"] == true
            and stats.installed["DriftGuardK2511j/report"] == true
            and stats.installed["DriftGuardK2511j/reportStuck"] == true
            and stats.installed["DriftGuardK2511j/reportGhost"] == true
        stats.lastScan = os.clock()
        stats.ready = stats.installed["MoveWatchK2611h/send"] == true and stats.installed["StandStillK2511p/skipChar"] == true and stats.installed["DriftGuardK2511j/skipChar"] == true
        stats.closureReady = stats.ready
        if EldforgeHub.updateMovementCallbackGuard then stats.ready=EldforgeHub.updateMovementCallbackGuard() end
        EldforgeHub.MovementReportStats = stats
        return stats.ready
    end
    EldforgeHub.ensureNamecallHook = ensureNamecallHook

    -- Hookless physical landing cushion for No Fall Damage (sets PlatformStand 1 tick near ground so FallDamageClient skips drop)
    local fallExemptHum = nil
    local function releaseFallExemption()
        fallExemptHum = nil
        setPhysicsHold("Fall", false)
    end
    EldforgeHub.releaseFallExemption = releaseFallExemption
    regCleanup(releaseFallExemption)
    EldforgeHub.regConn(RunService.Heartbeat:Connect(function()
        -- The landing cushion owns only one heartbeat, never a grounded-state latch.
        if fallExemptHum then
            releaseFallExemption()
            return
        end
        if not isAliveEpoch() or EldforgeHub.isGroundedMovement() or not S.player.noFallDmg or S.player.flyEnabled then
            return
        end
        local char = getChar()
        local hrp = getHRP(char)
        local hum = getHum(char)
        if not hrp or not hum or hum.Health <= 0 or hum.PlatformStand or isMoveActive() then return end
        local vy = hrp.AssemblyLinearVelocity.Y
        if vy < -42 and hum.FloorMaterial == Enum.Material.Air then
            local rp = RaycastParams.new()
            rp.FilterType = Enum.RaycastFilterType.Exclude
            rp.FilterDescendantsInstances = { char }
            local hit = Workspace:Raycast(hrp.Position, Vector3.new(0, -10, 0), rp)
            if hit then
                fallExemptHum = hum
                setPhysicsHold("Fall", true)
                hrp.AssemblyLinearVelocity = Vector3.new(hrp.AssemblyLinearVelocity.X, -15, hrp.AssemblyLinearVelocity.Z)
            end
        end
    end))

    -- SNAPBACK PHYSICS BRIDGE: preserve the existing target path without the ground solver pushing it away.
    local function updateSnapbackPhysicsBridge()
        local combat=EldforgeHub.Combat
        local movement=combat and combat.movement
        local ownsTarget=combat and (combat.holdTarget~=nil or combat.holdCF~=nil or combat.retreatCF~=nil)
        local active=isAliveEpoch() and S.farm.movementGuard and isLocalAlive()
            and not (EldforgeHub.isGroundedMovement and EldforgeHub.isGroundedMovement())
            and (S.farm.enabled or S.quests.autoStoryQuest) and ownsTarget
            and not combat.playerGuardPaused and not S.player.flyEnabled
            and not isMoveActive() and not (movement and movement.blocked)
        -- Use the existing reference-counted ownership helpers; never touch another feature's owner.
        setPhysicsHold("SnapbackGuard",active==true)
        setNoclipOwner("SnapbackGuard",active==true)
        local stats=_G.__BeverlyMovementReportStats
        if stats then stats.physicsBridgeActive=active==true end
    end
    -- END SNAPBACK PHYSICS BRIDGE FUNCTION
    regConn(RunService.PreSimulation:Connect(updateSnapbackPhysicsBridge))
    regCleanup(function()
        setPhysicsHold("SnapbackGuard",false)
        setNoclipOwner("SnapbackGuard",false)
        if _G.__BeverlyMovementReportStats then _G.__BeverlyMovementReportStats.physicsBridgeActive=false end
    end)

    -- Pre-arm only the identified local guard closures. No CFrame/speed/target writer is changed.
    ensureNamecallHook()
    function EldforgeHub.getSnapbackGuardStatus()
        local stats=_G.__BeverlyMovementReportStats or {}
        local active=type(_G.__BeverlyMovementReportState)=="function" and _G.__BeverlyMovementReportState() or false
        return {version=_G.__BeverlyMovementReportHookVersion,ready=stats.ready==true,active=active,
            scope=stats.scope,installed=stats.installed,advancedReady=stats.advancedReady==true,physicsBridgeActive=stats.physicsBridgeActive==true,
            driftChecksBypassed=stats.byScript and stats.byScript["DriftGuardK2511j/skipChar"] or 0,
            pullChecksBypassed=stats.pullChecksBypassed or 0,
            reportsSuppressed=stats.reportsSuppressed or 0,lastError=stats.lastError,lastScan=stats.lastScan,
            callbacks=EldforgeHub.MovementCallbackStats,closureReady=stats.closureReady,
            flight=EldforgeHub.FlightMovementStatus,physicsPhase="PreSimulation"}
    end
    regConn(LocalPlayer.CharacterAdded:Connect(function()
        task.defer(function() if isAliveEpoch() then ensureNamecallHook() end end)
    end))
    local guardScripts = LocalPlayer:FindFirstChild("PlayerScripts")
    guardScripts = guardScripts and guardScripts:FindFirstChild("RojoClient")
    if guardScripts then
        regConn(guardScripts.ChildAdded:Connect(function(child)
            if child.Name=="MoveWatchK2611h" or child.Name=="StandStillK2511p" or child.Name=="WeaponFloatGuardK2511j" or child.Name=="DriftGuardK2511j" then
                task.defer(function() if isAliveEpoch() then ensureNamecallHook() end end)
            end
        end))
    end
    spawnLoop("SnapbackGuardRefresh",function()
        updateMovementCallbackGuard()
        -- No repeated GC scans once all known closures are installed.
        local stats=EldforgeHub.MovementReportStats
        local installed=stats and stats.installed or {}
        if not installed["MoveWatchK2611h/send"] or not installed["StandStillK2511p/skipChar"]
            or not installed["StandStillK2511p/report"] or not installed["WeaponFloatGuardK2511j/report"]
            or not installed["DriftGuardK2511j/skipChar"] or not installed["DriftGuardK2511j/report"]
            or not installed["DriftGuardK2511j/reportStuck"] or not installed["DriftGuardK2511j/reportGhost"] then
            ensureNamecallHook()
        end
        task.wait(2)
    end)

    -- ========================================================================
    -- 2. WALKSPEED, JUMPHEIGHT, FLIGHT, NOCLIP, STAMINA, NO DASH CD, ZOOM/FOV
    -- ========================================================================
    local function setCharNoclip(state)
        setNoclipOwner("Player", state)
    end
    regCleanup(function() setCharNoclip(false) end)

    local prevFlyOn = false
    local flightRoot, flightCommand, flightStartedAt = nil, nil, nil
    local flightStats = { active = false, corrections = 0, maxCorrection = 0, history = {} }
    EldforgeHub.FlightMovementStatus = flightStats
    local function stopFlightCleanly()
        local hrp = getHRP()
        setPhysicsHold("Fly", false)
        setNoclipOwner("Fly", false)
        flightRoot, flightCommand, flightStartedAt = nil, nil, nil
        flightStats.active = false
        if hrp then
            hrp.AssemblyLinearVelocity = Vector3.zero
            hrp.AssemblyAngularVelocity = Vector3.zero
        end
    end
    regCleanup(stopFlightCleanly)

    local origCamFov = Workspace.CurrentCamera and Workspace.CurrentCamera.FieldOfView or 70
    local origMaxZoom = LocalPlayer.CameraMaxZoomDistance or 40

    regCleanup(function()
        local cam = Workspace.CurrentCamera
        if cam then cam.FieldOfView = origCamFov end
        pcall(function() LocalPlayer.CameraMaxZoomDistance = origMaxZoom end)
        local hum = getHum()
        if hum then
            hum.WalkSpeed = 16
            hum.JumpHeight = 7.2
        end
    end)

    -- Lighting backup for FullBright
    local origLighting = {
        Brightness    = Lighting.Brightness,
        ClockTime     = Lighting.ClockTime,
        FogEnd        = Lighting.FogEnd,
        GlobalShadows = Lighting.GlobalShadows,
        Ambient       = Lighting.Ambient,
    }
    local function restoreLighting()
        for k, v in pairs(origLighting) do
            pcall(function() Lighting[k] = v end)
        end
    end
    regCleanup(restoreLighting)

    -- FLIGHT PHYSICS WRITER: one bounded CFrame step per simulation frame.
    -- No timed ground/state spoofing and no extra catch-up teleport after a correction.
    local function updateFlightMovement(dt)
        if EldforgeHub.isGroundedMovement and EldforgeHub.isGroundedMovement() then
            if prevFlyOn then prevFlyOn = false; stopFlightCleanly() end
            setCharNoclip(false)
            return
        end
        if not isAliveEpoch() then
            if prevFlyOn then prevFlyOn = false; stopFlightCleanly() end
            return
        end
        local char = getChar()
        local hum = getHum(char)
        local hrp = getHRP(char)
        local cam = Workspace.CurrentCamera
        if S.player.flyEnabled and hrp and hum and hum.Health > 0 and cam then
            if not prevFlyOn then
                EldforgeHub.cancelMove()
            end
            prevFlyOn = true
            releaseFallExemption()
            setPhysicsHold("Fly", true)
            setNoclipOwner("Fly", true)
            hrp.AssemblyLinearVelocity = Vector3.zero
            hrp.AssemblyAngularVelocity = Vector3.zero

            local dir = Vector3.zero
            if UserInputService:IsKeyDown(Enum.KeyCode.W) then dir = dir + cam.CFrame.LookVector end
            if UserInputService:IsKeyDown(Enum.KeyCode.S) then dir = dir - cam.CFrame.LookVector end
            if UserInputService:IsKeyDown(Enum.KeyCode.D) then dir = dir + cam.CFrame.RightVector end
            if UserInputService:IsKeyDown(Enum.KeyCode.A) then dir = dir - cam.CFrame.RightVector end
            if UserInputService:IsKeyDown(Enum.KeyCode.Space) or UserInputService:IsKeyDown(Enum.KeyCode.E) then
                dir = dir + Vector3.yAxis
            end
            if UserInputService:IsKeyDown(Enum.KeyCode.LeftControl) or UserInputService:IsKeyDown(Enum.KeyCode.Q) then
                dir = dir - Vector3.yAxis
            end

            local spd = math.clamp(tonumber(S.player.flySpeed) or 80, 15, 350)
            local stepDt = tonumber(dt) or 0
            if stepDt ~= stepDt then stepDt = 0 end
            stepDt = math.clamp(stepDt, 0, 0.06)
            if flightRoot ~= hrp then
                flightRoot, flightCommand, flightStartedAt = hrp, nil, os.clock()
            end
            if flightCommand then
                local displacement = (hrp.Position - flightCommand.Position).Magnitude
                if displacement > math.max(2, spd * stepDt * 1.5) then
                    flightStats.corrections = flightStats.corrections + 1
                    flightStats.maxCorrection = math.max(flightStats.maxCorrection, displacement)
                    table.insert(flightStats.history, { time = os.clock(), displacement = displacement })
                    if #flightStats.history > 16 then table.remove(flightStats.history, 1) end
                    flightStats.lastAction = "REBASE_CONTINUE"
                end
            end
            flightStats.active = true
            flightStats.airSeconds = os.clock() - flightStartedAt
            flightStats.speed = spd
            local stepPos = hrp.Position
            if dir.Magnitude > 0.05 then
                stepPos = stepPos + dir.Unit * (spd * stepDt)
            end
            local flatCam = cam.CFrame.LookVector
            local flatDir = Vector3.new(flatCam.X, 0, flatCam.Z)
            local lookGoal = (flatDir.Magnitude > 0.05) and (stepPos + flatDir) or (stepPos + Vector3.new(0, 0, -1))
            local flightGoal = CFrame.lookAt(stepPos, lookGoal)
            if EldforgeHub.applyMovementStep then
                flightCommand = EldforgeHub.applyMovementStep(hrp, flightGoal, stepDt, spd)
            else
                hrp.CFrame = flightGoal
                flightCommand = hrp.CFrame
            end
        else
            if prevFlyOn then
                prevFlyOn = false
                stopFlightCleanly()
            end
        end
        setCharNoclip(S.player.noclip == true)
    end
    -- END FLIGHT PHYSICS WRITER
    regConn(RunService.PreSimulation:Connect(updateFlightMovement))

    local BIND_PLAYER = "BeverlyEldforgePlayer_" .. tostring(EldforgeHub.Epoch)
    RunService:BindToRenderStep(BIND_PLAYER, Enum.RenderPriority.Character.Value + 1, function(dt)
        if not isAliveEpoch() then return end

        local char = getChar()
        local hum  = getHum(char)
        local hrp  = getHRP(char)
        local cam  = Workspace.CurrentCamera

        -- WalkSpeed / JumpHeight
        if hum and hum.Health > 0 then
            if S.player.wsEnabled and not EldforgeHub.isGroundedMovement() then
                hum.WalkSpeed = tonumber(S.player.walkSpeed) or 32
            end
            if S.player.jhEnabled and not EldforgeHub.isGroundedMovement() then
                hum.JumpHeight = tonumber(S.player.jumpHeight) or 14
            end
        end

        -- Infinite Stamina
        if S.player.infStamina and char then
            local maxS = tonumber(char:GetAttribute("MaxStamina")) or 100
            if (tonumber(char:GetAttribute("Stamina")) or 0) < maxS then
                pcall(function() char:SetAttribute("Stamina", maxS) end)
            end
        end

        -- No Dash Cooldown
        if S.player.noDashCd and char then
            local cds = ReplicatedStorage:FindFirstChild("GameData") and ReplicatedStorage.GameData:FindFirstChild("Cooldowns")
            local myCd = cds and cds:FindFirstChild(char.Name)
            if myCd then
                local dashNode = myCd:FindFirstChild("Dash")
                if dashNode then pcall(function() dashNode:Destroy() end) end
            end
        end

        -- Visuals: FOV, Zoom, FullBright, No Screen Shake
        if cam then
            if S.vis.fovEnabled then
                cam.FieldOfView = tonumber(S.vis.fov) or 80
            elseif S.vis.noShake then
                cam.FieldOfView = origCamFov
            end
        end
        if S.vis.infZoom then
            LocalPlayer.CameraMaxZoomDistance = 400
        end
        if S.vis.fullBright then
            Lighting.Brightness = 2.4
            Lighting.ClockTime = 14
            Lighting.FogEnd = 100000
            Lighting.GlobalShadows = false
            Lighting.Ambient = Color3.fromRGB(165, 165, 175)
        end
    end)

    regCleanup(function()
        pcall(function() RunService:UnbindFromRenderStep(BIND_PLAYER) end)
    end)

    function EldforgeHub.setFullBrightEnabled(on)
        S.vis.fullBright = on
        if not on then restoreLighting() end
    end

    -- ========================================================================
    -- 3. INSTANT PROMPTS, CLICK TP, DEATH TP BACK & ANTI-AFK
    -- ========================================================================
    local origPromptHolds = {}
    local function restorePrompts()
        for pp, orig in pairs(origPromptHolds) do
            if pp and pp.Parent then pcall(function() pp.HoldDuration = orig end) end
            origPromptHolds[pp] = nil
        end
    end
    regCleanup(restorePrompts)

    regConn(ProximityPromptService.PromptShown:Connect(function(pp)
        if not isAliveEpoch() or not S.player.instantPrompts then return end
        -- Leave Trees/Ores (math.huge hold mechanic) intact so gather mechanics work naturally
        if pp.HoldDuration > 15 then return end
        if origPromptHolds[pp] == nil then
            origPromptHolds[pp] = pp.HoldDuration
        end
        pcall(function() pp.HoldDuration = 0 end)
    end))

    -- Click TP (Ctrl + Left Click)
    regConn(UserInputService.InputBegan:Connect(function(inp, gp)
        if gp or not isAliveEpoch() then return end
        if S.player.clickTp and inp.UserInputType == Enum.UserInputType.MouseButton1 then
            if UserInputService:IsKeyDown(Enum.KeyCode.LeftControl) or UserInputService:IsKeyDown(Enum.KeyCode.RightControl) then
                local cam = Workspace.CurrentCamera
                local hrp = getHRP()
                if cam and hrp then
                    local mp = UserInputService:GetMouseLocation()
                    local ray = cam:ViewportPointToRay(mp.X, mp.Y)
                    local rp = RaycastParams.new()
                    rp.FilterType = Enum.RaycastFilterType.Exclude
                    rp.FilterDescendantsInstances = { getChar() }
                    local res = Workspace:Raycast(ray.Origin, ray.Direction * 1500, rp)
                    if res then
                        moveToCFrame(CFrame.new(res.Position + Vector3.new(0, 4, 0)), true)
                    end
                end
            end
        end
    end))

    -- TP Back On Death
    local lastDeathCF = nil
    local function hookCharDeath(char)
        if not char then return end
        local hum = char:WaitForChild("Humanoid", 5)
        if hum then
            regConn(hum.Died:Connect(function()
                if not isAliveEpoch() then return end
                local hrp = char:FindFirstChild("HumanoidRootPart")
                if hrp then lastDeathCF = hrp.CFrame end
            end))
        end
    end
    if LocalPlayer.Character then hookCharDeath(LocalPlayer.Character) end
    regConn(LocalPlayer.CharacterAdded:Connect(function(newChar)
        hookCharDeath(newChar)
        if isAliveEpoch() and S.player.tpBackOnDeath and lastDeathCF then
            local saved = lastDeathCF
            lastDeathCF = nil
            task.spawn(function()
                local hrp = newChar:WaitForChild("HumanoidRootPart", 8)
                task.wait(0.35)
                if hrp and isAliveEpoch() then
                    moveToCFrame(saved + Vector3.new(0, 3, 0), not S.ui.safeGlide)
                    notify("Death Return", "Returned to last location!", 3)
                end
            end)
        end
    end))

    -- Anti-AFK
    regConn(LocalPlayer.Idled:Connect(function()
        if not isAliveEpoch() or not S.player.antiAfk then return end
        pcall(function()
            local vu = game:GetService("VirtualUser")
            vu:CaptureController()
            vu:ClickButton2(Vector2.new())
        end)
    end))

    -- ========================================================================
    -- 4. STAFF DETECTOR, PLAYERGUARD & NEARBY RETREAT
    -- ========================================================================
    local alertedStaff = {}
    local function checkPlayerStaff(plr)
        if not plr or plr == LocalPlayer or alertedStaff[plr.UserId] then return false end
        local isStaff, reason = false, ""
        if ELD.ADMIN_IDS[plr.UserId] then
            isStaff = true; reason = "ADMINISTRATORS list"
        else
            local okR, rank = pcall(function() return plr:GetRankInGroup(ELD.GROUP_ID) end)
            if okR and type(rank) == "number" and rank >= 50 then
                isStaff = true; reason = "Group Rank " .. tostring(rank)
            else
                local okRole, role = pcall(function() return plr:GetRoleInGroup(ELD.GROUP_ID) end)
                if okRole and type(role) == "string" then
                    local low = role:lower()
                    for _, kw in ipairs({ "owner", "dev", "admin", "mod", "staff", "manager", "tester", "creator" }) do
                        if low:find(kw, 1, true) then
                            isStaff = true; reason = "Role: " .. role; break
                        end
                    end
                end
            end
        end
        if isStaff then
            alertedStaff[plr.UserId] = true
            notify("STAFF DETECTED", ("%s (@%s) · %s"):format(plr.DisplayName, plr.Name, reason), 8)
            if type(EldforgeHub.sendWebhook) == "function" and S.guard.webhookEvents.Staff then
                EldforgeHub.sendWebhook("Staff Detected", ("%s (@%s) joined server (%s)"):format(plr.DisplayName, plr.Name, reason), 16729156)
            end
            if S.guard.staffAction == "Server Hop" and type(EldforgeHub.hopServer) == "function" then
                EldforgeHub.hopServer()
            elseif S.guard.staffAction == "Sky Hide" then
                local hrp = getHRP()
                if hrp then moveToCFrame(hrp.CFrame + Vector3.new(0, 260, 0), true) end
            end
        end
        return isStaff
    end

    regConn(Players.PlayerAdded:Connect(function(plr)
        if isAliveEpoch() and S.guard.staffDetect then
            task.delay(0.5, function() checkPlayerStaff(plr) end)
        end
    end))

    spawnLoop("SafetyGuard", function()
        if not isAliveEpoch() then return end

        if S.guard.staffDetect then
            for _, plr in ipairs(Players:GetPlayers()) do
                checkPlayerStaff(plr)
            end
        end

        if isLocalAlive() and (S.guard.playerGuard or S.guard.nearbyRetreat) then
            local hrp = getHRP()
            local myPos = hrp and hrp.Position
            if myPos then
                local nearestPlrDist, nearestPlrName = math.huge, nil
                for _, plr in ipairs(Players:GetPlayers()) do
                    if plr ~= LocalPlayer and plr.Character then
                        local okFr, isFr = pcall(function() return LocalPlayer:IsFriendsWith(plr.UserId) end)
                        if not (okFr and isFr) then
                            local pPos = getModelPos(plr.Character)
                            if pPos then
                                local d = (pPos - myPos).Magnitude
                                if d < nearestPlrDist then
                                    nearestPlrDist = d
                                    nearestPlrName = plr.Name
                                end
                            end
                        end
                    end
                end

                if S.guard.playerGuard then
                    local gRange = tonumber(S.guard.guardRange) or 90
                    local shouldPause = nearestPlrDist <= gRange
                    if shouldPause ~= EldforgeHub.Combat.playerGuardPaused then
                        EldforgeHub.Combat.playerGuardPaused = shouldPause
                        notify("PlayerGuard", shouldPause and ("Paused farming (" .. tostring(nearestPlrName) .. " within " .. gRange .. "m)") or "Player left range — resuming!", 3)
                    end
                else
                    EldforgeHub.Combat.playerGuardPaused = false
                end

                if S.guard.nearbyRetreat and nearestPlrDist <= (tonumber(S.guard.retreatRange) or 60) then
                    local act = S.guard.retreatAction
                    if act == "Server Hop" and type(EldforgeHub.hopServer) == "function" then
                        EldforgeHub.hopServer()
                    elseif act == "Hearthvale Safe" then
                        EldforgeHub.teleportToPlace("Adventurers' Guild")
                    else
                        moveToCFrame(CFrame.new(myPos.X, myPos.Y + 240, myPos.Z), true)
                    end
                    task.wait(2.5)
                end
            end
        else
            EldforgeHub.Combat.playerGuardPaused = false
        end

        task.wait(0.45)
    end)

    -- ========================================================================
    -- 5. STREAMING-PROOF DRAWING ESP + PLAYER CHAMS
    -- ========================================================================
    local hasDrawing = (type(Drawing) == "table" or type(Drawing) == "function")
    local espPool = {} -- [key] = { box, name, hpBg, hpFill, tracer }
    local chamPool = {} -- [model] = Highlight

    local function newDrawingObj(kind, props)
        if not hasDrawing then return nil end
        local ok, obj = pcall(Drawing.new, kind)
        if not ok or not obj then return nil end
        for k, v in pairs(props) do
            pcall(function() obj[k] = v end)
        end
        return obj
    end

    local function getOrAllocSlot(key)
        if espPool[key] then return espPool[key] end
        local slot = {
            box    = newDrawingObj("Square", { Visible = false, Thickness = 1.4, Filled = false }),
            name   = newDrawingObj("Text",   { Visible = false, Center = true, Outline = true, Size = 13, Font = 2 }),
            hpBg   = newDrawingObj("Line",   { Visible = false, Thickness = 3, Color = Color3.new(0, 0, 0) }),
            hpFill = newDrawingObj("Line",   { Visible = false, Thickness = 2, Color = Color3.fromRGB(74, 222, 128) }),
            tracer = newDrawingObj("Line",   { Visible = false, Thickness = 1.2 }),
            active = false,
        }
        espPool[key] = slot
        return slot
    end

    local function hideAllESP()
        for _, slot in pairs(espPool) do
            if slot.box then slot.box.Visible = false end
            if slot.name then slot.name.Visible = false end
            if slot.hpBg then slot.hpBg.Visible = false end
            if slot.hpFill then slot.hpFill.Visible = false end
            if slot.tracer then slot.tracer.Visible = false end
        end
        for m, hl in pairs(chamPool) do
            pcall(function() hl:Destroy() end)
            chamPool[m] = nil
        end
    end

    regCleanup(function()
        for _, slot in pairs(espPool) do
            for _, obj in ipairs({ slot.box, slot.name, slot.hpBg, slot.hpFill, slot.tracer }) do
                if obj then pcall(function() obj:Remove() end) end
            end
        end
        table.clear(espPool)
        hideAllESP()
    end)

    local function drawEntitySlot(key, worldPos, labelText, col, hpFrac, modelForCham, dist)
        local cam = Workspace.CurrentCamera
        if not cam or not worldPos then return end
        local slot = getOrAllocSlot(key)
        local sp, onScr = cam:WorldToViewportPoint(worldPos + Vector3.new(0, 2, 0))
        local maxD = tonumber(S.esp.maxDist) or 1500
        if dist > maxD then return end

        -- Chams for players (cap active highlights cleanly at 25)
        if modelForCham and S.esp.chams then
            if not chamPool[modelForCham] or not chamPool[modelForCham].Parent then
                local chamCount = 0
                for _ in pairs(chamPool) do chamCount = chamCount + 1 end
                if chamCount < 25 then
                    local hl = Instance.new("Highlight")
                    hl.Name = "BeverlyCham"
                    hl.FillColor = col
                    hl.OutlineColor = Color3.new(1, 1, 1)
                    hl.FillTransparency = 0.72
                    hl.OutlineTransparency = 0.2
                    hl.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
                    hl.Parent = modelForCham
                    chamPool[modelForCham] = hl
                end
            end
        end

        if not onScr or sp.Z <= 0 then return end
        slot.active = true
        local scaleH = math.clamp(1600 / math.max(sp.Z, 4), 16, 110)
        local boxW = scaleH * 0.65

        if slot.box and S.esp.boxes then
            slot.box.Size = Vector2.new(boxW, scaleH)
            slot.box.Position = Vector2.new(sp.X - boxW * 0.5, sp.Y - scaleH * 0.4)
            slot.box.Color = col
            slot.box.Visible = true
        end

        if slot.name and S.esp.names then
            local dTxt = S.esp.distance and (" [" .. math.floor(dist) .. "m]") or ""
            slot.name.Text = labelText .. dTxt
            slot.name.Color = col
            slot.name.Position = Vector2.new(sp.X, sp.Y - scaleH * 0.4 - 16)
            slot.name.Visible = true
        end

        if hpFrac and S.esp.healthBar and slot.hpBg and slot.hpFill then
            local bx = sp.X - boxW * 0.5 - 5
            local topY = sp.Y - scaleH * 0.4
            local botY = topY + scaleH
            slot.hpBg.From = Vector2.new(bx, topY)
            slot.hpBg.To   = Vector2.new(bx, botY)
            slot.hpBg.Visible = true

            local f = math.clamp(hpFrac, 0, 1)
            slot.hpFill.From = Vector2.new(bx, botY)
            slot.hpFill.To   = Vector2.new(bx, botY - scaleH * f)
            slot.hpFill.Color = Color3.fromRGB(math.floor(255 * (1 - f)), math.floor(220 * f), 80)
            slot.hpFill.Visible = true
        end

        if slot.tracer and S.esp.tracers then
            slot.tracer.From = Vector2.new(cam.ViewportSize.X * 0.5, cam.ViewportSize.Y - 12)
            slot.tracer.To   = Vector2.new(sp.X, sp.Y)
            slot.tracer.Color = col
            slot.tracer.Visible = true
        end
    end

    local BIND_ESP = "BeverlyEldforgeESP_" .. tostring(EldforgeHub.Epoch)
    RunService:BindToRenderStep(BIND_ESP, Enum.RenderPriority.Last.Value, function()
        if not isAliveEpoch() then return end
        if not S.esp.enabled or not hasDrawing then
            hideAllESP()
            return
        end

        for _, slot in pairs(espPool) do
            slot.active = false
        end

        local myPos = getHRP() and getHRP().Position
        local cam = Workspace.CurrentCamera
        local refPos = myPos or (cam and cam.CFrame.Position) or Vector3.zero
        local srvNow = Workspace:GetServerTimeNow()

        -- 1. Players
        if S.esp.players then
            for _, plr in ipairs(Players:GetPlayers()) do
                if plr ~= LocalPlayer and plr.Character then
                    local pos = getModelPos(plr.Character)
                    if pos then
                        local dist = (pos - refPos).Magnitude
                        if dist <= 180 or S.esp.farPlayers then
                            local hum = plr.Character:FindFirstChildOfClass("Humanoid")
                            local frac = (hum and hum.MaxHealth > 0) and (hum.Health / hum.MaxHealth) or 1
                            drawEntitySlot("P_" .. plr.UserId, pos, plr.DisplayName, Color3.fromRGB(96, 165, 250), frac, plr.Character, dist)
                        end
                    end
                end
            end
        end

        -- 2. Mobs & Bosses
        if S.esp.mobs or S.esp.bosses then
            for _, mob in ipairs(getAllMobs(S.esp.maxDist)) do
                local boss = isBossModel(mob)
                if (boss and S.esp.bosses) or ((not boss) and S.esp.mobs) then
                    local pos = getModelPos(mob)
                    if pos then
                        local dist = (pos - refPos).Magnitude
                        local hp, maxHp = getMobHP(mob)
                        local frac = (maxHp > 0) and (hp / maxHp) or 1
                        local lv = mob:GetAttribute("MobLevel")
                        local lbl = (lv and ("Lv." .. tostring(lv) .. " ") or "") .. getMobDisplayName(mob)
                        local col = boss and Color3.fromRGB(251, 146, 60) or Color3.fromRGB(248, 113, 113)
                        drawEntitySlot("M_" .. mob:GetDebugId(), pos, lbl, col, frac, nil, dist)
                    end
                end
            end
        end

        -- 3. Coin Chests
        if S.esp.chests then
            local decor = Workspace:FindFirstChild("EldforgeAddonsDecor")
            local chests = decor and decor:FindFirstChild("GoblinCoinChests")
            if chests then
                for _, ch in ipairs(chests:GetChildren()) do
                    local pos = getModelPos(ch)
                    if pos then
                        local readyAt = tonumber(ch:GetAttribute("ChestReadyAt")) or 0
                        local rem = readyAt - srvNow
                        local txt = (rem <= 0) and "Coin Chest [READY]" or ("Coin Chest (" .. math.ceil(rem) .. "s)")
                        local col = (rem <= 0) and Color3.fromRGB(74, 222, 128) or Color3.fromRGB(161, 161, 170)
                        drawEntitySlot("C_" .. ch:GetDebugId(), pos, txt, col, nil, nil, (pos - refPos).Magnitude)
                    end
                end
            end
        end

        -- 4. Resources (Trees / Ores / Herbs)
        if S.esp.resources then
            local hf = Workspace:FindFirstChild("HerbNodes")
            if hf then
                for _, h in ipairs(hf:GetChildren()) do
                    local pos = getModelPos(h)
                    if pos then
                        drawEntitySlot("H_" .. h:GetDebugId(), pos, h.Name, Color3.fromRGB(52, 211, 153), nil, nil, (pos - refPos).Magnitude)
                    end
                end
            end
            local sp = Workspace:FindFirstChild("Spawners")
            local ores = sp and sp:FindFirstChild("Resources") and sp.Resources:FindFirstChild("Ores")
            if ores then
                for _, o in ipairs(ores:GetChildren()) do
                    local hp = tonumber(o:GetAttribute("Health"))
                    if (not hp or hp > 0) then
                        local pos = getModelPos(o)
                        if pos then
                            drawEntitySlot("O_" .. o:GetDebugId(), pos, o.Name, Color3.fromRGB(167, 139, 250), nil, nil, (pos - refPos).Magnitude)
                        end
                    end
                end
            end
        end

        -- 5. NPCs
        if S.esp.npcs then
            local inter = Workspace:FindFirstChild("Interactive")
            local npcs = inter and inter:FindFirstChild("NPCs")
            if npcs then
                for _, n in ipairs(npcs:GetChildren()) do
                    local pos = getModelPos(n)
                    if pos then
                        drawEntitySlot("N_" .. n:GetDebugId(), pos, n.Name, Color3.fromRGB(250, 204, 21), nil, nil, (pos - refPos).Magnitude)
                    end
                end
            end
        end

        -- Hide unused slots
        for _, slot in pairs(espPool) do
            if not slot.active then
                if slot.box then slot.box.Visible = false end
                if slot.name then slot.name.Visible = false end
                if slot.hpBg then slot.hpBg.Visible = false end
                if slot.hpFill then slot.hpFill.Visible = false end
                if slot.tracer then slot.tracer.Visible = false end
            end
        end
    end)

    regCleanup(function()
        pcall(function() RunService:UnbindFromRenderStep(BIND_ESP) end)
    end)

    function EldforgeHub.runFPSBoost()
        S.vis.fpsBoost = true
        pcall(function() Lighting.GlobalShadows = false end)
        for _, d in ipairs(Workspace:GetDescendants()) do
            if d:IsA("ParticleEmitter") or d:IsA("Trail") or d:IsA("Beam") then
                pcall(function() d.Enabled = false end)
            elseif d:IsA("Decal") or d:IsA("Texture") then
                pcall(function() d.Transparency = 1 end)
            end
        end
        notify("FPS Booster", "Disabled non-essential particles, trails & textures!", 3)
    end
end

-- ============================================================================
-- FLUFFY HUB: ELDFORGE — 09 SERVER HOP, WEBHOOK, CODES, RADAR HUD & UNLOAD
-- ============================================================================
do
    local S              = EldforgeHub.S
    local ELD            = EldforgeHub.ELD
    local isAliveEpoch   = EldforgeHub.isAliveEpoch
    local regConn        = EldforgeHub.regConn
    local regCleanup     = EldforgeHub.regCleanup
    local spawnLoop      = EldforgeHub.spawnLoop
    local getHRP         = EldforgeHub.getHRP
    local getModelPos    = EldforgeHub.getModelPos
    local isMobAlive     = EldforgeHub.isMobAlive
    local isBossModel    = EldforgeHub.isBossModel
    local getMobDisplayName = EldforgeHub.getMobDisplayName
    local getAllMobs      = EldforgeHub.getAllMobs
    local getAddonRemote = EldforgeHub.getAddonRemote
    local notify         = EldforgeHub.notify
    local cancelMove     = EldforgeHub.cancelMove

    -- ========================================================================
    -- 1. DISCORD WEBHOOK HELPER
    -- ========================================================================
    local httpRequest = request or http_request or (syn and syn.request) or (fluxus and fluxus.request)
    function EldforgeHub.sendWebhook(title, desc, colorDec)
        if not S.guard.webhookEnabled then return false end
        local url = tostring(S.guard.webhookUrl or "")
        if url == "" or not url:find("^https://discord") then return false end
        if type(httpRequest) ~= "function" then return false end

        local payload = HttpService:JSONEncode({
            username = "Fluffy Hub · Eldforge",
            embeds = {
                {
                    title       = tostring(title or "Event"),
                    description = tostring(desc or ""),
                    color       = tonumber(colorDec) or 10742325,
                    footer      = { text = ("Player: %s | Place: %s"):format(S.ui.hideName and "Hidden" or LocalPlayer.Name, tostring(game.PlaceId)) },
                    timestamp   = os.date("!%Y-%m-%dT%H:%M:%SZ"),
                }
            }
        })
        task.spawn(function()
            pcall(httpRequest, {
                Url     = url,
                Method  = "POST",
                Headers = { ["Content-Type"] = "application/json" },
                Body    = payload,
            })
        end)
        return true
    end

    -- ========================================================================
    -- 2. SERVER HOP & REJOIN
    -- ========================================================================
    function EldforgeHub.rejoinServer()
        notify("Server", "Rejoining current server...", 3)
        pcall(function()
            TeleportService:TeleportToPlaceInstance(game.PlaceId, game.JobId, LocalPlayer)
        end)
    end

    function EldforgeHub.hopServer()
        notify("Server Hop", "Searching for a public Eldforge server...", 3.5)
        task.spawn(function()
            local ok, raw = pcall(function()
                return game:HttpGet(("https://games.roblox.com/v1/games/%d/servers/Public?sortOrder=Asc&limit=100"):format(game.PlaceId))
            end)
            if ok and type(raw) == "string" then
                local okJ, data = pcall(HttpService.JSONDecode, HttpService, raw)
                if okJ and type(data) == "table" and type(data.data) == "table" then
                    local candidates = {}
                    for _, srv in ipairs(data.data) do
                        if type(srv) == "table" and srv.id and srv.id ~= game.JobId then
                            if (tonumber(srv.playing) or 0) < (tonumber(srv.maxPlayers) or 999) then
                                table.insert(candidates, srv.id)
                            end
                        end
                    end
                    if #candidates > 0 then
                        local pick = candidates[math.random(1, #candidates)]
                        notify("Server Hop", ("Joining server (%d options found)..."):format(#candidates), 3)
                        pcall(function()
                            TeleportService:TeleportToPlaceInstance(game.PlaceId, pick, LocalPlayer)
                        end)
                        return
                    end
                end
            end
            notify("Server Hop", "Fallback Teleporting to place...", 3)
            pcall(function() TeleportService:Teleport(game.PlaceId, LocalPlayer) end)
        end)
    end

    -- ========================================================================
    -- 3. PROMO CODE REDEEMER
    -- ========================================================================
    EldforgeHub.KNOWN_CODES = { "RELEASE", "SORRYFORBUG" }

    function EldforgeHub.redeemCode(codeStr)
        local c = tostring(codeStr or ""):gsub("^%s+", ""):gsub("%s+$", "")
        if c == "" then return false end
        local rem = getAddonRemote("RedeemCode")
        if not rem or not rem:IsA("RemoteFunction") then
            notify("Redeem Code", "RedeemCode remote unavailable", 3)
            return false
        end
        local ok, res = pcall(function() return rem:InvokeServer(c) end)
        local msg = (type(res) == "table" and (res.Message or res.Error or res.Msg)) or tostring(res)
        notify("Code: " .. c, ok and msg or "Invoke failed", 4)
        return ok
    end

    function EldforgeHub.redeemAllKnownCodes()
        for _, c in ipairs(EldforgeHub.KNOWN_CODES) do
            EldforgeHub.redeemCode(c)
            task.wait(0.35)
        end
    end

    -- ========================================================================
    -- 4. BOSS & RARE DROP NOTIFIER
    -- ========================================================================
    do
        local mobs = Workspace:FindFirstChild("Mobs")
        if mobs then
            regConn(mobs.ChildAdded:Connect(function(m)
                if not isAliveEpoch() or not S.esp.bossNotifier then return end
                task.delay(0.25, function()
                    if not isAliveEpoch() or not m.Parent then return end
                    if isBossModel(m) and isMobAlive(m) then
                        local nm = getMobDisplayName(m)
                        local lv = m:GetAttribute("MobLevel") or "?"
                        notify("Boss Spawned", ("%s (Lv.%s) has appeared!"):format(nm, tostring(lv)), 5)
                        if S.guard.webhookEvents.Boss then
                            EldforgeHub.sendWebhook("Boss Spawned", ("%s (Lv.%s) spawned in world!"):format(nm, tostring(lv)), 16492075)
                        end
                    end
                end)
            end))
        end

        for _, dropFolderName in ipairs({ "RelicSpawns", "RaidSatchelDrops" }) do
            local f = Workspace:FindFirstChild(dropFolderName)
            if f then
                regConn(f.ChildAdded:Connect(function(ch)
                    if not isAliveEpoch() or not S.esp.bossNotifier then return end
                    notify("World Drop", ("%s spawned: %s"):format(dropFolderName, ch.Name), 4)
                    if S.guard.webhookEvents.Drop then
                        EldforgeHub.sendWebhook("Rare Drop Spawned", ("%s: %s"):format(dropFolderName, ch.Name), 5763719)
                    end
                end))
            end
        end
    end

    -- ========================================================================
    -- 5. FLOATING DRAGGABLE PLAYER RADAR HUD (BeverlyRadarGui)
    -- ========================================================================
    local radarGui, radarCanvas, radarCoordsLbl = nil, nil, nil
    local blipPool = {}

    local function ensureRadarHud()
        if radarGui and radarGui.Parent then return radarGui end
        local parent = pcall(function() return CoreGui.Name end) and CoreGui or LocalPlayer:WaitForChild("PlayerGui")
        local sg = Instance.new("ScreenGui")
        sg.Name = "BeverlyRadarGui"
        sg.ResetOnSpawn = false
        sg.IgnoreGuiInset = true
        sg.DisplayOrder = 40
        sg.Enabled = (S.esp.radarHud == true)
        sg:SetAttribute("FluffyHubOwner", "Eldforge")
        sg.Parent = parent

        local frame = Instance.new("Frame")
        frame.Name = "RadarCard"
        frame.Size = UDim2.fromOffset(186, 214)
        frame.Position = UDim2.new(1, -206, 0, 90)
        frame.BackgroundColor3 = Color3.fromRGB(16, 17, 21)
        frame.BackgroundTransparency = 0.08
        frame.BorderSizePixel = 0
        frame.Parent = sg
        Instance.new("UICorner", frame).CornerRadius = UDim.new(0, 8)
        Instance.new("UIStroke", frame).Color = Color3.fromRGB(52, 56, 68)

        local header = Instance.new("Frame")
        header.Size = UDim2.new(1, 0, 0, 24)
        header.BackgroundColor3 = Color3.fromRGB(24, 26, 33)
        header.BorderSizePixel = 0
        header.Parent = frame
        Instance.new("UICorner", header).CornerRadius = UDim.new(0, 8)

        local title = Instance.new("TextLabel")
        title.Position = UDim2.fromOffset(8, 0)
        title.Size = UDim2.new(1, -16, 1, 0)
        title.BackgroundTransparency = 1
        title.Font = Enum.Font.GothamBold
        title.TextSize = 10
        title.TextColor3 = Color3.fromRGB(225, 228, 240)
        title.TextXAlignment = Enum.TextXAlignment.Left
        title.Text = "RADAR · PLAYERS & BOSSES"
        title.Parent = header

        -- Draggable radar frame
        do
            local drag, ds, sp = false, nil, nil
            regConn(header.InputBegan:Connect(function(inp)
                if inp.UserInputType == Enum.UserInputType.MouseButton1 then
                    drag = true; ds = inp.Position; sp = frame.Position
                end
            end))
            regConn(UserInputService.InputChanged:Connect(function(inp)
                if drag and inp.UserInputType == Enum.UserInputType.MouseMovement then
                    local d = inp.Position - ds
                    frame.Position = UDim2.new(sp.X.Scale, sp.X.Offset + d.X, sp.Y.Scale, sp.Y.Offset + d.Y)
                end
            end))
            regConn(UserInputService.InputEnded:Connect(function(inp)
                if inp.UserInputType == Enum.UserInputType.MouseButton1 then drag = false end
            end))
        end

        radarCanvas = Instance.new("Frame")
        radarCanvas.Position = UDim2.fromOffset(8, 28)
        radarCanvas.Size = UDim2.fromOffset(170, 162)
        radarCanvas.BackgroundColor3 = Color3.fromRGB(11, 12, 16)
        radarCanvas.BorderSizePixel = 0
        radarCanvas.ClipsDescendants = true
        radarCanvas.Parent = frame
        Instance.new("UICorner", radarCanvas).CornerRadius = UDim.new(0, 6)
        local ring = Instance.new("UIStroke", radarCanvas)
        ring.Color = Color3.fromRGB(40, 44, 54)

        local centerDot = Instance.new("Frame")
        centerDot.AnchorPoint = Vector2.new(0.5, 0.5)
        centerDot.Position = UDim2.fromScale(0.5, 0.5)
        centerDot.Size = UDim2.fromOffset(7, 7)
        centerDot.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
        centerDot.BorderSizePixel = 0
        centerDot.ZIndex = 5
        centerDot.Parent = radarCanvas
        Instance.new("UICorner", centerDot).CornerRadius = UDim.new(1, 0)

        radarCoordsLbl = Instance.new("TextLabel")
        radarCoordsLbl.Position = UDim2.fromOffset(8, 192)
        radarCoordsLbl.Size = UDim2.new(1, -16, 0, 18)
        radarCoordsLbl.BackgroundTransparency = 1
        radarCoordsLbl.Font = Enum.Font.Code
        radarCoordsLbl.TextSize = 10
        radarCoordsLbl.TextColor3 = Color3.fromRGB(160, 168, 182)
        radarCoordsLbl.Text = "X:0 Y:0 Z:0"
        radarCoordsLbl.Parent = frame

        for i = 1, 36 do
            local dot = Instance.new("Frame")
            dot.AnchorPoint = Vector2.new(0.5, 0.5)
            dot.Size = UDim2.fromOffset(6, 6)
            dot.BorderSizePixel = 0
            dot.Visible = false
            dot.ZIndex = 3
            dot.Parent = radarCanvas
            Instance.new("UICorner", dot).CornerRadius = UDim.new(1, 0)
            blipPool[i] = dot
        end

        radarGui = sg
        return sg
    end
    regCleanup(function()
        if radarGui then pcall(function() radarGui:Destroy() end) end
    end)

    spawnLoop("RadarHudLoop", function()
        if not S.esp.radarHud then
            if radarGui then radarGui.Enabled = false end
            task.wait(0.3)
            return
        end
        local sg = ensureRadarHud()
        sg.Enabled = true
        local hrp = getHRP()
        local cam = Workspace.CurrentCamera
        if not hrp then task.wait(0.2); return end

        local myPos = hrp.Position
        if radarCoordsLbl then
            local z = tostring(LocalPlayer:GetAttribute("CurrentZone") or "?")
            radarCoordsLbl.Text = ("%s · %d,%d,%d"):format(z, math.floor(myPos.X), math.floor(myPos.Y), math.floor(myPos.Z))
        end

        local look = cam and cam.CFrame.LookVector or hrp.CFrame.LookVector
        local yaw = math.atan2(look.X, look.Z)
        local cosY, sinY = math.cos(yaw), math.sin(yaw)
        local range = math.clamp(tonumber(S.esp.radarRange) or 600, 100, 2500)

        local idx = 0
        local function plotPoint(worldPos, col, sz)
            if idx >= #blipPool then return end
            local dx = worldPos.X - myPos.X
            local dz = worldPos.Z - myPos.Z
            local rx = (-dx * cosY + dz * sinY) / range
            local ry = (-dx * sinY - dz * cosY) / range
            local ux = math.clamp(0.5 + rx * 0.45, 0.04, 0.96)
            local uy = math.clamp(0.5 - ry * 0.45, 0.04, 0.96)
            idx = idx + 1
            local b = blipPool[idx]
            b.BackgroundColor3 = col
            b.Size = UDim2.fromOffset(sz, sz)
            b.Position = UDim2.fromScale(ux, uy)
            b.Visible = true
        end

        for _, plr in ipairs(Players:GetPlayers()) do
            if plr ~= LocalPlayer and plr.Character then
                local p = getModelPos(plr.Character)
                if p then plotPoint(p, Color3.fromRGB(96, 165, 250), 7) end
            end
        end

        for _, mob in ipairs(getAllMobs(range)) do
            if isBossModel(mob) then
                local p = getModelPos(mob)
                if p then plotPoint(p, Color3.fromRGB(251, 146, 60), 8) end
            end
        end

        local decor = Workspace:FindFirstChild("EldforgeAddonsDecor")
        local chests = decor and decor:FindFirstChild("GoblinCoinChests")
        if chests then
            local srvNow = Workspace:GetServerTimeNow()
            for _, ch in ipairs(chests:GetChildren()) do
                if (tonumber(ch:GetAttribute("ChestReadyAt")) or 0) <= srvNow then
                    local p = getModelPos(ch)
                    if p and (p - myPos).Magnitude <= range then
                        plotPoint(p, Color3.fromRGB(74, 222, 128), 5)
                    end
                end
            end
        end

        for i = idx + 1, #blipPool do
            blipPool[i].Visible = false
        end
        task.wait(0.08)
    end)

    -- ========================================================================
    -- 6. CLEAN COMPLETE UNLOAD
    -- ========================================================================
    function EldforgeHub.Unload()
        if EldforgeHub.Unloaded then return end
        EldforgeHub.Unloaded = true
        cancelMove()
        if EldforgeHub.PE and type(EldforgeHub.PE.clearHitboxViz) == "function" then
            pcall(EldforgeHub.PE.clearHitboxViz)
        end

        for _, conn in ipairs(EldforgeHub.Connections) do
            pcall(function() conn:Disconnect() end)
        end
        table.clear(EldforgeHub.Connections)

        for _, th in ipairs(EldforgeHub.Threads) do
            pcall(task.cancel, th)
        end
        table.clear(EldforgeHub.Threads)

        for _, fn in ipairs(EldforgeHub.Cleanups) do
            pcall(fn)
        end
        table.clear(EldforgeHub.Cleanups)

        pcall(function()
            if EldforgeHub.Library and type(EldforgeHub.Library.Unload) == "function" then
                EldforgeHub.Library:Unload()
            end
        end)
    end
end

-- User-approved 256px UI copy; the original PNG remains in assets/fluffy-logo.png.
do
    local branding = {
        asset = "assets/fluffy-logo-ui.png",
        url = "https://raw.githubusercontent.com/bevankeren/eldforge/refs/heads/main/assets/fluffy-logo-ui.png",
        cache = "FluffyHubLogo-a15c144f340e.png",
        sha256 = "a15c144f340eba24df14393d3f1140db87ff19bd993e118a5974f3134a3d6e6d",
        bytes = 49117,
        state = "UNRESOLVED",
        revision = "native-logo-v2",
    }
    -- Keep the supplied design, pink color and dark background; no AI redrawing.
    EldforgeHub.Branding = branding

    local function validLogo(data)
        return type(data) == "string" and #data == branding.bytes
            and data:sub(1, 8) == "\137PNG\r\n\26\n"
    end

    function EldforgeHub.resolveBrandLogo()
        if branding.image then return branding.image end
        local register = getcustomasset or getsynasset
        if type(register) ~= "function" then
            branding.state = "UNSUPPORTED_CUSTOM_ASSETS"
            return nil
        end
        local function loadFile(path)
            if type(isfile) == "function" then
                local ok, exists = pcall(isfile, path)
                if not ok or not exists then return nil end
            elseif type(readfile) ~= "function" then return nil end
            if type(readfile) == "function" then
                local readOK, data = pcall(readfile, path)
                if not readOK or not validLogo(data) then return nil end
            end
            local publishPath = path
            if path ~= branding.cache and type(readfile) == "function" and type(writefile) == "function" then
                local copied = pcall(function() writefile(branding.cache, readfile(path)) end)
                if copied then publishPath = branding.cache end
            end
            local registered, image = pcall(register, publishPath)
            if registered and type(image) == "string" and image ~= "" then
                branding.image, branding.state = image, "REGISTERED"
                branding.lastError = nil
                return image
            end
            branding.lastError = tostring(image)
            return nil
        end
        for _, path in ipairs({ branding.cache, branding.asset, "eldforge/" .. branding.asset }) do
            local image = loadFile(path)
            if image then return image end
        end
        if type(writefile) ~= "function" then
            branding.state = "MISSING_ASSET_FILESYSTEM"
            return nil
        end
        local ok, result = pcall(function()
            local url = branding.url .. "?v=a15c144f340e"
            local data
            local http = request or http_request or (syn and syn.request)
            if type(http) == "function" then
                local requested, response = pcall(http, { Url = url, Method = "GET" })
                if requested and type(response) == "table" and response.StatusCode == 200 and validLogo(response.Body) then
                    data = response.Body
                    branding.transport = "request"
                end
            end
            if not data then
                data = game:HttpGet(url)
                branding.transport = "HttpGet"
            end
            assert(validLogo(data), "Logo download did not return the expected UI PNG")
            -- Some custom-asset publishers reject nested paths. Publish a flat filename.
            writefile(branding.cache, data)
            return loadFile(branding.cache)
        end)
        if ok and result then return result end
        branding.state = "UNAVAILABLE"
        branding.lastError = ok and (branding.lastError or "Asset registration unavailable") or tostring(result)
        return nil -- Leave the library's default icon intact if an executor cannot load images.
    end

    function EldforgeHub.styleBrandLogoImages(image)
        local library = EldforgeHub.Library
        local gui = library and library.ScreenGui
        if not image or not gui then return end
        for _, object in ipairs(gui:GetDescendants()) do
            if (object:IsA("ImageLabel") or object:IsA("ImageButton")) and object.Image == image then
                -- The menu icon is normally theme-tinted; this artwork must remain pink.
                local registry = library.Registry and library.Registry[object]
                if type(registry) == "table" then registry.ImageColor3 = nil end
                object.ImageColor3 = Color3.new(1, 1, 1)
                object.ScaleType = Enum.ScaleType.Fit
                object:SetAttribute("FluffyBrandLogo", true)
            end
        end
        -- Older cached library builds can silently ignore WindowInfo.Icon. Mount a
        -- native ImageLabel in the real header instead of relying on icon parsing.
        local holder
        for _, object in ipairs(gui:GetDescendants()) do
            if object:IsA("TextLabel") and object.Text == "Fluffy Hub" then
                local parent = object.Parent
                for _ = 1, 4 do
                    if not parent then break end
                    local layout = parent:FindFirstChildOfClass("UIListLayout")
                    if layout and layout.FillDirection == Enum.FillDirection.Horizontal then holder = parent; break end
                    parent = parent.Parent
                end
                if holder then break end
            end
        end
        if not holder then branding.mountState = "HEADER_NOT_FOUND"; return end
        local logo = holder:FindFirstChild("FluffyBrandLogo")
        if not logo then
            logo = Instance.new("ImageLabel")
            logo.Name = "FluffyBrandLogo"
            logo.BackgroundTransparency = 1
            logo.Size = UDim2.fromOffset(30, 30)
            logo.LayoutOrder = -1
            logo.Parent = holder
        end
        logo.Image, logo.ImageColor3, logo.ScaleType = image, Color3.new(1, 1, 1), Enum.ScaleType.Fit
        logo:SetAttribute("FluffyBrandLogo", true)
        for _, object in ipairs(holder:GetChildren()) do
            if object ~= logo and (object:IsA("ImageLabel")
                or (object:IsA("TextLabel") and (object.Text == "F" or object.Text == "FH"))) then
                object.Visible = false
            end
        end
        branding.headerImage, branding.mountState, branding.state = logo, "MOUNTED", "LOADING"
        -- Desktop minimized handles use a TextButton, not ToggleButtonIcon.
        -- Keep its original click/drag behavior and replace only the text artwork.
        for _, object in ipairs(gui:GetDescendants()) do
            if object:IsA("TextLabel") and object.Text:find("Fluffy Hub", 1, true) == 1 and object.Parent:IsA("TextButton") then
                local button = object.Parent
                local menuLogo = button:FindFirstChild("FluffyBrandMenuLogo")
                if not menuLogo then
                    menuLogo = Instance.new("ImageLabel")
                    menuLogo.Name = "FluffyBrandMenuLogo"
                    menuLogo.BackgroundTransparency = 1
                    menuLogo.Size = UDim2.fromOffset(26, 26)
                    menuLogo.Parent = button
                end
                menuLogo.AnchorPoint = Vector2.new(0, 0.5)
                menuLogo.Position = UDim2.new(0, 12, 0.5, 0)
                menuLogo.Image, menuLogo.ImageColor3, menuLogo.ScaleType = image, Color3.new(1, 1, 1), Enum.ScaleType.Fit
                menuLogo:SetAttribute("FluffyBrandLogo", true)
                for _, label in ipairs(button:GetChildren()) do
                    if label:IsA("TextLabel") then
                        if label.Text:find("Fluffy Hub", 1, true) == 1 then label.Visible = true; label.TextTransparency = 0 end
                        if not label:GetAttribute("FluffyLogoTextOffsetApplied") then
                            label.Position = UDim2.new(label.Position.X.Scale, label.Position.X.Offset + 15,
                                label.Position.Y.Scale, label.Position.Y.Offset)
                            label:SetAttribute("FluffyLogoTextOffsetApplied", true)
                        end
                    end
                end
                branding.menuImage = menuLogo
            end
        end
        -- A registered URI is not proof that Roblox decoded and displayed it.
        if type(EldforgeHub.regConn) == "function" then
            local function loaded()
                if logo.IsLoaded then branding.state = "READY" end
            end
            if branding.watchedImage ~= logo then
                if branding.loadConnection then branding.loadConnection:Disconnect() end
                branding.watchedImage = logo
                branding.loadConnection = EldforgeHub.regConn(logo:GetPropertyChangedSignal("IsLoaded"):Connect(loaded))
                if task and type(task.delay) == "function" then
                    local timer = task.delay(8, function()
                        if type(EldforgeHub.isAliveEpoch) == "function" and not EldforgeHub.isAliveEpoch() then return end
                        if logo.Parent then
                            if logo.IsLoaded then
                                branding.state = "READY"
                            else
                                branding.state = "LOAD_FAILED"
                                if type(EldforgeHub.notify) == "function" then
                                    EldforgeHub.notify("Logo", "Executor belum berhasil memuat gambar logo.", 5)
                                end
                            end
                        end
                    end)
                    if type(EldforgeHub.Threads) == "table" then table.insert(EldforgeHub.Threads, timer) end
                end
            end
            loaded()
        end
    end
end

-- ============================================================================
-- FLUFFY HUB: ELDFORGE — 10 UI BUILDER (SAVEMANAGER & STATUS)
-- ============================================================================
do
    _G.__EldforgePreUIId = type(getthreadidentity) == "function" and getthreadidentity() or -1
    if type(setthreadidentity) == "function" then
        pcall(setthreadidentity, 8)
    end
    local okUI, errUI = xpcall(function()
    local Library     = EldforgeHub.Library
    local SaveManager = EldforgeHub.SaveManager
    local S           = EldforgeHub.S
    local ELD         = EldforgeHub.ELD
    local PE          = EldforgeHub.PE
    local THEMES      = EldforgeHub.THEMES
    local applyTheme  = EldforgeHub.applyTheme
    local isAliveEpoch= EldforgeHub.isAliveEpoch
    local spawnLoop   = EldforgeHub.spawnLoop
    local getPingSec  = EldforgeHub.getPingSec
    local getStatVal  = EldforgeHub.getStatVal
    local getEquippedToolInfo = EldforgeHub.getEquippedToolInfo
    local notify      = EldforgeHub.notify

    -- Track screen FPS smoothly for footer readout
    local curFps = 60
    if EldforgeHub.UIFpsConnection then EldforgeHub.UIFpsConnection:Disconnect() end
    EldforgeHub.UIFpsConnection = EldforgeHub.regConn(RunService.RenderStepped:Connect(function(dt)
        if dt > 0.001 then
            curFps = curFps * 0.9 + (1 / dt) * 0.1
        end
    end))

    local brandLogo = type(EldforgeHub.resolveBrandLogo) == "function" and EldforgeHub.resolveBrandLogo() or nil
    local Window = Library:CreateWindow({
        Title                  = "Fluffy Hub",
        Icon                   = brandLogo,
        IconSize               = UDim2.fromOffset(30, 30),
        Version                = "Eldforge",
        TabLayout              = "Side",
        Username               = true,
        AdaptiveColumns        = true,
        ScriptStatus           = true,
        ScriptHeartbeatTimeout = 12,
        GlobalSearch           = true,
        Badge                  = "v" .. S.version,
        FooterLeft             = "RightShift · Menu    Ctrl+K · Search",
        FooterRight            = "v" .. S.version,
        Size                   = UDim2.fromOffset(735, 485),
        SideTabsWidth          = 155,
        Center                 = true,
        AutoShow               = true,
        CornerRadius           = 10,
        ToggleButtonIcon       = brandLogo or "layout-grid",
        Resizable              = true,
        NotifySide             = S.ui.notifySide or "Right",
        ToggleKeybind          = Enum.KeyCode.RightShift,
    })
    EldforgeHub.Window = Window
    applyTheme(S.ui.theme)
    if type(EldforgeHub.styleBrandLogoImages) == "function" then
        EldforgeHub.styleBrandLogoImages(brandLogo)
    end
    if not brandLogo and EldforgeHub.Branding then
        notify("Logo", "Logo belum termuat: " .. tostring(EldforgeHub.Branding.state), 5)
    end

    if Library.ScreenGui then
        pcall(function() Library.ScreenGui:SetAttribute("FluffyHubOwner", "Eldforge") end)
    end
    pcall(function() Window:SetScriptStatus("Ready", "Eldforge") end)

    local origNameLabels = {}
    local function applyHideName(on)
        S.ui.hideName = on and true or false
        local gui = Library and Library.ScreenGui
        local pName = type(LocalPlayer.Name) == "string" and LocalPlayer.Name or ""
        local pDisp = type(LocalPlayer.DisplayName) == "string" and LocalPlayer.DisplayName or ""
        if (pName ~= "" or pDisp ~= "") and gui and type(gui.GetDescendants) == "function" then
            local ok, desc = pcall(gui.GetDescendants, gui)
            if ok and type(desc) == "table" and type(desc[1]) ~= "function" then
                for _, obj in ipairs(desc) do
                    if (type(obj) == "table" or type(obj) == "userdata") and type(obj.IsA) == "function" and obj:IsA("TextLabel") then
                        local txt = obj.Text
                        if type(txt) == "string" then
                            if origNameLabels[obj] == nil and (
                                (pDisp ~= "" and txt == pDisp)
                                or (pName ~= "" and (txt == pName or txt == ("@" .. pName) or (#pName >= 4 and txt:find(pName, 1, true))))
                            ) then
                                origNameLabels[obj] = txt
                            end
                            local orig = origNameLabels[obj]
                            if orig then
                                if S.ui.hideName then
                                    local masked = orig
                                    if pName ~= "" then
                                        local esc = pName:gsub("(%W)", "%%%1")
                                        masked = masked:gsub("@" .. esc, "@hidden")
                                        masked = masked:gsub(esc, "Hidden")
                                    end
                                    if pDisp ~= "" and pDisp ~= pName and masked == pDisp then
                                        masked = "Hidden"
                                    end
                                    obj.Text = masked
                                else
                                    obj.Text = orig
                                end
                            end
                        end
                    end
                end
            end
        end
    end

    -- Translate old toggle profiles into compact dropdowns. New-format values win.
    local legacyIds = {
        FarmOptions = { "FarmSkyHeal", "FarmBossRoute" },
        FarmActions = { "AutoAttackM1", "AutoHeavy", "AutoSkills", "AutoWeaponArt", "AutoRaceSkill", "AutoSpirit" },
        ParryAssists = { "ParryFaceAttacker", "ParryHitboxCheck", "AutoClash", "AutoQte" },
        ParryTargets = { "ParryIgnoreMobs", "ParryIgnorePlrs" },
        RecorderOptions = { "ParryLearnHits", "ParryLogHud", "ParryVerbose" },
        LockAssists = { "LockCamLock", "LockFaceTarget", "LockSkillAim" },
        LockFilters = { "LockLOS", "LockIgnFriends", "LockIgnGuild" },
        LockOverlays = { "LockHighlight", "LockReticle", "LockTracer", "LockFovCircle", "LockBanner" },
        GuildTasks = { "AutoGuildBoard", "AutoBossBounty" },
        HarvestTargets = { "GatherHerbs", "GatherChests", "GatherRelics" },
        GatherTravel = { "GatherGlide", "GatherStealth" },
        EspTargets = { "EspPlayers", "EspFarPlrs", "EspMobs", "EspBosses", "EspChests", "EspResources", "EspNPCs" },
        EspDetails = { "EspBoxes", "EspNames", "EspHP", "EspDist", "EspTracers", "EspChams" },
        WorldOverlays = { "BossNotifier", "RadarHud" },
        CameraOptions = { "FullBright", "NoShake", "FovEnabled", "InfZoom" },
        MovementOverrides = { "WsEnabled", "JhEnabled" },
        MovementExtras = { "Noclip", "InfStam", "NoDashCd", "InstPrompt", "ClickTp", "TpDeath" },
        PlayerProtection = { "NoFallDmg", "AntiAfk" },
    }
    local legacyBindings = {}
    local function migrateCompactConfig(decoded)
        if type(decoded) ~= "table" or type(decoded.objects) ~= "table" then return decoded end
        local present, merged = {}, {}
        for _, object in ipairs(decoded.objects) do present[object.idx] = true end
        for _, object in ipairs(decoded.objects) do
            local binding = legacyBindings[object.idx]
            if binding and object.type == "Toggle" and not present[binding.id] then
                local selected = merged[binding.id]
                if not selected then
                    selected = {}
                    for label, active in pairs(Library.Options[binding.id].Value) do selected[label] = active end
                    merged[binding.id] = selected
                end
                local active = object.value == true
                if binding.inverse then active = not active end
                selected[binding.label] = active or nil
            elseif object.idx == "SafeGlide" and not present.TravelStyle then
                table.insert(decoded.objects, { type = "Dropdown", idx = "TravelStyle", value = object.value and "Glide" or "Direct", multi = false })
                present.TravelStyle = true
            end
        end
        for id, selected in pairs(merged) do
            table.insert(decoded.objects, { type = "Dropdown", idx = id, value = selected, multi = true })
        end
        return decoded
    end
    -- END COMPACT CONFIG MIGRATION

    -- Compact multi-selects. BeverlyLIB expects an array for Default, a map for Value.
    local function bindFlags(box, id, text, state, entries, tooltip)
        local values, defaults = {}, {}
        for _, entry in ipairs(entries) do
            table.insert(values, entry[1])
            local enabled = state[entry[2]] == true
            if entry[3] then enabled = not enabled end
            if enabled then table.insert(defaults, entry[1]) end
        end
        local ready = false
        local option = box:AddDropdown(id, {
            Text = text, Values = values, Default = defaults, Multi = true, Tooltip = tooltip,
            Callback = function(selected)
                if not ready or type(selected) ~= "table" then return end
                for _, entry in ipairs(entries) do
                    local enabled = selected[entry[1]] == true
                    if entry[3] then enabled = not enabled end
                    if state[entry[2]] ~= enabled then
                        state[entry[2]] = enabled
                        if entry[4] then entry[4](enabled) end
                    end
                end
            end,
        })
        for index, oldId in ipairs(legacyIds[id] or {}) do
            legacyBindings[oldId] = { id = id, label = entries[index][1], inverse = entries[index][3] }
        end
        ready = true
        return option
    end

    local function bindMulti(box, id, text, tbl, key, keysOrder, tooltip)
        local entries = {}
        for _, keyName in ipairs(keysOrder) do table.insert(entries, { keyName, keyName }) end
        return bindFlags(box, id, text, tbl[key], entries, tooltip)
    end

    -- Categories matching Four Blues sleek organization
    local catCombat   = Window:AddCategory("Combat")
    local catWorld    = Window:AddCategory("World")
    local catPlayer   = Window:AddCategory("Player")
    local catSettings = Window:AddCategory("Settings")

    -- ========================================================================
    -- TAB 1: FARM (COMBAT -> FARM)
    -- ========================================================================
    local tabFarm = catCombat:AddTab("Farm", "sword", "Targets & attacks")
    local gbFarmMain   = tabFarm:AddLeftGroupbox("Farm")
    local gbFarmAction = tabFarm:AddRightGroupbox("Attacks")
    local gbBowBurst   = tabFarm:AddRightGroupbox("Bow & Burst")

    local tgFarm = gbFarmMain:AddToggle("FarmEnabled", {
        Text = "Auto Farm", Default = S.farm.enabled,
        Tooltip = "Farms mobs or bosses using selected mode & position",
        Callback = function(v)
            S.farm.enabled = v
            if v then EldforgeHub.resetCombatMovement() end
            if not v and not S.quests.autoStoryQuest then
                EldforgeHub.cancelMove()
                EldforgeHub.clearCombatHold()
            end
        end,
    })
    EldforgeHub.Toggles.FarmEnabled = tgFarm

    local ddFarmMode = gbFarmMain:AddDropdown("FarmMode", {
        Text = "Target",
        Default = S.farm.mode,
        Values = { "Nearest Mob", "Specific Mob", "Selected Zone", "Bosses Only", "Guild Hunt / Bounty" },
        Callback = function(v) S.farm.mode = v end,
    })

    local depSpecific = gbFarmMain:AddDependencyBox()
    depSpecific:SetupDependencies({ { ddFarmMode, "Specific Mob" } })
    depSpecific:AddDropdown("FarmSpecificMob", {
        Text = "Specific Mob",
        Default = S.farm.specificMob,
        Values = ELD.MOB_NAMES,
        Searchable = true,
        Callback = function(v) S.farm.specificMob = v end,
    })

    local zoneNames = {}
    for _, z in ipairs(ELD.ZONES) do table.insert(zoneNames, z.name) end
    local depZone = gbFarmMain:AddDependencyBox()
    depZone:SetupDependencies({ { ddFarmMode, "Selected Zone" } })
    depZone:AddDropdown("FarmSelectedZone", {
        Text = "Zone",
        Default = S.farm.selectedZone,
        Values = zoneNames,
        Callback = function(v) S.farm.selectedZone = v end,
    })

    local bossNameList = {}
    for _, b in ipairs(ELD.BOSSES) do table.insert(bossNameList, b.name) end
    local depBoss = gbFarmMain:AddDependencyBox()
    depBoss:SetupDependencies({ { ddFarmMode, "Bosses Only" } })
    bindMulti(depBoss, "FarmBossTargets", "Bosses", S.farm, "bossTargets", bossNameList, "Select bosses for Bosses Only (empty = all) and Boss route")

    gbFarmMain:AddDropdown("FarmPosMode", {
        Text = "Position",
        Default = S.farm.posMode,
        Values = { "Behind", "Above", "Below", "Stand Front" },
        Callback = function(v) S.farm.posMode = v end,
    })
    gbFarmMain:AddSlider("FarmDist", {
        Text = "Distance", Default = S.farm.dist, Min = 2, Max = 30, Rounding = 1, Suffix = " studs",
        Callback = function(v) S.farm.dist = v end,
    })

    bindFlags(gbFarmAction, "FarmOptions", "Options", S.farm, { { "Heal retreat", "skyHeal" }, { "Boss route", "bossRoute" } })

    local lblFarmStatus = gbFarmMain:AddLabel("Idle", true)

    -- Combat Rotation Right Box
    bindFlags(gbFarmAction, "FarmActions", "Attacks", S.farm, { { "Primary", "autoAttack" }, { "Heavy", "autoHeavy" }, { "Skills", "autoSkills" }, { "Weapon art", "autoWeaponArt" }, { "Race skill", "autoRaceSkill" }, { "Spirit", "autoSpirit" } })
    local tgFastM1 = gbFarmAction:AddToggle("FastM1", {
        Text = "Fast M1", Default = S.farm.fastM1,
        Tooltip = "Pulses melee/bow/staff attacks rapidly even manually",
        Callback = function(v)
            S.farm.fastM1 = v
            if v then EldforgeHub.resetCombatMovement() end
        end,
    })
    tgFastM1:AddKeyPicker("FastM1Key", { Default = "None", Mode = "Toggle", Text = "Fast M1", NoUI = false, Callback = function(v) tgFastM1:SetValue(v) end })
    local tgInstaKill = gbFarmAction:AddToggle("AutoInstaKill", {
        Text = "Auto Insta Kill", Default = S.farm.instaKill,
        Tooltip = "Waits for an observed knock/stun then recovery. One selected target; early-rise timing. Already-zero HP is skipped; retries only if HP becomes positive again. No global NPC wipe; credit unverified.",
        Callback = function(v)
            S.farm.instaKill = v
            if not v and type(EldforgeHub.resetInstaKillRecovery) == "function" then EldforgeHub.resetInstaKillRecovery() end
        end,
    })
    EldforgeHub.Toggles.AutoInstaKill = tgInstaKill
    gbFarmAction:AddSlider("InstaKillRange", {
        Text = "Insta kill range", Default = S.farm.instaKillRange, Min = 20, Max = 500, Rounding = 0, Suffix = " studs",
        Callback = function(v) S.farm.instaKillRange = v end,
    })
    local lblInstaKillStatus = gbFarmAction:AddLabel("IK: Off", true)
    gbFarmAction:AddButton({ Text = "Copy insta-kill log", Func = function()
        local report = EldforgeHub.getInstaKillReport()
        if type(setclipboard) == "function" then
            setclipboard(HttpService:JSONEncode(report))
            notify("Insta kill log", "Copied attempts/evidence; reward changes are not kill attribution", 5)
        else
            notify("Insta kill log", "Clipboard unavailable; report accessible through getInstaKillReport()", 5)
        end
    end })
    -- Bow & Burst Box
    gbBowBurst:AddSlider("BowChargeSec", {
        Text = "Bow charge", Default = S.farm.bowChargeSec, Min = 0.45, Max = 1.50, Rounding = 2, Suffix = "s",
        Tooltip = "Hold duration before firing (1.40s recommended for max charge damage)",
        Callback = function(v) S.farm.bowChargeSec = v end,
    })
    gbBowBurst:AddToggle("BowLongShot", {
        Text = "Long Shot (42m)", Default = S.farm.bowLongShot,
        Tooltip = "Keeps 42+ studs when using a bow for +15% Archer Long Shot passive damage",
        Callback = function(v) S.farm.bowLongShot = v end,
    })
    -- ========================================================================
    -- TAB 2: PARRY (COMBAT -> PARRY)
    -- ========================================================================
    local tabParry = catCombat:AddTab("Parry", "shield", "Defense & recording")
    local gbParryCore   = tabParry:AddLeftGroupbox("Defense")

    local tgParry = gbParryCore:AddToggle("ParryEnabled", {
        Text = "Auto Parry", Default = S.parry.enabled,
        Tooltip = "Automatically blocks, parries, or dodges incoming attacks",
        Callback = function(v) S.parry.enabled = v end,
    })
    tgParry:AddKeyPicker("ParryKey", { Default = "None", Mode = "Toggle", Text = "Auto Parry", Callback = function(v) tgParry:SetValue(v) end })

    gbParryCore:AddToggle("ParryVisualizer", {
        Text = "View Hitbox", Default = S.parry.visualizer,
        Tooltip = "Renders 3D attack hitboxes in real time (Red = inside, Green = safe)",
        Callback = function(v)
            S.parry.visualizer = v
            if not v and PE and type(PE.clearHitboxViz) == "function" then
                PE.clearHitboxViz()
            end
        end,
    })
    gbParryCore:AddDropdown("ParryMode", {
        Text = "Style", Default = S.parry.mode,
        Values = { "Block & Perfect", "Dodge Only" },
        Callback = function(v) S.parry.mode = v end,
    })
    gbParryCore:AddSlider("ParryRange", { Text = "Range", Default = S.parry.range, Min = 10, Max = 70, Rounding = 0, Suffix = " studs", Callback = function(v) S.parry.range = v end })
    gbParryCore:AddSlider("ParryTimingOffset", {
        Text = "Timing offset", Default = math.round((S.parry.timingOffset or 0) * 1000), Min = -250, Max = 250, Rounding = 0, Suffix = " ms",
        Tooltip = "Positive = parry later, Negative = parry earlier",
        Callback = function(v) S.parry.timingOffset = v / 1000 end,
    })
    gbParryCore:AddSlider("ParryLeadMs", { Text = "Lead window", Default = S.parry.leadMs, Min = 0, Max = 220, Rounding = 0, Suffix = " ms", Callback = function(v) S.parry.leadMs = v end })
    gbParryCore:AddSlider("ParryHoldMs", { Text = "Block hold", Default = S.parry.holdMs, Min = 60, Max = 350, Rounding = 0, Suffix = " ms", Callback = function(v) S.parry.holdMs = v end })
    gbParryCore:AddSlider("ParryHitboxPad", { Text = "Hitbox padding", Default = S.parry.hitboxPadding, Min = -2, Max = 10, Rounding = 1, Suffix = " st", Callback = function(v) S.parry.hitboxPadding = v end })
    bindFlags(gbParryCore, "ParryAssists", "Assists", S.parry, { { "Face attacker", "faceAttacker" }, { "Hitbox check", "hitboxCheck" }, { "Auto clash", "autoClash" }, { "Auto QTE", "autoQte" } })
    bindFlags(gbParryCore, "ParryTargets", "Targets", S.parry, { { "Mobs", "ignoreMobs", true }, { "Players", "ignorePlayers", true } })
    local gbRecorder = tabParry:AddRightGroupbox("Recorder")
    gbRecorder:AddToggle("ParryRecording", {Text="Record", Default=S.parry.recording, Callback=function(v) S.parry.recording=v end})
    bindFlags(gbRecorder, "RecorderOptions", "Options", S.parry, { { "Learn from hits", "learnFromHits" }, { "Show HUD", "logHud" }, { "Verbose logs", "verboseLog" } })
    gbRecorder:AddButton({Text="Clear recording",Func=function() table.clear(PE.records); PE.recordSeq=0 end})
    local lblRecorder=gbRecorder:AddLabel("Recorder starting",true)
    local lblParryStats = gbParryCore:AddLabel("No defenses yet", true)

    gbRecorder:AddButton({ Text = "Export recording", Func = function()
        local ok = PE.saveLogsToFile()
        if type(setclipboard) == "function" then pcall(setclipboard, PE.exportLogsJSON()) end
        notify("Recording", ok and "Saved; clipboard copy attempted." or "File save unavailable; clipboard copy attempted.", 3)
    end })
    gbRecorder:AddButton({ Text = "Reset samples", DoubleClick = true, Func = function() PE.resetCalibrations() end })

    -- ========================================================================
    -- TAB 3: LOCK-ON (COMBAT -> LOCK-ON)
    -- ========================================================================
    local tabLock = catCombat:AddTab("Lock-On", "crosshair", "Aim & tracking")
    local gbLockCore = tabLock:AddLeftGroupbox("Targeting")
    local gbLockVis  = tabLock:AddRightGroupbox("Display & filters")

    local tgLock = gbLockCore:AddToggle("LockEnabled", {
        Text = "Lock-On", Default = S.lockon.enabled,
        Callback = function(v)
            S.lockon.enabled = v
            if not v and EldforgeHub.LockState then EldforgeHub.LockState.target = nil end
        end,
    })
    EldforgeHub.Toggles.LockEnabled = tgLock
    tgLock:AddKeyPicker("LockKey", { Default = "None", Mode = "Toggle", Text = "Lock-On Toggle", Callback = function() EldforgeHub.toggleLockOnTarget() end })

    bindFlags(gbLockCore, "LockAssists", "Assists", S.lockon, { { "Camera lock", "camLock" }, { "Face target", "faceTarget" }, { "Skill aim", "skillAim" } })
    gbLockCore:AddDropdown("LockPool",     { Text = "Targets", Default = S.lockon.pool, Values = { "Mobs & Players", "Mobs Only", "Players Only", "Bosses Only" }, Callback = function(v) S.lockon.pool = v end })
    gbLockCore:AddDropdown("LockPriority", { Text = "Priority", Default = S.lockon.priority, Values = { "Cursor", "Distance", "Lowest HP" }, Callback = function(v) S.lockon.priority = v end })
    gbLockCore:AddSlider("LockMaxDist",    { Text = "Range", Default = S.lockon.maxDist, Min = 40, Max = 800, Rounding = 0, Suffix = " studs", Callback = function(v) S.lockon.maxDist = v end })
    gbLockCore:AddSlider("LockFovRadius",  { Text = "FOV radius", Default = S.lockon.fovRadius, Min = 40, Max = 600, Rounding = 0, Suffix = " px", Callback = function(v) S.lockon.fovRadius = v end })

    bindFlags(gbLockVis, "LockFilters", "Filters", S.lockon, { { "Line of sight", "losCheck" }, { "Ignore friends", "ignoreFriends" }, { "Ignore guild", "ignoreGuild" } })
    bindFlags(gbLockVis, "LockOverlays", "Overlay", S.lockon, { { "Highlight", "showHighlight" }, { "Reticle", "showReticle" }, { "Tracer", "showTracer" }, { "FOV circle", "showFov" }, { "HP banner", "showBanner" } })

    -- ========================================================================
    -- TAB 4: QUESTS & STORY PROGRESSION (WORLD -> QUESTS)
    -- ========================================================================
    local tabQuests = catWorld:AddTab("Quests", "scroll", "Story & guild")
    local gbStory = tabQuests:AddLeftGroupbox("Story")
    local gbGuild = tabQuests:AddLeftGroupbox("Guild")
    local gbProg  = tabQuests:AddRightGroupbox("Progression")

    gbStory:AddToggle("AutoStoryQuest", {
        Text = "Auto Quest", Default = S.quests.autoStoryQuest,
        Tooltip = "Runs quest objectives, combat and turn-in.",
        Callback = function(v)
            S.quests.autoStoryQuest = v
            if v then EldforgeHub.resetCombatMovement() end
            if not v and not S.farm.enabled then
                EldforgeHub.cancelMove()
                EldforgeHub.clearCombatHold()
            end
        end,
    })
    gbStory:AddDropdown("StoryMode", {
        Text = "Flow", Default = S.quests.storyMode,
        Values = { "Everything", "Story & Side Quests", "Tutorial Only", "Guild Hunts Only" },
        Callback = function(v) S.quests.storyMode = v end,
    })
    gbStory:AddToggle("FallbackGuild", {
        Text = "Guild Hunts While Level-Gated",
        Default = S.quests.fallbackGuildLvl,
        Callback = function(v) S.quests.fallbackGuildLvl = v end,
    })

    local storyOpts = EldforgeHub.getStoryQuestOptions()
    if #storyOpts == 0 then storyOpts = { "01. [Lv.1] SlimeI (SlimeI)" } end
    local selStoryOpt = storyOpts[1]
    gbStory:AddDropdown("SelectStoryQuest", {
        Text = "Quest", Default = selStoryOpt, Values = storyOpts, Searchable = true,
        Callback = function(v) selStoryOpt = v end,
    })
    gbStory:AddButton({ Text = "Accept quest", Func = function() task.spawn(EldforgeHub.acceptSpecificStoryQuest, selStoryOpt) end })
    gbStory:AddButton({ Text = "Advance tutorial", Func = function() task.spawn(EldforgeHub.completeTutorialStepNow) end })
    local lblStoryStatus = gbStory:AddLabel("Story: Idle | Done: 0/27", true)

    bindFlags(gbGuild, "GuildTasks", "Tasks", S.quests, { { "Hunts", "autoGuildBoard" }, { "Bounties", "autoBossBounty" } })
    gbGuild:AddDropdown("PreferHuntType",{ Text = "Hunts", Default = S.quests.preferHuntType, Values = { "All Available", "Non-Boss Only", "Boss Only" }, Callback = function(v) S.quests.preferHuntType = v end })
    local huntOpts = type(EldforgeHub.getGuildHuntOptions) == "function" and EldforgeHub.getGuildHuntOptions() or { "Auto (Easiest)" }
    if #huntOpts == 0 then huntOpts = { "Auto (Easiest)" } end
    local ddHuntTarget = gbGuild:AddDropdown("PreferHuntTarget", {
        Text = "Hunt quest", Default = S.quests.preferHuntTarget or "Auto (Easiest)", Values = huntOpts, Searchable = true,
        Callback = function(v) S.quests.preferHuntTarget = v or "Auto (Easiest)" end,
    })
    EldforgeHub.onGuildHuntOptions = function(newOpts)
        if ddHuntTarget and type(ddHuntTarget.SetValues) == "function" and type(newOpts) == "table" and #newOpts > 0 then
            ddHuntTarget:SetValues(newOpts)
        end
    end
    gbGuild:AddButton({ Text = "Refresh hunts", Func = function()
        local fresh = type(EldforgeHub.getGuildHuntOptions) == "function" and EldforgeHub.getGuildHuntOptions() or { "Auto (Easiest)" }
        if #fresh > 0 and ddHuntTarget then ddHuntTarget:SetValues(fresh) end
    end })
    local lblQuestStatus = gbGuild:AddLabel("Guild: ? | Hunt: None | Bounty: None", true)

    gbProg:AddToggle("AutoStats", { Text = "Auto Stats", Default = S.prog.autoStats, Callback = function(v) S.prog.autoStats = v end })
    gbProg:AddDropdown("StatPriority", { Text = "Build", Default = S.prog.statPriority, Values = { "Balanced", "Strength", "Stamina", "Intellect", "Agility", "Spirit" }, Callback = function(v) S.prog.statPriority = v end })
    gbProg:AddDivider()
    gbProg:AddToggle("AutoHealItem", { Text = "Auto Heal", Default = S.prog.autoHealItem, Callback = function(v) S.prog.autoHealItem = v end })

    -- ========================================================================
    -- TAB 5: GATHER & FISHING (WORLD -> GATHER)
    -- ========================================================================
    local function syncGatherToggle()
        S.gather.enabled = (S.gather.mineEnabled or S.gather.chopEnabled or S.gather.harvestEnabled) and true or false
        if not S.gather.enabled and not S.farm.enabled and not S.quests.autoStoryQuest then
            EldforgeHub.cancelMove()
        end
    end

    local tabGather = catWorld:AddTab("Gather & Fish", "pickaxe", "Resources & fishing")
    local gbMine    = tabGather:AddLeftGroupbox("Mining")
    local gbChop    = tabGather:AddLeftGroupbox("Woodcutting")
    local gbHarvest = tabGather:AddRightGroupbox("Harvest")
    local gbFish    = tabGather:AddRightGroupbox("Fishing")

    gbMine:AddToggle("MineEnabled", {
        Text = "Auto Mine", Default = S.gather.mineEnabled,
        Callback = function(v)
            S.gather.mineEnabled = v
            syncGatherToggle()
        end,
    })
    bindMulti(gbMine, "MineOres", "Ores", S.gather, "oreTargets", { "Rock", "Copper Ore", "Iron Ore", "Silver Ore", "Mithril Ore", "Eldrite Ore" }, "Leave empty to mine all ores")

    gbChop:AddToggle("ChopEnabled", {
        Text = "Auto Chop", Default = S.gather.chopEnabled,
        Callback = function(v)
            S.gather.chopEnabled = v
            syncGatherToggle()
        end,
    })
    bindMulti(gbChop, "ChopTrees", "Trees", S.gather, "treeTargets", { "Oak", "Pine", "Elderwood", "Ancient" }, "Leave empty to chop all trees")

    gbHarvest:AddToggle("HarvestEnabled", {
        Text = "Auto Harvest", Default = S.gather.harvestEnabled,
        Callback = function(v)
            S.gather.harvestEnabled = v
            syncGatherToggle()
        end,
    })
    bindFlags(gbHarvest, "HarvestTargets", "Collect", S.gather, { { "Herbs", "herbs" }, { "Coin chests", "coinChests" }, { "Relics & drops", "relicsDrops" } })
    bindMulti(gbHarvest, "HarvestHerbs", "Herbs", S.gather, "herbTargets", { "Moss", "Cotton", "Vitalcap", "Honeycomb", "Pineroot", "Glowcap", "Emberthorn" }, "Leave empty to harvest all herbs")
    bindFlags(gbHarvest, "GatherTravel", "Travel", S.gather, { { "Smooth glide", "glideNodes" }, { "Underground", "stealthUnder" } })
    gbHarvest:AddButton({ Text = "Collect ready chests", Func = function() task.spawn(EldforgeHub.collectAllReadyCoinChestsNow) end })
    local lblGatherStatus = gbHarvest:AddLabel("Gather: Idle | Nodes: 0 | Chests: 0", true)

    gbFish:AddToggle("AutoFish", { Text = "Auto Fish", Default = S.fish.enabled, Callback = function(v) S.fish.enabled = v end })
    gbFish:AddDropdown("FishSpot", { Text = "Water spot", Default = S.fish.locationMode, Values = { "Nearest Water", "Hearthvale Dock", "Jade Lake" }, Callback = function(v) S.fish.locationMode = v end })
    local lblFishStats = gbFish:AddLabel("Status: Idle | Catches: 0", true)

    -- ========================================================================
    -- TAB 6: TELEPORTS (WORLD -> TELEPORTS)
    -- ========================================================================
    local tabTP = catWorld:AddTab("Travel", "compass", "Destinations")
    local gbTpLeft  = tabTP:AddLeftGroupbox("Destination")
    local gbTpRight = tabTP:AddRightGroupbox("Movement")

    local destinations = { Zone = zoneNames, Landmark = {}, Boss = bossNameList, Service = {}, NPC = EldforgeHub.getNPCList() }
    for _, place in ipairs(ELD.PLACES) do table.insert(destinations.Landmark, place.name) end
    for _, service in ipairs(ELD.SERVICES) do table.insert(destinations.Service, service.name) end
    if #destinations.NPC == 0 then destinations.NPC = { "Bram the Guildmaster", "Sutz the Blacksmith", "Nils Netmender" } end
    local travelKind, travelDestination = "Zone", zoneNames[1]
    local ddDestination
    gbTpLeft:AddDropdown("TravelKind", {
        Text = "Category", Default = travelKind, Values = { "Zone", "Landmark", "Boss", "Service", "NPC" },
        Callback = function(value)
            travelKind = value
            travelDestination = destinations[value][1]
            if ddDestination then
                ddDestination:SetValues(destinations[value])
                ddDestination:SetValue(travelDestination)
            end
        end,
    })
    ddDestination = gbTpLeft:AddDropdown("TravelDestination", {
        Text = "Destination", Default = travelDestination, Values = destinations.Zone, Searchable = true,
        Callback = function(value) travelDestination = value end,
    })
    gbTpLeft:AddButton({ Text = "Travel", Func = function()
        if not travelDestination then return end
        task.spawn(travelKind == "NPC" and EldforgeHub.teleportToNPC or EldforgeHub.teleportToPlace, travelDestination)
    end })
    gbTpLeft:AddButton({ Text = "Refresh NPCs", Func = function()
        destinations.NPC = EldforgeHub.getNPCList()
        if travelKind == "NPC" then
            ddDestination:SetValues(destinations.NPC)
            ddDestination:SetValue(destinations.NPC[1])
        end
        notify("NPCs", ("%d nearby"):format(#destinations.NPC), 2.5)
    end })
    gbTpRight:AddDropdown("TravelStyle", {
        Text = "Travel style", Default = S.ui.safeGlide and "Glide" or "Direct", Values = { "Glide", "Direct" },
        Callback = function(value) S.ui.safeGlide = value == "Glide" end,
    })
    gbTpRight:AddDropdown("MovementMode", {
        Text = "Movement engine", Default = S.ui.groundedMovement and "Grounded" or "Fast Physics", Values = { "Fast Physics", "Grounded" },
        Tooltip = "Fast Physics retains configured glide/fly speeds without position teleports. Grounded is optional walking, not a bypass.",
        Callback = function(value)
            EldforgeHub.cancelMove()
            S.ui.groundedMovement = value == "Grounded"
            if EldforgeHub.clearMovementOwners then EldforgeHub.clearMovementOwners() end
            if EldforgeHub.clearCombatHold then EldforgeHub.clearCombatHold() end
            if EldforgeHub.updateMovementCallbackGuard then EldforgeHub.updateMovementCallbackGuard() end
        end,
    })
    gbTpRight:AddSlider("GlideSpeed", { Text = "Speed", Default = S.ui.glideSpeed, Min = 50, Max = 380, Rounding = 0, Suffix = " st/s", Callback = function(v) S.ui.glideSpeed = v end })

    -- ========================================================================
    -- TAB 7: ESP & VISUALS (VISUALS -> ESP)
    -- ========================================================================
    local tabESP = catPlayer:AddTab("Visuals", "eye", "ESP & camera")
    local gbEspMain  = tabESP:AddLeftGroupbox("ESP")
    local gbEspWorld = tabESP:AddRightGroupbox("World & camera")

    gbEspMain:AddToggle("EspEnabled",   { Text = "ESP", Default = S.esp.enabled, Callback = function(v) S.esp.enabled = v end })
    bindFlags(gbEspMain, "EspTargets", "Show", S.esp, { { "Players", "players" }, { "Distant players", "farPlayers" }, { "Mobs", "mobs" }, { "Bosses", "bosses" }, { "Chests", "chests" }, { "Resources", "resources" }, { "NPCs", "npcs" } })
    bindFlags(gbEspMain, "EspDetails", "Details", S.esp, { { "Boxes", "boxes" }, { "Names", "names" }, { "Health", "healthBar" }, { "Distance", "distance" }, { "Tracers", "tracers" }, { "Chams", "chams" } })
    gbEspMain:AddSlider("EspMaxDist",   { Text = "Range", Default = S.esp.maxDist, Min = 150, Max = 4000, Rounding = 0, Suffix = " studs", Callback = function(v) S.esp.maxDist = v end })

    bindFlags(gbEspWorld, "WorldOverlays", "HUD", S.esp, { { "Spawn alerts", "bossNotifier" }, { "Radar", "radarHud" } })
    gbEspWorld:AddDivider()
    bindFlags(gbEspWorld, "CameraOptions", "Camera", S.vis, {
        { "Full bright", "fullBright", false, function(v) EldforgeHub.setFullBrightEnabled(v) end },
        { "No shake", "noShake" }, { "Custom FOV", "fovEnabled" }, { "Infinite zoom", "infZoom" },
    })
    gbEspWorld:AddSlider("FovVal",     { Text = "FOV", Default = S.vis.fov, Min = 45, Max = 120, Rounding = 0, Callback = function(v) S.vis.fov = v end })
    gbEspWorld:AddButton({ Text = "FPS boost", Func = function() EldforgeHub.runFPSBoost() end })

    -- ========================================================================
    -- TAB 8: PLAYER & SAFETY (CHARACTER -> PLAYER)
    -- ========================================================================
    local tabPlayer = catPlayer:AddTab("Movement", "user", "Movement & safety")
    local gbMove   = tabPlayer:AddLeftGroupbox("Movement")
    local gbSafety = tabPlayer:AddRightGroupbox("Safety")

    bindFlags(gbMove, "MovementOverrides", "Overrides", S.player, { { "Walk speed", "wsEnabled" }, { "Jump height", "jhEnabled" } })
    gbMove:AddSlider("WsVal",     { Text = "Walk speed", Default = S.player.walkSpeed, Min = 16, Max = 140, Rounding = 0, Callback = function(v) S.player.walkSpeed = v end })
    gbMove:AddSlider("JhVal",     { Text = "Jump height", Default = S.player.jumpHeight, Min = 7, Max = 90, Rounding = 0, Callback = function(v) S.player.jumpHeight = v end })

    local tgFly = gbMove:AddToggle("FlyEnabled", { Text = "Fly", Default = S.player.flyEnabled,  Callback = function(v) S.player.flyEnabled = v end })
    tgFly:AddKeyPicker("FlyKey", { Default = "None", Mode = "Toggle", Text = "Flight", Callback = function(v) tgFly:SetValue(v) end })
    gbMove:AddSlider("FlySpeed",  { Text = "Fly speed", Default = S.player.flySpeed, Min = 20, Max = 320, Rounding = 0, Callback = function(v) S.player.flySpeed = v end })
    bindFlags(gbMove, "MovementExtras", "Extras", S.player, { { "Noclip", "noclip" }, { "Stamina", "infStamina" }, { "No dash cooldown", "noDashCd" }, { "Instant prompts", "instantPrompts" }, { "Ctrl + click TP", "clickTp" }, { "Return on death", "tpBackOnDeath" } })

    bindFlags(gbSafety, "PlayerProtection", "Protection", S.player, { { "No fall damage", "noFallDmg" }, { "Anti-AFK", "antiAfk" } })
    gbSafety:AddDivider()
    gbSafety:AddToggle("PlayerGuard",   { Text = "Pause near players", Default = S.guard.playerGuard, Callback = function(v) S.guard.playerGuard = v end })
    gbSafety:AddToggle("NearbyRetreat", { Text = "Retreat near players", Default = S.guard.nearbyRetreat, Callback = function(v) S.guard.nearbyRetreat = v end })
    gbSafety:AddDropdown("RetreatAct",  { Text = "Retreat to", Default = S.guard.retreatAction, Values = { "Sky Retreat", "Hearthvale Safe", "Server Hop" }, Callback = function(v) S.guard.retreatAction = v end })
    gbSafety:AddToggle("StaffDetect",   { Text = "Staff alerts", Default = S.guard.staffDetect, Callback = function(v) S.guard.staffDetect = v end })
    gbSafety:AddDropdown("StaffAct",    { Text = "Staff action", Default = S.guard.staffAction, Values = { "Notify", "Sky Hide", "Server Hop" }, Callback = function(v) S.guard.staffAction = v end })

    -- ========================================================================
    -- TAB 9: UTILITY (CHARACTER -> UTILITY)
    -- ========================================================================
    local tabCfg = catSettings:AddTab("Settings", "settings", "Profiles & tools")
    local tabUtil = tabCfg
    local gbSrv   = tabUtil:AddLeftGroupbox("Server")
    local gbHook  = tabUtil:AddRightGroupbox("Webhook")

    gbSrv:AddButton({ Text = "Server hop", Func = function() EldforgeHub.hopServer() end })
    gbSrv:AddButton({ Text = "Rejoin", Func = function() EldforgeHub.rejoinServer() end })
    gbSrv:AddDivider()
    local customCode = "RELEASE"
    gbSrv:AddInput("CodeInput", { Text = "Code", Default = "RELEASE", Placeholder = "Enter code...", Finished = false, Callback = function(v) customCode = v end })
    gbSrv:AddButton({ Text = "Redeem code", Func = function() EldforgeHub.redeemCode(customCode) end })
    gbSrv:AddButton({ Text = "Redeem known codes", Func = function() task.spawn(EldforgeHub.redeemAllKnownCodes) end })

    gbHook:AddToggle("WebhookEnabled", { Text = "Webhook", Default = S.guard.webhookEnabled, Callback = function(v) S.guard.webhookEnabled = v end })
    gbHook:AddInput("WebhookUrl", { Text = "Webhook URL", Default = S.guard.webhookUrl, Placeholder = "https://discord.com/api/webhooks/...", Finished = true, Callback = function(v) S.guard.webhookUrl = v end })
    bindMulti(gbHook, "WebhookEvents", "Events", S.guard, "webhookEvents", { "Staff", "Boss", "Death", "Drop" }, "Choose alerts sent to Discord")
    gbHook:AddButton({ Text = "Test webhook", Func = function()
        local prev = S.guard.webhookEnabled
        S.guard.webhookEnabled = true
        local ok = EldforgeHub.sendWebhook("Fluffy Hub · Test", "Eldforge webhook connection verified!", 65380)
        S.guard.webhookEnabled = prev
        notify("Webhook", ok and "Sent test embed!" or "Check Webhook URL & executor request()", 3)
    end })

    -- ========================================================================
    -- TAB 10: SETTINGS (SETTINGS -> SETTINGS)
    -- ========================================================================
    local gbUiCfg  = tabCfg:AddLeftGroupbox("Interface")
    local gbProf   = tabCfg:AddRightGroupbox("Account")

    local themeNames = {}
    for k in pairs(THEMES) do table.insert(themeNames, k) end
    table.sort(themeNames)

    gbUiCfg:AddDropdown("ThemeSelect", {
        Text = "Theme", Default = S.ui.theme, Values = themeNames,
        Callback = function(v) applyTheme(v) end,
    })
    gbUiCfg:AddToggle("HideName", {
        Text = "Hide Name", Default = S.ui.hideName,
        Tooltip = "Masks your username and display name in the UI and webhooks",
        Callback = function(v) applyHideName(v) end,
    })
    gbUiCfg:AddButton({ Text = "Unload", DoubleClick = true, Tooltip = "Double-click to restore hooks, Lighting, GUIs & unload", Func = function() EldforgeHub.Unload() end })

    local lblAccount = gbProf:AddLabel("Level: ? | Class: ? | Weapon: None", true)
    local lblStats   = gbProf:AddLabel("Race: ? | SkillPoints: 0 | Ping: 0ms", true)

    -- SaveManager integration
    if SaveManager then
        pcall(function()
            SaveManager:SetLibrary(Library)
            SaveManager:IgnoreThemeSettings()
            SaveManager:SetIgnoreIndexes({ "MenuKeybind", "AcReportGuard", "TravelKind", "TravelDestination" })
            if type(SaveManager.LoadJSON) == "function" then
                local originalLoadJSON = SaveManager.__CompactOriginalLoadJSON or SaveManager.LoadJSON
                SaveManager.__CompactOriginalLoadJSON = originalLoadJSON
                SaveManager.LoadJSON = function(self, content)
                    local ok, decoded = pcall(HttpService.JSONDecode, HttpService, content)
                    if ok and type(decoded) == "table" and type(decoded.objects) == "table" then
                        content = HttpService:JSONEncode(migrateCompactConfig(decoded))
                    end
                    return originalLoadJSON(self, content)
                end
            end
            SaveManager:SetFolder("FluffyHub/Eldforge")
            SaveManager:BuildConfigSection(tabCfg)
            if not EldforgeHub.SkipUIAutoload then SaveManager:LoadAutoloadConfig() end
        end)
    end
    applyHideName(S.ui.hideName)

    -- Always-on client guard policy; do not globally hold PlatformStand/noclip.
    local function enableAlwaysOnGuard()
        S.player.acReportGuard=true
        local toggle=Library.Toggles and Library.Toggles.AcReportGuard
        if toggle and type(toggle.SetValue)=="function" then toggle:SetValue(true) end
        if type(EldforgeHub.ensureNamecallHook)=="function" then EldforgeHub.ensureNamecallHook() end
    end
    -- END ALWAYS-ON GUARD POLICY
    enableAlwaysOnGuard()

    -- ========================================================================
    -- LIVE HEARTBEAT & TELEMETRY REFRESH LOOP
    -- ========================================================================
    if EldforgeHub.UIHeartbeatThread then pcall(task.cancel, EldforgeHub.UIHeartbeatThread) end
    EldforgeHub.UIHeartbeatThread = spawnLoop("UIHeartbeat", function()
        if not isAliveEpoch() then return end

        local lv  = tostring(getStatVal("Level") or 0)
        local sp  = tostring(getStatVal("SkillPoints") or 0)
        local rc  = tostring(getStatVal("Race") or LocalPlayer:GetAttribute("Race") or "Human")
        local cls = tostring(LocalPlayer:GetAttribute("Class") or "None")
        local wUid = tostring(getEquippedToolInfo() or LocalPlayer:GetAttribute("EqWeapon") or "Unarmed")
        local pingMs = math.floor(getPingSec() * 1000)

        pcall(function()
            Window:ReportScriptHeartbeat(("Lv.%s · %s · %dfps"):format(lv, wUid, math.round(curFps)))
            Window:SetFooterRight(("Lv.%s · %dms · %dfps · v%s"):format(lv, pingMs, math.round(curFps), S.version))
        end)

        pcall(function()
            local cs = EldforgeHub.Combat
            local targetTxt = cs and cs.currentTargetName or "Idle"
            local guardTxt = (cs and cs.playerGuardPaused) and " [PAUSED: PLAYER]" or ""
            local movementTxt = (cs and cs.movement and cs.movement.blocked) and " [PAUSED: POSITION CORRECTION]" or ""
            lblFarmStatus:SetText(("Target: %s%s%s"):format(targetTxt, guardTxt, movementTxt))
            if EldforgeHub.InstaKill then lblInstaKillStatus:SetText("IK: " .. EldforgeHub.InstaKill.status) end
            if cs and cs.movement and cs.movement.blocked then
                for _, id in ipairs({ "FarmEnabled", "AutoStoryQuest", "FastM1" }) do
                    local toggle = Library.Toggles and Library.Toggles[id]
                    if toggle and toggle.Value then toggle:SetValue(false) end
                end
            end

            lblRecorder:SetText(("%s | Events: %d | Timing sets: %d"):format(S.parry.recording and "Recording" or "Paused", #PE.records, PE.learnedCount))
            lblParryStats:SetText(("%d animations · Block %d/%d perfect · Dodge %d/%d perfect")
                :format(PE.catalogCount, PE.totalBlocks, PE.perfectBlocks, PE.totalDodges, PE.perfectDodges))

            local qs = EldforgeHub.QuestsState
            if qs then
                lblStoryStatus:SetText(("Quest: %s (%s) · %d/%d · Tutorial %s")
                    :format(qs.storyQuestName, qs.storyObjText, qs.storyDoneCount, qs.storyTotalCount, qs.tutorialStep))
                lblQuestStatus:SetText(("Rank %s (%d/%d) | Hunt: %s | Bounty: %s")
                    :format(qs.guildRank, qs.guildDone, qs.guildTotal, qs.activeHuntText, qs.bountyText))
                lblGatherStatus:SetText(("Gather: %s | Nodes: %d | Chests: %d")
                    :format(tostring(qs.gatherStatus or "Idle"), tonumber(qs.nodesGathered) or 0, tonumber(qs.chestsLooted) or 0))
            end

            local fs = EldforgeHub.FishState
            if fs then
                lblFishStats:SetText(("Status: %s | Catches: %d | Last: %s"):format(fs.status, fs.catches, fs.lastFishName))
            end

            local acctPrefix = S.ui.hideName and "Hidden" or tostring(LocalPlayer.DisplayName or LocalPlayer.Name or "Player")
            lblAccount:SetText(("%s | Lv.%s | %s | %s"):format(acctPrefix, lv, cls, wUid))
            lblStats:SetText(("Race: %s | Unspent SP: %s | Ping: %dms | FPS: %d"):format(rc, sp, pingMs, math.round(curFps)))
        end)

        task.wait(0.6)
    end)

    notify("Fluffy Hub", ("Eldforge v%s loaded! RightShift to toggle UI."):format(S.version), 4)
    end, debug.traceback)
    if not okUI then
        _G.__EldforgeUIErr = tostring(errUI)
        warn("[Eldforge UI Error] " .. tostring(errUI))
    end
end
