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
