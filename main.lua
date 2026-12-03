-- ============================================================================
-- BEVERLY HUB: ELDFORGE — 01 CORE STATE, LOADER, THEMES, GLIDE ENGINE & DATA
-- ============================================================================
local PlaceCheck = (game.GameId == 9256885673) or (game.PlaceId == 102667004801396)
if not PlaceCheck then
    warn(("[BeverlyHub Eldforge] Unexpected GameId/PlaceId (%s / %s); proceeding cautiously."):format(tostring(game.GameId), tostring(game.PlaceId)))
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
        BeverlyRadarGui = true,
        BeverlyLockBanner = true,
        BeverlyBossAlert = true,
    }
    for _, root in ipairs({ CoreGui, LocalPlayer:FindFirstChild("PlayerGui") }) do
        if root then
            for _, ch in ipairs(root:GetChildren()) do
                if names[ch.Name] then
                    pcall(function() ch:Destroy() end)
                elseif ch:IsA("ScreenGui") and (ch:GetAttribute("BeverlyHubOwner") == "Eldforge" or ch.Name == "BeverlyLib" or ch.Name == "Obsidian") then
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
assert(libSrc, "[BeverlyHub Eldforge] Failed to load BeverlyLIB Library.lua")
local Library = loadstring(libSrc)()
assert(type(Library) == "table", "[BeverlyHub Eldforge] BeverlyLIB returned invalid table")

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
    Version     = "1.0.0",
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
    version = "1.0.0",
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
        bowChargeSec   = 1.35,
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
        instaKillVis   = true,
        bossRoute      = false,
        bossTargets    = {},
    },
    parry = {
        enabled        = false,
        mode           = "Block & Perfect", -- Block & Perfect | Dodge Only | Block Then Dodge | Smart (Cue+Evade)
        range          = 26,
        timingOffset   = 0.00,
        reactionDelay  = 0.00,
        holdMs         = 145,
        smartEvade     = true,
        faceAttacker   = true,
        multiAttacker  = true,
        predictVel     = true,
        pingComp       = true,
        hitboxCheck    = true,
        autoClash      = true,
        clashRate      = 24,
        autoQte        = true,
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
        storyMode         = "Auto All (Tutorial + Story + Guild)",
        autoAcceptQuests  = true,
        autoInteractSpots = true,
        autoTurnIn        = true,
        autoMiniEvents    = true,
        fallbackGuildLvl  = true,
        autoGuildBoard    = false,
        autoAcceptPromo   = true,
        preferHuntType    = "All Available", -- All Available | Non-Boss Only | Boss Only
        autoBossBounty    = false,
        bountyLoop        = false,
        autoTutorialReg   = false,
    },
    gather = {
        enabled        = false,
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
        acReportGuard  = false,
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
        glideSpeed     = 145,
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
local _movementCharacter = getChar()
local _physicsOwners, _physicsBaselines = {}, {}
local _noclipOwners, _noclipBaselines = {}, {}

local function clearMovementOwners()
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

local function isMoveActive()
    syncMovementCharacter()
    return _moveActive
end

local function cancelMove()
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

local function snapCFrame(cf)
    local char = getChar()
    local hrp = getHRP(char)
    if not hrp then return false end
    hrp.AssemblyLinearVelocity = Vector3.zero
    hrp.AssemblyAngularVelocity = Vector3.zero
    hrp.CFrame = cf
    return true
end

local function moveToCFrame(targetCF, forceInstant)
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
    local t0 = os.clock()
    local lastT = t0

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
        if rem <= 0.0001 then
            completed = true
            break
        end
        if (now - t0) >= 18 then break end
        hrp.CFrame = stepMovementCF(hrp.CFrame, targetCF, dt, speed)
        if (targetCF.Position - hrp.Position).Magnitude <= 0.0001 then
            completed = true
            break
        end
        RunService.Heartbeat:Wait()
    end

    -- A cancelled coroutine must never restore over its replacement's state.
    if tok == _moveToken then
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
EldforgeHub.isMoveActive   = isMoveActive
EldforgeHub.stepMovementCF = stepMovementCF
EldforgeHub.snapCFrame     = snapCFrame
EldforgeHub.moveToCFrame   = moveToCFrame
EldforgeHub.moveToXZ       = moveToXZ
EldforgeHub.triggerPrompt  = triggerPrompt

-- ============================================================================
-- BEVERLY HUB: ELDFORGE — 02 COMBAT, MOB/BOSS FARM, SKILLS & INSTAKILL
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

    -- Build skill catalog lookup once from RS.Modules.Client.Items & EldforgeAddons.SkillData
    local skillCatalog = nil
    local function getSkillCatalog()
        if skillCatalog then return skillCatalog end
        skillCatalog = {}
        local itemsDir = ReplicatedStorage:FindFirstChild("Modules")
            and ReplicatedStorage.Modules:FindFirstChild("Client")
            and ReplicatedStorage.Modules.Client:FindFirstChild("Items")
        if itemsDir then
            for _, itemFolder in ipairs(itemsDir:GetChildren()) do
                local skFolder = itemFolder:FindFirstChild("skills")
                if skFolder then
                    local list = {}
                    for _, skMod in ipairs(skFolder:GetChildren()) do
                        if skMod:IsA("ModuleScript") then
                            table.insert(list, skMod.Name)
                        end
                    end
                    skillCatalog[itemFolder.Name] = list
                end
            end
        end
        return skillCatalog
    end

    local function getEquippedClassSkillList()
        local list, seen = {}, {}
        local pd = getPlayerDataFolder()
        local eq = pd and pd:FindFirstChild("Equipment")
        local ecs = eq and eq:FindFirstChild("EquippedClassSkills")
        if ecs then
            for _, v in ipairs(ecs:GetChildren()) do
                local skName = v:IsA("ValueBase") and tostring(v.Value) or v.Name
                if skName ~= "" and not seen[skName] then
                    seen[skName] = true
                    table.insert(list, skName)
                end
            end
        end
        local ls = eq and eq:FindFirstChild("LearnedSkills")
        if ls then
            for _, v in ipairs(ls:GetChildren()) do
                local skName = v:IsA("ValueBase") and tostring(v.Value) or v.Name
                if skName ~= "" and not seen[skName] then
                    seen[skName] = true
                    table.insert(list, skName)
                end
            end
        end
        local uid = getEquippedToolInfo()
        if uid then
            local cat = getSkillCatalog()[uid]
            if cat then
                for _, skName in ipairs(cat) do
                    if not seen[skName] then
                        seen[skName] = true
                        table.insert(list, skName)
                    end
                end
            end
        end
        return list
    end

    -- Equip weapon automatically if character doesn't hold one
    local _lastEquipTry = 0
    local function ensureWeaponEquipped()
        if not S.farm.autoEquip then return end
        local char = getChar()
        if not char then return end
        if char:FindFirstChildOfClass("Tool") then return end
        if (os.clock() - _lastEquipTry) < 1.2 then return end
        _lastEquipTry = os.clock()

        local bp = LocalPlayer:FindFirstChildOfClass("Backpack")
        if not bp then return end
        local bestTool = nil
        for _, t in ipairs(bp:GetChildren()) do
            if t:IsA("Tool") then
                local low = (tostring(t:GetAttribute("UID") or t.Name)):lower()
                if not low:find("pickaxe") and not low:find("axe") and not low:find("rod") then
                    bestTool = t
                    break
                end
            end
        end
        if bestTool then
            local tm = getToolManager()
            if tm and type(tm.equipTool) == "function" then
                pcall(tm.equipTool, LocalPlayer, bestTool)
            else
                local hum = getHum(char)
                if hum then pcall(hum.EquipTool, hum, bestTool) end
            end
        end
    end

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

        local bestMob, bestScore = nil, math.huge
        for _, mob in ipairs(getAllMobs(maxRange)) do
            local mt = tostring(mob:GetAttribute("MobType") or mob.Name)
            local dn = getMobDisplayName(mob)
            local mtLow, dnLow = mt:lower(), dn:lower()

            local allowed = true
            if mode == "Bosses Only" then
                allowed = isBossModel(mob)
            elseif mode == "Selected Zone" then
                allowed = (getMobZoneName(mob):lower() == tostring(S.farm.selectedZone or ""):lower())
            elseif desiredName and desiredName ~= "" then
                allowed = (mtLow == desiredName) or (dnLow == desiredName) or (mtLow:find(desiredName, 1, true) ~= nil)
            end

            if allowed then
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
        local posMode = S.farm.posMode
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
        CombatState.movement.blocked = false
        reportGuardReady = false
        lastWrittenCF, lastWrittenRoot = nil, nil
    end

    local function pauseCombatMovement(displacement, actual, expected)
        local movement = CombatState.movement
        movement.blocked = true
        movement.corrections = movement.corrections + 1
        local function xyz(v) return { x = v.X, y = v.Y, z = v.Z } end
        table.insert(movement.history, {
            time = os.clock(), displacement = displacement,
            actual = xyz(actual), expected = xyz(expected),
        })
        if #movement.history > 16 then table.remove(movement.history, 1) end
        S.farm.enabled, S.farm.fastM1, S.quests.autoStoryQuest = false, false, false
        clearCombatHold()
        -- A displacement is evidence, not an identified server guard or kick counter.
        warn(("[Eldforge Movement] Paused after external displacement: %.2f studs"):format(displacement))
        pcall(function()
            if type(writefile) == "function" and type(makefolder) == "function" then
                makefolder("BeverlyHub")
                makefolder("BeverlyHub/Eldforge")
                writefile("BeverlyHub/Eldforge/movement-last.json", HttpService:JSONEncode(movement))
            end
        end)
        notify("Movement paused", "Position changed externally; farm stopped instead of snapping back. Re-enable to retry.", 7)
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
        local wantActive = (S.farm.enabled or S.quests.autoStoryQuest)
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

        if S.farm.movementGuard then
            CombatState.movement.guardUntil = os.clock() + 10
            if not reportGuardReady then
                reportGuardReady = type(EldforgeHub.ensureNamecallHook) == "function" and EldforgeHub.ensureNamecallHook()
                if not reportGuardReady then
                    CombatState.movement.blocked = true
                    CombatState.movement.pauseReason = "movement report guard unavailable"
                    S.farm.enabled, S.farm.fastM1, S.quests.autoStoryQuest = false, false, false
                    clearCombatHold()
                    notify("Movement paused", "Movement report guard could not be installed; no automatic movement started.", 7)
                    return
                end
            end
        end

        if lastWrittenRoot == hrp and lastWrittenCF then
            local displacement = (hrp.Position - lastWrittenCF.Position).Magnitude
            CombatState.movement.maxExternalDisplacement = math.max(CombatState.movement.maxExternalDisplacement, displacement)
            if displacement > 8 then
                pauseCombatMovement(displacement, hrp.Position, lastWrittenCF.Position)
                return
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
        hrp.CFrame = nextCF
        lastWrittenCF, lastWrittenRoot = nextCF, hrp
        CombatState.holdCF = nextCF

        CombatState.combatAimPos = CombatState.holdTarget and getBallisticAimPos(CombatState.holdTarget, S.farm.bowChargeSec) or nil
    end)
    regCleanup(function()
        pcall(function() RunService:UnbindFromRenderStep(BIND_COMBAT_HOLD) end)
    end)

    -- Sky Retreat Heal
    local function maybeSkyHeal()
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

        ensureWeaponEquipped()
        local uid, _ = getEquippedToolInfo()
        if not uid then uid = tostring(LocalPlayer:GetAttribute("EqWeapon") or "brawler") end
        local cat = getWeaponCategory(uid)
        local chargeSec = math.clamp(tonumber(S.farm.bowChargeSec) or 1.35, 0.45, 1.50)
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
                                or ((S.farm.enabled or S.quests.autoStoryQuest) and CombatState.holdTarget == target))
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
        if S.farm.autoHeavy and not (cat == "Bow" and (S.farm.autoAttack or S.farm.fastM1))
            and (not CombatState._bowBusy) and (now - CombatState.lastHeavyAt) >= 2.2 then
            CombatState.lastHeavyAt = now
            pcall(function()
                if cat == "Bow" then
                    Events.Combat:Fire({ action = "strongShoot", content = uid, args = { state = "startup", mouseHit = aimCF } })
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
                if (now - last) >= math.max(cdGap, 1.8) then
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
            if type(waUid) == "string" and waUid ~= "" and srvNow >= waReady then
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
            or S.player.flyEnabled or CombatState.movement.blocked or EldforgeHub.isMoveActive() then
            clearCombatHold()
            return false
        end
        if not target or not isMobAlive(target) or not isLocalAlive() then
            clearCombatHold()
            return false
        end
        CombatState.currentTarget = target
        CombatState.currentTargetName = getMobDisplayName(target)
        -- Retarget without yielding to a second movement writer or releasing hover physics.
        CombatState.holdTarget = target
        local hrp = getHRP()
        local destCF = computeFarmTargetCF(target)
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
            -- If Boss Route active and specific boss coords known, fly there!
            if S.farm.bossRoute and S.farm.bossTargets then
                for _, b in ipairs(ELD.BOSSES) do
                    if S.farm.bossTargets[b.id] or S.farm.bossTargets[b.name] then
                        CombatState.currentTargetName = "Traveling -> " .. b.name
                        local y = EldforgeHub.findGroundY(b.x, b.z, 550)
                        moveToCFrame(CFrame.new(b.x, y, b.z), false)
                        task.wait(0.5)
                        break
                    end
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

    local function trySetSimRadius()
        if type(setsimulationradius) == "function" then
            pcall(setsimulationradius, 1000, 1000)
        elseif type(sethiddenproperty) == "function" then
            pcall(sethiddenproperty, LocalPlayer, "SimulationRadius", 1000)
            pcall(sethiddenproperty, LocalPlayer, "MaximumSimulationRadius", 1000)
        end
    end

    spawnLoop("InstaKill", function()
        if not S.farm.instaKill then
            clearIKHighlights()
            task.wait(0.35)
            return
        end
        if not isLocalAlive() then task.wait(0.3); return end
        trySetSimRadius()

        local hrp = getHRP()
        local myPos = hrp and hrp.Position
        local activeSet = {}

        for _, mob in ipairs(getAllMobs(S.farm.scanRange or 250)) do
            local mHrp = mob:FindFirstChild("HumanoidRootPart") or mob:FindFirstChildWhichIsA("BasePart")
            if mHrp and myPos and (mHrp.Position - myPos).Magnitude <= 140 then
                local owned = true
                if type(isnetworkowner) == "function" then
                    local okOw, resOw = pcall(isnetworkowner, mHrp)
                    owned = (okOw and resOw == true)
                end

                if S.farm.instaKillVis then
                    activeSet[mob] = true
                    if not ikHighlights[mob] and countHighlights() < 24 then
                        local hl = Instance.new("Highlight")
                        hl.Name = "BeverlyIKOwned"
                        hl.FillTransparency = 0.72
                        hl.OutlineTransparency = 0.1
                        hl.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
                        hl.FillColor = owned and Color3.fromRGB(74, 222, 128) or Color3.fromRGB(248, 113, 113)
                        hl.OutlineColor = hl.FillColor
                        hl.Parent = mob
                        ikHighlights[mob] = hl
                    elseif ikHighlights[mob] then
                        local col = owned and Color3.fromRGB(74, 222, 128) or Color3.fromRGB(248, 113, 113)
                        ikHighlights[mob].FillColor = col
                        ikHighlights[mob].OutlineColor = col
                    end
                end

                if owned then
                    local hum = mob:FindFirstChildOfClass("Humanoid")
                    local mode = S.farm.instaKillMode
                    if mode == "HP Zero" or mode == "Hybrid" then
                        if hum and hum.Health > 0 then
                            pcall(function() hum.Health = 0 end)
                        end
                    end
                    if mode == "Void Drop" or (mode == "Hybrid" and hum and hum.Health > 0) then
                        pcall(function()
                            mHrp.AssemblyLinearVelocity = Vector3.new(0, -180, 0)
                            mHrp.CFrame = CFrame.new(mHrp.Position.X, -450, mHrp.Position.Z)
                        end)
                    end
                end
            end
        end

        for mob, hl in pairs(ikHighlights) do
            if not activeSet[mob] or not mob.Parent then
                pcall(function() hl:Destroy() end)
                ikHighlights[mob] = nil
            end
        end
        task.wait(0.18)
    end)

    EldforgeHub.fireCombatRotation = fireCombatRotation
    EldforgeHub.stepCombatAgainst  = stepCombatAgainst
    EldforgeHub.clearCombatHold    = clearCombatHold
    EldforgeHub.resetCombatMovement = resetCombatMovement
    EldforgeHub.computeFarmTargetCF = computeFarmTargetCF
    EldforgeHub.findManualBowAimPos = findManualBowAimPos
    EldforgeHub.pickFarmTarget     = pickFarmTarget
    EldforgeHub.ensureWeaponEquipped = ensureWeaponEquipped
    EldforgeHub.getMobZoneName     = getMobZoneName
end

-- ============================================================================
-- BEVERLY HUB: ELDFORGE — 03 PARRY ANIMATION DATABASE & TELEMETRY CORE
-- ============================================================================
do
    local S           = EldforgeHub.S
    local ELD         = EldforgeHub.ELD
    local regCleanup  = EldforgeHub.regCleanup

    local CAL_FOLDER  = "BeverlyHub/Eldforge"
    local CAL_PATH    = CAL_FOLDER .. "/parry_cal_v1.json"

    -- Universal Eldforge Parry Engine (PE) state
    local PE = {
        animDb          = {},   -- [numericAnimIdStr] = { name, category, mobType, hitFrac, defaultLen, isHeavy, markerCue, source }
        learned         = {},   -- [animIdStr] = learnedHitFrac
        learnedLocked   = {},   -- [animIdStr] = bool
        learnedCount    = 0,
        calDirty        = false,
        lastCalSaveAt   = 0,
        catalogReady    = false,
        catalogCount    = 0,

        -- Telemetry ring buffer
        logs            = {},
        maxLogs         = 140,
        totalBlocks     = 0,
        perfectBlocks   = 0,
        totalDodges     = 0,
        perfectDodges   = 0,
        totalMisses     = 0,
        lastActionText  = "Idle",
        lastHitboxInfo  = "",
        activeAttacker  = nil,
        hudDirty        = true,
    }
    EldforgeHub.PE = PE

    local function extractAnimDigits(animId)
        if type(animId) ~= "string" then return nil end
        return animId:match("(%d+)")
    end
    PE.extractAnimDigits = extractAnimDigits

    function PE.pushLog(kind, actor, skillOrAnim, detail)
        local stamp = os.date("%H:%M:%S")
        local ms = math.floor((os.clock() % 1) * 1000)
        local entry = {
            ts     = ("%s.%03d"):format(stamp, ms),
            clock  = os.clock(),
            kind   = tostring(kind or "INFO"),
            actor  = tostring(actor or "?"),
            skill  = tostring(skillOrAnim or "?"),
            detail = tostring(detail or ""),
        }
        table.insert(PE.logs, 1, entry)
        while #PE.logs > PE.maxLogs do
            table.remove(PE.logs)
        end
        PE.lastActionText = ("%s · %s (%s)"):format(entry.kind, entry.actor, entry.skill)
        PE.hudDirty = true
        return entry
    end

    function PE.formatLogLine(e)
        if e.detail ~= "" then
            return ("[%s] [%s] %s | %s (%s)"):format(e.ts, e.kind, e.actor, e.skill, e.detail)
        end
        return ("[%s] [%s] %s | %s"):format(e.ts, e.kind, e.actor, e.skill)
    end

    function PE.exportLogsJSON()
        local ok, json = pcall(HttpService.JSONEncode, HttpService, {
            game = "Eldforge",
            exportedAt = os.date("!%Y-%m-%dT%H:%M:%SZ"),
            stats = {
                totalBlocks   = PE.totalBlocks,
                perfectBlocks = PE.perfectBlocks,
                totalDodges   = PE.totalDodges,
                perfectDodges = PE.perfectDodges,
                totalMisses   = PE.totalMisses,
                learnedAnims  = PE.learnedCount,
            },
            learned = PE.learned,
            logs    = PE.logs,
        })
        return ok and json or "{}"
    end

    function PE.saveLogsToFile()
        if type(writefile) ~= "function" then return false end
        local ok = pcall(function()
            if type(makefolder) == "function" and type(isfolder) == "function" then
                if not isfolder("BeverlyHub") then makefolder("BeverlyHub") end
                if not isfolder(CAL_FOLDER) then makefolder(CAL_FOLDER) end
            end
            writefile(CAL_FOLDER .. "/parry_logs_" .. os.date("%Y%m%d_%H%M%S") .. ".json", PE.exportLogsJSON())
        end)
        return ok
    end

    function PE.loadCalibrations()
        if type(isfile) ~= "function" or type(readfile) ~= "function" or not isfile(CAL_PATH) then
            return
        end
        pcall(function()
            local data = HttpService:JSONDecode(readfile(CAL_PATH))
            if type(data) == "table" then
                for k, v in pairs(data) do
                    if type(v) == "number" then
                        PE.learned[tostring(k)] = math.clamp(v, 0.14, 0.88)
                        PE.learnedCount = PE.learnedCount + 1
                    end
                end
            end
        end)
    end

    function PE.flushCalibrations(force)
        if not S.parry.persistCal or not PE.calDirty then return end
        local now = os.clock()
        if not force and (now - PE.lastCalSaveAt) < 5.0 then return end
        if type(writefile) ~= "function" then return end
        PE.calDirty = false
        PE.lastCalSaveAt = now
        pcall(function()
            if type(makefolder) == "function" and type(isfolder) == "function" then
                if not isfolder("BeverlyHub") then makefolder("BeverlyHub") end
                if not isfolder(CAL_FOLDER) then makefolder(CAL_FOLDER) end
            end
            writefile(CAL_PATH, HttpService:JSONEncode(PE.learned))
        end)
    end

    function PE.resetCalibrations()
        table.clear(PE.learned)
        table.clear(PE.learnedLocked)
        PE.learnedCount = 0
        PE.calDirty = false
        pcall(function()
            if type(delfile) == "function" and type(isfile) == "function" and isfile(CAL_PATH) then
                delfile(CAL_PATH)
            end
        end)
        PE.pushLog("CAL", "System", "Reset", "Cleared saved calibration offsets")
    end

    function PE.recordOutcome(animIdStr, outcomeKind, actualFrac)
        if outcomeKind == "PERFECT_BLOCK" then
            PE.perfectBlocks = PE.perfectBlocks + 1
            if animIdStr and type(actualFrac) == "number" then
                local prev = PE.learned[animIdStr]
                local nextVal = prev and (prev * 0.6 + actualFrac * 0.4) or actualFrac
                if prev == nil then PE.learnedCount = PE.learnedCount + 1 end
                PE.learned[animIdStr] = math.clamp(nextVal, 0.14, 0.88)
                PE.calDirty = true
            end
        elseif outcomeKind == "BLOCK" then
            PE.totalBlocks = PE.totalBlocks + 1
        elseif outcomeKind == "PERFECT_DODGE" then
            PE.perfectDodges = PE.perfectDodges + 1
        elseif outcomeKind == "DODGE" then
            PE.totalDodges = PE.totalDodges + 1
        elseif outcomeKind == "MISS" then
            PE.totalMisses = PE.totalMisses + 1
        end
        PE.hudDirty = true
    end

    -- ========================================================================
    -- BUILD ELDFORGE UNIVERSAL ANIMATION CATALOG
    -- ========================================================================
    local NON_ATTACK_SUB = {
        "idle", "walk", "fidget", "death", "dead", "stagger", "stun", "block", "parry",
        "dodge", "dash", "equip", "sheath", "unsheath", "sleep", "wake", "sit", "rest",
        "hold", "wait", "cast", "reload", "roar", "howl", "taunt", "spawn", "intro",
        "jump", "fall", "land", "climb", "swim", "carry", "eat", "drink", "pose",
        "victory", "defeat", "down", "getup", "flinch", "knockback", "hitreact",
    }
    local HEAVY_HINTS = {
        "slam", "stomp", "cleave", "quake", "wave", "charge", "pounce", "breath",
        "constrict", "volley", "barrage", "meteor", "collapse", "shatter", "skill2",
        "skill3", "skill4", "purge", "antler", "pillar", "venom", "poison", "spin",
    }

    local function isNonAttackName(low)
        if low == "run" or low == "sprint" then return true end
        for _, sub in ipairs(NON_ATTACK_SUB) do
            if low:find(sub, 1, true) then
                return true
            end
        end
        return false
    end

    local function isHeavyAttackName(low)
        for _, sub in ipairs(HEAVY_HINTS) do
            if low:find(sub, 1, true) then return true end
        end
        return false
    end

    local function registerAnim(inst, category, parentName)
        if not inst or not inst:IsA("Animation") then return end
        local digits = extractAnimDigits(inst.AnimationId)
        if not digits or digits == "0" then return end
        local low = inst.Name:lower()
        if isNonAttackName(low) then return end

        local heavy = isHeavyAttackName(low)
        local defaultFrac = heavy and 0.56 or 0.44
        local defaultLen  = heavy and 1.15 or 0.72
        if PE.animDb[digits] then return end

        PE.animDb[digits] = {
            id         = digits,
            name       = inst.Name,
            category   = category,
            owner      = parentName or category,
            hitFrac    = defaultFrac,
            defaultLen = defaultLen,
            isHeavy    = heavy,
        }
        PE.catalogCount = PE.catalogCount + 1
    end

    function PE.buildAnimCatalog()
        PE.loadCalibrations()

        -- 1. RS.Assets.Animations.Mobs
        local assets = ReplicatedStorage:FindFirstChild("Assets")
        local anims  = assets and assets:FindFirstChild("Animations")
        local mobsDir = anims and anims:FindFirstChild("Mobs")
        if mobsDir then
            for _, mobFolder in ipairs(mobsDir:GetChildren()) do
                for _, d in ipairs(mobFolder:GetDescendants()) do
                    if d:IsA("Animation") then
                        registerAnim(d, "Mob", mobFolder.Name)
                    end
                end
            end
        end

        -- 2. RS.Assets.Animations.Weapons (for Player vs Player parry)
        local wepDir = anims and anims:FindFirstChild("Weapons")
        if wepDir then
            for _, wFolder in ipairs(wepDir:GetChildren()) do
                for _, d in ipairs(wFolder:GetDescendants()) do
                    if d:IsA("Animation") then
                        registerAnim(d, "Weapon", wFolder.Name)
                    end
                end
            end
        end

        -- 3. RS.EldforgeAddons.SkillAnims & SkillAnimations
        local ea = ReplicatedStorage:FindFirstChild("EldforgeAddons")
        if ea then
            for _, folderName in ipairs({ "SkillAnims", "SkillAnimations", "SkillAnimationsUpper" }) do
                local sf = ea:FindFirstChild(folderName)
                if sf then
                    for _, d in ipairs(sf:GetDescendants()) do
                        if d:IsA("Animation") then
                            registerAnim(d, "Skill", d.Parent and d.Parent.Name or "Skill")
                        end
                    end
                end
            end
        end

        -- 4. Known Boss heavy/cue skill names lookup for MobCastKey & BossSkillCue fallback
        PE.BOSS_CUE_KEYS = {
            Werebear         = { Skill3 = true, Skill4 = true },
            Dragon           = { Skill3 = true, Skill4 = true },
            ["Boss Goblin"]  = { Skill3 = true, Skill4 = true },
            ["Mutant Bear"]  = { Skill1 = true },
            Greyhowl         = { Skill1 = true },
            Bloodmother      = { Skill2 = true, Purge = true },
            ["Centipede Boss"]= { Skill2 = true, Skill3 = true },
            Deer             = { AntlerCharge = true, HerdCall = true },
            Snake            = { TailConstrict = true, VenomVolley = true },
            Golem            = { RubbleSweep = true, QuakeStomp = true },
            ["Skeleton King"]= { GraveWave = true, PillarCleave = true, CollapseRoar = true },
            Mossback         = { Pounce = true },
        }

        -- Exact MobFx marker list from RojoShared.MobKit.MobFx
        PE.STRIKE_MARKERS = {
            Swing = true, Hit = true, Slam = true, Claw = true, Slash = true,
            Cleave = true, Punch = true, PunchB = true, Impact = true, AxeSlash = true,
            Uppercut = true, Sweep = true, Shatter = true, Spray = true, Throw = true,
        }
        PE.TELEGRAPH_MARKERS = {
            Telegraph = true, ChargeStart = true, Buzz = true, Compass = true,
            Whistle = true, Roar = true, Gust = true, Breath = true, Barrage = true,
        }

        PE.catalogReady = true
        PE.pushLog("INIT", "AnimDB", tostring(PE.catalogCount) .. " anims", ("Calibrated: %d"):format(PE.learnedCount))
    end

    PE.buildAnimCatalog()
    regCleanup(function() PE.flushCalibrations(true) end)
end

-- ============================================================================
-- BEVERLY HUB: ELDFORGE — 04 PARRY RUNTIME, TELEGRAPHS, CLASH, QTE & HUD
-- ============================================================================
do
    local S              = EldforgeHub.S
    local ELD            = EldforgeHub.ELD
    local PE             = EldforgeHub.PE
    local isAliveEpoch   = EldforgeHub.isAliveEpoch
    local regConn        = EldforgeHub.regConn
    local regCleanup     = EldforgeHub.regCleanup
    local spawnLoop      = EldforgeHub.spawnLoop
    local getChar        = EldforgeHub.getChar
    local getHRP         = EldforgeHub.getHRP
    local getHum         = EldforgeHub.getHum
    local getModelPos    = EldforgeHub.getModelPos
    local isMobAlive     = EldforgeHub.isMobAlive
    local isLocalAlive   = EldforgeHub.isLocalAlive
    local getPingSec     = EldforgeHub.getPingSec
    local getEvents      = EldforgeHub.getEvents
    local getAddonRemote = EldforgeHub.getAddonRemote
    local getEquippedToolInfo = EldforgeHub.getEquippedToolInfo
    local notify         = EldforgeHub.notify

    local lastParryAt   = 0
    local lastDodgeAt   = 0
    local parryReleaseTok = 0
    local lastTriggeredId = nil
    local lastTriggeredClock = 0

    local hookedAnimators = setmetatable({}, { __mode = "k" })
    local hookedTracks    = setmetatable({}, { __mode = "k" })
    local hookedBosses    = setmetatable({}, { __mode = "k" })
    local activeThreats   = {} -- [attackerModel] = { expiresAt, impactAt, isHeavy, shape, center, range }

    -- ========================================================================
    -- 3D HITBOX & BOSS TELEGRAPH VISUALIZER
    -- ========================================================================
    local vizParts = {}
    local function clearVisualizers()
        for _, p in ipairs(vizParts) do
            pcall(function() p:Destroy() end)
        end
        table.clear(vizParts)
    end
    regCleanup(clearVisualizers)

    local function spawnTelegraphBox(cf, sizeVec, col, lifeSec, shapeName)
        if not S.parry.visualizer then return end
        local part = Instance.new("Part")
        part.Name = "BeverlyTelegraphViz"
        part.Anchored = true
        part.CanCollide = false
        part.CanQuery = false
        part.CanTouch = false
        part.CastShadow = false
        part.Material = Enum.Material.Neon
        part.Color = col or Color3.fromRGB(248, 113, 113)
        part.Transparency = 0.68
        part.Size = sizeVec
        part.CFrame = cf
        if shapeName == "Ball" then
            part.Shape = Enum.PartType.Ball
        elseif shapeName == "Cylinder" then
            part.Shape = Enum.PartType.Cylinder
        end
        part.Parent = Workspace
        table.insert(vizParts, part)
        task.delay(lifeSec or 0.75, function()
            pcall(function() part:Destroy() end)
        end)
    end

    -- ========================================================================
    -- THREAT GEOMETRY & RANGE CHECKER
    -- ========================================================================
    local function isIncomingThreat(attacker, maxRange, checkFacing)
        if not attacker or not attacker.Parent or attacker == getChar() then return false, 999 end
        local hrp = getHRP()
        local aPos = getModelPos(attacker)
        if not hrp or not aPos then return false, 999 end

        local range = maxRange or tonumber(S.parry.range) or 26
        local delta = hrp.Position - aPos
        local dist = delta.Magnitude
        if dist > range then return false, dist end

        if checkFacing then
            local aHrp = attacker:IsA("Model") and (attacker:FindFirstChild("HumanoidRootPart") or attacker.PrimaryPart)
            if aHrp and aHrp:IsA("BasePart") then
                local flatDelta = Vector3.new(delta.X, 0, delta.Z)
                local flatLook = Vector3.new(aHrp.CFrame.LookVector.X, 0, aHrp.CFrame.LookVector.Z)
                if flatDelta.Magnitude > 2.5 and flatLook.Magnitude > 0.05 then
                    local dot = flatDelta.Unit:Dot(flatLook.Unit)
                    if dot < -0.25 and dist > 9 then
                        return false, dist
                    end
                end
            end
        end
        return true, dist
    end

    local function computeEvadeVector(centerPos, dirVec)
        local hrp = getHRP()
        if not hrp then return Vector3.new(1, 0, 0) end
        local away = Vector3.new(hrp.Position.X - centerPos.X, 0, hrp.Position.Z - centerPos.Z)
        if dirVec and typeof(dirVec) == "Vector3" and Vector3.new(dirVec.X, 0, dirVec.Z).Magnitude > 0.05 then
            local fwd = Vector3.new(dirVec.X, 0, dirVec.Z).Unit
            local right = Vector3.new(-fwd.Z, 0, fwd.X)
            return (away:Dot(right) >= 0) and right or -right
        end
        return (away.Magnitude > 0.1) and away.Unit or Vector3.new(1, 0, 0)
    end

    -- ========================================================================
    -- EXECUTE BLOCK / PARRY / DODGE / SMART EVADE
    -- ========================================================================
    local function faceModelXZ(attacker)
        if not S.parry.faceAttacker or not attacker then return end
        local hrp = getHRP()
        local aPos = getModelPos(attacker)
        if not hrp or not aPos then return end
        local lookAt = Vector3.new(aPos.X, hrp.Position.Y, aPos.Z)
        if (lookAt - hrp.Position).Magnitude > 0.2 then
            pcall(function()
                hrp.CFrame = CFrame.lookAt(hrp.Position, lookAt)
            end)
        end
    end

    local function executeBlock(attacker, reasonTag, animIdStr)
        local now = os.clock()
        local minGap = S.parry.multiAttacker and 0.16 or 0.34
        if (now - lastParryAt) < minGap then return false end

        local Events = getEvents()
        if not Events or not Events.Combat then return false end

        local uid = getEquippedToolInfo()
        if not uid then
            uid = tostring(LocalPlayer:GetAttribute("EqWeapon") or "stone_sword")
        end

        faceModelXZ(attacker)
        lastParryAt = now
        parryReleaseTok = parryReleaseTok + 1
        local myTok = parryReleaseTok
        lastTriggeredId = animIdStr
        lastTriggeredClock = now

        pcall(function()
            Events.Combat:Fire({ action = "block", content = uid, args = { toggle = true } })
        end)

        if LocalPlayer:GetAttribute("FS_Summoned") == true then
            local addonIn = getAddonRemote("AddonInput")
            if addonIn then pcall(function() addonIn:FireServer("Spirit", "block") end) end
        end

        PE.recordOutcome(animIdStr, "BLOCK")
        PE.pushLog("PARRY", attacker and attacker.Name or "Unknown", reasonTag or "Attack", ("uid=%s"):format(uid))

        local holdSec = math.clamp((tonumber(S.parry.holdMs) or 145) / 1000, 0.08, 0.45)
        task.delay(holdSec, function()
            if not isAliveEpoch() or parryReleaseTok ~= myTok then return end
            pcall(function()
                Events.Combat:Fire({ action = "block", content = uid, args = { toggle = false } })
            end)
        end)
        return true
    end

    local function executeDodge(attacker, reasonTag, evadeVec)
        local now = os.clock()
        if (now - lastDodgeAt) < 0.38 then return false end
        local Events = getEvents()
        if not Events or not Events.Server then return false end

        local hrp = getHRP()
        if hrp and evadeVec and S.parry.smartEvade then
            local flat = Vector3.new(evadeVec.X, 0, evadeVec.Z)
            if flat.Magnitude > 0.05 then
                pcall(function()
                    hrp.CFrame = CFrame.lookAt(hrp.Position, hrp.Position + flat.Unit)
                end)
            end
        end

        lastDodgeAt = now
        pcall(function()
            Events.Server:Fire("CombatServer", "Dash", {})
        end)
        -- Safe micro step outside AoE when Smart Evade is active and vector provided
        if hrp and evadeVec and S.parry.smartEvade then
            pcall(function()
                hrp.CFrame = hrp.CFrame + evadeVec.Unit * 6.5
            end)
        end

        PE.recordOutcome(nil, "DODGE")
        PE.pushLog("DODGE", attacker and attacker.Name or "AoE", reasonTag or "Evade", "Dash+Evade")
        return true
    end

    local function respondToThreat(attacker, srcName, isHeavy, animIdStr, evadeVec)
        if not S.parry.enabled or not isLocalAlive() then return end
        local mode = S.parry.mode
        local onBlockCd = (os.clock() - lastParryAt) < 0.28

        if mode == "Dodge Only" then
            executeDodge(attacker, srcName, evadeVec)
        elseif mode == "Block Then Dodge" then
            if onBlockCd or isHeavy then
                executeDodge(attacker, srcName, evadeVec)
            else
                executeBlock(attacker, srcName, animIdStr)
            end
        elseif mode == "Smart (Cue+Evade)" then
            if isHeavy and (evadeVec or S.parry.smartEvade) then
                executeDodge(attacker, srcName, evadeVec)
            else
                executeBlock(attacker, srcName, animIdStr)
            end
        else -- "Block & Perfect"
            executeBlock(attacker, srcName, animIdStr)
        end
    end

    -- Schedule trigger respecting ping compensation, timing offset & reaction delay
    local function scheduleDefensiveResponse(attacker, srcName, windupSec, isHeavy, animIdStr, maxRange, evadeVec)
        if not S.parry.enabled then return end
        local ping = S.parry.pingComp and getPingSec() or 0
        local offset = tonumber(S.parry.timingOffset) or 0
        local react = tonumber(S.parry.reactionDelay) or 0
        -- Eldforge Perfect Block window is 0.15s before hit; trigger slightly inside active window
        local waitSec = math.max(0, (windupSec or 0) - 0.07 - (ping * 0.65) + offset + react)

        if S.parry.visualizer and attacker then
            local aPos = getModelPos(attacker)
            if aPos then
                spawnTelegraphBox(CFrame.new(aPos), Vector3.new(10, 4, 10), isHeavy and Color3.fromRGB(249, 115, 22) or Color3.fromRGB(239, 68, 68), math.clamp(waitSec + 0.25, 0.2, 1.5), "Ball")
            end
        end

        if waitSec <= 0.025 then
            local inRange = isIncomingThreat(attacker, maxRange, S.parry.hitboxCheck)
            if inRange then
                respondToThreat(attacker, srcName, isHeavy, animIdStr, evadeVec)
            end
            return
        end

        task.delay(waitSec, function()
            if not isAliveEpoch() or not S.parry.enabled then return end
            if attacker and attacker.Parent then
                if attacker.Parent == Workspace:FindFirstChild("Mobs") and not isMobAlive(attacker) then return end
            end
            local inRange = isIncomingThreat(attacker, maxRange, S.parry.hitboxCheck)
            if inRange then
                respondToThreat(attacker, srcName, isHeavy, animIdStr, evadeVec)
            end
        end)
    end

    -- ========================================================================
    -- LAYER 1: ANIMATOR.ANIMATIONPLAYED + MOBFX MARKERS HOOK
    -- ========================================================================
    local function attachTrack(model, track, isPlayer)
        if hookedTracks[track] then return end
        hookedTracks[track] = true
        if isPlayer and S.parry.ignorePlayers then return end
        if (not isPlayer) and S.parry.ignoreMobs then return end

        local animIdStr = track.Animation and PE.extractAnimDigits(track.Animation.AnimationId)
        local entry = animIdStr and PE.animDb[animIdStr] or nil
        local firedForTrack = false

        local conns = {}
        -- Listen directly to MobFx strike markers (zero-latency hit cue!)
        for markerName in pairs(PE.STRIKE_MARKERS) do
            table.insert(conns, track:GetMarkerReachedSignal(markerName):Connect(function()
                if firedForTrack or not S.parry.enabled or not isAliveEpoch() then return end
                local inRange = isIncomingThreat(model, S.parry.range, S.parry.hitboxCheck)
                if inRange then
                    firedForTrack = true
                    respondToThreat(model, (entry and entry.name or "Marker") .. ":" .. markerName, entry and entry.isHeavy or false, animIdStr)
                end
            end))
        end

        -- Early telegraph markers schedule preemptive block right before impact
        for markerName in pairs(PE.TELEGRAPH_MARKERS) do
            table.insert(conns, track:GetMarkerReachedSignal(markerName):Connect(function()
                if firedForTrack or not S.parry.enabled or not isAliveEpoch() then return end
                local len = (track.Length > 0.05) and track.Length or (entry and entry.defaultLen or 0.9)
                local rem = math.max(0.08, (len - track.TimePosition) * 0.55)
                if S.parry.verboseLog then
                    PE.pushLog("CUE", model.Name, markerName, ("est=%.0fms"):format(rem * 1000))
                end
                scheduleDefensiveResponse(model, "Cue:" .. markerName, rem, true, animIdStr, S.parry.range)
            end))
        end

        -- Fallback fraction timer if animDb entry exists & marker doesn't fire first
        if entry then
            task.spawn(function()
                local len = track.Length
                if len <= 0.05 then
                    task.wait(0.04)
                    len = track.Length
                end
                if len <= 0.05 then len = entry.defaultLen or 0.72 end
                local frac = PE.learned[animIdStr] or entry.hitFrac or 0.45
                local targetTime = math.max(0.04, (len * frac) - track.TimePosition)
                local delayT = math.max(0, targetTime - 0.07 - (S.parry.pingComp and getPingSec() * 0.65 or 0) + (tonumber(S.parry.timingOffset) or 0))
                task.wait(delayT)
                if firedForTrack or not isAliveEpoch() or not track.IsPlaying or not S.parry.enabled then return end
                local inRange = isIncomingThreat(model, S.parry.range, S.parry.hitboxCheck)
                if inRange then
                    firedForTrack = true
                    respondToThreat(model, entry.name, entry.isHeavy, animIdStr)
                end
            end)
        end

        table.insert(conns, track.Stopped:Connect(function()
            hookedTracks[track] = nil
            for _, c in ipairs(conns) do
                pcall(function() c:Disconnect() end)
            end
        end))
    end

    local function hookCombatModel(model, isPlayer)
        if not model or not model:IsA("Model") or model == getChar() then return end
        if model.Name:sub(1, 8) == "Hurtbox_" then return end

        local function bindAnimator(animator)
            if not animator or hookedAnimators[animator] then return end
            hookedAnimators[animator] = true
            regConn(animator.AnimationPlayed:Connect(function(tr)
                attachTrack(model, tr, isPlayer)
            end))
        end

        local existing = model:FindFirstChildOfClass("Animator") or model:FindFirstChildWhichIsA("Animator", true)
        if existing then bindAnimator(existing) end
        regConn(model.DescendantAdded:Connect(function(d)
            if d:IsA("Animator") then bindAnimator(d) end
        end))

        -- Layer 3B: Boss MobCastAt attribute watcher
        if not isPlayer and not hookedBosses[model] then
            hookedBosses[model] = true
            regConn(model:GetAttributeChangedSignal("MobCastAt"):Connect(function()
                if not S.parry.enabled or not isAliveEpoch() then return end
                local mt = tostring(model:GetAttribute("MobType") or model.Name)
                local key = tostring(model:GetAttribute("MobCastKey") or "Skill")
                local cueTbl = PE.BOSS_CUE_KEYS and PE.BOSS_CUE_KEYS[mt]
                local isCue = cueTbl and cueTbl[key] == true
                local inRange = isIncomingThreat(model, (S.parry.range or 26) + 12, false)
                if inRange then
                    if S.parry.verboseLog or isCue then
                        PE.pushLog("CAST", mt, key, isCue and "Heavy Cue" or "Skill Cast")
                    end
                    scheduleDefensiveResponse(model, mt .. ":" .. key, isCue and 0.42 or 0.30, isCue, nil, (S.parry.range or 26) + 12, computeEvadeVector(getModelPos(model) or Vector3.zero))
                end
            end))
        end
    end

    local function initModelHooks()
        local mobs = Workspace:FindFirstChild("Mobs")
        if mobs then
            for _, m in ipairs(mobs:GetChildren()) do hookCombatModel(m, false) end
            regConn(mobs.ChildAdded:Connect(function(m)
                task.wait(0.05)
                if isAliveEpoch() then hookCombatModel(m, false) end
            end))
        end
        local chars = Workspace:FindFirstChild("Characters")
        if chars then
            for _, c in ipairs(chars:GetChildren()) do hookCombatModel(c, true) end
            regConn(chars.ChildAdded:Connect(function(c)
                task.wait(0.05)
                if isAliveEpoch() then hookCombatModel(c, true) end
            end))
        end
    end
    initModelHooks()

    -- ========================================================================
    -- LAYER 2: ATTACKSTATE REPLICATION WATCHER + PROJECTILE SCANNER
    -- ========================================================================
    local seenWindups = {}
    spawnLoop("ParryRepWatcher", function()
        if not S.parry.enabled or not isLocalAlive() then
            task.wait(0.12)
            return
        end
        local hrp = getHRP()
        local myPos = hrp and hrp.Position
        local srvNow = Workspace:GetServerTimeNow()
        local reps = shared and shared.replications

        if myPos and type(reps) == "table" then
            for profKey, prof in pairs(reps) do
                if type(prof) == "table" and prof.data and prof.instance ~= getChar() then
                    local endsAt = tonumber(prof.data["combat.attackWindupEndsAt"]) or 0
                    local startedAt = tonumber(prof.data["combat.attackStartedAt"]) or 0
                    if endsAt > srvNow and (endsAt - srvNow) <= 0.22 and seenWindups[profKey] ~= startedAt then
                        local model = prof.instance
                        if typeof(model) == "Instance" and model:IsA("Model") then
                            local isPlr = Players:GetPlayerFromCharacter(model) ~= nil
                            if (isPlr and not S.parry.ignorePlayers) or ((not isPlr) and not S.parry.ignoreMobs) then
                                if isIncomingThreat(model, S.parry.range, S.parry.hitboxCheck) then
                                    seenWindups[profKey] = startedAt
                                    scheduleDefensiveResponse(model, "Windup", math.max(0.02, endsAt - srvNow), false, nil, S.parry.range)
                                end
                            end
                        end
                    end
                end
            end
        end

        -- Layer 4: Fast projectile watcher in EldforgeAddonsFX
        local fxFolder = Workspace:FindFirstChild("EldforgeAddonsFX")
        if fxFolder and myPos then
            for _, obj in ipairs(fxFolder:GetChildren()) do
                if obj:IsA("BasePart") then
                    local vel = obj.AssemblyLinearVelocity
                    if vel.Magnitude > 18 then
                        local toMe = myPos - obj.Position
                        local d = toMe.Magnitude
                        if d <= 28 and toMe.Magnitude > 0.1 and vel.Unit:Dot(toMe.Unit) > 0.72 then
                            local eta = d / vel.Magnitude
                            if eta <= 0.24 then
                                respondToThreat(obj, "Projectile", false, nil, computeEvadeVector(obj.Position, vel))
                                break
                            end
                        end
                    end
                end
            end
        end

        task.wait(0.04)
    end)

    -- ========================================================================
    -- LAYER 3A: EVENTS.CLIENT & ADDONFX BOSS TELEGRAPH / OUTCOME HOOKS
    -- ========================================================================
    do
        local Events = getEvents()
        if Events and Events.Client then
            pcall(function()
                regConn(Events.Client:Connect(function(kind, path)
                    if not isAliveEpoch() then return end
                    if kind == "Effects" and type(path) == "string" then
                        if path:find("PerfectBlock", 1, true) then
                            local frac = nil
                            if lastTriggeredId and PE.animDb[lastTriggeredId] and (os.clock() - lastTriggeredClock) < 1.5 then
                                frac = PE.animDb[lastTriggeredId].hitFrac
                            end
                            PE.recordOutcome(lastTriggeredId, "PERFECT_BLOCK", frac)
                            PE.pushLog("PERF-B", "LocalPlayer", "Perfect Block!", "Triggered within 0.15s")
                        elseif path:find("PerfectDodge", 1, true) then
                            PE.recordOutcome(nil, "PERFECT_DODGE")
                            PE.pushLog("PERF-D", "LocalPlayer", "Perfect Dodge!", "Triggered within 0.20s")
                        elseif path:find("BreakBlock", 1, true) then
                            PE.recordOutcome(lastTriggeredId, "MISS")
                            PE.pushLog("BREAK", "LocalPlayer", "Guard Broken", "Durability depleted")
                        end
                    end
                end))
            end)
        end

        local addonFx = getAddonRemote("AddonFx")
        if addonFx and addonFx:IsA("RemoteEvent") then
            regConn(addonFx.OnClientEvent:Connect(function(kind, actor, sub, tbl)
                if not isAliveEpoch() then return end
                if kind == "Skill" and actor == "Boss" and type(tbl) == "table" then
                    local hrp = getHRP()
                    if not hrp then return end
                    local center = tbl.pos or tbl.center or tbl.origin or (typeof(tbl.model) == "Instance" and getModelPos(tbl.model))
                    local radius = tonumber(tbl.radius or tbl.range or 18) or 18
                    local warnTime = tonumber(tbl.time or tbl.duration or tbl.delay or 0.75) or 0.75
                    local dir = tbl.dir or tbl.look

                    if typeof(center) == "Vector3" then
                        if S.parry.visualizer then
                            if sub == "warn_line" then
                                local len = tonumber(tbl.len or tbl.range or 30) or 30
                                local w = tonumber(tbl.width or 8) or 8
                                local fwd = (typeof(dir) == "Vector3" and dir.Magnitude > 0.01) and dir.Unit or Vector3.new(0, 0, -1)
                                spawnTelegraphBox(CFrame.lookAt(center + fwd * (len * 0.5), center + fwd * len), Vector3.new(w, 2, len), Color3.fromRGB(249, 115, 22), warnTime)
                            else
                                spawnTelegraphBox(CFrame.new(center), Vector3.new(radius * 2, 2.5, radius * 2), Color3.fromRGB(248, 113, 113), warnTime, "Cylinder")
                            end
                        end

                        if S.parry.enabled then
                            local flatD = Vector3.new(hrp.Position.X - center.X, 0, hrp.Position.Z - center.Z).Magnitude
                            if flatD <= (radius + 6) then
                                local evadeV = computeEvadeVector(center, dir)
                                if S.parry.verboseLog then
                                    PE.pushLog("TELE", tostring(tbl.name or sub), ("%s r=%.0f"):format(tostring(sub), radius), ("%.2fs"):format(warnTime))
                                end
                                scheduleDefensiveResponse(tbl.model, "BossWarn:" .. tostring(sub), warnTime * 0.78, true, nil, radius + 16, evadeV)
                            end
                        end
                    end
                end
            end))
        end
    end

    -- ========================================================================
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
                pcall(function() rem:FireServer("Mash") end)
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
                    PE.pushLog("QTE", "QteKit", type(opts) == "table" and tostring(opts.Title or "Prompt") or "Prompt", ("Auto x%d"):format(cnt))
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
                    pcall(function() QteKit.Run = origRun end)
                end)
            end
        end
    end

    -- ========================================================================
    -- FLOATING DRAGGABLE MILLISECOND COMBAT LOG HUD (BeverlyParryHud)
    -- ========================================================================
    local parryHudGui, statsLbl, logLinesFrame, rowLabels = nil, nil, nil, {}
    local function ensureParryHud()
        if parryHudGui and parryHudGui.Parent then return parryHudGui end
        local parent = pcall(function() return CoreGui.Name end) and CoreGui or LocalPlayer:WaitForChild("PlayerGui")
        local sg = Instance.new("ScreenGui")
        sg.Name = "BeverlyParryHud"
        sg.ResetOnSpawn = false
        sg.IgnoreGuiInset = true
        sg.DisplayOrder = 45
        sg.Enabled = (S.parry.logHud == true)
        sg:SetAttribute("BeverlyHubOwner", "Eldforge")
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
            if type(setclipboard) == "function" then pcall(setclipboard, PE.exportLogsJSON()) end
            notify("Parry Telemetry", ok and "Exported JSON to workspace + clipboard" or "Copied JSON to clipboard", 3)
        end)
        mkBtn("Reset", -88, 42, function() PE.resetCalibrations() end)
        mkBtn("Clear", -42, 36, function()
            table.clear(PE.logs)
            PE.hudDirty = true
        end)

        -- Draggable header
        do
            local dragging, dragStart, startPos = false, nil, nil
            regConn(topBar.InputBegan:Connect(function(inp)
                if inp.UserInputType == Enum.UserInputType.MouseButton1 then
                    dragging = true; dragStart = inp.Position; startPos = frame.Position
                end
            end))
            regConn(UserInputService.InputChanged:Connect(function(inp)
                if dragging and inp.UserInputType == Enum.UserInputType.MouseMovement then
                    local d = inp.Position - dragStart
                    frame.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + d.X, startPos.Y.Scale, startPos.Y.Offset + d.Y)
                end
            end))
            regConn(UserInputService.InputEnded:Connect(function(inp)
                if inp.UserInputType == Enum.UserInputType.MouseButton1 then dragging = false end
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
        if parryHudGui then pcall(function() parryHudGui:Destroy() end) end
    end)

    spawnLoop("ParryHudSync", function()
        if S.parry.logHud then
            local hud = ensureParryHud()
            hud.Enabled = true
            if PE.hudDirty then
                PE.hudDirty = false
                if statsLbl then
                    statsLbl.Text = ("Blk:%d  PerfB:%d  Dodg:%d  PerfD:%d  Cal:%d  Anims:%d")
                        :format(PE.totalBlocks, PE.perfectBlocks, PE.totalDodges, PE.perfectDodges, PE.learnedCount, PE.catalogCount)
                end
                for i, lbl in ipairs(rowLabels) do
                    local entry = PE.logs[i]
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
-- BEVERLY HUB: ELDFORGE — 05 LOCK-ON AIM ENGINE & AUTO PROGRESSION / HEAL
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
        sg:SetAttribute("BeverlyHubOwner", "Eldforge")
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
-- BEVERLY HUB: ELDFORGE — 06 AUTO STORY QUESTS, GUILD BOARD, BOUNTY & GATHER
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
    }
    local QS = EldforgeHub.QuestsState

    -- Known item drop / resource sources for HaveItem quest objectives
    local ITEM_SOURCE_MAP = {
        slime_gel        = { kind = "Mob", target = "Slime" },
        raccoon_tail     = { kind = "Mob", target = "Raccoon" },
        wolf_fang        = { kind = "Mob", target = "Wolf" },
        goblin_ear       = { kind = "Mob", target = "Goblin Warrior" },
        boar_hide        = { kind = "Mob", target = "Boar" },
        bear_pelt        = { kind = "Mob", target = "Bear" },
        mosquito_needle  = { kind = "Mob", target = "Mosquito" },
        mantis_blade     = { kind = "Mob", target = "Mantis" },
        elite_silk       = { kind = "Mob", target = "Elite Spider" },
        pine_log         = { kind = "Tree", target = "Tree" },
        herb_moss        = { kind = "Herb", target = "Herb_moss" },
        herb_vitalcap    = { kind = "Herb", target = "Herb_vitalcap" },
        herb_pineroot    = { kind = "Herb", target = "Herb_pineroot" },
        herb_glowcap     = { kind = "Herb", target = "Herb_glowcap" },
        herb_cotton      = { kind = "Herb", target = "Herb_cotton" },
        herb_honeycomb   = { kind = "Herb", target = "Bee" },
    }

    -- Zone / NPC coordinate fallback table if NPC isn't streamed yet
    local NPC_ZONE_FALLBACK = {
        ["Bram the Guildmaster"] = Vector3.new(1657, -36, 375),
        ["Old Corvin"]           = Vector3.new(1791, -78, 217),
        ["Fern Mossgrove"]       = Vector3.new(1810, -73, 114),
        ["Captain Halvard"]      = Vector3.new(1670, -36, 320),
        ["Tobin the Stable Master"] = Vector3.new(2147, -80, 78),
        ["Nils Netmender"]       = Vector3.new(1938, -76, 42),
        ["Greta Ashford"]        = Vector3.new(1697, -19, 344),
        ["Joren Thorne"]         = Vector3.new(1695, -18, 404),
        ["Farmer Hollis"]        = Vector3.new(1997, -81, 156),
        ["Dorn Stonebeard"]      = Vector3.new(1770, -78, 190),
        ["Scout Wren"]           = Vector3.new(1313, -86, -358),
        ["Hunter Kael"]          = Vector3.new(1317, 37, 567),
        ["Rook the Trapper"]     = Vector3.new(1311, 36, 556),
        ["Hayato the Ronin"]     = Vector3.new(1377, -12, 330),
        ["Foreman Gritt"]        = Vector3.new(33, 55, 1562),
        ["Corran Vale"]          = Vector3.new(-1463, 745, -208),
        ["Mother Hesper"]        = Vector3.new(-822, 91, 104),
        ["Gravekeeper Mott"]     = Vector3.new(-1158, 78, -1676),
    }

    -- Cache RojoShared.SideQuestData cleanly
    local _sqData = nil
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

    -- SideQuests.OnClientEvent marker cache
    local activeNpcMarkers = {}
    do
        local sqEv = getAddonRemote("SideQuests")
        if sqEv and sqEv:IsA("RemoteEvent") then
            regConn(sqEv.OnClientEvent:Connect(function(kind, payload)
                if not isAliveEpoch() then return end
                if kind == "Markers" and type(payload) == "table" then
                    activeNpcMarkers = payload
                elseif kind == "QuestDone" then
                    QS.storyObjText = "Quest Completed!"
                end
            end))
        end
    end

    -- Move to NPC (live Interactive.NPCs first, fallback coordinate + terrain raycast)
    local function travelToNPC(npcName)
        if type(EldforgeHub.clearCombatHold) == "function" then
            EldforgeHub.clearCombatHold()
        end
        local inter = Workspace:FindFirstChild("Interactive")
        local npcs = inter and inter:FindFirstChild("NPCs")
        local npc = npcs and npcs:FindFirstChild(npcName)
        if npc then
            local ok, pv = pcall(function() return npc:GetPivot() end)
            if ok and pv then
                moveToCFrame(pv * CFrame.new(0, 0, -4.5), not S.ui.safeGlide)
                return true
            end
        end
        local fb = NPC_ZONE_FALLBACK[npcName]
        if fb then
            local y = findGroundY(fb.X, fb.Z, fb.Y + 250)
            moveToCFrame(CFrame.new(fb.X, y, fb.Z), not S.ui.safeGlide)
            task.wait(0.25)
            -- Check again after streaming in
            npc = npcs and npcs:FindFirstChild(npcName)
            if npc then
                local ok, pv = pcall(function() return npc:GetPivot() end)
                if ok and pv then
                    moveToCFrame(pv * CFrame.new(0, 0, -4.5), not S.ui.safeGlide)
                end
            end
            return true
        end
        return false
    end

    local function findPromptIn(inst)
        if not inst then return nil end
        if inst:IsA("ProximityPrompt") then return inst end
        return inst:FindFirstChildWhichIsA("ProximityPrompt", true)
    end

    -- ========================================================================
    -- AUTO GUILD BOARD & BOSS BOUNTY
    -- ========================================================================
    local lastGuildPoll = 0
    local lastBountyPoll = 0

    local function pollGuildBoard(forceAccept)
        local gbFn = getAddonRemote("GuildBoardFn")
        if not gbFn or not gbFn:IsA("RemoteFunction") then return nil end

        local ok, st = pcall(function() return gbFn:InvokeServer("State") end)
        if not ok or type(st) ~= "table" then return nil end

        QS.guildRank  = tostring(st.Rank or "?")
        QS.guildDone  = tonumber(st.Done) or 0
        QS.guildTotal = tonumber(st.Total) or 0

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

        local hunts = type(st.Hunts) == "table" and st.Hunts or {}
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
        local bestHunt = nil
        for _, h in ipairs(hunts) do
            if type(h) == "table" and (h.Status == "open" or h.Status == "available" or h.Status == "ready" or h.Status == nil) then
                local pref = S.quests.preferHuntType
                local allow = true
                if pref == "Non-Boss Only" and h.Boss then allow = false end
                if pref == "Boss Only" and not h.Boss then allow = false end
                if allow and h.Status ~= "done" and h.Status ~= "locked" and h.Status ~= "soon" then
                    bestHunt = h
                    break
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
    -- AUTO STORY & SIDE QUEST ENGINE HELPERS
    -- ========================================================================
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

    local function getActiveQuestObjectives()
        local out = {}
        local pd = getPlayerDataFolder()
        local qf = pd and pd:FindFirstChild("Quests")
        if not qf then return out end

        for _, qFolder in ipairs(qf:GetChildren()) do
            local reqVal = qFolder:FindFirstChild("RequirementsJSON")
            local isComp = qFolder:FindFirstChild("IsCompleted")
            if reqVal and reqVal:IsA("StringValue") then
                local ok, reqs = pcall(HttpService.JSONDecode, HttpService, reqVal.Value)
                if ok and type(reqs) == "table" then
                    for _, obj in ipairs(reqs) do
                        if type(obj) == "table" then
                            local prog = tonumber(obj.Progress) or 0
                            local goal = math.max(tonumber(obj.Goal) or tonumber(obj.Amount) or 1, 1)
                            if prog < goal then
                                table.insert(out, {
                                    questName = qFolder.Name,
                                    completed = isComp and isComp.Value == true,
                                    kind      = tostring(obj.Type or "KillEnemy"),
                                    target    = tostring(obj.Target or ""),
                                    text      = tostring(obj.Text or obj.Target or qFolder.Name),
                                    prog      = prog,
                                    goal      = goal,
                                })
                            end
                        end
                    end
                end
            end
        end
        return out
    end

    -- Find and fight a specific mob by MobType / Name cleanly
    local function fightMobType(mobTypeName)
        if not mobTypeName or mobTypeName == "" then return false end
        local low = mobTypeName:lower()
        local hrp = getHRP()
        if not hrp then return false end

        local bestMob, bestD = nil, math.huge
        for _, m in ipairs(getAllMobs(3000)) do
            local mt = tostring(m:GetAttribute("MobType") or m.Name):lower()
            local dn = getMobDisplayName(m):lower()
            if mt == low or dn == low or mt:find(low, 1, true) then
                local p = getModelPos(m)
                if p then
                    local d = (p - hrp.Position).Magnitude
                    if d < bestD then bestD = d; bestMob = m end
                end
            end
        end

        if not bestMob then
            if not S.farm.enabled and type(EldforgeHub.clearCombatHold) == "function" then
                EldforgeHub.clearCombatHold()
            end
            -- If mob isn't spawned nearby, glide toward its matching zone center
            for _, z in ipairs(ELD.ZONES) do
                if z.name == "Hearthvale" and (low == "slime" or low == "raccoon" or low == "calf") then
                    moveToCFrame(CFrame.new(z.center.X, findGroundY(z.center.X, z.center.Z, 400), z.center.Z), not S.ui.safeGlide)
                    break
                elseif z.name == "GoblinWarrens" and low:find("goblin") then
                    moveToCFrame(CFrame.new(z.center.X, findGroundY(z.center.X, z.center.Z, 400), z.center.Z), not S.ui.safeGlide)
                    break
                elseif z.name == "Fangwood" and (low == "boar" or low == "wolf" or low == "bear" or low == "tiger" or low == "buffalo") then
                    moveToCFrame(CFrame.new(z.center.X, findGroundY(z.center.X, z.center.Z, 400), z.center.Z), not S.ui.safeGlide)
                    break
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

    -- Collect nearest spot from Workspace._SideQuestSpots
    local function handleSideQuestSpots()
        local spots = Workspace:FindFirstChild("_SideQuestSpots")
        if not spots then return false end
        local hrp = getHRP()
        if not hrp then return false end

        local bestModel, bestPP, bestD = nil, nil, math.huge
        for _, child in ipairs(spots:GetChildren()) do
            local pp = findPromptIn(child)
            local p = getModelPos(child)
            if p and pp and pp.Enabled then
                local d = (p - hrp.Position).Magnitude
                if d < bestD then bestD = d; bestModel = child; bestPP = pp end
            end
        end

        if bestModel and bestPP then
            if not S.farm.enabled and type(EldforgeHub.clearCombatHold) == "function" then
                EldforgeHub.clearCombatHold()
            end
            local p = getModelPos(bestModel)
            moveToCFrame(CFrame.new(p + Vector3.new(0, 2, 3)), not S.ui.safeGlide)
            task.wait(0.15)
            triggerPrompt(bestPP, math.min(bestPP.HoldDuration or 0.5, 1.5))
            return true
        end
        return false
    end

    -- Talk & Accept/Begin offer from a SideQuest NPC
    local function talkAndAcceptSideQuest(npcName, specificQuestId)
        local sqFn = getAddonRemote("SideQuestsFn")
        if not sqFn or not sqFn:IsA("RemoteFunction") then return false, "No SideQuestsFn" end

        travelToNPC(npcName)
        task.wait(0.2)
        local ok, dlg = pcall(function() return sqFn:InvokeServer("Talk", npcName) end)
        if not ok or type(dlg) ~= "table" then
            return false, "Talk failed"
        end
        if dlg.Kind == "Offer" and S.quests.autoAcceptQuests then
            local qid = dlg.QuestId or specificQuestId
            if qid then
                local okA, resA = pcall(function() return sqFn:InvokeServer("Accept", qid) end)
                if okA and type(resA) == "table" and resA.Ok then
                    notify("Auto Story Quest", "Accepted: " .. tostring(dlg.Title or qid), 3)
                    return true, "Accepted " .. tostring(qid)
                end
            end
        elseif dlg.Kind == "Begin" and S.quests.autoMiniEvents then
            local qid = dlg.QuestId or specificQuestId
            if qid then
                local okB, resB = pcall(function() return sqFn:InvokeServer("Begin", qid) end)
                if okB and type(resB) == "table" and resB.Ok then
                    notify("Auto Story Quest", "Started: " .. tostring(dlg.Title or qid), 3)
                    return true, "Started " .. tostring(qid)
                end
            end
        end
        return false, tostring(dlg.Kind or "None")
    end

    function EldforgeHub.acceptSpecificStoryQuest(optionLabel)
        local qid = tostring(optionLabel or ""):match("%(([^%)]+)%)$") or tostring(optionLabel or "")
        local sqd = getSideQuestData()
        local q = sqd and sqd.Quests and sqd.Quests[qid]
        if not q then
            notify("Story Quest", "Select a valid Story Quest first", 3)
            return
        end
        local prevAccept, prevBegin = S.quests.autoAcceptQuests, S.quests.autoMiniEvents
        S.quests.autoAcceptQuests = true
        S.quests.autoMiniEvents = true
        local ok, msg = talkAndAcceptSideQuest(q.Giver, q.Id or qid)
        S.quests.autoAcceptQuests, S.quests.autoMiniEvents = prevAccept, prevBegin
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
    local storyCursorIdx = 1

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
        local allowTutorial = (mode == "Auto All (Tutorial + Story + Guild)" or mode == "Tutorial Only")
        local allowStory    = (mode == "Auto All (Tutorial + Story + Guild)" or mode == "Story / Side Quests Only")
        local allowGuild    = (mode == "Auto All (Tutorial + Story + Guild)" or mode == "Guild Hunts Only")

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

        -- Phase B: Active Interact Spots (_SideQuestSpots)
        if S.quests.autoInteractSpots and handleSideQuestSpots() then
            QS.storyQuestName = "Side Quest Spot"
            QS.storyObjText = "Interacting with quest spot"
            task.wait(0.25)
            return
        end

        -- Phase C: Active Quests from PlayerData.Quests
        local activeObjs = getActiveQuestObjectives()
        if #activeObjs > 0 then
            local obj = activeObjs[1]
            QS.storyQuestName = obj.questName
            QS.storyObjText   = ("%s: %s (%d/%d)"):format(obj.kind, obj.text, obj.prog, obj.goal)

            if obj.kind == "KillEnemy" or obj.kind == "KillMob" or obj.kind == "Kill" then
                fightMobType(obj.target)
                task.wait(0.18)
                return
            elseif obj.kind == "Talk" and S.quests.autoTurnIn then
                talkAndAcceptSideQuest(obj.target)
                task.wait(0.45)
                return
            elseif obj.kind == "HaveItem" or obj.kind == "Collect" then
                local src = ITEM_SOURCE_MAP[obj.target]
                if src then
                    if src.kind == "Mob" then
                        fightMobType(src.target)
                        task.wait(0.18)
                        return
                    elseif src.kind == "Herb" or src.kind == "Tree" then
                        local hrpNow = getHRP()
                        local myPos = hrpNow and hrpNow.Position
                        local folder = (src.kind == "Herb") and Workspace:FindFirstChild("HerbNodes")
                            or (Workspace:FindFirstChild("Spawners") and Workspace.Spawners:FindFirstChild("Resources") and Workspace.Spawners.Resources:FindFirstChild("Trees"))
                        if folder and myPos then
                            local bestNode, bestPP, bestD = nil, nil, math.huge
                            local tLow = src.target:lower()
                            for _, node in ipairs(folder:GetChildren()) do
                                local hp = tonumber(node:GetAttribute("Health"))
                                if not hp or hp > 0 then
                                    local pp = findPromptIn(node)
                                    local p = getModelPos(node)
                                    if pp and pp.Enabled and p and (src.kind == "Tree" or node.Name:lower():find(tLow, 1, true)) then
                                        local d = (p - myPos).Magnitude
                                        if d < bestD then bestD = d; bestNode = node; bestPP = pp end
                                    end
                                end
                            end
                            if bestNode and bestPP then
                                if not S.farm.enabled and type(EldforgeHub.clearCombatHold) == "function" then
                                    EldforgeHub.clearCombatHold()
                                end
                                local nPos = getModelPos(bestNode)
                                moveToCFrame(CFrame.new(nPos + Vector3.new(0, 2.5, 3)), not S.ui.safeGlide)
                                if src.kind == "Tree" then
                                    pcall(function() bestPP:InputHoldBegin() end)
                                    local t0 = os.clock()
                                    while isAliveEpoch() and S.quests.autoStoryQuest and bestNode.Parent do
                                        local hp = tonumber(bestNode:GetAttribute("Health"))
                                        if (hp and hp <= 0) or not bestPP.Enabled or (os.clock() - t0) > 10 then break end
                                        task.wait(0.25)
                                    end
                                    pcall(function() bestPP:InputHoldEnd() end)
                                else
                                    triggerPrompt(bestPP, math.min(bestPP.HoldDuration or 0.1, 1.0))
                                end
                                task.wait(0.2)
                                return
                            end
                        end
                    end
                end
            end
        end

        -- Phase D: Eligible Next Story / Side Quest in SideQuestData.Order (1..27)
        if allowStory then
            local doneMap = getCompletedSideQuestSet()
            local sqd = getSideQuestData()
            local myLv = tonumber(getStatVal("Level")) or 0
            if type(sqd) == "table" and type(sqd.Order) == "table" and (now - lastStoryNpcCheck) >= 3.0 then
                lastStoryNpcCheck = now
                local nOrder = #sqd.Order
                for offset = 0, nOrder - 1 do
                    local idx = ((storyCursorIdx - 1 + offset) % nOrder) + 1
                    local qid = sqd.Order[idx]
                    local q = sqd.Quests and sqd.Quests[qid]
                    if q and not doneMap[qid] and myLv >= (tonumber(q.MinLevel) or 1) then
                        QS.storyQuestName = tostring(q.Name or qid)
                        QS.storyObjText   = "Talking to " .. tostring(q.Giver)
                        local accepted = talkAndAcceptSideQuest(q.Giver, qid)
                        storyCursorIdx = (idx % nOrder) + 1
                        if accepted then
                            task.wait(0.35)
                            return
                        end
                        break -- Check one NPC per 3s cycle to avoid teleport ping-pong
                    end
                end
            end
        end

        -- Phase E: Guild Board Hunt (when mode includes Guild OR fallback leveling when side quests locked by level)
        if allowGuild or (S.quests.fallbackGuildLvl and mode == "Story / Side Quests Only") then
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
    -- AUTO GATHER (TREES, ORES, HERBS, COIN CHESTS, RELICS & SATCHELS)
    -- ========================================================================
    local function collectGatherTargets()
        local myPos = getHRP() and getHRP().Position
        if not myPos then return {} end
        local maxD = tonumber(S.gather.scanRange) or 1500
        local list = {}

        local function pushNode(inst, kind, pos, pp, isHoldResource)
            if not pos then return end
            local d = (pos - myPos).Magnitude
            if d <= maxD then
                table.insert(list, { inst = inst, kind = kind, pos = pos, dist = d, prompt = pp, isHold = isHoldResource })
            end
        end

        if S.gather.coinChests then
            local decor = Workspace:FindFirstChild("EldforgeAddonsDecor")
            local chests = decor and decor:FindFirstChild("GoblinCoinChests")
            if chests then
                local srvNow = Workspace:GetServerTimeNow()
                for _, ch in ipairs(chests:GetChildren()) do
                    local readyAt = tonumber(ch:GetAttribute("ChestReadyAt")) or 0
                    if readyAt <= srvNow then
                        local pp = findPromptIn(ch)
                        if pp and pp.Enabled then
                            pushNode(ch, "CoinChest", getModelPos(ch), pp, false)
                        end
                    end
                end
            end
        end

        if S.gather.relicsDrops then
            for _, folderName in ipairs({ "RelicSpawns", "RaidSatchelDrops" }) do
                local f = Workspace:FindFirstChild(folderName)
                if f then
                    for _, item in ipairs(f:GetChildren()) do
                        local pp = findPromptIn(item)
                        local p = getModelPos(item)
                        if p then pushNode(item, folderName, p, pp, false) end
                    end
                end
            end
        end

        if S.gather.herbs then
            local hf = Workspace:FindFirstChild("HerbNodes")
            if hf then
                for _, node in ipairs(hf:GetChildren()) do
                    local pp = findPromptIn(node)
                    if pp and pp.Enabled then pushNode(node, "Herb", getModelPos(node), pp, false) end
                end
            end
        end

        local spawners = Workspace:FindFirstChild("Spawners")
        local res = spawners and spawners:FindFirstChild("Resources")
        if res then
            if S.gather.ores then
                local ores = res:FindFirstChild("Ores")
                if ores then
                    for _, ore in ipairs(ores:GetChildren()) do
                        local hp = tonumber(ore:GetAttribute("Health"))
                        if not hp or hp > 0 then
                            local pp = findPromptIn(ore)
                            if pp and pp.Enabled then pushNode(ore, "Ore", getModelPos(ore), pp, true) end
                        end
                    end
                end
            end
            if S.gather.trees then
                local trees = res:FindFirstChild("Trees")
                if trees then
                    for _, tr in ipairs(trees:GetChildren()) do
                        local hp = tonumber(tr:GetAttribute("Health"))
                        if not hp or hp > 0 then
                            local pp = findPromptIn(tr)
                            if pp and pp.Enabled then pushNode(tr, "Tree", getModelPos(tr), pp, true) end
                        end
                    end
                end
            end
        end

        table.sort(list, function(a, b) return a.dist < b.dist end)
        return list
    end

    spawnLoop("AutoGather", function()
        if not S.gather.enabled or EldforgeHub.Combat.playerGuardPaused then
            task.wait(0.35)
            return
        end
        if not isLocalAlive() then task.wait(0.3); return end

        local nodes = collectGatherTargets()
        local target = nodes[1]
        if not target then
            task.wait(0.6)
            return
        end

        local yOff = (S.gather.stealthUnder and not target.isHold) and -5.5 or 2.5
        local destCF = CFrame.new(target.pos + Vector3.new(0, yOff, 3))
        local okMove = moveToCFrame(destCF, not S.gather.glideNodes)
        if not okMove or not S.gather.enabled or not target.inst.Parent then
            task.wait(0.15)
            return
        end

        if target.prompt and target.prompt.Parent then
            if target.isHold then
                local startHp = tonumber(target.inst:GetAttribute("Health")) or 20
                local t0 = os.clock()
                pcall(function() target.prompt:InputHoldBegin() end)
                while isAliveEpoch() and S.gather.enabled and target.inst.Parent do
                    local hpNow = tonumber(target.inst:GetAttribute("Health"))
                    if hpNow and hpNow <= 0 then break end
                    if not target.prompt.Enabled then break end
                    if (os.clock() - t0) > 12 then break end
                    local hrp = getHRP()
                    if hrp and (hrp.Position - target.pos).Magnitude > 14 then
                        hrp.CFrame = CFrame.new(target.pos + Vector3.new(0, 2.5, 3))
                    end
                    task.wait(0.25)
                end
                pcall(function() target.prompt:InputHoldEnd() end)
                local endHp = tonumber(target.inst:GetAttribute("Health"))
                if not target.inst.Parent or (endHp and endHp < startHp) then
                    QS.nodesGathered = QS.nodesGathered + 1
                end
            else
                triggerPrompt(target.prompt, math.min(target.prompt.HoldDuration or 0.1, 1.2))
                if target.kind == "CoinChest" then
                    QS.chestsLooted = QS.chestsLooted + 1
                else
                    QS.nodesGathered = QS.nodesGathered + 1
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
        end

        task.wait(0.2)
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
                local pos = getModelPos(ch)
                if pos then
                    moveToCFrame(CFrame.new(pos + Vector3.new(0, 2, 2)), not S.ui.safeGlide)
                    task.wait(0.12)
                    triggerPrompt(pp, math.min(pp.HoldDuration or 0.1, 0.8))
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
-- BEVERLY HUB: ELDFORGE — 07 AUTO FISHING & WORLD TELEPORTS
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
-- BEVERLY HUB: ELDFORGE — 08 PLAYER MODS, AC SAFETY, GUARD & DRAWING ESP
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
    local function ensureNamecallHook()
        _G.__BeverlyMovementReportState = function()
            local movement = EldforgeHub.Combat and EldforgeHub.Combat.movement
            local automatic = S.farm.movementGuard and movement and os.clock() < (movement.guardUntil or 0)
            return isAliveEpoch() and (S.player.acReportGuard or automatic)
        end
        if type(filtergc) ~= "function" or type(hookfunction) ~= "function" or type(restorefunction) ~= "function" then return false end
        if _G.__BeverlyMovementReportHookVersion ~= 2 then
            for fn in pairs(_G.__BeverlyMovementReportHooks or {}) do pcall(restorefunction, fn) end
            _G.__BeverlyMovementReportHooks = {}
            if _G.__BeverlyMovementReportStats then _G.__BeverlyMovementReportStats.installed = {} end
            _G.__BeverlyMovementReportHookVersion = 2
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
        }) do
            local name, guardName, mode = entry[1], entry[2], entry[3]
            local ok, err = pcall(function()
                for _, fn in ipairs(filtergc("function", { Name = name }, false)) do
                    if debug.info(fn, "s") == prefix .. guardName and not hooks[fn] then
                        local original
                        original = hookfunction(fn, function(...)
                            local state = _G.__BeverlyMovementReportState
                            local owner = mode == "weapon" and select(1, ...) or nil
                            if type(state) == "function" and state() and (mode ~= "weapon" or owner == LocalPlayer) then
                                stats.blocked = stats.blocked + 1
                                local key = guardName .. "/" .. name
                                stats.byScript[key] = (stats.byScript[key] or 0) + 1
                                if mode == "skip" then return true end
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
        EldforgeHub.MovementReportStats = stats
        return stats.installed["MoveWatchK2611h/send"] == true and stats.installed["StandStillK2511p/skipChar"] == true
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
        if not isAliveEpoch() or not S.player.noFallDmg or S.player.flyEnabled then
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

    -- ========================================================================
    -- 2. WALKSPEED, JUMPHEIGHT, FLIGHT, NOCLIP, STAMINA, NO DASH CD, ZOOM/FOV
    -- ========================================================================
    local function setCharNoclip(state)
        setNoclipOwner("Player", state)
    end
    regCleanup(function() setCharNoclip(false) end)

    local prevFlyOn = false
    local function stopFlightCleanly()
        local hrp = getHRP()
        setPhysicsHold("Fly", false)
        if hrp then hrp.AssemblyLinearVelocity = Vector3.zero end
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

    local BIND_PLAYER = "BeverlyEldforgePlayer_" .. tostring(EldforgeHub.Epoch)
    RunService:BindToRenderStep(BIND_PLAYER, Enum.RenderPriority.Character.Value + 1, function(dt)
        if not isAliveEpoch() then return end

        local char = getChar()
        local hum  = getHum(char)
        local hrp  = getHRP(char)
        local cam  = Workspace.CurrentCamera

        -- WalkSpeed / JumpHeight
        if hum and hum.Health > 0 then
            if S.player.wsEnabled then
                hum.WalkSpeed = tonumber(S.player.walkSpeed) or 32
            end
            if S.player.jhEnabled then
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

        -- AC-Safe CFrame Flight (Zero banned BodyVelocity/LinearVelocity movers!)
        if S.player.flyEnabled and hrp and hum and cam then
            if not prevFlyOn then
                EldforgeHub.cancelMove()
            end
            prevFlyOn = true
            releaseFallExemption()
            setPhysicsHold("Fly", true)
            setCharNoclip(true)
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
            local stepPos = hrp.Position
            if dir.Magnitude > 0.05 then
                stepPos = stepPos + dir.Unit * (spd * math.min(dt, 0.06))
            end
            local flatCam = cam.CFrame.LookVector
            local flatDir = Vector3.new(flatCam.X, 0, flatCam.Z)
            local lookGoal = (flatDir.Magnitude > 0.05) and (stepPos + flatDir) or (stepPos + Vector3.new(0, 0, -1))
            hrp.CFrame = CFrame.lookAt(stepPos, lookGoal)
        else
            if prevFlyOn then
                prevFlyOn = false
                stopFlightCleanly()
            end
            setCharNoclip(S.player.noclip == true)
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
-- BEVERLY HUB: ELDFORGE — 09 SERVER HOP, WEBHOOK, CODES, RADAR HUD & UNLOAD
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
            username = "Beverly Hub · Eldforge",
            embeds = {
                {
                    title       = tostring(title or "Event"),
                    description = tostring(desc or ""),
                    color       = tonumber(colorDec) or 10742325,
                    footer      = { text = ("Player: %s | Place: %s"):format(LocalPlayer.Name, tostring(game.PlaceId)) },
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
        sg:SetAttribute("BeverlyHubOwner", "Eldforge")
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

-- ============================================================================
-- BEVERLY HUB: ELDFORGE — 10 UI BUILDER (BEVERLYLIB, SAVEMANAGER & STATUS)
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
    EldforgeHub.regConn(RunService.RenderStepped:Connect(function(dt)
        if dt > 0.001 then
            curFps = curFps * 0.9 + (1 / dt) * 0.1
        end
    end))

    local Window = Library:CreateWindow({
        Title                  = "Beverly Hub",
        Version                = "ELDFORGE v" .. S.version,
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
        ToggleButtonIcon       = "layout-grid",
        Resizable              = true,
        NotifySide             = S.ui.notifySide or "Right",
        ToggleKeybind          = Enum.KeyCode.RightShift,
    })
    EldforgeHub.Window = Window
    applyTheme(S.ui.theme)

    if Library.ScreenGui then
        pcall(function() Library.ScreenGui:SetAttribute("BeverlyHubOwner", "Eldforge") end)
    end
    pcall(function() Window:SetScriptStatus("Running", "Initialized") end)

    -- Shared multi-dropdown helper
    local function bindMulti(box, id, text, tbl, key, keysOrder, tooltip)
        local defMap = {}
        for _, k in ipairs(keysOrder) do
            if tbl[key][k] then defMap[k] = true end
        end
        return box:AddDropdown(id, {
            Text    = text,
            Values  = keysOrder,
            Default = defMap,
            Multi   = true,
            Tooltip = tooltip,
            Callback = function(valMap)
                if type(valMap) ~= "table" then return end
                for _, k in ipairs(keysOrder) do
                    tbl[key][k] = (valMap[k] == true)
                end
            end,
        })
    end

    -- Categories matching Four Blues sleek organization
    local catCombat   = Window:AddCategory("Combat")
    local catWorld    = Window:AddCategory("World")
    local catVisuals  = Window:AddCategory("Visuals")
    local catPlayer   = Window:AddCategory("Character")
    local catSettings = Window:AddCategory("Settings")

    -- ========================================================================
    -- TAB 1: FARM (COMBAT -> FARM)
    -- ========================================================================
    local tabFarm = catCombat:AddTab("Farm", "sword", "Mob & Boss Auto Farm, Weapon Rotation & InstaKill")
    local gbFarmMain   = tabFarm:AddLeftGroupbox("Mob & Boss Farm")
    local gbFarmAction = tabFarm:AddRightGroupbox("Combat Rotation & Skills")
    local gbInstaKill  = tabFarm:AddRightGroupbox("InstaKill & Ownership")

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
        Text = "Target Mode",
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
        Text = "Zone Filter",
        Default = S.farm.selectedZone,
        Values = zoneNames,
        Callback = function(v) S.farm.selectedZone = v end,
    })

    gbFarmMain:AddDropdown("FarmPosMode", {
        Text = "Attack Position",
        Default = S.farm.posMode,
        Values = { "Behind", "Above", "Below", "Stand Front" },
        Callback = function(v) S.farm.posMode = v end,
    })
    gbFarmMain:AddSlider("FarmDist", {
        Text = "Offset Distance", Default = S.farm.dist, Min = 2, Max = 30, Rounding = 1, Suffix = " studs",
        Callback = function(v) S.farm.dist = v end,
    })
    gbFarmMain:AddSlider("FarmScanRange", {
        Text = "Scan Radius", Default = S.farm.scanRange, Min = 50, Max = 2500, Rounding = 0, Suffix = " studs",
        Callback = function(v) S.farm.scanRange = v end,
    })

    gbFarmMain:AddDivider()
    local tgSkyHeal = gbFarmMain:AddToggle("FarmSkyHeal", {
        Text = "Sky Retreat Heal", Default = S.farm.skyHeal,
        Tooltip = "Glides safely into the sky when HP gets low until healed",
        Callback = function(v) S.farm.skyHeal = v end,
    })
    local depSky = gbFarmMain:AddDependencyBox()
    depSky:SetupDependencies({ { tgSkyHeal, true } })
    depSky:AddSlider("FarmHealPct",   { Text = "Retreat Below", Default = S.farm.healPct, Min = 10, Max = 75, Rounding = 0, Suffix = "%", Callback = function(v) S.farm.healPct = v end })
    depSky:AddSlider("FarmResumePct", { Text = "Resume Above",  Default = S.farm.resumePct, Min = 40, Max = 100, Rounding = 0, Suffix = "%", Callback = function(v) S.farm.resumePct = v end })

    gbFarmMain:AddDivider()
    local bossNameList = {}
    for _, b in ipairs(ELD.BOSSES) do table.insert(bossNameList, b.name) end
    gbFarmMain:AddToggle("FarmBossRoute", {
        Text = "Auto Boss Route", Default = S.farm.bossRoute,
        Tooltip = "Travels automatically to selected boss spawns when no mob in range",
        Callback = function(v) S.farm.bossRoute = v end,
    })
    bindMulti(gbFarmMain, "FarmBossTargets", "Boss Route Targets", S.farm, "bossTargets", bossNameList, "Select bosses to cycle")

    local lblFarmStatus = gbFarmMain:AddLabel("Status: Idle", true)
    gbFarmMain:AddToggle("FarmMovementGuard", {
        Text = "Automatic Movement Report Guard", Default = S.farm.movementGuard,
        Tooltip = "Scopes client movement-report suppression to auto movement and a short stop grace; not a server-side guarantee",
        Callback = function(v) S.farm.movementGuard = v end,
    })

    -- Combat Rotation Right Box
    gbFarmAction:AddToggle("AutoEquipWep",  { Text = "Auto Equip Weapon", Default = S.farm.autoEquip, Callback = function(v) S.farm.autoEquip = v end })
    gbFarmAction:AddToggle("AutoAttackM1",  { Text = "Auto Primary Attack", Default = S.farm.autoAttack, Callback = function(v) S.farm.autoAttack = v end })
    local tgFastM1 = gbFarmAction:AddToggle("FastM1", {
        Text = "Fast M1 / Rapid Fire", Default = S.farm.fastM1,
        Tooltip = "Pulses melee/bow/staff attacks rapidly even manually",
        Callback = function(v)
            S.farm.fastM1 = v
            if v then EldforgeHub.resetCombatMovement() end
        end,
    })
    tgFastM1:AddKeyPicker("FastM1Key", { Default = "None", Mode = "Toggle", Text = "Fast M1", NoUI = false, Callback = function(v) tgFastM1:SetValue(v) end })
    gbFarmAction:AddSlider("FastM1Rate", { Text = "Rapid Interval", Default = S.farm.fastM1Rate, Min = 0.06, Max = 0.50, Rounding = 2, Suffix = " s", Callback = function(v) S.farm.fastM1Rate = v end })
    gbFarmAction:AddToggle("BowAutoAim", {
        Text = "Bow Auto Aim", Default = S.farm.bowAutoAim,
        Tooltip = "Aims bow shots at combat targets, including when Lock-On is off",
        Callback = function(v) S.farm.bowAutoAim = v end,
    })
    gbFarmAction:AddSlider("BowChargeSec", {
        Text = "Bow Charge Duration", Default = S.farm.bowChargeSec,
        Min = 0.45, Max = 1.50, Rounding = 2, Suffix = " s",
        Tooltip = "Hold duration before firing; around 1.40 s reaches full charge",
        Callback = function(v) S.farm.bowChargeSec = v end,
    })
    gbFarmAction:AddToggle("AutoHeavy",     { Text = "Auto Heavy / Special", Default = S.farm.autoHeavy, Callback = function(v) S.farm.autoHeavy = v end })
    gbFarmAction:AddToggle("AutoSkills",    { Text = "Auto Class & Weapon Skills", Default = S.farm.autoSkills, Callback = function(v) S.farm.autoSkills = v end })
    gbFarmAction:AddToggle("AutoWeaponArt", { Text = "Auto Weapon Art", Default = S.farm.autoWeaponArt, Callback = function(v) S.farm.autoWeaponArt = v end })
    gbFarmAction:AddToggle("AutoRaceSkill", { Text = "Auto Race Skill", Default = S.farm.autoRaceSkill, Callback = function(v) S.farm.autoRaceSkill = v end })
    gbFarmAction:AddToggle("AutoSpirit",    { Text = "Auto Forge Spirit Attack", Default = S.farm.autoSpirit, Callback = function(v) S.farm.autoSpirit = v end })

    -- InstaKill Box
    gbInstaKill:AddToggle("InstaKillEnabled", {
        Text = "InstaKill (Net-Owned Mobs)", Default = S.farm.instaKill,
        Tooltip = "Forces net-owned mobs to die or void instantly",
        Callback = function(v) S.farm.instaKill = v end,
    })
    gbInstaKill:AddDropdown("InstaKillMode", {
        Text = "Kill Method", Default = S.farm.instaKillMode,
        Values = { "Hybrid", "HP Zero", "Void Drop" },
        Callback = function(v) S.farm.instaKillMode = v end,
    })
    gbInstaKill:AddToggle("InstaKillVis", {
        Text = "Ownership Visualizer", Default = S.farm.instaKillVis,
        Tooltip = "Green = Owned (instant), Red = Unowned",
        Callback = function(v) S.farm.instaKillVis = v end,
    })

    -- ========================================================================
    -- TAB 2: PARRY (COMBAT -> PARRY)
    -- ========================================================================
    local tabParry = catCombat:AddTab("Parry", "shield", "4-Layer Auto Parry, Dodge, PowerClash, QTE Solver & Telemetry")
    local gbParryCore   = tabParry:AddLeftGroupbox("Defense Engine")
    local gbParryTuning = tabParry:AddRightGroupbox("Timing & Filtering")
    local gbParryClash  = tabParry:AddRightGroupbox("PowerClash & QTE Automation")

    local tgParry = gbParryCore:AddToggle("ParryEnabled", {
        Text = "Auto Parry / Dodge", Default = S.parry.enabled,
        Tooltip = "Blocks (0.15s Perfect Window) or Dodges (0.20s Perfect Window) incoming attacks",
        Callback = function(v) S.parry.enabled = v end,
    })
    tgParry:AddKeyPicker("ParryKey", { Default = "None", Mode = "Toggle", Text = "Auto Parry", Callback = function(v) tgParry:SetValue(v) end })

    gbParryCore:AddDropdown("ParryMode", {
        Text = "Defense Style", Default = S.parry.mode,
        Values = { "Block & Perfect", "Dodge Only", "Block Then Dodge", "Smart (Cue+Evade)" },
        Callback = function(v) S.parry.mode = v end,
    })
    gbParryCore:AddSlider("ParryRange", { Text = "Detection Range", Default = S.parry.range, Min = 10, Max = 70, Rounding = 0, Suffix = " studs", Callback = function(v) S.parry.range = v end })
    gbParryCore:AddToggle("ParryFaceAttacker", { Text = "Face Attacker on Block", Default = S.parry.faceAttacker, Callback = function(v) S.parry.faceAttacker = v end })
    gbParryCore:AddToggle("ParrySmartEvade",   { Text = "Smart Evade Boss AoEs", Default = S.parry.smartEvade, Callback = function(v) S.parry.smartEvade = v end })
    gbParryCore:AddToggle("ParryVisualizer",   { Text = "3D Telegraph Visualizer", Default = S.parry.visualizer, Callback = function(v) S.parry.visualizer = v end })
    gbParryCore:AddToggle("ParryLogHud",       { Text = "Floating Telemetry HUD", Default = S.parry.logHud, Callback = function(v) S.parry.logHud = v end })
    gbParryCore:AddToggle("ParryVerbose",      { Text = "Verbose Cue Logs", Default = S.parry.verboseLog, Callback = function(v) S.parry.verboseLog = v end })
    local lblParryStats = gbParryCore:AddLabel("AnimDB: 0 | PerfB: 0 | PerfD: 0", true)

    gbParryTuning:AddSlider("ParryOffset", { Text = "Timing Offset", Default = S.parry.timingOffset, Min = -0.18, Max = 0.18, Rounding = 2, Suffix = " s", Callback = function(v) S.parry.timingOffset = v end })
    gbParryTuning:AddSlider("ParryReact",  { Text = "Humanize Delay", Default = S.parry.reactionDelay, Min = 0.00, Max = 0.15, Rounding = 2, Suffix = " s", Callback = function(v) S.parry.reactionDelay = v end })
    gbParryTuning:AddSlider("ParryHoldMs", { Text = "Block Hold Duration", Default = S.parry.holdMs, Min = 90, Max = 260, Rounding = 0, Suffix = " ms", Callback = function(v) S.parry.holdMs = v end })
    gbParryTuning:AddToggle("ParryPingComp",  { Text = "Ping Compensation", Default = S.parry.pingComp, Callback = function(v) S.parry.pingComp = v end })
    gbParryTuning:AddToggle("ParryHitboxChk", { Text = "Angle & Range Filter", Default = S.parry.hitboxCheck, Callback = function(v) S.parry.hitboxCheck = v end })
    gbParryTuning:AddToggle("ParryMultiAtk",  { Text = "Multi-Attacker Fast Reset", Default = S.parry.multiAttacker, Callback = function(v) S.parry.multiAttacker = v end })
    gbParryTuning:AddToggle("ParryIgnoreMobs",{ Text = "Ignore Mobs", Default = S.parry.ignoreMobs, Callback = function(v) S.parry.ignoreMobs = v end })
    gbParryTuning:AddToggle("ParryIgnorePlrs",{ Text = "Ignore Players", Default = S.parry.ignorePlayers, Callback = function(v) S.parry.ignorePlayers = v end })
    gbParryTuning:AddButton({ Text = "Export Calibration & Logs", Func = function()
        local ok = PE.saveLogsToFile()
        if type(setclipboard) == "function" then pcall(setclipboard, PE.exportLogsJSON()) end
        notify("Parry Logs", ok and "Saved JSON + copied clipboard!" or "Copied JSON to clipboard!", 3)
    end })
    gbParryTuning:AddButton({ Text = "Reset Learned Calibration", DoubleClick = true, Func = function() PE.resetCalibrations() end })

    gbParryClash:AddToggle("AutoClash", { Text = "Auto PowerClash Mash", Default = S.parry.autoClash, Callback = function(v) S.parry.autoClash = v end })
    gbParryClash:AddSlider("ClashRate", { Text = "Clash Mash Rate", Default = S.parry.clashRate, Min = 8, Max = 40, Rounding = 0, Suffix = "/s", Callback = function(v) S.parry.clashRate = v end })
    gbParryClash:AddToggle("AutoQte",   { Text = "Auto Complete QTEs", Default = S.parry.autoQte, Tooltip = "Solves QteKit prompts (Fishing, Ambush, Boss QTE)", Callback = function(v) S.parry.autoQte = v end })
    gbParryClash:AddToggle("QteInstant",{ Text = "Instant QTE Solve", Default = S.parry.qteInstant, Callback = function(v) S.parry.qteInstant = v end })

    -- ========================================================================
    -- TAB 3: LOCK-ON (COMBAT -> LOCK-ON)
    -- ========================================================================
    local tabLock = catCombat:AddTab("Lock-On", "crosshair", "Camera Lock, Bow/Staff/Skill Aim Redirect & Reticle")
    local gbLockCore = tabLock:AddLeftGroupbox("Targeting & Prediction")
    local gbLockVis  = tabLock:AddRightGroupbox("Filters & Visuals")

    local tgLock = gbLockCore:AddToggle("LockEnabled", {
        Text = "Enable Lock-On", Default = S.lockon.enabled,
        Callback = function(v)
            S.lockon.enabled = v
            if not v and EldforgeHub.LockState then EldforgeHub.LockState.target = nil end
        end,
    })
    EldforgeHub.Toggles.LockEnabled = tgLock
    tgLock:AddKeyPicker("LockKey", { Default = "None", Mode = "Toggle", Text = "Lock-On Toggle", Callback = function() EldforgeHub.toggleLockOnTarget() end })

    gbLockCore:AddToggle("LockCamLock",    { Text = "Camera Lock", Default = S.lockon.camLock, Callback = function(v) S.lockon.camLock = v end })
    gbLockCore:AddToggle("LockFaceTarget", { Text = "Face Character to Target", Default = S.lockon.faceTarget, Callback = function(v) S.lockon.faceTarget = v end })
    gbLockCore:AddToggle("LockSkillAim",   { Text = "Bow / Staff / Skill Aim", Default = S.lockon.skillAim, Tooltip = "Hooks MouseHitUtil so arrows, beams & skills home onto target", Callback = function(v) S.lockon.skillAim = v end })
    gbLockCore:AddDropdown("LockPool",     { Text = "Target Pool", Default = S.lockon.pool, Values = { "Mobs & Players", "Mobs Only", "Players Only", "Bosses Only" }, Callback = function(v) S.lockon.pool = v end })
    gbLockCore:AddDropdown("LockPriority", { Text = "Priority", Default = S.lockon.priority, Values = { "Cursor", "Distance", "Lowest HP" }, Callback = function(v) S.lockon.priority = v end })
    gbLockCore:AddDropdown("LockAimPart",  { Text = "Aim Part", Default = S.lockon.aimPart, Values = { "HumanoidRootPart", "Head", "Torso" }, Callback = function(v) S.lockon.aimPart = v end })
    gbLockCore:AddSlider("LockSmooth",     { Text = "Camera Smoothness", Default = S.lockon.smooth, Min = 0.08, Max = 1.0, Rounding = 2, Callback = function(v) S.lockon.smooth = v end })
    gbLockCore:AddSlider("LockMaxDist",    { Text = "Max Lock Distance", Default = S.lockon.maxDist, Min = 40, Max = 800, Rounding = 0, Suffix = " studs", Callback = function(v) S.lockon.maxDist = v end })
    gbLockCore:AddSlider("LockFovRadius",  { Text = "Cursor FOV Radius", Default = S.lockon.fovRadius, Min = 40, Max = 600, Rounding = 0, Suffix = " px", Callback = function(v) S.lockon.fovRadius = v end })

    gbLockVis:AddToggle("LockPredict",    { Text = "Velocity Prediction", Default = S.lockon.predict, Callback = function(v) S.lockon.predict = v end })
    gbLockVis:AddToggle("LockPingComp",   { Text = "Ping Lead", Default = S.lockon.pingComp, Callback = function(v) S.lockon.pingComp = v end })
    gbLockVis:AddToggle("LockLOS",        { Text = "Line of Sight Check", Default = S.lockon.losCheck, Callback = function(v) S.lockon.losCheck = v end })
    gbLockVis:AddToggle("LockIgnFriends", { Text = "Ignore Friends", Default = S.lockon.ignoreFriends, Callback = function(v) S.lockon.ignoreFriends = v end })
    gbLockVis:AddToggle("LockIgnGuild",   { Text = "Ignore Same Guild", Default = S.lockon.ignoreGuild, Callback = function(v) S.lockon.ignoreGuild = v end })
    gbLockVis:AddDivider()
    gbLockVis:AddToggle("LockHighlight",  { Text = "Target Highlight", Default = S.lockon.showHighlight, Callback = function(v) S.lockon.showHighlight = v end })
    gbLockVis:AddToggle("LockReticle",    { Text = "Screen Reticle", Default = S.lockon.showReticle, Callback = function(v) S.lockon.showReticle = v end })
    gbLockVis:AddToggle("LockTracer",     { Text = "Lock Tracer Line", Default = S.lockon.showTracer, Callback = function(v) S.lockon.showTracer = v end })
    gbLockVis:AddToggle("LockFovCircle",  { Text = "Show FOV Circle", Default = S.lockon.showFov, Callback = function(v) S.lockon.showFov = v end })
    gbLockVis:AddToggle("LockBanner",     { Text = "Target HP Banner", Default = S.lockon.showBanner, Callback = function(v) S.lockon.showBanner = v end })

    -- ========================================================================
    -- TAB 4: QUESTS & STORY PROGRESSION (WORLD -> QUESTS)
    -- ========================================================================
    local tabQuests = catWorld:AddTab("Quests", "scroll", "Auto Story Quests (Tutorial + 27 Side Quests), Guild Board, Boss Bounties & Stats")
    local gbStory = tabQuests:AddLeftGroupbox("Auto Story & Main Quests")
    local gbGuild = tabQuests:AddLeftGroupbox("Guild Board & Boss Bounties")
    local gbProg  = tabQuests:AddRightGroupbox("Character Progression & Consumables")

    gbStory:AddToggle("AutoStoryQuest", {
        Text = "Auto Story / Side Quests", Default = S.quests.autoStoryQuest,
        Tooltip = "Otomatis jalankan Tutorial, 27 Side/Story Quests berurutan, Objective Spots, Kill & Turn-In",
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
        Text = "Quest Flow Mode", Default = S.quests.storyMode,
        Values = { "Auto All (Tutorial + Story + Guild)", "Story / Side Quests Only", "Tutorial Only", "Guild Hunts Only" },
        Callback = function(v) S.quests.storyMode = v end,
    })
    gbStory:AddToggle("AutoAcceptQ",    { Text = "Auto Talk & Accept NPC Quests", Default = S.quests.autoAcceptQuests, Callback = function(v) S.quests.autoAcceptQuests = v end })
    gbStory:AddToggle("AutoInteractSp", { Text = "Auto Interact Quest Spots", Default = S.quests.autoInteractSpots, Callback = function(v) S.quests.autoInteractSpots = v end })
    gbStory:AddToggle("AutoTurnIn",     { Text = "Auto Turn-In / Next NPC", Default = S.quests.autoTurnIn, Callback = function(v) S.quests.autoTurnIn = v end })
    gbStory:AddToggle("AutoMiniEv",     { Text = "Auto Start Story Events (Begin)", Default = S.quests.autoMiniEvents, Callback = function(v) S.quests.autoMiniEvents = v end })
    gbStory:AddToggle("FallbackGuild",  { Text = "Level-Up via Guild Hunts if Locked", Default = S.quests.fallbackGuildLvl, Callback = function(v) S.quests.fallbackGuildLvl = v end })

    local storyOpts = EldforgeHub.getStoryQuestOptions()
    if #storyOpts == 0 then storyOpts = { "01. [Lv.1] SlimeI (SlimeI)" } end
    local selStoryOpt = storyOpts[1]
    gbStory:AddDropdown("SelectStoryQuest", {
        Text = "Pick Story Quest (1-27)", Default = selStoryOpt, Values = storyOpts, Searchable = true,
        Callback = function(v) selStoryOpt = v end,
    })
    gbStory:AddButton({ Text = "Go To Giver & Accept Selected Quest", Func = function() task.spawn(EldforgeHub.acceptSpecificStoryQuest, selStoryOpt) end })
    gbStory:AddButton({ Text = "Advance Tutorial Step (Register / Done)", Func = function() task.spawn(EldforgeHub.completeTutorialStepNow) end })
    local lblStoryStatus = gbStory:AddLabel("Story: Idle | Done: 0/27", true)

    gbGuild:AddToggle("AutoGuildBoard",  { Text = "Auto Accept Guild Hunts", Default = S.quests.autoGuildBoard, Tooltip = "Polls GuildBoardFn, accepts hunts & feeds target to Farm mode 'Guild Hunt / Bounty'", Callback = function(v) S.quests.autoGuildBoard = v end })
    gbGuild:AddToggle("AutoAcceptPromo", { Text = "Auto Accept Promotion Trial", Default = S.quests.autoAcceptPromo, Callback = function(v) S.quests.autoAcceptPromo = v end })
    gbGuild:AddDropdown("PreferHuntType",{ Text = "Hunt Preference", Default = S.quests.preferHuntType, Values = { "All Available", "Non-Boss Only", "Boss Only" }, Callback = function(v) S.quests.preferHuntType = v end })
    gbGuild:AddToggle("AutoBossBounty",  { Text = "Auto Boss Bounty (Accept/Claim)", Default = S.quests.autoBossBounty, Callback = function(v) S.quests.autoBossBounty = v end })
    local lblQuestStatus = gbGuild:AddLabel("Guild: ? | Hunt: None | Bounty: None", true)

    gbProg:AddToggle("AutoStats", { Text = "Auto Assign Stat Points", Default = S.prog.autoStats, Callback = function(v) S.prog.autoStats = v end })
    gbProg:AddDropdown("StatPriority", { Text = "Stat Priority", Default = S.prog.statPriority, Values = { "Balanced", "Strength", "Stamina", "Intellect", "Agility", "Spirit" }, Callback = function(v) S.prog.statPriority = v end })
    gbProg:AddSlider("StatReserve", { Text = "Keep Unspent Points", Default = S.prog.statReserve, Min = 0, Max = 50, Rounding = 0, Callback = function(v) S.prog.statReserve = v end })
    gbProg:AddDivider()
    gbProg:AddToggle("AutoHealItem", { Text = "Auto Use Food / QuickSlot", Default = S.prog.autoHealItem, Callback = function(v) S.prog.autoHealItem = v end })
    gbProg:AddSlider("HealItemPct",  { Text = "Use Item Below HP%", Default = S.prog.healItemPct, Min = 15, Max = 85, Rounding = 0, Suffix = "%", Callback = function(v) S.prog.healItemPct = v end })

    -- ========================================================================
    -- TAB 5: GATHER & FISHING (WORLD -> GATHER)
    -- ========================================================================
    local tabGather = catWorld:AddTab("Gather & Fish", "pickaxe", "Auto Trees, Ores, Herbs, Coin Chests, Relics & Auto Fishing")
    local gbGather = tabGather:AddLeftGroupbox("World Gather & Coin Chests")
    local gbFish   = tabGather:AddRightGroupbox("Auto Fishing")

    gbGather:AddToggle("AutoGather",   { Text = "Auto Gather & Loot", Default = S.gather.enabled, Callback = function(v) S.gather.enabled = v end })
    gbGather:AddToggle("GatherTrees",  { Text = "Chop Trees", Default = S.gather.trees, Callback = function(v) S.gather.trees = v end })
    gbGather:AddToggle("GatherOres",   { Text = "Mine Ores & Rocks", Default = S.gather.ores, Callback = function(v) S.gather.ores = v end })
    gbGather:AddToggle("GatherHerbs",  { Text = "Collect Herbs", Default = S.gather.herbs, Callback = function(v) S.gather.herbs = v end })
    gbGather:AddToggle("GatherChests", { Text = "Open Ready Coin Chests", Default = S.gather.coinChests, Callback = function(v) S.gather.coinChests = v end })
    gbGather:AddToggle("GatherRelics", { Text = "Collect Relics & Satchel Drops", Default = S.gather.relicsDrops, Callback = function(v) S.gather.relicsDrops = v end })
    gbGather:AddToggle("GatherGlide",  { Text = "Smooth Glide Between Nodes", Default = S.gather.glideNodes, Callback = function(v) S.gather.glideNodes = v end })
    gbGather:AddToggle("GatherStealth",{ Text = "Underground Offset (Chests/Herbs)", Default = S.gather.stealthUnder, Callback = function(v) S.gather.stealthUnder = v end })
    gbGather:AddSlider("GatherRange",  { Text = "Gather Radius", Default = S.gather.scanRange, Min = 100, Max = 3500, Rounding = 0, Suffix = " studs", Callback = function(v) S.gather.scanRange = v end })
    gbGather:AddButton({ Text = "Sweep All Ready Coin Chests Now", Func = function() task.spawn(EldforgeHub.collectAllReadyCoinChestsNow) end })

    gbFish:AddToggle("AutoFish",    { Text = "Enable Auto Fishing", Default = S.fish.enabled, Callback = function(v) S.fish.enabled = v end })
    gbFish:AddToggle("FishEquip",   { Text = "Auto Equip Rod", Default = S.fish.autoEquipRod, Callback = function(v) S.fish.autoEquipRod = v end })
    gbFish:AddToggle("FishCast",    { Text = "Auto Cast Into Water", Default = S.fish.autoCast, Callback = function(v) S.fish.autoCast = v end })
    gbFish:AddToggle("FishReel",    { Text = "Auto Reel on Bite", Default = S.fish.autoReel, Callback = function(v) S.fish.autoReel = v end })
    gbFish:AddDropdown("FishSpot",  { Text = "Fallback Water Spot", Default = S.fish.locationMode, Values = { "Nearest Water", "Hearthvale Dock", "Jade Lake" }, Callback = function(v) S.fish.locationMode = v end })
    local lblFishStats = gbFish:AddLabel("Status: Idle | Catches: 0", true)

    -- ========================================================================
    -- TAB 6: TELEPORTS (WORLD -> TELEPORTS)
    -- ========================================================================
    local tabTP = catWorld:AddTab("Teleports", "compass", "Zones, Landmarks, Town Services, Bosses & Live NPCs")
    local gbTpLeft  = tabTP:AddLeftGroupbox("World Zones, Places & Bosses")
    local gbTpRight = tabTP:AddRightGroupbox("Services, NPCs & Navigation Mode")

    local selZoneTP = ELD.ZONES[1].name
    gbTpLeft:AddDropdown("TpZoneSel", { Text = "Zone", Default = selZoneTP, Values = zoneNames, Callback = function(v) selZoneTP = v end })
    gbTpLeft:AddButton({ Text = "Travel to Zone", Func = function() task.spawn(EldforgeHub.teleportToPlace, selZoneTP) end })

    local placeNames = {}
    for _, p in ipairs(ELD.PLACES) do table.insert(placeNames, p.name) end
    local selPlaceTP = placeNames[1]
    gbTpLeft:AddDropdown("TpPlaceSel", { Text = "Landmark", Default = selPlaceTP, Values = placeNames, Searchable = true, Callback = function(v) selPlaceTP = v end })
    gbTpLeft:AddButton({ Text = "Travel to Landmark", Func = function() task.spawn(EldforgeHub.teleportToPlace, selPlaceTP) end })

    local selBossTP = bossNameList[1]
    gbTpLeft:AddDropdown("TpBossSel", { Text = "Boss Arena", Default = selBossTP, Values = bossNameList, Searchable = true, Callback = function(v) selBossTP = v end })
    gbTpLeft:AddButton({ Text = "Travel to Boss", Func = function() task.spawn(EldforgeHub.teleportToPlace, selBossTP) end })

    local svcNames = {}
    for _, sv in ipairs(ELD.SERVICES) do table.insert(svcNames, sv.name) end
    local selSvcTP = svcNames[1]
    gbTpRight:AddDropdown("TpSvcSel", { Text = "Guild / Shop Service", Default = selSvcTP, Values = svcNames, Searchable = true, Callback = function(v) selSvcTP = v end })
    gbTpRight:AddButton({ Text = "Travel to Service", Func = function() task.spawn(EldforgeHub.teleportToPlace, selSvcTP) end })

    local npcNames = EldforgeHub.getNPCList()
    if #npcNames == 0 then npcNames = { "Bram the Guildmaster", "Sutz the Blacksmith", "Nils Netmender" } end
    local selNpcTP = npcNames[1]
    local ddNpc = gbTpRight:AddDropdown("TpNpcSel", { Text = "World NPC", Default = selNpcTP, Values = npcNames, Searchable = true, Callback = function(v) selNpcTP = v end })
    gbTpRight:AddButton({ Text = "Travel to NPC", Func = function() task.spawn(EldforgeHub.teleportToNPC, selNpcTP) end })
    gbTpRight:AddButton({ Text = "Refresh NPC List", Func = function()
        local fresh = EldforgeHub.getNPCList()
        if #fresh > 0 and ddNpc and ddNpc.SetValues then
            ddNpc:SetValues(fresh)
            notify("NPCs", ("Found %d streamed NPCs"):format(#fresh), 2.5)
        end
    end })
    gbTpRight:AddDivider()
    gbTpRight:AddToggle("SafeGlide", { Text = "AC-Safe CFrame Glide", Default = S.ui.safeGlide, Tooltip = "Smoothly glides instead of huge instant teleports", Callback = function(v) S.ui.safeGlide = v end })
    gbTpRight:AddSlider("GlideSpeed", { Text = "Glide Speed", Default = S.ui.glideSpeed, Min = 50, Max = 380, Rounding = 0, Suffix = " st/s", Callback = function(v) S.ui.glideSpeed = v end })

    -- ========================================================================
    -- TAB 7: ESP & VISUALS (VISUALS -> ESP)
    -- ========================================================================
    local tabESP = catVisuals:AddTab("ESP & Visuals", "eye", "Streaming-Proof Drawing ESP, Boss Alerts, Radar & World Lighting")
    local gbEspMain  = tabESP:AddLeftGroupbox("ESP Overlay")
    local gbEspWorld = tabESP:AddRightGroupbox("Visual Enhancers & Radar HUD")

    gbEspMain:AddToggle("EspEnabled",   { Text = "Master ESP", Default = S.esp.enabled, Callback = function(v) S.esp.enabled = v end })
    gbEspMain:AddToggle("EspPlayers",   { Text = "Players", Default = S.esp.players, Callback = function(v) S.esp.players = v end })
    gbEspMain:AddToggle("EspFarPlrs",   { Text = "Far Players (>180m)", Default = S.esp.farPlayers, Callback = function(v) S.esp.farPlayers = v end })
    gbEspMain:AddToggle("EspMobs",      { Text = "Mobs", Default = S.esp.mobs, Callback = function(v) S.esp.mobs = v end })
    gbEspMain:AddToggle("EspBosses",    { Text = "Bosses", Default = S.esp.bosses, Callback = function(v) S.esp.bosses = v end })
    gbEspMain:AddToggle("EspChests",    { Text = "Goblin Coin Chests (Ready/CD)", Default = S.esp.chests, Callback = function(v) S.esp.chests = v end })
    gbEspMain:AddToggle("EspResources", { Text = "Herbs & Ores", Default = S.esp.resources, Callback = function(v) S.esp.resources = v end })
    gbEspMain:AddToggle("EspNPCs",      { Text = "NPCs", Default = S.esp.npcs, Callback = function(v) S.esp.npcs = v end })
    gbEspMain:AddDivider()
    gbEspMain:AddToggle("EspBoxes",     { Text = "2D Boxes", Default = S.esp.boxes, Callback = function(v) S.esp.boxes = v end })
    gbEspMain:AddToggle("EspNames",     { Text = "Names & Levels", Default = S.esp.names, Callback = function(v) S.esp.names = v end })
    gbEspMain:AddToggle("EspHP",        { Text = "Health Bars", Default = S.esp.healthBar, Callback = function(v) S.esp.healthBar = v end })
    gbEspMain:AddToggle("EspDist",      { Text = "Distance", Default = S.esp.distance, Callback = function(v) S.esp.distance = v end })
    gbEspMain:AddToggle("EspTracers",   { Text = "Tracers", Default = S.esp.tracers, Callback = function(v) S.esp.tracers = v end })
    gbEspMain:AddToggle("EspChams",     { Text = "Player Chams", Default = S.esp.chams, Callback = function(v) S.esp.chams = v end })
    gbEspMain:AddSlider("EspMaxDist",   { Text = "Max Render Distance", Default = S.esp.maxDist, Min = 150, Max = 4000, Rounding = 0, Suffix = " studs", Callback = function(v) S.esp.maxDist = v end })

    gbEspWorld:AddToggle("BossNotifier", { Text = "Boss & Drop Spawn Alerts", Default = S.esp.bossNotifier, Callback = function(v) S.esp.bossNotifier = v end })
    gbEspWorld:AddToggle("RadarHud",     { Text = "Floating Player/Boss Radar", Default = S.esp.radarHud, Callback = function(v) S.esp.radarHud = v end })
    gbEspWorld:AddSlider("RadarRange",   { Text = "Radar Range", Default = S.esp.radarRange, Min = 150, Max = 2000, Rounding = 0, Suffix = " studs", Callback = function(v) S.esp.radarRange = v end })
    gbEspWorld:AddDivider()
    gbEspWorld:AddToggle("FullBright", { Text = "Full Bright", Default = S.vis.fullBright, Callback = function(v) EldforgeHub.setFullBrightEnabled(v) end })
    gbEspWorld:AddToggle("NoShake",    { Text = "No Camera Shake", Default = S.vis.noShake, Callback = function(v) S.vis.noShake = v end })
    gbEspWorld:AddToggle("FovEnabled", { Text = "Custom FOV", Default = S.vis.fovEnabled, Callback = function(v) S.vis.fovEnabled = v end })
    gbEspWorld:AddSlider("FovVal",     { Text = "Field of View", Default = S.vis.fov, Min = 45, Max = 120, Rounding = 0, Callback = function(v) S.vis.fov = v end })
    gbEspWorld:AddToggle("InfZoom",    { Text = "Infinite Camera Zoom", Default = S.vis.infZoom, Callback = function(v) S.vis.infZoom = v end })
    gbEspWorld:AddButton({ Text = "Run FPS Booster (DisableFX/Textures)", Func = function() EldforgeHub.runFPSBoost() end })

    -- ========================================================================
    -- TAB 8: PLAYER & SAFETY (CHARACTER -> PLAYER)
    -- ========================================================================
    local tabPlayer = catPlayer:AddTab("Player & Safety", "user", "Movement, Stamina/AC Safety, PlayerGuard & Staff Detection")
    local gbMove   = tabPlayer:AddLeftGroupbox("Movement & Character Mods")
    local gbSafety = tabPlayer:AddRightGroupbox("Anti-Cheat & Player Safety")

    gbMove:AddToggle("WsEnabled", { Text = "WalkSpeed Override", Default = S.player.wsEnabled, Callback = function(v) S.player.wsEnabled = v end })
    gbMove:AddSlider("WsVal",     { Text = "WalkSpeed", Default = S.player.walkSpeed, Min = 16, Max = 140, Rounding = 0, Callback = function(v) S.player.walkSpeed = v end })
    gbMove:AddToggle("JhEnabled", { Text = "JumpHeight Override", Default = S.player.jhEnabled, Callback = function(v) S.player.jumpHeight = v; S.player.jhEnabled = v end })
    gbMove:AddSlider("JhVal",     { Text = "JumpHeight", Default = S.player.jumpHeight, Min = 7, Max = 90, Rounding = 0, Callback = function(v) S.player.jumpHeight = v end })

    local tgFly = gbMove:AddToggle("FlyEnabled", { Text = "AC-Safe Flight (CFrame)", Default = S.player.flyEnabled, Tooltip = "Uses PlatformStand + CFrame without banned BodyVelocity/LinearVelocity movers", Callback = function(v) S.player.flyEnabled = v end })
    tgFly:AddKeyPicker("FlyKey", { Default = "None", Mode = "Toggle", Text = "Flight", Callback = function(v) tgFly:SetValue(v) end })
    gbMove:AddSlider("FlySpeed",  { Text = "Flight Speed", Default = S.player.flySpeed, Min = 20, Max = 320, Rounding = 0, Callback = function(v) S.player.flySpeed = v end })
    gbMove:AddToggle("Noclip",    { Text = "Noclip", Default = S.player.noclip, Callback = function(v) S.player.noclip = v end })
    gbMove:AddToggle("InfStam",   { Text = "Infinite Stamina", Default = S.player.infStamina, Callback = function(v) S.player.infStamina = v end })
    gbMove:AddToggle("NoDashCd",  { Text = "No Dash Cooldown", Default = S.player.noDashCd, Callback = function(v) S.player.noDashCd = v end })
    gbMove:AddToggle("InstPrompt",{ Text = "Instant Prompts (Non-Gather)", Default = S.player.instantPrompts, Callback = function(v) S.player.instantPrompts = v end })
    gbMove:AddToggle("ClickTp",   { Text = "Click TP (Ctrl + LMB)", Default = S.player.clickTp, Callback = function(v) S.player.clickTp = v end })
    gbMove:AddToggle("TpDeath",   { Text = "Return to Death Position", Default = S.player.tpBackOnDeath, Callback = function(v) S.player.tpBackOnDeath = v end })

    gbSafety:AddToggle("NoFallDmg",     { Text = "No Fall Damage", Default = S.player.noFallDmg, Callback = function(v) S.player.noFallDmg = v end })
    gbSafety:AddToggle("AcReportGuard", { Text = "Movement Report Guard (Manual)", Default = S.player.acReportGuard, Tooltip = "Suppresses the known client MoveWatch/StandStill report emitters while enabled; no global namecall hook", Callback = function(v)
        S.player.acReportGuard = v
        if v and type(EldforgeHub.ensureNamecallHook) == "function" then
            EldforgeHub.ensureNamecallHook()
        end
    end })
    gbSafety:AddToggle("AntiAfk",       { Text = "Anti-AFK", Default = S.player.antiAfk, Callback = function(v) S.player.antiAfk = v end })
    gbSafety:AddDivider()
    gbSafety:AddToggle("PlayerGuard",   { Text = "PlayerGuard (Pause Farm Near Players)", Default = S.guard.playerGuard, Callback = function(v) S.guard.playerGuard = v end })
    gbSafety:AddSlider("GuardRange",    { Text = "PlayerGuard Radius", Default = S.guard.guardRange, Min = 25, Max = 300, Rounding = 0, Suffix = " studs", Callback = function(v) S.guard.guardRange = v end })
    gbSafety:AddToggle("NearbyRetreat", { Text = "Nearby Player Retreat", Default = S.guard.nearbyRetreat, Callback = function(v) S.guard.nearbyRetreat = v end })
    gbSafety:AddDropdown("RetreatAct",  { Text = "Retreat Action", Default = S.guard.retreatAction, Values = { "Sky Retreat", "Hearthvale Safe", "Server Hop" }, Callback = function(v) S.guard.retreatAction = v end })
    gbSafety:AddToggle("StaffDetect",   { Text = "Staff & Admin Detector", Default = S.guard.staffDetect, Callback = function(v) S.guard.staffDetect = v end })
    gbSafety:AddDropdown("StaffAct",    { Text = "On Staff Join", Default = S.guard.staffAction, Values = { "Notify", "Sky Hide", "Server Hop" }, Callback = function(v) S.guard.staffAction = v end })

    -- ========================================================================
    -- TAB 9: UTILITY (CHARACTER -> UTILITY)
    -- ========================================================================
    local tabUtil = catPlayer:AddTab("Utility", "wrench", "Server Hop, Promo Codes & Discord Webhook Alerts")
    local gbSrv   = tabUtil:AddLeftGroupbox("Server & Promo Codes")
    local gbHook  = tabUtil:AddRightGroupbox("Discord Webhook Alerts")

    gbSrv:AddButton({ Text = "Hop to Another Public Server", Func = function() EldforgeHub.hopServer() end })
    gbSrv:AddButton({ Text = "Rejoin Current Server", Func = function() EldforgeHub.rejoinServer() end })
    gbSrv:AddDivider()
    local customCode = "RELEASE"
    gbSrv:AddInput("CodeInput", { Text = "Promo Code", Default = "RELEASE", Placeholder = "Enter code...", Finished = false, Callback = function(v) customCode = v end })
    gbSrv:AddButton({ Text = "Redeem Input Code", Func = function() EldforgeHub.redeemCode(customCode) end })
    gbSrv:AddButton({ Text = "Redeem Known Codes (RELEASE / SORRYFORBUG)", Func = function() task.spawn(EldforgeHub.redeemAllKnownCodes) end })

    gbHook:AddToggle("WebhookEnabled", { Text = "Enable Discord Webhook", Default = S.guard.webhookEnabled, Callback = function(v) S.guard.webhookEnabled = v end })
    gbHook:AddInput("WebhookUrl", { Text = "Webhook URL", Default = S.guard.webhookUrl, Placeholder = "https://discord.com/api/webhooks/...", Finished = true, Callback = function(v) S.guard.webhookUrl = v end })
    bindMulti(gbHook, "WebhookEvents", "Notify Events", S.guard, "webhookEvents", { "Staff", "Boss", "Death", "Drop" }, "Choose alerts sent to Discord")
    gbHook:AddButton({ Text = "Send Test Webhook", Func = function()
        local prev = S.guard.webhookEnabled
        S.guard.webhookEnabled = true
        local ok = EldforgeHub.sendWebhook("Beverly Hub · Test", "Eldforge webhook connection verified!", 65380)
        S.guard.webhookEnabled = prev
        notify("Webhook", ok and "Sent test embed!" or "Check Webhook URL & executor request()", 3)
    end })

    -- ========================================================================
    -- TAB 10: SETTINGS (SETTINGS -> SETTINGS)
    -- ========================================================================
    local tabCfg = catSettings:AddTab("Settings", "settings", "Color Themes, SaveManager Profiles, Account Telemetry & Unload")
    local gbUiCfg  = tabCfg:AddLeftGroupbox("Appearance & Unload")
    local gbProf   = tabCfg:AddRightGroupbox("Account Telemetry & Controls")

    local themeNames = {}
    for k in pairs(THEMES) do table.insert(themeNames, k) end
    table.sort(themeNames)

    gbUiCfg:AddDropdown("ThemeSelect", {
        Text = "UI Theme", Default = S.ui.theme, Values = themeNames,
        Callback = function(v) applyTheme(v) end,
    })
    gbUiCfg:AddDropdown("NotifySide", {
        Text = "Notification Side", Default = S.ui.notifySide, Values = { "Right", "Left" },
        Callback = function(v) S.ui.notifySide = v; pcall(function() Library:SetNotifySide(v) end) end,
    })
    gbUiCfg:AddButton({ Text = "Toggle Floating HUDs (Parry / Radar)", Func = function()
        S.parry.logHud = not S.parry.logHud
        S.esp.radarHud = not S.esp.radarHud
    end })
    gbUiCfg:AddButton({ Text = "Unload Beverly Hub Cleanly", DoubleClick = true, Tooltip = "Double-click to restore hooks, Lighting, GUIs & unload", Func = function() EldforgeHub.Unload() end })

    local lblAccount = gbProf:AddLabel("Level: ? | Class: ? | Weapon: None", true)
    local lblStats   = gbProf:AddLabel("Race: ? | SkillPoints: 0 | Ping: 0ms", true)

    -- SaveManager integration
    if SaveManager then
        pcall(function()
            SaveManager:SetLibrary(Library)
            SaveManager:IgnoreThemeSettings()
            SaveManager:SetIgnoreIndexes({ "MenuKeybind" })
            SaveManager:SetFolder("BeverlyHub/Eldforge")
            SaveManager:BuildConfigSection(tabCfg)
            SaveManager:LoadAutoloadConfig()
        end)
    end

    -- ========================================================================
    -- LIVE HEARTBEAT & TELEMETRY REFRESH LOOP
    -- ========================================================================
    spawnLoop("UIHeartbeat", function()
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
            if cs and cs.movement and cs.movement.blocked then
                for _, id in ipairs({ "FarmEnabled", "AutoStoryQuest", "FastM1" }) do
                    local toggle = Library.Toggles and Library.Toggles[id]
                    if toggle and toggle.Value then toggle:SetValue(false) end
                end
            end

            lblParryStats:SetText(("AnimDB: %d | Blk: %d (Perf: %d) | Dodg: %d (Perf: %d)")
                :format(PE.catalogCount, PE.totalBlocks, PE.perfectBlocks, PE.totalDodges, PE.perfectDodges))

            local qs = EldforgeHub.QuestsState
            if qs then
                lblStoryStatus:SetText(("Quest: %s (%s) | Side: %d/%d | Tut: %s")
                    :format(qs.storyQuestName, qs.storyObjText, qs.storyDoneCount, qs.storyTotalCount, qs.tutorialStep))
                lblQuestStatus:SetText(("Rank %s (%d/%d) | Hunt: %s | Bounty: %s")
                    :format(qs.guildRank, qs.guildDone, qs.guildTotal, qs.activeHuntText, qs.bountyText))
            end

            local fs = EldforgeHub.FishState
            if fs then
                lblFishStats:SetText(("Status: %s | Catches: %d | Last: %s"):format(fs.status, fs.catches, fs.lastFishName))
            end

            lblAccount:SetText(("Level: %s | Class: %s | Weapon: %s"):format(lv, cls, wUid))
            lblStats:SetText(("Race: %s | Unspent SP: %s | Ping: %dms | FPS: %d"):format(rc, sp, pingMs, math.round(curFps)))
        end)

        task.wait(0.6)
    end)

    notify("Beverly Hub", ("Eldforge v%s loaded! RightShift to toggle UI."):format(S.version), 4)
    end, debug.traceback)
    if not okUI then
        _G.__EldforgeUIErr = tostring(errUI)
        warn("[Eldforge UI Error] " .. tostring(errUI))
    end
end
