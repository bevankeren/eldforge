-- ============================================================================
-- FLUFFY — 01 CORE STATE, LOADER, THEMES, GLIDE ENGINE & DATA
-- ============================================================================
if not ((game.GameId == 9256885673) or (game.PlaceId == 102667004801396)) then
    warn(("[Fluffy Eldforge] Unexpected GameId/PlaceId (%s / %s); proceeding cautiously."):format(tostring(game.GameId), tostring(game.PlaceId)))
end

-- Remove the previous standalone experiment before loading the new full hub.
do
    local e = type(getgenv)=="function" and getgenv() or _G
    if type(e.ClientTiming)=="table" and type(e.ClientTiming.Unload)=="function" then pcall(function() e.ClientTiming:Unload() end) end
    e.ClientTiming=nil
end
-- Unload previous instance cleanly if re-executed and sweep orphaned ownership
do
    local e = type(getgenv) == "function" and getgenv() or _G
    local seenPrev = {}
    for _, envTbl in ipairs({ e, _G, shared }) do
        if type(envTbl) == "table" then
            local prev = rawget(envTbl, "ClientCtx")
            if type(prev) == "table" and not seenPrev[prev] then
                seenPrev[prev] = true
                if type(prev.Unload) == "function" and prev.Unloaded ~= true then
                    pcall(prev.Unload, { isReexec = true })
                    task.wait(0.05)
                end
                if prev.Unloaded ~= true then
                    prev.Unloading = true
                    prev.Unloaded = true
                    prev.InstallLocked = true
                    if type(prev.bumpTaskTokens) == "function" then pcall(prev.bumpTaskTokens) end
                    for _, th in ipairs(prev.Threads or {}) do pcall(task.cancel, th) end
                    for _, th in ipairs(prev.PendingTasks or {}) do pcall(task.cancel, th) end
                    for _, fn in ipairs(prev.Cleanups or {}) do pcall(fn) end
                    for _, conn in ipairs(prev.Connections or {}) do pcall(function() conn:Disconnect() end) end
                end
            end
        end
    end
    local ledger = rawget(_G, "__ClientOwnership")
    local crashedPrev = (next(seenPrev) == nil)
    for prev in pairs(seenPrev) do
        if prev.Unloaded ~= true then crashedPrev = true end
    end
    if type(ledger) == "table" and crashedPrev then
        local setUp = setupvalue or (debug and debug.setupvalue)
        local getUps = getupvalues or (debug and debug.getupvalues)
        for _, entry in pairs(ledger.callbacks or {}) do
            if type(entry) == "table" and (entry.state == "disabledByThisEpoch" or entry.state == "inheritedOwned") and entry.baseline == true and entry.connection then
                local okE = pcall(function() entry.connection:Enable() end)
                local nowEnabled = okE and pcall(function() return entry.connection.Enabled end) and entry.connection.Enabled
                entry.state = (okE and nowEnabled == true) and "restored" or "restoreConflict"
            end
        end
        if type(setUp) == "function" then
            for _, entry in pairs(ledger.upvalues or {}) do
                if type(entry) == "table" and (entry.state == "disabledByThisEpoch" or entry.state == "inheritedOwned") and entry.fn and entry.idx and entry.orig ~= nil then
                    local cur = nil
                    if type(getUps) == "function" then
                        local okU, ups = pcall(getUps, entry.fn)
                        if okU and type(ups) == "table" then cur = ups[entry.idx] end
                    end
                    if type(cur) == "table" and rawget(cur, "__clientProxy") then
                        local okS = pcall(setUp, entry.fn, entry.idx, entry.orig)
                        entry.state = okS and "restored" or "restoreConflict"
                    elseif cur ~= nil and cur ~= entry.orig then
                        entry.state = "restoreConflict"
                    else
                        entry.state = "restored"
                    end
                end
            end
        end
        _G.__ClientMoveReportState = nil
        _G.__ClientExtLinksGuardState = nil
        _G.__ClientMouseHitRedirect = nil
        for _, entry in pairs(ledger.closureHooks or {}) do
            if type(entry) == "table" and (entry.state == "disabledByThisEpoch" or entry.state == "inheritedOwned") then
                entry.state = "restored"
            end
        end
        for _, entry in pairs(ledger.extLinks or {}) do
            if type(entry) == "table" and (entry.state == "disabledByThisEpoch" or entry.state == "inheritedOwned") then
                entry.state = "restored"
            end
        end
        if type(ledger.sprint) == "table" and (ledger.sprint.state == "disabledByThisEpoch" or ledger.sprint.state == "inheritedOwned") then
            local sp = ledger.sprint
            if type(sp.mod) == "table" then
                local conflict = false
                if sp.ourSprint and sp.mod.GetSprintSpeed ~= sp.ourSprint then conflict = true else sp.mod.GetSprintSpeed = sp.origSprint end
                if sp.ourWalk and sp.mod.GetWalkSpeed ~= sp.ourWalk then conflict = true else sp.mod.GetWalkSpeed = sp.origWalk end
                sp.state = conflict and "restoreConflict" or "restored"
            end
        end
    end
end

local EPOCH = ((rawget(_G, "__ClientSessionEpoch") or 0) + 1)
_G.__ClientSessionEpoch = EPOCH
_G.__ClientBootId = type(getthreadidentity) == "function" and getthreadidentity() or -1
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

-- Clean orphaned ClientUI / Hub GUIs across gethui(), CoreGui & PlayerGui
do
    local names = {
        ClientTimingHud = true,
        ClientTiming = true,
        ClientRadarGui = true,
        ClientLockBanner = true,
        ClientBossAlert = true,
    }
    local roots = {}
    if type(gethui) == "function" then
        local okH, hui = pcall(gethui)
        if okH and hui then roots[#roots + 1] = hui end
    end
    roots[#roots + 1] = CoreGui
    local pg = LocalPlayer:FindFirstChild("PlayerGui")
    if pg then roots[#roots + 1] = pg end

    for _, root in ipairs(roots) do
        if root then
            for _, ch in ipairs(root:GetChildren()) do
                if names[ch.Name] then
                    pcall(function() ch:Destroy() end)
                elseif ch:IsA("ScreenGui") and (
                    ch:GetAttribute("FluffyOwner") == "Eldforge"
                    or ch:GetAttribute("ClientSuiteOwner") == "Eldforge"
                    or ch:GetAttribute("BeverlyHubOwner") == "Eldforge"
                    or ch:GetAttribute("FluffyHubOwner") == "Eldforge"
                    or ch.Name == "BeverlyLib"
                    or ch.Name == "Obsidian"
                ) then
                    pcall(function() ch:Destroy() end)
                end
            end
        end
    end
end

-- Load ClientUI & SaveManager
local Library, SaveManager
do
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

    local libSrc = safeFetchCode(LIB_URL, "ClientUI/Library.lua", "__ClientUISrcCache")
    assert(libSrc, "[Fluffy Eldforge] Failed to load UI Library.lua")
    Library = loadstring(libSrc)()
    assert(type(Library) == "table", "[Fluffy Eldforge] UI Library returned invalid table")

    local smSrc = safeFetchCode(SM_URL, "ClientUI/addons/SaveManager.lua", "__ClientSMSrcCache")
    if smSrc then
        local okSm, mod = pcall(function() return loadstring(smSrc)() end)
        if okSm and type(mod) == "table" then
            SaveManager = mod
        end
    end
end

-- ============================================================================
-- GLOBAL HUB TABLE, SHARED OWNERSHIP LEDGER & LIFECYCLE MANAGEMENT
-- ============================================================================
do
    local ledger = rawget(_G, "__ClientOwnership")
    if type(ledger) ~= "table" or ledger.version ~= 1 then
        ledger = {
            version = 1,
            callbacks = {},
            upvalues = {},
            extLinks = {},
            closureHooks = {},
            sprint = nil,
            conflicts = {},
            runtimeMap = {},
        }
        _G.__ClientOwnership = ledger
    else
        ledger.callbacks = ledger.callbacks or {}
        ledger.upvalues = ledger.upvalues or {}
        ledger.extLinks = ledger.extLinks or {}
        ledger.closureHooks = ledger.closureHooks or {}
        ledger.conflicts = ledger.conflicts or {}
        ledger.runtimeMap = ledger.runtimeMap or {}
    end
end

local ClientCtx = {
    Version       = "1.1",
    Edition       = "Premium", -- "Premium" (main.lua) | "Free" (main_free.lua)
    AllowInstaKill = true,
    Epoch         = EPOCH,
    Unloading     = false,
    Unloaded      = false,
    InstallLocked = false,
    Connections   = {},
    Threads       = {},
    PendingTasks  = {},
    TaskTokens    = { bow = 0, holdSkill = 0, acAlert = 0, fishCast = 0, staffCheck = 0, misc = 0 },
    PhaseInstr    = { buf = {}, head = 0, size = 64, count = 0 },
    RestoreConflicts = {},
    Cleanups      = {},
    Toggles       = {},
    Library       = Library,
    SaveManager   = SaveManager,
    Window        = nil,
}
do
    local e = type(getgenv) == "function" and getgenv() or _G
    if type(e) == "table" then e.ClientCtx = ClientCtx end
end
_G.ClientCtx = ClientCtx
shared.ClientCtx = ClientCtx

local function isAliveEpoch()
    return (not ClientCtx.Unloaded) and (not ClientCtx.Unloading) and (_G.__ClientSessionEpoch == EPOCH)
end

local function regConn(conn)
    if not conn then return nil end
    if not isAliveEpoch() or ClientCtx.InstallLocked then
        pcall(function() conn:Disconnect() end)
        return nil
    end
    local list = ClientCtx.Connections
    if #list >= 96 then
        local w = 0
        for i = 1, #list do
            local c = list[i]
            local ok, alive = pcall(function() return c and c.Connected end)
            if ok and alive then
                w = w + 1
                list[w] = c
            end
        end
        for i = w + 1, #list do list[i] = nil end
    end
    list[#list + 1] = conn
    return conn
end

local function regCleanup(fn)
    if type(fn) == "function" then
        table.insert(ClientCtx.Cleanups, fn)
    end
end

local function regTask(handle)
    if handle == nil then return nil end
    if not isAliveEpoch() or ClientCtx.InstallLocked then
        if task and type(task.cancel) == "function" then pcall(task.cancel, handle) end
        return nil
    end
    local list = ClientCtx.PendingTasks
    if #list >= 32 then
        local w = 0
        for i = 1, #list do
            local th = list[i]
            local keep = (type(th) ~= "thread") or (coroutine.status(th) ~= "dead")
            if keep then
                w = w + 1
                list[w] = th
            end
        end
        for i = w + 1, #list do list[i] = nil end
    end
    list[#list + 1] = handle
    return handle
end

local function bumpTaskTokens(kindOpt)
    local tokens = ClientCtx.TaskTokens
    if type(tokens) ~= "table" then return end
    if type(kindOpt) == "string" and tokens[kindOpt] ~= nil then
        tokens[kindOpt] = tokens[kindOpt] + 1
    else
        for k, v in pairs(tokens) do
            if type(v) == "number" then tokens[k] = v + 1 end
        end
    end
end

local function spawnLoop(name, fn)
    if not isAliveEpoch() or ClientCtx.InstallLocked then return nil end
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
    table.insert(ClientCtx.Threads, th)
    return th
end

-- ============================================================================
-- STATE TABLE (S)
-- ============================================================================
local S = {
    version = "1.1",
    farm = {
        enabled        = false,
        mode           = "Nearest Mob", -- Nearest Mob | Specific Mob | Selected Zone | Bosses Only | Guild Hunt / Bounty
        specificMob    = "Slime",
        selectedZone   = "Hearthvale",
        posMode        = "Behind",      -- Behind | Kiting | Above | Below | Stand Front
        dist           = 7,
        scanRange      = 900,
        autoAttack     = true,
        fastM1         = false,
        fastM1Rate     = 0.14,
        bowAutoAim     = true,
        bowChargeSec   = 1.40,
        bowLongShot    = false,
        bowHeadshot    = true,
        movementGuard  = true,
        autoHeavy      = true,
        autoSkills     = true,
        skillInterval  = 0.45,
        skillMode      = "Priority",    -- Priority | Sequence
        skillFilter    = {},            -- empty = all equipped skills; { [skId] = true }
        skillPrio1     = "Auto",
        skillPrio2     = "Auto",
        skillPrio3     = "Auto",
        skillPrio4     = "Auto",
        autoWeaponArt  = true,
        autoRaceSkill  = true,
        autoSpirit     = true,
        autoEquip      = true,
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
        autoSpiderUnleash = true,
    },
    parry = {
        enabled        = false,
        mode           = "Block & Perfect", -- Block & Perfect | Dodge Only | Block Then Dodge | Smart (Cue+Evade)
        range          = 32,
        timingOffset   = 0.00,
        reactionDelay  = 0.00,
        holdMs         = 200,
        recordRange = 100, leadMs = 55, recording = false, learnFromHits = false, hitboxPadding = 0.5, verticalTolerance = 8,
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
        hitboxShowLabels = true,
        projectileParry = true,
        notifyResponse = true,
        logHud         = false,
        verboseLog     = false,
        persistCal     = true,
        ignoreMobs     = false,
        ignorePlayers  = false,
    },
    lockon = {
        enabled        = false,
        silentAim      = false,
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
        ignoreParty    = true,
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
        hookExternalLinks = false,
        instantPrompts = false,
        clickTp        = false,
        autoRespawn    = false,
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
        acAlertGuard   = true,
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
            Title = tostring(title or "Fluffy"),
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
        { id = "Centipede Boss", name = "Great Centipede",    level = 30, zone = "Viperstone",    x = 670,   z = 1835 },
        { id = "Bloodmother",    name = "Bloodmother",        level = 33, zone = "Gloomfen",      x = -2040, z = 228 },
        { id = "Snake",          name = "Hydra",              level = 40, zone = "HydraLair",     x = -2482, z = -709 },
        { id = "Werebear",       name = "Werebear (WB)",      level = 50, zone = "Fangwood",      x = 1915,  z = 1475 },
        { id = "Dragon",         name = "Magma Dragon (WB)",  level = 50, zone = "Viperstone",    x = -420,  z = 850 },
        { id = "Golem",          name = "Colossus (WB)",      level = 50, zone = "Gloomfen",      x = -1116, z = -1268 },
        { id = "Skeleton King",  name = "Skeleton King (WB)", level = 50, zone = "Bonegrave",     x = -1015, z = -1790 },
        { id = "Shellbreaker",   name = "Shellbreaker",       level = 50, zone = "HydraLair" },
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
        { name = "Cloud Sea",            x = 2940,  z = 180 },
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
    if mob:GetAttribute("Died") == true
        or mob:GetAttribute("AddonBossDead") == true
        or mob:GetAttribute("AddonHPDead") == true
        or mob:GetAttribute("AddonTrialAlly") == true
        or mob:GetAttribute("AddonTestAlly") == true
        or mob:GetAttribute("AddonHPFriendly") == true then return false end
    if isPetModel(mob) then return false end
    -- A client HP-zero attempt is not a server-confirmed kill. Keep the same
    -- farm target while its server death flags/AddonHP/removal are unresolved.
    local ik = ClientCtx.InstaKill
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
mobTypeAliases["mireape"] = "kingkong"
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
    local seen = {}
    local myPos = getHRP() and getHRP().Position
    local function pushMob(mob)
        if not mob or not mob:IsA("Model") or seen[mob] or not isMobAlive(mob) then return end
        local p = getModelPos(mob)
        if p then
            local d = myPos and (p - myPos).Magnitude or 0
            if not maxDist or d <= maxDist then
                seen[mob] = true
                table.insert(out, mob)
            end
        end
    end
    local mobsFolder = nil
    if Workspace then
        mobsFolder = Workspace:FindFirstChild("Mobs")
        if mobsFolder then
            for _, mob in ipairs(mobsFolder:GetChildren()) do
                pushMob(mob)
            end
        end
        local trialsFolder = Workspace:FindFirstChild("EldforgeAddonsTrials")
        if trialsFolder then
            for _, desc in ipairs(trialsFolder:GetDescendants()) do
                if desc:IsA("Model") and (desc:GetAttribute("AddonBoss") == true or desc:GetAttribute("NPC") == true) then
                    pushMob(desc)
                end
            end
        end
        local titan = Workspace:FindFirstChild("BeastforgeTitan")
        if titan then
            pushMob(titan)
        end
    end
    if CollectionService then
        pcall(function()
            for _, tag in ipairs({ "WorldBossBar", "AddonBoss" }) do
                for _, inst in ipairs(CollectionService:GetTagged(tag)) do
                    local m = inst:IsA("Model") and inst or inst:FindFirstAncestorOfClass("Model")
                    if m and (not mobsFolder or m.Parent ~= mobsFolder) then
                        pushMob(m)
                    end
                end
            end
        end)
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

local function getWeaponStats()
    if _cacheMods.WeaponStats ~= nil then return _cacheMods.WeaponStats or nil end
    local rs = ReplicatedStorage and ReplicatedStorage:FindFirstChild("RojoShared")
    local wsMod = rs and rs:FindFirstChild("WeaponStats")
    if wsMod then
        local ok, ws = pcall(require, wsMod)
        _cacheMods.WeaponStats = (ok and type(ws) == "table") and ws or false
    else
        _cacheMods.WeaponStats = false
    end
    return _cacheMods.WeaponStats or nil
end

local function getGameDataModule()
    if _cacheMods.GameData ~= nil then return _cacheMods.GameData or nil end
    local mods = ReplicatedStorage and ReplicatedStorage:FindFirstChild("Modules")
    local shared = mods and mods:FindFirstChild("Shared")
    local gdMod = shared and shared:FindFirstChild("GameData")
    if gdMod then
        local ok, gd = pcall(require, gdMod)
        _cacheMods.GameData = (ok and type(gd) == "table") and gd or false
    else
        _cacheMods.GameData = false
    end
    return _cacheMods.GameData or nil
end

local function getWeaponCategory(uid)
    local rawUid = tostring(uid or "")
    local lowUid = rawUid:lower()
    if lowUid == "" then return "None" end
    local ws = getWeaponStats()
    if ws then
        local fam = type(ws.FAMILY_OF) == "table" and (ws.FAMILY_OF[rawUid] or ws.FAMILY_OF[lowUid]) or nil
        if not fam and type(ws.Family) == "function" then
            local itemTbl = nil
            local gd = getGameDataModule()
            if gd and type(gd.func) == "table" and type(gd.func.get) == "function" then
                local okI, resI = pcall(gd.func.get, rawUid)
                if okI and type(resI) == "table" then
                    itemTbl = resI
                end
            end
            local okF, resF
            if itemTbl then
                okF, resF = pcall(ws.Family, itemTbl, rawUid)
            else
                okF, resF = pcall(ws.Family, nil, rawUid)
            end
            if okF and type(resF) == "string" and resF ~= "" then
                fam = resF
            else
                local okF2, resF2 = pcall(ws.Family, rawUid)
                if okF2 and type(resF2) == "string" and resF2 ~= "" then fam = resF2 end
            end
        end
        if type(fam) == "string" and fam ~= "" then
            local fl = fam:lower()
            if fl == "bow" then return "Bow" end
            if fl == "staff" then return "Staff" end
            if fl == "gun" then return "Gun" end
            if fl == "fist" or fl == "brawler" or fl == "gauntlet" then return "Brawler" end
            if fl == "sword" or fl == "dagger" or fl == "blade" or fl == "axe" or fl == "spear" or fl == "greatsword" or fl == "katana" or fl == "dualsword" or fl == "dual_sword" then return "Melee" end
        end
    end
    if lowUid:find("bow") or lowUid:find("crossbow") then return "Bow" end
    if lowUid:find("staff") or lowUid:find("scepter") or lowUid:find("wand") or lowUid:find("tome") then return "Staff" end
    if lowUid:find("magnum") or lowUid:find("gun") or lowUid:find("pistol") or lowUid:find("rifle") or lowUid:find("musket") then return "Gun" end
    if lowUid:find("fist") or lowUid:find("gauntlet") or lowUid:find("cestus") or lowUid:find("claw") or lowUid:find("knuckle") or lowUid:find("handwrap") or lowUid:find("basher") or lowUid == "brawler" then return "Brawler" end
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

-- ============================================================================
-- BOSS WORLD POSITION RESOLVER
-- The static BOSSES table drifts from the real spawner data. Resolve from a
-- live model first, then Workspace.Spawners.WildPoints, then the static XZ.
-- ============================================================================
local _bossSpawnCache, _bossSpawnCacheAt = nil, 0
local function getBossSpawnCache()
    local now = os.clock()
    if _bossSpawnCache and (now - _bossSpawnCacheAt) < 5 then return _bossSpawnCache end
    local cache = {}
    local spawners = Workspace:FindFirstChild("Spawners")
    local wild = spawners and spawners:FindFirstChild("WildPoints")
    if wild then
        for _, region in ipairs(wild:GetChildren()) do
            for _, point in ipairs(region:GetChildren()) do
                local mob = point:GetAttribute("Mob")
                local key = type(mob) == "string" and normalizeMobType(mob) or nil
                if key and point:IsA("BasePart") then
                    key = mobTypeAliases[key] or key
                    local list = cache[key]
                    if not list then list = {}; cache[key] = list end
                    table.insert(list, {
                        pos = point.Position,
                        respawn = tonumber(point:GetAttribute("Respawn")) or 0,
                        region = tostring(point:GetAttribute("Region") or region.Name),
                        boss = point:GetAttribute("Boss") == true,
                    })
                end
            end
        end
    end
    _bossSpawnCache, _bossSpawnCacheAt = cache, now
    return cache
end

local function bossIdentityKeys(boss)
    local keys = {}
    for _, value in ipairs({ boss.id, boss.name }) do
        local key = normalizeMobType(value)
        if key then keys[mobTypeAliases[key] or key] = true end
    end
    if type(boss.name) == "string" then
        local plain = normalizeMobType((boss.name:gsub("%s*%(.-%)%s*$", "")))
        if plain then keys[mobTypeAliases[plain] or plain] = true end
    end
    return keys
end

local function getBossWorldPos(boss, requireLive)
    if type(boss) ~= "table" then return nil end
    local myPos = getHRP() and getHRP().Position
    local bestLive, bestLiveD = nil, math.huge
    for _, mob in ipairs(getAllMobs(nil)) do
        if matchesMobType(mob, boss.id) or matchesMobType(mob, boss.name) then
            local pos = getModelPos(mob)
            local dist = (pos and myPos) and (pos - myPos).Magnitude or 0
            if pos and dist < bestLiveD then bestLiveD, bestLive = dist, pos end
        end
    end
    if bestLive then return bestLive, true, bestLiveD end
    if requireLive then return nil end

    local cache = getBossSpawnCache()
    local bestSpawn, bestSpawnD, bestEntry = nil, math.huge, nil
    for key in pairs(bossIdentityKeys(boss)) do
        for _, entry in ipairs(cache[key] or {}) do
            local dist = myPos and (entry.pos - myPos).Magnitude or 0
            if dist < bestSpawnD then bestSpawnD, bestSpawn, bestEntry = dist, entry.pos, entry end
        end
    end
    if bestSpawn then return bestSpawn, false, bestSpawnD, bestEntry end

    if tonumber(boss.x) and tonumber(boss.z) then
        local x, z = tonumber(boss.x), tonumber(boss.z)
        local pos = Vector3.new(x, findGroundY(x, z, 550), z)
        return pos, false, myPos and (pos - myPos).Magnitude or 0, nil
    end
    return nil
end

local _moveToken, _moveActive = 0, false
local _nativeHum = nil
local _nativeGate = { untilTime = 0, blocked = false, events = {} }
ClientCtx.GroundedMovementSafety = _nativeGate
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
local _noclipParts, _noclipPartsChar, _noclipPartConns = {}, nil, {}

local function disconnectNoclipPartConns()
    for _, conn in ipairs(_noclipPartConns) do
        pcall(function() conn:Disconnect() end)
    end
    _noclipPartConns = {}
    _noclipParts = {}
    _noclipPartsChar = nil
end

local function ensureNoclipParts(char)
    if not char then
        disconnectNoclipPartConns()
        return _noclipParts
    end
    if _noclipPartsChar == char then return _noclipParts end
    disconnectNoclipPartConns()
    _noclipPartsChar = char
    local parts = {}
    if type(char.GetDescendants) == "function" then
        for _, part in ipairs(char:GetDescendants()) do
            if part:IsA("BasePart") then
                parts[#parts + 1] = part
            end
        end
    end
    _noclipParts = parts
    if char.DescendantAdded and type(char.DescendantAdded.Connect) == "function" then
        _noclipPartConns[#_noclipPartConns + 1] = char.DescendantAdded:Connect(function(inst)
            if _noclipPartsChar ~= char then return end
            if inst:IsA("BasePart") then
                _noclipParts[#_noclipParts + 1] = inst
                if next(_noclipOwners) ~= nil then
                    if _noclipBaselines[inst] == nil then
                        _noclipBaselines[inst] = inst.CanCollide
                    end
                    inst.CanCollide = false
                end
            end
        end)
    end
    if char.DescendantRemoving and type(char.DescendantRemoving.Connect) == "function" then
        _noclipPartConns[#_noclipPartConns + 1] = char.DescendantRemoving:Connect(function(inst)
            if _noclipPartsChar ~= char then return end
            for i = #_noclipParts, 1, -1 do
                if _noclipParts[i] == inst then
                    table.remove(_noclipParts, i)
                    break
                end
            end
            _noclipBaselines[inst] = nil
        end)
    end
    return _noclipParts
end

local function clearMovementOwners()
    stopNativeMovement()
    if ClientCtx.MovementStatus then ClientCtx.MovementStatus.active=false; ClientCtx.MovementStatus.reason="CHARACTER_OR_UNLOAD" end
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
    disconnectNoclipPartConns()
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
        if _noclipOwners[owner] == nil and next(_noclipBaselines) == nil then
            return true
        end
        _noclipOwners[owner] = nil
    end
    if next(_noclipOwners) == nil then
        for part, baseline in pairs(_noclipBaselines) do
            if part.Parent then pcall(function() part.CanCollide = baseline end) end
        end
        _noclipBaselines = {}
    elseif char then
        local parts = ensureNoclipParts(char)
        for i = 1, #parts do
            local part = parts[i]
            if part and part.Parent then
                if _noclipBaselines[part] == nil then
                    _noclipBaselines[part] = part.CanCollide
                end
                if part.CanCollide then
                    part.CanCollide = false
                end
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
    if next(_noclipOwners) ~= nil then
        local parts = ensureNoclipParts(char)
        for i = 1, #parts do
            local part = parts[i]
            if part and part.Parent then
                if _noclipBaselines[part] == nil then
                    _noclipBaselines[part] = part.CanCollide
                end
                if part.CanCollide then
                    part.CanCollide = false
                end
            end
        end
    end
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
    if ClientCtx.MovementStatus then ClientCtx.MovementStatus.active=false; ClientCtx.MovementStatus.reason="CANCELLED" end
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
    if ClientCtx and type(ClientCtx.recordHubCommand) == "function" then
        ClientCtx.recordHubCommand("applyMovementStep", root.Position, nextCF.Position)
    end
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
    if ClientCtx and type(ClientCtx.recordHubCommand) == "function" then
        ClientCtx.recordHubCommand("snapCFrame", hrp.Position, cf.Position)
    end
    hrp.AssemblyLinearVelocity = Vector3.zero
    hrp.AssemblyAngularVelocity = Vector3.zero
    hrp.CFrame = cf
    return true
end

-- Guarded long travel follows sampled world surfaces instead of tunnelling through
-- hills on a single ascending chord. This is real geometry, not a grounded flag.
local _surfaceRayParams = nil
local function getSurfaceTransitLeg(currentCF, targetCF, opts)
    local delta = targetCF.Position - currentCF.Position
    local flat = Vector3.new(delta.X, 0, delta.Z)
    if flat.Magnitude <= 32 then return { cf = targetCF, surface = false, final = true } end
    local rp = _surfaceRayParams
    if not rp then
        rp = RaycastParams.new()
        rp.FilterType = Enum.RaycastFilterType.Exclude
        rp.RespectCanCollide = true
        rp.IgnoreWater = true
        _surfaceRayParams = rp
    end
    rp.IgnoreWater = true
    rp.FilterDescendantsInstances = { getChar() }
    local unitFlat = flat.Unit
    local curY = currentCF.Position.Y
    local highTop = math.max(curY, targetCF.Position.Y) + 384
    local localTop = curY + 28

    local function isWalkableHit(h, minNY)
        if not h then return false end
        if h.Normal and h.Normal.Y < (minNY or 0.5) then return false end
        if Enum and Enum.Material and h.Material == Enum.Material.Water then return false end
        return true
    end

    -- Probe near current elevation first so roofs/overhangs/caves above the character
    -- don't force an unnecessary sky-high CLIFF_RISE when walkable ground exists below.
    local function probeHighGround(x, z, minNY)
        local hHigh = Workspace:Raycast(Vector3.new(x, highTop, z), Vector3.new(0, -1200, 0), rp)
        if isWalkableHit(hHigh, minNY) then
            return hHigh
        end
        return nil
    end

    local function probeSolidGround(x, z, minNY)
        local hLocal = Workspace:Raycast(Vector3.new(x, localTop, z), Vector3.new(0, -420, 0), rp)
        if isWalkableHit(hLocal, minNY) then
            return hLocal
        end
        return probeHighGround(x, z, minNY)
    end

    -- Detect steep solid walls/cliffs horizontally (above ground bumps/stairs) so probeSolidGround
    -- never starts its local ray inside a thick mountain block and hits the floor underneath it.
    local function hasWallAhead(dir, dist)
        local span = dir * dist
        local hMid = Workspace:Raycast(currentCF.Position + Vector3.new(0, 2.0, 0), span, rp)
        if hMid and (not hMid.Normal or hMid.Normal.Y < 0.45) then
            return true, hMid
        end
        local hHigh = Workspace:Raycast(currentCF.Position + Vector3.new(0, 5.0, 0), span, rp)
        if hHigh and (not hHigh.Normal or hHigh.Normal.Y < 0.45) then
            return true, hHigh
        end
        return false, nil
    end

    local hum, root = getHum(), getHRP()
    local clearance = hum and root and (hum.HipHeight + root.Size.Y * 0.5) or 3
    clearance = math.clamp(clearance, 2.5, 5)

    local point = currentCF.Position + unitFlat * 32
    local blockedByWall = hasWallAhead(unitFlat, 32)
    local hit = (not blockedByWall) and probeSolidGround(point.X, point.Z, 0.5) or nil
    local stepDir = unitFlat
    local isDetour = false

    -- If straight ahead hits a thick wall/cliff, prefer steering around it in open air
    -- unless detouring has stalled (allowGapCross), in which case climb cleanly over via highTop.
    if blockedByWall then
        local forceWallClimb = (type(opts) == "table" and opts.allowGapCross == true)
        local bestScore, bestHit, bestPt, bestDir, bestSign = math.huge, nil, nil, nil, 0
        if not forceWallClimb then
            local prefSign = (type(opts) == "table" and opts.detourSign) or 0
            local angles = (prefSign < 0)
                and { -25, -50, -75, -90, 25, 50, 75, 90 }
                or  (prefSign > 0)
                and { 25, 50, 75, 90, -25, -50, -75, -90 }
                or  { 25, -25, 50, -50, 75, -75, 90, -90 }
            for _, deg in ipairs(angles) do
                local rad = math.rad(deg)
                local c, s = math.cos(rad), math.sin(rad)
                local candDir = Vector3.new(unitFlat.X * c - unitFlat.Z * s, 0, unitFlat.X * s + unitFlat.Z * c)
                if not hasWallAhead(candDir, 32) then
                    local candPt = currentCF.Position + candDir * 32
                    local candHit = probeSolidGround(candPt.X, candPt.Z, 0.5)
                    if candHit and candHit.Position.Y <= curY + 22 then
                        local candPos = Vector3.new(candPt.X, candHit.Position.Y + clearance, candPt.Z)
                        local distGoal = (Vector3.new(targetCF.Position.X, candPos.Y, targetCF.Position.Z) - candPos).Magnitude
                        local farClear = not hasWallAhead(candDir, 64)
                        local penalty = math.abs(deg) * 0.4 + (farClear and 0 or 35)
                        local sign = deg >= 0 and 1 or -1
                        if prefSign ~= 0 and sign ~= prefSign then
                            penalty = penalty + 140
                        end
                        local score = distGoal + penalty
                        if score < bestScore then
                            bestScore, bestHit, bestPt, bestDir, bestSign = score, candHit, candPt, candDir, sign
                        end
                    end
                end
            end
        end
        if bestHit then
            hit, point, stepDir, isDetour = bestHit, bestPt, bestDir, true
            if type(opts) == "table" then opts.detourSign = bestSign end
        else
            -- No open lateral route (or lateral detour stalled): use highTop to see the real summit for CLIFF_RISE.
            hit = probeHighGround(point.X, point.Z, 0.5)
        end
    end

    -- If straight ahead has no solid seabed/ground, either cross the gap when detouring
    -- has stalled (e.g. peninsula/channel with no land bridge) or fan-out along the coast.
    if not hit then
        local allowGapCross = (type(opts) == "table" and opts.allowGapCross == true)
        if not allowGapCross then
            local prefSign = (type(opts) == "table" and opts.detourSign) or 0
            local angles = (prefSign < 0)
                and { -25, -50, -75, -90, 25, 50, 75, 90 }
                or  (prefSign > 0)
                and { 25, 50, 75, 90, -25, -50, -75, -90 }
                or  { 25, -25, 50, -50, 75, -75, 90, -90 }
            local bestScore, bestHit, bestPt, bestDir, bestSign = math.huge, nil, nil, nil, 0
            for _, deg in ipairs(angles) do
                local rad = math.rad(deg)
                local c, s = math.cos(rad), math.sin(rad)
                local candDir = Vector3.new(unitFlat.X * c - unitFlat.Z * s, 0, unitFlat.X * s + unitFlat.Z * c)
                local candPt = currentCF.Position + candDir * 32
                local candHit = probeSolidGround(candPt.X, candPt.Z, 0.5)
                if candHit then
                    local candPos = Vector3.new(candPt.X, candHit.Position.Y + clearance, candPt.Z)
                    local distGoal = (Vector3.new(targetCF.Position.X, candPos.Y, targetCF.Position.Z) - candPos).Magnitude
                    local farPt = currentCF.Position + candDir * 64
                    local farHit = probeSolidGround(farPt.X, farPt.Z, 0.45)
                    local penalty = math.abs(deg) * 0.35 + (farHit and 0 or 28)
                    local sign = deg >= 0 and 1 or -1
                    if prefSign ~= 0 and sign ~= prefSign then
                        penalty = penalty + 90
                    end
                    local score = distGoal + penalty
                    if score < bestScore then
                        bestScore, bestHit, bestPt, bestDir, bestSign = score, candHit, candPt, candDir, sign
                    end
                end
            end
            if bestHit then
                hit, point, stepDir, isDetour = bestHit, bestPt, bestDir, true
                if type(opts) == "table" then opts.detourSign = bestSign end
            end
        end

        if not hit then
            -- No viable land detour (or detour stalled): step directly across the gap
            -- toward the next solid landmass ahead so we never oscillate on a shoreline.
            local farY = curY
            for _, probeDist in ipairs({ 64, 96, 128, 192, 256, 320 }) do
                local probePt = currentCF.Position + unitFlat * probeDist
                local farHit = probeSolidGround(probePt.X, probePt.Z, 0.45)
                if farHit then
                    farY = farHit.Position.Y + clearance
                    break
                end
            end
            local stepY = curY + math.clamp(farY - curY, -12, 12)
            local crossPt = Vector3.new(point.X, stepY, point.Z)
            return { cf = CFrame.lookAt(crossPt, crossPt + unitFlat), surface = false, gapCross = true }
        end
    end

    local y = hit.Position.Y + clearance
    -- Sample midpoint surface to avoid clipping horizontally through ridges/hills between legs.
    local mid = currentCF.Position + stepDir * 16
    local midHit = hasWallAhead(stepDir, 18) and probeHighGround(mid.X, mid.Z, 0.35) or probeSolidGround(mid.X, mid.Z, 0.35)
    if midHit then
        local midY = midHit.Position.Y + clearance
        if midY > y + 2 then
            y = midY
        end
    end
    -- Cliffs rise vertically in clear near-side space before moving over the edge.
    -- Both legs still pass through stepMovementCF, so no coordinate jump is added.
    local allowRise = not (type(opts) == "table" and opts.skipRise)
    if allowRise and y > curY + 10 then
        local risePt = Vector3.new(currentCF.Position.X, y + 2, currentCF.Position.Z)
        return { cf = CFrame.lookAt(risePt, risePt + stepDir), surface = false, rise = true, detour = isDetour }
    end
    point = Vector3.new(point.X, y, point.Z)
    return { cf = CFrame.lookAt(point, point + stepDir), surface = true, detour = isDetour }
end
-- END SURFACE TRANSIT PLANNER

local transitProfiles, transitProfileOrder = {}, {}
local _globalTransitSpeedCap = nil
local _airborneSince = nil
ClientCtx.TransitGuardProfiles = transitProfiles
ClientCtx.resetTransitSpeedCap = function()
    _globalTransitSpeedCap = nil
    _airborneSince = nil
end

local _sprintCtrlCached = nil
local function getNativeSprintController()
    if _sprintCtrlCached ~= nil then return _sprintCtrlCached or nil end
    if ReplicatedStorage and type(ReplicatedStorage.FindFirstChild) == "function" then
        local ok, sc = pcall(function()
            return require(ReplicatedStorage.Modules.Client.Controllers.SprintController)
        end)
        if ok and type(sc) == "table" and type(sc.ChangeState) == "function" then
            _sprintCtrlCached = sc
            return sc
        end
    end
    _sprintCtrlCached = false
    return nil
end

-- Native travel: normal collisions, game-owned speed, real pathfinding and jumping.
-- No position/velocity writes, spoofed attributes, or report suppression are needed.
local function moveGroundedToCFrame(targetCF, stillWanted)
    if _nativeGate.blocked or os.clock() < _nativeGate.untilTime then return false end
    clearMovementOwners()
    local char, root, hum = getChar(), getHRP(), getHum()
    if not char or not root or not hum or hum.Health <= 0 then return false end
    local tok, started = _moveToken, os.clock()
    _moveActive, _nativeHum = true, hum
    local sprintCtrl = getNativeSprintController()
    local prevSprint = nil
    if sprintCtrl then
        local okS, curS = pcall(function() return sprintCtrl.IsSprinting and sprintCtrl.IsSprinting() or false end)
        prevSprint = okS and curS or false
        pcall(sprintCtrl.ChangeState, true)
    end
    local status = { active = true, route = "GROUNDED_PATH", corrections = 0, paths = 0 }
    ClientCtx.MovementStatus = status
    local goal = targetCF.Position
    local function valid()
        return tok == _moveToken and isAliveEpoch() and isGroundedMovement()
            and getChar() == char and getHRP() == root and getHum() == hum
            and hum.Parent and hum.Health > 0 and (not stillWanted or stillWanted())
    end
    local function finish(reason, success)
        status.active, status.reason = false, reason
        if sprintCtrl and prevSprint ~= nil then
            pcall(sprintCtrl.ChangeState, prevSprint)
        end
        if tok == _moveToken then
            _moveActive = false
            stopNativeMovement()
            if not success and reason ~= "CANCELLED" then _nativeGate.untilTime = os.clock() + 2 end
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
        local function snapSegmentToTerrain(pt)
            if not (Workspace and type(Workspace.Raycast) == "function" and RaycastParams) then
                return pt, true
            end
            local rp = _surfaceRayParams
            if not rp then
                rp = RaycastParams.new()
                rp.FilterType = Enum.RaycastFilterType.Exclude
                rp.RespectCanCollide = true
                _surfaceRayParams = rp
            end
            rp.FilterDescendantsInstances = { char }
            local topY = math.max(root.Position.Y, goal.Y) + 220
            local segHit = Workspace:Raycast(Vector3.new(pt.X, topY, pt.Z), Vector3.new(0, -1000, 0), rp)
            if segHit then
                return Vector3.new(pt.X, segHit.Position.Y + 2.5, pt.Z), (segHit.Normal == nil or segHit.Normal.Y >= 0.45)
            end
            return pt, false
        end
        if delta.Magnitude > 96 then
            segment = snapSegmentToTerrain(segment)
        end
        local function computeSegmentPath(destPos)
            local p
            local okP, errP = pcall(function()
                p = game:GetService("PathfindingService"):CreatePath({
                    AgentRadius = 2.5, AgentHeight = 6, AgentCanJump = true, WaypointSpacing = 4,
                })
                p:ComputeAsync(root.Position, destPos)
            end)
            return okP, errP, p
        end
        local ok, err, path = computeSegmentPath(segment)
        if not valid() then return finish("CANCELLED", false) end
        -- On long outdoor routes, if the straight-line 96-stud point lands on a cliff/house/obstacle,
        -- try bounded shorter/angled fan-out waypoints around it before failing with NO_PATH.
        if (not ok or path.Status ~= Enum.PathStatus.Success) and delta.Magnitude > 96
            and Workspace and type(Workspace.Raycast) == "function" then
            local flatDir = Vector3.new(delta.X, 0, delta.Z)
            if flatDir.Magnitude > 0.1 then
                local unitF = flatDir.Unit
                local fanOffsets = {
                    { 64, 0 }, { 64, 35 }, { 64, -35 }, { 48, 65 }, { 48, -65 },
                }
                for _, spec in ipairs(fanOffsets) do
                    if not valid() then return finish("CANCELLED", false) end
                    local rad = math.rad(spec[2])
                    local c, s = math.cos(rad), math.sin(rad)
                    local dir = Vector3.new(unitF.X * c - unitF.Z * s, 0, unitF.X * s + unitF.Z * c)
                    local cand, walkable = snapSegmentToTerrain(root.Position + dir * spec[1])
                    if walkable then
                        local okF, errF, pathF = computeSegmentPath(cand)
                        if not valid() then return finish("CANCELLED", false) end
                        if okF and pathF and pathF.Status == Enum.PathStatus.Success then
                            ok, err, path, segment = okF, errF, pathF, cand
                            break
                        end
                    end
                end
            end
        end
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

local CAVE_WAYPOINTS = {
    {
        name = "CentipedeCave",
        min = Vector3.new(580, 15, 1485),
        max = Vector3.new(880, 118, 1985),
        entry = Vector3.new(590, 56, 1490),
    },
}

local function isInsideXZ(p, bmin, bmax)
    return p.X >= bmin.X and p.X <= bmax.X
        and p.Z >= bmin.Z and p.Z <= bmax.Z
end

local function isInsideBox(p, bmin, bmax)
    return isInsideXZ(p, bmin, bmax)
        and p.Y >= bmin.Y and p.Y <= bmax.Y
end

local function moveToCFrame(targetCF, forceInstant, stillWanted, _viaCaveEntry)
    if typeof(targetCF) ~= "CFrame" then return false end
    if type(ClientCtx.releaseFallExemption) == "function" then
        ClientCtx.releaseFallExemption()
    end
    local char = getChar()
    local hrp = getHRP(char)
    local hum = getHum(char)
    if not hrp or not hum then return false end

    -- Route into enclosed caves through their entrance instead of flying over the mountain roof.
    if not forceInstant and not _viaCaveEntry then
        local tp = targetCF.Position
        local cp = hrp.Position
        for _, cave in ipairs(CAVE_WAYPOINTS) do
            if isInsideXZ(tp, cave.min, cave.max) then
                -- If findGroundY hit the mountain roof above the cave ceiling, clamp target to cave floor elevation.
                if tp.Y > cave.max.Y then
                    targetCF = CFrame.new(tp.X, cave.entry.Y, tp.Z)
                    tp = targetCF.Position
                end
                if not isInsideBox(cp, cave.min, cave.max) and (cp - cave.entry).Magnitude > 45 then
                    local okEntry = moveToCFrame(CFrame.new(cave.entry), false, stillWanted, true)
                    if not okEntry then return false end
                    char = getChar()
                    hrp = getHRP(char)
                    hum = getHum(char)
                    if not hrp or not hum or hum.Health <= 0 then return false end
                end
                break
            end
        end
    end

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
    local startedGrounded = (not hum.PlatformStand)
        and (not Enum or not Enum.Material or hum.FloorMaterial ~= Enum.Material.Air)
    if startedGrounded then _airborneSince = nil end
    if not setPhysicsHold("Glide", true) or not setNoclipOwner("Glide", true) then
        setPhysicsHold("Glide", false)
        setNoclipOwner("Glide", false)
        return false
    end
    _moveActive = true
    local completed = false
    local lastT = os.clock()
    if not _airborneSince then _airborneSince = lastT end
    local lastCommandedCF, stableArrivalAt = nil, nil
    local surfaceTravel = S.farm and S.farm.movementGuard and (targetCF.Position - hrp.Position).Magnitude > 80
    local transitLeg, lastSurfacePause = nil, os.clock()
    local transitOpts = { detourSign = 0, skipRise = false, allowGapCross = false }
    local consecutiveRises = 0
    local detourNoProgress = 0
    local bestFlatRem = Vector3.new(targetCF.Position.X - hrp.Position.X, 0, targetCF.Position.Z - hrp.Position.Z).Magnitude
    local profileKey = string.format("%.0f:%.0f:%.0f", targetCF.Position.X / 32, targetCF.Position.Y / 32, targetCF.Position.Z / 32)
    local profile = surfaceTravel and transitProfiles[profileKey] or nil
    if surfaceTravel and not profile then
        profile = { corrections = 0 }
        transitProfiles[profileKey] = profile
        table.insert(transitProfileOrder, profileKey)
        if #transitProfileOrder > 16 then transitProfiles[table.remove(transitProfileOrder, 1)] = nil end
    end
    if profile and profile.speedCap then speed = math.min(speed, profile.speedCap) end
    if surfaceTravel and _globalTransitSpeedCap then speed = math.min(speed, _globalTransitSpeedCap) end
    local lastWantedCheck = os.clock()
    local lastTouchdownProbe = 0
    local progressPos = hrp.Position
    local lastProgressAt = os.clock()
    local stallEscapes = 0
    ClientCtx.MovementStatus = {active=true, target={x=targetCF.Position.X,y=targetCF.Position.Y,z=targetCF.Position.Z}, corrections=0, largeCorrections=0, maxExternalDisplacement=0, surfaceLegs=0, groundedPauses=0, effectiveSpeed=speed, globalSpeedCap=_globalTransitSpeedCap}

    while isAliveEpoch() and tok == _moveToken do
        char = getChar()
        hrp = getHRP(char)
        hum = getHum(char)
        if not hrp or not hum or hum ~= moveHum or hum.Health <= 0 then break end
        local now = os.clock()
        if not _airborneSince then _airborneSince = now end
        if stillWanted and (now - lastWantedCheck) >= 0.2 then
            lastWantedCheck = now
            if not stillWanted() then break end
        end
        setPhysicsHold("Glide", true)
        setNoclipOwner("Glide", true)
        hrp.AssemblyLinearVelocity = Vector3.zero
        hrp.AssemblyAngularVelocity = Vector3.zero

        local dt = now - lastT
        lastT = now

        local diff = targetCF.Position - hrp.Position
        local rem = diff.Magnitude
        if (hrp.Position - progressPos).Magnitude >= 4 then
            progressPos = hrp.Position
            lastProgressAt = now
            stallEscapes = 0
        elseif rem > 6 and (now - lastProgressAt) >= 2.8 then
            stallEscapes = stallEscapes + 1
            lastProgressAt = now
            transitLeg = nil
            consecutiveRises = 0
            transitOpts.detourSign = (transitOpts.detourSign == 1) and -1 or 1
            transitOpts.allowGapCross = true
            ClientCtx.MovementStatus.route = "STALL_DETOUR"
            if stallEscapes >= 3 then
                ClientCtx.MovementStatus.reason = "STALLED"
                break
            end
        end
        if lastCommandedCF then
            local correction=(hrp.Position-lastCommandedCF.Position).Magnitude
            ClientCtx.MovementStatus.maxExternalDisplacement = math.max(ClientCtx.MovementStatus.maxExternalDisplacement, correction)
            if correction > 8 then
                ClientCtx.MovementStatus.largeCorrections = ClientCtx.MovementStatus.largeCorrections + 1
                if profile then
                    profile.corrections = profile.corrections + 1
                    local minimum = math.clamp(tonumber(hum.WalkSpeed) or 16, 16, 48)
                    local globalFloor = math.min(55, math.clamp(tonumber(S.ui.glideSpeed) or 55, 45, 420))
                    local newCap = math.max(minimum, globalFloor, speed * 0.5)
                    profile.speedCap = newCap
                    _globalTransitSpeedCap = math.min(_globalTransitSpeedCap or math.huge, newCap)
                    speed = math.min(speed, newCap)
                    ClientCtx.MovementStatus.effectiveSpeed = speed
                    ClientCtx.MovementStatus.globalSpeedCap = _globalTransitSpeedCap
                    ClientCtx.MovementStatus.adaptation = "CORRECTION_SPEED_BACKOFF"
                end
            end
            if correction>0.5 then
                ClientCtx.MovementStatus.corrections=ClientCtx.MovementStatus.corrections+1
                ClientCtx.MovementStatus.lastCorrection=correction
                stableArrivalAt=nil
                if correction > 8 then transitLeg = nil end
                if type(ClientCtx.classifyDisplacement) == "function" then
                    local cls, action = ClientCtx.classifyDisplacement("GLIDE", hrp.Position, lastCommandedCF.Position, {
                        correction = correction,
                        surfaceTravel = surfaceTravel,
                        hum = hum,
                    })
                    ClientCtx.MovementStatus.lastClassification = cls
                    if action == "STOP" then
                        ClientCtx.MovementStatus.reason = "REPEATED_CORRECTIONS"
                        break
                    end
                end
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
            -- Enforce bounded continuous airtime across legs and across back-to-back moveToCFrame calls:
            -- if airborne >= 2.4s (e.g. descending a tall cliff), touch down on real walkable ground below.
            -- Never abort an active CLIFF_RISE leg into AIRTIME_TOUCHDOWN, which would drop back to the
            -- same floor and repeat CLIFF_RISE indefinitely.
            local airborneDur = _airborneSince and (now - _airborneSince) or 0
            if airborneDur >= 2.4 and (not transitLeg or (not transitLeg.touchdown and not transitLeg.rise))
                and (now - lastTouchdownProbe) >= 0.4
                and Workspace and type(Workspace.Raycast) == "function" and RaycastParams then
                lastTouchdownProbe = now
                local rp = _surfaceRayParams
                if not rp then
                    rp = RaycastParams.new()
                    rp.FilterType = Enum.RaycastFilterType.Exclude
                    rp.RespectCanCollide = true
                    rp.IgnoreWater = true
                    _surfaceRayParams = rp
                end
                rp.IgnoreWater = true
                rp.FilterDescendantsInstances = { char }
                local downHit = Workspace:Raycast(hrp.Position + Vector3.new(0, 1.5, 0), Vector3.new(0, -160, 0), rp)
                if downHit and downHit.Position.Y <= hrp.Position.Y + 1.0
                    and (downHit.Normal == nil or downHit.Normal.Y >= 0.45)
                    and (not Enum or not Enum.Material or downHit.Material ~= Enum.Material.Water) then
                    local clearance = math.clamp((hum.HipHeight or 2) + (hrp.Size and hrp.Size.Y * 0.5 or 1), 2.5, 5)
                    if (hrp.Position.Y - downHit.Position.Y) > (clearance + 2.0) then
                        local groundPt = Vector3.new(hrp.Position.X, downHit.Position.Y + clearance, hrp.Position.Z)
                        local flatLook = Vector3.new(diff.X, 0, diff.Z)
                        if flatLook.Magnitude < 0.05 then flatLook = Vector3.new(0, 0, -1) end
                        transitLeg = { cf = CFrame.lookAt(groundPt, groundPt + flatLook.Unit), surface = true, touchdown = true }
                        ClientCtx.MovementStatus.route = "AIRTIME_TOUCHDOWN"
                    else
                        -- Already at ground elevation; reset airborne timer instead of creating a zero-length touchdown leg.
                        _airborneSince = now
                    end
                end
            end
            if not transitLeg or (transitLeg.cf.Position - hrp.Position).Magnitude < 0.6 then
                local needLanding = transitLeg and transitLeg.surface
                    and (transitLeg.touchdown or (now - lastSurfacePause >= 1.2) or airborneDur >= 2.0)
                if needLanding and Workspace and type(Workspace.Raycast) == "function" and RaycastParams then
                    local rp = _surfaceRayParams
                    if not rp then
                        rp = RaycastParams.new()
                        rp.FilterType = Enum.RaycastFilterType.Exclude
                        rp.RespectCanCollide = true
                        rp.IgnoreWater = true
                        _surfaceRayParams = rp
                    end
                    rp.IgnoreWater = true
                    rp.FilterDescendantsInstances = { char }
                    local floorChk = Workspace:Raycast(hrp.Position + Vector3.new(0, 1.0, 0), Vector3.new(0, -10, 0), rp)
                    if not floorChk or floorChk.Position.Y > hrp.Position.Y + 0.5
                        or (floorChk.Normal and floorChk.Normal.Y < 0.45) then
                        needLanding = false
                    elseif type(Workspace.GetPartBoundsInBox) == "function" and OverlapParams then
                        local op = OverlapParams.new()
                        op.FilterType = Enum.RaycastFilterType.Exclude
                        op.FilterDescendantsInstances = { char }
                        local overlaps = Workspace:GetPartBoundsInBox(hrp.CFrame + Vector3.new(0, 0.8, 0), Vector3.new(0.8, 1.4, 0.8), op)
                        for oi = 1, #overlaps do
                            local opart = overlaps[oi]
                            if opart and opart.CanCollide then
                                needLanding = false
                                break
                            end
                        end
                    end
                    if not needLanding then
                        lastSurfacePause = now
                        _airborneSince = now
                    end
                end
                if needLanding then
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
                        ClientCtx.MovementStatus.confirmedLandings = (ClientCtx.MovementStatus.confirmedLandings or 0) + 1
                        _airborneSince = nil
                    end
                    if tok ~= _moveToken or not isAliveEpoch() or getHum(getChar()) ~= moveHum or moveHum.Health <= 0 then break end
                    hrp = getHRP(getChar())
                    if not hrp then break end
                    setPhysicsHold("Glide", true)
                    setNoclipOwner("Glide", true)
                    ClientCtx.MovementStatus.groundedPauses = ClientCtx.MovementStatus.groundedPauses + 1
                    lastSurfacePause, lastT, lastCommandedCF = os.clock(), os.clock(), nil
                    if not _airborneSince then _airborneSince = lastT end
                    dt = 0
                end
                local flatRemNow = Vector3.new(targetCF.Position.X - hrp.Position.X, 0, targetCF.Position.Z - hrp.Position.Z).Magnitude
                if flatRemNow < bestFlatRem - 18 then
                    bestFlatRem = flatRemNow
                    detourNoProgress = 0
                    transitOpts.detourSign = 0
                    transitOpts.allowGapCross = false
                end
                transitOpts.skipRise = (consecutiveRises >= 2)
                transitOpts.allowGapCross = (detourNoProgress >= 2)
                transitLeg = getSurfaceTransitLeg(hrp.CFrame, targetCF, transitOpts)
                if transitLeg then
                    ClientCtx.MovementStatus.surfaceLegs = ClientCtx.MovementStatus.surfaceLegs + 1
                    if transitLeg.rise then
                        consecutiveRises = consecutiveRises + 1
                        ClientCtx.MovementStatus.route = "CLIFF_RISE"
                    elseif transitLeg.gapCross then
                        consecutiveRises = 0
                        ClientCtx.MovementStatus.route = "GAP_CROSS"
                    elseif transitLeg.detour then
                        consecutiveRises = 0
                        detourNoProgress = detourNoProgress + 1
                        ClientCtx.MovementStatus.route = "COAST_REROUTE"
                    else
                        consecutiveRises = 0
                        ClientCtx.MovementStatus.route = "SURFACE"
                    end
                else
                    consecutiveRises = 0
                    ClientCtx.MovementStatus.route = "DIRECT_NO_SURFACE"
                end
            end
            if transitLeg then stepTarget = transitLeg.cf end
        end
        lastCommandedCF = applyMovementStep(hrp, stepTarget, dt, speed)
        ClientCtx.MovementStatus.engine = S.ui.physicsMovement and "PHYSICS_VELOCITY" or "CFRAME"
        if RunService.PreSimulation then RunService.PreSimulation:Wait() else RunService.Heartbeat:Wait() end
    end

    -- A cancelled coroutine must never restore over its replacement's state.
    if tok == _moveToken then
        if ClientCtx.MovementStatus then ClientCtx.MovementStatus.active=false end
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

ClientCtx.S              = S
ClientCtx.isGroundedMovement = isGroundedMovement
ClientCtx.resetGroundedMovement = function()
    _nativeGate.blocked, _nativeGate.untilTime, _nativeGate.events = false, 0, {}
end
ClientCtx.clearMovementOwners = clearMovementOwners
ClientCtx.ELD            = ELD
ClientCtx.THEMES         = THEMES
ClientCtx.applyTheme     = applyTheme
ClientCtx.notify         = notify
ClientCtx.isAliveEpoch   = isAliveEpoch
ClientCtx.regConn        = regConn
ClientCtx.regCleanup     = regCleanup
ClientCtx.regTask        = regTask
ClientCtx.bumpTaskTokens = bumpTaskTokens
ClientCtx.spawnLoop      = spawnLoop

do
    local cmdSeq = 0
    local corrEvents = {}
    ClientCtx.recordHubCommand = function(kind, fromPos, toPos)
        cmdSeq = cmdSeq + 1
        local now = os.clock()
        local cmd = { seq = cmdSeq, kind = tostring(kind or "step"), fromPos = fromPos, toPos = toPos, at = now }
        ClientCtx.LastHubCommand = cmd
        local pi = ClientCtx.PhaseInstr
        if type(pi) == "table" and type(pi.buf) == "table" then
            local sz = pi.size or 64
            local idx = (pi.head % sz) + 1
            pi.head = idx
            pi.count = math.min((pi.count or 0) + 1, sz)
            pi.buf[idx] = cmd
        end
        return cmd
    end

    ClientCtx.stopAutomatedMovement = function(reason, detail)
        local c = ClientCtx.Combat
        if type(c) == "table" then
            c.movement = c.movement or {}
            c.movement.blocked = true
            c.movement.pauseReason = tostring(reason or "STOPPED")
            c.movement.stopDetail = detail
            c.holdTarget = nil
            c.holdCF = nil
        end
        S.farm.enabled = false
        S.farm.fastM1 = false
        S.quests.autoStoryQuest = false
        S.quests.autoGuildBoard = false
        S.quests.autoBossBounty = false
        S.gather.enabled = false
        S.gather.mineEnabled = false
        S.gather.chopEnabled = false
        S.gather.harvestEnabled = false
        S.fish.enabled = false
        S.player.flyEnabled = false
        for _, id in ipairs({ "FarmEnabled", "FastM1", "AutoStoryQuest", "AutoGuildBoard", "AutoBossBounty", "MineEnabled", "ChopEnabled", "HarvestEnabled", "AutoFish", "FlyEnabled" }) do
            local t = (ClientCtx.Toggles and ClientCtx.Toggles[id]) or (Library and Library.Toggles and Library.Toggles[id])
            if t and type(t.SetValue) == "function" then
                pcall(function() t:SetValue(false) end)
            end
        end
        bumpTaskTokens("bow")
        bumpTaskTokens("holdSkill")
        if type(cancelMove) == "function" then pcall(cancelMove) end
        if type(ClientCtx.clearCombatHold) == "function" then pcall(ClientCtx.clearCombatHold) end
        if type(ClientCtx.stopFlightCleanly) == "function" then pcall(ClientCtx.stopFlightCleanly) end
    end

    ClientCtx.classifyDisplacement = function(phase, actualPos, expectedPos, ctx)
        ctx = ctx or {}
        local now = os.clock()
        local dist = tonumber(ctx.correction) or ((actualPos and expectedPos) and (actualPos - expectedPos).Magnitude or 0)
        local cmd = ClientCtx.LastHubCommand
        local cls = "UNKNOWN"
        if ctx.rootChanged or (cmd and (now - (cmd.at or 0)) <= 0.12 and cmd.kind == "snapCFrame") then
            cls = "hub-ordered"
        elseif ctx.recentDamage == true then
            cls = "normal gameplay"
        else
            local qState = ClientCtx.MovementCallbackStats and ClientCtx.MovementCallbackStats.quarantineState
            if qState == "DEGRADED" or (ClientCtx.MovementCallbackStats and ClientCtx.MovementCallbackStats.ready == false) then
                cls = "attributable local correction"
            elseif dist > 25 and qState == "ACTIVE" then
                cls = "confirmed server correction"
            end
        end
        local pi = ClientCtx.PhaseInstr
        if type(pi) == "table" and type(pi.buf) == "table" then
            local sz = pi.size or 64
            local idx = (pi.head % sz) + 1
            pi.head = idx
            pi.count = math.min((pi.count or 0) + 1, sz)
            pi.buf[idx] = {
                at = now,
                phase = tostring(phase or "GLIDE"),
                class = cls,
                dist = dist,
                serverUnverified = (cls == "confirmed server correction") or nil,
            }
        end
        if cls ~= "hub-ordered" and cls ~= "normal gameplay" and dist > 14 then
            -- Debounce per-incident: a single rubberband often spans 2-3 frames or both GLIDE and CombatHold.
            local lastEv = corrEvents[#corrEvents]
            if lastEv and (now - lastEv.at) < 1.2 then
                if dist > lastEv.dist then lastEv.dist = dist end
                local qState = ClientCtx.MovementCallbackStats and ClientCtx.MovementCallbackStats.quarantineState
                if qState == "DEGRADED" then
                    ClientCtx.stopAutomatedMovement("GUARD_DEGRADED", {
                        classification = cls,
                        dist = dist,
                        serverUnverified = (cls == "confirmed server correction"),
                    })
                    return cls, "STOP"
                end
                return cls, "CONTINUE"
            end
            local fresh = {}
            local largeCount, medCount = 0, 0
            for _, ev in ipairs(corrEvents) do
                if (now - ev.at) <= 15 then
                    fresh[#fresh + 1] = ev
                    if ev.dist > 35 then largeCount = largeCount + 1 end
                    medCount = medCount + 1
                end
            end
            fresh[#fresh + 1] = { at = now, dist = dist, class = cls }
            if dist > 35 then largeCount = largeCount + 1 end
            medCount = medCount + 1
            corrEvents = fresh
            local qState = ClientCtx.MovementCallbackStats and ClientCtx.MovementCallbackStats.quarantineState
            if largeCount >= 3 or medCount >= 5 or qState == "DEGRADED" then
                ClientCtx.stopAutomatedMovement("REPEATED_CORRECTIONS", {
                    classification = cls,
                    dist = dist,
                    largeCount = largeCount,
                    medCount = medCount,
                    serverUnverified = (cls == "confirmed server correction"),
                })
                return cls, "STOP"
            end
        end
        return cls, "CONTINUE"
    end
    ClientCtx.clearCorrectionHistory = function()
        corrEvents = {}
    end
end
ClientCtx.getChar        = getChar
ClientCtx.getHRP         = getHRP
ClientCtx.getHum         = getHum
ClientCtx.getModelPos    = getModelPos
ClientCtx.getMobHP       = getMobHP
ClientCtx.isMobAlive     = isMobAlive
ClientCtx.isBossModel    = isBossModel
ClientCtx.getMobDisplayName = getMobDisplayName
ClientCtx.matchesMobType    = matchesMobType
ClientCtx.getAllMobs      = getAllMobs
ClientCtx.isLocalAlive   = isLocalAlive
ClientCtx.getPingSec     = getPingSec
ClientCtx.getEvents      = getEvents
ClientCtx.getAddonRemote = getAddonRemote
ClientCtx.getToolManager = getToolManager
ClientCtx.getPlayerDataFolder = getPlayerDataFolder
ClientCtx.getStatVal     = getStatVal
ClientCtx.getEquippedToolInfo = getEquippedToolInfo
ClientCtx.getWeaponCategory   = getWeaponCategory
ClientCtx.findGroundY    = findGroundY
ClientCtx.getBossWorldPos = getBossWorldPos
ClientCtx.cancelMove     = cancelMove
ClientCtx.setPhysicsHold = setPhysicsHold
ClientCtx.setNoclipOwner  = setNoclipOwner
ClientCtx.refreshMovementOwners = refreshMovementOwners
ClientCtx.getSurfaceTransitLeg = getSurfaceTransitLeg
ClientCtx.isMoveActive   = isMoveActive
ClientCtx.stepMovementCF = stepMovementCF
ClientCtx.applyMovementStep = applyMovementStep
ClientCtx.snapCFrame     = snapCFrame
ClientCtx.moveToCFrame   = moveToCFrame
ClientCtx.moveToXZ       = moveToXZ
ClientCtx.triggerPrompt  = triggerPrompt

-- ============================================================================
-- FLUFFY — 02 ACTION LOOP, TARGETING & SKILLS
-- ============================================================================
do
    local S              = ClientCtx.S
    local ELD            = ClientCtx.ELD
    local isAliveEpoch   = ClientCtx.isAliveEpoch
    local spawnLoop      = ClientCtx.spawnLoop
    local regCleanup     = ClientCtx.regCleanup
    local getChar        = ClientCtx.getChar
    local getHRP         = ClientCtx.getHRP
    local getHum         = ClientCtx.getHum
    local getModelPos    = ClientCtx.getModelPos
    local getMobHP       = ClientCtx.getMobHP
    local isMobAlive     = ClientCtx.isMobAlive
    local isBossModel    = ClientCtx.isBossModel
    local getMobDisplayName = ClientCtx.getMobDisplayName
    local matchesMobType = ClientCtx.matchesMobType
    local getAllMobs      = ClientCtx.getAllMobs
    local isLocalAlive   = ClientCtx.isLocalAlive
    local getEvents      = ClientCtx.getEvents
    local getAddonRemote = ClientCtx.getAddonRemote
    local getToolManager = ClientCtx.getToolManager
    local getPlayerDataFolder = ClientCtx.getPlayerDataFolder
    local getEquippedToolInfo = ClientCtx.getEquippedToolInfo
    local getWeaponCategory   = ClientCtx.getWeaponCategory
    local moveToCFrame   = ClientCtx.moveToCFrame
    local cancelMove     = ClientCtx.cancelMove
    local getBossWorldPos = ClientCtx.getBossWorldPos
    local notify         = ClientCtx.notify

    -- Runtime status shared across modules
    ClientCtx.Combat = ClientCtx.Combat or {
        currentTarget      = nil,
        holdTarget         = nil,
        holdCF             = nil,
        combatAimPos       = nil,
        currentTargetName  = "None",
        activeHuntMob      = nil,   -- Populated by 06 Guild Board / Boss Bounty
        activeBountyMob    = nil,
        playerGuardPaused  = false, -- Populated by 08 PlayerGuard
        acAlertPaused      = false, -- Populated by 08 ACAlert listener
        killsSession       = 0,
        lastSkillCastAt    = {},
        lastFastM1At       = 0,
        lastHeavyAt        = 0,
        _bowBusy           = false,
        _bowCooldownUntil  = 0,
    }
    local CombatState = ClientCtx.Combat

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

    local function resolveOrderedClassSkills(equippedList)
        local raw = type(equippedList) == "table" and equippedList or getEquippedClassSkillList()
        local filter = S.farm and S.farm.skillFilter
        local hasFilter = false
        if type(filter) == "table" then
            for _, on in pairs(filter) do
                if on == true then hasFilter = true; break end
            end
        end
        local allowed, allowedSet = {}, {}
        for _, skId in ipairs(raw) do
            if not hasFilter or (type(filter) == "table" and filter[skId] == true) then
                allowed[#allowed + 1] = skId
                allowedSet[skId] = true
            end
        end
        local ordered, used = {}, {}
        local prios = {
            S.farm and S.farm.skillPrio1,
            S.farm and S.farm.skillPrio2,
            S.farm and S.farm.skillPrio3,
            S.farm and S.farm.skillPrio4,
        }
        for _, pid in ipairs(prios) do
            if type(pid) == "string" and pid ~= "" and pid ~= "Auto" and allowedSet[pid] and not used[pid] then
                used[pid] = true
                ordered[#ordered + 1] = pid
            end
        end
        for _, skId in ipairs(allowed) do
            if not used[skId] then
                used[skId] = true
                ordered[#ordered + 1] = skId
            end
        end
        return ordered
    end
    -- END EQUIPPED SKILL LIST

    -- Equip the selected weapon slot (E here), never the first numeric skill Tool.
    local _lastEquipTry, _equipCharacter, _equipUID = -math.huge, nil, nil
    local _equipData = nil
    local _equipUidCache = {}
    local equipStatus = { state = "IDLE", attempts = 0 }
    ClientCtx.WeaponEquipStatus = equipStatus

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
            local cached = _equipUidCache[uid]
            if cached == nil then
                local cSkill, cItem = false, false
                if type(_equipData.func.getSkillData) == "function" then
                    local ok, result = pcall(_equipData.func.getSkillData, uid)
                    if ok and result then cSkill = result end
                end
                if type(_equipData.func.get) == "function" then
                    local ok, result = pcall(_equipData.func.get, uid)
                    if ok and result then cItem = result end
                end
                cached = { skill = cSkill, item = cItem }
                _equipUidCache[uid] = cached
            end
            skill = cached.skill or nil
            item = cached.item or nil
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

        local wantedZone = (mode == "Selected Zone") and tostring(S.farm.selectedZone or ""):lower() or nil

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
            elseif wantedZone then
                allowed = (getMobZoneName(mob):lower() == wantedZone)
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
    -- For grounded/Behind modes, clamp against walls behind the mob and snap Y to real ground
    -- so the character doesn't float over slopes or clip into cliffs/walls during combat.
    local _farmRayParams = nil
    local function getFarmRayParams(mob)
        if not (Workspace and type(Workspace.Raycast) == "function" and RaycastParams) then
            return nil
        end
        local rp = _farmRayParams
        if not rp then
            rp = RaycastParams.new()
            rp.FilterType = Enum.RaycastFilterType.Exclude
            rp.RespectCanCollide = true
            rp.IgnoreWater = true
            _farmRayParams = rp
        end
        rp.IgnoreWater = true
        local excl = {}
        if mob then excl[#excl + 1] = mob end
        local myChar = getChar()
        if myChar then excl[#excl + 1] = myChar end
        local mobsFolder = Workspace:FindFirstChild("Mobs")
        if mobsFolder then excl[#excl + 1] = mobsFolder end
        rp.FilterDescendantsInstances = excl
        return rp
    end

    local function hasRangedLOS(fromPos, targetPos, mob)
        local rp = getFarmRayParams(mob)
        if not rp then return true end
        local eyeFrom = Vector3.new(fromPos.X, fromPos.Y + 1.6, fromPos.Z)
        local eyeTo = Vector3.new(targetPos.X, targetPos.Y + 1.6, targetPos.Z)
        local delta = eyeTo - eyeFrom
        if delta.Magnitude < 1.5 then return true end
        local hit = Workspace:Raycast(eyeFrom, delta, rp)
        if not hit then return true end
        return (hit.Position - eyeTo).Magnitude <= 2.2
    end
    local _smoothLookTarget, _smoothFlatLook, _smoothLookAt = nil, nil, 0
    local function computeFarmTargetCF(mob)
        local mPos = getModelPos(mob)
        if not mPos then return nil end
        local mHrp = mob:FindFirstChild("HumanoidRootPart") or mob.PrimaryPart
        local look = (mHrp and mHrp:IsA("BasePart")) and mHrp.CFrame.LookVector or Vector3.new(0, 0, -1)
        local rawFlatLook = Vector3.new(look.X, 0, look.Z)
        rawFlatLook = (rawFlatLook.Magnitude > 0.05) and rawFlatLook.Unit or Vector3.new(0, 0, -1)

        local nowT = os.clock()
        local flatLook = rawFlatLook
        if S.farm.movementGuard and (S.farm.posMode == "Behind" or S.farm.posMode == "Stand Front" or not S.farm.posMode) then
            if _smoothLookTarget == mob and _smoothFlatLook then
                local dtL = math.clamp(nowT - _smoothLookAt, 0, 0.15)
                local dot = math.clamp(_smoothFlatLook:Dot(rawFlatLook), -1, 1)
                local angle = math.acos(dot)
                -- Track normal turns immediately; only curve around at 720 deg/s on sudden >125-deg flips
                -- so the character sticks tightly behind the mob without cutting straight through its body.
                if angle > math.rad(125) then
                    local maxStep = math.rad(720) * dtL
                    if angle > maxStep then
                        local t = maxStep / angle
                        local blended = _smoothFlatLook:Lerp(rawFlatLook, t)
                        if blended.Magnitude > 0.05 then
                            flatLook = blended.Unit
                        else
                            flatLook = Vector3.new(-_smoothFlatLook.Z, 0, _smoothFlatLook.X).Unit
                        end
                    end
                elseif angle < math.rad(3) then
                    flatLook = _smoothFlatLook
                end
            end
            _smoothLookTarget, _smoothFlatLook, _smoothLookAt = mob, flatLook, nowT
        end

        local dist = math.clamp(tonumber(S.farm.dist) or 7, 2, 45)
        local eqUid = getEquippedToolInfo() or LocalPlayer:GetAttribute("EqWeapon")
        local wCat = ClientCtx.getWeaponCategory(eqUid)
        local isBow = (wCat == "Bow")
        local posMode = S.farm.posMode
        if ClientCtx.isGroundedMovement and ClientCtx.isGroundedMovement()
            and (posMode == "Above" or posMode == "Below") then posMode = "Behind" end
        if posMode == "Kiting" then
            if isBow and S.farm.bowLongShot then
                dist = math.max(dist, 44)
            elseif isBow then
                dist = math.max(dist, 16)
            else
                dist = math.max(dist, 14)
            end
        elseif isBow and S.farm.bowLongShot then
            dist = math.max(dist, 44)
        end
        local standPos
        if posMode == "Kiting" then
            -- Dedicated Kiting mode: hold standoff band anchored to server MobHome leash
            -- with 3D Line-of-Sight + elevation parity so archers never fire into cliff walls.
            local myHrp = getHRP()
            local rawHome = mob.GetAttribute and mob:GetAttribute("MobHome") or nil
            local homePos = (typeof(rawHome) == "Vector3") and rawHome or mPos
            local away = myHrp and Vector3.new(myHrp.Position.X - mPos.X, 0, myHrp.Position.Z - mPos.Z) or nil
            local curHorizDist = away and away.Magnitude or 0
            local curVertDiff = myHrp and math.abs(myHrp.Position.Y - mPos.Y) or 0
            local minHold = math.max(dist - 4, isBow and (S.farm.bowLongShot and 42 or 12) or 10)
            local maxHold = dist + 10
            local maxLeash = math.max(dist + 8, 34)
            local myHomeDist = myHrp and Vector3.new(myHrp.Position.X - homePos.X, 0, myHrp.Position.Z - homePos.Z).Magnitude or 0
            local curHasLOS = (not myHrp) or hasRangedLOS(myHrp.Position, mPos, mob)

            if myHrp and curHorizDist >= minHold and curHorizDist <= maxHold and myHomeDist <= maxLeash
                and curVertDiff <= 6.5 and curHasLOS then
                -- Already in ideal shooting band, on the same terrace, inside MobHome leash, with clear LOS!
                standPos = myHrp.Position
            else
                local baseDir = (away and curHorizDist > 1) and away.Unit or (-flatLook)
                local toHomeFlat = Vector3.new(homePos.X - mPos.X, 0, homePos.Z - mPos.Z)
                local homeDir = (toHomeFlat.Magnitude > 1) and toHomeFlat.Unit or baseDir

                -- Evaluate candidate positions around mPos at distance `dist` and pick the shortest
                -- reposition that keeps us inside MobHome's aggro leash, on matching elevation, with clear 3D LOS.
                local candidates = { baseDir, homeDir }
                for _, deg in ipairs({ 45, -45, 90, -90, 135, -135, 180 }) do
                    local rad = math.rad(deg)
                    local c, s = math.cos(rad), math.sin(rad)
                    candidates[#candidates + 1] = Vector3.new(baseDir.X * c - baseDir.Z * s, 0, baseDir.X * s + baseDir.Z * c)
                end

                local kiteRp = getFarmRayParams(mob)
                local rayOrigin = Vector3.new(mPos.X, mPos.Y + 1.5, mPos.Z)
                local hum = getHum()
                local clearance = (hum and myHrp) and math.clamp((hum.HipHeight or 2) + myHrp.Size.Y * 0.5, 2.5, 5) or 3

                local bestPos, bestScore = mPos + baseDir * dist, math.huge
                local function evaluateRing(ringDist)
                    for _, cDir in ipairs(candidates) do
                        local cand = mPos + cDir * ringDist
                        local dHome = Vector3.new(cand.X - homePos.X, 0, cand.Z - homePos.Z).Magnitude
                        local dMe = myHrp and Vector3.new(cand.X - myHrp.Position.X, 0, cand.Z - myHrp.Position.Z).Magnitude or 0
                        -- Strongly penalize any spot outside the MobHome leash radius; prefer keeping near home
                        local leashPenalty = (dHome > maxLeash) and ((dHome - maxLeash) * 12 + 200) or (dHome * 0.65)
                        local wallPenalty = 0
                        local candY = mPos.Y
                        if kiteRp then
                            local wHit = Workspace:Raycast(rayOrigin, cDir * (ringDist + 1.5), kiteRp)
                            if wHit then
                                wallPenalty = 180 + math.max(0, ringDist - wHit.Distance) * 10
                            end
                            -- Ground check: keep candidate on walkable ground AND reject cliff drop-offs (>6.5 st Y diff)
                            local gHit = Workspace:Raycast(Vector3.new(cand.X, mPos.Y + 14, cand.Z), Vector3.new(0, -34, 0), kiteRp)
                            if not gHit or (gHit.Normal and gHit.Normal.Y < 0.45) then
                                wallPenalty = wallPenalty + 160
                            else
                                candY = gHit.Position.Y + clearance
                                local elevDiff = math.abs(candY - mPos.Y)
                                if elevDiff > 6.5 then
                                    wallPenalty = wallPenalty + 170 + (elevDiff - 6.5) * 12
                                else
                                    wallPenalty = wallPenalty + elevDiff * 2.5
                                end
                            end
                            -- True 3D Line-of-Sight check from candidate shooter eye to mob upper torso
                            local candGrounded = Vector3.new(cand.X, candY, cand.Z)
                            if not hasRangedLOS(candGrounded, mPos, mob) then
                                wallPenalty = wallPenalty + 260
                            end
                        end
                        local score = leashPenalty + wallPenalty + dMe * 0.85
                        if score < bestScore then
                            bestScore = score
                            bestPos = Vector3.new(cand.X, candY, cand.Z)
                        end
                    end
                end

                evaluateRing(dist)
                -- On narrow cliff plateaus where full `dist` falls off the edge in every direction,
                -- test a tighter ring on the same terrace so we stay up top with clean LOS.
                if bestScore >= 160 and dist > 13 then
                    evaluateRing(math.max(11, dist * 0.52))
                end
                standPos = bestPos
            end
        elseif posMode == "Above" then
            -- Tiny horizontal offset keeps lookAt upright & prevents straight-down singularity
            standPos = mPos - flatLook * 2.5 + Vector3.new(0, dist, 0)
        elseif posMode == "Below" then
            standPos = mPos - flatLook * 2.0 - Vector3.new(0, dist, 0)
        elseif posMode == "Stand Front" then
            standPos = mPos + flatLook * dist
        else -- "Behind"
            standPos = mPos - flatLook * dist
        end

        -- For Behind / Stand Front, keep standPos out of walls and snapped to real ground
        if (posMode ~= "Above" and posMode ~= "Below") and Workspace and type(Workspace.Raycast) == "function" and RaycastParams then
            local rp = _farmRayParams
            if not rp then
                rp = RaycastParams.new()
                rp.FilterType = Enum.RaycastFilterType.Exclude
                rp.RespectCanCollide = true
                rp.IgnoreWater = true
                _farmRayParams = rp
            end
            rp.IgnoreWater = true
            local excl = { mob }
            local myChar = getChar()
            if myChar then excl[#excl + 1] = myChar end
            rp.FilterDescendantsInstances = excl

            -- 1. Wall clearance check from mob center toward standPos
            local horizOffset = Vector3.new(standPos.X - mPos.X, 0, standPos.Z - mPos.Z)
            if horizOffset.Magnitude > 0.5 then
                local rayStart = Vector3.new(mPos.X, mPos.Y + 1.5, mPos.Z)
                local wallHit = Workspace:Raycast(rayStart, horizOffset, rp)
                if wallHit then
                    local safeDist = math.max(2.2, wallHit.Distance - 1.6)
                    local dirH = horizOffset.Unit
                    standPos = Vector3.new(mPos.X + dirH.X * safeDist, standPos.Y, mPos.Z + dirH.Z * safeDist)
                end
            end

            -- 2. Ground snap so Behind doesn't float over slopes or clip into hills
            local gHit = Workspace:Raycast(Vector3.new(standPos.X, standPos.Y + 14, standPos.Z), Vector3.new(0, -36, 0), rp)
            if gHit and (not gHit.Normal or gHit.Normal.Y >= 0.45)
                and (not Enum or not Enum.Material or gHit.Material ~= Enum.Material.Water) then
                local hum = getHum()
                local root = getHRP()
                local clearance = (hum and root) and math.clamp((hum.HipHeight or 2) + root.Size.Y * 0.5, 2.5, 5) or 3
                local groundY = gHit.Position.Y + clearance
                if math.abs(groundY - mPos.Y) <= 8 then
                    standPos = Vector3.new(standPos.X, groundY, standPos.Z)
                end
            end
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
    local lastWriteInfo = {}
    CombatState._localBowToken = CombatState._localBowToken or 0
    CombatState._localHoldSkillToken = CombatState._localHoldSkillToken or 0
    local reportGuardReady = false
    CombatState.movement = {
        blocked = false, corrections = 0, maxStepStuds = 0,
        maxExternalDisplacement = 0, history = {}, recentCorrections = {},
        guardUntil = 0, backoffUntil = 0, speedCap = nil,
    }
    local function setFarmNoclip(on)
        ClientCtx.setNoclipOwner("Combat", on)
    end

    local function releaseCombatHover()
        setFarmNoclip(false)
        ClientCtx.setPhysicsHold("Combat", false)
    end

    local function invalidatePendingCombatTasks()
        CombatState._localBowToken = (CombatState._localBowToken or 0) + 1
        CombatState._localHoldSkillToken = (CombatState._localHoldSkillToken or 0) + 1
        CombatState._bowBusy = false
        if type(ClientCtx.bumpTaskTokens) == "function" then
            pcall(ClientCtx.bumpTaskTokens, "bow")
            pcall(ClientCtx.bumpTaskTokens, "holdSkill")
        end
    end

    local function clearCombatHold(keepPosition)
        CombatState.holdTarget = nil
        CombatState.combatAimPos = nil
        if keepPosition and prevHoldActive then return end
        CombatState.holdCF = nil
        lastWrittenCF, lastWrittenRoot = nil, nil
        lastWriteInfo.at, lastWriteInfo.vel, lastWriteInfo.renderPos, lastWriteInfo.mode = nil, nil, nil, nil
        invalidatePendingCombatTasks()
        releaseCombatHover()
        if prevHoldActive then
            prevHoldActive = false
            if not S.player.flyEnabled then
                local hrp = getHRP()
                if hrp and hrp.Parent then hrp.AssemblyLinearVelocity = Vector3.zero end
            end
        end
    end
    regCleanup(function()
        clearCombatHold()
    end)

    local function resetCombatMovement()
        if ClientCtx.resetGroundedMovement then ClientCtx.resetGroundedMovement() end
        if ClientCtx.clearCorrectionHistory then ClientCtx.clearCorrectionHistory() end
        local movement = CombatState.movement
        movement.blocked = false
        movement.pauseReason = nil
        movement.recentCorrections = {}
        movement.lastAction = nil
        movement.backoffUntil = 0
        movement.speedCap = nil
        movement.recentCorrections = {}
        reportGuardReady = false
        lastWrittenCF, lastWrittenRoot = nil, nil
        lastWriteInfo.at, lastWriteInfo.vel, lastWriteInfo.renderPos, lastWriteInfo.mode = nil, nil, nil, nil
        invalidatePendingCombatTasks()
    end

    -- Shared 4-boundary position instrumentation (ring buffer N=64, packed to preserve chunk locals < 200)
    local CInstr = {
        meta = {
            lastPhase = nil, lastPos = nil, lastRoot = nil,
            lastPostSimPos = nil, lastPostSimAt = 0,
            lastPreSimPos = nil, lastPreSimAt = 0,
            lastHP = nil, lastHpDropAt = -math.huge,
        },
    }
    do
        local meta = CInstr.meta
        function CInstr.get()
            local instr = ClientCtx.PhaseInstr
            if type(instr) ~= "table" then
                instr = { buf = {}, head = 0, size = 64, count = 0 }
                ClientCtx.PhaseInstr = instr
            else
                instr.buf = instr.buf or {}
                instr.size = instr.size or 64
                instr.head = instr.head or 0
                instr.count = instr.count or 0
            end
            return instr
        end
        function CInstr.xyz(v)
            if not v then return nil end
            return { x = v.X, y = v.Y, z = v.Z }
        end
        function CInstr.dist(a, b)
            local dx, dy, dz = a.X - b.X, a.Y - b.Y, a.Z - b.Z
            return math.sqrt(dx * dx + dy * dy + dz * dz)
        end
        function CInstr.pointSegDist(p, a, b)
            local abx, aby, abz = b.X - a.X, b.Y - a.Y, b.Z - a.Z
            local abSq = abx * abx + aby * aby + abz * abz
            if abSq < 1e-8 then return CInstr.dist(p, a) end
            local apx, apy, apz = p.X - a.X, p.Y - a.Y, p.Z - a.Z
            local t = math.clamp((apx * abx + apy * aby + apz * abz) / abSq, 0, 1)
            local cx, cy, cz = a.X + abx * t, a.Y + aby * t, a.Z + abz * t
            local dx, dy, dz = p.X - cx, p.Y - cy, p.Z - cz
            return math.sqrt(dx * dx + dy * dy + dz * dz)
        end
        function CInstr.trackHpDrop(hum, now)
            if not hum then return false end
            local hp = tonumber(hum.Health)
            if hp then
                if meta.lastHP and hp < (meta.lastHP - 0.5) then
                    meta.lastHpDropAt = now
                end
                meta.lastHP = hp
            end
            return (now - (meta.lastHpDropAt or -math.huge)) <= 0.35
        end
        function CInstr.getQuarantine()
            local cb = ClientCtx.MovementCallbackStats
            if type(cb) ~= "table" then return "UNKNOWN", false end
            return cb.quarantineState or cb.state or (cb.ready and "ACTIVE" or "UNKNOWN"), cb.ready == true
        end
        function CInstr.push(phase, hrp, hum, extra)
            local instr = CInstr.get()
            local now = os.clock()
            CInstr.trackHpDrop(hum, now)
            local sz = instr.size or 64
            local idx = (instr.head % sz) + 1
            instr.head = idx
            instr.count = math.min((instr.count or 0) + 1, sz)
            local vel = (type(hrp) == "table") and rawget(hrp, "AssemblyLinearVelocity") or nil
            if not vel and hrp then
                local okV, v = pcall(function() return hrp.AssemblyLinearVelocity end)
                if okV then vel = v end
            end
            local rec = {
                at = now, phase = phase,
                pos = hrp and CInstr.xyz(hrp.Position) or nil,
                vel = vel and CInstr.xyz(vel) or nil,
                hp = hum and tonumber(hum.Health) or nil,
                platformStand = hum and hum.PlatformStand or nil,
                dist = extra and extra.displacement or nil,
                class = extra and extra.classification or nil,
                writer = extra and extra.writer or nil,
                expected = extra and CInstr.xyz(extra.expected) or nil,
            }
            instr.buf[idx] = rec
            meta.lastPhase = phase
            if hrp then
                meta.lastPos = hrp.Position
                meta.lastRoot = hrp
            end
            return rec
        end
        function CInstr.classify(phase, actualPos, expectedPos, ctx)
            ctx = ctx or {}
            local sharedFn = ClientCtx.classifyDisplacement
            if type(sharedFn) == "function" and sharedFn ~= CInstr.classify then
                local ok, cls, action = pcall(sharedFn, phase, actualPos, expectedPos, ctx)
                if ok and type(cls) == "string" and cls ~= "" then
                    return cls, action or "CONTINUE", true
                end
            end
            local now = ctx.now or os.clock()
            local dist = tonumber(ctx.correction) or ((actualPos and expectedPos) and CInstr.dist(actualPos, expectedPos) or 0)
            local cmd = ClientCtx.LastHubCommand
            local cmdRecent = cmd and (now - (cmd.at or 0)) <= 0.12 and cmd.kind == "snapCFrame"
            if ctx.rootChanged or ctx.hubCmdRecent or cmdRecent then
                return "hub-ordered", "CONTINUE", false
            end
            local hpRecent = ctx.recentDamage or ((now - (meta.lastHpDropAt or -math.huge)) <= 0.35)
            if hpRecent or (ctx.isGrounded and dist <= 12) then
                return "normal gameplay", "CONTINUE", false
            end
            local qState, qReady = ctx.quarantineState, ctx.quarantineReady
            if qState == nil then qState, qReady = CInstr.getQuarantine() end
            if phase == "PostSimulation"
                or qState == "DEGRADED" or qState == "DISCOVERING"
                or qState == "RESTORING" or qState == "RESTORED"
                or qReady == false
                or (ctx.platformStand == false and dist <= 20) then
                return "attributable local correction", "CONTINUE", false
            end
            if (qState == "ACTIVE" or qReady == true) and dist > 25 and not hpRecent then
                return "confirmed server correction", "CONTINUE", false
            end
            return "UNKNOWN", "CONTINUE", false
        end
        ClientCtx.classifyDisplacement = ClientCtx.classifyDisplacement or CInstr.classify
    end

    local function stopCombatAndFarmSafely(reason, detail)
        local movement = CombatState.movement
        movement.blocked = true
        movement.pauseReason = reason
        movement.lastAction = "STOPPED_" .. tostring(reason)
        if type(ClientCtx.stopAutomatedMovement) == "function" then
            pcall(ClientCtx.stopAutomatedMovement, reason, detail)
        else
            S.farm.enabled = false
            S.farm.fastM1 = false
            if S.quests then S.quests.autoStoryQuest = false end
            if S.gather then S.gather.enabled = false end
            if S.fish then S.fish.enabled = false end
            if S.player then S.player.flyEnabled = false end
            if type(ClientCtx.cancelMove) == "function" then pcall(ClientCtx.cancelMove) end
            clearCombatHold()
        end
        local hrp = type(getHRP) == "function" and getHRP() or nil
        if hrp and hrp.Parent then
            pcall(function()
                hrp.AssemblyLinearVelocity = Vector3.zero
                hrp.AssemblyAngularVelocity = Vector3.zero
            end)
        end
        if not movement.lastNoticeAt or (os.clock() - movement.lastNoticeAt) > 3 then
            movement.lastNoticeAt = os.clock()
            notify("Movement Safety", ("Paused automation (%s): %s"):format(tostring(reason), tostring(detail or "repeated rubberbands")), 5)
        end
    end

    local function resumeCombatMovementAfterCorrection(displacement, actual, expected, ctx)
        local movement = CombatState.movement
        local now = os.clock()
        local hum = type(getHum) == "function" and getHum() or nil
        local hpRecent = CInstr.trackHpDrop(hum, now)
        local cmd = ClientCtx.LastHubCommand
        local hubCmdRecent = cmd and (now - (cmd.at or -math.huge)) <= 0.12 and cmd.kind == "snapCFrame" or false
        local qState, qReady = CInstr.getQuarantine()
        local phase = ctx and ctx.phase or "RenderStep"
        local category, sharedAction, usedShared = CInstr.classify(phase, actual, expected, {
            now = now,
            correction = displacement,
            rootChanged = ctx and ctx.rootChanged or false,
            hubCmdRecent = hubCmdRecent,
            recentDamage = hpRecent,
            isGrounded = ClientCtx.isGroundedMovement and ClientCtx.isGroundedMovement() or false,
            quarantineState = qState,
            quarantineReady = qReady,
            platformStand = hum and hum.PlatformStand or nil,
        })
        if not usedShared then
            CInstr.push(phase, getHRP(), hum, {
                displacement = displacement,
                classification = category,
                expected = expected,
                writer = "CombatHold",
            })
        end

        if category == "hub-ordered" or category == "normal gameplay" then
            lastWrittenCF, lastWrittenRoot = nil, nil
            lastWriteInfo.at, lastWriteInfo.vel, lastWriteInfo.renderPos, lastWriteInfo.mode = nil, nil, nil, nil
            movement.lastAction = "IGNORED_" .. category:upper():gsub(" ", "_")
            return false
        end

        movement.corrections = movement.corrections + 1
        local entry = {
            time = now,
            displacement = displacement,
            classification = category,
            actual = CInstr.xyz(actual),
            expected = CInstr.xyz(expected),
        }
        if category == "confirmed server correction" then
            entry.serverNote = "SERVER_UNVERIFIED"
        end
        table.insert(movement.history, entry)
        if #movement.history > 16 then table.remove(movement.history, 1) end

        -- Sliding 15s correction window for circuit breaker (1.2s per-incident debounce)
        local prevList = movement.recentCorrections or {}
        local lastItem = prevList[#prevList]
        local sameIncident = lastItem and (now - lastItem.time) < 1.2
        local recent = {}
        local mediumCount, largeCount = 0, 0
        for _, item in ipairs(prevList) do
            if (now - item.time) <= 15 then
                recent[#recent + 1] = item
                if item.displacement > 14 then mediumCount = mediumCount + 1 end
                if item.displacement > 35 then largeCount = largeCount + 1 end
            end
        end
        if sameIncident then
            if displacement > lastItem.displacement then
                if lastItem.displacement <= 35 and displacement > 35 then largeCount = largeCount + 1 end
                if lastItem.displacement <= 14 and displacement > 14 then mediumCount = mediumCount + 1 end
                lastItem.displacement = displacement
            end
        else
            recent[#recent + 1] = { time = now, displacement = displacement, category = category }
            if displacement > 14 then mediumCount = mediumCount + 1 end
            if displacement > 35 then largeCount = largeCount + 1 end
        end
        movement.recentCorrections = recent

        local isDegraded = (qState == "DEGRADED") or (ClientCtx.MovementCallbackStats and ClientCtx.MovementCallbackStats.active == true and qReady == false)
        if sharedAction == "STOP" or isDegraded or largeCount >= 3 or mediumCount >= 5 then
            local detail = ("%.1f studs [%s] (%d large / %d medium in 15s%s)"):format(
                displacement, category, largeCount, mediumCount, isDegraded and ", guard DEGRADED" or "")
            warn("[Eldforge Movement] Stopping automated movement: " .. detail)
            stopCombatAndFarmSafely(isDegraded and "GUARD_DEGRADED" or "REPEATED_CORRECTIONS", detail)
            return true
        end

        -- 1st bounded recovery: clear stale anchor, re-verify quarantine, apply soft speed cap & brief notice
        movement.blocked = false
        movement.lastCorrectionAt = now
        local curSpeed = math.min(math.clamp(tonumber(S.ui and S.ui.glideSpeed) or 145, 5, 380),
            math.clamp(tonumber(S.player and S.player.flySpeed) or 80, 5, 350))
        movement.speedCap = math.max(48, math.min(movement.speedCap or curSpeed, curSpeed * 0.75))
        movement.backoffUntil = now + 0.25
        movement.lastAction = "BACKOFF_REVERIFY"
        lastWrittenCF, lastWrittenRoot = nil, nil
        lastWriteInfo.at, lastWriteInfo.vel, lastWriteInfo.renderPos, lastWriteInfo.mode = nil, nil, nil, nil
        if type(ClientCtx.updateMovementCallbackGuard) == "function" then
            pcall(ClientCtx.updateMovementCallbackGuard, true)
        end
        warn(("[Eldforge Movement] %s (%.2f studs); applying bounded backoff & re-verifying guard"):format(category, displacement))
        if not movement.lastNoticeAt or (now - movement.lastNoticeAt) > 5 then
            movement.lastNoticeAt = now
            notify("Movement Safety", ("Rubberband detected (%.1f studs) — speed lowered & guard verified."):format(displacement), 3)
        end
        return false
    end

    do
        local meta = CInstr.meta
        if RunService and RunService.PreSimulation and type(RunService.PreSimulation.Connect) == "function" then
            local cPre = RunService.PreSimulation:Connect(function()
                if not isAliveEpoch() then return end
                local active = (S.farm.enabled or (S.quests and S.quests.autoStoryQuest) or (S.gather and S.gather.enabled)
                    or (S.player and S.player.flyEnabled) or (type(ClientCtx.isMoveActive) == "function" and ClientCtx.isMoveActive()))
                if not active then return end
                local hrp, hum = getHRP(), getHum()
                if not hrp or not hum then return end
                local now = os.clock()
                local prevPos = meta.lastPostSimPos
                local delta = (prevPos and meta.lastRoot == hrp and (now - (meta.lastPostSimAt or 0)) <= 0.25)
                    and CInstr.dist(hrp.Position, prevPos) or 0
                local extra = nil
                if delta > 8 then
                    local cls = CInstr.classify("PreSimulationEntry", hrp.Position, prevPos, {
                        now = now, correction = delta, rootChanged = false,
                        recentDamage = CInstr.trackHpDrop(hum, now),
                        platformStand = hum.PlatformStand,
                    })
                    extra = { displacement = delta, expected = prevPos, classification = cls }
                end
                CInstr.push("PreSimulationEntry", hrp, hum, extra)
                meta.lastPreSimPos = hrp.Position
                meta.lastPreSimAt = now
            end)
            if type(ClientCtx.regConn) == "function" then ClientCtx.regConn(cPre) end
        end
        if RunService and RunService.PostSimulation and type(RunService.PostSimulation.Connect) == "function" then
            local cPost = RunService.PostSimulation:Connect(function()
                if not isAliveEpoch() then return end
                local active = (S.farm.enabled or (S.quests and S.quests.autoStoryQuest) or (S.gather and S.gather.enabled)
                    or (S.player and S.player.flyEnabled) or (type(ClientCtx.isMoveActive) == "function" and ClientCtx.isMoveActive()))
                if not active then return end
                local hrp, hum = getHRP(), getHum()
                if not hrp or not hum then return end
                local now = os.clock()
                local extra = nil
                if meta.lastPreSimPos and meta.lastRoot == hrp and (now - (meta.lastPreSimAt or 0)) <= 0.15 then
                    local simDt = math.clamp(now - meta.lastPreSimAt, 0, 0.06)
                    local velMag = lastWriteInfo.vel and lastWriteInfo.vel.Magnitude or 0
                    local allowed = math.max(8, velMag * math.max(simDt, 1/30) + 4)
                    local simDelta = CInstr.dist(hrp.Position, meta.lastPreSimPos)
                    if simDelta > allowed then
                        local cls = CInstr.classify("PostSimulation", hrp.Position, meta.lastPreSimPos, {
                            now = now, correction = simDelta, rootChanged = false,
                            recentDamage = CInstr.trackHpDrop(hum, now),
                            platformStand = hum.PlatformStand,
                        })
                        extra = { displacement = simDelta, expected = meta.lastPreSimPos, classification = cls }
                    end
                end
                CInstr.push("PostSimulation", hrp, hum, extra)
                meta.lastPostSimPos = hrp.Position
                meta.lastPostSimAt = now
            end)
            if type(ClientCtx.regConn) == "function" then ClientCtx.regConn(cPost) end
        end
    end

    local function armCombatMovementGuard()
            CombatState.movement.guardUntil = os.clock() + 10
            if ClientCtx.MovementCallbackStats and not ClientCtx.MovementCallbackStats.ready then reportGuardReady=false end
            if not reportGuardReady then
                reportGuardReady = type(ClientCtx.ensureNamecallHook) == "function" and ClientCtx.ensureNamecallHook()
                if not reportGuardReady then
                    stopCombatAndFarmSafely("GUARD_UNAVAILABLE", "movement report guard could not be installed")
                    return false
                end
            end
        return true
    end

    -- Ballistic aim helper with distance-scaled lead + Eldforge bow gravity drop (-35) + close-range Behind stabilization
    local function getBallisticAimPos(target, chargeSec, weaponCat)
        local tPos = getModelPos(target)
        if not tPos then return nil end
        local isBow = (weaponCat == "Bow")
        if weaponCat == nil then
            local uid = getEquippedToolInfo()
            isBow = ClientCtx.getWeaponCategory(uid or LocalPlayer:GetAttribute("EqWeapon")) == "Bow"
        end
        local hrp = getHRP()
        local origin = hrp and (hrp.Position + Vector3.new(0, 1.4, 0)) or nil
        local torsoPart = target:FindFirstChild("UpperTorso") or target:FindFirstChild("Torso")
        local torsoPos = (torsoPart and torsoPart:IsA("BasePart")) and torsoPart.Position or (tPos + Vector3.new(0, 0.85, 0))
        local rawDist = origin and (torsoPos - origin).Magnitude or 20

        local aimBase
        if isBow and S.farm.bowHeadshot ~= false then
            local head = target:FindFirstChild("Head")
            if head and head:IsA("BasePart") then
                -- At close range (Behind mode <= 14 st), blend slightly toward lower-head/upper-torso
                -- so bow muzzle parallax and lunging head-bob don't make arrows whiff over/past small heads.
                if rawDist <= 14 then
                    aimBase = head.Position:Lerp(torsoPos, 0.28)
                else
                    aimBase = head.Position
                end
            else
                aimBase = tPos + Vector3.new(0, 1.1, 0)
            end
        else
            aimBase = torsoPos
        end

        local tPart = target:FindFirstChild("HumanoidRootPart") or target.PrimaryPart
        if tPart and tPart:IsA("BasePart") and origin then
            local dist = (aimBase - origin).Magnitude
            local cFrac = math.clamp((tonumber(chargeSec) or 1.40) / 1.4, 0, 1)
            local arrowSpd = 80 + (400 - 80) * cFrac
            local flightT = math.clamp(dist / arrowSpd, 0.005, 0.45)
            local vel = tPart.AssemblyLinearVelocity
            if vel.Magnitude < 140 then
                -- Scale ping lead smoothly to 0 at close range (<= 10 st) to prevent over-leading past the mob
                local pingScale = math.clamp((dist - 10) / 24, 0, 1)
                local pingLead = (ClientCtx.getPingSec and math.min(ClientCtx.getPingSec() * 0.25, 0.06) or 0) * pingScale
                local leadFactor = (dist <= 12) and 0.55 or 1.0
                local leadT = (flightT * leadFactor) + pingLead
                local leadHoriz = Vector3.new(vel.X * leadT, 0, vel.Z * leadT)
                local maxLead = math.min(dist * 0.28, 8.0)
                if leadHoriz.Magnitude > maxLead and maxLead > 0.01 then
                    leadHoriz = leadHoriz.Unit * maxLead
                end
                local vy = (dist > 10 and math.abs(vel.Y) > 6) and (vel.Y * flightT * 0.35) or 0
                aimBase = aimBase + Vector3.new(leadHoriz.X, vy, leadHoriz.Z)
            end
            -- Pure physics gravity drop (skip negligible point-blank drop <= 8 st)
            if isBow and dist > 8 then
                aimBase = aimBase + Vector3.new(0, 0.5 * 35 * (flightT * flightT), 0)
            end
        end
        return aimBase
    end

    -- Fallback nearest-enemy aim when Bow Auto-Aim is enabled outside Farm/Quest (0.10s target scan cache)
    local _manualAimMob, _manualAimScanAt = nil, 0
    local function findManualBowAimPos()
        local hrp = getHRP()
        if not hrp then return nil end
        local now = os.clock()
        if not _manualAimMob or not isMobAlive(_manualAimMob) or (now - _manualAimScanAt) >= 0.10 then
            _manualAimScanAt = now
            local best, bestD = nil, 220
            for _, m in ipairs(getAllMobs(220)) do
                local p = getModelPos(m)
                if p then
                    local d = (p - hrp.Position).Magnitude
                    if d < bestD then bestD = d; best = m end
                end
            end
            _manualAimMob = best
        end
        return _manualAimMob and getBallisticAimPos(_manualAimMob, S.farm.bowChargeSec, "Bow") or nil
    end

    local BIND_COMBAT_HOLD = "ClientCombatHold_" .. tostring(ClientCtx.Epoch)
    RunService:BindToRenderStep(BIND_COMBAT_HOLD, Enum.RenderPriority.Character.Value + 2, function(dt)
        if not isAliveEpoch() then return end
        if ClientCtx.isGroundedMovement and ClientCtx.isGroundedMovement() then
            releaseCombatHover()
            prevHoldActive = false
            lastWrittenCF, lastWrittenRoot = nil, nil
            return
        end
        local wantActive = (S.farm.enabled or S.quests.autoStoryQuest or (S.gather and S.gather.enabled))
            and (not CombatState.playerGuardPaused)
            and (not CombatState.acAlertPaused)
            and (not S.player.flyEnabled)
            and (not CombatState.movement.blocked)
            and (not ClientCtx.isMoveActive())
            and (CombatState.holdTarget ~= nil or CombatState.holdCF ~= nil)

        local hrp = wantActive and getHRP() or nil
        local hum = wantActive and getHum() or nil
        if not wantActive or not hrp or not hum or hum.Health <= 0 then
            if prevHoldActive then clearCombatHold() end
            return
        end

        if CombatState.holdTarget and not isMobAlive(CombatState.holdTarget) then
            CombatState.holdTarget = nil
            CombatState.combatAimPos = nil
        end
        local destCF = (CombatState.holdTarget and computeFarmTargetCF(CombatState.holdTarget))
            or CombatState.holdCF
        if not destCF then return end

        if S.farm.movementGuard and not armCombatMovementGuard() then return end

        local nowRender = os.clock()
        if lastWrittenRoot == hrp and lastWrittenCF then
            local displacement, expectedPos
            if lastWriteInfo.mode == "PHYSICS_VELOCITY" and lastWriteInfo.renderPos and lastWriteInfo.vel then
                local elapsed = math.clamp(nowRender - (lastWriteInfo.at or nowRender), 0, 0.25)
                local stepSpan = math.max(elapsed, 0.06)
                local segEnd = lastWriteInfo.renderPos + lastWriteInfo.vel * stepSpan
                displacement = CInstr.pointSegDist(hrp.Position, lastWriteInfo.renderPos, segEnd)
                expectedPos = lastWriteInfo.renderPos + lastWriteInfo.vel * math.min(elapsed, 0.06)
            else
                expectedPos = lastWrittenCF.Position
                displacement = (hrp.Position - expectedPos).Magnitude
            end
            CombatState.movement.maxExternalDisplacement = math.max(CombatState.movement.maxExternalDisplacement, displacement)
            if displacement > 8 then
                if resumeCombatMovementAfterCorrection(displacement, hrp.Position, expectedPos, { phase = "RenderStep" }) then
                    return
                end
            end
        end

        prevHoldActive = true
        local hoverMode = S.farm.posMode == "Above" or S.farm.posMode == "Below"
        if hoverMode then
            if type(ClientCtx.releaseFallExemption) == "function" then
                ClientCtx.releaseFallExemption()
            end
            ClientCtx.setPhysicsHold("Combat", true)
            setFarmNoclip(true)
        else
            releaseCombatHover()
        end
        hrp.AssemblyLinearVelocity = Vector3.zero
        hrp.AssemblyAngularVelocity = Vector3.zero

        -- Combat always uses bounded steps, even if the general instant-travel option is enabled.
        local speed = math.min(math.clamp(tonumber(S.ui.glideSpeed) or 145, 5, 380),
            math.clamp(tonumber(S.player.flySpeed) or 80, 5, 350))
        if S.farm.movementGuard and not hoverMode then
            -- Keep Behind/Stand Front fast enough to stay tightly behind lunging mobs/bosses
            -- while staying below extreme teleport-spike velocities.
            speed = math.min(speed, 70)
        end
        if CombatState.movement.speedCap then
            local lastCorrAt = CombatState.movement.lastCorrectionAt or 0
            if (nowRender - lastCorrAt) >= 10 then
                CombatState.movement.speedCap = nil
            else
                speed = math.min(speed, CombatState.movement.speedCap)
            end
        end
        local preWritePos = hrp.Position
        local flatErr = Vector3.new(destCF.Position.X - preWritePos.X, 0, destCF.Position.Z - preWritePos.Z).Magnitude
        local vertErr = math.abs(destCF.Position.Y - preWritePos.Y)
        local inDeadband = (not hoverMode) and S.farm.movementGuard and flatErr <= 0.4 and vertErr <= 1.2
        local nextCF
        if inDeadband then
            local lookFlat = Vector3.new(destCF.LookVector.X, 0, destCF.LookVector.Z)
            lookFlat = (lookFlat.Magnitude > 0.05) and lookFlat.Unit or hrp.CFrame.LookVector
            nextCF = CFrame.lookAt(preWritePos, preWritePos + lookFlat)
            hrp.AssemblyLinearVelocity = Vector3.zero
            hrp.AssemblyAngularVelocity = Vector3.zero
            hrp.CFrame = nextCF
        else
            nextCF = ClientCtx.stepMovementCF(hrp.CFrame, destCF, dt, speed)
            CombatState.movement.maxStepStuds = math.max(CombatState.movement.maxStepStuds, (nextCF.Position - hrp.Position).Magnitude)
            if type(ClientCtx.recordHubCommand) == "function" then
                pcall(ClientCtx.recordHubCommand, "combat", preWritePos, nextCF.Position)
            end
            if ClientCtx.applyMovementStep then
                nextCF = ClientCtx.applyMovementStep(hrp, destCF, dt, speed)
            else
                hrp.CFrame = nextCF
            end
        end
        local stepDt = math.clamp((tonumber(dt) == tonumber(dt) and tonumber(dt)) or 0, 0, 0.06)
        lastWriteInfo.mode = (S.ui and S.ui.physicsMovement) and "PHYSICS_VELOCITY" or "CFRAME"
        lastWriteInfo.renderPos = hrp.Position
        lastWriteInfo.at = nowRender
        lastWriteInfo.vel = (stepDt > 0) and ((nextCF.Position - preWritePos) / stepDt) or Vector3.zero
        lastWrittenCF, lastWrittenRoot = nextCF, hrp
        CombatState.holdCF = nextCF
        CInstr.push("RenderStep", hrp, hum, { expected = nextCF.Position, writer = "CombatHold" })

        CombatState.combatAimPos = CombatState.holdTarget and getBallisticAimPos(CombatState.holdTarget, S.farm.bowChargeSec) or nil
    end)
    regCleanup(function()
        pcall(function() RunService:UnbindFromRenderStep(BIND_COMBAT_HOLD) end)
    end)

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

    local function getAimCFForTarget(target, chargeSec, weaponCat)
        local pos = getBallisticAimPos(target, chargeSec, weaponCat)
        if pos then
            return CFrame.new(pos)
        end
        local hrp = getHRP()
        return hrp and (hrp.CFrame * CFrame.new(0, 0, -25)) or CFrame.new()
    end

    local function fireCombatRotation(target)
        if not target or not isLocalAlive() or CombatState.movement.blocked or CombatState.playerGuardPaused or CombatState.acAlertPaused then return end
        if S.parry and S.parry.enabled and (tonumber(S.parry.parryingUntil) or 0) > os.clock() then return end
        local Events = getEvents()
        if not Events or not Events.Combat then return end

        local char = type(getChar) == "function" and getChar() or nil
        if char and type(char.GetAttribute) == "function" then
            if char:GetAttribute("Ragdoll") == true or char:GetAttribute("Grab") == true or char:GetAttribute("PowerClash") == true then
                return
            end
        end

        local ready, uid = ensureWeaponEquipped()
        if not ready then return end
        local cat = getWeaponCategory(uid)
        CombatState.currentWeaponCat = cat
        local fireUid = uid
        if uid == "brawler" or uid == "" then
            local eqAttr = LocalPlayer and type(LocalPlayer.GetAttribute) == "function" and LocalPlayer:GetAttribute("EqWeapon")
            if type(eqAttr) == "string" and eqAttr ~= "" and eqAttr ~= "brawler" then
                fireUid = eqAttr
            else
                if CombatState._brawlerBaseUid == nil and ReplicatedStorage and type(ReplicatedStorage.FindFirstChild) == "function" then
                    local rs = ReplicatedStorage:FindFirstChild("RojoShared")
                    local br = rs and type(rs.FindFirstChild) == "function" and rs:FindFirstChild("Brawler")
                    local dm = br and type(br.FindFirstChild) == "function" and br:FindFirstChild("Data")
                    if dm and type(require) == "function" then
                        local okD, dat = pcall(require, dm)
                        CombatState._brawlerBaseUid = (okD and type(dat) == "table" and type(dat.BASE) == "string" and dat.BASE ~= "") and dat.BASE or false
                    else
                        CombatState._brawlerBaseUid = false
                    end
                end
                fireUid = (CombatState._brawlerBaseUid and CombatState._brawlerBaseUid ~= false) and CombatState._brawlerBaseUid or "linen_handwraps"
            end
        end
        local humCombat = type(getHum) == "function" and getHum() or nil
        if humCombat and Enum and Enum.HumanoidStateType and type(humCombat.GetState) == "function" then
            local okClimb, st = pcall(humCombat.GetState, humCombat)
            if okClimb and st == Enum.HumanoidStateType.Climbing then
                pcall(humCombat.ChangeState, humCombat, Enum.HumanoidStateType.Running)
            end
        end
        local chargeSec = math.clamp(tonumber(S.farm.bowChargeSec) or 1.40, 0.45, 1.50)
        local aimCF = getAimCFForTarget(target, chargeSec, cat)
        CombatState.combatAimPos = aimCF.Position
        if S.farm.bowAutoAim then
            pushPlayerAim(aimCF.Position)
        end
        local now = os.clock()
        local srvNow = (Workspace and type(Workspace.GetServerTimeNow) == "function") and Workspace:GetServerTimeNow() or now

        -- Live server-replicated Cooldowns folder (ReplicatedStorage.GameData.Cooldowns[char.Name])
        local cdFolder = nil
        if char and type(char.Name) == "string" and ReplicatedStorage and type(ReplicatedStorage.FindFirstChild) == "function" then
            local gd = ReplicatedStorage:FindFirstChild("GameData")
            local cds = gd and type(gd.FindFirstChild) == "function" and gd:FindFirstChild("Cooldowns")
            cdFolder = cds and type(cds.FindFirstChild) == "function" and cds:FindFirstChild(char.Name)
        end
        local function onLiveCooldown(actionName)
            if not cdFolder or type(cdFolder.FindFirstChild) ~= "function" then return false end
            local node = cdFolder:FindFirstChild(actionName)
            if not node then return false end
            local exp = type(node.GetAttribute) == "function" and tonumber(node:GetAttribute("Expire")) or nil
            if exp and exp <= srvNow then return false end
            return true
        end

        -- 1. Primary Attack (Bow / Staff / Gun / Melee / Brawler)
        if S.farm.autoAttack or S.farm.fastM1 then
            local baseRate = (cat == "Bow") and 0.65 or 0.32
            local rate = S.farm.fastM1 and math.clamp(tonumber(S.farm.fastM1Rate) or 0.14, 0.05, 0.6) or baseRate
            if cat == "Bow" then
                -- Sync directly to server-replicated bow_fire (0.50s) and bow_reloading (0.75s)
                -- so we never fire a wasted `hold` mid-reload that the server silently rejects.
                local bowServerBusy = onLiveCooldown("bow_fire") or onLiveCooldown("bow_reloading")
                if (not CombatState._bowBusy) and (not bowServerBusy) and now >= (CombatState._bowCooldownUntil or 0) then
                    CombatState._bowBusy = true
                    CombatState.lastFastM1At = now
                    pcall(function()
                        Events.Combat:Fire({ action = "fire", content = fireUid, args = { doAction = "hold", mouseHit = aimCF } })
                    end)
                    local tokens = ClientCtx.TaskTokens
                    local myBowTok = tokens and tokens.bow or 0
                    local myLocalBowTok = CombatState._localBowToken
                    local bowTask = task.delay(chargeSec, function()
                        pcall(function()
                            local tokenOk = (not tokens or tokens.bow == myBowTok) and (CombatState._localBowToken == myLocalBowTok)
                            local pausedOrBlocked = CombatState.movement.blocked or CombatState.playerGuardPaused or CombatState.acAlertPaused
                            local stillWanted = S.farm.fastM1
                                or ((S.farm.enabled or (S.quests and S.quests.autoStoryQuest) or (S.gather and S.gather.enabled)) and CombatState.holdTarget == target)
                            if isAliveEpoch() and tokenOk and not pausedOrBlocked and stillWanted and isLocalAlive() then
                                local freshCF = (target and target.Parent and isMobAlive(target)) and getAimCFForTarget(target, chargeSec, "Bow") or aimCF
                                CombatState.combatAimPos = freshCF.Position
                                if S.farm.bowAutoAim then
                                    pushPlayerAim(freshCF.Position)
                                end
                                Events.Combat:Fire({ action = "fire", content = fireUid, args = { doAction = "release", mouseHit = freshCF } })
                                -- Short replication grace so server bow_fire/bow_reloading nodes appear;
                                -- if cdFolder is unavailable, fall back to full 1.28s (0.50s fire + 0.75s reload).
                                CombatState._bowCooldownUntil = os.clock() + (cdFolder and 0.16 or 1.28)
                            end
                        end)
                        if isAliveEpoch() and (CombatState._localBowToken == myLocalBowTok) then
                            CombatState._bowBusy = false
                        end
                    end)
                    if type(ClientCtx.regTask) == "function" and bowTask then ClientCtx.regTask(bowTask) end
                end
            elseif (now - (CombatState.lastFastM1At or 0)) >= rate then
                CombatState.lastFastM1At = now
                if cat == "Staff" or cat == "Gun" then
                    pcall(function()
                        Events.Combat:Fire({ action = "fire", content = fireUid, args = { mouseHit = aimCF } })
                    end)
                else
                    pcall(function()
                        Events.Combat:Fire({ action = "melee_attack", content = fireUid })
                    end)
                end
            end
        end

        -- 2. Heavy / Critical / Aerial / Staff Beam / Bow StrongShoot (cooldown-aware, never interrupts Bow charge)
        local heavyGap = cdFolder and 0.95 or 2.2
        if S.farm.autoHeavy and (not CombatState._bowBusy)
            and (cat ~= "Bow" or now >= (CombatState._bowCooldownUntil or 0))
            and (now - (CombatState.lastHeavyAt or 0)) >= heavyGap then
            if cat == "Bow" then
                if not onLiveCooldown("strongShoot") then
                    CombatState.lastHeavyAt = now
                    pcall(function()
                        Events.Combat:Fire({ action = "strongShoot", content = fireUid, args = { state = "startup", mouseHit = aimCF } })
                    end)
                    CombatState._bowCooldownUntil = math.max(CombatState._bowCooldownUntil or 0, now + 0.18)
                end
            elseif cat == "Staff" then
                if not onLiveCooldown("plasma_beam") then
                    CombatState.lastHeavyAt = now
                    pcall(function()
                        Events.Combat:Fire({ action = "plasma_beam", content = fireUid })
                    end)
                end
            else
                local hum = type(getHum) == "function" and getHum() or nil
                local bwAir = char and type(char.GetAttribute) == "function" and tonumber(char:GetAttribute("BW_AirUntil"))
                local isAir = (hum and hum.FloorMaterial == Enum.Material.Air) or (bwAir and srvNow < bwAir)
                local act = isAir and "aerial_attack" or "critical_attack"
                if not onLiveCooldown("m2_" .. act) and not onLiveCooldown(act) then
                    CombatState.lastHeavyAt = now
                    pcall(function()
                        Events.Combat:Fire({ action = act, content = fireUid })
                    end)
                end
            end
        end

        -- 3. Class & Weapon Skills (skips skills on live server cooldown so ready skills fire immediately)
        if S.farm.autoSkills then
            local skills = resolveOrderedClassSkills(getEquippedClassSkillList())
            local cdGap = math.clamp(tonumber(S.farm.skillInterval) or 0.45, 0.15, 5.0)
            local minLocalGap = cdFolder and math.max(cdGap, 0.75) or math.max(cdGap, 1.8)
            if CombatState._brawlerSkillData == nil and ReplicatedStorage and type(ReplicatedStorage.FindFirstChild) == "function" then
                local rs = ReplicatedStorage:FindFirstChild("RojoShared")
                local br = rs and type(rs.FindFirstChild) == "function" and rs:FindFirstChild("Brawler")
                local skMod = br and type(br.FindFirstChild) == "function" and br:FindFirstChild("SkillData")
                if skMod and type(require) == "function" then
                    local okS, skd = pcall(require, skMod)
                    CombatState._brawlerSkillData = (okS and type(skd) == "table") and skd or false
                else
                    CombatState._brawlerSkillData = false
                end
            end
            local brSk = (CombatState._brawlerSkillData and CombatState._brawlerSkillData ~= false) and CombatState._brawlerSkillData or nil
            local moveVec = (humCombat and humCombat.MoveDirection and humCombat.MoveDirection.Magnitude > 0.1) and humCombat.MoveDirection or nil
            local isSeq = (S.farm.skillMode == "Sequence") and (#skills > 1)
            local startIdx = isSeq and math.clamp(tonumber(CombatState._skillSeqIdx) or 1, 1, #skills) or 1
            for step = 0, #skills - 1 do
                local idx = isSeq and (((startIdx - 1 + step) % #skills) + 1) or (step + 1)
                local skId = skills[idx]
                local last = CombatState.lastSkillCastAt[skId] or 0
                if canAutoCastSkill(skId) and (not onLiveCooldown(skId)) and (now - last) >= minLocalGap then
                    CombatState.lastSkillCastAt[skId] = now
                    if isSeq then
                        CombatState._skillSeqIdx = (idx % #skills) + 1
                    end
                    local holdDur = brSk and type(brSk.HOLD) == "table" and tonumber(brSk.HOLD[skId]) or nil
                    if holdDur and holdDur > 0 then
                        pcall(function()
                            Events.Combat:Fire({ action = skId, content = fireUid, args = { mouseHit = aimCF, move = moveVec, state = "begin" } })
                        end)
                        local tokens = ClientCtx.TaskTokens
                        local myHoldTok = tokens and tokens.holdSkill or 0
                        local myLocalHoldTok = CombatState._localHoldSkillToken
                        local holdTask = task.delay(math.clamp(holdDur, 0.08, 1.5), function()
                            local tokenOk = (not tokens or tokens.holdSkill == myHoldTok) and (CombatState._localHoldSkillToken == myLocalHoldTok)
                            local pausedOrBlocked = (CombatState.movement and CombatState.movement.blocked) or CombatState.playerGuardPaused or CombatState.acAlertPaused
                            local stillActive = S.farm.enabled or S.farm.fastM1 or (S.quests and S.quests.autoStoryQuest) or (S.gather and S.gather.enabled) or (S.farm.enabled == nil and S.farm.autoSkills == true)
                            if isAliveEpoch() and tokenOk and not pausedOrBlocked and stillActive and isLocalAlive() then
                                pcall(function()
                                    Events.Combat:Fire({ action = skId, content = fireUid, args = { mouseHit = aimCF, move = moveVec, state = "end" } })
                                end)
                            end
                        end)
                        if type(ClientCtx.regTask) == "function" and holdTask then ClientCtx.regTask(holdTask) end
                    elseif cat == "Brawler" or (brSk and type(brSk.SKILLS) == "table" and brSk.SKILLS[skId]) then
                        pcall(function()
                            Events.Combat:Fire({ action = skId, content = fireUid, args = { mouseHit = aimCF, move = moveVec } })
                        end)
                    else
                        pcall(function()
                            Events.Combat:Fire({ action = skId, content = fireUid, args = { mouseHit = aimCF } })
                        end)
                    end
                    break -- Fire one ready skill per pulse cleanly
                end
            end
        end

        -- 4. Weapon Art (requires WA_Uid, full WA_Fury when present, ready cooldown, deployed, not in Spirit)
        if S.farm.autoWeaponArt and LocalPlayer and type(LocalPlayer.GetAttribute) == "function" then
            local waUid = LocalPlayer:GetAttribute("WA_Uid")
            local waReady = tonumber(LocalPlayer:GetAttribute("WA_ReadyAt")) or 0
            local waFury = LocalPlayer:GetAttribute("WA_Fury")
            local furyReady = (type(waFury) ~= "number") or (waFury >= 100)
            local deployed = not (char and type(char.GetAttribute) == "function" and char:GetAttribute("Deployed") == false)
            if type(waUid) == "string" and waUid ~= ""
                and furyReady
                and deployed
                and LocalPlayer:GetAttribute("FS_Summoned") ~= true
                and canAutoCastSkill(waUid)
                and srvNow >= waReady
                and (now - (CombatState.lastWeaponArtAt or 0)) >= 0.5 then
                local waRem = getAddonRemote("WeaponArt")
                if waRem then
                    CombatState.lastWeaponArtAt = now
                    pcall(function()
                        waRem:FireServer("cast", { aim = aimCF.Position })
                    end)
                end
            end
        end

        -- 5. Race Skill (Dragonborn Breath; requires deployed & throttle)
        if S.farm.autoRaceSkill and LocalPlayer and type(LocalPlayer.GetAttribute) == "function" then
            local rsAttr = LocalPlayer:GetAttribute("RaceSkill")
            local rsReady = tonumber(LocalPlayer:GetAttribute("RaceSkillReadyAt")) or 0
            local deployed = not (char and type(char.GetAttribute) == "function" and char:GetAttribute("Deployed") == false)
            if rsAttr == "Dragonborn" and deployed and srvNow >= rsReady and (now - (CombatState.lastRaceSkillAt or 0)) >= 0.6 then
                local rsRem = getAddonRemote("RaceSkill")
                local hrp = type(getHRP) == "function" and getHRP() or nil
                if rsRem and hrp then
                    local dir = (aimCF.Position - hrp.Position)
                    dir = (dir.Magnitude > 0.05) and dir.Unit or hrp.CFrame.LookVector
                    CombatState.lastRaceSkillAt = now
                    pcall(function() rsRem:FireServer("Breath", dir) end)
                end
            end
        end

        -- 6. Forge Spirit Companion Rotation (exact wire format: m1 + tier-unlocked ready Move1/2/3/EX)
        if S.farm.autoSpirit and LocalPlayer and type(LocalPlayer.GetAttribute) == "function"
            and LocalPlayer:GetAttribute("FS_Summoned") == true then
            local addonIn = getAddonRemote("AddonInput")
            if addonIn then
                local aimTbl = { aim = aimCF.Position }
                if (now - (CombatState.lastSpiritMoveAt or 0)) >= 0.35 then
                    local fsTier = tonumber(LocalPlayer:GetAttribute("FS_Tier")) or 1
                    local fsEx = tonumber(LocalPlayer:GetAttribute("FS_Ex")) or 0
                    local hasWords = false
                    if ReplicatedStorage and type(ReplicatedStorage.FindFirstChild) == "function" then
                        local ea = ReplicatedStorage:FindFirstChild("EldforgeAddons")
                        local fsdMod = ea and type(ea.FindFirstChild) == "function" and ea:FindFirstChild("ForgeSpiritData")
                        if fsdMod then
                            local okF, fsd = pcall(require, fsdMod)
                            if okF and type(fsd) == "table" and type(fsd.Get) == "function" then
                                local okS, def = pcall(fsd.Get, LocalPlayer:GetAttribute("FS_Spirit"))
                                if okS and type(def) == "table" and def.Words ~= nil then hasWords = true end
                            end
                        end
                    end
                    local spiritOrder = {
                        { slot = "EX",    minTier = 4, needEx = 100 },
                        { slot = "Move3", minTier = 3 },
                        { slot = "Move2", minTier = 2 },
                        { slot = "Move1", minTier = 1, skipWords = true },
                    }
                    for _, sp in ipairs(spiritOrder) do
                        local cdAt = tonumber(LocalPlayer:GetAttribute("FS_CD_" .. sp.slot)) or 0
                        if fsTier >= sp.minTier
                            and (not sp.needEx or fsEx >= sp.needEx)
                            and (not (sp.skipWords and hasWords))
                            and srvNow >= cdAt then
                            CombatState.lastSpiritMoveAt = now
                            pcall(function() addonIn:FireServer("Spirit", "move", sp.slot, aimTbl) end)
                            break
                        end
                    end
                end
                if (now - (CombatState.lastSpiritRushAt or -10)) >= 0.8 then
                    local fsRushCd = tonumber(LocalPlayer:GetAttribute("FS_CD_Rush")) or 0
                    if srvNow >= fsRushCd then
                        local hrpSp = type(getHRP) == "function" and getHRP() or nil
                        local tPosSp = type(getModelPos) == "function" and getModelPos(target) or nil
                        local rushDist = (hrpSp and tPosSp) and (tPosSp - hrpSp.Position).Magnitude or 0
                        if rushDist >= 14 and rushDist <= 70 then
                            CombatState.lastSpiritRushAt = now
                            pcall(function() addonIn:FireServer("Spirit", "rush", true, aimTbl) end)
                        end
                    end
                end
                if (now - (CombatState.lastSpiritM1At or 0)) >= 0.18 then
                    CombatState.lastSpiritM1At = now
                    pcall(function() addonIn:FireServer("Spirit", "m1", nil, aimTbl) end)
                end
            end
        end
    end

    -- Fast M1 standalone pulse (even when Farm toggle is off, if user only enables Fast M1!)
    spawnLoop("FastM1", function()
        if not S.farm.fastM1 or S.farm.enabled or CombatState.movement.blocked or CombatState.playerGuardPaused or CombatState.acAlertPaused then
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
        local gatherCombat = S.gather and S.gather.enabled and CombatState.gatherCombatActive
        if not (S.farm.enabled or S.quests.autoStoryQuest or gatherCombat) or CombatState.playerGuardPaused or CombatState.acAlertPaused
            or (S.player.flyEnabled and not (ClientCtx.isGroundedMovement and ClientCtx.isGroundedMovement()))
            or CombatState.movement.blocked or ClientCtx.isMoveActive() then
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
        if ClientCtx.isGroundedMovement and ClientCtx.isGroundedMovement() then
            releaseCombatHover()
            CombatState.holdTarget = target
            if not hrp or not destCF then return false end
            if (destCF.Position-hrp.Position).Magnitude > 4 then
                local startMobPos = getModelPos(target)
                local arrived = ClientCtx.moveToCFrame(destCF, false, function()
                    local gActive = S.gather and S.gather.enabled and CombatState.gatherCombatActive
                    if not ((S.farm.enabled or S.quests.autoStoryQuest or gActive) and not CombatState.playerGuardPaused and not CombatState.acAlertPaused
                        and not CombatState.movement.blocked and isMobAlive(target)) then
                        return false
                    end
                    local liveHrp = getHRP()
                    local livePos = getModelPos(target)
                    if liveHrp and livePos then
                        local liveDist = (livePos - liveHrp.Position).Magnitude
                        -- Already in melee swing reach: break walk early and strike immediately.
                        if liveDist <= 7.5 then return false end
                        -- Target moved noticeably while chasing at medium/close range: replan toward fresh spot.
                        if startMobPos and liveDist <= 45 and (livePos - startMobPos).Magnitude > 14 then return false end
                    end
                    return true
                end)
                hrp = getHRP()
                destCF = computeFarmTargetCF(target)
                local livePos = getModelPos(target)
                local inStrikeReach = hrp and ((destCF and (destCF.Position - hrp.Position).Magnitude <= 8)
                    or (livePos and (livePos - hrp.Position).Magnitude <= 9))
                if not arrived and not inStrikeReach then return false end
            end
            hrp = getHRP()
            destCF = computeFarmTargetCF(target)
            local livePos = getModelPos(target)
            if hrp and ((destCF and (destCF.Position - hrp.Position).Magnitude <= 8)
                or (livePos and (livePos - hrp.Position).Magnitude <= 9)) then
                fireCombatRotation(target)
            end
            return true
        end
        -- A streamed mob can be thousands of studs away. Do not let the close-range
        -- combat writer cut a long unsupported chord through the map to reach it.
        local eqUidPre = getEquippedToolInfo() or LocalPlayer:GetAttribute("EqWeapon")
        local wCatPre = ClientCtx.getWeaponCategory(eqUidPre)
        local isRangedPre = (wCatPre == "Bow" or wCatPre == "Staff" or wCatPre == "Gun")
        local approachThreshold = isRangedPre and 95 or 80
        local needCliffClimb = hrp and destCF
            and ((destCF.Position.Y - hrp.Position.Y) > 6.5
                or (isRangedPre and (destCF.Position - hrp.Position).Magnitude > 10 and not hasRangedLOS(hrp.Position, destCF.Position, target)))
            and (os.clock() - (CombatState._lastCliffTransitAt or 0)) >= 2.0
        if S.farm.movementGuard and hrp and destCF
            and ((destCF.Position - hrp.Position).Magnitude > approachThreshold or needCliffClimb)
            and type(ClientCtx.getSurfaceTransitLeg) == "function" then
            if not armCombatMovementGuard() then return false end
            if needCliffClimb then CombatState._lastCliffTransitAt = os.clock() end
            clearCombatHold()
            CombatState.approachActive = true
            local targetPos = getModelPos(target)
            local transitGoal = needCliffClimb and destCF or (targetPos and CFrame.new(targetPos) or destCF)
            local stopDist = (isRangedPre and not needCliffClimb) and math.max((tonumber(S.farm.dist) or 16) + 10, 44) or nil
            local arrived = transitGoal and ClientCtx.moveToCFrame(transitGoal, false, stopDist and function()
                if not isAliveEpoch() or not isMobAlive(target) or CombatState.playerGuardPaused or CombatState.acAlertPaused or CombatState.movement.blocked then
                    return false
                end
                local lh = getHRP()
                local lp = getModelPos(target)
                if lh and lp and (lp - lh.Position).Magnitude <= stopDist
                    and math.abs(lp.Y - lh.Position.Y) <= 6.5
                    and hasRangedLOS(lh.Position, lp, target) then
                    return false
                end
                return true
            end or nil)
            CombatState.approachActive = false
            local gActive = S.gather and S.gather.enabled and CombatState.gatherCombatActive
            if not isAliveEpoch() or not isMobAlive(target) or CombatState.playerGuardPaused or CombatState.acAlertPaused or CombatState.movement.blocked
                or not (S.farm.enabled or S.quests.autoStoryQuest or gActive) then return false end
            hrp = getHRP()
            destCF = computeFarmTargetCF(target)
            if not hrp or not destCF then return false end
            local liveMobP = getModelPos(target)
            if (not arrived) and (not (isRangedPre and liveMobP and (liveMobP - hrp.Position).Magnitude <= 110)) then
                return false
            end
            if (destCF.Position - hrp.Position).Magnitude > approachThreshold then return true end
        end
        -- Close-range target geometry, offsets and attack scheduling.
        -- For ranged weapons (Bow/Staff/Gun), allow firing while kiting up to 115 studs away.
        CombatState.holdTarget = target
        local eqUidNow = getEquippedToolInfo() or LocalPlayer:GetAttribute("EqWeapon")
        local wCatNow = ClientCtx.getWeaponCategory(eqUidNow)
        local isRanged = (wCatNow == "Bow" or wCatNow == "Staff" or wCatNow == "Gun")
        local mobPosNow = getModelPos(target)
        local hasClearShot = (not isRanged) or (not hrp) or (not mobPosNow) or hasRangedLOS(hrp.Position, mobPosNow, target)
        local inRange = hrp and destCF and hasClearShot and (
            (destCF.Position - hrp.Position).Magnitude <= 8
            or (isRanged and mobPosNow and (mobPosNow - hrp.Position).Magnitude <= 115)
        )
        if inRange then
            fireCombatRotation(target)
        end
        return true
    end

    -- Main Mob & Boss Farm Loop
    spawnLoop("MobFarm", function()
        local paused = CombatState.playerGuardPaused or CombatState.acAlertPaused or (CombatState.movement and CombatState.movement.blocked)
        if not S.farm.enabled or paused then
            if not S.quests.autoStoryQuest or paused then
                CombatState.currentTarget = nil
                CombatState.currentTargetName = CombatState.acAlertPaused and "Paused (ACAlert)"
                    or (CombatState.playerGuardPaused and "Paused")
                    or ((CombatState.movement and CombatState.movement.blocked) and "Paused (Safety)")
                    or "Idle"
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
                elseif type(ClientCtx.patrolMissingMob) ~= "function" then
                    CombatState.currentTargetName = "Waiting patrol service: " .. wanted
                    task.wait(0.25)
                else
                    CombatState.currentTargetName = "Seeking -> " .. wanted
                    CombatState.approachActive = true
                    local ok, foundRoute = pcall(ClientCtx.patrolMissingMob, wanted, nil, nil, false)
                    CombatState.approachActive = false
                    if not ok then error(foundRoute) end
                    if not foundRoute then
                        CombatState.currentTargetName = "No spawn route: " .. wanted
                        task.wait(0.5)
                    end
                end
            -- If Boss Route active and boss coords known, cycle through selected (or all when empty)!
            elseif S.farm.bossRoute then
                local hasExplicit = false
                if type(S.farm.bossTargets) == "table" then
                    for _, on in pairs(S.farm.bossTargets) do
                        if on == true then hasExplicit = true; break end
                    end
                end
                local routeBosses = {}
                for _, b in ipairs(ELD.BOSSES or {}) do
                    if (not hasExplicit)
                        or S.farm.bossTargets[b.id] == true
                        or S.farm.bossTargets[b.name] == true then
                        table.insert(routeBosses, b)
                    end
                end
                if #routeBosses > 0 then
                    CombatState.bossRouteIdx = ((tonumber(CombatState.bossRouteIdx) or 0) % #routeBosses) + 1
                    local b = routeBosses[CombatState.bossRouteIdx]
                    CombatState.currentTargetName = "Traveling -> " .. b.name
                    local bpos = getBossWorldPos and getBossWorldPos(b)
                    local bx, by, bz
                    if bpos then bx, by, bz = bpos.X, bpos.Y, bpos.Z
                    elseif b.x and b.z then bx, by, bz = b.x, ClientCtx.findGroundY(b.x, b.z, 550), b.z end
                    if bx and by and bz then
                        moveToCFrame(CFrame.new(bx, by, bz), false)
                    end
                    task.wait(0.5)
                else
                    task.wait(0.25)
                end
            elseif S.farm.mode == "Bosses Only" then
                -- No live boss in scan range. A streamed boss that is 500+
                -- studs outside the streaming radius does not exist client
                -- side, so travel to its spawn (empty bossTargets = all bosses).
                local hasExplicit = false
                if type(S.farm.bossTargets) == "table" then
                    for _, on in pairs(S.farm.bossTargets) do
                        if on == true then hasExplicit = true; break end
                    end
                end
                local selectedBosses = {}
                for _, b in ipairs(ELD.BOSSES or {}) do
                    if (not hasExplicit)
                        or S.farm.bossTargets[b.id] == true
                        or S.farm.bossTargets[b.name] == true then
                        table.insert(selectedBosses, b)
                    end
                end
                if #selectedBosses == 0 then
                    CombatState.currentTargetName = "No boss selected"
                    task.wait(0.5)
                else
                    local hrpNow = getHRP()
                    local now = os.clock()
                    CombatState.bossVisitedAt = CombatState.bossVisitedAt or {}
                    local function resolveBossCoord(b)
                        local pos = getBossWorldPos and getBossWorldPos(b)
                        if pos then return pos end
                        if b.x and b.z then
                            local gy = ClientCtx.findGroundY(b.x, b.z, 550)
                            return { X = b.x, Y = gy, Z = b.z }
                        end
                        return nil
                    end
                    local routeBoss, routePos, routeDist = nil, nil, math.huge
                    for _, b in ipairs(selectedBosses) do
                        local pos = resolveBossCoord(b)
                        local dist = math.huge
                        if pos and hrpNow and hrpNow.Position and pos.X then
                            local dx = pos.X - (hrpNow.Position.X or 0)
                            local dy = (pos.Y or 0) - (hrpNow.Position.Y or 0)
                            local dz = pos.Z - (hrpNow.Position.Z or 0)
                            dist = math.sqrt(dx * dx + dy * dy + dz * dz)
                        end
                        if pos and dist <= 30 then
                            CombatState.bossVisitedAt[b.name] = now
                        end
                        if pos and dist < routeDist then routeDist, routePos, routeBoss = dist, pos, b end
                    end
                    -- If already standing on a dead/respawning boss spawn and other bosses are eligible, rotate!
                    if routeBoss and routeDist <= 30 and #selectedBosses > 1 then
                        local bestAlt, bestAltPos, bestVisited = nil, nil, math.huge
                        for _, b in ipairs(selectedBosses) do
                            if b ~= routeBoss then
                                local pos = resolveBossCoord(b)
                                if pos then
                                    local visitedAt = CombatState.bossVisitedAt[b.name] or -math.huge
                                    if visitedAt < bestVisited then
                                        bestVisited = visitedAt
                                        bestAlt = b
                                        bestAltPos = pos
                                    end
                                end
                            end
                        end
                        if bestAlt and bestAltPos then
                            routeBoss, routePos, routeDist = bestAlt, bestAltPos, math.huge
                        end
                    end
                    if not routeBoss then
                        CombatState.currentTargetName = "No boss spawn data"
                        task.wait(0.5)
                    elseif routeDist <= 30 then
                        CombatState.currentTargetName = "Waiting respawn -> " .. tostring(routeBoss.name)
                        task.wait(0.5)
                    else
                        CombatState.currentTargetName = "Traveling -> " .. tostring(routeBoss.name)
                        CombatState.approachActive = true
                        moveToCFrame(CFrame.new(routePos.X, routePos.Y + 3, routePos.Z), false)
                        CombatState.approachActive = false
                        CombatState.bossVisitedAt[routeBoss.name] = os.clock()
                        task.wait(0.3)
                    end
                end
            elseif S.farm.mode == "Guild Hunt / Bounty" then
                local qm = CombatState.activeBountyMob or CombatState.activeHuntMob
                if type(qm) == "string" and qm ~= "" and type(ClientCtx.patrolMissingMob) == "function" then
                    ClientCtx.patrolMissingMob(qm, nil, nil, false)
                else
                    task.wait(0.25)
                end
            elseif S.farm.mode == "Selected Zone" then
                local zn = tostring(S.farm.selectedZone or "")
                if zn == "" then
                    CombatState.currentTargetName = "Select a zone"
                    task.wait(0.25)
                elseif type(ClientCtx.patrolZone) == "function" then
                    CombatState.currentTargetName = "Seeking zone -> " .. zn
                    CombatState.approachActive = true
                    local okZ, foundZ = pcall(ClientCtx.patrolZone, zn, false)
                    CombatState.approachActive = false
                    if not okZ then error(foundZ) end
                    if not foundZ then
                        CombatState.currentTargetName = "No zone route: " .. zn
                        task.wait(0.5)
                    end
                else
                    local zoneCenter = nil
                    for _, z in ipairs(ELD.ZONES or {}) do
                        if tostring(z.name or ""):lower() == zn:lower() and z.center then
                            zoneCenter = z.center
                            break
                        end
                    end
                    if zoneCenter then
                        CombatState.currentTargetName = "Traveling -> " .. zn
                        CombatState.approachActive = true
                        local gy = ClientCtx.findGroundY(zoneCenter.X, zoneCenter.Z, (zoneCenter.Y or 80) + 250)
                        moveToCFrame(CFrame.new(zoneCenter.X, gy, zoneCenter.Z), false)
                        CombatState.approachActive = false
                        task.wait(0.3)
                    else
                        task.wait(0.25)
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
    -- TARGET STATE & OWNERSHIP VISUALIZER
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
    ClientCtx.InstaKill = IKState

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
        if type(ClientCtx.getStatVal) == "function" then
            for _, key in ipairs({ "XP", "Level" }) do
                local ok, value = pcall(ClientCtx.getStatVal, key)
                if ok and type(value) == "number" and value == value then out[key] = value end
            end
        end
        local qs = ClientCtx.QuestsState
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

    function ClientCtx.getInstaKillReport()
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
    ClientCtx.resetInstaKillRecovery = resetInstaKillRecovery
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

    local hasIsNetOwner = (type(isnetworkowner) == "function")
    local function hasMobOwnership(mob)
        if not hasIsNetOwner then return nil end
        local part = getMobOwnerPart(mob)
        if not part then return false end
        local ok, res = pcall(isnetworkowner, part)
        return ok and res == true
    end

    local function observeInstaKillRecovery(mob, hum, record)
        local now = os.clock()
        local state = hum:GetState().Name
        local part = getMobOwnerPart(mob)
        local vel = part and part.AssemblyLinearVelocity or Vector3.zero
        local netOwner = hasMobOwnership(mob)
        local netOwnerEdge = (netOwner == true and record.lastNetOwner ~= true)
        record.lastNetOwner = netOwner

        local stun = tonumber(mob:GetAttribute("SE_Stun")) or 0
        local stunUntil = tonumber(mob:GetAttribute("QA_StunUntil")) or 0
        local stagger = mob:GetAttribute("Stagger")
        local staggered = mob:GetAttribute("Staggered")
        local staggerUntil = tonumber(mob:GetAttribute("StaggerUntil")) or 0
        local ragdoll = mob:GetAttribute("Ragdoll") == true
        local launched = mob:GetAttribute("Launched") == true or mob:GetAttribute("Airborne") == true or mob:GetAttribute("Knockback") == true
        local srvNow = Workspace:GetServerTimeNow()
        local isStaggered = stagger == true or (type(stagger) == "number" and stagger > 0)
            or staggered == true or (type(staggered) == "number" and staggered > 0)
            or staggerUntil > srvNow
        local isAirOrKnock = launched or state == "Freefall" or state == "FallingDown" or vel.Y > 10
        local down = ragdoll or stun > 0 or stunUntil > srvNow or isStaggered or isAirOrKnock
            or state == "Ragdoll" or state == "Physics"
        local gettingUpEdge = record.lastState ~= nil and record.lastState ~= "GettingUp" and state == "GettingUp"
        local landedEdge = record.lastState == "Freefall" and state == "Landed"
        local ragdollRelease = record.lastRagdoll == true and not ragdoll
        local newKnock = down and record.lastDown == false
        local earlyRise = false
        if record.armed and not record.waitForClear then
            earlyRise = sampleInstaKillRise(mob, record, now, down)
        end
        record.lastDown, record.lastState, record.lastRagdoll = down, state, ragdoll

        -- Fast trigger: when we actually hold network ownership of the mob (from launch, knockback,
        -- parry, SimulationRadius, or stagger) and it has been hit or disturbed, fire immediately.
        local damaged = hum.MaxHealth > 0 and hum.Health < hum.MaxHealth
        local directOwnerTrigger = (netOwner == true) and (netOwnerEdge or isAirOrKnock or down or damaged)

        if record.recovering and newKnock and netOwner ~= true then
            record.recovering, record.remaining, record.armed = false, 0, true
            record.waitForClear, record.poseAt = false, nil
        elseif directOwnerTrigger and not record.recovering and not record.waitForClear then
            local window = tonumber(S.farm.instaKillRecoveryWindow) or 0.65
            if window ~= window then window = 0.65 end
            local limit = tonumber(S.farm.instaKillMaxAttempts) or 10
            if limit ~= limit then limit = 10 end
            record.armed = false
            record.windowUntil = now + math.clamp(window, 0.1, 1.0)
            record.remaining = math.floor(math.clamp(limit, 1, 16))
            record.nextAttemptAt = now
            record.recovering = true
            record.trigger = netOwnerEdge and "NetOwner edge"
                or isAirOrKnock and "Launch/Knockback (owned)"
                or down and "Stun/Stagger (owned)"
                or "Damaged (owned)"
            IKState.lastTrigger, IKState.lastTriggerAt = record.trigger, now
            IKState.recoveryWindows = IKState.recoveryWindows + 1
        elseif record.armed and not record.waitForClear and (gettingUpEdge or landedEdge or ragdollRelease or earlyRise or not down) then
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
                or landedEdge and "Air/Launch landing"
                or ragdollRelease and "Ragdoll release"
                or earlyRise and "Early pose rise" or "Stun release"
            IKState.lastTrigger, IKState.lastTriggerAt = record.trigger, now
            IKState.recoveryWindows = IKState.recoveryWindows + 1
        elseif down and not record.recovering and not record.waitForClear then
            if not record.armed then record.poseAt = nil end
            record.armed = true
            sampleInstaKillRise(mob, record, now, down)
        end
        if record.recovering and now > record.windowUntil then
            record.recovering, record.remaining = false, 0
            record.waitForClear = down and (netOwner ~= true)
        end
        if record.waitForClear then
            record.armed = false
            if not down or netOwner == true then record.waitForClear, record.poseAt = false, nil end
        end
        -- Stability gate: if executor supports isnetworkowner, never poison local HP when unowned.
        if hasIsNetOwner and netOwner ~= true then
            return false
        end
        return record.recovering and record.remaining > 0 and now >= record.nextAttemptAt
    end

    local function killNearbyNPCs(onlyMob)
        pollInstaKillOutcomes()
        local result = { attempted = 0, written = 0, errors = 0, skippedLocalZero = 0, killCreditVerified = false }
        if ClientCtx.AllowInstaKill == false then
            S.farm.instaKill = false
            S.farm.instaKillVis = false
            result.status = "Premium Only"
            return result
        end
        if not isAliveEpoch() or not S.farm.instaKill then
            result.status = "Off"
        elseif CombatState.playerGuardPaused or CombatState.acAlertPaused or (CombatState.movement and CombatState.movement.blocked) then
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
                    for _, attribute in ipairs({ "Ragdoll", "SE_Stun", "QA_StunUntil", "Stagger", "Staggered", "StaggerUntil", "Launched", "Airborne", "Knockback" }) do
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
    ClientCtx.killNearbyNPCs = killNearbyNPCs
    ClientCtx.regConn(RunService.Heartbeat:Connect(function()
        if not isAliveEpoch() or not S.farm.instaKill then return end
        if CombatState.playerGuardPaused or CombatState.acAlertPaused or (CombatState.movement and CombatState.movement.blocked) then return end
        local mob = IKState.activeTarget
        local record = mob and IKState.recovery[mob]
        if mob and mob.Parent and record then killNearbyNPCs(mob) end
    end))
    -- END RECOVERY-GATED HP ZERO

    local function claimSimulationRadius()
        if not (S.farm.instaKill or S.farm.instaKillVis) then return end
        if CombatState.playerGuardPaused or CombatState.acAlertPaused or (CombatState.movement and CombatState.movement.blocked) then return end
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
        if ClientCtx.AllowInstaKill == false then
            S.farm.instaKill = false
            return false
        end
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
                    h.Name = "TargetHighlight"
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

    ClientCtx.regConn(RunService.Heartbeat:Connect(function()
        if ClientCtx.AllowInstaKill == false then return end
        if isAliveEpoch() and (S.farm.instaKill or S.farm.instaKillVis)
            and not CombatState.playerGuardPaused and not CombatState.acAlertPaused
            and not (CombatState.movement and CombatState.movement.blocked) then
            claimSimulationRadius()
        end
    end))

    spawnLoop("InstaKill", function()
        if ClientCtx.AllowInstaKill == false then
            S.farm.instaKill = false
            S.farm.instaKillVis = false
            IKState.status = "Premium Only"
            task.wait(1.5)
            return
        end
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
        if not target or not isMobAlive(target) or not isLocalAlive() or CombatState.movement.blocked or CombatState.playerGuardPaused or CombatState.acAlertPaused then
            return false
        end
        CombatState.gatherCombatActive = true
        local okStep, stepErr = pcall(stepCombatAgainst, target)
        CombatState.gatherCombatActive = false
        if not okStep then error(stepErr) end
        local Events = getEvents()
        if not Events or not Events.Combat then return true end

        local ready, uid = ensureWeaponEquipped()
        if not ready then return false end
        local aimCF = getAimCFForTarget(target, 0.5)
        CombatState.combatAimPos = aimCF.Position
        if S.farm.bowAutoAim then pushPlayerAim(aimCF.Position) end

        local skills = resolveOrderedClassSkills(getEquippedClassSkillList())
        local hasUserPrio = (S.farm.skillPrio1 and S.farm.skillPrio1 ~= "Auto")
            or (S.farm.skillPrio2 and S.farm.skillPrio2 ~= "Auto")
            or (S.farm.skillPrio3 and S.farm.skillPrio3 ~= "Auto")
            or (S.farm.skillPrio4 and S.farm.skillPrio4 ~= "Auto")
        if not hasUserPrio then
            table.sort(skills, function(a, b)
                return (FAST_BURST_SKILL_PRIORITY[a] or 10) < (FAST_BURST_SKILL_PRIORITY[b] or 10)
            end)
        end
        local now = os.clock()
        local char = type(getChar) == "function" and getChar() or nil
        local srvNow = (Workspace and type(Workspace.GetServerTimeNow) == "function") and Workspace:GetServerTimeNow() or now
        local cdFolder = nil
        if char and type(char.Name) == "string" and ReplicatedStorage and type(ReplicatedStorage.FindFirstChild) == "function" then
            local gd = ReplicatedStorage:FindFirstChild("GameData")
            local cds = gd and type(gd.FindFirstChild) == "function" and gd:FindFirstChild("Cooldowns")
            cdFolder = cds and type(cds.FindFirstChild) == "function" and cds:FindFirstChild(char.Name)
        end
        for _, skId in ipairs(skills) do
            if canAutoCastSkill(skId) and (FAST_BURST_SKILL_PRIORITY[skId] or 10) < 50 then
                local onCd = false
                if cdFolder and type(cdFolder.FindFirstChild) == "function" then
                    local node = cdFolder:FindFirstChild(skId)
                    if node then
                        local exp = type(node.GetAttribute) == "function" and tonumber(node:GetAttribute("Expire")) or nil
                        onCd = (not exp) or (exp > srvNow)
                    end
                end
                local last = CombatState.lastSkillCastAt[skId] or 0
                if (not onCd) and (now - last) >= 0.45 then
                    CombatState.lastSkillCastAt[skId] = now
                    pcall(function()
                        Events.Combat:Fire({ action = skId, content = uid, args = { mouseHit = aimCF } })
                    end)
                end
            end
        end
        return true
    end

    ClientCtx.canAutoCastSkill = canAutoCastSkill
    ClientCtx.fireCombatRotation = fireCombatRotation
    ClientCtx.tryInstaKill       = tryInstaKill
    ClientCtx.clearIKHighlights  = clearIKHighlights
    ClientCtx.burstAttackTarget  = burstAttackTarget
    ClientCtx.stepCombatAgainst  = stepCombatAgainst
    ClientCtx.clearCombatHold    = clearCombatHold
    ClientCtx.resetCombatMovement = resetCombatMovement
    ClientCtx.computeFarmTargetCF = computeFarmTargetCF
    ClientCtx.findManualBowAimPos = findManualBowAimPos
    ClientCtx.pickFarmTarget     = pickFarmTarget
    ClientCtx.ensureWeaponEquipped = ensureWeaponEquipped
    ClientCtx.getEquippedClassSkillList = getEquippedClassSkillList
    ClientCtx.resolveOrderedClassSkills = resolveOrderedClassSkills
    ClientCtx.getMobZoneName     = getMobZoneName

    if LocalPlayer and LocalPlayer.CharacterAdded and type(ClientCtx.regConn) == "function" then
        ClientCtx.regConn(LocalPlayer.CharacterAdded:Connect(function()
            CombatState._bowBusy = false
            CombatState._bowCooldownUntil = 0
        end))
    end
end

-- 03 ANIMATION CATALOG & TELEMETRY
-- Structured event logging and JSON export helpers.
do
	local S = ClientCtx.S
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
		clipFailAt = {},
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
	ClientCtx.PE = PE
	S._parryEngine = PE
	local MAX_LOGS = 200
	local CAL_PATH = "Fluffy/eldforge/parry_cal_v2.json"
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
		if evType == "SKIP" and not (S.parry.logSkips or S.parry.verboseLog) then
			return
		end
		PE.logSeq = PE.logSeq + 1
		local st = PE.stats
		if evType == "PARRY" or evType == "PERFECT_BLOCK" then
			st.parry = st.parry + 1
		elseif evType == "EVADE" or evType == "PERFECT_DODGE" then
			st.evade = st.evade + 1
		elseif evType == "BLOCK" then
			st.block = st.block + 1
		elseif evType == "HIT" or evType == "GUARD_BREAK" then
			st.hit = st.hit + 1
		elseif evType == "DEF_BLK" then
			st.defBlock = st.defBlock + 1
		elseif evType == "DEF_DDG" then
			st.defDodge = st.defDodge + 1
		elseif evType == "SKIP" then
			st.skip = st.skip + 1
		end

		local dMs = info and info.deltaMs or nil
		if
			type(dMs) == "number"
			and (
				evType == "PARRY"
				or evType == "PERFECT_BLOCK"
				or evType == "PERFECT_DODGE"
				or evType == "BLOCK"
				or evType == "HIT"
				or evType == "GUARD_BREAK"
			)
		then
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
				predictVelocity = S.parry.predictVel,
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
		local fname = "Fluffy/eldforge/parry_log_latest.json"
		local ok, err = pcall(function()
			if type(makefolder) == "function" and type(isfolder) == "function" then
				if not isfolder("Fluffy") then
					makefolder("Fluffy")
				end
				if not isfolder("Fluffy/eldforge") then
					makefolder("Fluffy/eldforge")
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
	-- Verified Eldforge combat timing constants (Configs.BASECOMBAT, PlaceVersion 8233)
	PE.COMBAT_CONSTANTS = {
		PERFECT_BLOCK_INTERVAL = 0.15,
		PERFECT_DODGE_INTERVAL = 0.20,
		MOB_PARRY_INTERVAL = 0.30,
		MOB_PARRY_CHAIN_INTERVAL = 0.70,
		BLOCK_DURABILITY = 100,
		PLACE_VERSION = 8233,
	}

	local OFFENSIVE_KEYWORDS = {
		"attack",
		"slash",
		"strike",
		"smash",
		"crush",
		"bash",
		"stab",
		"thrust",
		"shot",
		"shoot",
		"toss",
		"sweep",
		"cleave",
		"slam",
		"bite",
		"claw",
		"punch",
		"kick",
		"stomp",
		"barrage",
		"burst",
		"beam",
		"rain",
		"spray",
		"breath",
		"gust",
		"lunge",
		"pounce",
		"charge",
		"combo",
		"skill",
		"critical",
		"aerial",
		"tornado",
		"counter",
		"fatal",
		"uppercut",
		"shatter",
		"volley",
		"blast",
		"purge",
		"reap",
		"clamp",
		"dive",
		"spit",
		"drain",
		"swarm",
		"melee",
		"backstab",
		"throw",
		"roar",
		"swing",
		"pierce",
		"whirl",
		"nova",
		"quake",
		"meteor",
		"void_rise",
		"fire_dash",
		"flurry",
		"grab",
		"execute",
		"headbutt",
		"stampede",
		"jab",
	}

	local STRICT_PASSIVE_WORDS = {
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
		"unequip",
		"reload",
		"stagger",
		"hitreact",
		"hit_react",
		"sleep",
		"dormant",
		"flinch",
		"emote",
		"dance",
		"craft",
		"ragdoll",
		"knockdown",
		"getup",
		"respawn",
		"guardbreak",
		"guard_break",
	}

	local CONTEXTUAL_PASSIVE_WORDS = {
		"block",
		"clash",
		"rise",
	}

	local function hasOffensiveKeyword(lowerName)
		for _, word in ipairs(OFFENSIVE_KEYWORDS) do
			if lowerName:find(word, 1, true) then
				return true
			end
		end
		return false
	end

	local function passive(name)
		local lower = tostring(name or ""):lower()
		if lower == "" then
			return false
		end
		for _, word in ipairs(STRICT_PASSIVE_WORDS) do
			if lower:find(word, 1, true) then
				return true
			end
		end
		if hasOffensiveKeyword(lower) then
			return false
		end
		for _, word in ipairs(CONTEXTUAL_PASSIVE_WORDS) do
			if lower:find(word, 1, true) then
				return true
			end
		end
		return false
	end
	PE.isPassiveAnimName = passive

	local function registerId(id, name, category, owner, sourcePath, extra)
		if not id or id == "0" then
			return nil
		end
		local cleanName = tostring(name or "Attack")
		if PE.NON_STRIKE_IDS and PE.NON_STRIKE_IDS[id] then
			return nil
		end
		local hasVerified = (PE.MOB_ANIM_DB and PE.MOB_ANIM_DB[id] ~= nil)
			or (PE.WEAPON_ANIM_DB and PE.WEAPON_ANIM_DB[id] ~= nil)
			or (PE.SKILL_ANIM_DB and PE.SKILL_ANIM_DB[id] ~= nil)
		if not hasVerified and passive(cleanName) then
			PE.passiveIds[id] = true
			return nil
		end
		local existing = PE.animDb[id]
		if existing then
			if owner and owner ~= "" then
				existing.owners[owner] = true
			end
			if (existing.name == "" or existing.name == "Attack" or existing.name == "Animation") and cleanName ~= "" then
				existing.name = cleanName
			end
			if extra and type(extra.length) == "number" and extra.length > 0.05 then
				existing.trackLength = extra.length
			end
			return existing
		end
		local entry = {
			id = id,
			name = cleanName,
			owner = owner or "Unknown",
			owners = { [owner or "Unknown"] = true },
			category = category or "Mobs",
			source = sourcePath or "Runtime",
			timingSource = hasVerified and "VERIFIED_DB" or "UNRESOLVED",
			hits = {},
			cueOnly = not hasVerified,
			dynamic = extra and extra.dynamic == true or false,
			trackLength = extra and extra.length or nil,
		}
		PE.animDb[id] = entry
		PE.catalogCount = PE.catalogCount + 1
		return entry
	end

	local function register(animation, category, owner)
		if not animation or not animation:IsA("Animation") then
			return nil
		end
		local id = PE.extractAnimDigits(animation.AnimationId)
		if not id or id == "0" then
			return nil
		end
		return registerId(id, animation.Name, category, owner, animation:GetFullName())
	end

	function PE.registerDynamicAnim(rawId, name, owner, category, track)
		local id = PE.extractAnimDigits(rawId)
		if not id or id == "0" then
			return nil
		end
		local len = nil
		if track then
			local ok, l = pcall(function()
				return track.Length
			end)
			if ok and type(l) == "number" and l > 0.05 then
				len = l
			end
		end
		local entry = registerId(id, name, category or "Mobs", owner or "Runtime", "RuntimeTrack", {
			dynamic = true,
			length = len,
		})
		if entry and not PE.clips[id] and not PE.loading[id] then
			PE.requestClip(id)
		end
		return entry
	end

	function PE.scanRuntimeAnims(root, defaultCategory, defaultOwner)
		if not root then
			return 0
		end
		local added = 0
		local before = PE.catalogCount
		local ok, desc = pcall(root.GetDescendants, root)
		if not ok or type(desc) ~= "table" then
			return 0
		end
		for _, inst in ipairs(desc) do
			if inst:IsA("Animation") then
				local ownerName = defaultOwner or (inst.Parent and inst.Parent.Name) or root.Name
				register(inst, defaultCategory or "Mobs", ownerName)
			end
		end
		added = PE.catalogCount - before
		return added
	end

	local function ingestSkillAnimsTable(tbl, prefix)
		if type(tbl) ~= "table" then
			return
		end
		for k, v in pairs(tbl) do
			local keyName = prefix and (prefix .. "." .. tostring(k)) or tostring(k)
			if type(v) == "string" or type(v) == "number" then
				local id = PE.extractAnimDigits(v)
				if id and id ~= "0" then
					registerId(id, keyName, "Skill", "SkillAnims", "ReplicatedStorage.EldforgeAddons.SkillAnims." .. keyName)
				end
			elseif type(v) == "table" then
				local raw = v.id or v.Id or v.animId or v.AnimId or v.AnimationId or v.animationId or v.anim
				if raw then
					local id = PE.extractAnimDigits(raw)
					if id and id ~= "0" then
						registerId(id, v.name or keyName, "Skill", "SkillAnims", "ReplicatedStorage.EldforgeAddons.SkillAnims." .. keyName)
					end
				else
					ingestSkillAnimsTable(v, keyName)
				end
			end
		end
	end

	function PE.buildAnimCatalog()
		local sliceStart = os.clock()
		local function maybeYield()
			if os.clock() - sliceStart >= 0.004 then
				task.wait()
				sliceStart = os.clock()
			end
		end
		local assets = ReplicatedStorage:FindFirstChild("Assets")
		local animations = assets and assets:FindFirstChild("Animations")
		local handledAnimFolders = {
			Actions = true,
			Running = true,
			Dash = true,
			CharacterAnimations = true,
			Combat = true,
			Mobs = true,
			Weapons = true,
			Skills = true,
		}
		if animations then
			for _, category in ipairs({ "Actions", "Running", "Dash", "CharacterAnimations" }) do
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
					maybeYield()
				end
			end
			-- Assets.Animations.Combat: filter by name rather than blindly marking all passive
			local combatRoot = animations:FindFirstChild("Combat")
			if combatRoot then
				for _, animation in ipairs(combatRoot:GetDescendants()) do
					if animation:IsA("Animation") then
						if passive(animation.Name) then
							local pid = PE.extractAnimDigits(animation.AnimationId)
							if pid then
								PE.passiveIds[pid] = true
							end
						else
							register(animation, "Weapons", animation.Parent and animation.Parent.Name or "Combat")
						end
					end
				end
				maybeYield()
			end
			for _, category in ipairs({ "Mobs", "Weapons" }) do
				local root = animations:FindFirstChild(category)
				if root then
					for _, owner in ipairs(root:GetChildren()) do
						if owner:IsA("Animation") then
							register(owner, category, category)
						else
							for _, animation in ipairs(owner:GetDescendants()) do
								register(animation, category, owner.Name)
							end
						end
						maybeYield()
					end
				end
			end
			local skillsRoot = animations:FindFirstChild("Skills")
			if skillsRoot then
				for _, animation in ipairs(skillsRoot:GetDescendants()) do
					register(animation, "Skill", animation.Parent and animation.Parent.Name or "Skills")
				end
				maybeYield()
			end
			-- Catch any newly added subfolders under Assets.Animations
			for _, child in ipairs(animations:GetChildren()) do
				if not handledAnimFolders[child.Name] then
					if child:IsA("Animation") then
						register(child, "Mobs", child.Name)
					else
						for _, animation in ipairs(child:GetDescendants()) do
							register(animation, child.Name, animation.Parent and animation.Parent.Name or child.Name)
						end
					end
					maybeYield()
				end
			end
		end
		local addons = ReplicatedStorage:FindFirstChild("EldforgeAddons")
		if addons then
			for _, name in ipairs({ "SkillAnimations", "SkillAnimationsUpper" }) do
				local root = addons:FindFirstChild(name)
				if root then
					for _, a in ipairs(root:GetDescendants()) do
						register(a, "Skill", a.Parent and a.Parent.Name or name)
					end
					maybeYield()
				end
			end
			local huntersLog = addons:FindFirstChild("HuntersLogModels")
			if huntersLog then
				for _, model in ipairs(huntersLog:GetChildren()) do
					for _, a in ipairs(model:GetDescendants()) do
						register(a, "Mobs", model.Name)
					end
					maybeYield()
				end
			end
			local skillAnimsMod = addons:FindFirstChild("SkillAnims")
			if skillAnimsMod and skillAnimsMod:IsA("ModuleScript") and type(require) == "function" then
				local ok, tbl = pcall(require, skillAnimsMod)
				if ok and type(tbl) == "table" then
					ingestSkillAnimsTable(tbl, nil)
				end
				maybeYield()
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
		Breath = true,
		Gust = true,
		Barrage = true,
		Rain = true,
		Smash = true,
		Swarm = true,
		Drain = true,
		SbFx = true,
		Swing = true,
		Thrust = true,
		Stab = true,
		Bash = true,
		Crush = true,
		Beam = true,
		Blast = true,
		Burst = true,
		Explosion = true,
		Explode = true,
		Wave = true,
		Shockwave = true,
		Projectile = true,
		Damage = true,
		Hitbox = true,
		HitBox = true,
		Attack = true,
		Grab = true,
		Toss = true,
		Detonate = true,
	}
	-- Secondary VFX/windup markers that accompany real strike markers (must not trigger early blocks)
	PE.SECONDARY_VFX_MARKERS = {
		Roar = true,
		Claw = true,
		Slash = true,
	}
	PE.SBFX_STRIKE_VALUES = {
		Beat1 = true,
		Beat2 = true,
		Beat3 = true,
		Island = true,
		Stomp = true,
		Clamp = true,
		CraneSlam = true,
		TossGrab = true,
		TossRelease = true,
		ReapStart = true,
		Roar = true,
	}
	-- Utility/locomotion/summon animations under Assets.Animations.Mobs that deal no direct clip hit
	PE.NON_STRIKE_IDS = {
		["87627014876711"] = true, -- Dragon Fly
		["134746320276788"] = true, -- Dragon Soar
		["135595181485511"] = true, -- Boss Goblin Whistle
		["106783090749666"] = true, -- Boss Goblin Leap
		["114032183976919"] = true, -- Greyhowl Drag
		["122363048987759"] = true, -- Greyhowl Skill3 (Summon)
		["125685245860390"] = true, -- Calf Skill2 (Buff Aura)
		["124125261066892"] = true, -- Centipede Skill1 (Burrow Start)
		["136441675346673"] = true, -- Centipede Skill1Loop (Underground)
		["120026948245267"] = true, -- Centipede Boss Skill2 (Underground Steps)
		["119411433586025"] = true, -- Golem Clash (PowerClash hold)
		["88107468533307"] = true, -- Shellbreaker SpinStart (Windup into SpinLoop)
		["72676892815046"] = true, -- Skeleton King Call of the Dead (Ground AoEs arrive via MobFxQ)
	}
	PE.TELEGRAPH_MARKERS = { Telegraph = true }
	-- Verified complete mob & boss animation timing and hitbox database (121 attack anim IDs across all 37 mob/boss species).
	-- Derived from live ReplicatedStorage KeyframeSequence markers, PowerClashData, MobFx, MobFxShellbreaker, and BossSkillCue.
	-- scaleMode: "tele" = scale by effectiveTeleScale (SizeScale * MutantBear 0.65); "melee" = max(range*scale + 3.5, 8.5); "world" = unscaled world studs.
	PE.MOB_ANIM_DB = {
		-- === BOSSES (13 bosses, 100% covered) ===
		-- Deer (Stag King) [markerless; verified live vs Deer_115]
		["90210047418922"] = { -- Deer Stomp (live RoyalStomp @1.09-1.10s, HerdCall @1.65s)
			{ at = 1.09, castKey = "RoyalStomp", marker = "RoyalStomp", actionType = "Dodge", forceDodge = true, scaleMode = "world", geo = { shape = "circle", range = 17, offset = 0 } },
			{ at = 1.65, castKey = "HerdCall", marker = "HerdCall", actionType = "Dodge", forceDodge = true, scaleMode = "world", geo = { shape = "circle", range = 17, offset = 0 } },
			{ at = 1.09, marker = "Stomp", actionType = "Dodge", forceDodge = true, scaleMode = "world", geo = { shape = "circle", range = 17, offset = 0 } },
		},
		["105560929899188"] = { -- Deer Stampede / AntlerCharge (len 3.52s; live 3-hit @0.71, 1.49, 2.31s)
			{ at = 0.71, marker = "Stampede1", actionType = "Dodge", forceDodge = true, multiHit = true, hitIndex = 1, hitTotal = 3, scaleMode = "world", geo = { shape = "lane", range = 34, width = 12, offset = -2 } },
			{ at = 1.49, marker = "Stampede2", actionType = "Dodge", forceDodge = true, multiHit = true, hitIndex = 2, hitTotal = 3, scaleMode = "world", geo = { shape = "lane", range = 34, width = 12, offset = -2 } },
			{ at = 2.31, marker = "Stampede3", actionType = "Dodge", forceDodge = true, multiHit = true, hitIndex = 3, hitTotal = 3, scaleMode = "world", geo = { shape = "lane", range = 34, width = 12, offset = -2 } },
		},
		["91319999919787"] = { -- Deer HeadButt (len 1.97s; live impact @0.83s)
			{ at = 0.83, marker = "HeadButt", scaleMode = "world", geo = { shape = "cone", range = 16, angle = 135, offset = 0 } },
		},
		-- Skeleton King [markerless]
		["110477559227153"] = { -- Skeleton King Hollow Cleave (PowerClashData T=0.35s)
			{ at = 0.35, marker = "HollowCleave", scaleMode = "world", geo = { shape = "cone", range = 18, angle = 150, offset = 0 } },
		},
		["82587152227552"] = { -- Skeleton King Skeleton Stomp (len 1.417s; live MobFxQ overrides when present)
			{ at = 0.70, marker = "SkeletonStomp", actionType = "Dodge", forceDodge = true, scaleMode = "world", geo = { shape = "circle", range = 18, offset = 0 } },
		},
		-- Golem (Wandering Colossus) [markerless + ClashMace]
		["100612050613050"] = { -- Golem Slam (len 2.117s; live MobFxQ overrides when present)
			{ at = 1.05, marker = "GolemSlam", actionType = "Dodge", forceDodge = true, scaleMode = "world", geo = { shape = "circle", range = 20, offset = 0 } },
		},
		["97454153625568"] = { -- Golem Stomp / QuakeStomp (len 1.633s; live MobFxQ overrides when present)
			{ at = 0.82, marker = "QuakeStomp", actionType = "Dodge", forceDodge = true, scaleMode = "world", geo = { shape = "circle", range = 22, offset = 0 } },
		},
		["77994452945148"] = { -- Golem ClashMace (Impact @0.433s, Smash @0.733s)
			{ at = 0.433, marker = "Impact", scaleMode = "world", geo = { shape = "cone", range = 18, angle = 140, offset = 0 } },
			{ at = 0.733, marker = "Smash", scaleMode = "world", geo = { shape = "circle", range = 18, offset = 0 } },
		},
		-- Mossback [markerless]
		["77246174981407"] = { -- Mossback Slam (PowerClashData T=0.60s)
			{ at = 0.60, marker = "Slam", scaleMode = "world", geo = { shape = "circle", range = 16, offset = 0 } },
		},
		["80025788295372"] = { -- Mossback Pounce (BossSkillCue; live MobFxQ overrides when present)
			{ at = 0.95, marker = "Pounce", actionType = "Dodge", forceDodge = true, scaleMode = "world", geo = { shape = "circle", range = 16, offset = 4 } },
		},
		["123198443413286"] = { -- Mossback Volley (len 3.125s)
			{ at = 1.15, marker = "Volley", scaleMode = "world", geo = { shape = "cone", range = 26, angle = 95, offset = 0 } },
		},
		-- Snake (Hydra) [markerless]
		["129042604908088"] = { -- Snake Venom Bite (PowerClashData T=2.72s)
			{ at = 2.72, marker = "VenomBite", scaleMode = "world", geo = { shape = "cone", range = 18, angle = 125, offset = 0 } },
		},
		["134275242962979"] = { -- Snake Poison Blast (len 2.458s)
			{ at = 1.15, marker = "PoisonBlast", scaleMode = "world", geo = { shape = "cone", range = 28, angle = 75, offset = 0 } },
		},
		-- Boss Goblin (Goblin Warlord)
		["113219423965400"] = { -- Boss Goblin Attack (Punch @0.167s, PunchB @0.433s)
			{ at = 0.167, marker = "Punch", scaleMode = "world", geo = { shape = "cone", range = 11, angle = 135, offset = 0 } },
			{ at = 0.433, marker = "PunchB", scaleMode = "world", geo = { shape = "cone", range = 11, angle = 135, offset = 0 } },
		},
		["101030945788877"] = { -- Boss Goblin Skill1 (Shatter @0.433s; MobFx shockwave travel 44st)
			{ at = 0.433, marker = "Shatter", scaleMode = "world", geo = { shape = "lane", range = 44, width = 10, offset = 0 } },
		},
		["95379492965760"] = { -- Boss Goblin Skill2 (Barrage @0.233s)
			{ at = 0.233, marker = "Barrage", scaleMode = "world", geo = { shape = "cone", range = 14, angle = 135, offset = 0 } },
		},
		["71623948186150"] = { -- Boss Goblin Skill3 (Uppercut @0.867s)
			{ at = 0.867, marker = "Uppercut", scaleMode = "world", geo = { shape = "cone", range = 14, angle = 135, offset = 0 } },
		},
		["134211970169768"] = { -- Boss Goblin Skill4 (Slam @0.767s)
			{ at = 0.767, marker = "Slam", scaleMode = "world", geo = { shape = "circle", range = 16, offset = 0 } },
		},
		["135551453452496"] = { -- Boss Goblin RideSlash (AxeSlash @0.50s)
			{ at = 0.50, marker = "AxeSlash", scaleMode = "world", geo = { shape = "cone", range = 14, angle = 150, offset = 0 } },
		},
		-- Bloodmother
		["105474738555503"] = { -- Bloodmother Attack (Hit @0.433s)
			{ at = 0.433, marker = "Hit", scaleMode = "melee", geo = { shape = "cone", range = 5, angle = 145, offset = 0 } },
		},
		["135679345335514"] = { -- Bloodmother Skill1 (Telegraph circle|7|1.6|14 + Throw @0.967s -> lands @1.60s)
			{ at = 1.60, marker = "LobImpact", scaleMode = "tele", geo = { shape = "circle", range = 7, offset = 14 } },
		},
		["108599132769211"] = { -- Bloodmother Skill2 (Leap circle|9|1.2|16, Charge 0.8..1.167, Slam @1.20s)
			{ at = 1.20, marker = "Slam", scaleMode = "tele", chargeStart = 0.80, chargeEnd = 1.167, geo = { shape = "circle", range = 9, offset = 16 } },
		},
		["71912847079562"] = { -- Bloodmother Skill3 (Telegraph circle|16|0.78|0, Sweep @0.767s)
			{ at = 0.767, marker = "Sweep", scaleMode = "tele", geo = { shape = "circle", range = 16, offset = 0 } },
		},
		["130658924480945"] = { -- Bloodmother Purge (AoE burst @2.633s)
			{ at = 2.633, marker = "Purge", actionType = "Dodge", forceDodge = true, scaleMode = "world", geo = { shape = "circle", range = 22, offset = 0 } },
		},
		-- Greyhowl
		["118421457140413"] = { -- Greyhowl Attack (Hit @0.467s)
			{ at = 0.467, marker = "Hit", scaleMode = "melee", geo = { shape = "cone", range = 8, angle = 145, offset = 0 } },
		},
		["70886140505155"] = { -- Greyhowl Skill1 (Lane 16x8, Charge 0.967..1.30, Hits @1.367/1.80/2.133s)
			{ at = 1.367, marker = "Hit", scaleMode = "tele", geo = { shape = "lane", range = 16, width = 8, offset = -3 } },
			{ at = 1.80, marker = "Hit", scaleMode = "melee", geo = { shape = "cone", range = 8, angle = 145, offset = 0 } },
			{ at = 2.133, marker = "Hit", scaleMode = "melee", geo = { shape = "cone", range = 8, angle = 145, offset = 0 } },
		},
		["89187701089272"] = { -- Greyhowl Skill2 (3-hit claw flurry @0.333/0.667/1.067s; skips Roar @0.867s)
			{ at = 0.333, marker = "Hit", scaleMode = "melee", geo = { shape = "cone", range = 7, angle = 145, offset = 0 } },
			{ at = 0.667, marker = "Hit", scaleMode = "melee", geo = { shape = "cone", range = 7, angle = 145, offset = 0 } },
			{ at = 1.067, marker = "Hit", scaleMode = "melee", geo = { shape = "cone", range = 9, angle = 145, offset = 0 } },
		},
		-- Centipede Boss (Great Centipede)
		["112153252887272"] = { -- Centipede Boss Attack (Hit @0.542s)
			{ at = 0.542, marker = "Hit", scaleMode = "melee", geo = { shape = "cone", range = 7, angle = 145, offset = 0 } },
		},
		["72266941540619"] = { -- Centipede Boss Skill1 (Telegraph circle|7|0.92|15, Hit @0.917s; skips Roar @0.417s)
			{ at = 0.917, marker = "Slam", scaleMode = "tele", geo = { shape = "circle", range = 7, offset = 15 } },
		},
		["103866035902223"] = { -- Centipede Boss Skill1Hit (Slam/Hit @1.375s; skips Roar @0.50s)
			{ at = 1.375, marker = "Slam", scaleMode = "tele", geo = { shape = "circle", range = 9, offset = 0 } },
		},
		-- Werebear (World Boss)
		["70969757307353"] = { -- Werebear Attack (Double swipe @0.367s, @0.733s)
			{ at = 0.367, marker = "Hit", scaleMode = "melee", geo = { shape = "cone", range = 6, angle = 145, offset = 0 } },
			{ at = 0.733, marker = "Hit", scaleMode = "melee", geo = { shape = "cone", range = 6, angle = 145, offset = 0 } },
		},
		["76259334540941"] = { -- Werebear Skill1 (Telegraph cone|18|60|0.8, Hit @0.80s; skips Roar/Slash)
			{ at = 0.80, marker = "Hit", scaleMode = "tele", geo = { shape = "cone", range = 18, angle = 60, offset = 0 } },
		},
		["131875046813361"] = { -- Werebear Skill2 (Lane 32x9, Charge 0.533..1.30, Hit @1.333s)
			{ at = 1.333, marker = "Hit", scaleMode = "tele", geo = { shape = "lane", range = 32, width = 9, offset = -3 } },
		},
		["113218780339917"] = { -- Werebear Skill3 (Telegraph circle|13|0.95|15, Slam @0.967s; skips Roar)
			{ at = 0.967, marker = "Slam", scaleMode = "tele", geo = { shape = "circle", range = 13, offset = 15 } },
		},
		["124024801934118"] = { -- Werebear Skill4 (Leap circle|8|0.97|30, Charge 0.633..0.967, Slam @0.967s)
			{ at = 0.967, marker = "Slam", scaleMode = "tele", chargeStart = 0.633, chargeEnd = 0.967, geo = { shape = "circle", range = 8, offset = 30 } },
		},
		-- Dragon (Magma Dragon WB)
		["117623676310001"] = { -- Dragon Attack (Hit @0.50s)
			{ at = 0.50, marker = "Hit", scaleMode = "melee", geo = { shape = "cone", range = 7, angle = 145, offset = 0 } },
		},
		["86796798350359"] = { -- Dragon Skill1 (Tail Sweep 22|6 @0.80s)
			{ at = 0.80, marker = "Sweep", scaleMode = "tele", geo = { shape = "circle", range = 22, offset = 0 } },
		},
		["107835859804099"] = { -- Dragon Skill2 (Telegraph cone|26|80|0.8, Breath @0.80s)
			{ at = 0.80, marker = "Breath", scaleMode = "tele", geo = { shape = "cone", range = 26, angle = 80, offset = 0 } },
		},
		["124425250342365"] = { -- Dragon Skill3 (Slam @1.00s; skips Roar @0.40s)
			{ at = 1.00, marker = "Slam", scaleMode = "tele", geo = { shape = "circle", range = 14, offset = 0 } },
		},
		["117590633290604"] = { -- Dragon Skill4 (Wing Gust @0.367s; skips Roar @0.10s)
			{ at = 0.367, marker = "Gust", scaleMode = "tele", geo = { shape = "circle", range = 26, offset = 0 } },
		},
		["95108697542769"] = { -- Dragon Land (Slam @0.233s)
			{ at = 0.233, marker = "Slam", scaleMode = "tele", geo = { shape = "circle", range = 16, offset = 0 } },
		},
		["108719166311410"] = { -- Dragon FlyBreath [markerless]
			{ at = 0.85, marker = "FlyBreath", actionType = "Dodge", forceDodge = true, scaleMode = "world", geo = { shape = "cone", range = 34, angle = 85, offset = 0 } },
		},
		["92477200347676"] = { -- Dragon FlySpit [markerless]
			{ at = 0.65, marker = "FlySpit", scaleMode = "world", geo = { shape = "lane", range = 36, width = 9, offset = 0 } },
		},
		["99772788304967"] = { -- Dragon Dive [markerless]
			{ at = 0.45, marker = "Dive", actionType = "Dodge", forceDodge = true, scaleMode = "world", geo = { shape = "circle", range = 22, offset = 0 } },
		},
		-- Shellbreaker (SbFx boss)
		["108829827125512"] = { -- Shellbreaker Attack (ReapStart @0.533s)
			{ at = 0.533, marker = "ReapStart", scaleMode = "world", geo = { shape = "cone", range = 22, angle = 155, offset = 0 } },
		},
		["136588789593841"] = { -- Shellbreaker Skill1 (3-beat slam @0.967 / 2.00 / 3.367s)
			{ at = 0.967, marker = "Beat1", scaleMode = "world", geo = { shape = "circle", range = 22, offset = 6 } },
			{ at = 2.00, marker = "Beat2", scaleMode = "world", geo = { shape = "circle", range = 22, offset = 6 } },
			{ at = 3.367, marker = "Beat3", actionType = "Dodge", forceDodge = true, scaleMode = "world", geo = { shape = "circle", range = 26, offset = 6 } },
		},
		["95941715333466"] = { -- Shellbreaker Skill2 (TossGrab @0.80s, TossRelease @1.533s)
			{ at = 0.80, marker = "TossGrab", actionType = "Dodge", forceDodge = true, scaleMode = "world", geo = { shape = "cone", range = 20, angle = 120, offset = 0 } },
			{ at = 1.533, marker = "TossRelease", scaleMode = "world", geo = { shape = "lane", range = 30, width = 10, offset = 0 } },
		},
		["90216269578111"] = { -- Shellbreaker Skill3 (Clamp @0.867s, CraneSlam @3.733s)
			{ at = 0.867, marker = "Clamp", actionType = "Dodge", forceDodge = true, scaleMode = "world", geo = { shape = "cone", range = 20, angle = 120, offset = 0 } },
			{ at = 3.733, marker = "CraneSlam", actionType = "Dodge", forceDodge = true, scaleMode = "world", geo = { shape = "circle", range = 24, offset = 6 } },
		},
		["139406403881505"] = { -- Shellbreaker Skill4 (Island @1.733s)
			{ at = 1.733, marker = "Island", actionType = "Dodge", forceDodge = true, scaleMode = "world", geo = { shape = "circle", range = 30, offset = 6 } },
		},
		["132505605595982"] = { -- Shellbreaker Skill6 (Stomp @0.633s)
			{ at = 0.633, marker = "Stomp", actionType = "Dodge", forceDodge = true, scaleMode = "world", geo = { shape = "circle", range = 20, offset = 0 } },
		},
		["93943471407593"] = { -- Shellbreaker Roar (@0.60s)
			{ at = 0.60, marker = "Roar", actionType = "Dodge", forceDodge = true, scaleMode = "world", geo = { shape = "circle", range = 24, offset = 10 } },
		},
		["101678996601362"] = { -- Shellbreaker SpinLoop (0.6s loop)
			{ at = 0.30, marker = "SpinLoop", actionType = "Dodge", forceDodge = true, scaleMode = "world", geo = { shape = "circle", range = 24, offset = 0 } },
		},
		-- === NORMAL & ELITE MOBS (24 mob species, 100% covered) ===
		-- Bear & Mutant Bear (shared IDs; MutantBear uses teleScale 0.65 automatically)
		["113599047350415"] = { -- Bear / Mutant Bear Attack (Hit @0.50s; skips Claw @0.467s)
			{ at = 0.50, marker = "Hit", scaleMode = "melee", geo = { shape = "cone", range = 9, angle = 145, offset = 0 } },
		},
		["110037913485763"] = { -- Bear / Mutant Bear Skill1 (Telegraph circle|18|1.42|16, Slam @1.433s; skips Roar @0.967s)
			{ at = 1.433, marker = "Slam", scaleMode = "tele", geo = { shape = "circle", range = 18, offset = 16 } },
		},
		["123542839552303"] = { -- Bear / Mutant Bear Skill2 (3-hit combo @0.767 / 1.167 / 1.60s; skips Claw VFX)
			{ at = 0.767, marker = "Hit", scaleMode = "melee", geo = { shape = "cone", range = 8, angle = 145, offset = 0 } },
			{ at = 1.167, marker = "Hit", scaleMode = "melee", geo = { shape = "cone", range = 8, angle = 145, offset = 0 } },
			{ at = 1.60, marker = "Hit", scaleMode = "melee", geo = { shape = "cone", range = 9, angle = 145, offset = 0 } },
		},
		-- Bee
		["121034494375594"] = { -- Bee Attack (Hit @0.40s)
			{ at = 0.40, marker = "Hit", scaleMode = "melee", geo = { shape = "cone", range = 4, angle = 145, offset = 0 } },
		},
		-- Boar
		["70422275258565"] = { -- Boar Attack (Hit @0.433s)
			{ at = 0.433, marker = "Hit", scaleMode = "melee", geo = { shape = "cone", range = 6, angle = 145, offset = 0 } },
		},
		["102516653215241"] = { -- Boar Skill1 (Telegraph cone|16|50|1.15, Spray @1.167s)
			{ at = 1.167, marker = "Spray", scaleMode = "tele", geo = { shape = "cone", range = 16, angle = 50, offset = 0 } },
		},
		["137920219657864"] = { -- Boar Skill2 (Lane 30x7, Charge 1.0..2.1, Hits @1.433/1.733s; skips Roar @0.20s)
			{ at = 1.433, marker = "Hit", scaleMode = "tele", geo = { shape = "lane", range = 30, width = 7, offset = -3 } },
			{ at = 1.733, marker = "Hit", scaleMode = "tele", geo = { shape = "lane", range = 30, width = 7, offset = -3 } },
		},
		-- Bog Toad
		["101804672731334"] = { -- Bog Toad Attack (Hit @0.367s)
			{ at = 0.367, marker = "Hit", scaleMode = "melee", geo = { shape = "cone", range = 5, angle = 145, offset = 0 } },
		},
		["132809804273988"] = { -- Bog Toad Skill1 (Leap circle|9|1.0|12, Charge 0.633..1.0, Slam @1.00s)
			{ at = 1.00, marker = "Slam", scaleMode = "tele", chargeStart = 0.633, chargeEnd = 1.00, geo = { shape = "circle", range = 9, offset = 12 } },
		},
		["102445148850676"] = { -- Bog Toad Skill2 (Lob circle|6|1.25|20 -> lands @1.25s)
			{ at = 1.25, marker = "LobImpact", scaleMode = "tele", geo = { shape = "circle", range = 6, offset = 20 } },
		},
		-- Buffalo
		["74837382265228"] = { -- Buffalo Attack (Hit @0.567s)
			{ at = 0.567, marker = "Hit", scaleMode = "melee", geo = { shape = "cone", range = 7, angle = 145, offset = 0 } },
		},
		["100377642481918"] = { -- Buffalo Skill1 (Lane 34x9, Charge 1.333..2.633, Hit @2.733s)
			{ at = 2.733, marker = "Hit", scaleMode = "tele", geo = { shape = "lane", range = 34, width = 9, offset = -3 } },
		},
		["102904280844194"] = { -- Buffalo Skill2 (Telegraph circle|17|1.3, Slam @1.30s; skips Roar @0.80s)
			{ at = 1.30, marker = "Slam", scaleMode = "tele", geo = { shape = "circle", range = 17, offset = 0 } },
		},
		-- Calf
		["94625042775817"] = { -- Calf Attack (Hit @0.40s)
			{ at = 0.40, marker = "Hit", scaleMode = "melee", geo = { shape = "cone", range = 3, angle = 145, offset = 0 } },
		},
		["95835281157431"] = { -- Calf Skill1 (Back-kick circle|4|0.52|-4, Hit @0.533s)
			{ at = 0.533, marker = "Hit", scaleMode = "tele", geo = { shape = "circle", range = 4, offset = -4 } },
		},
		-- Centipede
		["78254248577637"] = { -- Centipede Attack (Hit @0.625s)
			{ at = 0.625, marker = "Hit", scaleMode = "melee", geo = { shape = "cone", range = 5, angle = 145, offset = 0 } },
		},
		["89546046943250"] = { -- Centipede Skill1End (Emerge Slam @0.042s)
			{ at = 0.042, marker = "Slam", scaleMode = "tele", geo = { shape = "circle", range = 6, offset = 0 } },
		},
		["136937153947537"] = { -- Centipede Skill2 (Cone 13/45°, 2x Spray @0.733s & @0.967s)
			{ at = 0.733, marker = "Spray", scaleMode = "tele", geo = { shape = "cone", range = 13, angle = 45, offset = 0 } },
			{ at = 0.967, marker = "Spray", scaleMode = "tele", geo = { shape = "cone", range = 13, angle = 45, offset = 0 } },
		},
		-- Elite Spider
		["138601623297343"] = { -- Elite Spider Attack (Hit @0.50s)
			{ at = 0.50, marker = "Hit", scaleMode = "melee", geo = { shape = "cone", range = 6, angle = 145, offset = 0 } },
		},
		["139839542791039"] = { -- Elite Spider Skill1 (Telegraph circle|9|1.22|9, Hit/Slam @1.20s; skips Roar @0.50s)
			{ at = 1.20, marker = "Slam", scaleMode = "tele", geo = { shape = "circle", range = 9, offset = 9 } },
		},
		["118389911808924"] = { -- Elite Spider Skill2 (Cone 15/60°, 2x Spray @0.733s & @1.10s)
			{ at = 0.733, marker = "Spray", scaleMode = "tele", geo = { shape = "cone", range = 15, angle = 60, offset = 0 } },
			{ at = 1.10, marker = "Spray", scaleMode = "tele", geo = { shape = "cone", range = 15, angle = 60, offset = 0 } },
		},
		-- Goblin Archer
		["108871865385818"] = { -- Goblin Archer Attack (Arrow Throw @0.633s)
			{ at = 0.633, marker = "Throw", scaleMode = "tele", projSpeed = 95, geo = { shape = "lane", range = 30, width = 5, offset = 0 } },
		},
		["133948493104785"] = { -- Goblin Archer Skill1 (Arrow Rain circle|9|1.75|20 -> lands @1.75s; skips sky arrowup)
			{ at = 1.75, marker = "Rain", scaleMode = "tele", geo = { shape = "circle", range = 9, offset = 20 } },
		},
		["124036390354572"] = { -- Goblin Archer Skill2 (Backstep Arrow Throw @0.867s)
			{ at = 0.867, marker = "Throw", scaleMode = "tele", projSpeed = 95, geo = { shape = "lane", range = 30, width = 5, offset = 0 } },
		},
		-- Goblin Brute
		["72325547397918"] = { -- Goblin Brute Attack (Hit @0.60s; skips Roar @0.433s)
			{ at = 0.60, marker = "Hit", scaleMode = "melee", geo = { shape = "cone", range = 7, angle = 145, offset = 0 } },
		},
		["112185223877306"] = { -- Goblin Brute Skill1 (Telegraph circle|13|0.95|19, Slam @0.967s; skips Roar @0.50s)
			{ at = 0.967, marker = "Slam", scaleMode = "tele", geo = { shape = "circle", range = 13, offset = 19 } },
		},
		["70983375256412"] = { -- Goblin Brute Skill2 (Lane 30x7, Charge 0.6..1.367, Hit @1.333s)
			{ at = 1.333, marker = "Hit", scaleMode = "tele", geo = { shape = "lane", range = 30, width = 7, offset = -3 } },
		},
		-- Goblin Mage
		["134235557204707"] = { -- Goblin Mage Attack (Bolt Throw @0.367s)
			{ at = 0.367, marker = "Throw", scaleMode = "tele", projSpeed = 90, geo = { shape = "lane", range = 22, width = 5, offset = 0 } },
		},
		["131156832382631"] = { -- Goblin Mage Skill1 (Telegraph @0.30s circle|7|1.35|24 -> lands @1.65s)
			{ at = 1.65, marker = "LobImpact", scaleMode = "tele", geo = { shape = "circle", range = 7, offset = 24 } },
		},
		["128533725245606"] = { -- Goblin Mage Skill2 (Telegraph @0.467s circle|12|1.0|0, Slam @1.467s)
			{ at = 1.467, marker = "Slam", scaleMode = "tele", geo = { shape = "circle", range = 12, offset = 0 } },
		},
		-- Goblin Warrior
		["84891202011428"] = { -- Goblin Warrior Attack (2-hit slash @0.367s & @0.667s; skips Slash VFX)
			{ at = 0.367, marker = "Hit", scaleMode = "melee", geo = { shape = "cone", range = 5, angle = 145, offset = 0 } },
			{ at = 0.667, marker = "Hit", scaleMode = "melee", geo = { shape = "cone", range = 5, angle = 145, offset = 0 } },
		},
		["111459481278415"] = { -- Goblin Warrior Skill1 (Shield Bash Lane 9x5, Hit @0.567s)
			{ at = 0.567, marker = "Hit", scaleMode = "tele", geo = { shape = "lane", range = 9, width = 5, offset = -2 } },
		},
		["113650670883823"] = { -- Goblin Warrior Skill2 (Leap circle|7|1.0|10, Charge 0.333..0.933, Slam @1.00s)
			{ at = 1.00, marker = "Slam", scaleMode = "tele", chargeStart = 0.333, chargeEnd = 0.933, geo = { shape = "circle", range = 7, offset = 10 } },
		},
		-- King Kong [markerless]
		["74754600515578"] = { -- King Kong Slam (PowerClashData T=0.912s)
			{ at = 0.912, marker = "Slam", scaleMode = "world", geo = { shape = "circle", range = 16, offset = 0 } },
		},
		["124096689492178"] = { -- King Kong Fist Barrage (len 3.683s, 4-hit barrage)
			{ at = 0.75, marker = "Barrage1", scaleMode = "world", geo = { shape = "cone", range = 14, angle = 135, offset = 0 } },
			{ at = 1.35, marker = "Barrage2", scaleMode = "world", geo = { shape = "cone", range = 14, angle = 135, offset = 0 } },
			{ at = 1.95, marker = "Barrage3", scaleMode = "world", geo = { shape = "cone", range = 14, angle = 135, offset = 0 } },
			{ at = 2.55, marker = "Barrage4", scaleMode = "world", geo = { shape = "cone", range = 14, angle = 135, offset = 0 } },
		},
		["107410709554950"] = { -- King Kong Beast Roar (len 2.867s)
			{ at = 0.95, marker = "BeastRoar", actionType = "Dodge", forceDodge = true, scaleMode = "world", geo = { shape = "circle", range = 20, offset = 0 } },
		},
		-- Lake Lurker
		["137794796261035"] = { -- Lake Lurker Attack (Hit @0.467s)
			{ at = 0.467, marker = "Hit", scaleMode = "melee", geo = { shape = "cone", range = 6, angle = 145, offset = 0 } },
		},
		["104486785206466"] = { -- Lake Lurker Skill1 (Double Tail Sweep circle|18 @0.533s & @1.10s)
			{ at = 0.533, marker = "Sweep", scaleMode = "tele", geo = { shape = "circle", range = 18, offset = 0 } },
			{ at = 1.10, marker = "Sweep", scaleMode = "tele", geo = { shape = "circle", range = 18, offset = 0 } },
		},
		["125300199095121"] = { -- Lake Lurker Skill2 (Cone 24/70°, Spray @0.933s; skips Roar @0.90s)
			{ at = 0.933, marker = "Spray", scaleMode = "tele", geo = { shape = "cone", range = 24, angle = 70, offset = 0 } },
		},
		-- Lizard
		["91372284417197"] = { -- Lizard Attack (Hit @0.667s; skips Claw)
			{ at = 0.667, marker = "Hit", scaleMode = "melee", geo = { shape = "cone", range = 8, angle = 145, offset = 0 } },
		},
		["72783850804882"] = { -- Lizard Skill1 (Tail Sweep circle|22 @0.733s)
			{ at = 0.733, marker = "Sweep", scaleMode = "tele", geo = { shape = "circle", range = 22, offset = 0 } },
		},
		["86740741409517"] = { -- Lizard Skill2 (Telegraph circle|12|1.42|11, Hit/Slam @1.367s; skips Roar @0.40s)
			{ at = 1.367, marker = "Slam", scaleMode = "tele", geo = { shape = "circle", range = 12, offset = 11 } },
		},
		-- Mantis [markerless]
		["117848331014621"] = { -- Mantis Cleave (PowerClashData T=0.70s)
			{ at = 0.70, marker = "Cleave", scaleMode = "world", geo = { shape = "cone", range = 11, angle = 140, offset = 0 } },
		},
		["113352632970419"] = { -- Mantis Slash (len 1.667s, 2-hit)
			{ at = 0.65, marker = "Slash1", scaleMode = "world", geo = { shape = "cone", range = 11, angle = 135, offset = 0 } },
			{ at = 1.10, marker = "Slash2", scaleMode = "world", geo = { shape = "cone", range = 11, angle = 135, offset = 0 } },
		},
		["127076648765416"] = { -- Mantis Dash (len 0.95s)
			{ at = 0.45, marker = "Dash", scaleMode = "world", geo = { shape = "lane", range = 16, width = 6, offset = -2 } },
		},
		-- Marsh Croc
		["83633351327571"] = { -- Marsh Croc Attack (Hit @0.467s)
			{ at = 0.467, marker = "Hit", scaleMode = "melee", geo = { shape = "cone", range = 5, angle = 145, offset = 0 } },
		},
		["80449570612083"] = { -- Marsh Croc Skill1 (Tail Sweep circle|20 @0.733s)
			{ at = 0.733, marker = "Sweep", scaleMode = "tele", geo = { shape = "circle", range = 20, offset = 0 } },
		},
		["96502555918403"] = { -- Marsh Croc Skill2 (Lane 26x6, Charge 0.6..1.067, Hit @1.033s)
			{ at = 1.033, marker = "Hit", scaleMode = "tele", geo = { shape = "lane", range = 26, width = 6, offset = -3 } },
		},
		-- Mosquito
		["85447568220618"] = { -- Mosquito Attack (Hit @0.433s)
			{ at = 0.433, marker = "Hit", scaleMode = "melee", geo = { shape = "cone", range = 5, angle = 145, offset = 0 } },
		},
		["129930549395098"] = { -- Mosquito Skill1 (Drain Hit @0.367s)
			{ at = 0.367, marker = "Hit", scaleMode = "melee", geo = { shape = "cone", range = 4, angle = 145, offset = 0 } },
		},
		["126235438545124"] = { -- Mosquito Skill2 (Swarm circle|9|1.22|6, Hit @1.233s)
			{ at = 1.233, marker = "Swarm", scaleMode = "tele", geo = { shape = "circle", range = 9, offset = 6 } },
		},
		-- Raccoon
		["117563391750667"] = { -- Raccoon Attack (3-hit flurry @0.233 / 0.333 / 0.50s; skips Claw VFX)
			{ at = 0.233, marker = "Hit", scaleMode = "melee", geo = { shape = "cone", range = 3, angle = 145, offset = 0 } },
			{ at = 0.333, marker = "Hit", scaleMode = "melee", geo = { shape = "cone", range = 3, angle = 145, offset = 0 } },
			{ at = 0.50, marker = "Hit", scaleMode = "melee", geo = { shape = "cone", range = 3, angle = 145, offset = 0 } },
		},
		["140547260507641"] = { -- Raccoon Skill1 (Snatch & Dash Hit @0.367s)
			{ at = 0.367, marker = "Hit", scaleMode = "melee", geo = { shape = "cone", range = 3, angle = 145, offset = 0 } },
		},
		["83148668482075"] = { -- Raccoon Skill2 (Trash Lob circle|5|1.25|18 -> lands @1.25s)
			{ at = 1.25, marker = "LobImpact", scaleMode = "tele", geo = { shape = "circle", range = 5, offset = 18 } },
		},
		-- Scorpion [markerless]
		["100205367322403"] = { -- Scorpion Focus Strike (PowerClashData T=0.80s)
			{ at = 0.80, marker = "FocusStrike", scaleMode = "world", geo = { shape = "cone", range = 11, angle = 120, offset = 0 } },
		},
		["95385483185868"] = { -- Scorpion Intense Jab Hit (len 1.75s, 2-hit)
			{ at = 0.65, marker = "Jab1", scaleMode = "world", geo = { shape = "cone", range = 11, angle = 110, offset = 0 } },
			{ at = 1.15, marker = "Jab2", scaleMode = "world", geo = { shape = "cone", range = 11, angle = 110, offset = 0 } },
		},
		["78184189250204"] = { -- Scorpion Intense Jab Miss (len 1.333s)
			{ at = 0.55, marker = "Jab", scaleMode = "world", geo = { shape = "cone", range = 10, angle = 100, offset = 0 } },
		},
		-- Slime
		["87098378973395"] = { -- Slime Attack (Hit @0.60s)
			{ at = 0.60, marker = "Hit", scaleMode = "melee", geo = { shape = "cone", range = 4, angle = 145, offset = 0 } },
		},
		["93230508419957"] = { -- Slime Skill1 (Acid Spray cone|14|40 @0.733s)
			{ at = 0.733, marker = "Spray", scaleMode = "tele", geo = { shape = "cone", range = 14, angle = 40, offset = 0 } },
		},
		["75318175228497"] = { -- Slime Skill2 (Acid Slam circle|10 @1.333s)
			{ at = 1.333, marker = "Slam", scaleMode = "tele", geo = { shape = "circle", range = 10, offset = 0 } },
		},
		-- Spider
		["132613305209133"] = { -- Spider Attack (Hit @0.467s)
			{ at = 0.467, marker = "Hit", scaleMode = "melee", geo = { shape = "cone", range = 5, angle = 145, offset = 0 } },
		},
		["95232390846600"] = { -- Spider Skill1 (Web Spit lane|16|4 @0.567s)
			{ at = 0.567, marker = "Throw", scaleMode = "tele", projSpeed = 85, geo = { shape = "lane", range = 16, width = 4, offset = 0 } },
		},
		["117071773092017"] = { -- Spider Skill2 (Leap circle|5|0.95|8, Charge 0.533..0.933, Hit @0.967s)
			{ at = 0.967, marker = "Hit", scaleMode = "tele", chargeStart = 0.533, chargeEnd = 0.933, geo = { shape = "circle", range = 5, offset = 8 } },
		},
		-- Tiger
		["74894141762070"] = { -- Tiger Attack (Hit @0.40s; skips Claw @0.367s)
			{ at = 0.40, marker = "Hit", scaleMode = "melee", geo = { shape = "cone", range = 7, angle = 145, offset = 0 } },
		},
		["131404942428631"] = { -- Tiger Skill1 (Pounce Lane 14x7, Charge 1.133..1.50, Hit @1.60s)
			{ at = 1.60, marker = "Hit", scaleMode = "tele", geo = { shape = "lane", range = 14, width = 7, offset = -3 } },
		},
		["137912617860799"] = { -- Tiger Skill2 (3-hit claw combo @0.867 / 1.167 / 1.467s; skips Roar/Claw)
			{ at = 0.867, marker = "Hit", scaleMode = "melee", geo = { shape = "cone", range = 7, angle = 145, offset = 0 } },
			{ at = 1.167, marker = "Hit", scaleMode = "melee", geo = { shape = "cone", range = 7, angle = 145, offset = 0 } },
			{ at = 1.467, marker = "Hit", scaleMode = "melee", geo = { shape = "cone", range = 7, angle = 145, offset = 0 } },
		},
		-- Wolf
		["109110812735246"] = { -- Wolf Attack (Hit @0.40s; skips Claw @0.367s)
			{ at = 0.40, marker = "Hit", scaleMode = "melee", geo = { shape = "cone", range = 6, angle = 145, offset = 0 } },
		},
		["126842089855428"] = { -- Wolf Skill1 (Lunge Lane 14x7, Charge 0.967..1.30, Hit @1.367s)
			{ at = 1.367, marker = "Hit", scaleMode = "tele", geo = { shape = "lane", range = 14, width = 7, offset = -3 } },
		},
		["104780478840604"] = { -- Wolf Skill2 (Double Lunge Lane 26x6, Charge 0.60..1.467, Hits @1.00 / 1.233s)
			{ at = 1.00, marker = "Hit", scaleMode = "tele", geo = { shape = "lane", range = 26, width = 6, offset = -3 } },
			{ at = 1.233, marker = "Hit", scaleMode = "tele", geo = { shape = "lane", range = 26, width = 6, offset = -3 } },
		},
	}
	-- Backwards-compatible alias referencing the unified mob & boss timing database
	PE.BOSS_TIMING_OVERRIDES = PE.MOB_ANIM_DB
	-- Static verified weapon & skill timing tables (populated by verified IDs or promoted from live catalog)
	PE.WEAPON_ANIM_DB = {}
	PE.SKILL_ANIM_DB = {}

	-- Verified weapon & skill name profiles (matched against Assets.Animations.Weapons, Assets.Animations.Skills,
	-- EldforgeAddons.SkillAnimations*, EldforgeAddons.SkillAnims, and runtime track names).
	PE.WEAPON_NAME_PROFILES = {
		["melee.1"] = { atFracs = { 0.36 }, marker = "Slash", geo = { shape = "cone", range = 8.5, angle = 135, offset = 0 } },
		["melee.2"] = { atFracs = { 0.38 }, marker = "Slash", geo = { shape = "cone", range = 8.5, angle = 135, offset = 0 } },
		["melee.3"] = { atFracs = { 0.40 }, marker = "Slash", geo = { shape = "cone", range = 9.0, angle = 140, offset = 0 } },
		["melee.4"] = { atFracs = { 0.44 }, marker = "Slash", geo = { shape = "cone", range = 9.5, angle = 145, offset = 0 } },
		["aerial_attack"] = { atFracs = { 0.46 }, marker = "Slam", geo = { shape = "circle", range = 10, offset = 2 } },
		["critical_attack"] = { atFracs = { 0.50 }, marker = "Critical", actionType = "Dodge", forceDodge = true, breakBlock = true, unblockable = true, geo = { shape = "cone", range = 11, angle = 145, offset = 0 } },
		["cleave.strike"] = { atFracs = { 0.45 }, marker = "Cleave", geo = { shape = "cone", range = 12, angle = 160, offset = 0 } },
		["threefold_slash"] = { atFracs = { 0.24, 0.50, 0.76 }, marker = "Slash", multiHit = true, geo = { shape = "cone", range = 10, angle = 145, offset = 0 } },
		["counter.strike"] = { atFracs = { 0.32 }, marker = "Counter", geo = { shape = "cone", range = 10, angle = 135, offset = 0 } },
		["leap_smash"] = { atFracs = { 0.54 }, marker = "Slam", actionType = "Dodge", forceDodge = true, unblockable = true, geo = { shape = "circle", range = 13, offset = 4 } },
		["tornado"] = { atFracs = { 0.25, 0.50, 0.75 }, marker = "Spin", multiHit = true, geo = { shape = "circle", range = 12, offset = 0 } },
		["fatal_slash"] = { atFracs = { 0.48 }, marker = "Slash", geo = { shape = "cone", range = 13, angle = 150, offset = 0 } },
		["fire"] = { atFracs = { 0.34 }, marker = "Fire", isProjectile = true, projSpeed = 120, geo = { shape = "lane", range = 38, width = 5, offset = 0 } },
		["strongshoot"] = { atFracs = { 0.40 }, marker = "Shoot", isProjectile = true, projSpeed = 130, geo = { shape = "lane", range = 42, width = 5.5, offset = 0 } },
		["rain_of_arrows"] = { atFracs = { 0.58 }, marker = "Rain", isProjectile = true, geo = { shape = "circle", range = 12, offset = 18 } },
		["arrow_barrage"] = { atFracs = { 0.28, 0.54, 0.78 }, marker = "Barrage", multiHit = true, isProjectile = true, projSpeed = 105, geo = { shape = "lane", range = 34, width = 6, offset = 0 } },
		["arrow_burst"] = { atFracs = { 0.32, 0.56 }, marker = "Burst", multiHit = true, isProjectile = true, projSpeed = 110, geo = { shape = "cone", range = 30, angle = 55, offset = 0 } },
		["plasma_beam"] = { atFracs = { 0.42 }, marker = "Beam", actionType = "Dodge", forceDodge = true, unblockable = true, isProjectile = true, geo = { shape = "lane", range = 38, width = 7, offset = 0 } },
	}

	-- Ordered keyword patterns for EldforgeAddons.SkillAnims, SkillAnimations, and unseen mob/boss moves
	PE.SKILL_NAME_PROFILES = {
		{ words = { "barrage", "flurry", "threefold", "rapid", "combo", "gatling", "multi" }, atFracs = { 0.26, 0.52, 0.76 }, marker = "Barrage", multiHit = true, geo = { shape = "cone", range = 11, angle = 140, offset = 0 } },
		{ words = { "tornado", "whirl", "cyclone", "vortex", "spin" }, atFracs = { 0.25, 0.50, 0.75 }, marker = "Spin", multiHit = true, geo = { shape = "circle", range = 13, offset = 0 } },
		{ words = { "grab", "clamp", "choke", "execute", "purge", "unblockable", "critical" }, atFracs = { 0.50 }, marker = "Grab", actionType = "Dodge", forceDodge = true, breakBlock = true, unblockable = true, geo = { shape = "cone", range = 12, angle = 120, offset = 0 } },
		{ words = { "beam", "laser", "plasma", "ray" }, atFracs = { 0.44 }, marker = "Beam", actionType = "Dodge", forceDodge = true, unblockable = true, isProjectile = true, geo = { shape = "lane", range = 36, width = 7, offset = 0 } },
		{ words = { "rain", "meteor", "volley", "lob", "bomb" }, atFracs = { 0.56 }, marker = "Rain", isProjectile = true, geo = { shape = "circle", range = 11, offset = 16 } },
		{ words = { "shot", "shoot", "gun", "arrow", "bolt", "throw", "toss", "spit", "orb", "shuriken", "dagger", "fireball", "projectile" }, atFracs = { 0.38 }, marker = "Throw", isProjectile = true, projSpeed = 100, geo = { shape = "lane", range = 32, width = 5.5, offset = 0 } },
		{ words = { "roar", "howl", "scream", "shout", "shockwave", "quake" }, atFracs = { 0.48 }, marker = "Roar", bossForceDodge = true, geo = { shape = "circle", range = 18, offset = 0 } },
		{ words = { "stomp", "slam", "smash", "crush", "impact", "eruption", "void_rise", "pillar", "nova" }, atFracs = { 0.52 }, marker = "Slam", bossForceDodge = true, geo = { shape = "circle", range = 14, offset = 2 } },
		{ words = { "sweep", "ring", "pulse", "wall_sweep" }, atFracs = { 0.46 }, marker = "Sweep", geo = { shape = "circle", range = 15, offset = 0 } },
		{ words = { "charge", "bash", "dash", "lunge", "rush", "thrust", "pierce", "lance", "stampede", "pounce", "dive" }, atFracs = { 0.44 }, marker = "Lunge", geo = { shape = "lane", range = 18, width = 7, offset = -2 } },
		{ words = { "breath", "spray", "flame", "frost", "gust", "blast" }, atFracs = { 0.48 }, marker = "Breath", geo = { shape = "cone", range = 20, angle = 75, offset = 0 } },
		{ words = { "cleave", "slash", "backstab", "stab", "strike", "cut", "slice", "punch", "kick", "claw", "bite", "swipe", "uppercut", "shatter", "jab", "headbutt" }, atFracs = { 0.40 }, marker = "Slash", geo = { shape = "cone", range = 10, angle = 140, offset = 0 } },
	}

	local PROJECTILE_MARKERS = {
		Throw = true,
		Shoot = true,
		Fire = true,
		LobImpact = true,
		Rain = true,
		FlySpit = true,
		Projectile = true,
		Beam = true,
		TossRelease = true,
	}

	local function prettifyLabel(raw)
		local s = tostring(raw or "Attack")
		s = s:gsub("[_%.]+", " ")
		s = s:gsub("(%l)(%u)", "%1 %2")
		s = s:gsub("%s+", " "):gsub("^%s+", ""):gsub("%s+$", "")
		return s ~= "" and s or "Attack"
	end

	local function cloneGeo(geo)
		if type(geo) ~= "table" then
			return { shape = "cone", range = 10, angle = 140, offset = 0 }
		end
		return {
			shape = geo.shape or "cone",
			range = geo.range or 10,
			angle = geo.angle,
			width = geo.width,
			offset = geo.offset or 0,
			height = geo.height,
		}
	end

	local function normalizeHitList(list, category)
		if type(list) ~= "table" then
			return
		end
		local total = #list
		local cc = PE.COMBAT_CONSTANTS
		for i, h in ipairs(list) do
			local unblockable = h.unblockable == true or h.forceDodge == true or h.breakBlock == true or h.actionType == "Dodge"
			if unblockable then
				h.unblockable = true
				h.forceDodge = true
				h.actionType = "Dodge"
				if h.parryable == nil then
					h.parryable = false
				end
			else
				h.unblockable = false
				h.forceDodge = false
				h.actionType = h.actionType or "Block"
				if h.parryable == nil then
					h.parryable = true
				end
			end
			if h.breakBlock == nil then
				h.breakBlock = false
			end
			if h.isProjectile == nil then
				h.isProjectile = (h.projSpeed ~= nil) or (PROJECTILE_MARKERS[h.marker] == true)
			end
			if h.multiHit == nil then
				h.multiHit = total > 1
			end
			h.hitIndex = i
			h.hitTotal = total
			if h.hitWindow == nil then
				if unblockable then
					h.hitWindow = cc.PERFECT_DODGE_INTERVAL
				elseif category == "Mobs" then
					h.hitWindow = cc.MOB_PARRY_INTERVAL
				else
					h.hitWindow = cc.PERFECT_BLOCK_INTERVAL
				end
			end
			if not h.label then
				h.label = prettifyLabel(h.castKey or h.marker or "Attack")
			end
		end
	end

	local function recountVerifiedDb()
		local dbN = 0
		for _, list in pairs(PE.MOB_ANIM_DB) do
			normalizeHitList(list, "Mobs")
			dbN = dbN + 1
		end
		for _, list in pairs(PE.WEAPON_ANIM_DB) do
			normalizeHitList(list, "Weapons")
			dbN = dbN + 1
		end
		for _, list in pairs(PE.SKILL_ANIM_DB) do
			normalizeHitList(list, "Skill")
			dbN = dbN + 1
		end
		PE.verifiedDbCount = dbN
	end
	recountVerifiedDb()

	local function safeAttr(inst, key)
		if not inst then
			return nil
		end
		if type(inst.GetAttribute) == "function" then
			local ok, val = pcall(inst.GetAttribute, inst, key)
			if ok then
				return val
			end
		end
		if type(inst) == "table" and type(inst.attributes) == "table" then
			return inst.attributes[key]
		end
		return nil
	end

	local function safeIsPlayer(actor)
		if not actor or not Players or type(Players.GetPlayerFromCharacter) ~= "function" then
			return false
		end
		local ok, plr = pcall(Players.GetPlayerFromCharacter, Players, actor)
		return ok and plr ~= nil
	end

	local function selectCastKeyHits(list, actor)
		if not list or #list == 0 then
			return nil
		end
		local ck = safeAttr(actor, "MobCastKey")
		if ck then
			local matched = {}
			for _, h in ipairs(list) do
				if h.castKey and h.castKey == ck then
					matched[#matched + 1] = h
				end
			end
			if #matched > 0 then
				return matched
			end
		end
		local fallback = {}
		for _, h in ipairs(list) do
			if not h.castKey then
				fallback[#fallback + 1] = h
			end
		end
		return #fallback > 0 and fallback or { list[1] }
	end

	function PE.getBossOverrideHits(animId, actor)
		local id = PE.extractAnimDigits(animId) or animId
		local list = PE.MOB_ANIM_DB[id] or PE.WEAPON_ANIM_DB[id] or PE.SKILL_ANIM_DB[id]
		return selectCastKeyHits(list, actor)
	end
	PE.getAnimTimingHits = PE.getBossOverrideHits

	local function isBossActor(actor, ownerName)
		if actor then
			if safeAttr(actor, "AddonBoss") == true or safeAttr(actor, "Boss") == true or safeAttr(actor, "IsBoss") == true then
				return true
			end
			local sz = safeAttr(actor, "SizeScale")
			if type(sz) == "number" and sz >= 1.55 then
				return true
			end
		end
		local lower = tostring(ownerName or (actor and actor.Name) or ""):lower()
		if
			lower:find("boss", 1, true)
			or lower:find("titan", 1, true)
			or lower:find("king", 1, true)
			or lower:find("dragon", 1, true)
			or lower:find("werebear", 1, true)
			or lower:find("bloodmother", 1, true)
			or lower:find("shellbreaker", 1, true)
			or lower:find("greyhowl", 1, true)
			or lower:find("colossus", 1, true)
			or lower:find("hydra", 1, true)
			or lower:find("golem", 1, true)
		then
			return true
		end
		return false
	end

	local function matchNameProfile(name, castKey)
		local lower = tostring(name or ""):lower()
		local ckLower = tostring(castKey or ""):lower()
		local direct = PE.WEAPON_NAME_PROFILES[lower] or (ckLower ~= "" and PE.WEAPON_NAME_PROFILES[ckLower])
		if direct then
			return direct, true
		end
		for key, prof in pairs(PE.WEAPON_NAME_PROFILES) do
			if lower:find(key, 1, true) or (ckLower ~= "" and ckLower:find(key, 1, true)) then
				return prof, true
			end
		end
		local combined = ckLower ~= "" and (lower .. " " .. ckLower) or lower
		for _, prof in ipairs(PE.SKILL_NAME_PROFILES) do
			for _, w in ipairs(prof.words) do
				if combined:find(w, 1, true) then
					return prof, true
				end
			end
		end
		return nil, false
	end

	function PE.classifyHeuristicAnim(id, name, ownerName, category, track, actor)
		local castKey = safeAttr(actor, "MobCastKey")
		local isBoss = isBossActor(actor, ownerName)
		local isPlr = safeIsPlayer(actor)
		local cat = category or (isPlr and "Weapons" or "Mobs")
		local len = nil
		if track then
			local ok, l = pcall(function()
				return track.Length
			end)
			if ok and type(l) == "number" and l > 0.08 then
				len = l
			end
		end
		if not len then
			local clip = PE.clips[id]
			if clip and type(clip.length) == "number" and clip.length > 0.08 then
				len = clip.length
			end
		end
		if not len then
			local entry = PE.animDb[id]
			if entry and type(entry.trackLength) == "number" and entry.trackLength > 0.08 then
				len = entry.trackLength
			end
		end
		if not len then
			len = isBoss and 1.15 or (cat == "Mobs" and 0.85 or 0.60)
		end

		local prof, matched = matchNameProfile(name, castKey)
		local fracs = (prof and prof.atFracs) or { isBoss and 0.48 or (cat == "Mobs" and 0.45 or 0.42) }
		local geo = cloneGeo(prof and prof.geo or nil)
		if not matched then
			if isBoss then
				geo = { shape = "cone", range = 16, angle = 145, offset = 0 }
			elseif cat == "Mobs" then
				geo = { shape = "cone", range = 8.5, angle = 145, offset = 0 }
			else
				geo = { shape = "cone", range = 10, angle = 140, offset = 0 }
			end
		elseif isBoss and geo.range and geo.range < 14 then
			geo.range = math.max(geo.range, 14)
		end

		local forceDodge = (prof and prof.forceDodge == true) or (isBoss and prof and prof.bossForceDodge == true) or false
		local breakBlock = (prof and prof.breakBlock == true) or false
		local unblockable = (prof and prof.unblockable == true) or forceDodge or breakBlock
		local scaleMode = isBoss and "world" or (cat == "Mobs" and (geo.shape == "cone" and "melee" or "tele") or "world")
		local label = prettifyLabel(castKey or name or (prof and prof.marker) or "Attack")
		local minAt = cat == "Mobs" and 0.20 or 0.14
		local maxAt = isBoss and 3.50 or 2.20

		local hits = {}
		for idx, frac in ipairs(fracs) do
			local at = math.clamp(len * frac, minAt, maxAt)
			hits[idx] = {
				at = at,
				marker = (prof and prof.marker) or "Hit",
				label = label,
				actionType = unblockable and "Dodge" or "Block",
				forceDodge = forceDodge,
				breakBlock = breakBlock,
				unblockable = unblockable,
				parryable = not unblockable,
				multiHit = #fracs > 1 or (prof and prof.multiHit == true) or false,
				isProjectile = prof and prof.isProjectile == true or false,
				projSpeed = prof and prof.projSpeed or nil,
				scaleMode = scaleMode,
				geo = cloneGeo(geo),
				isHeuristic = true,
			}
		end
		normalizeHitList(hits, cat)
		return hits, matched
	end

	function PE.resolveAnim(animId, track, actor)
		local rawId = animId
		if (not rawId or rawId == "") and track and track.Animation then
			rawId = track.Animation.AnimationId
		end
		local id = PE.extractAnimDigits(rawId)
		if not id or id == "0" then
			return {
				id = nil,
				name = "Unknown",
				owner = "Unknown",
				category = "Unknown",
				hits = {},
				timingSource = "INVALID",
				isPassive = false,
				isNonStrike = true,
				isHeuristic = false,
				confidence = 0,
			}
		end
		if PE.NON_STRIKE_IDS and PE.NON_STRIKE_IDS[id] then
			return {
				id = id,
				name = (PE.animDb[id] and PE.animDb[id].name) or "Utility",
				owner = (PE.animDb[id] and PE.animDb[id].owner) or "Mob",
				category = "Mobs",
				hits = {},
				timingSource = "NON_STRIKE",
				isPassive = false,
				isNonStrike = true,
				isHeuristic = false,
				confidence = 1.0,
			}
		end

		local entry = PE.animDb[id]
		local trackName = track and tostring(track.Name or "") or ""
		local animName = (track and track.Animation) and tostring(track.Animation.Name or "") or ""
		local castKey = safeAttr(actor, "MobCastKey")
		local actorOwner = safeAttr(actor, "MobType")
			or safeAttr(actor, "NPCType")
			or (actor and actor.Name)
			or (entry and entry.owner)
			or "Unknown"
		local isPlr = safeIsPlayer(actor)
		local resolvedName = (entry and entry.name)
			or ((trackName ~= "" and trackName ~= "Animation") and trackName)
			or ((animName ~= "" and animName ~= "Animation") and animName)
			or castKey
			or "Attack"
		local category = (entry and entry.category) or (isPlr and "Weapons" or "Mobs")

		-- 1. Verified static DB (MOB_ANIM_DB / WEAPON_ANIM_DB / SKILL_ANIM_DB)
		local verifiedHits = PE.getAnimTimingHits(id, actor)
		if verifiedHits and #verifiedHits > 0 then
			return {
				id = id,
				name = resolvedName,
				owner = actorOwner,
				category = category,
				hits = verifiedHits,
				timingSource = "VERIFIED_DB",
				isPassive = false,
				isNonStrike = false,
				isHeuristic = false,
				confidence = 1.0,
			}
		end

		-- 2. Passive check (ID or name)
		if PE.passiveIds[id] or (not entry and (passive(trackName) or passive(animName))) then
			PE.passiveIds[id] = true
			return {
				id = id,
				name = resolvedName,
				owner = actorOwner,
				category = category,
				hits = {},
				timingSource = "PASSIVE",
				isPassive = true,
				isNonStrike = false,
				isHeuristic = false,
				confidence = 0.95,
			}
		end

		-- 3. Auto-register unseen anim into runtime catalog & queue clip marker fetch
		if not entry then
			entry = PE.registerDynamicAnim(id, resolvedName, actorOwner, category, track)
		elseif not PE.clips[id] and not PE.loading[id] then
			PE.requestClip(id)
		end

		-- 4. Loaded KeyframeSequence clip markers
		local clip = PE.clips[id]
		if clip and type(clip.hits) == "table" and #clip.hits > 0 then
			local prof = matchNameProfile(resolvedName, castKey)
			local isBoss = isBossActor(actor, actorOwner)
			local enriched = {}
			for i, ch in ipairs(clip.hits) do
				local forceDodge = (ch.forceDodge == true) or (prof and prof.forceDodge == true) or (isBoss and prof and prof.bossForceDodge == true) or false
				local unblockable = (ch.unblockable == true) or forceDodge or (ch.breakBlock == true)
				enriched[i] = {
					at = ch.at,
					marker = ch.marker,
					value = ch.value,
					telegraph = ch.telegraph,
					chargeStart = ch.chargeStart,
					chargeEnd = ch.chargeEnd,
					label = prettifyLabel(castKey or ch.marker or resolvedName),
					actionType = unblockable and "Dodge" or (ch.actionType or "Block"),
					forceDodge = forceDodge,
					breakBlock = ch.breakBlock == true or (prof and prof.breakBlock == true) or false,
					unblockable = unblockable,
					parryable = not unblockable,
					isProjectile = ch.isProjectile or (PROJECTILE_MARKERS[ch.marker] == true) or (prof and prof.isProjectile == true) or false,
					projSpeed = ch.projSpeed or (prof and prof.projSpeed) or nil,
					scaleMode = ch.scaleMode or (isBoss and "world" or (category == "Mobs" and "tele" or "world")),
					geo = ch.geo and cloneGeo(ch.geo) or (prof and cloneGeo(prof.geo) or nil),
				}
			end
			normalizeHitList(enriched, category)
			return {
				id = id,
				name = resolvedName,
				owner = actorOwner,
				category = category,
				hits = enriched,
				timingSource = "CLIP_MARKERS",
				isPassive = false,
				isNonStrike = false,
				isHeuristic = false,
				confidence = 0.90,
			}
		end

		-- 5. Empirically learned timing median
		local learnedAt = PE.getLearnedMedian(actorOwner, castKey, id)
		if learnedAt then
			local heurHits = PE.classifyHeuristicAnim(id, resolvedName, actorOwner, category, track, actor)
			local base = heurHits[1] or {}
			base.at = learnedAt
			base.isHeuristic = false
			local list = { base }
			normalizeHitList(list, category)
			return {
				id = id,
				name = resolvedName,
				owner = actorOwner,
				category = category,
				hits = list,
				timingSource = "EMPIRICAL_LEARNED",
				isPassive = false,
				isNonStrike = false,
				isHeuristic = false,
				confidence = 0.85,
			}
		end

		-- 6. Smart heuristic fallback (never silently drops unseen mob/boss/weapon/skill attacks)
		local heurHits, matched = PE.classifyHeuristicAnim(id, resolvedName, actorOwner, category, track, actor)
		return {
			id = id,
			name = resolvedName,
			owner = actorOwner,
			category = category,
			hits = heurHits,
			timingSource = "HEURISTIC",
			isPassive = false,
			isNonStrike = false,
			isHeuristic = true,
			confidence = matched and 0.65 or 0.45,
		}
	end

	function PE.resolveAnimHits(animId, actor, track)
		local res = PE.resolveAnim(animId, track, actor)
		return res.hits, res
	end

	function PE.extractClipHits(markers)
		if type(markers) ~= "table" or #markers == 0 then
			return {}
		end
		local telegraph, hasPrimary, hasSlamOrHit, hasThrowOrRain, hasRain = nil, false, false, false, false
		local chargeStart, chargeEnd = nil, nil
		for _, m in ipairs(markers) do
			if m.name == "Telegraph" then
				telegraph = m
			elseif m.name == "ChargeStart" then
				chargeStart = chargeStart or m.at
			elseif m.name == "ChargeEnd" then
				chargeEnd = m.at
			elseif PE.STRIKE_MARKERS[m.name] and not PE.SECONDARY_VFX_MARKERS[m.name] then
				local val = tostring(m.value or "")
				if m.name == "Throw" or m.name == "Rain" then
					hasThrowOrRain = true
					if m.name == "Rain" then
						hasRain = true
					end
				end
				local okMarker = true
				if m.name == "SbFx" then
					okMarker = PE.SBFX_STRIKE_VALUES[val] == true
				elseif m.name == "Throw" and val:sub(-7) == "arrowup" then
					okMarker = false
				end
				if okMarker then
					hasPrimary = true
					if m.name == "Hit" or m.name == "Slam" or m.name == "Sweep" or m.name == "Spray" then
						hasSlamOrHit = true
					end
				end
			end
		end
		-- Lobbed circle projectiles (Telegraph circle + Throw/Rain without Hit/Slam): impact lands at telegraph.at + duration
		if telegraph and type(telegraph.value) == "string" and hasThrowOrRain and not hasSlamOrHit then
			local p = string.split(telegraph.value, "|")
			local dur = tonumber(p[3])
			if p[1] == "circle" and dur and dur > 0 then
				return {
					{
						at = (telegraph.at or 0) + dur,
						marker = hasRain and "Rain" or "LobImpact",
						value = telegraph.value,
						telegraph = telegraph.value,
						isProjectile = true,
					},
				}
			end
		end
		local hits = {}
		for _, m in ipairs(markers) do
			if PE.STRIKE_MARKERS[m.name] then
				local isSecondary = PE.SECONDARY_VFX_MARKERS[m.name] == true
				local val = tostring(m.value or "")
				local skip = (hasPrimary and isSecondary)
					or (m.name == "SbFx" and not PE.SBFX_STRIKE_VALUES[val])
					or (m.name == "Throw" and val:sub(-7) == "arrowup")
					or (m.name == "Drain" and hasSlamOrHit)
				if not skip then
					local previous = hits[#hits]
					if not previous or math.abs(previous.at - m.at) > 0.045 then
						hits[#hits + 1] = {
							at = m.at,
							marker = m.name,
							value = m.value,
							telegraph = telegraph and telegraph.value or nil,
							chargeStart = chargeStart,
							chargeEnd = chargeEnd,
							isProjectile = PROJECTILE_MARKERS[m.name] == true,
						}
					end
				end
			end
		end
		return hits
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
		if PE.clips[id] ~= nil or PE.loading[id] or PE.NON_STRIKE_IDS[id] then
			return
		end
		local lastFail = PE.clipFailAt[id]
		if lastFail and (os.clock() - lastFail) < 30 then
			return
		end
		PE.loading[id] = true
		task.spawn(function()
			local ok, result = pcall(function()
				local clip = game:GetService("AnimationClipProvider"):GetAnimationClipAsync("rbxassetid://" .. id)
				local markers = {}
				local maxTime = 0
				if clip:IsA("KeyframeSequence") then
					for _, key in ipairs(clip:GetKeyframes()) do
						if type(key.Time) == "number" and key.Time > maxTime then
							maxTime = key.Time
						end
						for _, marker in ipairs(key:GetMarkers()) do
							markers[#markers + 1] = { at = key.Time, name = marker.Name, value = marker.Value }
						end
					end
				end
				table.sort(markers, function(a, b)
					return a.at < b.at
				end)
				local hits = PE.extractClipHits(markers)
				return {
					markers = markers,
					hits = hits,
					length = maxTime > 0 and maxTime or nil,
					source = "CLIENT_CLIP_CUE_NOT_SERVER_DAMAGE",
				}
			end)
			PE.loading[id] = nil
			if not ClientCtx.isAliveEpoch() then
				return
			end
			if ok then
				PE.clipFailAt[id] = nil
				PE.clips[id] = result
				local entry = PE.animDb[id]
				if entry then
					entry.hits = result.hits
					entry.timingSource = #result.hits > 0 and "CLIP_MARKERS" or entry.timingSource
					if result.length and not entry.trackLength then
						entry.trackLength = result.length
					end
				end
			else
				PE.clipFailAt[id] = os.clock()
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
			if not isfolder("Fluffy") then
				makefolder("Fluffy")
			end
			if not isfolder("Fluffy/eldforge") then
				makefolder("Fluffy/eldforge")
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
	PE.loadCalibrations()
	task.spawn(function()
		if not ClientCtx.isAliveEpoch() then
			return
		end
		PE.buildAnimCatalog()
		PE.pushLog(
			"INIT",
			"Engine",
			"Eldforge Anim Catalog",
			{
				note = string.format(
					"%d catalog anims, %d verified DB entries; dynamic resolver ready",
					PE.catalogCount,
					PE.verifiedDbCount
				),
			}
		)
	end)
	ClientCtx.regCleanup(function()
		PE.flushCalibrations(true)
	end)
end

-- 04 TIMING RUNTIME, PROJECTILE TTC, 3D HITBOX ENGINE & LIVE NOTIFICATIONS
-- Smart ping-compensated Auto Parry runtime for Eldforge.
do
	local S, PE = ClientCtx.S, ClientCtx.PE
	local isAliveEpoch, regConn, regCleanup, spawnLoop =
		ClientCtx.isAliveEpoch, ClientCtx.regConn, ClientCtx.regCleanup, ClientCtx.spawnLoop
	local getChar, getHRP, getHum, getModelPos, isLocalAlive =
		ClientCtx.getChar, ClientCtx.getHRP, ClientCtx.getHum, ClientCtx.getModelPos, ClientCtx.isLocalAlive
	local getEvents, getAddonRemote = ClientCtx.getEvents, ClientCtx.getAddonRemote
	local notify = ClientCtx.notify

	-- Safe defaults for new S.parry options (allows UI wiring independently)
	if S.parry.notifyResponse == nil then
		S.parry.notifyResponse = true
	end
	if S.parry.projectileParry == nil then
		S.parry.projectileParry = true
	end
	if S.parry.hitboxShowLabels == nil then
		S.parry.hitboxShowLabels = true
	end

	-- Verified Eldforge Configs.BASECOMBAT constants (PlaceVersion 8233)
	local PERFECT_BLOCK_WINDOW = 0.15
	local PERFECT_DODGE_WINDOW = 0.20
	local MOB_PARRY_INTERVAL = 0.30
	local MOB_PARRY_CHAIN_INTERVAL = 0.70

	local tracks, models, folders = {}, {}, {}
	local projTrackers, projFolders = {}, {}
	local lastPress, nextDefense, blockUID, blockChar = 0, 0, nil, nil
	local lastDashAt, lastPerfectBlockAt, lastPerfectBlockAttacker, blockSpiritActive = -10, -10, nil, false
	local releaseAt, manualF = 0, UserInputService:IsKeyDown(Enum.KeyCode.F)
	local faceTarget, faceUntil, faceHum, oldAutoRotate = nil, 0, nil, nil
	local healthConn
	local lastClashNotifyAt = -10

	-- ========================================================================
	-- LIVE AP RESPONSE NOTIFICATION ENGINE (THROTTLED, CLEAN, READABLE)
	-- ========================================================================
	local notifState = {
		lastAnyAt = -10,
		lastByKind = {},
		lastText = "",
		lastTextAt = -10,
	}

	local function cleanTargetName(attacker, fallback)
		if type(attacker) == "string" and attacker ~= "" then
			return attacker
		end
		if typeof(attacker) == "Instance" then
			local attr = attacker:GetAttribute("AddonBossName")
				or attacker:GetAttribute("MobType")
				or attacker:GetAttribute("NPCType")
				or attacker:GetAttribute("PlateName")
			if type(attr) == "string" and attr ~= "" then
				return attr
			end
			return (attacker.Name:gsub("_%d+$", ""))
		end
		return fallback or "Threat"
	end

	local function cleanMoveName(source, animName)
		local raw = tostring(source or animName or "Attack")
		-- Strip trailing actor prefix if present ("Goblin:Slash" -> "Slash")
		local colon = raw:match(":([^:]+)$")
		if colon and colon ~= "" and colon ~= "fb" and colon ~= "cal" then
			raw = colon
		else
			raw = raw:gsub(":fb$", ""):gsub(":cal$", "")
		end
		raw = raw:gsub("^AddonBoss:", ""):gsub("^BeastforgeTitan:", "")
		raw = raw:gsub("_", " "):gsub("%s+", " "):gsub("^%s+", ""):gsub("%s+$", "")
		return raw ~= "" and raw or "Attack"
	end

	local function formatNotifyMessage(kind, target, move, etaSec, detail)
		local tName = cleanTargetName(target, kind == "PROJECTILE" and "Projectile" or "Threat")
		local mName = cleanMoveName(move, nil)
		local etaStr = (type(etaSec) == "number" and etaSec >= 0 and etaSec < 10)
				and string.format("%.2fs", etaSec)
			or nil

		if kind == "PERFECT_PARRY" then
			return string.format("Perfect Parry! %s (%s)", tName, mName)
		elseif kind == "PERFECT_DODGE" then
			return string.format("Perfect Dodge! %s (%s)", tName, mName)
		elseif kind == "PROJ_PARRY" then
			return etaStr and string.format("Parried %s (Projectile · %s)", tName, etaStr)
				or string.format("Parried %s (Projectile)", tName)
		elseif kind == "PROJ_DODGE" then
			local tag = detail or "Projectile"
			return etaStr and string.format("Dodged %s (%s · %s)", tName, tag, etaStr)
				or string.format("Dodged %s (%s)", tName, tag)
		elseif kind == "DODGE" then
			if detail then
				return string.format("Dodged %s (%s · %s)", tName, mName, detail)
			end
			return etaStr and string.format("Dodged %s (%s · %s)", tName, mName, etaStr)
				or string.format("Dodged %s (%s)", tName, mName)
		elseif kind == "PARRY" then
			return etaStr and string.format("Parried %s (%s · %s)", tName, mName, etaStr)
				or string.format("Parried %s (%s)", tName, mName)
		elseif kind == "BLOCK" then
			return etaStr and string.format("Blocked %s (%s · %s)", tName, mName, etaStr)
				or string.format("Blocked %s (%s)", tName, mName)
		elseif kind == "CLASH" then
			return string.format("Auto Clash (%s)", mName)
		elseif kind == "QTE" then
			return string.format("Solved QTE (%s)", mName)
		end
		return string.format("%s: %s (%s)", tostring(kind), tName, mName)
	end

	local function notifyResponse(kind, target, move, etaSec, detail, dryRun)
		if not S.parry.enabled and kind ~= "CLASH" and kind ~= "QTE" then
			return false, "disabled"
		end
		if S.parry.notifyResponse == false then
			return false, "muted"
		end
		local now = os.clock()
		local isHighPrio = (kind == "PERFECT_PARRY" or kind == "PERFECT_DODGE" or kind == "CLASH" or kind == "QTE")
		local minGlobal = isHighPrio and 0.12 or 0.22
		local minSameKind = (kind == "CLASH") and 2.5 or (isHighPrio and 0.25 or 0.35)

		if (now - notifState.lastAnyAt) < minGlobal then
			return false, "global_throttle"
		end
		local lastK = notifState.lastByKind[kind] or -10
		if (now - lastK) < minSameKind then
			return false, "kind_throttle"
		end
		local msg = formatNotifyMessage(kind, target, move, etaSec, detail)
		if msg == notifState.lastText and (now - notifState.lastTextAt) < 0.75 then
			return false, "dedupe"
		end

		notifState.lastAnyAt = now
		notifState.lastByKind[kind] = now
		notifState.lastText = msg
		notifState.lastTextAt = now
		PE.lastActionText = msg

		if not dryRun and type(notify) == "function" then
			notify("Auto Parry", msg, isHighPrio and 2.2 or 1.8)
		end
		return true, msg
	end
	PE.notifyResponse = notifyResponse

	-- ========================================================================
	-- CORE HELPERS
	-- ========================================================================
	local function vec(v)
		return v and { x = v.X, y = v.Y, z = v.Z } or nil
	end

	local function root(model)
		if not model then
			return nil
		end
		if model:IsA("BasePart") then
			return model
		end
		return model:FindFirstChild("HumanoidRootPart")
			or model:FindFirstChild("RootPart", true)
			or model.PrimaryPart
			or model:FindFirstChildWhichIsA("BasePart")
	end

	local function owner(model)
		if not model then
			return "Unknown"
		end
		return model:GetAttribute("AddonBossName")
			or model:GetAttribute("MobType")
			or model:GetAttribute("NPCType")
			or model.Name
	end

	local function isFriendlyOrDead(model)
		if not model or not model.Parent then
			return true
		end
		if model.Name:sub(1, 8) == "Hurtbox_" then
			return true
		end
		if
			model:GetAttribute("Died") == true
			or model:GetAttribute("AddonBossDead") == true
			or model:GetAttribute("AddonHPDead") == true
			or model:GetAttribute("AddonTrialAlly") == true
			or model:GetAttribute("AddonTestAlly") == true
			or model:GetAttribute("AddonHPFriendly") == true
			or model:GetAttribute("PetOwner") ~= nil
			or model:GetAttribute("TameBy") ~= nil
		then
			return true
		end
		local aHp = model:GetAttribute("AddonHP")
		local aMax = model:GetAttribute("AddonMaxHP")
		if type(aHp) == "number" and type(aMax) == "number" and aMax > 0 and aHp <= 0 then
			return true
		end
		local hum = model:FindFirstChildOfClass("Humanoid")
		if hum and hum.Health <= 0 and not (type(aHp) == "number" and aHp > 0) then
			return true
		end
		return false
	end

	local function allowed(model)
		if not model or not model.Parent or model == getChar() then
			return false
		end
		if isFriendlyOrDead(model) then
			return false
		end
		local player = Players:GetPlayerFromCharacter(model)
		if player then
			return not S.parry.ignorePlayers
		end
		if S.parry.ignoreMobs then
			return false
		end
		if
			model:GetAttribute("NPC") == true
			or model:GetAttribute("AddonBoss") == true
			or model:GetAttribute("MobBoss") == true
			or model:GetAttribute("SideBoss") == true
			or model:GetAttribute("QuestBoss") == true
			or model.Name == "BeastforgeTitan"
		then
			return true
		end
		local mobsFolder = Workspace:FindFirstChild("Mobs")
		if mobsFolder and model.Parent == mobsFolder then
			return true
		end
		local trialsFolder = Workspace:FindFirstChild("EldforgeAddonsTrials")
		if trialsFolder and model:IsDescendantOf(trialsFolder) and model:FindFirstChildOfClass("Humanoid") then
			return true
		end
		if CollectionService then
			local okT, isTagged = pcall(function()
				return CollectionService:HasTag(model, "AddonBoss") or CollectionService:HasTag(model, "WorldBossBar")
			end)
			if okT and isTagged then
				return true
			end
		end
		return false
	end

	local function ping()
		local ok, v = pcall(LocalPlayer.GetNetworkPing, LocalPlayer)
		local n = (ok and type(v) == "number" and v > 0) and math.clamp(v, 0, 0.35) or nil
		if not n then
			local rtt = type(ClientCtx.getPingSec) == "function" and ClientCtx.getPingSec() or 0.05
			n = math.clamp(rtt * 0.5, 0, 0.35)
		end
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

	local function hasUnblockableCue(actor)
		if not actor or typeof(actor) ~= "Instance" then
			return false
		end
		if
			actor:GetAttribute("Unblockable") == true
			or actor:GetAttribute("GuardBreak") == true
			or actor:GetAttribute("BreakBlock") == true
			or actor:GetAttribute("RedCue") == true
			or actor:GetAttribute("BossRedCue") == true
		then
			return true
		end
		return false
	end

	-- ========================================================================
	-- DEFENSE EXECUTION (BLOCK / PERFECT PARRY / SPIRIT BLOCK / DODGE)
	-- ========================================================================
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

	local function fireSpiritBlock(toggle)
		local addonIn = getAddonRemote("AddonInput")
		if not addonIn then
			return false
		end
		addonIn:FireServer("Spirit", "block", toggle == true, nil)
		return true
	end

	local function releaseBlock()
		if blockSpiritActive then
			if blockChar == getChar() then
				pcall(fireSpiritBlock, false)
			end
			blockSpiritActive = false
		end
		if blockUID then
			if blockChar == getChar() and not manualF then
				pcall(fireBlock, false, blockUID)
			end
			blockUID, blockChar = nil, nil
		end
		releaseFace()
	end

	local function canDashNow(char, now)
		if char and char:GetAttribute("PerfectDodgeDash") == true then
			return true
		end
		local rs = ReplicatedStorage
		local mods = rs and rs:FindFirstChild("Modules")
		local shared = mods and mods:FindFirstChild("Shared")
		local mgrs = shared and shared:FindFirstChild("Managers")
		local cdMod = mgrs and mgrs:FindFirstChild("Cooldown")
		if cdMod and type(require) == "function" then
			local ok, Cooldown = pcall(require, cdMod)
			if ok and type(Cooldown) == "table" and type(Cooldown.Has) == "function" then
				local okHas, onCd = pcall(Cooldown.Has, char, "Dash")
				if okHas and onCd == true then
					return false
				end
				if okHas and onCd == false then
					return true
				end
			end
		end
		return (now - lastDashAt) >= 1.95
	end

	local function computeDashCFrame(char, attacker, threatOrigin, threatDir)
		local myHrp = getHRP(char)
		if not myHrp then
			return CFrame.new()
		end
		-- For linear/projectile threats, dodge perpendicular to incoming trajectory
		if typeof(threatDir) == "Vector3" and threatDir.Magnitude > 0.05 then
			local perp = Vector3.new(-threatDir.Z, 0, threatDir.X)
			if perp.Magnitude > 0.05 then
				local ok, cf = pcall(CFrame.lookAt, myHrp.Position, myHrp.Position + perp.Unit)
				if ok and cf then
					return cf
				end
			end
		end
		local aPos = threatOrigin or (attacker and root(attacker) and root(attacker).Position)
		if aPos and myHrp.Position then
			local away = Vector3.new(myHrp.Position.X - aPos.X, 0, myHrp.Position.Z - aPos.Z)
			if away.Magnitude < 0.05 then
				local f = myHrp.CFrame and myHrp.CFrame.LookVector
				away = f and Vector3.new(-f.Z, 0, f.X) or Vector3.new(0, 0, 1)
			end
			if away.Magnitude >= 0.05 then
				local ok, cf = pcall(CFrame.lookAt, myHrp.Position, myHrp.Position + away.Unit)
				if ok and cf then
					return cf
				end
			end
		end
		return myHrp.CFrame
	end

	local function resolveBlockUID(char)
		local ok, tool = pcall(function()
			return require(ReplicatedStorage.Modules.Shared.Managers.ToolManager).getEquippedTool(LocalPlayer)
		end)
		if ok and type(tool) == "table" and tool.uid then
			return tool.uid, tool
		end
		if char then
			local eqW = char:GetAttribute("EqWeapon")
			if type(eqW) == "string" and eqW ~= "" then
				return eqW, nil
			end
			local eqC = char:GetAttribute("EqClass")
			if eqC == "Brawler" or char:GetAttribute("Brawler") == true then
				return "linen_handwraps", nil
			end
		end
		return nil, nil
	end

	local function face(model, untilAt)
		if not S.parry.faceAttacker or not model then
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

		local action = item.actionType or "Block"
		local isUnblockable = item.forceDodge == true
			or item.breakBlock == true
			or item.unblockable == true
			or item.parryable == false
			or action == "Dodge"
			or hasUnblockableCue(item.attacker)

		local blockDur = char:GetAttribute("BlockDurability")
		local lowDurability = type(blockDur) == "number" and blockDur <= 25
		local uid = nil
		local fsActive = char:GetAttribute("FS_Active") == true or char:GetAttribute("StandActive") == true

		-- Mode routing (unblockable threats always prefer Dodge across all modes)
		if S.parry.mode == "Dodge Only" then
			action = "Dodge"
		elseif isUnblockable then
			action = "Dodge"
		elseif S.parry.mode == "Block Then Dodge" then
			uid = resolveBlockUID(char)
			local alreadyBlockingOther = (blockUID ~= nil and item.hitAt > releaseAt)
				or (char:GetAttribute("Block") == true and not blockUID)
			if lowDurability or alreadyBlockingOther or (not uid and not fsActive) then
				if canDashNow(char, now) then
					action = "Dodge"
				end
			else
				action = "Block"
			end
		elseif S.parry.mode == "Smart (Cue+Evade)" then
			if lowDurability and canDashNow(char, now) then
				action = "Dodge"
			else
				uid = resolveBlockUID(char)
				if not uid and not fsActive and canDashNow(char, now) then
					action = "Dodge"
				else
					action = "Block"
				end
			end
		else
			-- "Block & Perfect": block parryable attacks, fall back to dodge if unarmed
			uid = resolveBlockUID(char)
			if not uid and not fsActive and canDashNow(char, now) then
				action = "Dodge"
			else
				action = "Block"
			end
		end

		local dashFallbackBlock = false
		if action == "Dodge" then
			if not canDashNow(char, now) then
				if S.parry.mode == "Dodge Only" then
					return false
				end
				-- Dash on cooldown: fall back to Block if armed/stand active instead of standing idle
				if not uid then
					uid = resolveBlockUID(char)
				end
				if uid or fsActive then
					action = "Block"
					dashFallbackBlock = true
				else
					return false
				end
			end
		end

		local etaLeft = math.max(0, (item.hitAt or now) - now)
		local targetLabel = item.isProjectile and (item.projName or "Projectile") or item.attacker
		local moveLabel = item.label or item.source or item.animName or "Attack"

		if action == "Dodge" then
			local ev = getEvents()
			if not ev or not ev.Server then
				return false
			end
			releaseBlock()
			local dashCF = computeDashCFrame(char, item.attacker, item.origin, item.isProjectile and item.direction or nil)
			local sent = pcall(function()
				ev.Server:Fire("CombatServer", "Dash", { dashCF })
			end)
			if not sent then
				return false
			end
			lastDashAt = now
			nextDefense = now + 0.34
			S.parry.parryingUntil = now + math.max(PERFECT_DODGE_WINDOW + 0.14, 0.34)
			PE.recordOutcome(item.animId, "DODGE")
			PE.pushLog(
				"DEF_DDG",
				targetLabel,
				moveLabel,
				{ animId = item.animId, hb = item.geometrySource, note = isUnblockable and "Unblockable Dash" or "Dash" }
			)
			notifyResponse(
				item.isProjectile and "PROJ_DODGE" or "DODGE",
				targetLabel,
				moveLabel,
				etaLeft,
				isUnblockable and "Unblockable" or nil
			)
		else
			if not uid then
				uid = resolveBlockUID(char)
			end
			if blockUID then
				-- Extend guard automatically for consecutive strikes inside server's 0.70s parry chain window
				local sameAttackerChain = item.attacker
					and lastPerfectBlockAttacker == item.attacker
					and (now - lastPerfectBlockAt) <= MOB_PARRY_CHAIN_INTERVAL
				if (sameAttackerChain or item.isMultiFollowup) and item.hitAt <= (lastPress + MOB_PARRY_CHAIN_INTERVAL + 0.04) then
					releaseAt = math.max(releaseAt, math.min(item.hitAt + 0.09, lastPress + MOB_PARRY_CHAIN_INTERVAL + 0.04))
					S.parry.parryingUntil = releaseAt
					notifyResponse(
						item.isProjectile and "PROJ_PARRY" or "PARRY",
						targetLabel,
						moveLabel,
						etaLeft
					)
					return true
				end
				-- Fresh guard covers impacts inside current hold without spamming
				if item.hitAt <= releaseAt then
					return true
				end
				return false
			end
			if char:GetAttribute("Block") == true then
				return false
			end
			local sent, result = false, false
			if uid then
				sent, result = pcall(fireBlock, true, uid)
			elseif fsActive then
				sent, result = pcall(fireSpiritBlock, true)
				if sent and result then
					blockSpiritActive = true
				end
			else
				return false
			end
			if not sent or not result then
				if (S.parry.mode == "Block Then Dodge" or S.parry.mode == "Smart (Cue+Evade)") and canDashNow(char, now) then
					local ev = getEvents()
					if ev and ev.Server then
						local dashCF = computeDashCFrame(char, item.attacker, item.origin, item.isProjectile and item.direction or nil)
						if pcall(function()
							ev.Server:Fire("CombatServer", "Dash", { dashCF })
						end) then
							lastDashAt = now
							nextDefense = now + 0.34
							S.parry.parryingUntil = now + 0.34
							PE.recordOutcome(item.animId, "DODGE")
							notifyResponse(item.isProjectile and "PROJ_DODGE" or "DODGE", targetLabel, moveLabel, etaLeft)
							return true
						end
					end
				end
				return false
			end
			blockUID, blockChar = uid or "__spirit__", char
			lastPress = now
			local holdSec = item.holdSec or math.clamp((S.parry.holdMs or 200) / 1000, 0.08, 0.38)
			releaseAt = now + math.clamp(holdSec, 0.08, 0.42)
			nextDefense = now + 0.14
			PE.recordOutcome(item.animId, "BLOCK")
			local c = item.attacker and coordinates(item.attacker) or {}
			c.animId, c.hb, c.note = item.animId, item.geometrySource, dashFallbackBlock and "Dash CD -> Block" or (item.isProjectile and "Projectile Parry" or "Eldforge Block")
			PE.pushLog("DEF_BLK", targetLabel, moveLabel, c)
			if item.attacker then
				face(item.attacker, releaseAt)
			end
			local isParryWindow = etaLeft <= (MOB_PARRY_INTERVAL + 0.05)
			notifyResponse(
				item.isProjectile and "PROJ_PARRY" or (isParryWindow and "PARRY" or "BLOCK"),
				targetLabel,
				moveLabel,
				etaLeft
			)
		end

		PE.lastDefendCtx = {
			at = now,
			attacker = item.attacker,
			targetLabel = targetLabel,
			moveLabel = moveLabel,
			animId = item.animId,
			source = item.source,
			impactAt = item.hitAt,
			isProjectile = item.isProjectile == true,
		}
		if action ~= "Dodge" then
			S.parry.parryingUntil = releaseAt
		end
		PE.capture("DEFENSE", {
			action = action,
			animId = item.animId,
			actor = cleanTargetName(targetLabel, "Unknown"),
			expectedImpact = item.hitAt,
			source = item.source,
			geometrySource = item.geometrySource,
			isProjectile = item.isProjectile == true,
		})
		return true
	end

	-- ========================================================================
	-- PRIORITY-DEDUPLICATED THREAT QUEUE + MULTI-HIT SCHEDULING
	-- ========================================================================
	local function enqueueThreat(spec)
		if not isAliveEpoch() or not S.parry.enabled then
			return nil
		end
		local now = os.clock()
		local attacker = spec.attacker
		local prio = spec.priority or 1

		-- Projectile dedupe by attackId
		if spec.isProjectile and spec.attackId then
			for i = #PE.pending, 1, -1 do
				local ex = PE.pending[i]
				if not ex.cancelled and ex.attackId == spec.attackId then
					ex.hitAt = spec.hitAt
					ex.origin = spec.origin
					ex.direction = spec.direction
					ex.geometry = spec.geometry or ex.geometry
					ex.impactPos = spec.impactPos
					ex.projSpeed = spec.projSpeed
					if spec.forceDodge then
						ex.forceDodge = true
						ex.actionType = "Dodge"
					end
					return ex
				end
			end
		elseif attacker then
			for i = #PE.pending, 1, -1 do
				local ex = PE.pending[i]
				if not ex.cancelled and ex.attacker == attacker and not ex.isProjectile then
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
								if ex.forceDodge or spec.forceDodge or spec.unblockable then
									ex.forceDodge = true
									ex.actionType = "Dodge"
								else
									ex.actionType = spec.actionType or ex.actionType
								end
								ex.source = spec.source or ex.source
								ex.label = spec.label or ex.label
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
							if ex.forceDodge or spec.forceDodge or spec.unblockable then
								ex.forceDodge = true
								ex.actionType = "Dodge"
							else
								ex.actionType = spec.actionType or ex.actionType
							end
							if spec.gtSnapshot then
								ex.gtSnapshot = spec.gtSnapshot
							end
							return ex
						elseif
							dt <= ((spec.fromTelegraph or ex.fromTelegraph) and 0.45 or 1.25)
							and not (spec.laneKey and ex.laneKey)
							and not (spec.fixedPos and ex.fixedPos)
						then
							if prio > (ex.priority or 1) then
								if not spec.hasGroundGeo and ex.animId then
									ex.hitAt = spec.hitAt
									if ex.forceDodge or spec.forceDodge or spec.unblockable then
										ex.forceDodge = true
										ex.actionType = "Dodge"
									elseif spec.fromTelegraph then
										ex.actionType = spec.actionType or ex.actionType
									elseif ex.actionType ~= "Dodge" then
										ex.actionType = spec.actionType or ex.actionType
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
								if ex.forceDodge then
									spec.forceDodge = true
									spec.actionType = "Dodge"
								end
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
		local forceDodge = spec.forceDodge == true or spec.unblockable == true or spec.breakBlock == true or spec.parryable == false
		local item = {
			id = PE.nextPendingId,
			attacker = attacker,
			attackId = spec.attackId,
			laneKey = spec.laneKey,
			lane = spec.lane,
			fixedPos = spec.fixedPos,
			animId = spec.animId,
			animName = spec.animName,
			label = spec.label,
			track = spec.track,
			hitFrac = spec.hitFrac,
			animStartedAt = spec.animStartedAt or now,
			fallbackSec = spec.fallbackSec or 0.35,
			hitAt = spec.hitAt or (now + (spec.fallbackSec or 0.35)),
			createdAt = now,
			actionType = forceDodge and "Dodge" or (spec.actionType or "Block"),
			forceDodge = forceDodge,
			unblockable = spec.unblockable == true,
			breakBlock = spec.breakBlock == true,
			parryable = spec.parryable ~= false,
			source = spec.source or "Unknown",
			priority = prio,
			isFallback = spec.isFallback == true,
			fromTelegraph = spec.fromTelegraph == true,
			isProjectile = spec.isProjectile == true,
			projectile = spec.projectile,
			projName = spec.projName,
			projSpeed = spec.projSpeed,
			impactPos = spec.impactPos,
			geometry = spec.geometry,
			geometrySource = spec.geometrySource,
			origin = spec.origin,
			direction = spec.direction,
			gtSnapshot = spec.gtSnapshot,
			holdUntil = spec.holdUntil,
			range = spec.range,
			width = spec.width,
			aoe = spec.aoe == true,
			requireFacing = spec.requireFacing ~= false,
			holdSec = spec.holdSec,
			multiHitsLeft = math.max(1, tonumber(spec.multiHits) or 1),
			multiInterval = spec.multiInterval or 0,
			multiIntervals = spec.multiIntervals,
			multiHitStep = spec.multiHitStep or 1,
			isMultiFollowup = spec.isMultiFollowup == true,
			cancelled = false,
		}
		table.insert(PE.pending, item)
		return item
	end
	PE.enqueueThreat = enqueueThreat

	local function scheduleMultiFollowup(item, now)
		if not item or (item.multiHitsLeft or 1) <= 1 then
			return nil
		end
		if item.attacker and not allowed(item.attacker) then
			return nil
		end
		local step = item.multiHitStep or 1
		local interval = (type(item.multiIntervals) == "table" and tonumber(item.multiIntervals[step]))
			or tonumber(item.multiInterval)
			or 0
		if interval <= 0.03 or interval > 3.0 then
			return nil
		end
		local nextHitAt = math.max(now + 0.04, (item.hitAt or now) + interval)
		local nextKey = tostring(item.attackId or item.id) .. "#m" .. tostring(step + 1)
		local nxt = enqueueThreat({
			attacker = item.attacker,
			attackId = nextKey,
			laneKey = nextKey,
			animId = item.animId,
			animName = item.animName,
			label = item.label,
			hitAt = nextHitAt,
			priority = math.max(2, item.priority or 2),
			fromTelegraph = true,
			hasGroundGeo = true,
			range = item.geometry and item.geometry.range or item.range,
			source = item.source,
			actionType = item.actionType,
			forceDodge = item.forceDodge,
			unblockable = item.unblockable,
			breakBlock = item.breakBlock,
			parryable = item.parryable,
			geometry = item.geometry,
			geometrySource = item.geometrySource or "MULTI_FOLLOWUP",
			origin = item.fixedPos and item.origin or nil,
			direction = item.fixedPos and item.direction or nil,
			fixedPos = item.fixedPos,
			holdSec = item.holdSec,
			multiHits = item.multiHitsLeft - 1,
			multiInterval = item.multiInterval,
			multiIntervals = item.multiIntervals,
			multiHitStep = step + 1,
			isMultiFollowup = true,
		})
		return nxt
	end

	-- ========================================================================
	-- FUNCTIONAL 3D HITBOX GEOMETRY (circle / cone / lane / sphere / obb / capsule / ray)
	-- ========================================================================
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

	local function resolveHitHalfHeight(g)
		local maxVert = tonumber(S.parry.verticalTolerance) or 8
		if type(g) == "table" and type(g.halfHeight) == "number" and g.halfHeight > 0 then
			return g.halfHeight
		end
		if type(g) == "table" and type(g.height) == "number" and g.height > 0 then
			return math.clamp(g.height * 0.5, 2.5, math.max(maxVert, 12))
		end
		local r = (type(g) == "table" and tonumber(g.range)) or 10
		return math.clamp(math.max(4.5, r * 0.28), 4.5, maxVert)
	end
	PE.resolveHitHalfHeight = resolveHitHalfHeight

	local function inside(g, fwd, side, height, padding)
		if not g then
			return false
		end
		local pad = padding or 0
		local shape = g.shape or "cone"
		local off = g.offset or 0
		local f = fwd - off

		-- True 3D shapes (independent of flat halfHeight clamp)
		if shape == "sphere" then
			local r = (g.range or g.radius or 8) + pad
			return (f * f + side * side + height * height) <= (r * r)
		end
		if shape == "capsule" or shape == "ray" then
			local len = math.max(0, g.range or 10)
			local rad = (g.radius or ((g.width or 4) * 0.5)) + pad
			local t = math.clamp(f, 0, len)
			local df = f - t
			return (df * df + side * side + height * height) <= (rad * rad)
		end
		if shape == "obb" then
			local halfH = resolveHitHalfHeight(g) + pad * 0.5
			if math.abs(height) > halfH then
				return false
			end
			local halfW = ((g.width or 6) * 0.5) + pad
			local back = (g.backLength or 0) + pad
			local front = (g.range or g.length or 10) + pad
			return f >= -back and f <= front and math.abs(side) <= halfW
		end

		-- Vertical cylinder / prism shapes
		if math.abs(height) > resolveHitHalfHeight(g) then
			return false
		end
		local d = math.sqrt(f * f + side * side)
		if shape == "circle" then
			return d <= (g.range or 8) + pad
		end
		if shape == "lane" then
			return f >= -pad and f <= (g.range or 10) + pad and math.abs(side) <= ((g.width or 6) * 0.5) + pad
		end
		if shape == "cone" then
			local ang = g.angle or 120
			if d > (g.range or 10) + pad then
				return false
			end
			if ang <= 180 and f < -0.35 then
				return false
			end
			local halfCos = math.cos(math.rad(ang * 0.5))
			return d <= 0.6 or (f / math.max(d, 0.001)) >= halfCos
		end
		return false
	end
	PE.insideCue = inside

	-- ========================================================================
	-- PURE PROJECTILE TTC & TRAJECTORY INTERSECTION MATH
	-- ========================================================================
	local function computeProjectileTTC(p0, vp, projRadius, m0, vm, playerRadius, maxHorizon)
		if not p0 or not vp or not m0 then
			return { hits = false }
		end
		local vRel = vm and (vp - vm) or vp
		local a = vRel:Dot(vRel)
		local speed = vp.Magnitude
		if a < 25 or speed < 5 then
			return { hits = false, speed = speed }
		end
		local r0 = p0 - m0
		local b = 2 * r0:Dot(vRel)
		local hitR = math.max(0.5, (projRadius or 1.0) + (playerRadius or 2.6))
		local c = r0:Dot(r0) - (hitR * hitR)

		-- Already inside impact sphere
		if c <= 0 then
			return {
				hits = true,
				ttc = 0,
				tClosest = 0,
				missDist = r0.Magnitude,
				speed = speed,
				impactPos = p0,
			}
		end

		local tClosest = -b / (2 * a)
		local horizon = maxHorizon or 2.0
		if tClosest < 0 or tClosest > horizon then
			return { hits = false, tClosest = tClosest, speed = speed }
		end

		local disc = b * b - 4 * a * c
		if disc < 0 then
			local closestVec = r0 + vRel * tClosest
			return {
				hits = false,
				tClosest = tClosest,
				missDist = closestVec.Magnitude,
				speed = speed,
			}
		end

		local sqrtDisc = math.sqrt(disc)
		local tImpact = (-b - sqrtDisc) / (2 * a)
		if tImpact < 0 then
			tImpact = 0
		end
		if tImpact > horizon then
			return { hits = false, tClosest = tClosest, speed = speed }
		end

		return {
			hits = true,
			ttc = tImpact,
			tClosest = tClosest,
			missDist = 0,
			speed = speed,
			impactPos = p0 + vp * tImpact,
		}
	end
	PE.computeProjectileTTC = computeProjectileTTC

	-- ========================================================================
	-- WORKSPACE PROJECTILE TRACKER (ELDFORGE VERIFIED CONTAINERS)
	-- ========================================================================
	local PROJ_CONTAINERS = {
		_MobFx = true,
		EldforgeAddonsThrown = true,
		EldforgeAddonsFX = true,
		IaidoFlightFx = true,
		_SpiderAmbushFx = true,
		_WebWallFx = true,
		_SideHearthFx = true,
		_SideWildsFx = true,
		_SideViperFx = true,
		_SideFenFx = true,
		_SideBoneFx = true,
		Effects = true,
		Projectiles = true,
		Debris = true,
	}

	local PROJ_NAME_PATTERNS = {
		"arrow",
		"bolt",
		"fireball",
		"spear",
		"dagger",
		"shuriken",
		"bomb",
		"rock",
		"boulder",
		"orb",
		"proj",
		"bullet",
		"shot",
		"dart",
		"kunai",
		"acid",
		"venom",
		"web",
		"thorn",
		"spike",
		"icicle",
		"flame",
		"slash",
		"wave",
		"meteor",
		"kunai",
		"javelin",
		"needle",
		"quill",
		"plasma",
		"beam",
		"lance",
		"knife",
		"stone",
	}

	local UNBLOCKABLE_PROJ_PATTERNS = {
		"bomb",
		"meteor",
		"explos",
		"web",
		"acid",
		"poison",
		"boulder",
		"lava",
		"magma",
		"nova",
		"beam",
		"plasma",
	}

	local function matchesPatternList(name, list)
		local low = tostring(name or ""):lower()
		for _, pat in ipairs(list) do
			if low:find(pat, 1, true) then
				return true
			end
		end
		return false
	end

	local function getProjPart(inst)
		if not inst or not inst.Parent then
			return nil
		end
		if inst:IsA("BasePart") then
			return inst
		end
		if inst:IsA("Model") then
			return inst.PrimaryPart
				or inst:FindFirstChild("Shaft")
				or inst:FindFirstChild("Hitbox")
				or inst:FindFirstChild("Core")
				or inst:FindFirstChildWhichIsA("BasePart")
		end
		return nil
	end

	local function isOwnedByLocalPlayer(inst)
		if not inst then
			return false
		end
		local myChar = getChar()
		if myChar and (inst == myChar or inst:IsDescendantOf(myChar)) then
			return true
		end
		for _, attr in ipairs({ "Owner", "OwnerName", "Caster", "Shooter", "Player", "Creator", "UserId", "OwnerId" }) do
			local v = inst:GetAttribute(attr)
			if v ~= nil then
				if v == LocalPlayer or v == LocalPlayer.Name or v == LocalPlayer.UserId or v == myChar then
					return true
				end
			end
		end
		return false
	end

	local function isProjectileCandidate(inst, fromKnownContainer)
		if not inst or not inst.Parent then
			return false
		end
		if not (inst:IsA("BasePart") or inst:IsA("Model")) then
			return false
		end
		if inst.Name == "MobFxAnchor" or inst.Name == "Terrain" or inst.Name == "Baseplate" then
			return false
		end
		if inst:IsA("Model") and inst:FindFirstChildOfClass("Humanoid") then
			return false
		end
		if isOwnedByLocalPlayer(inst) then
			return false
		end
		if fromKnownContainer then
			return getProjPart(inst) ~= nil
		end
		return matchesPatternList(inst.Name, PROJ_NAME_PATTERNS) and getProjPart(inst) ~= nil
	end

	local function trackProjectile(inst, fromKnownContainer)
		if projTrackers[inst] or not isProjectileCandidate(inst, fromKnownContainer) then
			return
		end
		local part = getProjPart(inst)
		if not part then
			return
		end
		local pos = part.Position
		local sz = part.Size
		local estRadius = math.clamp(math.max(sz.X, sz.Y, sz.Z) * 0.5, 0.75, 4.5)
		local isUnblockable = inst:GetAttribute("Unblockable") == true
			or inst:GetAttribute("GuardBreak") == true
			or matchesPatternList(inst.Name, UNBLOCKABLE_PROJ_PATTERNS)
		local now = os.clock()
		local initVel = part.AssemblyLinearVelocity
		local vel = (initVel and initVel.Magnitude >= 8) and initVel or Vector3.zero

		-- Ignore projectiles spawned right on top of LocalPlayer heading away (our own shots)
		local ignored = false
		local myHrp = getHRP()
		if myHrp and (pos - myHrp.Position).Magnitude <= 6.5 and vel.Magnitude >= 8 then
			if (pos - myHrp.Position):Dot(vel) > 0 then
				ignored = true
			end
		end

		projTrackers[inst] = {
			inst = inst,
			part = part,
			name = inst.Name,
			spawnPos = pos,
			spawnAt = now,
			lastPos = pos,
			lastAt = now,
			vel = vel,
			samples = (vel.Magnitude >= 8) and 1 or 0,
			radius = estRadius,
			unblockable = isUnblockable,
			ignored = ignored,
			attackId = "proj|" .. tostring(inst) .. "|" .. tostring(math.floor(now * 1000)),
		}
	end

	local function untrackProjectile(inst)
		local tr = projTrackers[inst]
		if not tr then
			return
		end
		-- Cancel any pending threat for this projectile
		for i = #PE.pending, 1, -1 do
			local ex = PE.pending[i]
			if ex.projectile == inst then
				ex.cancelled = true
			end
		end
		projTrackers[inst] = nil
	end

	local function hookProjectileContainer(container, isWorkspaceRoot)
		if not container or projFolders[container] then
			return
		end
		projFolders[container] = true
		local fromKnown = not isWorkspaceRoot
		for _, ch in ipairs(container:GetChildren()) do
			trackProjectile(ch, fromKnown)
		end
		regConn(container.ChildAdded:Connect(function(ch)
			if not isAliveEpoch() then
				return
			end
			trackProjectile(ch, fromKnown)
		end))
		regConn(container.ChildRemoved:Connect(function(ch)
			untrackProjectile(ch)
		end))
	end

	-- Hook existing projectile containers + watch Workspace for newly created ones
	hookProjectileContainer(Workspace, true)
	for name in pairs(PROJ_CONTAINERS) do
		local c = Workspace:FindFirstChild(name)
		if c then
			hookProjectileContainer(c, false)
		end
	end
	regConn(Workspace.ChildAdded:Connect(function(ch)
		if not isAliveEpoch() then
			return
		end
		if PROJ_CONTAINERS[ch.Name] then
			hookProjectileContainer(ch, false)
		end
	end))
	regConn(Workspace.ChildRemoved:Connect(function(ch)
		if projFolders[ch] then
			projFolders[ch] = nil
		end
	end))

	local function updateProjectiles(now)
		if S.parry.projectileParry == false then
			return
		end
		local myHrp = getHRP()
		if not myHrp then
			return
		end
		local myPos = myHrp.Position
		local myVel = S.parry.predictVel and myHrp.AssemblyLinearVelocity or Vector3.zero
		local pad = tonumber(S.parry.hitboxPadding) or 0.5
		local playerRad = 2.4 + pad
		local maxDist = math.max(90, (S.parry.range or 32) * 3)

		for inst, tr in pairs(projTrackers) do
			if not inst.Parent or not tr.part or not tr.part.Parent or (now - tr.spawnAt) > 10 then
				untrackProjectile(inst)
			elseif not tr.ignored then
				local pos = tr.part.Position
				local dt = now - tr.lastAt
				local rawVel = tr.part.AssemblyLinearVelocity
				if rawVel and rawVel.Magnitude >= 8 then
					tr.vel = rawVel
					tr.samples = tr.samples + 1
				elseif dt >= 0.004 then
					local instVel = (pos - tr.lastPos) / dt
					if instVel.Magnitude >= 6 and instVel.Magnitude <= 600 then
						if tr.samples == 0 then
							tr.vel = instVel
						else
							tr.vel = tr.vel * 0.35 + instVel * 0.65
						end
						tr.samples = tr.samples + 1
					elseif instVel.Magnitude < 2 then
						tr.vel = tr.vel * 0.5
					end
				end
				tr.lastPos = pos
				tr.lastAt = now

				-- Second-frame self-shot check (for CFrame-stepped local arrows)
				if tr.samples == 1 and (tr.spawnPos - myPos).Magnitude <= 6.5 and (pos - myPos):Dot(tr.vel) > 0 then
					tr.ignored = true
				elseif tr.samples >= 1 and tr.vel.Magnitude >= 8 then
					local dist = (pos - myPos).Magnitude
					if dist <= maxDist then
						local res = computeProjectileTTC(pos, tr.vel, tr.radius, myPos, myVel, playerRad, 1.85)
						if res.hits and (S.parry.enabled or S.parry.visualizer) then
							local dir = tr.vel.Unit
							local pathLen = math.max(4, (res.impactPos - pos).Magnitude + 2)
							enqueueThreat({
								attackId = tr.attackId,
								laneKey = tr.attackId,
								hitAt = now + res.ttc,
								priority = 4,
								isProjectile = true,
								projectile = inst,
								projName = tr.name,
								projSpeed = res.speed,
								impactPos = res.impactPos,
								origin = pos,
								direction = dir,
								fixedPos = true,
								hasGroundGeo = true,
								range = pathLen,
								source = "Proj:" .. tr.name,
								label = tr.name,
								actionType = tr.unblockable and "Dodge" or "Block",
								forceDodge = tr.unblockable,
								unblockable = tr.unblockable,
								geometry = {
									shape = "ray",
									range = pathLen,
									radius = tr.radius + 1.2,
									width = (tr.radius + 1.2) * 2,
									offset = 0,
								},
								geometrySource = "PROJECTILE_TTC",
							})
						else
							-- Cancel if projectile missed or passed behind player
							for i = #PE.pending, 1, -1 do
								local ex = PE.pending[i]
								if ex.attackId == tr.attackId then
									ex.cancelled = true
								end
							end
						end
					end
				end
			end
		end
	end

	-- ========================================================================
	-- HIT GEOMETRY RESOLUTION & TELEGRAPH OVERRIDES
	-- ========================================================================
	local function effectiveTeleScale(actor)
		local s = tonumber(actor and actor:GetAttribute("SizeScale")) or 1
		if s <= 0 then
			s = 1
		end
		local mk = actor and (actor:GetAttribute("MobKind") or actor:GetAttribute("MobType"))
		if mk == "MutantBear" or mk == "Mutant Bear" then
			s = s * 0.65
		end
		return s
	end
	PE.effectiveTeleScale = effectiveTeleScale

	local function parseStrikeValue(hit, scale)
		local raw = type(hit and hit.value) == "string" and hit.value or ""
		local marker = tostring(hit and hit.marker or "")
		local p = string.split(raw, "|")
		local n1 = tonumber(p[1])
		local n2 = tonumber(p[2])
		local n3 = tonumber(p[3])
		local s = scale or 1

		if marker == "Sweep" then
			local r = (n1 and n1 > 0) and n1 or 16
			local h = (n2 and n2 > 0) and math.max(n2 * s, 4.0) or nil
			return { shape = "circle", range = math.max(r * s, 6.5), height = h, offset = 0 }
		end
		if marker == "Rain" then
			local off = n1 or 0
			local r = (n2 and n2 > 0) and n2 or 9
			return { shape = "circle", range = math.max(r * s, 5.5), offset = off * s }
		end
		if marker == "Breath" then
			local r = (n2 and n2 > 0) and n2 or 24
			return { shape = "cone", range = math.max(r * s, 10), angle = 80, offset = 0 }
		end
		if marker == "Claw" or marker == "Slash" then
			return { shape = "cone", range = math.max(6.5 * s + 3.5, 8.5), angle = 145, offset = 0 }
		end
		if n2 and n2 > 0 then
			if marker == "Spray" or (n3 and n3 > 0 and n3 <= 360) then
				return { shape = "cone", range = n2 * s + 1.5, angle = (n3 and n3 > 0 and n3 <= 360) and n3 or 55, offset = 0 }
			end
			if p[3] == "arrow" or marker == "Throw" or marker == "Shoot" or marker == "Fire" then
				return { shape = "lane", range = n2 * s, width = 5.0 * s, offset = 0 }
			end
			if
				marker == "Slam"
				or marker == "Roar"
				or marker == "Stomp"
				or marker == "Shatter"
				or marker == "Spin"
				or marker == "Gust"
				or marker == "Swarm"
			then
				return { shape = "circle", range = math.max(n2 * s, 6.0), offset = 0 }
			end
			return { shape = "cone", range = math.max(n2 * s + 3.5, 8.5), angle = 145, offset = 0 }
		end
		return { shape = "cone", range = math.max(9.0 * s, 8.5), angle = 140, offset = 0 }
	end
	PE.parseStrikeValue = parseStrikeValue

	local function applyLiveTeleOverrides(actor, g)
		if not actor or not g then
			return g, nil, nil
		end
		local srvNow = Workspace:GetServerTimeNow()
		local origin, direction = nil, nil
		local ov = actor:GetAttribute("MobTeleOv")
		if type(ov) == "string" and ov ~= "" then
			local p = string.split(ov, "|")
			local ts = tonumber(p[1])
			if ts and (srvNow - ts) < 4 and p[2] == g.shape then
				if g.shape == "circle" then
					local x, y, z, r = tonumber(p[3]), tonumber(p[4]), tonumber(p[5]), tonumber(p[6])
					if x and y and z then
						origin = Vector3.new(x, y, z)
						g = { shape = "circle", range = (r and r > 0) and r or g.range, offset = 0 }
					end
				elseif g.shape == "lane" then
					local x, y, z = tonumber(p[3]), tonumber(p[4]), tonumber(p[5])
					local dx, dz = tonumber(p[6]), tonumber(p[7])
					local len, wid = tonumber(p[8]), tonumber(p[9])
					if x and y and z and dx and dz then
						local dir = Vector3.new(dx, 0, dz)
						if dir.Magnitude > 0.01 then
							origin = Vector3.new(x, y, z)
							direction = dir.Unit
							g = {
								shape = "lane",
								range = (len and len > 0) and len or g.range,
								width = (wid and wid > 0) and wid or g.width,
								offset = 0,
							}
						end
					end
				end
			end
		end
		local fol = actor:GetAttribute("MobTeleFol")
		if not origin and type(fol) == "string" and fol ~= "" then
			local p = string.split(fol, "|")
			local ts = tonumber(p[1])
			if ts and (srvNow - ts) < 4 and p[2] == g.shape then
				local d1, d2 = tonumber(p[3]), tonumber(p[4])
				if g.shape == "circle" then
					g = { shape = "circle", range = (d1 and d1 > 0) and d1 or g.range, offset = d2 or g.offset or 0 }
				elseif g.shape == "lane" then
					g = {
						shape = "lane",
						range = (d1 and d1 > 0) and d1 or g.range,
						width = (d2 and d2 > 0) and d2 or g.width,
						offset = g.offset or 0,
					}
				elseif g.shape == "cone" then
					g = {
						shape = "cone",
						range = (d1 and d1 > 0) and d1 or g.range,
						angle = (d2 and d2 > 0 and d2 <= 360) and d2 or g.angle,
						offset = g.offset or 0,
					}
				end
			end
		end
		return g, origin, direction
	end

	local function resolveHitGeometry(actor, hit, trackPos)
		local s = effectiveTeleScale(actor)
		local g, geoSrc
		if hit.geo then
			local srcGeo = hit.geo
			local mode = hit.scaleMode or "world"
			if mode == "tele" then
				g = {
					shape = srcGeo.shape,
					range = (srcGeo.range or 10) * s,
					width = srcGeo.width and (srcGeo.width * s) or nil,
					radius = srcGeo.radius and (srcGeo.radius * s) or nil,
					angle = srcGeo.angle,
					height = srcGeo.height and (srcGeo.height * s) or nil,
					halfHeight = srcGeo.halfHeight and (srcGeo.halfHeight * s) or nil,
					offset = (srcGeo.offset or 0) * s,
				}
			elseif mode == "melee" then
				g = {
					shape = srcGeo.shape or "cone",
					range = math.max((srcGeo.range or 6) * s + 3.5, 8.5),
					width = srcGeo.width and (srcGeo.width * s) or nil,
					angle = srcGeo.angle or 145,
					offset = (srcGeo.offset or 0) * s,
				}
			else
				g = {
					shape = srcGeo.shape,
					range = srcGeo.range,
					width = srcGeo.width,
					radius = srcGeo.radius,
					angle = srcGeo.angle,
					height = srcGeo.height,
					halfHeight = srcGeo.halfHeight,
					offset = srcGeo.offset or 0,
				}
			end
			geoSrc = "ANIM_CATALOG_DB"
		else
			g = parseCue(hit.telegraph, s)
			geoSrc = "CLIENT_TELEGRAPH_CUE"
			if not g then
				g = parseStrikeValue(hit, s)
				geoSrc = "MARKER_VALUE_GEO"
			end
		end
		local origin, direction
		g, origin, direction = applyLiveTeleOverrides(actor, g)
		if
			not origin
			and hit.chargeStart
			and hit.chargeEnd
			and g.shape == "circle"
			and g.offset
			and g.offset > 0
			and type(trackPos) == "number"
		then
			local prog = math.clamp((trackPos - hit.chargeStart) / math.max(hit.chargeEnd - hit.chargeStart, 0.05), 0, 1)
			g.offset = g.offset * (1 - prog)
		end
		return g, geoSrc, origin, direction
	end
	PE.resolveHitGeometry = resolveHitGeometry

	local function threatInside(item, eta)
		if item.isProjectile then
			return item.projectile ~= nil and item.projectile.Parent ~= nil
		end
		if item.attacker and not allowed(item.attacker) then
			return false
		end
		local m = getHRP()
		if not m then
			return false
		end
		local a = item.attacker and root(item.attacker) or nil
		local f = item.attacker and facing(item.attacker) or nil
		local origin = item.origin or (a and a.Position)
		local forward = item.direction or f or Vector3.new(0, 0, -1)
		if not origin then
			return false
		end
		local g = item.geometry
		if item.hitSpec and item.hitSpec.chargeStart and item.track and item.attacker and not item.origin then
			g = resolveHitGeometry(item.attacker, item.hitSpec, item.track.TimePosition)
		end
		local horizon = S.parry.predictVel and math.clamp(eta, 0, 0.18) or 0
		local right = Vector3.new(-forward.Z, 0, forward.X)
		local delta = m.Position + m.AssemblyLinearVelocity * horizon - origin
		if not item.origin and a then
			delta = delta - a.AssemblyLinearVelocity * horizon
		end
		if delta.Magnitude > (S.parry.range or 32) + ((g and g.range) or 0) then
			return false
		end
		if S.parry.hitboxCheck == false then
			return math.abs(delta.Y) <= (S.parry.verticalTolerance or 8)
		end
		return inside(g, delta:Dot(forward), delta:Dot(right), delta.Y, S.parry.hitboxPadding or 0.5)
	end

	local function enqueue(state, hit, index)
		local doneKey = hit.castKey and (hit.castKey .. ":" .. tostring(index)) or index
		if not S.parry.enabled or state.done[doneKey] then
			return
		end
		local g, geoSrc, origin, direction = resolveHitGeometry(state.actor, hit, state.track.TimePosition)
		local speed = state.track.Speed
		if speed <= 0 then
			return
		end
		local flight = 0
		if hit.projSpeed and hit.projSpeed > 0 then
			local a, m = root(state.actor), getHRP()
			if a and m then
				local d = (m.Position - a.Position).Magnitude
				if d > 8 then
					flight = math.clamp((d - 6) / hit.projSpeed, 0, 0.40)
				end
			end
		end
		local eta = (hit.at - state.track.TimePosition) / speed + flight
		if eta < -0.025 then
			return
		end
		-- Cancel any prior fallback placeholder for this track now that verified hit data is active
		for i = #PE.pending, 1, -1 do
			local ex = PE.pending[i]
			if ex.track == state.track and ex.strike == "fb" then
				ex.cancelled = true
			end
		end
		local key = tostring(state.serial) .. "|" .. tostring(doneKey)
		local forceDodge = hit.forceDodge == true
			or hit.unblockable == true
			or hit.breakBlock == true
			or hit.parryable == false
			or hit.actionType == "Dodge"
		local item = enqueueThreat({
			attacker = state.actor,
			track = state.track,
			animId = state.id,
			animName = state.name,
			label = hit.label or hit.marker or state.name,
			attackId = key,
			laneKey = key,
			hitAt = os.clock() + eta,
			priority = (geoSrc == "CLIENT_TELEGRAPH_CUE" or geoSrc == "ANIM_CATALOG_DB") and 3 or 2,
			hasGroundGeo = true,
			range = g.range,
			source = state.name .. ":" .. tostring(hit.marker or "Hit"),
			actionType = forceDodge and "Dodge" or (hit.actionType or "Block"),
			forceDodge = forceDodge,
			unblockable = hit.unblockable == true,
			breakBlock = hit.breakBlock == true,
			parryable = hit.parryable ~= false,
			multiHits = (type(hit.multiHits) == "number" and hit.multiHits) or (type(hit.multiHit) == "number" and hit.multiHit) or 1,
			multiInterval = hit.multiInterval,
			multiIntervals = hit.multiIntervals,
		})
		if item and item.attackId == key and not item.fromTelegraph then
			item.state, item.strike, item.markerAt = state, doneKey, hit.at
			item.geometry, item.geometrySource = g, geoSrc
			item.origin, item.direction = origin, direction
			item.hitSpec, item.projSpeed = hit, hit.projSpeed
		end
	end

	local function enqueueServerTelegraph(attacker, source, g, dur, origin, direction, actionType, forceDodge)
		if not S.parry.enabled or not g or not dur or dur <= 0 then
			return nil
		end
		local ts = tonumber(Workspace:GetAttribute("MobFxTimeScale"))
		if ts and ts > 0 then
			dur = dur * ts
		end
		local now = os.clock()
		local hitAt = now + dur
		local key = "tele|" .. tostring(attacker and attacker.Name or "world") .. "|" .. source .. "|" .. tostring(math.floor(hitAt * 10))
		local item = enqueueThreat({
			attacker = attacker,
			attackId = key,
			laneKey = origin and key or nil,
			fixedPos = origin ~= nil,
			hitAt = hitAt,
			priority = 4,
			fromTelegraph = true,
			hasGroundGeo = true,
			range = g.range,
			source = source,
			label = source,
			actionType = actionType or "Block",
			forceDodge = forceDodge == true,
			geometry = g,
			geometrySource = "SERVER_TELEGRAPH",
			origin = origin,
			direction = direction,
		})
		return item
	end
	PE.enqueueServerTelegraph = enqueueServerTelegraph

	local function handleMobFxQ(model)
		local raw = model:GetAttribute("MobFxQ")
		if type(raw) ~= "string" or raw == "" or not allowed(model) then
			return
		end
		local chunks = string.split(raw, ";")
		for i = 2, #chunks do
			local hName, payload = string.match(chunks[i], "^([^#]+)#(.*)$")
			if hName and payload then
				local p = string.split(payload, "|")
				if hName == "TelegraphAt" then
					local r, dur = tonumber(p[1]), tonumber(p[2])
					local x, y, z = tonumber(p[3]), tonumber(p[4]), tonumber(p[5])
					if r and r > 0 and dur and dur > 0 and x and y and z then
						enqueueServerTelegraph(
							model,
							owner(model) .. ":TelegraphAt",
							{ shape = "circle", range = r, offset = 0 },
							dur,
							Vector3.new(x, y, z),
							nil
						)
					end
				elseif hName == "TeleFollowAt" then
					local sh = p[1]
					local d1, d2, dur = tonumber(p[2]), tonumber(p[3]), tonumber(p[4])
					if dur and dur > 0 and d1 and d1 > 0 then
						local g
						if sh == "circle" then
							g = { shape = "circle", range = d1, offset = d2 or 0 }
						elseif sh == "lane" and d2 and d2 > 0 then
							g = { shape = "lane", range = d1, width = d2, offset = 0 }
						elseif sh == "cone" and d2 and d2 > 0 and d2 <= 360 then
							g = { shape = "cone", range = d1, angle = d2, offset = 0 }
						end
						if g then
							enqueueServerTelegraph(model, owner(model) .. ":TeleFollowAt", g, dur, nil, nil)
						end
					end
				elseif hName == "LaneAt" then
					local x1, y1, z1 = tonumber(p[1]), tonumber(p[2]), tonumber(p[3])
					local x2, y2, z2 = tonumber(p[4]), tonumber(p[5]), tonumber(p[6])
					local w, dur = tonumber(p[7]) or 10, tonumber(p[8]) or 0.7
					if x1 and y1 and z1 and x2 and y2 and z2 and dur > 0 then
						local flat = Vector3.new(x2 - x1, 0, z2 - z1)
						if flat.Magnitude >= 1 then
							enqueueServerTelegraph(
								model,
								owner(model) .. ":LaneAt",
								{ shape = "lane", range = flat.Magnitude, width = w, offset = 0 },
								dur,
								Vector3.new(x1, y1, z1),
								flat.Unit
							)
						end
					end
				elseif hName == "ConeAt" then
					local x, y, z = tonumber(p[1]), tonumber(p[2]), tonumber(p[3])
					local dx, dz = tonumber(p[4]), tonumber(p[5])
					local r, ang, dur = tonumber(p[6]) or 30, tonumber(p[7]) or 90, tonumber(p[8]) or 0.9
					if x and y and z and dx and dz and dur > 0 then
						local dir = Vector3.new(dx, 0, dz)
						if dir.Magnitude > 0.001 then
							enqueueServerTelegraph(
								model,
								owner(model) .. ":ConeAt",
								{ shape = "cone", range = r, angle = ang, offset = 0 },
								dur,
								Vector3.new(x, y, z),
								dir.Unit
							)
						end
					end
				elseif hName == "RingWaveAt" then
					local x, y, z = tonumber(p[1]), tonumber(p[2]), tonumber(p[3])
					local startR, endR, dur = tonumber(p[4]) or 2, tonumber(p[5]) or 20, tonumber(p[6]) or 0.8
					if x and y and z and dur > 0 and endR > startR then
						local origin = Vector3.new(x, y, z)
						local myHrp = getHRP()
						local hitDur = dur
						if myHrp and myHrp.Position then
							local flatD = Vector3.new(myHrp.Position.X - x, 0, myHrp.Position.Z - z).Magnitude
							hitDur = math.max(0.06, dur * math.clamp((flatD - startR) / math.max(endR - startR, 1), 0.05, 1))
						end
						enqueueServerTelegraph(
							model,
							owner(model) .. ":RingWaveAt",
							{ shape = "circle", range = endR, offset = 0 },
							hitDur,
							origin,
							nil,
							"Dodge",
							true
						)
					end
				elseif hName == "SlamAt" then
					local x, y, z = tonumber(p[1]), tonumber(p[2]), tonumber(p[3])
					local r = tonumber(p[4]) or 8
					if x and y and z and r > 0 then
						enqueueServerTelegraph(
							model,
							owner(model) .. ":SlamAt",
							{ shape = "circle", range = r, offset = 0 },
							0.08,
							Vector3.new(x, y, z),
							nil
						)
					end
				end
			end
		end
	end

	-- Smart fallback for unknown mob, boss, weapon, and skill animations
	local function enqueueFallback(state)
		if not S.parry.enabled or state.done["fb"] or (PE.NON_STRIKE_IDS and PE.NON_STRIKE_IDS[state.id]) then
			return
		end
		local speed = state.track.Speed
		if speed <= 0 then
			return
		end
		local scale = effectiveTeleScale(state.actor)
		local ownerName = owner(state.actor)
		local castKey = state.actor:GetAttribute("MobCastKey")
		local learnedAt = PE.getLearnedMedian and PE.getLearnedMedian(ownerName, castKey, state.id) or nil
		local targetAt, prio, geoSrc, isFb
		local lowName = tostring(state.name or ""):lower()
		local isHeavyOrAoe = lowName:find("slam", 1, true)
			or lowName:find("stomp", 1, true)
			or lowName:find("crush", 1, true)
			or lowName:find("smash", 1, true)
			or lowName:find("roar", 1, true)
			or lowName:find("quake", 1, true)
			or lowName:find("spin", 1, true)
		local isUnblockableName = lowName:find("unblock", 1, true)
			or lowName:find("guardbreak", 1, true)
			or lowName:find("crush", 1, true)
			or lowName:find("quake", 1, true)

		if learnedAt then
			targetAt = learnedAt
			prio = 2
			geoSrc = "EMPIRICAL_LEARNED"
			isFb = false
		else
			local len = state.track.Length
			if not len or len <= 0.1 or len > 12 then
				len = 0.65
			end
			local frac = isHeavyOrAoe and 0.52 or 0.44
			targetAt = math.clamp(len * frac, 0.16, 1.35)
			prio = 1
			geoSrc = "HEURISTIC_FALLBACK"
			isFb = true
		end
		local eta = (targetAt - state.track.TimePosition) / speed
		if eta < -0.025 then
			return
		end
		local key = tostring(state.serial) .. "|fb"
		local g = isHeavyOrAoe
				and { shape = "circle", range = math.max(11.0 * scale, 10.0), offset = 0 }
			or { shape = "cone", range = math.max(10.0 * scale, 9.0), angle = 145, offset = 0 }
		local item = enqueueThreat({
			attacker = state.actor,
			track = state.track,
			animId = state.id,
			animName = state.name,
			label = state.name,
			attackId = key,
			laneKey = key,
			hitAt = os.clock() + eta,
			priority = prio,
			isFallback = isFb,
			hasGroundGeo = true,
			range = g.range,
			source = state.name .. ":" .. (isFb and "fb" or "cal"),
			actionType = isUnblockableName and "Dodge" or "Block",
			forceDodge = isUnblockableName,
		})
		if item and item.attackId == key and not item.fromTelegraph then
			item.state, item.strike, item.markerAt = state, "fb", targetAt
			item.geometry, item.geometrySource = g, geoSrc
		end
	end

	-- ========================================================================
	-- ANIMATION TRACK & MODEL HOOKS
	-- ========================================================================
	local function hasVerifiedDbEntry(id)
		if PE.MOB_ANIM_DB and PE.MOB_ANIM_DB[id] ~= nil then
			return true
		end
		if PE.WEAPON_ANIM_DB and PE.WEAPON_ANIM_DB[id] ~= nil then
			return true
		end
		if PE.SKILL_ANIM_DB and PE.SKILL_ANIM_DB[id] ~= nil then
			return true
		end
		return false
	end

	local function hookTrack(model, track)
		if tracks[track] or not track.Animation then
			return
		end
		local id = PE.extractAnimDigits(track.Animation.AnimationId)
		if not id or id == "0" or (PE.NON_STRIKE_IDS and PE.NON_STRIKE_IDS[id]) then
			return
		end
		local hasKnownTiming = hasVerifiedDbEntry(id)
		local prio = track.Priority
		if not hasKnownTiming and (prio == Enum.AnimationPriority.Core or prio == Enum.AnimationPriority.Idle or prio == Enum.AnimationPriority.Movement) then
			return
		end
		if not hasKnownTiming and PE.passiveIds and PE.passiveIds[id] then
			return
		end
		local entry = PE.animDb[id]
		if not entry then
			local trackName = tostring(track.Name or "")
			local animName = tostring(track.Animation.Name or "")
			if not hasKnownTiming and PE.isPassiveAnimName and (PE.isPassiveAnimName(trackName) or PE.isPassiveAnimName(animName)) then
				PE.passiveIds[id] = true
				return
			end
			local resolvedName = (trackName ~= "" and trackName ~= "Animation") and trackName or (animName ~= "" and animName or "Attack")
			local isPlr = Players:GetPlayerFromCharacter(model) ~= nil
			if not isPlr and not allowed(model) then
				return
			end
			local cat = isPlr and "Weapons" or "Mobs"
			if type(PE.registerDynamicAnim) == "function" then
				entry = PE.registerDynamicAnim(id, resolvedName, owner(model), cat, track)
			end
			if not entry then
				entry = { name = resolvedName, owner = owner(model), category = cat }
			end
		end

		PE.nextTrackId = PE.nextTrackId + 1
		local state = {
			serial = PE.nextTrackId,
			actor = model,
			track = track,
			id = id,
			name = entry.name or "Attack",
			startedAt = os.clock(),
			done = {},
			conns = {},
			lastPos = track.TimePosition,
		}
		tracks[track] = state
		PE.activeAnims[model] = state
		PE.requestClip(id)

		if S.parry.recording then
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

		for _, attribute in ipairs({ "MobCastAt", "MobTeleFol", "MobTeleOv", "MobTeleAt", "MobFxQ" }) do
			local key = attribute
			bucket.conns[#bucket.conns + 1] = model:GetAttributeChangedSignal(key):Connect(function()
				if key == "MobFxQ" then
					handleMobFxQ(model)
				end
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

		if model.Name == "BeastforgeTitan" or model:GetAttribute("BT_Move") ~= nil or model:GetAttribute("BT_MoveN") ~= nil then
			local lastMoveStamp = nil
			local function handleTitanMove()
				if not S.parry.enabled or not allowed(model) then
					return
				end
				local mv = model:GetAttribute("BT_Move")
				if type(mv) ~= "string" or mv == "" then
					return
				end
				local mvN = model:GetAttribute("BT_MoveN")
				local mvT = tonumber(model:GetAttribute("BT_MoveT"))
				local stamp = tostring(mv) .. "|" .. tostring(mvN or mvT or "")
				if lastMoveStamp == stamp then
					return
				end
				lastMoveStamp = stamp
				local spd = math.max(tonumber(model:GetAttribute("BT_Speed")) or 1, 0.25)
				local elapsed = 0
				if mvT and Workspace and type(Workspace.GetServerTimeNow) == "function" then
					elapsed = math.max(0, Workspace:GetServerTimeNow() - mvT)
				end
				local function rem(baseSec)
					return math.max(0.05, (baseSec / spd) - elapsed)
				end
				local yaw = tonumber(model:GetAttribute("BT_Yaw"))
				local dir = yaw and Vector3.new(math.sin(yaw), 0, -math.cos(yaw)) or facing(model)
				if mv == "sweep" then
					enqueueServerTelegraph(model, "BeastforgeTitan:sweep", { shape = "cone", range = 64, angle = 220, offset = 0 }, rem(1.55), nil, dir, "Block", false)
				elseif mv == "crush" then
					enqueueServerTelegraph(model, "BeastforgeTitan:crush", { shape = "circle", range = 46, offset = 0 }, rem(1.35), nil, dir, "Dodge", true)
					enqueueServerTelegraph(model, "BeastforgeTitan:crush_wave", { shape = "circle", range = 62, offset = 0 }, rem(1.35) + 0.65, getModelPos(model), nil, "Dodge", true)
				elseif mv == "snag" then
					enqueueServerTelegraph(model, "BeastforgeTitan:snag", { shape = "cone", range = 115, angle = 110, offset = 0 }, rem(0.6), nil, dir, "Block", false)
					enqueueServerTelegraph(model, "BeastforgeTitan:snag_punch", { shape = "circle", range = 16, offset = 0 }, rem(1.45), nil, dir, "Block", false)
				elseif mv == "roar" then
					enqueueServerTelegraph(model, "BeastforgeTitan:roar", { shape = "circle", range = 46, offset = 0 }, rem(0.8), nil, nil, "Block", false)
				elseif mv == "quake" then
					enqueueServerTelegraph(model, "BeastforgeTitan:quake", { shape = "circle", range = 72, offset = 0 }, rem(1.1), getModelPos(model), nil, "Dodge", true)
				elseif mv == "crash" then
					enqueueServerTelegraph(model, "BeastforgeTitan:crash", { shape = "circle", range = 70, offset = 0 }, rem(3.8), getModelPos(model), nil, "Dodge", true)
				elseif mv == "barrage" then
					enqueueServerTelegraph(model, "BeastforgeTitan:barrage", { shape = "circle", range = 14, offset = 0 }, rem(1.6), getHRP() and getHRP().Position or getModelPos(model), nil, "Dodge", true)
				end
			end
			bucket.conns[#bucket.conns + 1] = model:GetAttributeChangedSignal("BT_MoveN"):Connect(handleTitanMove)
			if model:GetAttribute("BT_MoveN") == nil then
				bucket.conns[#bucket.conns + 1] = model:GetAttributeChangedSignal("BT_Move"):Connect(handleTitanMove)
			end
		end
	end

	local function hookFolder(folder, recursive)
		if folders[folder] then
			return
		end
		folders[folder] = true
		if recursive then
			for _, d in ipairs(folder:GetDescendants()) do
				if d:IsA("Model") and (d:GetAttribute("AddonBoss") == true or d:GetAttribute("NPC") == true or d:FindFirstChildOfClass("Humanoid")) then
					hookModel(d)
				end
			end
			regConn(folder.DescendantAdded:Connect(function(d)
				if d:IsA("Model") and (d:GetAttribute("AddonBoss") == true or d:GetAttribute("NPC") == true or d:FindFirstChildOfClass("Humanoid")) then
					hookModel(d)
				end
			end))
			regConn(folder.DescendantRemoving:Connect(function(d)
				if models[d] then
					unhookModel(d)
				end
			end))
		else
			for _, m in ipairs(folder:GetChildren()) do
				hookModel(m)
			end
			regConn(folder.ChildAdded:Connect(hookModel))
			regConn(folder.ChildRemoved:Connect(unhookModel))
		end
	end

	for _, name in ipairs({ "Mobs", "Characters", "EldforgeAddonsTrials" }) do
		local f = Workspace:FindFirstChild(name)
		if f then
			hookFolder(f, name == "EldforgeAddonsTrials")
		end
	end
	local titanModel = Workspace:FindFirstChild("BeastforgeTitan")
	if titanModel then
		hookModel(titanModel)
	end
	if CollectionService then
		for _, tag in ipairs({ "AddonBoss", "WorldBossBar" }) do
			for _, inst in ipairs(CollectionService:GetTagged(tag)) do
				local m = inst:IsA("Model") and inst or inst:FindFirstAncestorOfClass("Model")
				if m then
					hookModel(m)
				end
			end
			regConn(CollectionService:GetInstanceAddedSignal(tag):Connect(function(inst)
				local m = inst:IsA("Model") and inst or inst:FindFirstAncestorOfClass("Model")
				if m then
					hookModel(m)
				end
			end))
		end
	end
	regConn(Workspace.ChildAdded:Connect(function(f)
		if f.Name == "Mobs" or f.Name == "Characters" or f.Name == "EldforgeAddonsTrials" then
			hookFolder(f, f.Name == "EldforgeAddonsTrials")
		elseif f.Name == "BeastforgeTitan" then
			hookModel(f)
		end
	end))

	-- ========================================================================
	-- IMPACT & SERVER OUTCOME WATCHERS
	-- ========================================================================
	local function recordImpact(kind, amount)
		local candidates = {}
		for _, state in pairs(tracks) do
			if state.track.IsPlaying and allowed(state.actor) then
				local c = context(state)
				if c.dist and c.dist <= (S.parry.range or 32) then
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
		if #candidates == 1 and (kind == "PERFECT_BLOCK" or (S.parry.learnFromHits and kind == "DAMAGE")) then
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
			local ctx = PE.lastDefendCtx
			local recent = ctx and (os.clock() - ctx.at) <= 1.2
			if path:find("PerfectBlock", 1, true) then
				lastPerfectBlockAt = os.clock()
				lastPerfectBlockAttacker = ctx and ctx.attacker or nil
				PE.recordOutcome(nil, "PERFECT_BLOCK")
				recordImpact("PERFECT_BLOCK")
				if S.parry.enabled then
					notifyResponse("PERFECT_PARRY", recent and ctx.targetLabel or "Attack", recent and ctx.moveLabel or "Strike")
				end
			elseif path:find("PerfectDodge", 1, true) then
				PE.recordOutcome(nil, "PERFECT_DODGE")
				recordImpact("PERFECT_DODGE")
				if S.parry.enabled then
					notifyResponse("PERFECT_DODGE", recent and ctx.targetLabel or "Attack", recent and ctx.moveLabel or "Strike")
				end
			elseif path:find("BreakBlock", 1, true) then
				PE.recordOutcome(nil, "MISS")
				recordImpact("GUARD_BREAK")
			end
		end))
	end

	local addon = getAddonRemote("AddonFx")
	if addon then
		local function findNearestAddonBoss(pos)
			if typeof(pos) ~= "Vector3" then
				return nil
			end
			local best, bestD = nil, 250
			for _, m in ipairs(CollectionService:GetTagged("AddonBoss")) do
				if m:IsA("Model") and m:GetAttribute("AddonBossDead") ~= true and allowed(m) then
					local p = getModelPos(m)
					if p then
						local d = (p - pos).Magnitude
						if d < bestD then
							best, bestD = m, d
						end
					end
				end
			end
			return best
		end
		regConn(addon.OnClientEvent:Connect(function(kind, actor, sub, data)
			if kind ~= "Skill" or actor ~= "Boss" or type(data) ~= "table" then
				return
			end
			PE.capture("ADDON_BOSS_CUE", {
				sub = sub,
				castId = data.castId,
				position = vec(data.position or data.from),
				duration = data.duration,
				radius = data.radius,
				length = data.length or data.len,
				width = data.width,
			})
			if not S.parry.enabled then
				return
			end
			local dur = math.max(0.25, tonumber(data.duration) or 1)
			local isUnblockable = data.unblockable == true or data.guardBreak == true or data.forceDodge == true
			local actType = isUnblockable and "Dodge" or "Block"
			if sub == "warn" and typeof(data.position) == "Vector3" then
				local r = tonumber(data.radius) or 6
				enqueueServerTelegraph(
					findNearestAddonBoss(data.position),
					"AddonBoss:warn",
					{ shape = "circle", range = r, offset = 0 },
					dur,
					data.position,
					nil,
					actType,
					isUnblockable
				)
			elseif sub == "warn_cone" and typeof(data.position) == "Vector3" and typeof(data.dir) == "Vector3" then
				local dir = Vector3.new(data.dir.X, 0, data.dir.Z)
				if dir.Magnitude > 0.01 then
					enqueueServerTelegraph(
						findNearestAddonBoss(data.position),
						"AddonBoss:warn_cone",
						{ shape = "cone", range = tonumber(data.range) or 8, angle = math.clamp(tonumber(data.angle) or 90, 10, 340), offset = 0 },
						dur,
						data.position,
						dir.Unit,
						actType,
						isUnblockable
					)
				end
			elseif sub == "warn_line" and typeof(data.from) == "Vector3" and typeof(data.to) == "Vector3" then
				local flat = Vector3.new(data.to.X - data.from.X, 0, data.to.Z - data.from.Z)
				if flat.Magnitude >= 0.5 then
					enqueueServerTelegraph(
						findNearestAddonBoss(data.from),
						"AddonBoss:warn_line",
						{ shape = "lane", range = flat.Magnitude, width = tonumber(data.width) or 3, offset = 0 },
						dur,
						data.from,
						flat.Unit,
						actType,
						isUnblockable
					)
				end
			end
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
			local toggle = ClientCtx.Library.Toggles and ClientCtx.Library.Toggles.ParryEnabled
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

	-- ========================================================================
	-- SLEEK POOLED 3D HITBOX & PROJECTILE VISUALIZER (ZERO FLICKER)
	-- Color states:
	--   Safe (outside)         : Emerald  (52, 211, 153)
	--   Incoming (in, >0.35s)  : Amber    (251, 191, 36)
	--   Imminent Parry (<=0.35): Crimson  (248, 72, 72)
	--   Unblockable / Dodge    : Magenta  (232, 56, 168)
	-- ========================================================================
	local COLOR_SAFE = Color3.fromRGB(52, 211, 153)
	local COLOR_INCOMING = Color3.fromRGB(251, 191, 36)
	local COLOR_IMMINENT = Color3.fromRGB(248, 72, 72)
	local COLOR_DODGE = Color3.fromRGB(232, 56, 168)

	local vizFolder, vizParts, vizWedges, vizBeams, vizLabels = nil, {}, {}, {}, {}

	local function clearHitboxViz()
		PE.vizCount = 0
		if vizFolder then
			pcall(function()
				vizFolder:Destroy()
			end)
			vizFolder = nil
		end
		table.clear(vizParts)
		table.clear(vizWedges)
		table.clear(vizBeams)
		table.clear(vizLabels)
	end
	PE.clearHitboxViz = clearHitboxViz

	local function ensureVizFolder()
		local cam = Workspace.CurrentCamera
		if not cam then
			return nil
		end
		if vizFolder and vizFolder.Parent == cam then
			return vizFolder
		end
		local ex = cam:FindFirstChild("ClientBoundsViz")
		if ex then
			pcall(function()
				ex:Destroy()
			end)
		end
		vizFolder = Instance.new("Folder")
		vizFolder.Name = "ClientBoundsViz"
		vizFolder.Parent = cam
		table.clear(vizParts)
		table.clear(vizWedges)
		table.clear(vizBeams)
		table.clear(vizLabels)
		return vizFolder
	end

	local function acquireVizPart(idx, shapeEnum, cf, size, color, trans, materialEnum, showBoxOutline)
		local folder = ensureVizFolder()
		if not folder then
			return nil
		end
		local p = vizParts[idx]
		if not p or not p.Parent then
			p = Instance.new("Part")
			p.Name = "HB_" .. tostring(idx)
			p.Anchored = true
			p.CanCollide = false
			p.CanTouch = false
			p.CanQuery = false
			p.CastShadow = false
			p.TopSurface = Enum.SurfaceType.Smooth
			p.BottomSurface = Enum.SurfaceType.Smooth
			local sb = Instance.new("SelectionBox")
			sb.Name = "Outline"
			sb.LineThickness = 0.025
			sb.SurfaceTransparency = 1
			sb.Adornee = p
			sb.Parent = p
			p.Parent = folder
			vizParts[idx] = p
		end
		if p.Shape ~= shapeEnum then
			p.Shape = shapeEnum
		end
		local mat = materialEnum or Enum.Material.SmoothPlastic
		if p.Material ~= mat then
			p.Material = mat
		end
		p.Size = size
		p.CFrame = cf
		p.Color = color
		p.Transparency = trans
		local sb = p:FindFirstChild("Outline")
		if sb then
			if showBoxOutline then
				sb.Color3 = color
				sb.Transparency = 0.12
			else
				sb.Transparency = 1
			end
		end
		return p
	end

	local function acquireVizWedge(idx, cf, size, color, trans)
		local folder = ensureVizFolder()
		if not folder then
			return nil
		end
		local w = vizWedges[idx]
		if not w or not w.Parent then
			w = Instance.new("WedgePart")
			w.Name = "HBW_" .. tostring(idx)
			w.Anchored = true
			w.CanCollide = false
			w.CanTouch = false
			w.CanQuery = false
			w.CastShadow = false
			w.Material = Enum.Material.SmoothPlastic
			w.TopSurface = Enum.SurfaceType.Smooth
			w.BottomSurface = Enum.SurfaceType.Smooth
			w.Parent = folder
			vizWedges[idx] = w
		end
		w.Size = size
		w.CFrame = cf
		w.Color = color
		w.Transparency = trans
		return w
	end

	local function acquireVizBeam(idx, p0, p1, color, width0, width1)
		local folder = ensureVizFolder()
		if not folder then
			return nil
		end
		local rec = vizBeams[idx]
		if not rec or not rec.host or not rec.host.Parent then
			local host = Instance.new("Part")
			host.Name = "HBM_" .. tostring(idx)
			host.Anchored = true
			host.CanCollide = false
			host.CanTouch = false
			host.CanQuery = false
			host.CastShadow = false
			host.Transparency = 1
			host.Size = Vector3.new(0.2, 0.2, 0.2)
			host.CFrame = CFrame.new()
			local a0 = Instance.new("Attachment")
			a0.Name = "A0"
			a0.Parent = host
			local a1 = Instance.new("Attachment")
			a1.Name = "A1"
			a1.Parent = host
			local beam = Instance.new("Beam")
			beam.Name = "Ray"
			beam.Attachment0 = a0
			beam.Attachment1 = a1
			beam.FaceCamera = true
			beam.LightEmission = 0.85
			beam.LightInfluence = 0
			beam.Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0.15),
				NumberSequenceKeypoint.new(1, 0.45),
			})
			beam.Parent = host
			host.Parent = folder
			rec = { host = host, a0 = a0, a1 = a1, beam = beam }
			vizBeams[idx] = rec
		end
		rec.a0.WorldPosition = p0
		rec.a1.WorldPosition = p1
		rec.beam.Color = ColorSequence.new(color)
		rec.beam.Width0 = width0 or 0.22
		rec.beam.Width1 = width1 or 0.14
		rec.beam.Enabled = true
		return rec
	end

	local function rotateFlatY(v, ang)
		local c, s = math.cos(ang), math.sin(ang)
		return Vector3.new(v.X * c + v.Z * s, 0, -v.X * s + v.Z * c)
	end

	local function acquireVizLabel(idx, worldPos, text, color)
		local folder = ensureVizFolder()
		if not folder then
			return nil
		end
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
			bb.Size = UDim2.fromOffset(190, 20)
			bb.StudsOffset = Vector3.new(0, 2.0, 0)
			bb.AlwaysOnTop = true
			bb.MaxDistance = 130
			local lbl = Instance.new("TextLabel")
			lbl.Name = "Txt"
			lbl.BackgroundColor3 = Color3.fromRGB(10, 12, 18)
			lbl.BackgroundTransparency = 0.28
			lbl.Size = UDim2.fromScale(1, 1)
			lbl.Font = Enum.Font.GothamSemibold
			lbl.TextSize = 11
			lbl.TextStrokeTransparency = 0.55
			lbl.Parent = bb
			local cor = Instance.new("UICorner")
			cor.CornerRadius = UDim.new(0, 5)
			cor.Parent = lbl
			local st = Instance.new("UIStroke")
			st.Name = "Border"
			st.Thickness = 1
			st.Transparency = 0.35
			st.Parent = lbl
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
			local st = lbl:FindFirstChild("Border")
			if st then
				st.Color = color
			end
		end
		return h
	end

	local function pickThreatVisualStyle(inHitbox, eta, forceDodge)
		if forceDodge then
			return COLOR_DODGE, inHitbox and 0.68 or 0.80, "DODGE"
		end
		if inHitbox then
			if eta <= 0.35 then
				return COLOR_IMMINENT, 0.68, "PARRY"
			end
			return COLOR_INCOMING, 0.76, "IN"
		end
		return COLOR_SAFE, 0.85, "SAFE"
	end

	local function renderHitboxVisualizer(now)
		if not S.parry.visualizer then
			if vizFolder then
				clearHitboxViz()
			end
			return
		end
		local myHrp = getHRP()
		if not myHrp then
			if vizFolder then
				clearHitboxViz()
			end
			return
		end

		local entries = {}
		local seenTracks = {}
		for _, item in ipairs(PE.pending) do
			if not item.cancelled and item.geometry and (item.isProjectile or not item.attacker or allowed(item.attacker)) then
				local eta = item.hitAt - now
				if eta >= -0.05 and eta <= 2.4 then
					if item.track then
						seenTracks[item.track] = true
					end
					local g = item.geometry
					if item.hitSpec and item.hitSpec.chargeStart and item.track and item.attacker and not item.origin then
						g = resolveHitGeometry(item.attacker, item.hitSpec, item.track.TimePosition)
					end
					table.insert(entries, {
						attacker = item.attacker,
						origin = item.origin,
						direction = item.direction,
						impactPos = item.impactPos,
						geometry = g,
						eta = eta,
						forceDodge = item.forceDodge == true or item.actionType == "Dodge",
						isProjectile = item.isProjectile == true,
						label = cleanMoveName(item.label or item.source or item.animName, "Attack"),
					})
				end
			end
		end

		-- Also preview upcoming track hits even if AP toggle is off (so user can inspect hitboxes)
		for track, state in pairs(tracks) do
			if not seenTracks[track] and track.IsPlaying and track.Speed > 0 and allowed(state.actor) then
				local resolved = type(PE.resolveAnim) == "function" and PE.resolveAnim(state.id, track, state.actor) or nil
				local hitList = resolved and resolved.hits
				if not hitList or #hitList == 0 then
					local getHits = PE.getAnimTimingHits or PE.getBossOverrideHits
					local overrideHits = getHits and getHits(state.id, state.actor)
					local clip = PE.clips[state.id]
					hitList = (overrideHits and #overrideHits > 0 and overrideHits) or (clip and clip.hits and #clip.hits > 0 and clip.hits)
				end
				if hitList then
					for _, hit in ipairs(hitList) do
						local eta = (hit.at - track.TimePosition) / track.Speed
						if eta >= -0.05 and eta <= 2.4 then
							local g, _, origin, direction = resolveHitGeometry(state.actor, hit, track.TimePosition)
							if g then
								table.insert(entries, {
									attacker = state.actor,
									origin = origin,
									direction = direction,
									geometry = g,
									eta = eta,
									forceDodge = hit.forceDodge == true or hit.unblockable == true or hit.actionType == "Dodge",
									isProjectile = false,
									label = cleanMoveName(hit.label or hit.marker or state.name, state.name),
								})
							end
						end
					end
				end
			end
		end

		local pIdx, wIdx, bIdx, lIdx = 0, 0, 0, 0
		local pad = tonumber(S.parry.hitboxPadding) or 0.5
		local maxVisRange = (S.parry.range or 32) + 35
		local drawCap = math.min(#entries, 12)
		local neonMat = Enum.Material.Neon
		local solidMat = Enum.Material.SmoothPlastic
		local showLabels = S.parry.hitboxShowLabels ~= false

		for i = 1, drawCap do
			local e = entries[i]
			local a = e.attacker and root(e.attacker) or nil
			local f = e.attacker and facing(e.attacker) or nil
			local origin = e.origin or (a and a.Position)
			local forward = e.direction or f or Vector3.new(0, 0, -1)
			if origin and forward then
				local dist = (myHrp.Position - origin).Magnitude
				local g = e.geometry
				if dist <= maxVisRange + (g.range or 0) then
					local right = Vector3.new(-forward.Z, 0, forward.X)
					local delta = myHrp.Position - origin
					local halfH = resolveHitHalfHeight(g)
					local fullH = halfH * 2
					local inHitbox = e.isProjectile
						or (S.parry.hitboxCheck == false and (math.abs(delta.Y) <= halfH and dist <= (g.range or 0) + pad))
						or inside(g, delta:Dot(forward), delta:Dot(right), delta.Y, pad)
					local color, fillTrans, badge = pickThreatVisualStyle(inHitbox, e.eta or 1, e.forceDodge)
					local r = math.max(1, (g.range or 6) + pad)
					local off = g.offset or 0
					local botY = origin.Y - halfH + 0.08
					local shape = g.shape or "cone"

					if shape == "ray" or e.isProjectile then
						-- Sleek projectile trajectory Beam + impact sphere
						local targetPt = e.impactPos or (origin + forward * r)
						bIdx = bIdx + 1
						acquireVizBeam(bIdx, origin, targetPt, color, 0.24, 0.14)
						local impR = math.max(1.2, (g.radius or 1.6))
						pIdx = pIdx + 1
						acquireVizPart(pIdx, Enum.PartType.Ball, CFrame.new(targetPt), Vector3.new(impR * 2, impR * 2, impR * 2), color, fillTrans, solidMat, false)
					elseif shape == "sphere" then
						local center = origin + forward * off
						pIdx = pIdx + 1
						acquireVizPart(pIdx, Enum.PartType.Ball, CFrame.new(center), Vector3.new(r * 2, r * 2, r * 2), color, fillTrans, solidMat, false)
					elseif shape == "circle" then
						-- Crisp cylinder fill + sleek thin ground ring (0.08 thickness)
						local center = origin + forward * off
						local cylRot = CFrame.Angles(0, 0, math.rad(90))
						pIdx = pIdx + 1
						acquireVizPart(pIdx, Enum.PartType.Cylinder, CFrame.new(center) * cylRot, Vector3.new(fullH, r * 2, r * 2), color, fillTrans, solidMat, false)
						pIdx = pIdx + 1
						acquireVizPart(pIdx, Enum.PartType.Cylinder, CFrame.new(center.X, botY, center.Z) * cylRot, Vector3.new(0.08, r * 2, r * 2), color, 0.30, neonMat, false)
					elseif shape == "lane" or shape == "obb" or shape == "capsule" then
						local w = (g.width or ((g.radius or 2.5) * 2)) + pad * 2
						local laneLen = math.max(1, (g.range or 10) + pad * 2)
						local center = origin + forward * (off + ((g.range or 10) * 0.5))
						local boxCF = CFrame.lookAt(center, center + forward)
						pIdx = pIdx + 1
						acquireVizPart(pIdx, Enum.PartType.Block, boxCF, Vector3.new(w, fullH, laneLen), color, fillTrans, solidMat, true)
						local botCenter = Vector3.new(center.X, botY, center.Z)
						pIdx = pIdx + 1
						acquireVizPart(pIdx, Enum.PartType.Block, CFrame.lookAt(botCenter, botCenter + forward), Vector3.new(w, 0.08, laneLen), color, 0.30, neonMat, false)
					else
						-- Smooth multi-slice cone sector + ultra-clean thin neon perimeter (0.08)
						local coneOrigin = origin + forward * off
						local angDeg = math.clamp(g.angle or 135, 15, 350)
						local halfAng = math.rad(angDeg * 0.5)
						local slices = math.clamp(math.ceil(angDeg / 30), 2, 8)
						local sliceAng = (halfAng * 2) / slices
						local halfSlice = sliceAng * 0.5
						local segLen = r * math.cos(halfSlice)
						local segHalfW = r * math.sin(halfSlice)
						local botOrigin = Vector3.new(coneOrigin.X, botY, coneOrigin.Z)

						for sIdx = 1, slices do
							local a0 = -halfAng + (sIdx - 1) * sliceAng
							local a1 = a0 + sliceAng
							local am = (a0 + a1) * 0.5
							local sDir = rotateFlatY(forward, am)
							local sRight = Vector3.new(-sDir.Z, 0, sDir.X)

							local posR = coneOrigin + sDir * (segLen * 0.5) + sRight * (segHalfW * 0.5)
							wIdx = wIdx + 1
							acquireVizWedge(wIdx, CFrame.fromMatrix(posR, Vector3.yAxis, sRight, sDir), Vector3.new(fullH, segHalfW, segLen), color, fillTrans)

							local posL = coneOrigin + sDir * (segLen * 0.5) - sRight * (segHalfW * 0.5)
							wIdx = wIdx + 1
							acquireVizWedge(wIdx, CFrame.fromMatrix(posL, -Vector3.yAxis, -sRight, sDir), Vector3.new(fullH, segHalfW, segLen), color, fillTrans)

							local ptA = botOrigin + rotateFlatY(forward, a0) * r
							local ptB = botOrigin + rotateFlatY(forward, a1) * r
							local chord = ptB - ptA
							if chord.Magnitude > 0.05 then
								local mid = (ptA + ptB) * 0.5
								pIdx = pIdx + 1
								acquireVizPart(pIdx, Enum.PartType.Block, CFrame.lookAt(mid, ptB), Vector3.new(0.08, 0.08, chord.Magnitude), color, 0.18, neonMat, false)
							end
						end

						if angDeg < 350 then
							for _, edgeAng in ipairs({ -halfAng, halfAng }) do
								local eDir = rotateFlatY(forward, edgeAng)
								local railMid = botOrigin + eDir * (r * 0.5)
								pIdx = pIdx + 1
								acquireVizPart(pIdx, Enum.PartType.Block, CFrame.lookAt(railMid, railMid + eDir), Vector3.new(0.08, 0.08, r), color, 0.18, neonMat, false)
							end
						end
					end

					if showLabels then
						lIdx = lIdx + 1
						local msLeft = math.max(0, math.floor((e.eta or 0) * 1000))
						local tag = ("%s · %dms · %s"):format(e.label, msLeft, badge)
						local lblPos = (e.isProjectile and e.impactPos)
								and (e.impactPos + Vector3.new(0, 2.2, 0))
							or Vector3.new(origin.X, origin.Y + halfH + 1.0, origin.Z)
						acquireVizLabel(lIdx, lblPos, tag, color)
					end
				end
			end
		end

		PE.vizCount = drawCap
		for k = pIdx + 1, #vizParts do
			local p = vizParts[k]
			if p and p.Parent then
				p.Transparency = 1
				local sb = p:FindFirstChild("Outline")
				if sb then
					sb.Transparency = 1
				end
			end
		end
		for k = wIdx + 1, #vizWedges do
			local w = vizWedges[k]
			if w and w.Parent then
				w.Transparency = 1
			end
		end
		for k = bIdx + 1, #vizBeams do
			local rec = vizBeams[k]
			if rec and rec.beam then
				rec.beam.Enabled = false
			end
		end
		for k = lIdx + 1, #vizLabels do
			local h = vizLabels[k]
			local bb = h and h:FindFirstChild("Tag")
			if bb then
				bb.Enabled = false
			end
		end
	end

	-- ========================================================================
	-- MAIN RENDERSTEPPED (VISUALIZER + FACE ATTACKER) & HEARTBEAT (TIMING LOOP)
	-- ========================================================================
	local vizWasActive = false
	regConn(RunService.RenderStepped:Connect(function()
		if not isAliveEpoch() then
			return
		end
		local wantViz = S.parry.visualizer == true
		if not wantViz and not vizWasActive and not faceTarget then
			return
		end
		local now = os.clock()
		if wantViz or vizWasActive then
			renderHitboxVisualizer(now)
			vizWasActive = wantViz
		end
		if not faceTarget then
			return
		end
		if manualF or not S.parry.enabled or now >= faceUntil then
			releaseFace()
			return
		end
		if ClientCtx.isGroundedMovement and ClientCtx.isGroundedMovement() then
			return
		end
		local r, a = getHRP(), root(faceTarget)
		if not r or not a then
			releaseFace()
			return
		end
		local look = Vector3.new(a.Position.X, r.Position.Y, a.Position.Z)
		if (look - r.Position).Magnitude > 0.1 then
			if type(ClientCtx.recordHubCommand) == "function" then
				ClientCtx.recordHubCommand("snapCFrame", r.Position, r.Position)
			end
			r.CFrame = CFrame.lookAt(r.Position, look)
		end
	end))

	local nextSample = 0
	regConn(RunService.Heartbeat:Connect(function()
		if not isAliveEpoch() then
			return
		end
		local parryOn = S.parry.enabled == true
		local recordOn = S.parry.recording == true
		local vizOn = S.parry.visualizer == true
		local now = os.clock()

		if blockUID and (not parryOn or now >= releaseAt or blockChar ~= getChar()) then
			releaseBlock()
		end

		if parryOn or vizOn then
			updateProjectiles(now)
		end

		if not parryOn and not recordOn and #PE.pending == 0 then
			return
		end

		local doSample = recordOn and now >= nextSample
		if not parryOn and not doSample and #PE.pending == 0 then
			return
		end

		local observedPing = parryOn and ping() or 0
		local net = (parryOn and S.parry.pingComp) and observedPing or 0

		for track, state in pairs(tracks) do
			if track.IsPlaying and allowed(state.actor) then
				if parryOn then
					if track.TimePosition + 0.05 < state.lastPos then
						table.clear(state.done)
					end
					state.lastPos = track.TimePosition
					local castKey = state.actor:GetAttribute("MobCastKey")
					local curClip = PE.clips[state.id]
					if state.resolvedHits == nil or state.resolvedCastKey ~= castKey or state.resolvedClipRef ~= curClip then
						state.resolvedCastKey = castKey
						state.resolvedClipRef = curClip
						state.skipFallback = false
						local hits = nil
						if type(PE.resolveAnim) == "function" then
							local res = PE.resolveAnim(state.id, track, state.actor)
							if res then
								if res.isPassive or res.isNonStrike then
									state.skipFallback = true
								elseif res.hits and #res.hits > 0 then
									hits = res.hits
								end
							end
						end
						if not hits and not state.skipFallback then
							local getHits = PE.getAnimTimingHits or PE.getBossOverrideHits
							hits = (getHits and getHits(state.id, state.actor)) or nil
						end
						state.resolvedHits = (hits and #hits > 0) and hits or false
					end
					local resolvedHits = state.resolvedHits or nil
					local clip = (not resolvedHits and not state.skipFallback) and curClip or nil
					if resolvedHits and #resolvedHits > 0 then
						for i, hit in ipairs(resolvedHits) do
							enqueue(state, hit, i)
						end
					elseif clip and clip.hits and #clip.hits > 0 then
						for i, hit in ipairs(clip.hits) do
							enqueue(state, hit, i)
						end
					elseif not state.skipFallback then
						enqueueFallback(state)
					end
				end
				if doSample then
					local c = context(state)
					if c.dist and c.dist <= (S.parry.range or 32) then
						PE.capture("TRACK_SAMPLE", c)
					end
				end
			end
		end

		if doSample then
			nextSample = now + 0.05
		end
		if #PE.pending == 0 then
			return
		end

		local chosen
		for i = #PE.pending, 1, -1 do
			local item = PE.pending[i]
			if item.track and item.markerAt and item.track.Speed > 0 then
				local flight = 0
				if item.projSpeed and item.projSpeed > 0 and item.attacker then
					local a, m = root(item.attacker), getHRP()
					if a and m then
						local d = (m.Position - a.Position).Magnitude
						if d > 8 then
							flight = math.clamp((d - 6) / item.projSpeed, 0, 0.40)
						end
					end
				end
				item.hitAt = now + (item.markerAt - item.track.TimePosition) / item.track.Speed + flight
			end

			local trackDead = (not item.fromTelegraph and not item.isProjectile)
				and (not item.track or not item.track.IsPlaying or item.track.Speed <= 0)
			local attackerDead = item.attacker ~= nil and not allowed(item.attacker)
			local projDead = item.isProjectile and (not item.projectile or not item.projectile.Parent)
			local missingOrigin = (not item.attacker) and (not item.origin) and (not item.isProjectile)

			if
				not S.parry.enabled
				or item.cancelled
				or attackerDead
				or projDead
				or missingOrigin
				or trackDead
				or now > item.hitAt + 0.03
			then
				if item.state and (item.cancelled or now > item.hitAt + 0.03) then
					item.state.done[item.strike] = true
				end
				if not attackerDead and not item.cancelled and now > item.hitAt + 0.03 and (item.multiHitsLeft or 1) > 1 then
					scheduleMultiFollowup(item, now)
				end
				table.remove(PE.pending, i)
			else
				local eta = item.hitAt - now
				local lead = (S.parry.leadMs or 55) / 1000
					+ net
					- (S.parry.timingOffset or 0)
					- (S.parry.reactionDelay or 0)
				if item.isProjectile then
					lead = lead + 0.025
				end
				if
					eta <= lead
					and threatInside(item, math.max(eta, 0))
					and (not chosen or item.hitAt < chosen.hitAt)
				then
					chosen = item
				end
			end
		end

		if parryOn and chosen and executeDefense(chosen, now) then
			chosen.cancelled = true
			if chosen.state then
				chosen.state.done[chosen.strike] = true
			end
			if (chosen.multiHitsLeft or 1) > 1 then
				scheduleMultiFollowup(chosen, now)
			end
		end
	end))

	-- ========================================================================
	-- STATUS & SELF-TEST (PURE LOGIC CHECKS)
	-- ========================================================================
	function PE.status()
		local count, active, projs = 0, 0, 0
		for _ in pairs(models) do
			count = count + 1
		end
		for _ in pairs(tracks) do
			active = active + 1
		end
		for _ in pairs(projTrackers) do
			projs = projs + 1
		end
		return {
			version = S.version,
			enabled = S.parry.enabled,
			recording = S.parry.recording,
			catalog = PE.catalogCount,
			watched = count,
			activeTracks = active,
			activeProjectiles = projs,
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
		check("sphere 3D", inside({ shape = "sphere", range = 5 }, 3, 0, 3, 0) and not inside({ shape = "sphere", range = 5 }, 4, 4, 4, 0))
		check("obb 3D", inside({ shape = "obb", range = 10, width = 4, halfHeight = 3 }, 5, 1.5, 2, 0) and not inside({ shape = "obb", range = 10, width = 4, halfHeight = 3 }, 5, 3.5, 0, 0))
		check("capsule/ray", inside({ shape = "capsule", range = 12, radius = 2 }, 6, 1.5, 0, 0) and not inside({ shape = "capsule", range = 12, radius = 2 }, 6, 4, 0, 0))

		local ttcHit = computeProjectileTTC(Vector3.new(0, 5, 30), Vector3.new(0, 0, -60), 1, Vector3.new(0, 5, 0), Vector3.zero, 2.5, 2.0)
		check("projectile TTC direct hit", ttcHit.hits == true and ttcHit.ttc > 0.35 and ttcHit.ttc < 0.55)
		local ttcMiss = computeProjectileTTC(Vector3.new(12, 5, 30), Vector3.new(0, 0, -60), 1, Vector3.new(0, 5, 0), Vector3.zero, 2.5, 2.0)
		check("projectile TTC miss", ttcMiss.hits == false)
		local ttcAway = computeProjectileTTC(Vector3.new(0, 5, 30), Vector3.new(0, 0, 60), 1, Vector3.new(0, 5, 0), Vector3.zero, 2.5, 2.0)
		check("projectile TTC moving away", ttcAway.hits == false)

		local q, enabled, oldNotif = PE.pending, S.parry.enabled, S.parry.notifyResponse
		PE.pending = {}
		S.parry.enabled = true
		S.parry.notifyResponse = true
		local actor = {}
		enqueueThreat({ attacker = actor, attackId = "a", laneKey = "a", priority = 2, hitAt = 10, source = "A" })
		enqueueThreat({ attacker = actor, attackId = "a", laneKey = "a", priority = 3, hitAt = 11, source = "B" })
		check("priority upgrade", #PE.pending == 1 and PE.pending[1].hitAt == 11)
		enqueueThreat({ attacker = actor, attackId = "b", laneKey = "b", priority = 2, hitAt = 11.1, source = "Second strike" })
		check("multi-hit lane preserved", #PE.pending == 2)
		notifState.lastAnyAt, notifState.lastTextAt = -10, -10
		table.clear(notifState.lastByKind)
		local okN1, msg1 = notifyResponse("PARRY", "Goblin Warrior", "Slash", 0.14, nil, true)
		local okN2 = notifyResponse("PARRY", "Goblin Warrior", "Slash", 0.14, nil, true)
		check("notify throttle", okN1 == true and type(msg1) == "string" and okN2 == false)
		PE.pending = q
		S.parry.enabled = enabled
		S.parry.notifyResponse = oldNotif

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
			healthConn = nil
		end
		for model in pairs(models) do
			unhookModel(model)
		end
		table.clear(projTrackers)
		table.clear(projFolders)
		table.clear(folders)
		table.clear(PE.pending)
	end)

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
		local isSpiritClashing = char and char:GetAttribute("FS_Clash") == true
		if isClashing or isSpiritClashing then
			local now = os.clock()
			if (now - lastClashNotifyAt) >= 3.0 then
				lastClashNotifyAt = now
				notifyResponse("CLASH", "Clash", isSpiritClashing and "Spirit Clash" or "PowerClash")
			end
			if isClashing then
				local rem = ReplicatedStorage:FindFirstChild("PowerClashRemote")
				if rem then
					pcall(function()
						rem:FireServer("Mash")
					end)
					PE.hudDirty = true
				end
			end
			if isSpiritClashing then
				local addonIn = getAddonRemote("AddonInput")
				if addonIn then
					pcall(function()
						addonIn:FireServer("Spirit", "mash", 1, nil)
					end)
					PE.hudDirty = true
				end
			end
			local rate = math.clamp(tonumber(S.parry.clashRate) or 24, 5, 45)
			task.wait(1 / rate)
		else
			task.wait(0.15)
		end
	end)

	-- Wrap RojoClient.QteKit.Run cleanly + restore on Unload
	do
		local ps = LocalPlayer:FindFirstChild("PlayerScripts")
		local rc = ps and ps:FindFirstChild("RojoClient")
		local qteMod = rc and rc:FindFirstChild("QteKit")
		if qteMod then
			local ok, QteKit = pcall(require, qteMod)
			if ok and type(QteKit) == "table" and type(QteKit.Run) == "function" then
				local origRun = QteKit.Run
				QteKit.Run = function(opts)
					local title = type(opts) == "table" and tostring(opts.Title or "") or ""
					local isSpiderQte = (title == "BREAK FREE!")
					local isFishQte = (title == "REEL IT IN!" or title == "IT'S A BIG ONE!")
					local shouldSolve = isAliveEpoch()
						and (
							S.parry.autoQte
							or (isSpiderQte and S.farm.autoSpiderUnleash)
							or (isFishQte and S.fish.enabled and S.fish.autoReel)
						)
					if not shouldSolve then
						return origRun(opts)
					end
					local cnt = (type(opts) == "table" and tonumber(opts.Count)) or 3
					PE.pushLog(
						"QTE",
						isSpiderQte and "SpiderAmbush" or (isFishQte and "Fishing" or "QteKit"),
						title ~= "" and title or "Prompt",
						("Auto x%d"):format(cnt)
					)
					if not isFishQte then
						notifyResponse("QTE", "QTE", title ~= "" and title or "Prompt")
					end
					if S.parry.qteInstant or isSpiderQte or isFishQte then
						if isFishQte and ClientCtx.FishState then
							ClientCtx.FishState._qteActive = true
							ClientCtx.FishState.isReeling = true
							ClientCtx.FishState.status = (title == "IT'S A BIG ONE!") and "Reeling Big Fish..." or "Reeling..."
						end
						local stepWait = isFishQte and 0.26 or 0.06
						if type(opts) == "table" and type(opts.OnStep) == "function" then
							for i = 1, cnt do
								if not isAliveEpoch() then
									break
								end
								pcall(opts.OnStep, i, true)
								task.wait(stepWait)
							end
						else
							task.wait(isFishQte and (cnt * stepWait) or 0.15)
						end
						if isFishQte and type(opts) == "table" and opts.Shake == true and isAliveEpoch() then
							task.wait(0.65)
						end
						if isFishQte and ClientCtx.FishState then
							ClientCtx.FishState._qteHandledAt = os.clock()
							ClientCtx.FishState._qteActive = false
							task.delay(0.60, function()
								if ClientCtx.FishState and not ClientCtx.FishState._qteActive then
									ClientCtx.FishState.isReeling = false
								end
							end)
						end
						return true
					end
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

	-- Direct SpiderAmbush unleash handler
	do
		local spiderRem = getAddonRemote("SpiderAmbush")
		if spiderRem and spiderRem:IsA("RemoteEvent") then
			local spiderGrabbed = false
			local spiderSeq = 0
			local ps = LocalPlayer:FindFirstChild("PlayerScripts")
			local rc = ps and ps:FindFirstChild("RojoClient")
			local qteMod = rc and rc:FindFirstChild("QteKit")
			local okQ, qteRef = pcall(function()
				return qteMod and require(qteMod) or nil
			end)
			if not okQ then
				qteRef = nil
			end

			regConn(spiderRem.OnClientEvent:Connect(function(action)
				if not isAliveEpoch() then
					return
				end
				if action == "Grabbed" then
					spiderGrabbed = true
					spiderSeq += 1
					local mySeq = spiderSeq
					if not S.farm.autoSpiderUnleash then
						return
					end
					PE.pushLog("QTE", "SpiderAmbush", "Grabbed", "Auto Struggle")
					notifyResponse("QTE", "SpiderAmbush", "Auto Struggle")
					task.spawn(function()
						for _ = 1, 28 do
							if not isAliveEpoch() or not spiderGrabbed or spiderSeq ~= mySeq or not S.farm.autoSpiderUnleash or not isLocalAlive() then
								break
							end
							pcall(function()
								spiderRem:FireServer("Struggle", true)
							end)
							if type(qteRef) == "table" and qteRef.Active and type(qteRef.Cancel) == "function" then
								pcall(qteRef.Cancel)
							end
							task.wait(0.09)
						end
					end)
				elseif action == "Released" then
					spiderGrabbed = false
					spiderSeq += 1
				end
			end))
			regCleanup(function()
				spiderGrabbed = false
				spiderSeq += 1
			end)
		end
	end

	-- ========================================================================
	-- FLOATING DRAGGABLE MILLISECOND EVENT LOG HUD (ClientTimingHud)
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
		sg.Name = "ClientTimingHud"
		sg.ResetOnSpawn = false
		sg.IgnoreGuiInset = true
		sg.DisplayOrder = 45
		sg.Enabled = (S.parry.logHud == true)
		sg:SetAttribute("FluffyOwner", "Eldforge")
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
			PE.clearLogs()
			PE.hudDirty = true
		end)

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
						if
							entry.kind == "PERF-B"
							or entry.kind == "PERF-D"
							or entry.kind == "PERFECT_BLOCK"
							or entry.kind == "PERFECT_DODGE"
							or entry.kind == "PARRY"
							or entry.kind == "EVADE"
						then
							lbl.TextColor3 = Color3.fromRGB(163, 230, 53)
						elseif entry.kind == "BREAK" or entry.kind == "GUARD_BREAK" or entry.kind == "HIT" then
							lbl.TextColor3 = Color3.fromRGB(248, 113, 113)
						elseif entry.kind == "TELE" or entry.kind == "CAST" or entry.kind == "DEF_BLK" or entry.kind == "DEF_DDG" then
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
-- FLUFFY — 05 TARGET TRACKING & PROGRESSION
-- ============================================================================
do
    local S              = ClientCtx.S
    local isAliveEpoch   = ClientCtx.isAliveEpoch
    local regConn        = ClientCtx.regConn
    local regCleanup     = ClientCtx.regCleanup
    local spawnLoop      = ClientCtx.spawnLoop
    local getChar        = ClientCtx.getChar
    local getHRP         = ClientCtx.getHRP
    local getHum         = ClientCtx.getHum
    local getModelPos    = ClientCtx.getModelPos
    local getMobHP       = ClientCtx.getMobHP
    local isMobAlive     = ClientCtx.isMobAlive
    local isBossModel    = ClientCtx.isBossModel
    local getMobDisplayName = ClientCtx.getMobDisplayName
    local getAllMobs      = ClientCtx.getAllMobs
    local isLocalAlive   = ClientCtx.isLocalAlive
    local getPingSec     = ClientCtx.getPingSec
    local getEvents      = ClientCtx.getEvents
    local getAddonRemote = ClientCtx.getAddonRemote
    local getStatVal     = ClientCtx.getStatVal
    local notify         = ClientCtx.notify

    local LockState = {
        target = nil,
        targetName = "None",
        aimPos = nil,
        dist = 0,
        hpPct = 0,
    }
    ClientCtx.LockState = LockState

    -- Native ScreenGui overlay for FOV circle, Reticle, and Tracer (works on all executors/renderers)
    local lockOverlayGui = nil
    local fovFrame, fovStroke, reticleFrame, tracerFrame = nil, nil, nil, nil
    local function ensureLockOverlay()
        if lockOverlayGui and lockOverlayGui.Parent then return lockOverlayGui end
        local parent = nil
        if type(gethui) == "function" then
            local okH, hui = pcall(gethui)
            if okH and hui then parent = hui end
        end
        if not parent then
            parent = pcall(function() return CoreGui.Name end) and CoreGui or LocalPlayer:FindFirstChild("PlayerGui")
        end
        if not parent then return nil end

        local sg = Instance.new("ScreenGui")
        sg.Name = "ClientLockOverlay"
        sg.ResetOnSpawn = false
        sg.IgnoreGuiInset = true
        sg.DisplayOrder = 105
        sg.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
        pcall(function() sg:SetAttribute("FluffyOwner", "Eldforge") end)
        sg.Parent = parent
        lockOverlayGui = sg

        fovFrame = Instance.new("Frame")
        fovFrame.BackgroundTransparency = 1
        fovFrame.BorderSizePixel = 0
        fovFrame.AnchorPoint = Vector2.new(0.5, 0.5)
        fovFrame.Visible = false
        fovFrame.Parent = sg
        Instance.new("UICorner", fovFrame).CornerRadius = UDim.new(1, 0)
        fovStroke = Instance.new("UIStroke")
        fovStroke.Thickness = 1.4
        fovStroke.Color = Color3.fromRGB(210, 214, 224)
        fovStroke.Transparency = 0.25
        fovStroke.Parent = fovFrame

        reticleFrame = Instance.new("Frame")
        reticleFrame.BackgroundTransparency = 1
        reticleFrame.BorderSizePixel = 0
        reticleFrame.AnchorPoint = Vector2.new(0.5, 0.5)
        reticleFrame.Size = UDim2.fromOffset(22, 22)
        reticleFrame.Visible = false
        reticleFrame.Parent = sg
        local rStroke = Instance.new("UIStroke")
        rStroke.Thickness = 1.8
        rStroke.Color = Color3.fromRGB(251, 191, 36)
        rStroke.Parent = reticleFrame

        tracerFrame = Instance.new("Frame")
        tracerFrame.BorderSizePixel = 0
        tracerFrame.AnchorPoint = Vector2.new(0.5, 0.5)
        tracerFrame.BackgroundColor3 = Color3.fromRGB(163, 230, 53)
        tracerFrame.BackgroundTransparency = 0.15
        tracerFrame.Visible = false
        tracerFrame.Parent = sg

        return sg
    end

    local lockHighlight = nil
    local function clearLockVisuals()
        if lockHighlight then pcall(function() lockHighlight:Destroy() end); lockHighlight = nil end
        if fovFrame then fovFrame.Visible = false end
        if tracerFrame then tracerFrame.Visible = false end
        if reticleFrame then reticleFrame.Visible = false end
    end
    regCleanup(function()
        if lockHighlight then pcall(function() lockHighlight:Destroy() end) end
        if lockOverlayGui then pcall(function() lockOverlayGui:Destroy() end); lockOverlayGui = nil end
    end)

    -- Compact Lock-On Target Banner HUD
    local bannerGui, bannerTitle, bannerHpFill = nil, nil, nil
    local function ensureBanner()
        if bannerGui and bannerGui.Parent then return bannerGui end
        local parent = pcall(function() return CoreGui.Name end) and CoreGui or LocalPlayer:WaitForChild("PlayerGui")
        local sg = Instance.new("ScreenGui")
        sg.Name = "ClientLockBanner"
        sg.ResetOnSpawn = false
        sg.Enabled = false
        sg:SetAttribute("FluffyOwner", "Eldforge")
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
        if S.lockon.silentAim and S.farm and S.farm.bowHeadshot ~= false then
            local uid = ClientCtx.getEquippedToolInfo and (ClientCtx.getEquippedToolInfo() or LocalPlayer:GetAttribute("EqWeapon"))
            if ClientCtx.getWeaponCategory and ClientCtx.getWeaponCategory(uid) == "Bow" then
                pref = "Head"
            end
        end
        if pref == "Head" then
            return model:FindFirstChild("Head") or model:FindFirstChild("HumanoidRootPart") or model.PrimaryPart
        elseif pref == "Torso" then
            return model:FindFirstChild("UpperTorso") or model:FindFirstChild("Torso") or model:FindFirstChild("HumanoidRootPart") or model.PrimaryPart
        end
        return model:FindFirstChild("HumanoidRootPart") or model.PrimaryPart or model:FindFirstChild("Head") or model:FindFirstChildWhichIsA("BasePart")
    end

    -- Async friend cache so RenderStepped lock-on never yields on IsFriendsWith
    local friendCache = {}
    local function cacheFriendStatus(plr)
        if not plr or plr == LocalPlayer or friendCache[plr.UserId] ~= nil then return end
        friendCache[plr.UserId] = false
        task.spawn(function()
            local okFr, isFr = pcall(function() return LocalPlayer:IsFriendsWith(plr.UserId) end)
            if okFr and isAliveEpoch() then
                friendCache[plr.UserId] = (isFr == true)
            end
        end)
    end
    for _, plr in ipairs(Players:GetPlayers()) do cacheFriendStatus(plr) end
    regConn(Players.PlayerAdded:Connect(cacheFriendStatus))
    regConn(Players.PlayerRemoving:Connect(function(plr)
        if plr then friendCache[plr.UserId] = nil end
    end))

    local function isTargetValid(model)
        if not model or not model.Parent or model == getChar() then return false end
        local plr = Players:GetPlayerFromCharacter(model)
        local pool = S.lockon.pool
        if plr then
            if pool == "Mobs Only" or pool == "Bosses Only" then return false end
            if S.lockon.ignoreFriends then
                if friendCache[plr.UserId] == nil then cacheFriendStatus(plr) end
                if friendCache[plr.UserId] == true then return false end
            end
            if S.lockon.ignoreGuild then
                local myG = LocalPlayer:GetAttribute("GuildId") or LocalPlayer:GetAttribute("Guild")
                local thG = plr:GetAttribute("GuildId") or plr:GetAttribute("Guild")
                if myG and myG ~= "" and myG == thG then return false end
            end
            if S.lockon.ignoreParty ~= false then
                local myParty = LocalPlayer:GetAttribute("PartyK0412c")
                local thParty = plr:GetAttribute("PartyK0412c")
                if myParty and myParty ~= "" and myParty == thParty then return false end
                local myTeam = LocalPlayer:GetAttribute("WarTeam")
                local thTeam = plr:GetAttribute("WarTeam")
                if myTeam and myTeam ~= "" and myTeam == thTeam then return false end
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

    local losRayParams = nil
    local function hasLineOfSight(part)
        if not S.lockon.losCheck or not part then return true end
        local cam = Workspace.CurrentCamera
        if not cam then return true end
        if not losRayParams then
            losRayParams = RaycastParams.new()
            losRayParams.FilterType = Enum.RaycastFilterType.Exclude
        end
        losRayParams.FilterDescendantsInstances = { getChar(), part.Parent }
        local dir = part.Position - cam.CFrame.Position
        local hit = Workspace:Raycast(cam.CFrame.Position, dir, losRayParams)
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

    -- Track actual manual bow hold duration so Silent Aim uses true arrow speed (80..400) even on partial draws
    local _manualBowHoldStart = nil
    do
        local lr = shared and shared.localReplication
        if type(lr) == "table" and type(lr.connect) == "function" then
            local okLr, conn = pcall(function()
                return lr:connect("archer.bow_holding", function(holding)
                    if not isAliveEpoch() then return end
                    _manualBowHoldStart = holding and os.clock() or nil
                end)
            end)
            if okLr and conn ~= nil then
                if type(conn) == "function" then
                    regCleanup(function() pcall(conn) end)
                elseif type(conn) == "table" or typeof(conn) == "RBXScriptConnection" then
                    if type(conn.Disconnect) == "function" then
                        regConn(conn)
                    elseif type(conn.disconnect) == "function" then
                        regCleanup(function() pcall(function() conn:disconnect() end) end)
                    end
                end
            end
        end
    end

    local function getPredictedPosition(model)
        local part = getAimPartInst(model)
        if not part then return nil end
        local pos = part.Position
        local hrp = getHRP()
        local origin = hrp and (hrp.Position + Vector3.new(0, 1.4, 0)) or pos
        local uid = ClientCtx.getEquippedToolInfo and (ClientCtx.getEquippedToolInfo() or LocalPlayer:GetAttribute("EqWeapon"))
        local isBow = ClientCtx.getWeaponCategory and (ClientCtx.getWeaponCategory(uid) == "Bow")

        local rawDist = (pos - origin).Magnitude
        if isBow and part.Name == "Head" and rawDist <= 14 then
            local torso = model:FindFirstChild("UpperTorso") or model:FindFirstChild("Torso")
            if torso and torso:IsA("BasePart") then
                pos = pos:Lerp(torso.Position, 0.28)
            end
        end
        local dist = (pos - origin).Magnitude

        local flightT
        if isBow then
            local heldSec = _manualBowHoldStart and (os.clock() - _manualBowHoldStart) or (tonumber(S.farm and S.farm.bowChargeSec) or 1.40)
            local cFrac = math.clamp(heldSec / 1.4, 0, 1)
            local arrowSpd = 80 + (400 - 80) * cFrac
            flightT = math.clamp(dist / arrowSpd, 0.005, 0.45)
        else
            flightT = math.clamp(dist / 160, 0.01, 0.35)
        end

        if S.lockon.predict then
            local vel = part.AssemblyLinearVelocity
            if vel.Magnitude < 160 then
                local pingScale = math.clamp((dist - 10) / 24, 0, 1)
                local pingLead = (S.lockon.pingComp and math.min(getPingSec() * 0.25, 0.06) or 0) * pingScale
                local leadFactor = (isBow and dist <= 12) and 0.55 or 1.0
                local leadT = (flightT * leadFactor) + pingLead
                local leadHoriz = Vector3.new(vel.X * leadT, 0, vel.Z * leadT)
                local maxLead = math.min(dist * 0.28, 8.0)
                if leadHoriz.Magnitude > maxLead and maxLead > 0.01 then
                    leadHoriz = leadHoriz.Unit * maxLead
                end
                local vy = (S.lockon.airPitch and dist > 10 and math.abs(vel.Y) > 6) and (vel.Y * flightT * 0.35) or 0
                pos = pos + Vector3.new(leadHoriz.X, vy, leadHoriz.Z)
            end
        end
        -- Pure physics gravity drop (skip negligible point-blank drop <= 8 st)
        if isBow and dist > 8 then
            pos = pos + Vector3.new(0, 0.5 * 35 * (flightT * flightT), 0)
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
                if type(_G.__ClientCleanMouseHitFn) ~= "function" then
                    _G.__ClientCleanMouseHitFn = function()
                        local lpMouse = Players.LocalPlayer and Players.LocalPlayer:GetMouse()
                        return lpMouse and lpMouse.Hit or CFrame.new()
                    end
                end

                -- Store dynamic callback used by singleton wrapper so re-executions never stack hooks
                _G.__ClientMouseHitRedirect = function(origFn, ...)
                    if isAliveEpoch() then
                        if (S.lockon.silentAim or (S.lockon.enabled and S.lockon.skillAim)) and LockState.aimPos then
                            return CFrame.new(LockState.aimPos)
                        end
                        local uid = ClientCtx.getEquippedToolInfo() or LocalPlayer:GetAttribute("EqWeapon")
                        local wCat = ClientCtx.getWeaponCategory(uid)
                        if S.farm.bowAutoAim and (wCat == "Bow" or wCat == "Staff" or wCat == "Gun") then
                            local cs = ClientCtx.Combat
                            if cs and cs.combatAimPos and (S.farm.enabled or S.quests.autoStoryQuest or S.farm.fastM1) then
                                return CFrame.new(cs.combatAimPos)
                            elseif wCat == "Bow" and type(ClientCtx.findManualBowAimPos) == "function" then
                                local mPos = ClientCtx.findManualBowAimPos()
                                if mPos then
                                    return CFrame.new(mPos)
                                end
                            end
                        end
                    end
                    if type(origFn) == "function" then
                        return origFn(...)
                    end
                    return _G.__ClientCleanMouseHitFn()
                end

                if _G.__ClientMHUInstalled ~= 3 then
                    _G.__ClientMHUInstalled = 3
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
                                        baseFn = _G.__ClientCleanMouseHitFn
                                    end
                                end
                                if targetIdx and baseFn then
                                    debug.setupvalue(mhu.GetMouseHit, targetIdx, function(...)
                                        local cb = _G.__ClientMouseHitRedirect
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
                            local cb = _G.__ClientMouseHitRedirect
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
        _G.__ClientAimHooks = _G.__ClientAimHooks or {}
        if next(_G.__ClientAimHooks) == nil then
            local okAimHook, aimHookErr = pcall(function()
                for _, fn in ipairs(filtergc("function", { Name = "currentAim" }, false)) do
                    local src = debug.info(fn, "s")
                    if type(src) == "string" and src:find("RojoClient.PlayerAim", 1, true)
                        and not _G.__ClientAimHooks[fn] then
                        local original
                        original = hookfunction(fn, function(...)
                            local redirect = _G.__ClientMouseHitRedirect
                            if type(redirect) == "function" then
                                local hit = redirect(function() return nil end)
                                if typeof(hit) == "CFrame" then return hit.Position end
                            end
                            return original(...)
                        end)
                        _G.__ClientAimHooks[fn] = true
                    end
                end
            end)
            if not okAimHook then warn("[Eldforge PlayerAim] " .. tostring(aimHookErr)) end
        end
    end

    -- Native shared.EldforgeLockOnK0412b hook: PlayerAim & controllers read AimPosition()/AimCFrame() directly
    do
        local nativeLock = shared and shared.EldforgeLockOnK0412b
        if type(nativeLock) == "table" then
            local origAimPos = nativeLock.AimPosition
            local origAimCF  = nativeLock.AimCFrame
            if type(origAimPos) == "function" then
                nativeLock.AimPosition = function(...)
                    if isAliveEpoch() and (S.lockon.silentAim or (S.lockon.enabled and S.lockon.skillAim)) and LockState.aimPos then
                        return LockState.aimPos
                    end
                    return origAimPos(...)
                end
            end
            if type(origAimCF) == "function" then
                nativeLock.AimCFrame = function(...)
                    if isAliveEpoch() and (S.lockon.silentAim or (S.lockon.enabled and S.lockon.skillAim)) and LockState.aimPos then
                        return CFrame.new(LockState.aimPos)
                    end
                    return origAimCF(...)
                end
            end
            regCleanup(function()
                pcall(function()
                    if origAimPos then nativeLock.AimPosition = origAimPos end
                    if origAimCF then nativeLock.AimCFrame = origAimCF end
                end)
            end)
        end
    end

    -- Lock-On & Silent Aim RenderStep (zero-work idle gate, continuous cursor FOV tracking for Silent Aim)
    local lockWasActive = false
    local lastLockScanAt = 0
    local BIND_NAME = "ClientTargetLock_" .. tostring(ClientCtx.Epoch)
    RunService:BindToRenderStep(BIND_NAME, Enum.RenderPriority.Camera.Value + 2, function(dt)
        if not isAliveEpoch() then return end
        local anyActive = (S.lockon.enabled == true) or (S.lockon.silentAim == true)
        if not anyActive then
            if lockWasActive then
                lockWasActive = false
                LockState.target = nil
                LockState.targetName = "None"
                LockState.aimPos = nil
                LockState.dist = 0
                LockState.hpPct = 0
                clearLockVisuals()
                if bannerGui then bannerGui.Enabled = false end
            end
            return
        end
        lockWasActive = true
        ensureLockOverlay()

        local cam = Workspace.CurrentCamera
        if fovFrame then
            local showF = (S.lockon.showFov == true)
            fovFrame.Visible = showF
            if showF then
                local mLoc = UserInputService:GetMouseLocation()
                local rad = tonumber(S.lockon.fovRadius) or 260
                fovFrame.Position = UDim2.fromOffset(mLoc.X, mLoc.Y)
                fovFrame.Size = UDim2.fromOffset(rad * 2, rad * 2)
                if fovStroke then
                    fovStroke.Color = S.lockon.silentAim and Color3.fromRGB(251, 191, 36) or Color3.fromRGB(210, 214, 224)
                end
            end
        end

        if not isLocalAlive() then
            LockState.target = nil
            LockState.targetName = "None"
            LockState.aimPos = nil
            LockState.dist = 0
            LockState.hpPct = 0
            clearLockVisuals()
            if bannerGui then bannerGui.Enabled = false end
            return
        end

        if LockState.target and not isTargetValid(LockState.target) then
            LockState.target = nil
        end
        local now = os.clock()
        -- Pure Silent Aim continuously re-evaluates best target inside cursor FOV; Lock-On holds current target
        local silentOnly = S.lockon.silentAim and not S.lockon.enabled
        if silentOnly then
            if (now - lastLockScanAt) >= 0.06 then
                lastLockScanAt = now
                LockState.target = pickLockTarget()
            end
        elseif not LockState.target and (now - lastLockScanAt) >= 0.10 then
            lastLockScanAt = now
            LockState.target = pickLockTarget()
        end

        local target = LockState.target
        if not target then
            LockState.targetName = "Scanning..."
            LockState.aimPos = nil
            LockState.dist = 0
            LockState.hpPct = 0
            if lockHighlight then pcall(function() lockHighlight:Destroy() end); lockHighlight = nil end
            if tracerFrame then tracerFrame.Visible = false end
            if reticleFrame then reticleFrame.Visible = false end
            if bannerGui then bannerGui.Enabled = false end
            return
        end

        local aimPos = getPredictedPosition(target)
        local hrp = getHRP()
        if hrp and aimPos then
            local distNow = (aimPos - hrp.Position).Magnitude
            if distNow > (tonumber(S.lockon.maxDist) or 350) then
                LockState.target = nil
                LockState.aimPos = nil
                LockState.dist = 0
                if lockHighlight then pcall(function() lockHighlight:Destroy() end); lockHighlight = nil end
                if tracerFrame then tracerFrame.Visible = false end
                if reticleFrame then reticleFrame.Visible = false end
                if bannerGui then bannerGui.Enabled = false end
                return
            end
            LockState.dist = math.floor(distNow)
        end

        LockState.aimPos = aimPos
        local lockedPlr = Players:GetPlayerFromCharacter(target)
        LockState.targetName = lockedPlr and lockedPlr.DisplayName or getMobDisplayName(target)
        local hp, maxHp = getMobHP(target)
        LockState.hpPct = (maxHp > 0) and math.floor(math.clamp(hp / maxHp, 0, 1) * 100 + 0.5) or 0

        -- Camera lock & face target ONLY apply when Lock-On is enabled (never in pure Silent Aim)
        if S.lockon.enabled and hrp and aimPos then
            local grounded = ClientCtx.isGroundedMovement and ClientCtx.isGroundedMovement() or false
            local farmHolding = ClientCtx.Combat and ClientCtx.Combat.holdTarget ~= nil
            if S.lockon.faceTarget and not grounded and not farmHolding then
                local flat = Vector3.new(aimPos.X, hrp.Position.Y, aimPos.Z)
                if (flat - hrp.Position).Magnitude > 0.3 then
                    hrp.CFrame = CFrame.lookAt(hrp.Position, flat)
                end
            end
            if S.lockon.camLock and cam then
                local desired = CFrame.lookAt(cam.CFrame.Position, aimPos)
                local smooth = math.clamp(tonumber(S.lockon.smooth) or 0.42, 0.08, 0.99)
                local alpha = 1 - ((1 - smooth) ^ (math.clamp(tonumber(dt) or (1 / 60), 0.001, 0.1) * 60))
                cam.CFrame = cam.CFrame:Lerp(desired, alpha)
            end
        end

        -- Highlight
        if S.lockon.showHighlight then
            if not lockHighlight or lockHighlight.Parent ~= target then
                if lockHighlight then pcall(function() lockHighlight:Destroy() end) end
                local hl = Instance.new("Highlight")
                hl.Name = "TargetHighlight"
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

        -- Tracer & Reticle (native ScreenGui)
        if cam and aimPos and (S.lockon.showTracer or S.lockon.showReticle) then
            local sp, onScr = cam:WorldToViewportPoint(aimPos)
            local validScr = onScr and sp.Z > 0
            if tracerFrame then
                tracerFrame.Visible = (S.lockon.showTracer and validScr) == true
                if tracerFrame.Visible then
                    local mLoc = UserInputService:GetMouseLocation()
                    local dx, dy = sp.X - mLoc.X, sp.Y - mLoc.Y
                    local len = math.sqrt(dx * dx + dy * dy)
                    tracerFrame.Position = UDim2.fromOffset((mLoc.X + sp.X) * 0.5, (mLoc.Y + sp.Y) * 0.5)
                    tracerFrame.Size = UDim2.fromOffset(len, 1.6)
                    tracerFrame.Rotation = math.deg(math.atan2(dy, dx))
                end
            end
            if reticleFrame then
                reticleFrame.Visible = (S.lockon.showReticle and validScr) == true
                if reticleFrame.Visible then
                    reticleFrame.Position = UDim2.fromOffset(sp.X, sp.Y)
                end
            end
        else
            if tracerFrame then tracerFrame.Visible = false end
            if reticleFrame then reticleFrame.Visible = false end
        end

        -- Banner HUD
        if S.lockon.showBanner then
            local b = ensureBanner()
            b.Enabled = true
            local lv = target:GetAttribute("MobLevel")
            local lvTxt = lv and ("Lv." .. tostring(lv) .. " ") or ""
            bannerTitle.Text = ("%s%s · %dm"):format(lvTxt, LockState.targetName, LockState.dist or 0)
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

    function ClientCtx.toggleLockOnTarget()
        S.lockon.enabled = not S.lockon.enabled
        lastLockScanAt = 0
        if not S.lockon.enabled then
            LockState.target = nil
            LockState.targetName = "None"
            LockState.aimPos = nil
            LockState.dist = 0
            LockState.hpPct = 0
        else
            LockState.target = pickLockTarget()
        end
        if ClientCtx.Toggles.LockEnabled and ClientCtx.Toggles.LockEnabled.SetValue then
            pcall(function() ClientCtx.Toggles.LockEnabled:SetValue(S.lockon.enabled) end)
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
                        local ok, res = pcall(function() return qu:InvokeServer("Use", firstId) end)
                        used = ok and (res == true or (type(res) == "table" and (res.Ok == true or res.ok == true or res.Success == true or res.Used == true)))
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
-- FLUFFY — 06 TASK RUNNER, BOARDS & GATHERING
-- ============================================================================
do (function()
    local S                  = ClientCtx.S
    local ELD                = ClientCtx.ELD
    local isAliveEpoch       = ClientCtx.isAliveEpoch
    local regConn            = ClientCtx.regConn
    local spawnLoop          = ClientCtx.spawnLoop
    local getChar            = ClientCtx.getChar
    local getHRP             = ClientCtx.getHRP
    local getModelPos        = ClientCtx.getModelPos
    local isMobAlive         = ClientCtx.isMobAlive
    local getMobDisplayName  = ClientCtx.getMobDisplayName
    local matchesMobType     = ClientCtx.matchesMobType
    local getAllMobs          = ClientCtx.getAllMobs
    local isLocalAlive       = ClientCtx.isLocalAlive
    local getAddonRemote     = ClientCtx.getAddonRemote
    local getPlayerDataFolder= ClientCtx.getPlayerDataFolder
    local getStatVal         = ClientCtx.getStatVal
    local findGroundY        = ClientCtx.findGroundY
    local moveToCFrame       = ClientCtx.moveToCFrame
    local triggerPrompt      = ClientCtx.triggerPrompt
    local notify             = ClientCtx.notify

    ClientCtx.QuestsState = {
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
    local QS = ClientCtx.QuestsState
    local function isGuardPaused()
        local c = ClientCtx.Combat
        return c ~= nil and (c.playerGuardPaused == true or c.acAlertPaused == true or (c.movement and c.movement.blocked == true))
    end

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

    function ClientCtx.getStoryQuestOptions()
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
        if type(ClientCtx.clearCombatHold) == "function" then
            ClientCtx.clearCombatHold()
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

    function ClientCtx.getGuildHuntOptions()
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
        if type(ClientCtx.onGuildHuntOptions) == "function" then
            local opts = buildHuntOptionsFromList(hunts)
            local sig = table.concat(opts, "|")
            if sig ~= lastHuntOptsSig then
                lastHuntOptsSig = sig
                pcall(ClientCtx.onGuildHuntOptions, opts)
            end
        end

        if type(st.Promo) == "table" and S.quests.autoAcceptPromo then
            if st.Promo.Status == "active" then
                local pm = tostring(st.Promo.Mob or "")
                ClientCtx.Combat.activeHuntMob = pm
                QS.activeHuntText = "PROMO: " .. pm
                return pm, st
            elseif st.Promo.Status == "ready" then
                local okP, resP = pcall(function() return gbFn:InvokeServer("AcceptPromo") end)
                if okP and resP then
                    notify("Guild Board", "Accepted Promotion Trial: " .. tostring(st.Promo.Mob), 4)
                    ClientCtx.Combat.activeHuntMob = tostring(st.Promo.Mob or "")
                    QS.activeHuntText = "PROMO: " .. tostring(st.Promo.Mob or "")
                    return tostring(st.Promo.Mob or ""), st
                end
            end
        end

        for _, h in ipairs(hunts) do
            if type(h) == "table" and h.Status == "active" then
                local hm = tostring(h.Mob or h.Target or "")
                ClientCtx.Combat.activeHuntMob = hm
                QS.activeHuntText = ("%s (%d/%d)"):format(hm, tonumber(h.Progress) or 0, tonumber(h.Count) or 1)
                return hm, st
            end
        end

        ClientCtx.Combat.activeHuntMob = nil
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
                ClientCtx.Combat.activeHuntMob = hm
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
            ClientCtx.Combat.activeBountyMob = nil
            QS.bountyText = "Claimed"
        elseif st.state == "offer" then
            local okA, res = pcall(function() return bbFn:InvokeServer("Accept") end)
            if okA and type(res) == "table" then
                local mob = tostring(res.mob or res.boss or st.mob or "")
                ClientCtx.Combat.activeBountyMob = (mob ~= "") and mob or nil
                QS.bountyText = "Accepted: " .. (mob ~= "" and mob or "Bounty")
                notify("Boss Bounty", "Accepted Boss Bounty: " .. tostring(mob), 3.5)
            end
        elseif st.state == "active" then
            local mob = tostring(st.mob or st.boss or "")
            ClientCtx.Combat.activeBountyMob = (mob ~= "") and mob or nil
            QS.bountyText = mob ~= "" and ("Active: " .. mob) or "Active"
        else
            ClientCtx.Combat.activeBountyMob = nil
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
                    if tonumber(b.x) and tonumber(b.z) then
                        appendUniqueXZPoint(pts, b.x, findGroundY(b.x, b.z, 550), b.z, 50)
                        return pts
                    end
                    break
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
        if ClientCtx.Combat then
            ClientCtx.Combat.currentTargetName = ("Patrolling -> %s (%d/%d)"):format(tostring(mobTypeName), mobPatrolState.idx, #pts)
        end
        local gy = findGroundY(dest.X, dest.Z, (dest.Y or 80) + 250)
        local lastMobCheck = 0
        local function patrolStillWanted()
            if not (S.farm.enabled or S.quests.autoStoryQuest) then return false end
            if isGuardPaused() then return false end
            local now = os.clock()
            if (now - lastMobCheck) >= 0.35 then
                lastMobCheck = now
                if type(getAllMobs) == "function" and type(matchesMobType) == "function" then
                    for _, m in ipairs(getAllMobs(650)) do
                        local isFriendly = m.GetAttribute and (m:GetAttribute("PetOwner") ~= nil or m:GetAttribute("AddonHPFriendly") == true)
                        if not isFriendly and matchesMobType(m, mobTypeName) then
                            return false
                        end
                    end
                end
            end
            return true
        end
        moveToCFrame(CFrame.new(dest.X, gy, dest.Z), useInstant == true, patrolStillWanted)
        task.wait(0.25)
        return true
    end
    ClientCtx.patrolMissingMob = patrolMissingMob

    local zonePatrolState = { key = nil, idx = 0 }
    local function patrolZone(zoneName, useInstant)
        local wanted = tostring(zoneName or "")
        if wanted == "" then return false end
        local wantedLow = wanted:lower()
        local fallbackCenter = nil
        for _, z in ipairs(ELD.ZONES or {}) do
            if tostring(z.name or ""):lower() == wantedLow then
                fallbackCenter = z.center
                wanted = z.name
                break
            end
        end
        local pts = buildZonePatrolPoints(wanted, fallbackCenter)
        if #pts == 0 then return false end
        if zonePatrolState.key ~= wantedLow then
            zonePatrolState.key = wantedLow
            zonePatrolState.idx = 0
        end
        zonePatrolState.idx = (zonePatrolState.idx % #pts) + 1
        local dest = pts[zonePatrolState.idx]
        if ClientCtx.Combat then
            ClientCtx.Combat.currentTargetName = ("Patrolling %s (%d/%d)"):format(wanted, zonePatrolState.idx, #pts)
        end
        local gy = findGroundY(dest.X, dest.Z, (dest.Y or 80) + 250)
        local lastMobCheck = 0
        local function zonePatrolStillWanted()
            if not S.farm.enabled or S.farm.mode ~= "Selected Zone" then return false end
            if isGuardPaused() then return false end
            local now = os.clock()
            if (now - lastMobCheck) >= 0.35 then
                lastMobCheck = now
                if type(getAllMobs) == "function" and type(ClientCtx.getMobZoneName) == "function" then
                    for _, m in ipairs(getAllMobs(650)) do
                        if tostring(ClientCtx.getMobZoneName(m) or ""):lower() == wantedLow then
                            return false
                        end
                    end
                end
            end
            return true
        end
        moveToCFrame(CFrame.new(dest.X, gy, dest.Z), useInstant == true, zonePatrolStillWanted)
        task.wait(0.25)
        return true
    end
    ClientCtx.patrolZone = patrolZone

    -- Find and fight a specific mob by MobType / Name / PlateName / SideBoss cleanly
    local function fightMobType(mobTypeName, fallbackPos, preferredZone)
        if not mobTypeName or mobTypeName == "" then return false end
        local combat = ClientCtx.Combat
        if combat and combat.holdTarget and not matchesMobType(combat.holdTarget, mobTypeName) then
            if type(ClientCtx.clearCombatHold) == "function" then ClientCtx.clearCombatHold() end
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
            if not S.farm.enabled and type(ClientCtx.clearCombatHold) == "function" then
                ClientCtx.clearCombatHold()
            end
            if type(ClientCtx.patrolMissingMob) == "function" then
                ClientCtx.patrolMissingMob(mobTypeName, fallbackPos, preferredZone, not S.ui.safeGlide)
            else
                local dest = fallbackPos or resolveZoneCenterForMob(mobTypeName, preferredZone)
                if dest then
                    local gy = findGroundY(dest.X, dest.Z, dest.Y + 250)
                    moveToCFrame(CFrame.new(dest.X, gy, dest.Z), not S.ui.safeGlide)
                end
            end
            return false
        end

        if type(ClientCtx.stepCombatAgainst) == "function" then
            ClientCtx.stepCombatAgainst(bestMob)
        elseif type(ClientCtx.fireCombatRotation) == "function" then
            ClientCtx.fireCombatRotation(bestMob)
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
            if not S.farm.enabled and type(ClientCtx.clearCombatHold) == "function" then
                ClientCtx.clearCombatHold()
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

        local Events = type(ClientCtx.getEvents) == "function" and ClientCtx.getEvents() or nil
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
            if not S.farm.enabled and type(ClientCtx.clearCombatHold) == "function" then
                ClientCtx.clearCombatHold()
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
                while isAliveEpoch() and S.quests.autoStoryQuest and not isGuardPaused() and (os.clock() - t0) < waitSecs do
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
        if not S.farm.enabled and type(ClientCtx.clearCombatHold) == "function" then
            ClientCtx.clearCombatHold()
        end
        local nPos = getModelPos(bestNode)
        local gy = findGroundY(nPos.X, nPos.Z, nPos.Y + 12)
        if math.abs(gy - nPos.Y) > 10 then gy = nPos.Y + 1.5 end
        moveToCFrame(CFrame.new(nPos.X, gy, nPos.Z) * CFrame.new(0, 0, 2.5), not S.ui.safeGlide)
        task.wait(0.12)

        if kind == "Tree" then
            pcall(function() bestPP:InputHoldBegin() end)
            local t0 = os.clock()
            while isAliveEpoch() and S.quests.autoStoryQuest and not isGuardPaused() and bestNode.Parent do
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
                if not S.farm.enabled and type(ClientCtx.clearCombatHold) == "function" then
                    ClientCtx.clearCombatHold()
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
                    if not S.farm.enabled and type(ClientCtx.clearCombatHold) == "function" then
                        ClientCtx.clearCombatHold()
                    end
                    local bPos = bestBody.Position
                    local gy = findGroundY(bPos.X, bPos.Z, bPos.Y + 10)
                    moveToCFrame(CFrame.new(bPos.X, gy, bPos.Z), not S.ui.safeGlide)
                    local ring = findBeeCatchRing(bestBody)
                    local t0 = os.clock()
                    while isAliveEpoch() and S.quests.autoStoryQuest and not isGuardPaused() and bestBee.Parent and (os.clock() - t0) < 2.4 do
                        local hrpNow = getHRP()
                        if hrpNow then
                            if ClientCtx.isGroundedMovement and ClientCtx.isGroundedMovement() then
                                local humNow = getHum()
                                if humNow and (hrpNow.Position - bestBody.Position).Magnitude > 7.5 then
                                    pcall(humNow.MoveTo, humNow, Vector3.new(bestBody.Position.X, hrpNow.Position.Y, bestBody.Position.Z))
                                end
                            else
                                hrpNow.AssemblyLinearVelocity = Vector3.zero
                                if (hrpNow.Position - bestBody.Position).Magnitude > 7.5 then
                                    hrpNow.CFrame = CFrame.new(bestBody.Position.X, hrpNow.Position.Y, bestBody.Position.Z)
                                end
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

    function ClientCtx.acceptSpecificStoryQuest(optionLabel)
        local qid = tostring(optionLabel or ""):match("%(([^%)]+)%)$") or tostring(optionLabel or "")
        local sqd = getSideQuestData()
        local q = sqd and sqd.Quests and sqd.Quests[qid]
        if not q then
            notify("Story Quest", "Select a story quest first.", 3)
            return
        end
        local ok, msg = talkAndAcceptSideQuest(q.Giver, q.Id or qid, true, true)
        if not ok then
            notify("Story Quest", ("%s (%s): %s"):format(tostring(q.Name), tostring(q.Giver), tostring(msg)), 4)
        end
    end

    function ClientCtx.completeTutorialStepNow()
        local adv = getAddonRemote("AdventurerFn")
        if not adv then
            notify("Tutorial", "Guild registration service is unavailable.", 3)
            return
        end
        local okS, st = pcall(function() return adv:InvokeServer("State") end)
        if okS and type(st) == "table" then
            QS.tutorialStep = tostring(st.tutorial or "?")
            QS.registered   = st.registered == true
            if not st.registered or st.tutorial == "toBram" then
                travelToNPC("Bram the Guildmaster")
                pcall(function() adv:InvokeServer("Register") end)
                notify("Tutorial", "Registered with Bram the Guildmaster.", 3)
            elseif st.tutorial == "toBoard" then
                pollGuildBoard(true)
            else
                pcall(function() adv:InvokeServer("Done") end)
                notify("Tutorial", "Completed Adventurer tutorial step.", 3)
            end
        end
    end

    -- Legacy alias kept cleanly
    ClientCtx.registerTutorialGuildNow = ClientCtx.completeTutorialStepNow

    -- Main Auto Story Quest & Guild / Bounty Coordination Loop
    local lastStoryNpcCheck = 0

    spawnLoop("StoryAndGuildLoop", function()
        local now = os.clock()

        -- 1. Independent Guild Board / Boss Bounty toggles (if enabled directly)
        if S.quests.autoGuildBoard and not S.quests.autoStoryQuest and not isGuardPaused() then
            if (now - lastGuildPoll) >= 4.0 then
                lastGuildPoll = now
                pollGuildBoard(false)
            end
        elseif not S.quests.autoGuildBoard and not S.quests.autoStoryQuest then
            if ClientCtx.Combat then ClientCtx.Combat.activeHuntMob = nil end
        end

        if S.quests.autoBossBounty and not isGuardPaused() then
            if (now - lastBountyPoll) >= 5.0 then
                lastBountyPoll = now
                pollBossBounty()
            end
        elseif not S.quests.autoBossBounty then
            if ClientCtx.Combat then ClientCtx.Combat.activeBountyMob = nil end
        end

        -- 2. Master Auto Story / Main Quest Loop
        if not S.quests.autoStoryQuest or isGuardPaused() then
            if not S.quests.autoStoryQuest then
                QS.storyQuestName = "Idle"
                QS.storyObjText = "Off"
            elseif isGuardPaused() then
                QS.storyObjText = "Paused"
            end
            if not S.farm.enabled and type(ClientCtx.clearCombatHold) == "function" then
                ClientCtx.clearCombatHold()
            end
            task.wait(0.4)
            return
        end
        if not isLocalAlive() then
            if not S.farm.enabled and type(ClientCtx.clearCombatHold) == "function" then
                ClientCtx.clearCombatHold()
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
                            if not S.farm.enabled and type(ClientCtx.clearCombatHold) == "function" then
                                ClientCtx.clearCombatHold()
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
            if (now - lastGuildPoll) >= 4.0 or not ClientCtx.Combat.activeHuntMob then
                lastGuildPoll = now
                pollGuildBoard(true)
            end
            if ClientCtx.Combat.activeHuntMob and ClientCtx.Combat.activeHuntMob ~= "" then
                QS.storyQuestName = "Guild Hunt"
                QS.storyObjText   = QS.activeHuntText
                fightMobType(ClientCtx.Combat.activeHuntMob)
                task.wait(0.12)
                return
            end
        end

        if not S.farm.enabled and type(ClientCtx.clearCombatHold) == "function" then
            ClientCtx.clearCombatHold()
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
        if ClientCtx.isGroundedMovement and ClientCtx.isGroundedMovement() then on = false end
        if type(ClientCtx.setPhysicsHold) == "function" then
            ClientCtx.setPhysicsHold("Gather", on == true)
        end
        if type(ClientCtx.setNoclipOwner) == "function" then
            ClientCtx.setNoclipOwner("Gather", on == true)
        end
    end
    if type(ClientCtx.regCleanup) == "function" then
        ClientCtx.regCleanup(function() setGatherStealth(false) end)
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
            while isAliveEpoch() and S.gather.enabled and not isGuardPaused() and (os.clock() - tWait) < waitSpawnSecs do
                if #findAggressiveHiveBees() > 0 then break end
                task.wait(0.08)
            end
        end

        local startAt = os.clock()
        local killed = 0
        while isAliveEpoch() and S.gather.enabled and not isGuardPaused() and (os.clock() - startAt) < 16 do
            local list = findAggressiveHiveBees()
            local first = list[1]
            if not first then break end
            setGatherStealth(false)
            local bee = first.mob
            QS.gatherStatus = ("Killing Bee (%d left)"):format(#list)
            local beeStart = os.clock()
            while isAliveEpoch() and S.gather.enabled and not isGuardPaused() and isMobAlive(bee) and (os.clock() - beeStart) < 10 do
                if type(ClientCtx.burstAttackTarget) == "function" then
                    ClientCtx.burstAttackTarget(bee)
                elseif type(ClientCtx.stepCombatAgainst) == "function" then
                    ClientCtx.stepCombatAgainst(bee)
                end
                task.wait(0.12)
            end
            if not isMobAlive(bee) then
                killed = killed + 1
            end
        end
        if killed > 0 or (ClientCtx.Combat and ClientCtx.Combat.holdTarget ~= nil) then
            if not S.farm.enabled and not S.quests.autoStoryQuest and type(ClientCtx.clearCombatHold) == "function" then
                ClientCtx.clearCombatHold()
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
        local hum = type(ClientCtx.getHum)=="function" and ClientCtx.getHum() or nil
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
        local grounded = ClientCtx.isGroundedMovement and ClientCtx.isGroundedMovement()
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
    ClientCtx.computeGatherStandCF = computeGatherStandCF
    ClientCtx.isTreeGatherPositionClear = isTreeGatherPositionClear

    spawnLoop("AutoGather", function()
        S.gather.enabled = (S.gather.mineEnabled == true) or (S.gather.chopEnabled == true) or (S.gather.harvestEnabled == true)
        if not S.gather.enabled or isGuardPaused() then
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
                    moveToCFrame(CFrame.new(anchorPos.X, gy + 2, anchorPos.Z), not S.gather.glideNodes, function()
                        return S.gather.enabled and not isGuardPaused()
                    end)
                    task.wait(0.4)
                    return
                end
            end

            QS.gatherStatus = "Scanning (no nodes)"
            task.wait(0.6)
            return
        end

        if not S.farm.enabled and not S.quests.autoStoryQuest and type(ClientCtx.clearCombatHold) == "function" then
            ClientCtx.clearCombatHold()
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
        local okMove = moveToCFrame(destCF, not S.gather.glideNodes, function()
            return S.gather.enabled and not isGuardPaused()
        end)
        if not okMove or not S.gather.enabled or isGuardPaused() or not target.inst.Parent then
            setGatherStealth(false)
            task.wait(0.15)
            return
        end

        local livePos = getPromptWorldPos(target.prompt, target.inst)
        local maxAct = (target.prompt and target.prompt.MaxActivationDistance) or 8
        local hrpNow = getHRP()
        local treeOutside = target.kind=="Tree" and (ClientCtx.isGroundedMovement() or not S.gather.stealthUnder)
        if livePos and hrpNow and ((hrpNow.Position - livePos).Magnitude > (maxAct - 0.3)
            or (treeOutside and not isTreeGatherPositionClear(target,hrpNow.Position))) then
            -- Re-snap closer if target shifted slightly
            local retryCF = computeGatherStandCF(target)
            if retryCF then
                moveToCFrame(retryCF, not S.gather.glideNodes, function()
                    return S.gather.enabled and not isGuardPaused()
                end)
            end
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
                while isAliveEpoch() and S.gather.enabled and not isGuardPaused() and target.inst.Parent do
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
                        if S.gather.stealthUnder and not ClientCtx.isGroundedMovement() then
                            hrp.AssemblyLinearVelocity = Vector3.zero
                            hrp.AssemblyAngularVelocity = Vector3.zero
                        end
                        if (hrp.Position - curPos).Magnitude > (maxAct - 0.6)
                            or (treeOutside and not isTreeGatherPositionClear(target,hrp.Position)) then
                            local recoveryCF = computeGatherStandCF(target)
                            if not recoveryCF then gatherBlacklist[target.inst]=now+20;break end
                            if treeOutside or ClientCtx.isGroundedMovement() then
                                if not moveToCFrame(recoveryCF, not S.gather.glideNodes, function()
                                    return S.gather.enabled and not isGuardPaused()
                                end) then break end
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
                    while isAliveEpoch() and S.gather.enabled and not isGuardPaused() and target.inst.Parent and pp.Parent and pp.Enabled and (os.clock() - t0) < (holdDur + 0.4) do
                        if S.gather.stealthUnder and not (ClientCtx.isGroundedMovement and ClientCtx.isGroundedMovement()) then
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

    function ClientCtx.collectAllReadyCoinChestsNow()
        local hrp = getHRP()
        if not hrp then return end
        local origCF = hrp.CFrame
        local decor = Workspace:FindFirstChild("EldforgeAddonsDecor")
        local chests = decor and decor:FindFirstChild("GoblinCoinChests")
        if not chests then
            notify("Coin Chests", "No coin chests found in this area.", 3)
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
        notify("Coin Chests", count > 0 and ("Collected %d ready coin %s."):format(count, count == 1 and "chest" or "chests") or "No ready coin chests to collect.", 3.5)
    end
end)() end

-- ============================================================================
-- FLUFFY — 07 WORLD TASKS & NAVIGATION
-- ============================================================================
do
    local S              = ClientCtx.S
    local ELD            = ClientCtx.ELD
    local isAliveEpoch   = ClientCtx.isAliveEpoch
    local regConn        = ClientCtx.regConn
    local regTask        = ClientCtx.regTask
    local spawnLoop      = ClientCtx.spawnLoop
    local getChar        = ClientCtx.getChar
    local getHRP         = ClientCtx.getHRP
    local getHum         = ClientCtx.getHum
    local isLocalAlive   = ClientCtx.isLocalAlive
    local getAddonRemote = ClientCtx.getAddonRemote
    local findGroundY    = ClientCtx.findGroundY
    local moveToCFrame   = ClientCtx.moveToCFrame
    local moveToXZ       = ClientCtx.moveToXZ
    local notify         = ClientCtx.notify

    ClientCtx.FishState = {
        catches      = 0,
        lastFishName = "None",
        isWaitingBite= false,
        isReeling    = false,
        status       = "Idle",
    }
    local FS = ClientCtx.FishState
    local function isGuardPaused()
        local c = ClientCtx.Combat
        return c ~= nil and (c.playerGuardPaused == true or c.acAlertPaused == true)
    end

    -- Measured Eldforge stand spots + preferred cast points (Y verified against live Overworld / OceanBodyLayer)
    local WATER_SPOTS = {
        ["Hearthvale Dock"] = { stand = Vector3.new(1938, -78, 35),  cast = Vector3.new(1958, -95, 58) },
        ["Cloud Sea"]       = { stand = Vector3.new(2940, -79, 180), cast = Vector3.new(2972, -95, 180) },
        ["Jade Lake"]       = { stand = Vector3.new(-614, 64, 1083), cast = nil },
    }

    local function findNearestWaterSurface(originPos, maxRadius)
        if not originPos then return nil end

        -- Eldforge water uses CollectionService tag "OceanBodyLayer" (Terrain.BodyLayer + Camera.Waveform1..4.Root)
        local waterList = {}
        if CollectionService and type(CollectionService.GetTagged) == "function" then
            for _, inst in ipairs(CollectionService:GetTagged("OceanBodyLayer")) do
                if inst and inst:IsA("BasePart") then
                    waterList[#waterList + 1] = inst
                end
            end
        end
        if Workspace.Terrain then
            waterList[#waterList + 1] = Workspace.Terrain
        end

        local rpWater = RaycastParams.new()
        rpWater.FilterType = Enum.RaycastFilterType.Include
        rpWater.FilterDescendantsInstances = waterList
        rpWater.IgnoreWater = false
        rpWater.RespectCanCollide = false

        local rpSolid = RaycastParams.new()
        rpSolid.FilterType = Enum.RaycastFilterType.Exclude
        rpSolid.RespectCanCollide = true
        rpSolid.IgnoreWater = true
        local char = getChar()
        rpSolid.FilterDescendantsInstances = char and { char } or {}

        local limit = math.min(maxRadius or 42, 42)
        for _, r in ipairs({ 16, 24, 32, 38, 12 }) do
            if r <= limit then
                for a = 0, 11 do
                    local ang = a * (math.pi / 6)
                    local testX = originPos.X + math.cos(ang) * r
                    local testZ = originPos.Z + math.sin(ang) * r
                    local topY = originPos.Y + 25
                    local wHit = Workspace:Raycast(Vector3.new(testX, topY, testZ), Vector3.new(0, -180, 0), rpWater)
                    if wHit then
                        local isWater = (wHit.Instance ~= Workspace.Terrain) or (wHit.Material == Enum.Material.Water)
                        if isWater then
                            -- Reject points covered by dry solid land above the water surface
                            local sHit = Workspace:Raycast(Vector3.new(testX, topY, testZ), Vector3.new(0, -180, 0), rpSolid)
                            if (not sHit) or (sHit.Position.Y <= wHit.Position.Y + 0.5) then
                                return wHit.Position
                            end
                        end
                    end
                end
            end
        end
        return nil
    end

    -- Track seen reel tokens (bounded) so QteKit + FishingEvent listener never double-invoke
    local seenTokens = {}
    local seenTokenCount = 0
    local castSeq = 0
    local fishEv = getAddonRemote("FishingEvent")
    if fishEv and fishEv:IsA("RemoteEvent") then
        regConn(fishEv.OnClientEvent:Connect(function(kind, payload)
            if not isAliveEpoch() then return end
            if kind == "Catch" and type(payload) == "table" and payload.Owner == LocalPlayer then
                FS.isReeling = false
                FS.isWaitingBite = false
                FS.catches = FS.catches + 1
                FS.lastFishName = tostring(payload.Name or payload.Id or payload.Kind or "Catch")
                FS.status = "Caught " .. FS.lastFishName
                return
            end
            if kind == "Reel" and type(payload) == "table" and payload.Token then
                castSeq = castSeq + 1
                FS.isWaitingBite = false
                if S.fish.enabled and S.fish.autoReel and not isGuardPaused() and not seenTokens[payload.Token] then
                    if seenTokenCount >= 200 then
                        table.clear(seenTokens)
                        seenTokenCount = 0
                    end
                    seenTokens[payload.Token] = true
                    seenTokenCount = seenTokenCount + 1
                    FS.isReeling = true
                    FS.status = "Reeling..."
                    local fishFn = getAddonRemote("Fishing")
                    if fishFn and fishFn:IsA("RemoteFunction") then
                        local th = task.spawn(function()
                            -- Wait briefly for RojoClient.Fishing + our QteKit.Run hook to claim the reel natively
                            task.wait(0.35)
                            if not isAliveEpoch() or not S.fish.enabled or isGuardPaused() then
                                FS.isReeling = false
                                FS.status = isGuardPaused() and "Paused" or "Idle"
                                return
                            end
                            -- If QteKit.Run hook is actively solving (including Rare/Epic/Legendary Shake), let it finish cleanly!
                            if FS._qteActive or (FS._qteHandledAt and (os.clock() - FS._qteHandledAt) < 2.5) then
                                local waitUntil = os.clock() + 8.0
                                while isAliveEpoch() and FS._qteActive and os.clock() < waitUntil do
                                    task.wait(0.15)
                                end
                                task.wait(0.55)
                                FS.isReeling = false
                                return
                            end
                            -- Fallback only if QteKit.Run wasn't hooked: pace by rarity Count + Shake before invoking Reel
                            local cnt = tonumber(payload.Count) or 3
                            local pace = cnt * 0.26 + (payload.Shake and 0.65 or 0)
                            task.wait(math.clamp(pace, 0.35, 3.0))
                            if not isAliveEpoch() or not S.fish.enabled or isGuardPaused() then
                                FS.isReeling = false
                                return
                            end
                            local ok, res = pcall(function() return fishFn:InvokeServer("Reel", payload.Token, true) end)
                            FS.isReeling = false
                            if not isAliveEpoch() then return end
                            if ok and type(res) == "table" and res.Caught then
                                FS.catches = FS.catches + 1
                                FS.lastFishName = tostring(res.Name or res.Kind or "Catch")
                                FS.status = "Caught " .. FS.lastFishName
                            else
                                FS.status = "Idle"
                            end
                        end)
                        if type(regTask) == "function" then regTask(th) end
                    end
                end
            end
        end))
    end

    spawnLoop("AutoFish", function()
        if not S.fish.enabled or isGuardPaused() then
            if FS.isWaitingBite or FS.isReeling then
                castSeq = castSeq + 1
                FS.isWaitingBite = false
                FS.isReeling = false
                if ClientCtx.TaskTokens and type(ClientCtx.bumpTaskTokens) == "function" then
                    ClientCtx.bumpTaskTokens("fishCast")
                end
            end
            FS.status = (S.fish.enabled and isGuardPaused()) and "Paused" or "Idle"
            task.wait(0.35)
            return
        end
        if not isLocalAlive() then task.wait(0.3); return end
        if FS.isReeling then task.wait(0.2); return end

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
            local spotKey = S.fish.locationMode
            local chosenSpot = WATER_SPOTS[spotKey]
            local waterPos = nil

            -- If user picked a specific spot (e.g. Cloud Sea / Hearthvale Dock / Jade Lake), travel there first
            if chosenSpot and (hrp.Position - chosenSpot.stand).Magnitude > 35 then
                FS.status = "Traveling to " .. tostring(spotKey) .. "..."
                moveToCFrame(CFrame.new(chosenSpot.stand), not S.ui.safeGlide, function()
                    return S.fish.enabled and not isGuardPaused()
                end)
                if not isAliveEpoch() or not S.fish.enabled or isGuardPaused() then return end
                task.wait(0.25)
                hrp = getHRP()
                if not hrp then return end
            end

            if chosenSpot and chosenSpot.cast and (hrp.Position - chosenSpot.stand).Magnitude <= 35 then
                waterPos = chosenSpot.cast
            else
                waterPos = findNearestWaterSurface(hrp.Position, 42)
                if not waterPos then
                    local fallback = WATER_SPOTS["Hearthvale Dock"]
                    FS.status = "Traveling to Hearthvale Dock..."
                    moveToCFrame(CFrame.new(fallback.stand), not S.ui.safeGlide, function()
                        return S.fish.enabled and not isGuardPaused()
                    end)
                    if not isAliveEpoch() or not S.fish.enabled or isGuardPaused() then return end
                    task.wait(0.25)
                    hrp = getHRP()
                    waterPos = fallback.cast or (hrp and findNearestWaterSurface(hrp.Position, 42))
                end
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
                    castSeq = castSeq + 1
                    local myCast = castSeq
                    local castTok = ClientCtx.TaskTokens and ClientCtx.TaskTokens.fishCast or 0
                    FS.isWaitingBite = true
                    FS.status = "Waiting for bite..."
                    -- Safety timeout reset if bite packet missed (BiteWait is 16-24s + 3s ApproachTime = 27s)
                    local delayHandle = task.delay(35, function()
                        local curTok = ClientCtx.TaskTokens and ClientCtx.TaskTokens.fishCast or 0
                        if isAliveEpoch() and curTok == castTok and castSeq == myCast and FS.isWaitingBite then
                            FS.isWaitingBite = false
                        end
                    end)
                    if type(regTask) == "function" then regTask(delayHandle) end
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
    function ClientCtx.teleportToPlace(name)
        for _, z in ipairs(ELD.ZONES) do
            if z.name == name or z.display == name then
                moveToXZ(z.center.X, z.center.Z, not S.ui.safeGlide)
                notify("Teleport", "Arrived at " .. z.name .. ".", 2.5)
                return true
            end
        end
        for _, p in ipairs(ELD.PLACES) do
            if p.name == name then
                moveToXZ(p.x, p.z, not S.ui.safeGlide)
                notify("Teleport", "Arrived at " .. p.name .. ".", 2.5)
                return true
            end
        end
        for _, sv in ipairs(ELD.SERVICES) do
            if sv.name == name then
                moveToXZ(sv.x, sv.z, not S.ui.safeGlide)
                notify("Teleport", "Arrived at " .. sv.name .. ".", 2.5)
                return true
            end
        end
        for _, b in ipairs(ELD.BOSSES) do
            if b.name == name or b.id == name then
                moveToXZ(b.x, b.z, not S.ui.safeGlide)
                notify("Teleport", "Arrived at " .. b.name .. " (Boss).", 2.5)
                return true
            end
        end
        return false
    end

    function ClientCtx.getNPCList()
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

    function ClientCtx.teleportToNPC(npcName)
        local inter = Workspace:FindFirstChild("Interactive")
        local npcs = inter and inter:FindFirstChild("NPCs")
        local npc = npcs and npcs:FindFirstChild(npcName)
        if npc then
            local ok, pv = pcall(function() return npc:GetPivot() end)
            if ok and pv then
                moveToCFrame(pv * CFrame.new(0, 0, -4.5), not S.ui.safeGlide)
                notify("NPC Teleport", "Arrived at " .. npcName .. ".", 2.5)
                return true
            end
        end
        notify("NPC Teleport", "NPC not found nearby: " .. tostring(npcName) .. ".", 3)
        return false
    end
end

-- ============================================================================
-- FLUFFY — 08 CHARACTER STATE, RUNTIME GUARDS & OVERLAY
-- ============================================================================
do
    local S              = ClientCtx.S
    local ELD            = ClientCtx.ELD
    local isAliveEpoch   = ClientCtx.isAliveEpoch
    local regConn        = ClientCtx.regConn
    local regCleanup     = ClientCtx.regCleanup
    local spawnLoop      = ClientCtx.spawnLoop
    local getChar        = ClientCtx.getChar
    local getHRP         = ClientCtx.getHRP
    local getHum         = ClientCtx.getHum
    local getModelPos    = ClientCtx.getModelPos
    local getMobHP       = ClientCtx.getMobHP
    local isMobAlive     = ClientCtx.isMobAlive
    local isBossModel    = ClientCtx.isBossModel
    local getMobDisplayName = ClientCtx.getMobDisplayName
    local getAllMobs      = ClientCtx.getAllMobs
    local isLocalAlive   = ClientCtx.isLocalAlive
    local moveToCFrame   = ClientCtx.moveToCFrame
    local setPhysicsHold = ClientCtx.setPhysicsHold
    local setNoclipOwner = ClientCtx.setNoclipOwner
    local isMoveActive   = ClientCtx.isMoveActive
    local notify         = ClientCtx.notify

    -- ========================================================================
    -- 1. SCOPED CLIENT MOVEMENT REPORT GUARD + FALL EXEMPT CUSHION
    -- Keep the legacy public function name; never replace game.__namecall.
    -- ========================================================================
    -- Registered callbacks may inline skip/report helpers. Hooking named helpers alone
    -- does not prevent those callback bodies from pulling the root or sending reports.
    -- Only exact, observed local guard sources are managed; other game code is untouched.
    -- BEGIN MOVEMENT CALLBACK GUARD
    local function getOwnershipLedger()
        local ledger = rawget(_G, "__ClientOwnership")
        if type(ledger) ~= "table" or ledger.version ~= 1 then
            ledger = {
                version = 1,
                callbacks = {},
                upvalues = {},
                extLinks = {},
                closureHooks = {},
                sprint = nil,
                conflicts = {},
                runtimeMap = {},
            }
            _G.__ClientOwnership = ledger
        end
        ledger.callbacks = ledger.callbacks or {}
        ledger.upvalues = ledger.upvalues or {}
        ledger.extLinks = ledger.extLinks or {}
        ledger.closureHooks = ledger.closureHooks or {}
        ledger.conflicts = ledger.conflicts or {}
        ledger.runtimeMap = ledger.runtimeMap or {}
        return ledger
    end
    local function setQuarantineState(stats, nextState)
        stats.state = nextState
        stats.quarantineState = nextState
    end
    local callbackEntries, callbackLastScan = {}, -math.huge
    local callbackStats = {
        supported=false, ready=false, active=false, state="DISCOVERING", quarantineState="DISCOVERING",
        disabled=0, discovered=0, byScript={}, conflicts=0, runtimeMap={},
    }
    ClientCtx.MovementCallbackStats = callbackStats
    local function restoreMovementCallbacks()
        local ledger = getOwnershipLedger()
        local hadOwned = false
        for _, entry in ipairs(callbackEntries) do
            if entry.owned then hadOwned = true; break end
        end
        if hadOwned then setQuarantineState(callbackStats, "RESTORING") end
        local anyConflict = false
        for _, entry in ipairs(callbackEntries) do
            if entry.owned then
                local okCur, curEnabled = pcall(function() return entry.connection.Enabled end)
                if okCur and curEnabled == true then
                    entry.owned = false
                    entry.ownershipState = "restoreConflict"
                    anyConflict = true
                    callbackStats.conflicts = (callbackStats.conflicts or 0) + 1
                    table.insert(ledger.conflicts, {
                        kind = "callback", guard = entry.guard, signal = entry.signal,
                        reason = "externally re-enabled before restore", at = os.clock(),
                    })
                else
                    local ok, err = pcall(function() entry.connection:Enable() end)
                    if ok and entry.connection.Enabled == true then
                        entry.owned = false
                        entry.ownershipState = "restored"
                    else
                        entry.ownershipState = "restoreConflict"
                        anyConflict = true
                        callbackStats.conflicts = (callbackStats.conflicts or 0) + 1
                        callbackStats.lastError = tostring(err or "enable failed")
                        table.insert(ledger.conflicts, {
                            kind = "callback", guard = entry.guard, signal = entry.signal,
                            reason = callbackStats.lastError, at = os.clock(),
                        })
                    end
                end
                if entry.ledgerKey and ledger.callbacks[entry.ledgerKey] then
                    ledger.callbacks[entry.ledgerKey].state = entry.ownershipState
                end
            end
        end
        callbackStats.active, callbackStats.ready, callbackStats.disabled = false, false, 0
        setQuarantineState(callbackStats, anyConflict and "DEGRADED" or "RESTORED")
    end
    local function updateMovementCallbackGuard(forceScan)
        local ledger = getOwnershipLedger()
        local myEpoch = ClientCtx.Epoch or 1
        local active = isAliveEpoch() and type(_G.__ClientMoveReportState)=="function"
            and _G.__ClientMoveReportState() == true
        callbackStats.active = active
        callbackStats.supported = type(getconnections)=="function"
        if not callbackStats.supported then
            restoreMovementCallbacks()
            setQuarantineState(callbackStats, "DEGRADED")
            return false
        end
        local now = os.clock()
        local scanInterval = (callbackStats.scanComplete and #callbackEntries > 0) and 8 or 4
        local shouldScan = (forceScan and (now - callbackLastScan) >= 1.5)
            or ((active or #callbackEntries == 0) and (now - callbackLastScan) >= scanInterval)
        if shouldScan then
            callbackLastScan = now
            callbackStats.scanComplete=true
            setQuarantineState(callbackStats, "DISCOVERING")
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
                            -- Preserve RenderStepped FPS smoothers in StandStillK2511p & MoveWatchK2611h.
                            local isFps = (signalName == "RenderStepped")
                                and (guard == "StandStillK2511p" or guard == "MoveWatchK2611h")
                            local category = isFps and "fps_lifecycle" or "movement_guard"
                            local ledgerKey = signalName .. "|" .. guard .. "|" .. tostring(fn)
                            local existing
                            for _, entry in ipairs(callbackEntries) do
                                if entry.fn==fn and entry.signal==signalName then existing=entry;break end
                            end
                            if existing then
                                existing.connection=connection
                                existing.category=category
                                existing.quarantineTarget=not isFps
                                seen[existing]=true
                            elseif type(connection.Enabled)=="boolean" then
                                local prior = ledger.callbacks[ledgerKey]
                                local inherited = (not connection.Enabled) and prior
                                    and (prior.state == "disabledByThisEpoch" or prior.state == "inheritedOwned")
                                local initState = connection.Enabled and "active"
                                    or (inherited and "inheritedOwned" or "observedDisabled")
                                local entry={
                                    connection=connection, fn=fn, signal=signalName,
                                    guard=guard, category=category, quarantineTarget=not isFps,
                                    wasEnabled=connection.Enabled or (inherited == true),
                                    owned=(inherited == true), ownershipState=initState,
                                    ownerEpoch=inherited and myEpoch or nil, ledgerKey=ledgerKey,
                                }
                                ledger.callbacks[ledgerKey] = {
                                    guard=guard, signal=signalName, category=category,
                                    state=initState, ownerEpoch=entry.ownerEpoch,
                                }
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
                elseif entry.owned then
                    pcall(function() entry.connection:Enable() end)
                    if entry.ledgerKey and ledger.callbacks[entry.ledgerKey] then
                        ledger.callbacks[entry.ledgerKey].state = "restored"
                    end
                end
            end
            callbackEntries=retained
            -- Record explicit non-connection / UNSUPPORTED guard surfaces in runtimeMap.
            ledger.runtimeMap["StandStillK2511p/StandStillAfkK2611h"] = {
                kind = "BindToRenderStep", category = "correction", status = "UNSUPPORTED",
                note = "RenderStep binding calling Humanoid:Move(Vector3.zero) when state_2.engaged",
            }
            ledger.runtimeMap["StandStillK2511p/slowLoop"] = {
                kind = "task.spawn", category = "reporter", status = "UNSUPPORTED_TELEMETRY_COVERED",
                coveredBy = "CreepReportK2511p_proxy",
            }
            ledger.runtimeMap["WeaponFloatGuardK2511j/loop"] = {
                kind = "task.spawn", category = "correction_and_reporter", status = "UNSUPPORTED_TELEMETRY_COVERED",
                coveredBy = "WeaponFloatGuard_hook+DriftReportK2511j_proxy",
            }
            callbackStats.runtimeMap = ledger.runtimeMap
        end
        local disabled, discovered, byScript, allDisabled = 0, 0, {}, true
        local externalEnableDetected = false
        for _, entry in ipairs(callbackEntries) do
            local ok, err = pcall(function()
                discovered=discovered+1
                if not entry.quarantineTarget then
                    ledger.runtimeMap[entry.guard.."/"..entry.signal] = {
                        kind = "RBXScriptConnection", category = entry.category, status = "PRESERVED",
                    }
                    return
                end
                if active and entry.wasEnabled then
                    if entry.connection.Enabled then
                        entry.owned=true
                        entry.ownerEpoch=myEpoch
                        entry.ownershipState=entry.ownershipState=="inheritedOwned" and "inheritedOwned" or "disabledByThisEpoch"
                        entry.connection:Disable()
                    end
                    if entry.connection.Enabled then
                        allDisabled=false
                        entry.ownershipState="externallyOwned"
                        externalEnableDetected=true
                        return
                    end
                    disabled=disabled+1
                    byScript[entry.guard]=(byScript[entry.guard] or 0)+1
                elseif active and not entry.connection.Enabled then
                    entry.ownershipState=entry.owned and entry.ownershipState or "observedDisabled"
                    disabled=disabled+1
                    byScript[entry.guard]=(byScript[entry.guard] or 0)+1
                elseif active and entry.connection.Enabled and not entry.wasEnabled then
                    -- Pre-disabled connection was externally enabled while guard is active: do not silently ignore.
                    entry.ownershipState="externallyOwned"
                    externalEnableDetected=true
                    allDisabled=false
                elseif not active and entry.owned then
                    local okCur, curEn = pcall(function() return entry.connection.Enabled end)
                    if okCur and curEn == true then
                        entry.owned=false
                        entry.ownershipState="restoreConflict"
                        callbackStats.conflicts=(callbackStats.conflicts or 0)+1
                        table.insert(ledger.conflicts, {
                            kind="callback", guard=entry.guard, signal=entry.signal,
                            reason="externally re-enabled before inactive restore", at=now,
                        })
                    else
                        entry.connection:Enable()
                        entry.owned=false
                        entry.ownershipState="restored"
                    end
                end
                if entry.ledgerKey and ledger.callbacks[entry.ledgerKey] then
                    ledger.callbacks[entry.ledgerKey].state = entry.ownershipState
                    ledger.callbacks[entry.ledgerKey].ownerEpoch = entry.ownerEpoch
                end
                ledger.runtimeMap[entry.guard.."/"..entry.signal] = {
                    kind = "RBXScriptConnection", category = entry.category,
                    status = entry.ownershipState, enabled = entry.connection.Enabled,
                }
            end)
            if not ok then allDisabled=false;callbackStats.lastError=tostring(err) end
        end
        callbackStats.disabled,callbackStats.discovered,callbackStats.byScript=disabled,discovered,byScript
        local mandatoryCovered = (byScript.StandStillK2511p or 0)>0
            and (byScript.DriftGuardK2511j or 0)>0 and (byScript.MoveWatchK2611h or 0)>0
        local verified = active and callbackStats.scanComplete and allDisabled and mandatoryCovered and not externalEnableDetected
        if not active then
            callbackStats.ready = false
            setQuarantineState(callbackStats, "RESTORED")
        elseif verified then
            setQuarantineState(callbackStats, "VERIFIED")
            callbackStats.ready = true
            setQuarantineState(callbackStats, "ACTIVE")
        else
            local prevState = callbackStats.state
            callbackStats.ready = false
            setQuarantineState(callbackStats, "DEGRADED")
            if prevState ~= "DEGRADED" and type(ClientCtx.stopAutomatedMovement) == "function" then
                local S = ClientCtx.S
                local moving = S and ((S.farm and S.farm.enabled) or (S.quests and S.quests.autoStoryQuest)
                    or (S.gather and S.gather.enabled) or (S.player and S.player.flyEnabled))
                local hasHold = ClientCtx.Combat and (ClientCtx.Combat.holdTarget ~= nil or ClientCtx.Combat.holdCF ~= nil)
                if moving or hasHold then
                    pcall(ClientCtx.stopAutomatedMovement, "GUARD_DEGRADED",
                        externalEnableDetected and "external_callback_reenable" or (callbackStats.lastError or "missing_mandatory_guard_coverage"))
                end
            end
        end
        callbackStats.lastUpdate=now
        local reportStats=_G.__ClientMoveReportStats
        if reportStats then reportStats.ready=callbackStats.ready; reportStats.quarantineState=callbackStats.state end
        return callbackStats.ready
    end
    ClientCtx.updateMovementCallbackGuard=updateMovementCallbackGuard
    regCleanup(restoreMovementCallbacks)
    -- END MOVEMENT CALLBACK GUARD

    local function ensureNamecallHook(forceScan)
        if ClientCtx.InstallLocked or not isAliveEpoch() then return false end
        local function computeGuardState()
            if ClientCtx.isGroundedMovement and ClientCtx.isGroundedMovement() then
                local nativeStats = _G.__ClientMoveReportStats
                if nativeStats then nativeStats.scope = "grounded-native" end
                return false
            end
            local movement = ClientCtx.Combat and ClientCtx.Combat.movement
            local glide = type(ClientCtx.isMoveActive)=="function" and ClientCtx.isMoveActive() or false
            local flight = S.player.flyEnabled == true
            local farmWindow = movement and os.clock() < (movement.guardUntil or 0) or false
            local automatic = S.farm.movementGuard and (glide or flight or farmWindow)
            local stats = _G.__ClientMoveReportStats
            if stats then
                stats.scope = S.player.acReportGuard and "manual" or (automatic and (glide and "glide" or flight and "flight" or "farm-grace") or "inactive")
            end
            return isAliveEpoch() and (S.player.acReportGuard or automatic)
        end
        _G.__ClientMoveReportState = computeGuardState
        _G.__ClientExtLinksGuardState = computeGuardState
        if type(filtergc) ~= "function" or type(hookfunction) ~= "function" then return false end
        if _G.__ClientMoveReportHookVer ~= 4 then
            _G.__ClientMoveReportHooks = _G.__ClientMoveReportHooks or {}
            if _G.__ClientMoveReportStats then _G.__ClientMoveReportStats.installed = _G.__ClientMoveReportStats.installed or {} end
            _G.__ClientMoveReportHookVer = 4
        end
        _G.__ClientMoveReportHooks = _G.__ClientMoveReportHooks or {}
        _G.__ClientMoveReportStats = _G.__ClientMoveReportStats or { blocked = 0, byScript = {}, installed = {} }
        local hooks, stats = _G.__ClientMoveReportHooks, _G.__ClientMoveReportStats
        local nowScan = os.clock()
        local ps = LocalPlayer and LocalPlayer:FindFirstChild("PlayerScripts")
        local rojoClient = ps and ps:FindFirstChild("RojoClient")
        local prefix = "Players." .. LocalPlayer.Name .. ".PlayerScripts.RojoClient."
        local canScan = (forceScan == true) or (stats.lastScan == nil) or ((nowScan - stats.lastScan) >= 8)
        if canScan then
            local ranAnyScan = false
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
                local fullKey = guardName .. "/" .. name
                local scriptPresent = (rojoClient == nil) or (rojoClient:FindFirstChild(guardName) ~= nil)
                if not stats.installed[fullKey] and scriptPresent then
                    ranAnyScan = true
                    local ok, err = pcall(function()
                        for _, fn in ipairs(filtergc("function", { Name = name }, false)) do
                            if debug.info(fn, "s") == prefix .. guardName and not hooks[fn] then
                                local original
                                original = hookfunction(fn, function(...)
                                    local state = _G.__ClientMoveReportState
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
                                    error("report hook did not return its original function")
                                end
                                hooks[fn] = guardName
                                hooks[original] = guardName .. "/original"
                                local ledger = rawget(_G, "__ClientOwnership")
                                if type(ledger) == "table" and type(ledger.closureHooks) == "table" then
                                    ledger.closureHooks[fn] = { guard = guardName, name = name, state = "disabledByThisEpoch", ownerEpoch = ClientCtx.Epoch }
                                end
                                stats.installed[guardName] = true
                                stats.installed[fullKey] = true
                            end
                        end
                    end)
                    if not ok then stats.lastError = tostring(err) end
                end
            end
            if ranAnyScan or stats.lastScan == nil then
                stats.lastScan = nowScan
            end
        end
        stats.advancedReady = stats.installed["DriftGuardK2511j/skipChar"] == true
            and stats.installed["DriftGuardK2511j/report"] == true
            and stats.installed["DriftGuardK2511j/reportStuck"] == true
            and stats.installed["DriftGuardK2511j/reportGhost"] == true
        stats.ready = stats.installed["MoveWatchK2611h/send"] == true and stats.installed["StandStillK2511p/skipChar"] == true and stats.installed["DriftGuardK2511j/skipChar"] == true
        stats.closureReady = stats.ready
        if ClientCtx.updateMovementCallbackGuard then stats.ready=ClientCtx.updateMovementCallbackGuard() end
        ClientCtx.MovementReportStats = stats
        return stats.ready
    end
    ClientCtx.ensureNamecallHook = ensureNamecallHook

    -- Hookless physical landing cushion for No Fall Damage (sets PlatformStand 1 tick near ground so FallDamageClient skips drop)
    local fallExemptHum = nil
    local function releaseFallExemption()
        fallExemptHum = nil
        setPhysicsHold("Fall", false)
    end
    ClientCtx.releaseFallExemption = releaseFallExemption
    regCleanup(releaseFallExemption)
    local fallRayParams = RaycastParams.new()
    fallRayParams.FilterType = Enum.RaycastFilterType.Exclude
    ClientCtx.regConn(RunService.Heartbeat:Connect(function()
        -- The landing cushion owns only one heartbeat, never a grounded-state latch.
        if fallExemptHum then
            releaseFallExemption()
            return
        end
        if not isAliveEpoch() or ClientCtx.isGroundedMovement() or not S.player.noFallDmg or S.player.flyEnabled then
            return
        end
        local char = getChar()
        local hrp = getHRP(char)
        local hum = getHum(char)
        if not hrp or not hum or hum.Health <= 0 or hum.PlatformStand or isMoveActive() then return end
        local vy = hrp.AssemblyLinearVelocity.Y
        if vy < -42 and hum.FloorMaterial == Enum.Material.Air then
            fallRayParams.FilterDescendantsInstances = { char }
            local fallRayLen = math.clamp(math.abs(vy) * 0.16, 10, 40)
            local hit = Workspace:Raycast(hrp.Position, Vector3.new(0, -fallRayLen, 0), fallRayParams)
            if hit then
                fallExemptHum = hum
                setPhysicsHold("Fall", true)
                hrp.AssemblyLinearVelocity = Vector3.new(hrp.AssemblyLinearVelocity.X, -15, hrp.AssemblyLinearVelocity.Z)
            end
        end
    end))

    -- PHYSICS BRIDGE: preserve the existing target path without the ground solver pushing it away.
    local function updateSnapbackPhysicsBridge()
        local combat=ClientCtx.Combat
        local movement=combat and combat.movement
        local ownsTarget=combat and (combat.holdTarget~=nil or combat.holdCF~=nil)
        local active=isAliveEpoch() and S.farm.movementGuard and isLocalAlive()
            and not (ClientCtx.isGroundedMovement and ClientCtx.isGroundedMovement())
            and (S.farm.enabled or S.quests.autoStoryQuest) and ownsTarget
            and not combat.playerGuardPaused and not combat.acAlertPaused and not S.player.flyEnabled
            and not isMoveActive() and not (movement and movement.blocked)
        -- Use the existing reference-counted ownership helpers; never touch another feature's owner.
        setPhysicsHold("SnapbackGuard",active==true)
        setNoclipOwner("SnapbackGuard",active==true)
        local stats=_G.__ClientMoveReportStats
        if stats then stats.physicsBridgeActive=active==true end
    end
    -- END PHYSICS BRIDGE FUNCTION
    regConn(RunService.PreSimulation:Connect(updateSnapbackPhysicsBridge))
    regCleanup(function()
        setPhysicsHold("SnapbackGuard",false)
        setNoclipOwner("SnapbackGuard",false)
        if _G.__ClientMoveReportStats then _G.__ClientMoveReportStats.physicsBridgeActive=false end
    end)

    -- Pre-arm only the identified local guard closures. No CFrame/speed/target writer is changed.
    ensureNamecallHook()
    function ClientCtx.getSnapbackGuardStatus()
        local stats=_G.__ClientMoveReportStats or {}
        local active=type(_G.__ClientMoveReportState)=="function" and _G.__ClientMoveReportState() or false
        return {version=_G.__ClientMoveReportHookVer,ready=stats.ready==true,active=active,
            scope=stats.scope,installed=stats.installed,advancedReady=stats.advancedReady==true,physicsBridgeActive=stats.physicsBridgeActive==true,
            driftChecksBypassed=stats.byScript and stats.byScript["DriftGuardK2511j/skipChar"] or 0,
            pullChecksBypassed=stats.pullChecksBypassed or 0,
            reportsSuppressed=stats.reportsSuppressed or 0,lastError=stats.lastError,lastScan=stats.lastScan,
            callbacks=ClientCtx.MovementCallbackStats,closureReady=stats.closureReady,
            flight=ClientCtx.FlightMovementStatus,physicsPhase="PreSimulation"}
    end
    local lastLazyStealthAt = 0
    local lastGuardRefreshAt = 0
    local guardBackoffSec = 4
    local function resetGuardBackoff()
        guardBackoffSec = 4
        lastGuardRefreshAt = 0
    end
    regConn(LocalPlayer.CharacterAdded:Connect(function()
        resetGuardBackoff()
        task.defer(function() if isAliveEpoch() then ensureNamecallHook(true) end end)
    end))
    local function attachRojoChildListener(rojoFolder)
        if not rojoFolder or ClientCtx.InstallLocked then return false end
        regConn(rojoFolder.ChildAdded:Connect(function(child)
            if child.Name=="MoveWatchK2611h" or child.Name=="StandStillK2511p" or child.Name=="WeaponFloatGuardK2511j" or child.Name=="DriftGuardK2511j" then
                resetGuardBackoff()
                task.defer(function()
                    if isAliveEpoch() and not ClientCtx.InstallLocked then
                        ensureNamecallHook(true)
                        if type(ClientCtx.installStealthGuard) == "function" then
                            ClientCtx.installStealthGuard(true)
                        end
                    end
                end)
            end
        end))
        return true
    end
    local guardScripts = LocalPlayer:FindFirstChild("PlayerScripts")
    guardScripts = guardScripts and guardScripts:FindFirstChild("RojoClient")
    local rojoListenerAttached = attachRojoChildListener(guardScripts)
    spawnLoop("SnapbackGuardRefresh",function()
        if ClientCtx.InstallLocked then task.wait(3); return end
        local ps = LocalPlayer:FindFirstChild("PlayerScripts")
        local rc = ps and ps:FindFirstChild("RojoClient")
        if not rojoListenerAttached and rc then
            rojoListenerAttached = attachRojoChildListener(rc)
        end
        updateMovementCallbackGuard()
        local nowTick = os.clock()
        if (nowTick - lastGuardRefreshAt) >= guardBackoffSec then
            lastGuardRefreshAt = nowTick
            -- Only scan when a missing guard script is actually present in RojoClient.
            local stats = ClientCtx.MovementReportStats
            local installed = stats and stats.installed or {}
            local needHookScan = false
            for _, pair in ipairs({
                { "MoveWatchK2611h", "MoveWatchK2611h/send" },
                { "StandStillK2511p", "StandStillK2511p/skipChar" },
                { "StandStillK2511p", "StandStillK2511p/report" },
                { "WeaponFloatGuardK2511j", "WeaponFloatGuardK2511j/report" },
                { "DriftGuardK2511j", "DriftGuardK2511j/skipChar" },
                { "DriftGuardK2511j", "DriftGuardK2511j/report" },
                { "DriftGuardK2511j", "DriftGuardK2511j/reportStuck" },
                { "DriftGuardK2511j", "DriftGuardK2511j/reportGhost" },
            }) do
                if not installed[pair[2]] and (rc == nil or rc:FindFirstChild(pair[1]) ~= nil) then
                    needHookScan = true
                    break
                end
            end
            if needHookScan then
                ensureNamecallHook()
            end
            local sStats = ClientCtx.StealthStats
            local cov = sStats and sStats.upvalueCoverage or {}
            local needCore = (not sStats or not sStats.sprintHooked or not sStats.acAlertConnected)
                or ((rc == nil or rc:FindFirstChild("StandStillK2511p") ~= nil) and not (cov.StandStillK2511p and cov.StandStillK2511p.state == "PATCHED"))
                or ((rc == nil or rc:FindFirstChild("DriftGuardK2511j") ~= nil) and not (cov.DriftGuardK2511j and cov.DriftGuardK2511j.state == "PATCHED"))
                or ((rc == nil or rc:FindFirstChild("MoveWatchK2611h") ~= nil) and not (cov.MoveWatchK2611h and cov.MoveWatchK2611h.state == "PATCHED"))
            local needLazyWeapon = (rc == nil or rc:FindFirstChild("WeaponFloatGuardK2511j") ~= nil)
                and not (cov.WeaponFloatGuardK2511j and cov.WeaponFloatGuardK2511j.state == "PATCHED")
                and (nowTick - lastLazyStealthAt) >= 20
            if (needCore or needLazyWeapon) and type(ClientCtx.installStealthGuard) == "function" then
                if needLazyWeapon then lastLazyStealthAt = nowTick end
                ClientCtx.installStealthGuard()
            end
            if needHookScan or needCore or needLazyWeapon then
                guardBackoffSec = math.min(guardBackoffSec * 2, 30)
            else
                guardBackoffSec = 10
            end
        end
        task.wait(3)
    end)

    -- ========================================================================
    -- RUNTIME GUARD: Direct upvalue filtering, externalLinks handling,
    -- SprintController speed hook, and ACAlert listener (all restored on Unload).
    -- ========================================================================
    local stealthStats = {
        installed = false,
        directRemotesBlocked = 0,
        upvaluesPatched = 0,
        externalLinksHooked = 0,
        sprintHooked = false,
        sprintRestoreMode = nil,
        acAlertConnected = false,
        acAlerts = 0,
        restoreConflicts = 0,
        remotes = {
            attempted = 0,
            dropped = 0,
            forwarded = 0,
            byRemote = {},
        },
        upvalueCoverage = {},
    }
    ClientCtx.StealthStats = stealthStats
    ClientCtx.ACAlerts = ClientCtx.ACAlerts or {}

    local function getStealthLedger()
        local ledger = rawget(_G, "__ClientOwnership")
        if type(ledger) ~= "table" or ledger.version ~= 1 then
            ledger = {
                version = 1,
                callbacks = {},
                upvalues = {},
                extLinks = {},
                closureHooks = {},
                sprint = nil,
                conflicts = {},
                runtimeMap = {},
            }
            _G.__ClientOwnership = ledger
        end
        ledger.upvalues = ledger.upvalues or {}
        ledger.extLinks = ledger.extLinks or {}
        ledger.closureHooks = ledger.closureHooks or {}
        ledger.conflicts = ledger.conflicts or {}
        return ledger
    end

    local patchedUpvalues = {}
    local hookedExternalFns = {}
    local remoteProxyCache = {}
    local sprintHookData = nil
    local acAlertConn = nil
    local stunModCached = nil
    local charStatsCached = nil

    local function isLocalStunnedOrRooted(char)
        if ReplicatedStorage and type(ReplicatedStorage.FindFirstChild) == "function" then
            local gd = ReplicatedStorage:FindFirstChild("GameData")
            local stuns = gd and gd:FindFirstChild("Stuns")
            local pName = LocalPlayer and LocalPlayer.Name
            local myStuns = (stuns and pName) and stuns:FindFirstChild(pName) or nil
            if myStuns and type(myStuns.GetChildren) == "function" and #myStuns:GetChildren() > 0 then
                return true
            end
        end
        if char and type(char.GetAttribute) == "function" then
            local seRoot = char:GetAttribute("SE_Root")
            if seRoot == true or (type(seRoot) == "number" and seRoot > 0) then
                return true
            end
        end
        if stunModCached == nil and ReplicatedStorage and type(ReplicatedStorage.FindFirstChild) == "function" and type(require) == "function" then
            local okM, mod = pcall(function()
                return require(ReplicatedStorage.Modules.Shared.Frameworks.CombatFramework.Stun)
            end)
            stunModCached = (okM and type(mod) == "table" and type(mod.NoStun) == "function") and mod or false
        end
        if stunModCached and char then
            local okNs, noStun = pcall(stunModCached.NoStun, char)
            if okNs and noStun == false then
                return true
            end
        end
        return false
    end
    ClientCtx.isLocalStunnedOrRooted = isLocalStunnedOrRooted

    local function getCharacterStatsMod()
        if charStatsCached ~= nil then return charStatsCached or nil end
        if ReplicatedStorage and type(ReplicatedStorage.FindFirstChild) == "function" and type(require) == "function" then
            local okC, cs = pcall(function()
                local cfgs = ReplicatedStorage:FindFirstChild("Configs")
                local mod = cfgs and cfgs:FindFirstChild("CHARACTER_STATS")
                return mod and require(mod) or nil
            end)
            if okC and type(cs) == "table" then
                charStatsCached = cs
                return cs
            end
        end
        charStatsCached = false
        return nil
    end

    local function isWeaponForeignPayload(remName, firstArg)
        if remName ~= "DriftReportK2511j" or type(firstArg) ~= "table" or firstArg.kind ~= "weapon" then
            return false
        end
        local owner = firstArg.player or firstArg.Player or firstArg.target
        if owner ~= nil and LocalPlayer ~= nil and owner ~= LocalPlayer then
            return true
        end
        local uid = firstArg.userId or firstArg.UserId
        if uid ~= nil and LocalPlayer and LocalPlayer.UserId ~= nil and uid ~= LocalPlayer.UserId then
            return true
        end
        local pname = firstArg.playerName or firstArg.PlayerName
        if type(pname) == "string" and LocalPlayer and type(LocalPlayer.Name) == "string" and pname ~= LocalPlayer.Name then
            return true
        end
        return false
    end

    local function getOrMakeRemoteProxy(realRemote, remNameHint)
        if type(realRemote) == "table" then
            local existingMeta = rawget(realRemote, "__clientProxy")
            if type(existingMeta) == "table" and existingMeta.real then
                realRemote = existingMeta.real
            end
        end
        local cached = remoteProxyCache[realRemote]
        if cached then
            local meta = rawget(cached, "__clientProxy")
            if meta and not meta.revoked then
                return cached
            end
        end
        local okN, actualName = pcall(function() return realRemote.Name end)
        local remName = (okN and type(actualName) == "string" and actualName) or tostring(remNameHint or "UnknownRemote")
        local proxyMeta = {
            real = realRemote,
            epoch = ClientCtx.Epoch,
            remoteName = remName,
            revoked = false,
        }
        local unpackFn = table.unpack or unpack
        local proxy
        proxy = {
            __clientProxy = proxyMeta,
            FireServer = function(selfArg, ...)
                local nArgs = select("#", ...)
                local args = { ... }
                local rStats = stealthStats.remotes
                rStats.attempted = rStats.attempted + 1
                local byR = rStats.byRemote[remName]
                if not byR then
                    byR = { attempted = 0, dropped = 0, forwarded = 0 }
                    rStats.byRemote[remName] = byR
                end
                byR.attempted = byR.attempted + 1

                local activeProxy = (not proxyMeta.revoked) and isAliveEpoch()
                local guardOn = activeProxy and type(_G.__ClientMoveReportState) == "function"
                    and _G.__ClientMoveReportState() == true
                if guardOn and not isWeaponForeignPayload(remName, args[1]) then
                    rStats.dropped = rStats.dropped + 1
                    byR.dropped = byR.dropped + 1
                    stealthStats.directRemotesBlocked = rStats.dropped
                    return nil
                end

                rStats.forwarded = rStats.forwarded + 1
                byR.forwarded = byR.forwarded + 1
                if selfArg == nil or selfArg == proxy then
                    return realRemote:FireServer(unpackFn(args, 1, nArgs))
                end
                return realRemote.FireServer(selfArg, unpackFn(args, 1, nArgs))
            end,
            IsA = function(_, cls)
                return realRemote:IsA(cls)
            end,
        }
        setmetatable(proxy, {
            __index = realRemote,
            __tostring = function() return tostring(realRemote) end,
        })
        remoteProxyCache[realRemote] = proxy
        return proxy
    end

    local TARGET_GUARD_SCRIPTS = {
        StandStillK2511p = true,
        MoveWatchK2611h = true,
        DriftGuardK2511j = true,
        WeaponFloatGuardK2511j = true,
    }
    local EXTERNAL_LINKS_SCRIPTS = {
        StandStillK2511p = true,
        MoveWatchK2611h = true,
    }
    local TARGET_REPORT_REMOTES = {
        CreepReportK2511p = true,
        MoveReportK2611h = true,
        DriftReportK2511j = true,
    }

    local stealthScanInProgress = false
    local function installStealthGuard(forceScan)
        if ClientCtx.InstallLocked or not isAliveEpoch() then return false end
        if stealthScanInProgress then return false end
        stealthScanInProgress = true
        stealthStats.installed = true
        local ledger = getStealthLedger()
        local myEpoch = ClientCtx.Epoch
        local getUps = getupvalues or (debug and debug.getupvalues)
        local setUp = setupvalue or (debug and debug.setupvalue)
        local fnInfo = debug and debug.info

        local playerName = LocalPlayer and type(LocalPlayer.Name) == "string" and LocalPlayer.Name ~= "" and LocalPlayer.Name or nil
        local prefix = playerName and ("Players." .. playerName .. ".PlayerScripts.RojoClient.") or nil
        local ps = LocalPlayer and type(LocalPlayer.FindFirstChild) == "function" and LocalPlayer:FindFirstChild("PlayerScripts") or nil
        local rojoClient = ps and type(ps.FindFirstChild) == "function" and ps:FindFirstChild("RojoClient") or nil

        local targetSourceMap = nil
        if prefix then
            targetSourceMap = {}
            for k in pairs(TARGET_GUARD_SCRIPTS) do
                targetSourceMap[prefix .. k] = k
            end
        end

        local function resolveTargetScript(fn)
            if type(fnInfo) == "function" then
                local okS, s = pcall(fnInfo, fn, "s")
                if okS and type(s) == "string" and s ~= "" then
                    -- Fast path: never fall through to getfenv(fn) on tens of thousands of unrelated functions
                    if targetSourceMap then
                        return targetSourceMap[s]
                    end
                    return TARGET_GUARD_SCRIPTS[s] and s or nil
                end
            end
            if type(getfenv) == "function" then
                local okEnv, env = pcall(getfenv, fn)
                local scr = okEnv and type(env) == "table" and rawget(env, "script") or nil
                if scr and type(scr.Name) == "string" and TARGET_GUARD_SCRIPTS[scr.Name] then
                    if rojoClient then
                        if scr.Parent == rojoClient then
                            return scr.Name
                        end
                    elseif not prefix then
                        return scr.Name
                    end
                end
            end
            return nil
        end

        local wantExtHook = (S and S.player and S.player.hookExternalLinks == true) or false
        ledger.extLinksByScript = ledger.extLinksByScript or {}
        local allCov = stealthStats.upvalueCoverage
        local function isScriptCovered(name)
            if rojoClient and not rojoClient:FindFirstChild(name) then return true end
            return allCov[name] and allCov[name].state == "PATCHED"
        end
        local allPatched = not forceScan
            and isScriptCovered("StandStillK2511p")
            and isScriptCovered("DriftGuardK2511j")
            and isScriptCovered("MoveWatchK2611h")
            and isScriptCovered("WeaponFloatGuardK2511j")
            and (not wantExtHook or stealthStats.externalLinksHooked >= 2)

        if not allPatched and type(getgc) == "function" then
            local okGc, objs = pcall(getgc, false)
            if okGc and type(objs) == "table" then
                local sliceStart = os.clock()
                for idxGc, fn in ipairs(objs) do
                    if idxGc % 1500 == 0 and (os.clock() - sliceStart) >= 0.004 then
                        task.wait()
                        if ClientCtx.InstallLocked or not isAliveEpoch() then
                            stealthScanInProgress = false
                            return false
                        end
                        sliceStart = os.clock()
                    end
                    if type(fn) == "function" then
                        local srcName = resolveTargetScript(fn)
                        if srcName then
                            local cov = stealthStats.upvalueCoverage[srcName]
                            if not cov then
                                cov = { closures = 0, patched = 0, state = "UNSEEN" }
                                stealthStats.upvalueCoverage[srcName] = cov
                            end
                            cov.closures = cov.closures + 1
                            if cov.state == "UNSEEN" then cov.state = "NIL_UNINIT" end

                            -- Never mutate upvalues of closures already patched/cloned by hookfunction()
                            local moveHooks = _G.__ClientMoveReportHooks
                            local isHookedClosure = type(moveHooks) == "table" and moveHooks[fn] ~= nil
                            if isHookedClosure then
                                cov.state = "PATCHED"
                            elseif type(getUps) == "function" and type(setUp) == "function" then
                                local okU, ups = pcall(getUps, fn)
                                if okU and type(ups) == "table" then
                                    for idx, val in pairs(ups) do
                                        local proxyMeta = (type(val) == "table") and rawget(val, "__clientProxy") or nil
                                        if type(proxyMeta) == "table" and proxyMeta.real and TARGET_REPORT_REMOTES[proxyMeta.remoteName] then
                                            cov.state = "PATCHED"
                                            local key = tostring(fn) .. "#" .. tostring(idx)
                                            if proxyMeta.epoch ~= myEpoch or proxyMeta.revoked then
                                                local newProxy = getOrMakeRemoteProxy(proxyMeta.real, proxyMeta.remoteName)
                                                local okSet = pcall(setUp, fn, idx, newProxy)
                                                if okSet then
                                                    local rec = {
                                                        fn = fn, idx = idx, orig = proxyMeta.real, proxy = newProxy,
                                                        script = srcName, remote = proxyMeta.remoteName,
                                                        state = "inheritedOwned", ownerEpoch = myEpoch,
                                                    }
                                                    patchedUpvalues[key] = rec
                                                    ledger.upvalues[key] = rec
                                                    cov.patched = cov.patched + 1
                                                    stealthStats.upvaluesPatched = stealthStats.upvaluesPatched + 1
                                                end
                                            elseif not patchedUpvalues[key] then
                                                patchedUpvalues[key] = {
                                                    fn = fn, idx = idx, orig = proxyMeta.real, proxy = val,
                                                    script = srcName, remote = proxyMeta.remoteName,
                                                    state = "disabledByThisEpoch", ownerEpoch = myEpoch,
                                                }
                                            end
                                        else
                                            local isInst = false
                                            if type(typeof) == "function" and typeof(val) == "Instance" then
                                                local okIsA, resIsA = pcall(val.IsA, val, "RemoteEvent")
                                                isInst = okIsA and resIsA == true
                                            elseif type(val) == "table" and not proxyMeta then
                                                isInst = type(rawget(val, "FireServer")) == "function" and type(rawget(val, "Name")) == "string"
                                            end
                                            if isInst then
                                                local okN, remName = pcall(function() return val.Name end)
                                                if okN and type(remName) == "string" and TARGET_REPORT_REMOTES[remName] then
                                                    cov.state = "PATCHED"
                                                    local key = tostring(fn) .. "#" .. tostring(idx)
                                                    if not patchedUpvalues[key] then
                                                        local proxy = getOrMakeRemoteProxy(val, remName)
                                                        local okSet = pcall(setUp, fn, idx, proxy)
                                                        if okSet then
                                                            local rec = {
                                                                fn = fn, idx = idx, orig = val, proxy = proxy,
                                                                script = srcName, remote = remName,
                                                                state = "disabledByThisEpoch", ownerEpoch = myEpoch,
                                                            }
                                                            patchedUpvalues[key] = rec
                                                            ledger.upvalues[key] = rec
                                                            cov.patched = cov.patched + 1
                                                            stealthStats.upvaluesPatched = stealthStats.upvaluesPatched + 1
                                                        end
                                                    end
                                                end
                                            end
                                        end
                                    end
                                end
                            end

                            if wantExtHook and EXTERNAL_LINKS_SCRIPTS[srcName]
                                and type(hookfunction) == "function" and type(fnInfo) == "function"
                                and not ledger.extLinksByScript[srcName]
                                and not hookedExternalFns[fn] and not ledger.extLinks[fn] then
                                local okN, fnName = pcall(fnInfo, fn, "n")
                                if okN and fnName == "externalLinks" then
                                    ledger.extLinksByScript[srcName] = fn
                                    local origFn
                                    origFn = hookfunction(fn, function(...)
                                        local stateFn = _G.__ClientExtLinksGuardState
                                        if type(stateFn) == "function" and stateFn() == true then
                                            return ""
                                        end
                                        return origFn(...)
                                    end)
                                    if type(origFn) == "function" then
                                        hookedExternalFns[fn] = origFn
                                        hookedExternalFns[origFn] = true
                                        ledger.extLinks[fn] = {
                                            fn = fn, orig = origFn, script = srcName,
                                            state = "disabledByThisEpoch", ownerEpoch = myEpoch,
                                        }
                                        ledger.extLinks[origFn] = { isOriginalClone = true, ownerEpoch = myEpoch }
                                        stealthStats.externalLinksHooked = stealthStats.externalLinksHooked + 1
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end

        if not sprintHookData and ReplicatedStorage and type(require) == "function" then
            pcall(function()
                local mods = ReplicatedStorage:FindFirstChild("Modules")
                local cl = mods and mods:FindFirstChild("Client")
                local ctrls = cl and cl:FindFirstChild("Controllers")
                local scMod = ctrls and ctrls:FindFirstChild("SprintController")
                if scMod then
                    local okSc, sc = pcall(require, scMod)
                    if okSc and type(sc) == "table" and type(sc.GetSprintSpeed) == "function" and type(sc.GetWalkSpeed) == "function" then
                        local existingSlot = ledger.sprint
                        if type(existingSlot) == "table" and existingSlot.mod == sc
                            and type(existingSlot.origSprint) == "function" and type(existingSlot.origWalk) == "function" then
                            existingSlot.active = true
                            existingSlot.epoch = myEpoch
                            existingSlot.state = "inheritedOwned"
                            existingSlot.handler = function(isSprint, ...)
                                local origFn = isSprint and existingSlot.origSprint or existingSlot.origWalk
                                local base = origFn(...)
                                if not existingSlot.active or existingSlot.epoch ~= ClientCtx.Epoch or not isAliveEpoch() then
                                    return base
                                end
                                local grounded = ClientCtx.isGroundedMovement and ClientCtx.isGroundedMovement() or false
                                local char = type(ClientCtx.getChar) == "function" and ClientCtx.getChar() or (LocalPlayer and LocalPlayer.Character)
                                if S.player.wsEnabled == true and not grounded and not isLocalStunnedOrRooted(char) then
                                    local target = tonumber(S.player.walkSpeed) or 32
                                    local cs = getCharacterStatsMod()
                                    local def = cs and (isSprint and cs.RUN_SPEED or cs.WALK_SPEED) or nil
                                    if type(base) == "number" and base > 0 and type(def) == "number" and def > 0 then
                                        return target * (base / def)
                                    end
                                    return target
                                end
                                return base
                            end
                            sprintHookData = existingSlot
                            stealthStats.sprintHooked = true
                        else
                            local origSprint, origWalk = sc.GetSprintSpeed, sc.GetWalkSpeed
                            local slot = {
                                active = true,
                                epoch = myEpoch,
                                mod = sc,
                                origSprint = origSprint,
                                origWalk = origWalk,
                                state = "disabledByThisEpoch",
                            }
                            slot.handler = function(isSprint, ...)
                                local origFn = isSprint and slot.origSprint or slot.origWalk
                                local base = origFn(...)
                                if not slot.active or slot.epoch ~= ClientCtx.Epoch or not isAliveEpoch() then
                                    return base
                                end
                                local grounded = ClientCtx.isGroundedMovement and ClientCtx.isGroundedMovement() or false
                                local char = type(ClientCtx.getChar) == "function" and ClientCtx.getChar() or (LocalPlayer and LocalPlayer.Character)
                                if S.player.wsEnabled == true and not grounded and not isLocalStunnedOrRooted(char) then
                                    local target = tonumber(S.player.walkSpeed) or 32
                                    local cs = getCharacterStatsMod()
                                    local def = cs and (isSprint and cs.RUN_SPEED or cs.WALK_SPEED) or nil
                                    if type(base) == "number" and base > 0 and type(def) == "number" and def > 0 then
                                        return target * (base / def)
                                    end
                                    return target
                                end
                                return base
                            end
                            slot.ourSprint = function(...) return slot.handler(true, ...) end
                            slot.ourWalk = function(...) return slot.handler(false, ...) end
                            sc.GetSprintSpeed = slot.ourSprint
                            sc.GetWalkSpeed = slot.ourWalk
                            sprintHookData = slot
                            ledger.sprint = slot
                            stealthStats.sprintHooked = true
                        end
                    end
                end
            end)
        end

        if not acAlertConn and ReplicatedStorage and type(ReplicatedStorage.FindFirstChild) == "function" then
            pcall(function()
                local ea = ReplicatedStorage:FindFirstChild("EldforgeAddons")
                local rems = ea and ea:FindFirstChild("Remotes")
                local acEv = rems and rems:FindFirstChild("ACAlert")
                if acEv and acEv.OnClientEvent then
                    acAlertConn = regConn(acEv.OnClientEvent:Connect(function(msg)
                        if not isAliveEpoch() then return end
                        local text = tostring(msg or "")
                        local log = ClientCtx.ACAlerts
                        table.insert(log, { at = os.clock(), msg = text })
                        while #log > 50 do table.remove(log, 1) end
                        stealthStats.acAlerts = #log
                        notify("Anti-Cheat Alert", text ~= "" and text or "Server alert received — pausing automation.", 6)
                        if S.guard and S.guard.acAlertGuard ~= false and ClientCtx.Combat then
                            ClientCtx.Combat.acAlertPaused = true
                            ClientCtx.Combat.playerGuardPaused = true
                            if type(ClientCtx.cancelMove) == "function" then pcall(ClientCtx.cancelMove) end
                            if type(ClientCtx.clearCombatHold) == "function" then pcall(ClientCtx.clearCombatHold) end
                            local tok = nil
                            if ClientCtx.TaskTokens then
                                ClientCtx.TaskTokens.acAlert = (ClientCtx.TaskTokens.acAlert or 0) + 1
                                tok = ClientCtx.TaskTokens.acAlert
                            end
                            local h = task.delay(6, function()
                                if not isAliveEpoch() or not ClientCtx.Combat then return end
                                if tok ~= nil and ClientCtx.TaskTokens and ClientCtx.TaskTokens.acAlert ~= tok then
                                    return
                                end
                                ClientCtx.Combat.acAlertPaused = false
                                if not (S.guard and S.guard.playerGuard) then
                                    ClientCtx.Combat.playerGuardPaused = false
                                end
                            end)
                            if type(ClientCtx.regTask) == "function" then ClientCtx.regTask(h) end
                        end
                    end))
                    stealthStats.acAlertConnected = acAlertConn ~= nil
                end
            end)
        end
        stealthScanInProgress = false
    end

    ClientCtx.installStealthGuard = installStealthGuard
    ClientCtx.getStealthStatus = function()
        return stealthStats
    end
    installStealthGuard(true)
    regConn(LocalPlayer.CharacterAdded:Connect(function()
        task.defer(function()
            if isAliveEpoch() and not ClientCtx.InstallLocked then installStealthGuard() end
        end)
    end))
    regCleanup(function()
        local ledger = getStealthLedger()
        for _, proxy in pairs(remoteProxyCache) do
            local meta = type(proxy) == "table" and rawget(proxy, "__clientProxy") or nil
            if type(meta) == "table" then meta.revoked = true end
        end
        local getUps = getupvalues or (debug and debug.getupvalues)
        local getUpVal = getupvalue or (debug and debug.getupvalue)
        local setUp = setupvalue or (debug and debug.setupvalue)
        if type(setUp) == "function" then
            for key, entry in pairs(patchedUpvalues) do
                local curOk, curVal = false, nil
                if type(getUpVal) == "function" then
                    curOk, curVal = pcall(getUpVal, entry.fn, entry.idx)
                elseif type(getUps) == "function" then
                    local okU, ups = pcall(getUps, entry.fn)
                    if okU and type(ups) == "table" then
                        curOk, curVal = true, ups[entry.idx]
                    end
                end
                if curOk and curVal == entry.orig then
                    entry.state = "restored"
                elseif curOk and entry.proxy ~= nil and curVal ~= entry.proxy then
                    entry.state = "restoreConflict"
                    stealthStats.restoreConflicts = (stealthStats.restoreConflicts or 0) + 1
                    table.insert(ledger.conflicts, {
                        kind = "upvalue", key = key, script = entry.script, remote = entry.remote,
                        reason = "upvalue modified externally before unload", at = os.clock(),
                    })
                else
                    local okSet = pcall(setUp, entry.fn, entry.idx, entry.orig)
                    entry.state = okSet and "restored" or "restoreConflict"
                end
                ledger.upvalues[key] = nil
            end
        end
        table.clear(patchedUpvalues)

        -- Deactivate closure hooks via global pass-through instead of calling restorefunction()
        -- on live RunService closures (avoids executor VM deadlocks/crashes during re-exec & unload).
        _G.__ClientMoveReportState = nil
        _G.__ClientExtLinksGuardState = nil
        for fn, origFn in pairs(hookedExternalFns) do
            if type(origFn) == "function" then
                local rec = ledger.extLinks[fn]
                if type(rec) == "table" then
                    rec.state = "restored"
                end
            end
        end
        table.clear(hookedExternalFns)

        if type(_G.__ClientMoveReportHooks) == "table" then
            for fn, tag in pairs(_G.__ClientMoveReportHooks) do
                if type(fn) == "function" and type(tag) == "string" and not tag:find("/original", 1, true) then
                    if ledger.closureHooks[fn] then
                        ledger.closureHooks[fn].state = "restored"
                    end
                end
            end
        end

        if sprintHookData then
            local slot = sprintHookData
            slot.active = false
            local sc = slot.mod
            local restoredSprint, restoredWalk = false, false
            pcall(function()
                if sc.GetSprintSpeed == slot.ourSprint then
                    sc.GetSprintSpeed = slot.origSprint
                    restoredSprint = true
                end
                if sc.GetWalkSpeed == slot.ourWalk then
                    sc.GetWalkSpeed = slot.origWalk
                    restoredWalk = true
                end
            end)
            if restoredSprint and restoredWalk then
                slot.state = "restored"
                stealthStats.sprintRestoreMode = "RESTORED"
                if ledger.sprint == slot then ledger.sprint = nil end
            else
                slot.state = "restoreConflict"
                stealthStats.sprintRestoreMode = "PASSTHROUGH_CHAIN_PRESERVED"
                table.insert(ledger.conflicts, {
                    kind = "sprint", reason = "external wrapper chained after hub hook; preserved via pass-through",
                    at = os.clock(),
                })
            end
            sprintHookData = nil
            stealthStats.sprintHooked = false
        end

        if acAlertConn then
            pcall(function() acAlertConn:Disconnect() end)
            acAlertConn = nil
            stealthStats.acAlertConnected = false
        end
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
    ClientCtx.FlightMovementStatus = flightStats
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
    ClientCtx.stopFlightCleanly = stopFlightCleanly

    local origCamFov = Workspace.CurrentCamera and Workspace.CurrentCamera.FieldOfView or 70
    local origMaxZoom = LocalPlayer.CameraMaxZoomDistance or 40
    local prevWsActive, prevJhActive = false, false
    local origJumpHeight = nil

    local function getSprintDesiredWalkSpeed()
        if ReplicatedStorage and type(ReplicatedStorage.FindFirstChild) == "function" and type(require) == "function" then
            local okSc, sc = pcall(function()
                return require(ReplicatedStorage.Modules.Client.Controllers.SprintController)
            end)
            if okSc and type(sc) == "table" and type(sc.GetWalkSpeed) == "function" then
                local isSpr = type(sc.IsSprinting) == "function" and sc.IsSprinting() or false
                if isSpr and type(sc.GetSprintSpeed) == "function" then
                    local okS, v = pcall(sc.GetSprintSpeed)
                    if okS and type(v) == "number" then return v end
                end
                local okW, v = pcall(sc.GetWalkSpeed)
                if okW and type(v) == "number" then return v end
            end
        end
        return 16
    end

    regCleanup(function()
        local cam = Workspace.CurrentCamera
        if cam then cam.FieldOfView = origCamFov end
        pcall(function() LocalPlayer.CameraMaxZoomDistance = origMaxZoom end)
        local char = getChar()
        local hum = getHum(char)
        if hum and not isLocalStunnedOrRooted(char) then
            if prevWsActive then
                hum.WalkSpeed = getSprintDesiredWalkSpeed()
            end
            if prevJhActive then
                hum.JumpHeight = origJumpHeight or 7.2
            end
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
        if ClientCtx.isGroundedMovement and ClientCtx.isGroundedMovement() then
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
                ClientCtx.cancelMove()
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
                    local nowClk = os.clock()
                    table.insert(flightStats.history, { time = nowClk, displacement = displacement })
                    if #flightStats.history > 16 then table.remove(flightStats.history, 1) end
                    if type(ClientCtx.classifyDisplacement) == "function" then
                        pcall(ClientCtx.classifyDisplacement, "FLIGHT", hrp.Position, flightCommand.Position, { correction = displacement })
                    end
                    local recentTotal, recentLarge = 0, 0
                    for _, ev in ipairs(flightStats.history) do
                        if (nowClk - ev.time) <= 20 then
                            recentTotal = recentTotal + 1
                            if ev.displacement > 30 then recentLarge = recentLarge + 1 end
                        end
                    end
                    if (recentLarge >= 2 or recentTotal >= 3) and type(ClientCtx.stopAutomatedMovement) == "function" then
                        flightStats.lastAction = "STOPPED_REPEATED_CORRECTIONS"
                        pcall(ClientCtx.stopAutomatedMovement, "REPEATED_CORRECTIONS", ("flight displacement %.1f"):format(displacement))
                        prevFlyOn = false
                        stopFlightCleanly()
                        return
                    else
                        flightStats.lastAction = "REBASE_CONTINUE"
                    end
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
            if ClientCtx.applyMovementStep then
                flightCommand = ClientCtx.applyMovementStep(hrp, flightGoal, stepDt, spd)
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
    if RunService.PostSimulation then
        regConn(RunService.PostSimulation:Connect(function()
            if not isAliveEpoch() or not S.player.flyEnabled then return end
            if type(ClientCtx.recordPhaseSample) == "function" then
                local char = getChar()
                local hrp = getHRP(char)
                local hum = getHum(char)
                if hrp and hum then
                    pcall(ClientCtx.recordPhaseSample, "PostSimulation_Fly", hrp, hum, flightCommand)
                end
            end
        end))
    end

    local restorePrompts
    local prevFovActive, prevZoomActive, prevInstantPrompts = false, false, false

    local BIND_PLAYER = "ClientPlayer_" .. tostring(ClientCtx.Epoch)
    RunService:BindToRenderStep(BIND_PLAYER, Enum.RenderPriority.Character.Value + 1, function(dt)
        if not isAliveEpoch() then return end

        local char = getChar()
        local hum  = getHum(char)
        local hrp  = getHRP(char)
        local cam  = Workspace.CurrentCamera
        local grounded = ClientCtx.isGroundedMovement and ClientCtx.isGroundedMovement() or false

        -- WalkSpeed / JumpHeight: respect StunHandler & Controls; let hooked SprintController drive WalkSpeed cleanly.
        local stunned = isLocalStunnedOrRooted(char)
        local noJump = char and type(char.GetAttribute) == "function" and char:GetAttribute("LimbNoJump")
        local wsActive = S.player.wsEnabled == true and not grounded and not stunned
        local jhActive = S.player.jhEnabled == true and not grounded and not stunned and not noJump
        if hum and hum.Health > 0 then
            if jhActive and origJumpHeight == nil then
                origJumpHeight = hum.JumpHeight
            end
            if wsActive then
                if not stealthStats.sprintHooked then
                    hum.WalkSpeed = tonumber(S.player.walkSpeed) or 32
                end
            elseif prevWsActive then
                if not stunned then hum.WalkSpeed = getSprintDesiredWalkSpeed() end
            end
            if jhActive then
                hum.JumpHeight = tonumber(S.player.jumpHeight) or 14
            elseif prevJhActive then
                if not stunned and not noJump then hum.JumpHeight = origJumpHeight or 7.2 end
            end
        end
        prevWsActive = wsActive
        prevJhActive = jhActive

        -- Instant Prompts toggle-off restore
        local instantOn = S.player.instantPrompts == true
        if prevInstantPrompts and not instantOn and restorePrompts then
            restorePrompts()
        end
        prevInstantPrompts = instantOn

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

        -- Visuals: FOV, Zoom, FullBright, No Screen Shake (restore defaults on toggle OFF)
        local fovActive = S.vis.fovEnabled == true
        if cam then
            if fovActive then
                cam.FieldOfView = tonumber(S.vis.fov) or 80
            elseif prevFovActive or S.vis.noShake then
                cam.FieldOfView = origCamFov
            end
        end
        prevFovActive = fovActive

        local zoomActive = S.vis.infZoom == true
        if zoomActive then
            LocalPlayer.CameraMaxZoomDistance = 400
        elseif prevZoomActive then
            pcall(function() LocalPlayer.CameraMaxZoomDistance = origMaxZoom end)
        end
        prevZoomActive = zoomActive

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

    function ClientCtx.setFullBrightEnabled(on)
        S.vis.fullBright = on
        if not on then restoreLighting() end
    end

    -- ========================================================================
    -- 3. INSTANT PROMPTS, CLICK TP, DEATH TP BACK & ANTI-AFK
    -- ========================================================================
    local origPromptHolds = {}
    restorePrompts = function()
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

    -- Auto Respawn (verified EldforgeAddons.Remotes.DeathScreen -> FireServer("Respawn")) + TP Back On Death + Death Webhook
    local lastDeathCF = nil
    local deathConn = nil
    local lastAutoRespawnAt = 0
    local function isCharacterDeadNow()
        local ch = LocalPlayer and LocalPlayer.Character
        if not ch then return true end
        local h = ch:FindFirstChildOfClass("Humanoid")
        if not h or h.Health <= 0 or h:GetState() == Enum.HumanoidStateType.Dead then return true end
        if ch:GetAttribute("Died") == true or ch:GetAttribute("FS_Ash") ~= nil then return true end
        return false
    end
    local function tryAutoRespawn(isRetry)
        if not isAliveEpoch() or not S.player.autoRespawn then return false end
        if LocalPlayer:GetAttribute("WarTeam") then return false end
        if LocalPlayer:GetAttribute("RaidOut") == true and LocalPlayer:GetAttribute("InRaid") ~= nil then return false end
        local pg = LocalPlayer:FindFirstChild("PlayerGui")
        local dGui = pg and pg:FindFirstChild("EldforgeDeathScreen")
        local screenOpen = dGui and dGui:IsA("ScreenGui") and dGui.Enabled == true
        if not screenOpen and not isCharacterDeadNow() then return false end
        local now = os.clock()
        if (now - lastAutoRespawnAt) < 2.0 then return false end
        local rem = getAddonRemote("DeathScreen")
        if not rem or not rem:IsA("RemoteEvent") then return false end
        lastAutoRespawnAt = now
        local ok = pcall(function() rem:FireServer("Respawn") end)
        if ok then
            notify("Auto Respawn", isRetry and "Retrying respawn confirmation..." or "Confirmed respawn.", 2.5)
            local th = task.delay(4.2, function()
                if not isAliveEpoch() or not S.player.autoRespawn then return end
                local curPg = LocalPlayer:FindFirstChild("PlayerGui")
                local curGui = curPg and curPg:FindFirstChild("EldforgeDeathScreen")
                if (curGui and curGui:IsA("ScreenGui") and curGui.Enabled) or isCharacterDeadNow() then
                    tryAutoRespawn(true)
                end
            end)
            if type(ClientCtx.regTask) == "function" then ClientCtx.regTask(th) end
        end
        return ok
    end
    ClientCtx.tryAutoRespawn = tryAutoRespawn

    do
        local dsRem = getAddonRemote("DeathScreen")
        if dsRem and dsRem:IsA("RemoteEvent") then
            regConn(dsRem.OnClientEvent:Connect(function(kind)
                if not isAliveEpoch() or not S.player.autoRespawn then return end
                if kind == "Show" then
                    local th = task.delay(0.35, function() tryAutoRespawn(false) end)
                    if type(ClientCtx.regTask) == "function" then ClientCtx.regTask(th) end
                end
            end))
        end
        local pg = LocalPlayer:FindFirstChild("PlayerGui")
        local dGui = pg and pg:FindFirstChild("EldforgeDeathScreen")
        if dGui and dGui:IsA("ScreenGui") then
            regConn(dGui:GetPropertyChangedSignal("Enabled"):Connect(function()
                if not isAliveEpoch() or not S.player.autoRespawn then return end
                if dGui.Enabled then
                    local th = task.delay(0.35, function() tryAutoRespawn(false) end)
                    if type(ClientCtx.regTask) == "function" then ClientCtx.regTask(th) end
                end
            end))
        end
    end

    local function hookCharDeath(char)
        if not char then return end
        local hum = char:WaitForChild("Humanoid", 5)
        if hum and isAliveEpoch() then
            if deathConn then pcall(function() deathConn:Disconnect() end) end
            deathConn = regConn(hum.Died:Connect(function()
                if not isAliveEpoch() then return end
                local hrp = char:FindFirstChild("HumanoidRootPart")
                if hrp then lastDeathCF = hrp.CFrame end
                if S.player.autoRespawn then
                    local th = task.delay(1.5, function()
                        if isAliveEpoch() and S.player.autoRespawn and LocalPlayer.Character == char then
                            tryAutoRespawn(false)
                        end
                    end)
                    if type(ClientCtx.regTask) == "function" then ClientCtx.regTask(th) end
                end
                if type(ClientCtx.sendWebhook) == "function"
                    and S.guard.webhookEvents and S.guard.webhookEvents.Death then
                    local posTxt = hrp and ("%d, %d, %d"):format(math.floor(hrp.Position.X), math.floor(hrp.Position.Y), math.floor(hrp.Position.Z)) or "unknown"
                    ClientCtx.sendWebhook("Player Died", "Character died at (" .. posTxt .. ").", 15158332)
                end
            end))
        end
    end
    if LocalPlayer.Character then task.spawn(hookCharDeath, LocalPlayer.Character) end
    regConn(LocalPlayer.CharacterAdded:Connect(function(newChar)
        task.spawn(hookCharDeath, newChar)
        if isAliveEpoch() and S.player.tpBackOnDeath and lastDeathCF then
            local saved = lastDeathCF
            lastDeathCF = nil
            task.spawn(function()
                local hrp = newChar:WaitForChild("HumanoidRootPart", 8)
                task.wait(0.35)
                if hrp and isAliveEpoch() then
                    moveToCFrame(saved + Vector3.new(0, 3, 0), not S.ui.safeGlide)
                    notify("Death Return", "Returned to your previous location.", 3)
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
    local staffCheckCache = {} -- [userId] = lastCheckedAt (TTL 120s; PlayerAdded checks new joiners immediately)
    local guardFriendCache = {} -- [userId] = { isFriend = bool, at = os.clock() } (TTL 60s)
    local function isPlayerFriendCached(plr)
        if not plr or plr == LocalPlayer then return false end
        local uid = plr.UserId
        local now = os.clock()
        local entry = guardFriendCache[uid]
        if entry and (now - entry.at) < 60 then
            return entry.isFriend
        end
        local okFr, isFr = pcall(function() return LocalPlayer:IsFriendsWith(uid) end)
        local val = (okFr and isFr == true)
        guardFriendCache[uid] = { isFriend = val, at = now }
        return val
    end
    regConn(Players.PlayerRemoving:Connect(function(plr)
        if plr then
            staffCheckCache[plr.UserId] = nil
            guardFriendCache[plr.UserId] = nil
        end
    end))

    local function checkPlayerStaff(plr, forceRecheck)
        if not plr or plr == LocalPlayer or alertedStaff[plr.UserId] then return false end
        local uid = plr.UserId
        local now = os.clock()
        if not forceRecheck and staffCheckCache[uid] and (now - staffCheckCache[uid]) < 120 then
            return false
        end
        staffCheckCache[uid] = now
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
            notify("Staff Detected", ("%s (@%s) · %s"):format(plr.DisplayName, plr.Name, reason), 8)
            if type(ClientCtx.sendWebhook) == "function" and S.guard.webhookEvents.Staff then
                ClientCtx.sendWebhook("Staff Detected", ("%s (@%s) joined server (%s)"):format(plr.DisplayName, plr.Name, reason), 16729156)
            end
            if S.guard.staffAction == "Server Hop" and type(ClientCtx.hopServer) == "function" then
                ClientCtx.hopServer()
            elseif S.guard.staffAction == "Sky Hide" then
                if ClientCtx.isGroundedMovement and ClientCtx.isGroundedMovement() and type(ClientCtx.teleportToPlace) == "function" then
                    ClientCtx.teleportToPlace("Adventurers' Guild")
                else
                    local hrp = getHRP()
                    if hrp then moveToCFrame(hrp.CFrame + Vector3.new(0, 260, 0), true) end
                end
            end
        end
        return isStaff
    end

    regConn(Players.PlayerAdded:Connect(function(plr)
        if isAliveEpoch() and S.guard.staffDetect then
            local tok = ClientCtx.TaskTokens and ClientCtx.TaskTokens.staffCheck or nil
            local h = task.delay(0.5, function()
                if not isAliveEpoch() or not S.guard.staffDetect then return end
                if tok ~= nil and ClientCtx.TaskTokens and ClientCtx.TaskTokens.staffCheck ~= tok then return end
                checkPlayerStaff(plr, true)
            end)
            if type(ClientCtx.regTask) == "function" then ClientCtx.regTask(h) end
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
                        if not isPlayerFriendCached(plr) then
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
                    if shouldPause ~= ClientCtx.Combat.playerGuardPaused then
                        if shouldPause or not ClientCtx.Combat.acAlertPaused then
                            ClientCtx.Combat.playerGuardPaused = shouldPause
                            notify("Player Guard", shouldPause and ("Paused near %s (%dm)."):format(tostring(nearestPlrName), gRange) or "Area clear — resuming automation.", 3)
                        end
                    end
                elseif not ClientCtx.Combat.acAlertPaused then
                    ClientCtx.Combat.playerGuardPaused = false
                end

                if S.guard.nearbyRetreat and nearestPlrDist <= (tonumber(S.guard.retreatRange) or 60) then
                    local act = S.guard.retreatAction
                    if act == "Server Hop" and type(ClientCtx.hopServer) == "function" then
                        ClientCtx.hopServer()
                    elseif act == "Hearthvale Safe" or (ClientCtx.isGroundedMovement and ClientCtx.isGroundedMovement()) then
                        ClientCtx.teleportToPlace("Adventurers' Guild")
                    else
                        moveToCFrame(CFrame.new(myPos.X, myPos.Y + 240, myPos.Z), true)
                    end
                    task.wait(2.5)
                end
            end
        elseif not ClientCtx.Combat.acAlertPaused then
            ClientCtx.Combat.playerGuardPaused = false
        end

        task.wait(0.45)
    end)

    -- ========================================================================
    -- 5. STREAMING-SAFE NATIVE SCREENGUI OVERLAY + PLAYER CHAMS
    -- ========================================================================
    local espGui = nil
    local espPool = {} -- [key] = { box, boxStroke, name, hpBg, hpFill, tracer, active, lastSeen }
    local chamPool = {} -- [model] = Highlight

    local function getEspGui()
        if espGui and espGui.Parent then return espGui end
        local parent = nil
        if type(gethui) == "function" then
            local okH, hui = pcall(gethui)
            if okH and hui then parent = hui end
        end
        if not parent then
            parent = pcall(function() return CoreGui.Name end) and CoreGui or LocalPlayer:FindFirstChild("PlayerGui")
        end
        if not parent then return nil end
        local sg = Instance.new("ScreenGui")
        sg.Name = "ClientEspGui"
        sg.ResetOnSpawn = false
        sg.IgnoreGuiInset = true
        sg.DisplayOrder = 100
        sg.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
        pcall(function() sg:SetAttribute("FluffyOwner", "Eldforge") end)
        sg.Parent = parent
        espGui = sg
        return sg
    end

    local function getOrAllocSlot(key)
        if espPool[key] then return espPool[key] end
        local parent = getEspGui()
        if not parent then return nil end

        local box = Instance.new("Frame")
        box.BackgroundTransparency = 1
        box.BorderSizePixel = 0
        box.Visible = false
        box.Parent = parent
        local stroke = Instance.new("UIStroke")
        stroke.Thickness = 1.4
        stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
        stroke.Parent = box

        local name = Instance.new("TextLabel")
        name.BackgroundTransparency = 1
        name.BorderSizePixel = 0
        name.Font = Enum.Font.GothamSemibold
        name.TextSize = 13
        name.TextStrokeTransparency = 0.25
        name.TextStrokeColor3 = Color3.new(0, 0, 0)
        name.AnchorPoint = Vector2.new(0.5, 1)
        name.Size = UDim2.fromOffset(220, 18)
        name.Visible = false
        name.Parent = parent

        local hpBg = Instance.new("Frame")
        hpBg.BackgroundColor3 = Color3.new(0, 0, 0)
        hpBg.BorderSizePixel = 0
        hpBg.Visible = false
        hpBg.Parent = parent

        local hpFill = Instance.new("Frame")
        hpFill.BackgroundColor3 = Color3.fromRGB(74, 222, 128)
        hpFill.BorderSizePixel = 0
        hpFill.AnchorPoint = Vector2.new(0, 1)
        hpFill.Position = UDim2.fromScale(0, 1)
        hpFill.Size = UDim2.fromScale(1, 1)
        hpFill.Parent = hpBg

        local tracer = Instance.new("Frame")
        tracer.BorderSizePixel = 0
        tracer.AnchorPoint = Vector2.new(0.5, 0.5)
        tracer.Visible = false
        tracer.Parent = parent

        local slot = {
            box       = box,
            boxStroke = stroke,
            name      = name,
            hpBg      = hpBg,
            hpFill    = hpFill,
            tracer    = tracer,
            active    = false,
        }
        espPool[key] = slot
        return slot
    end

    local function destroySlot(slot)
        if not slot then return end
        for _, obj in ipairs({ slot.box, slot.name, slot.hpBg, slot.tracer }) do
            if obj then pcall(function() obj:Destroy() end) end
        end
    end

    local function hideAllESP()
        for _, slot in pairs(espPool) do
            if slot.box then slot.box.Visible = false end
            if slot.name then slot.name.Visible = false end
            if slot.hpBg then slot.hpBg.Visible = false end
            if slot.tracer then slot.tracer.Visible = false end
        end
        for m, hl in pairs(chamPool) do
            pcall(function() hl:Destroy() end)
            chamPool[m] = nil
        end
    end

    regCleanup(function()
        for _, slot in pairs(espPool) do destroySlot(slot) end
        table.clear(espPool)
        hideAllESP()
        if espGui then pcall(function() espGui:Destroy() end); espGui = nil end
    end)

    local activeChams = {}

    local function drawEntitySlot(key, worldPos, labelText, col, hpFrac, modelForCham, dist, frameNow)
        local cam = Workspace.CurrentCamera
        if not cam or not worldPos then return end
        local maxD = tonumber(S.esp.maxDist) or 1500
        if dist > maxD then return end

        -- Chams for players (cap active highlights cleanly at 25)
        if modelForCham and S.esp.chams then
            activeChams[modelForCham] = true
            if not chamPool[modelForCham] or not chamPool[modelForCham].Parent then
                local chamCount = 0
                for _ in pairs(chamPool) do chamCount = chamCount + 1 end
                if chamCount < 25 then
                    local hl = Instance.new("Highlight")
                    hl.Name = "Highlight"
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

        local sp, onScr = cam:WorldToViewportPoint(worldPos + Vector3.new(0, 2, 0))
        if not onScr or sp.Z <= 0 then return end
        local slot = getOrAllocSlot(key)
        if not slot then return end
        slot.active = true
        slot.lastSeen = frameNow or os.clock()
        local scaleH = math.clamp(1600 / math.max(sp.Z, 4), 16, 110)
        local boxW = scaleH * 0.65
        local leftX = sp.X - boxW * 0.5
        local topY = sp.Y - scaleH * 0.4

        if slot.box then
            if S.esp.boxes then
                slot.box.Size = UDim2.fromOffset(boxW, scaleH)
                slot.box.Position = UDim2.fromOffset(leftX, topY)
                if slot.boxStroke then slot.boxStroke.Color = col end
                slot.box.Visible = true
            else
                slot.box.Visible = false
            end
        end

        if slot.name then
            if S.esp.names then
                local dTxt = S.esp.distance and (" [" .. math.floor(dist) .. "m]") or ""
                slot.name.Text = labelText .. dTxt
                slot.name.TextColor3 = col
                slot.name.Position = UDim2.fromOffset(sp.X, topY - 2)
                slot.name.Visible = true
            else
                slot.name.Visible = false
            end
        end

        if slot.hpBg and slot.hpFill then
            if hpFrac and S.esp.healthBar then
                local f = math.clamp(hpFrac, 0, 1)
                slot.hpBg.Position = UDim2.fromOffset(leftX - 6, topY)
                slot.hpBg.Size = UDim2.fromOffset(3, scaleH)
                slot.hpFill.Size = UDim2.fromScale(1, f)
                slot.hpFill.BackgroundColor3 = Color3.fromRGB(math.floor(255 * (1 - f)), math.floor(220 * f), 80)
                slot.hpBg.Visible = true
            else
                slot.hpBg.Visible = false
            end
        end

        if slot.tracer then
            if S.esp.tracers then
                local fx, fy = cam.ViewportSize.X * 0.5, cam.ViewportSize.Y - 12
                local dx, dy = sp.X - fx, sp.Y - fy
                local len = math.sqrt(dx * dx + dy * dy)
                slot.tracer.Position = UDim2.fromOffset((fx + sp.X) * 0.5, (fy + sp.Y) * 0.5)
                slot.tracer.Size = UDim2.fromOffset(len, 1.5)
                slot.tracer.Rotation = math.deg(math.atan2(dy, dx))
                slot.tracer.BackgroundColor3 = col
                slot.tracer.Visible = true
            else
                slot.tracer.Visible = false
            end
        end
    end

    local espHidden = true
    local lastEspPrune = 0
    local BIND_ESP = "ClientOverlay_" .. tostring(ClientCtx.Epoch)
    RunService:BindToRenderStep(BIND_ESP, Enum.RenderPriority.Last.Value, function()
        if not isAliveEpoch() then return end
        if not S.esp.enabled then
            if not espHidden then
                hideAllESP()
                espHidden = true
            end
            return
        end
        espHidden = false
        local frameNow = os.clock()
        table.clear(activeChams)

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
                            drawEntitySlot("P_" .. plr.UserId, pos, plr.DisplayName, Color3.fromRGB(96, 165, 250), frac, plr.Character, dist, frameNow)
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
                        drawEntitySlot(mob, pos, lbl, col, frac, nil, dist, frameNow)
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
                        drawEntitySlot(ch, pos, txt, col, nil, nil, (pos - refPos).Magnitude, frameNow)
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
                        drawEntitySlot(h, pos, h.Name, Color3.fromRGB(52, 211, 153), nil, nil, (pos - refPos).Magnitude, frameNow)
                    end
                end
            end
            local sp = Workspace:FindFirstChild("Spawners")
            local resFolder = sp and sp:FindFirstChild("Resources")
            local ores = resFolder and resFolder:FindFirstChild("Ores")
            if ores then
                for _, o in ipairs(ores:GetChildren()) do
                    local hp = tonumber(o:GetAttribute("Health"))
                    if (not hp or hp > 0) then
                        local pos = getModelPos(o)
                        if pos then
                            drawEntitySlot(o, pos, o.Name, Color3.fromRGB(167, 139, 250), nil, nil, (pos - refPos).Magnitude, frameNow)
                        end
                    end
                end
            end
            local trees = resFolder and resFolder:FindFirstChild("Trees")
            if trees then
                for _, t in ipairs(trees:GetChildren()) do
                    local hp = tonumber(t:GetAttribute("Health"))
                    if (not hp or hp > 0) then
                        local pos = getModelPos(t)
                        if pos then
                            drawEntitySlot(t, pos, t.Name, Color3.fromRGB(163, 230, 53), nil, nil, (pos - refPos).Magnitude, frameNow)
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
                        drawEntitySlot(n, pos, n.Name, Color3.fromRGB(250, 204, 21), nil, nil, (pos - refPos).Magnitude, frameNow)
                    end
                end
            end
        end

        -- Prune stale/disabled player chams immediately
        for m, hl in pairs(chamPool) do
            if (not S.esp.chams) or (not activeChams[m]) or (not m.Parent) or (not hl.Parent) then
                pcall(function() hl:Destroy() end)
                chamPool[m] = nil
            end
        end

        -- Hide unused slots and periodically prune stale ScreenGui elements
        local doPrune = (frameNow - lastEspPrune) >= 5
        if doPrune then lastEspPrune = frameNow end
        for key, slot in pairs(espPool) do
            if not slot.active then
                if doPrune and (frameNow - (slot.lastSeen or 0)) > 15 then
                    destroySlot(slot)
                    espPool[key] = nil
                else
                    if slot.box then slot.box.Visible = false end
                    if slot.name then slot.name.Visible = false end
                    if slot.hpBg then slot.hpBg.Visible = false end
                    if slot.tracer then slot.tracer.Visible = false end
                end
            end
        end
    end)

    regCleanup(function()
        pcall(function() RunService:UnbindFromRenderStep(BIND_ESP) end)
    end)

    function ClientCtx.runFPSBoost()
        S.vis.fpsBoost = true
        pcall(function() Lighting.GlobalShadows = false end)
        task.spawn(function()
            local topChildren = Workspace:GetChildren()
            local sliceStart = os.clock()
            local visited = 0
            local function processObj(d)
                if d and d.Parent then
                    if d:IsA("ParticleEmitter") or d:IsA("Trail") or d:IsA("Beam") then
                        pcall(function() d.Enabled = false end)
                    elseif d:IsA("Decal") or d:IsA("Texture") then
                        pcall(function() d.Transparency = 1 end)
                    end
                end
            end
            for _, top in ipairs(topChildren) do
                if not isAliveEpoch() then return end
                processObj(top)
                local list = top:GetDescendants()
                for i = 1, #list do
                    if not isAliveEpoch() then return end
                    processObj(list[i])
                    visited = visited + 1
                    if visited % 300 == 0 and (os.clock() - sliceStart) >= 0.004 then
                        task.wait()
                        sliceStart = os.clock()
                    end
                end
                if (os.clock() - sliceStart) >= 0.004 then
                    task.wait()
                    sliceStart = os.clock()
                end
            end
            if isAliveEpoch() then
                notify("FPS Booster", "Disabled particles, trails, and textures for better FPS.", 3)
            end
        end)
    end
end

-- ============================================================================
-- FLUFFY — 09 SESSION, WEBHOOK, RADAR HUD & CLEANUP
-- ============================================================================
do
    local S              = ClientCtx.S
    local ELD            = ClientCtx.ELD
    local isAliveEpoch   = ClientCtx.isAliveEpoch
    local regConn        = ClientCtx.regConn
    local regCleanup     = ClientCtx.regCleanup
    local spawnLoop      = ClientCtx.spawnLoop
    local getHRP         = ClientCtx.getHRP
    local getModelPos    = ClientCtx.getModelPos
    local isMobAlive     = ClientCtx.isMobAlive
    local isBossModel    = ClientCtx.isBossModel
    local getMobDisplayName = ClientCtx.getMobDisplayName
    local getAllMobs      = ClientCtx.getAllMobs
    local getAddonRemote = ClientCtx.getAddonRemote
    local notify         = ClientCtx.notify
    local cancelMove     = ClientCtx.cancelMove

    -- ========================================================================
    -- 1. DISCORD WEBHOOK HELPER
    -- ========================================================================
    local httpRequest = request or http_request or (syn and syn.request) or (fluxus and fluxus.request)
    function ClientCtx.sendWebhook(title, desc, colorDec)
        if not S.guard.webhookEnabled then return false end
        local url = tostring(S.guard.webhookUrl or "")
        if url == "" or not url:find("^https://discord") then return false end
        if type(httpRequest) ~= "function" then return false end

        local payload = HttpService:JSONEncode({
            username = "Fluffy · Eldforge",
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
        local th = task.spawn(function()
            if not isAliveEpoch() then return end
            pcall(httpRequest, {
                Url     = url,
                Method  = "POST",
                Headers = { ["Content-Type"] = "application/json" },
                Body    = payload,
            })
        end)
        if type(ClientCtx.regTask) == "function" then ClientCtx.regTask(th) end
        return true
    end

    -- ========================================================================
    -- 2. SERVER HOP & REJOIN
    -- ========================================================================
    function ClientCtx.rejoinServer()
        notify("Server", "Rejoining current server...", 3)
        pcall(function()
            TeleportService:TeleportToPlaceInstance(game.PlaceId, game.JobId, LocalPlayer)
        end)
    end

    function ClientCtx.hopServer()
        notify("Server Hop", "Searching for an open public server...", 3.5)
        local th = task.spawn(function()
            if not isAliveEpoch() then return end
            local ok, raw = pcall(function()
                return game:HttpGet(("https://games.roblox.com/v1/games/%d/servers/Public?sortOrder=Asc&limit=100"):format(game.PlaceId))
            end)
            if not isAliveEpoch() then return end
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
                        notify("Server Hop", ("Joining a new server (%d available)..."):format(#candidates), 3)
                        pcall(function()
                            TeleportService:TeleportToPlaceInstance(game.PlaceId, pick, LocalPlayer)
                        end)
                        return
                    end
                end
            end
            notify("Server Hop", "No public server list found — joining a random server...", 3)
            pcall(function() TeleportService:Teleport(game.PlaceId, LocalPlayer) end)
        end)
        if type(ClientCtx.regTask) == "function" then ClientCtx.regTask(th) end
    end

    -- ========================================================================
    -- 3. PROMO CODE REDEEMER
    -- ========================================================================
    ClientCtx.KNOWN_CODES = { "RELEASE", "SORRYFORBUG" }

    function ClientCtx.redeemCode(codeStr)
        local c = tostring(codeStr or ""):gsub("^%s+", ""):gsub("%s+$", "")
        if c == "" then return false end
        local rem = getAddonRemote("RedeemCode")
        if not rem or not rem:IsA("RemoteFunction") then
            notify("Redeem Code", "Code redemption is unavailable right now.", 3)
            return false
        end
        local ok, res = pcall(function() return rem:InvokeServer(c) end)
        local msg = (type(res) == "table" and (res.Message or res.Error or res.Msg)) or tostring(res)
        notify("Redeem Code", ("%s: %s"):format(c, ok and msg or "request failed."), 4)
        return ok
    end

    function ClientCtx.redeemAllKnownCodes()
        for _, c in ipairs(ClientCtx.KNOWN_CODES) do
            ClientCtx.redeemCode(c)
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
                local th = task.delay(0.25, function()
                    if not isAliveEpoch() or not m.Parent then return end
                    if isBossModel(m) and isMobAlive(m) then
                        local nm = getMobDisplayName(m)
                        local lv = m:GetAttribute("MobLevel") or "?"
                        notify("Boss Spawned", ("%s (Lv.%s) spawned."):format(nm, tostring(lv)), 5)
                        if S.guard.webhookEvents.Boss then
                            ClientCtx.sendWebhook("Boss Spawned", ("%s (Lv.%s) spawned in world!"):format(nm, tostring(lv)), 16492075)
                        end
                    end
                end)
                if type(ClientCtx.regTask) == "function" then ClientCtx.regTask(th) end
            end))
        end

        for _, dropFolderName in ipairs({ "RelicSpawns", "RaidSatchelDrops" }) do
            local f = Workspace:FindFirstChild(dropFolderName)
            if f then
                regConn(f.ChildAdded:Connect(function(ch)
                    if not isAliveEpoch() or not S.esp.bossNotifier then return end
                    notify("World Drop", ("%s dropped: %s."):format(dropFolderName == "RelicSpawns" and "Relic" or "Raid Satchel", ch.Name), 4)
                    if S.guard.webhookEvents.Drop then
                        ClientCtx.sendWebhook("Rare Drop Spawned", ("%s: %s"):format(dropFolderName, ch.Name), 5763719)
                    end
                end))
            end
        end
    end

    -- ========================================================================
    -- 5. FLOATING DRAGGABLE PLAYER RADAR HUD (ClientRadarGui)
    -- ========================================================================
    local radarGui, radarCanvas, radarCoordsLbl = nil, nil, nil
    local blipPool = {}

    local function ensureRadarHud()
        if radarGui and radarGui.Parent then return radarGui end
        local parent = pcall(function() return CoreGui.Name end) and CoreGui or LocalPlayer:WaitForChild("PlayerGui")
        local sg = Instance.new("ScreenGui")
        sg.Name = "ClientRadarGui"
        sg.ResetOnSpawn = false
        sg.IgnoreGuiInset = true
        sg.DisplayOrder = 40
        sg.Enabled = (S.esp.radarHud == true)
        sg:SetAttribute("FluffyOwner", "Eldforge")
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
            local ry = (dx * sinY + dz * cosY) / range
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
    -- 6. STRICT 6-PHASE CLEAN UNLOAD & BASELINE VERIFICATION
    -- ========================================================================
    function ClientCtx.Unload(opts)
        if ClientCtx.Unloaded or ClientCtx.Unloading then return end

        -- Phase 1: Stop all work producers & immediately pass-through global hook dispatchers
        ClientCtx.UnloadMode = (type(opts) == "table" and opts.isReexec == true) and "reexec" or "full"
        ClientCtx.Unloading = true
        ClientCtx.Unloaded = true
        _G.__ClientMoveReportState = nil
        _G.__ClientExtLinksGuardState = nil
        _G.__ClientMouseHitRedirect = nil
        if S.farm then
            S.farm.enabled = false
            S.farm.fastM1 = false
            S.farm.instaKill = false
            S.farm.instaKillVis = false
        end
        if S.quests then
            S.quests.autoStoryQuest = false
            S.quests.autoGuildBoard = false
            S.quests.autoBossBounty = false
        end
        if S.gather then
            S.gather.enabled = false
            S.gather.mineEnabled = false
            S.gather.chopEnabled = false
            S.gather.harvestEnabled = false
        end
        if S.fish then S.fish.enabled = false end
        if S.player then
            S.player.flyEnabled = false
            S.player.wsEnabled = false
            S.player.jhEnabled = false
            S.player.noclip = false
        end
        if S.parry then
            S.parry.enabled = false
            S.parry.recording = false
            S.parry.autoClash = false
            S.parry.autoQte = false
        end
        if S.lockon then S.lockon.enabled = false end
        if S.esp then
            S.esp.enabled = false
            S.esp.radarHud = false
        end
        -- Avoid calling UI toggle:SetValue(false) during teardown; their callbacks can spawn tasks or GC scans mid-unload.
        if type(cancelMove) == "function" then pcall(cancelMove) end
        if type(ClientCtx.clearCombatHold) == "function" then pcall(ClientCtx.clearCombatHold) end
        if type(ClientCtx.stopFlightCleanly) == "function" then pcall(ClientCtx.stopFlightCleanly) end
        if type(ClientCtx.releaseFallExemption) == "function" then pcall(ClientCtx.releaseFallExemption) end
        if ClientCtx.PE and type(ClientCtx.PE.clearHitboxViz) == "function" then
            pcall(ClientCtx.PE.clearHitboxViz)
        end

        -- Phase 2: Lock against any new installs / deferred re-arms
        ClientCtx.InstallLocked = true

        -- Phase 3: Cancel & drain all hub threads and pending tasks (zero backlog flush)
        if type(ClientCtx.bumpTaskTokens) == "function" then
            pcall(ClientCtx.bumpTaskTokens)
        end
        for _, th in ipairs(ClientCtx.Threads or {}) do
            pcall(task.cancel, th)
        end
        table.clear(ClientCtx.Threads)
        if type(ClientCtx.PendingTasks) == "table" then
            for _, th in ipairs(ClientCtx.PendingTasks) do
                pcall(task.cancel, th)
            end
            table.clear(ClientCtx.PendingTasks)
        end

        -- Phase 4: Restore interventions (ownership-checked via Cleanups)
        for _, fn in ipairs(ClientCtx.Cleanups or {}) do
            pcall(fn)
        end
        table.clear(ClientCtx.Cleanups)

        -- Phase 5: Disconnect all listeners, unbind RenderSteps, and unload UI
        for _, conn in ipairs(ClientCtx.Connections or {}) do
            pcall(function() conn:Disconnect() end)
        end
        table.clear(ClientCtx.Connections)
        local ep = tostring(ClientCtx.Epoch or "")
        if RunService and type(RunService.UnbindFromRenderStep) == "function" then
            for _, bindName in ipairs({
                "ClientCombatHold_" .. ep,
                "ClientTargetLock_" .. ep,
                "ClientPlayer_" .. ep,
                "ClientOverlay_" .. ep,
            }) do
                pcall(function() RunService:UnbindFromRenderStep(bindName) end)
            end
        end
        pcall(function()
            local lib = ClientCtx.Library
            if type(lib) == "table" then
                -- Destroy ScreenGui first so UI is never left orphaned if Library:Unload() yields or errors
                if lib.ScreenGui then
                    pcall(function() lib.ScreenGui:Destroy() end)
                end
                if type(lib.Unload) == "function" then
                    if ClientCtx.UnloadMode == "reexec" then
                        -- Detach asynchronously on re-exec so a yielding Library:Unload() cannot stall boot
                        task.spawn(function() pcall(function() lib:Unload() end) end)
                    else
                        pcall(function() lib:Unload() end)
                    end
                end
            end
        end)

        -- Phase 6: Verify baseline & write LastUnloadReport
        local ledger = rawget(_G, "__ClientOwnership")
        local restoredCount, conflictCount, untouchedCount = 0, 0, 0
        local function tally(tbl)
            if type(tbl) ~= "table" then return end
            for _, entry in pairs(tbl) do
                if type(entry) == "table" then
                    if entry.state == "restored" then
                        restoredCount = restoredCount + 1
                    elseif entry.state == "restoreConflict" then
                        conflictCount = conflictCount + 1
                    elseif entry.state == "observedDisabled" or entry.state == "externallyOwned" then
                        untouchedCount = untouchedCount + 1
                    end
                end
            end
        end
        if type(ledger) == "table" then
            tally(ledger.callbacks)
            tally(ledger.upvalues)
            tally(ledger.extLinks)
            tally(ledger.closureHooks)
            if type(ledger.sprint) == "table" then
                if ledger.sprint.state == "restored" then
                    restoredCount = restoredCount + 1
                elseif ledger.sprint.state == "restoreConflict" then
                    conflictCount = conflictCount + 1
                elseif ledger.sprint.state == "observedDisabled" or ledger.sprint.state == "externallyOwned" then
                    untouchedCount = untouchedCount + 1
                end
            end
            if type(ledger.conflicts) == "table" then
                conflictCount = math.max(conflictCount, #ledger.conflicts)
            end
        end
        local remConn = #(ClientCtx.Connections or {})
        local remThreads = #(ClientCtx.Threads or {})
        local remTasks = #(ClientCtx.PendingTasks or {})
        ClientCtx.LastUnloadReport = {
            ok = (conflictCount == 0 and remConn == 0 and remThreads == 0 and remTasks == 0 and ClientCtx.Unloaded == true and ClientCtx.InstallLocked == true),
            epoch = ClientCtx.Epoch,
            at = os.clock(),
            restoredCount = restoredCount,
            conflictCount = conflictCount,
            untouchedCount = untouchedCount,
            remainingConnections = remConn,
            remainingThreads = remThreads,
            remainingPendingTasks = remTasks,
            installLocked = ClientCtx.InstallLocked == true,
        }
        ClientCtx.Unloading = false
    end
end

-- User-approved 256px UI copy; the original PNG remains in assets/fluffy-logo.png.
do
    local branding = {
        asset = "assets/fluffy-logo-ui.png",
        url = "https://raw.githubusercontent.com/bevankeren/eldforge/refs/heads/main/assets/fluffy-logo-ui.png",
        cache = "ClientBrandLogo-a15c144f340e.png",
        sha256 = "a15c144f340eba24df14393d3f1140db87ff19bd993e118a5974f3134a3d6e6d",
        bytes = 49117,
        state = "UNRESOLVED",
        revision = "native-logo-v2",
    }
    -- Keep the supplied design, pink color and dark background; no AI redrawing.
    ClientCtx.Branding = branding

    local function validLogo(data)
        return type(data) == "string" and #data == branding.bytes
            and data:sub(1, 8) == "\137PNG\r\n\26\n"
    end

    function ClientCtx.resolveBrandLogo(allowNetwork)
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
        if allowNetwork == false then
            return nil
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

    function ClientCtx.styleBrandLogoImages(image)
        local library = ClientCtx.Library
        local gui = library and library.ScreenGui
        if not image or not gui then return end
        -- Single pass over UI descendants instead of three separate full traversals.
        local holder, menuButton = nil, nil
        for _, object in ipairs(gui:GetDescendants()) do
            if (object:IsA("ImageLabel") or object:IsA("ImageButton")) and object.Image == image then
                -- The menu icon is normally theme-tinted; this artwork must remain pink.
                local registry = library.Registry and library.Registry[object]
                if type(registry) == "table" then registry.ImageColor3 = nil end
                object.ImageColor3 = Color3.new(1, 1, 1)
                object.ScaleType = Enum.ScaleType.Fit
                object:SetAttribute("ClientBrandLogo", true)
            elseif object:IsA("TextLabel") then
                if not holder and object.Text == "Fluffy" then
                    local parent = object.Parent
                    for _ = 1, 4 do
                        if not parent then break end
                        local layout = parent:FindFirstChildOfClass("UIListLayout")
                        if layout and layout.FillDirection == Enum.FillDirection.Horizontal then holder = parent; break end
                        parent = parent.Parent
                    end
                end
                if not menuButton and object.Text:find("Fluffy", 1, true) == 1 and object.Parent and object.Parent:IsA("TextButton") then
                    menuButton = object.Parent
                end
            end
        end
        if not holder then branding.mountState = "HEADER_NOT_FOUND"; return end
        local logo = holder:FindFirstChild("ClientBrandLogo")
        if not logo then
            logo = Instance.new("ImageLabel")
            logo.Name = "ClientBrandLogo"
            logo.BackgroundTransparency = 1
            logo.BorderSizePixel = 0
            logo.ClipsDescendants = true
            logo.Size = UDim2.fromOffset(26, 26)
            logo.LayoutOrder = -1
            logo.Parent = holder
            Instance.new("UICorner", logo).CornerRadius = UDim.new(0, 7)
        end
        logo.Image, logo.ImageColor3, logo.ScaleType = image, Color3.new(1, 1, 1), Enum.ScaleType.Fit
        logo:SetAttribute("ClientBrandLogo", true)
        for _, object in ipairs(holder:GetChildren()) do
            if object ~= logo and (object:IsA("ImageLabel")
                or (object:IsA("TextLabel") and (object.Text == "F" or object.Text == "FH"))) then
                object.Visible = false
            end
        end
        branding.headerImage, branding.mountState, branding.state = logo, "MOUNTED", "LOADING"

        -- Minimalist single-line graphite pill rendered inside a centered card so library
        -- Size/MouseEnter tweens can never resize, distort, or jitter the visible pill.
        if menuButton then
            if library.Registry and type(library.Registry[menuButton]) == "table" then
                library.Registry[menuButton].BackgroundColor3 = nil
                library.Registry[menuButton].TextColor3 = nil
            end
            menuButton.AutoButtonColor = false
            menuButton.ClipsDescendants = false
            menuButton.BackgroundTransparency = 1

            -- Disable library hover listeners on menuButton so hovering never triggers size/position jitter
            if type(getconnections) == "function" then
                for _, sig in ipairs({ menuButton.MouseEnter, menuButton.MouseLeave }) do
                    local okC, list = pcall(getconnections, sig)
                    if okC and type(list) == "table" then
                        for _, c in ipairs(list) do
                            pcall(function() c:Disable() end)
                        end
                    end
                end
            end

            -- Hide legacy library chrome/labels while preserving native click & drag on menuButton
            for _, ch in ipairs(menuButton:GetChildren()) do
                if ch:IsA("UIScale") or ch.Name == "ClientPillGradient" or ch.Name == "ClientBrandMenuLogo" or ch.Name == "ClientPillContent" or ch.Name == "ClientPillCard" then
                    pcall(function() ch:Destroy() end)
                elseif ch:IsA("TextLabel") then
                    ch.Visible = false
                elseif ch:IsA("UIStroke") then
                    if library.Registry and type(library.Registry[ch]) == "table" then
                        library.Registry[ch].Color = nil
                    end
                    ch.Enabled = false
                    ch.Transparency = 1
                    if type(ClientCtx.regConn) == "function" then
                        ClientCtx.regConn(ch:GetPropertyChangedSignal("Transparency"):Connect(function()
                            if ch.Transparency ~= 1 then ch.Transparency = 1 end
                        end))
                        ClientCtx.regConn(ch:GetPropertyChangedSignal("Enabled"):Connect(function()
                            if ch.Enabled then ch.Enabled = false end
                        end))
                    end
                end
            end
            -- Prevent BeverlyLIB minimize fade-in tween from flashing the old 169x40 button background
            if type(ClientCtx.regConn) == "function" then
                ClientCtx.regConn(menuButton:GetPropertyChangedSignal("BackgroundTransparency"):Connect(function()
                    if menuButton.BackgroundTransparency ~= 1 then
                        menuButton.BackgroundTransparency = 1
                    end
                end))
            end

            local card = Instance.new("Frame")
            card.Name = "ClientPillCard"
            card.AnchorPoint = Vector2.new(0.5, 0.5)
            card.Position = UDim2.fromScale(0.5, 0.5)
            card.AutomaticSize = Enum.AutomaticSize.X
            card.Size = UDim2.fromOffset(0, 34)
            card.BackgroundColor3 = Color3.fromRGB(17, 18, 23)
            card.BackgroundTransparency = 0.06
            card.BorderSizePixel = 0
            card.ZIndex = 4
            card.Parent = menuButton
            Instance.new("UICorner", card).CornerRadius = UDim.new(1, 0)

            local pillStroke = Instance.new("UIStroke", card)
            pillStroke.Color = Color3.fromRGB(58, 62, 76)
            pillStroke.Thickness = 1
            pillStroke.Transparency = 0.22

            local pad = Instance.new("UIPadding", card)
            pad.PaddingLeft = UDim.new(0, 8)
            pad.PaddingRight = UDim.new(0, 13)

            local layout = Instance.new("UIListLayout", card)
            layout.FillDirection = Enum.FillDirection.Horizontal
            layout.VerticalAlignment = Enum.VerticalAlignment.Center
            layout.SortOrder = Enum.SortOrder.LayoutOrder
            layout.Padding = UDim.new(0, 8)

            local menuLogo = Instance.new("ImageLabel")
            menuLogo.Name = "ClientBrandMenuLogo"
            menuLogo.LayoutOrder = 1
            menuLogo.Size = UDim2.fromOffset(20, 20)
            menuLogo.BackgroundTransparency = 1
            menuLogo.ClipsDescendants = true
            menuLogo.Image = image
            menuLogo.ImageColor3 = Color3.new(1, 1, 1)
            menuLogo.ScaleType = Enum.ScaleType.Fit
            menuLogo.ZIndex = 5
            menuLogo:SetAttribute("ClientBrandLogo", true)
            menuLogo.Parent = card
            Instance.new("UICorner", menuLogo).CornerRadius = UDim.new(1, 0)

            local titleLbl = Instance.new("TextLabel")
            titleLbl.Name = "Title"
            titleLbl.LayoutOrder = 2
            titleLbl.AutomaticSize = Enum.AutomaticSize.X
            titleLbl.Size = UDim2.fromOffset(0, 20)
            titleLbl.BackgroundTransparency = 1
            titleLbl.Font = Enum.Font.GothamBold
            titleLbl.Text = "Fluffy"
            titleLbl.TextSize = 13
            titleLbl.TextColor3 = Color3.fromRGB(238, 240, 246)
            titleLbl.ZIndex = 5
            titleLbl.Parent = card

            local sep = Instance.new("Frame")
            sep.Name = "Sep"
            sep.LayoutOrder = 3
            sep.Size = UDim2.fromOffset(1, 12)
            sep.BackgroundColor3 = Color3.fromRGB(64, 68, 82)
            sep.BorderSizePixel = 0
            sep.ZIndex = 5
            sep.Parent = card

            local statusLbl = Instance.new("TextLabel")
            statusLbl.Name = "Subtitle"
            statusLbl.LayoutOrder = 4
            statusLbl.AutomaticSize = Enum.AutomaticSize.X
            statusLbl.Size = UDim2.fromOffset(0, 20)
            statusLbl.BackgroundTransparency = 1
            statusLbl.Font = Enum.Font.GothamMedium
            statusLbl.Text = "-- fps · -- ms"
            statusLbl.TextSize = 12
            statusLbl.TextColor3 = Color3.fromRGB(156, 163, 180)
            statusLbl.ZIndex = 5
            statusLbl.Parent = card

            -- Motionless, color-only hover highlight
            local hoverInfo = TweenInfo.new(0.14, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
            if type(ClientCtx.regConn) == "function" then
                ClientCtx.regConn(menuButton.MouseEnter:Connect(function()
                    pcall(function()
                        TweenService:Create(card, hoverInfo, { BackgroundColor3 = Color3.fromRGB(25, 27, 34) }):Play()
                        TweenService:Create(pillStroke, hoverInfo, { Color = Color3.fromRGB(96, 102, 122), Transparency = 0.06 }):Play()
                    end)
                end))
                ClientCtx.regConn(menuButton.MouseLeave:Connect(function()
                    pcall(function()
                        TweenService:Create(card, hoverInfo, { BackgroundColor3 = Color3.fromRGB(17, 18, 23) }):Play()
                        TweenService:Create(pillStroke, hoverInfo, { Color = Color3.fromRGB(58, 62, 76), Transparency = 0.22 }):Play()
                    end)
                end))
            end

            ClientCtx.updateMenuPill = function(statusText, statusColor)
                if not menuButton or not menuButton.Parent then return end
                menuButton.BackgroundTransparency = 1
                for _, child in ipairs(menuButton:GetChildren()) do
                    if child:IsA("TextLabel") then child.Visible = false end
                end
                if type(statusText) == "string" and statusText ~= "" then
                    statusLbl.Text = statusText
                end
                if typeof(statusColor) == "Color3" then
                    statusLbl.TextColor3 = statusColor
                end
            end

            branding.menuImage = menuLogo
            branding.menuButton = menuButton
            branding.menuCard = card
        end
        -- A registered URI is not proof that Roblox decoded and displayed it.
        if type(ClientCtx.regConn) == "function" then
            local function loaded()
                if logo.IsLoaded then branding.state = "READY" end
            end
            if branding.watchedImage ~= logo then
                if branding.loadConnection then branding.loadConnection:Disconnect() end
                branding.watchedImage = logo
                branding.loadConnection = ClientCtx.regConn(logo:GetPropertyChangedSignal("IsLoaded"):Connect(loaded))
                if task and type(task.delay) == "function" then
                    local timer = task.delay(8, function()
                        if type(ClientCtx.isAliveEpoch) == "function" and not ClientCtx.isAliveEpoch() then return end
                        if logo.Parent then
                            if logo.IsLoaded then
                                branding.state = "READY"
                            else
                                branding.state = "LOAD_FAILED"
                                if type(ClientCtx.notify) == "function" then
                                    ClientCtx.notify("Logo", "Executor failed to load logo image.", 5)
                                end
                            end
                        end
                    end)
                    if type(ClientCtx.Threads) == "table" then table.insert(ClientCtx.Threads, timer) end
                end
            end
            loaded()
        end
    end
end

-- ============================================================================
-- FLUFFY — 10 UI BUILDER (CLEAN 10-TAB UX, PROGRESSIVE DISCLOSURE & SAVEMANAGER)
-- ============================================================================
do
    _G.__ClientPreUIId = type(getthreadidentity) == "function" and getthreadidentity() or -1
    if type(setthreadidentity) == "function" then
        pcall(setthreadidentity, 8)
    end
    _G.__ClientUIErr = nil
    local okUI, errUI = xpcall(function()
    local Library     = ClientCtx.Library
    local SaveManager = ClientCtx.SaveManager
    local S           = ClientCtx.S
    local ELD         = ClientCtx.ELD
    local PE          = ClientCtx.PE
    local THEMES      = ClientCtx.THEMES
    local applyTheme  = ClientCtx.applyTheme
    local isAliveEpoch= ClientCtx.isAliveEpoch
    local spawnLoop   = ClientCtx.spawnLoop
    local getPingSec  = ClientCtx.getPingSec
    local getStatVal  = ClientCtx.getStatVal
    local getEquippedToolInfo = ClientCtx.getEquippedToolInfo
    local notify      = ClientCtx.notify

    local uiReady = false
    local function notifyToggle(title, enabled, onText)
        if not uiReady then return end
        notify(title, enabled and (onText or "Enabled.") or "Disabled.", 2.2)
    end

    -- Shared widget references kept in one table to stay well below Luau's 200-local cap
    local ui = {}

    -- Smooth FPS tracker for footer readout
    local curFps = 60
    if ClientCtx.UIFpsConnection then ClientCtx.UIFpsConnection:Disconnect() end
    ClientCtx.UIFpsConnection = ClientCtx.regConn(RunService.RenderStepped:Connect(function(dt)
        if dt > 0.001 then
            curFps = curFps * 0.9 + (1 / dt) * 0.1
        end
    end))

    local isFreeEdition = (ClientCtx.AllowInstaKill == false) or (ClientCtx.Edition == "Free")
    local editionBadge  = isFreeEdition and ("v" .. S.version .. " Free") or ("v" .. S.version)

    local brandLogo = type(ClientCtx.resolveBrandLogo) == "function" and ClientCtx.resolveBrandLogo(false) or nil
    local Window = Library:CreateWindow({
        Title                  = "Fluffy",
        Icon                   = brandLogo,
        IconSize               = UDim2.fromOffset(30, 30),
        Version                = isFreeEdition and "Eldforge Free" or "Eldforge",
        TabLayout              = "Side",
        Username               = true,
        AdaptiveColumns        = true,
        ScriptStatus           = true,
        ScriptHeartbeatTimeout = 12,
        GlobalSearch           = true,
        Badge                  = editionBadge,
        FooterLeft             = "RightShift · Menu    Ctrl+K · Search",
        FooterRight            = editionBadge,
        Size                   = UDim2.fromOffset(760, 505),
        SideTabsWidth          = 152,
        Center                 = true,
        AutoShow               = true,
        CornerRadius           = 10,
        ToggleButtonIcon       = brandLogo or "layout-grid",
        Resizable              = true,
        NotifySide             = S.ui.notifySide or "Right",
        ToggleKeybind          = Enum.KeyCode.RightShift,
    })
    ClientCtx.Window = Window
    applyTheme(S.ui.theme)
    if type(ClientCtx.styleBrandLogoImages) == "function" then
        if brandLogo then
            ClientCtx.styleBrandLogoImages(brandLogo)
        elseif type(ClientCtx.resolveBrandLogo) == "function" then
            task.spawn(function()
                local fetched = ClientCtx.resolveBrandLogo(true)
                if fetched and isAliveEpoch() then
                    ClientCtx.styleBrandLogoImages(fetched)
                end
            end)
        end
    end

    if Library.ScreenGui then
        pcall(function() Library.ScreenGui:SetAttribute("FluffyOwner", "Eldforge") end)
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

    -- Bidirectional config migration: preserves both old Toggle profiles and prior compact Multi-Dropdown profiles
    local legacyIds = {
        FarmOptions       = { "FarmBossRoute" },
        FarmActions       = { "AutoAttackM1", "AutoHeavy", "AutoSkills", "AutoWeaponArt", "AutoRaceSkill", "AutoSpirit" },
        ParryAssists      = { "ParryFaceAttacker", "ParryHitboxCheck", "AutoClash", "AutoQte" },
        ParryTargets      = { "ParryIgnoreMobs", "ParryIgnorePlrs" },
        RecorderOptions   = { "ParryLearnHits", "ParryLogHud", "ParryVerbose" },
        LockAssists       = { "LockCamLock", "LockFaceTarget", "LockSkillAim" },
        LockFilters       = { "LockLOS", "LockIgnFriends", "LockIgnGuild" },
        LockOverlays      = { "LockHighlight", "LockReticle", "LockTracer", "LockFovCircle", "LockBanner" },
        HarvestTargets    = { "GatherHerbs", "GatherChests", "GatherRelics" },
        GatherTravel      = { "GatherGlide", "GatherStealth" },
        EspTargets        = { "EspPlayers", "EspFarPlrs", "EspMobs", "EspBosses", "EspChests", "EspResources", "EspNPCs" },
        EspDetails        = { "EspBoxes", "EspNames", "EspHP", "EspDist", "EspTracers", "EspChams" },
        CameraOptions     = { "FullBright", "NoShake", "InfZoom" },
        MovementPerks     = { "InfStam", "NoDashCd", "InstPrompt", "ClickTp" },
        PlayerProtection  = { "NoFallDmg", "AntiAfk" },
    }
    local promotedMultiToToggle = {
        GuildTasks        = { { "Hunts", "AutoGuildBoard" }, { "Bounties", "AutoBossBounty" } },
        MovementOverrides = { { "Walk speed", "WsEnabled" }, { "Jump height", "JhEnabled" } },
        MovementExtras    = { { "Noclip", "Noclip" }, { "Auto respawn", "AutoRespawn" }, { "Return on death", "TpDeath" } },
        WorldOverlays     = { { "Spawn alerts", "BossNotifier" }, { "Radar", "RadarHud" } },
        CameraOptions     = { { "Custom FOV", "FovEnabled" } },
        FarmOptions       = { { "Bow auto-aim", "BowAutoAim" } },
    }
    local legacyBindings = {}
    local function migrateCompactConfig(decoded)
        if type(decoded) ~= "table" or type(decoded.objects) ~= "table" then return decoded end
        local present, merged = {}, {}
        for _, object in ipairs(decoded.objects) do present[object.idx] = true end
        local promoted = {}
        for _, object in ipairs(decoded.objects) do
            local binding = legacyBindings[object.idx]
            if binding and object.type == "Toggle" and not present[binding.id] then
                local selected = merged[binding.id]
                if not selected then
                    selected = {}
                    local opt = Library.Options and Library.Options[binding.id]
                    if opt and type(opt.Value) == "table" then
                        for label, active in pairs(opt.Value) do selected[label] = active end
                    end
                    merged[binding.id] = selected
                end
                local active = object.value == true
                if binding.inverse then active = not active end
                selected[binding.label] = active or nil
            elseif object.idx == "SafeGlide" and not present.TravelStyle then
                table.insert(promoted, { type = "Dropdown", idx = "TravelStyle", value = object.value and "Glide" or "Direct", multi = false })
                present.TravelStyle = true
            elseif object.type == "Dropdown" and type(object.value) == "table" then
                local map = promotedMultiToToggle[object.idx]
                if map then
                    for _, pair in ipairs(map) do
                        local lbl, newToggleId = pair[1], pair[2]
                        if not present[newToggleId] then
                            table.insert(promoted, { type = "Toggle", idx = newToggleId, value = object.value[lbl] == true })
                            present[newToggleId] = true
                        end
                    end
                end
                if object.idx == "MovementExtras" and not present.MovementPerks then
                    local perks = {}
                    for _, lbl in ipairs({ "Inf stamina", "No dash cooldown", "Instant prompts", "Ctrl + click TP" }) do
                        if object.value[lbl] == true then perks[lbl] = true end
                    end
                    table.insert(promoted, { type = "Dropdown", idx = "MovementPerks", value = perks, multi = true })
                    present.MovementPerks = true
                end
            end
        end
        for id, selected in pairs(merged) do
            table.insert(decoded.objects, { type = "Dropdown", idx = id, value = selected, multi = true })
        end
        for _, item in ipairs(promoted) do
            table.insert(decoded.objects, item)
        end
        return decoded
    end

    -- Multi-select checklist helper (for homogeneous filter/assist checklists only)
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
            if entries[index] then
                legacyBindings[oldId] = { id = id, label = entries[index][1], inverse = entries[index][3] }
            end
        end
        ready = true
        return option
    end

    local function bindMulti(box, id, text, tbl, key, keysOrder, tooltip)
        local entries = {}
        for _, keyName in ipairs(keysOrder) do
            table.insert(entries, { keyName, keyName, false, function(on)
                if type(tbl[key]) ~= "table" then tbl[key] = {} end
                tbl[key][keyName] = on or nil
            end })
        end
        return bindFlags(box, id, text, tbl[key], entries, tooltip)
    end

    -- Shared option lists
    local zoneNames = {}
    for _, z in ipairs(ELD.ZONES) do table.insert(zoneNames, z.name) end
    local bossNameList = {}
    for _, b in ipairs(ELD.BOSSES) do table.insert(bossNameList, b.name) end

    -- Categories (4 balanced groups: Combat, World, Player, Settings)
    local catCombat   = Window:AddCategory("Combat")
    local catWorld    = Window:AddCategory("World")
    local catPlayer   = Window:AddCategory("Player")
    local catSettings = Window:AddCategory("Settings")

    -- ========================================================================
    -- 1. COMBAT -> FARM
    -- ========================================================================
    do
        local tab    = catCombat:AddTab("Farm", "sword", "Targets, positioning & rotation")
        local gbLeft = tab:AddLeftGroupbox("Target & Position")
        local gbRight= tab:AddRightGroupbox("Attack & Bow")

        local tgFarm = gbLeft:AddToggle("FarmEnabled", {
            Text = "Auto Farm", Default = S.farm.enabled,
            Tooltip = "Automatically positions around targets and executes your combat rotation",
            Callback = function(v)
                S.farm.enabled = v
                if v then ClientCtx.resetCombatMovement() end
                if not v and not S.quests.autoStoryQuest then
                    ClientCtx.cancelMove()
                    ClientCtx.clearCombatHold()
                end
                notifyToggle("Auto Farm", v)
            end,
        })
        ClientCtx.Toggles.FarmEnabled = tgFarm
        tgFarm:AddKeyPicker("FarmKey", { Default = "None", Mode = "Toggle", Text = "Auto Farm", Callback = function(v) tgFarm:SetValue(v) end })

        local ddFarmMode = gbLeft:AddDropdown("FarmMode", {
            Text = "Target Mode", Default = S.farm.mode,
            Values = { "Nearest Mob", "Specific Mob", "Selected Zone", "Bosses Only", "Guild Hunt / Bounty" },
            Callback = function(v) S.farm.mode = v end,
        })

        local depSpecific = gbLeft:AddDependencyBox()
        depSpecific:SetupDependencies({ { ddFarmMode, "Specific Mob" } })
        depSpecific:AddDropdown("FarmSpecificMob", {
            Text = "Mob", Default = S.farm.specificMob, Values = ELD.MOB_NAMES, Searchable = true,
            Callback = function(v) S.farm.specificMob = v end,
        })

        local depZone = gbLeft:AddDependencyBox()
        depZone:SetupDependencies({ { ddFarmMode, "Selected Zone" } })
        depZone:AddDropdown("FarmSelectedZone", {
            Text = "Zone", Default = S.farm.selectedZone, Values = zoneNames,
            Callback = function(v) S.farm.selectedZone = v end,
        })

        local depBoss = gbLeft:AddDependencyBox()
        depBoss:SetupDependencies({ { ddFarmMode, "Bosses Only" } })
        bindMulti(depBoss, "FarmBossTargets", "Boss Filter", S.farm, "bossTargets", bossNameList, "Leave empty to target all bosses")

        gbLeft:AddDropdown("FarmPosMode", {
            Text = "Position", Default = S.farm.posMode,
            Values = { "Behind", "Kiting", "Above", "Below", "Stand Front" },
            Tooltip = "Behind/Stand Front stay close; Kiting holds ranged standoff with LOS & MobHome leash",
            Callback = function(v) S.farm.posMode = v end,
        })
        gbLeft:AddSlider("FarmDist", {
            Text = "Distance", Default = S.farm.dist, Min = 2, Max = 45, Rounding = 1, Suffix = " st",
            Tooltip = "Standoff distance (Kiting enforces >= 16 st for bows; Long Shot uses 44+ st)",
            Callback = function(v) S.farm.dist = v end,
        })
        bindFlags(gbLeft, "FarmOptions", "Farm Rules", S.farm, {
            { "Boss route",          "bossRoute" },
            { "Auto equip",          "autoEquip" },
            { "Auto unleash spider", "autoSpiderUnleash" },
        }, "Cycle boss spawns, keep weapon equipped, and auto break free from spider webs")
        ui.lblFarmStatus = gbLeft:AddLabel("Target: Idle", true)

        bindFlags(gbRight, "FarmActions", "Skills & Attacks", S.farm, {
            { "Primary",    "autoAttack" },
            { "Heavy",      "autoHeavy" },
            { "Skills",     "autoSkills" },
            { "Weapon art", "autoWeaponArt" },
            { "Race skill", "autoRaceSkill" },
            { "Spirit",     "autoSpirit" },
        }, "Cooldown-aware combat rotation")

        local tgFastM1 = gbRight:AddToggle("FastM1", {
            Text = "Fast M1", Default = S.farm.fastM1,
            Tooltip = "Rapid M1 pulse (also works manually when Auto Farm is off)",
            Callback = function(v)
                S.farm.fastM1 = v
                if v then ClientCtx.resetCombatMovement() end
            end,
        })
        ClientCtx.Toggles.FastM1 = tgFastM1
        tgFastM1:AddKeyPicker("FastM1Key", { Default = "None", Mode = "Toggle", Text = "Fast M1", Callback = function(v) tgFastM1:SetValue(v) end })

        gbRight:AddDivider()
        local tgSkillRot = gbRight:AddToggle("SkillRotationOpen", {
            Text = "Skill Rotation & Filter", Default = false,
            Tooltip = "Choose which equipped skills to cast, their priority order, and Priority vs Sequence mode",
        })
        local depSkillRot = gbRight:AddDependencyBox()
        depSkillRot:SetupDependencies({ { tgSkillRot, true } })
        depSkillRot:AddDropdown("SkillMode", {
            Text = "Cast Mode", Default = S.farm.skillMode or "Priority",
            Values = { "Priority", "Sequence" },
            Tooltip = "Priority: always cast highest-priority ready skill | Sequence: cycle 1 -> 2 -> 3 -> 4 in order",
            Callback = function(v) S.farm.skillMode = v or "Priority" end,
        })
        local function fetchSkillChoices()
            local eq = type(ClientCtx.getEquippedClassSkillList) == "function" and ClientCtx.getEquippedClassSkillList() or {}
            local prioVals = { "Auto" }
            for _, sk in ipairs(eq) do table.insert(prioVals, sk) end
            return eq, prioVals
        end
        local initSkills, initPrioVals = fetchSkillChoices()
        local ddSkillFilter = depSkillRot:AddDropdown("SkillFilter", {
            Text = "Allowed Skills", Values = initSkills, Default = S.farm.skillFilter or {}, Multi = true,
            Tooltip = "Empty = use all equipped skills; select specific skills to whitelist only those",
            Callback = function(selected)
                if type(selected) ~= "table" then return end
                local out = {}
                for k, on in pairs(selected) do
                    if on == true then out[k] = true end
                end
                S.farm.skillFilter = out
            end,
        })
        local ddPrios = {}
        for idx = 1, 4 do
            local key = "skillPrio" .. tostring(idx)
            ddPrios[idx] = depSkillRot:AddDropdown("SkillPrio" .. tostring(idx), {
                Text = "Priority " .. tostring(idx), Default = S.farm[key] or "Auto", Values = initPrioVals,
                Callback = function(v) S.farm[key] = v or "Auto" end,
            })
        end
        depSkillRot:AddButton({ Text = "Refresh Equipped Skills", Func = function()
            local eq, prioVals = fetchSkillChoices()
            if ddSkillFilter and type(ddSkillFilter.SetValues) == "function" then
                ddSkillFilter:SetValues(eq)
            end
            for idx = 1, 4 do
                if ddPrios[idx] and type(ddPrios[idx].SetValues) == "function" then
                    ddPrios[idx]:SetValues(prioVals)
                end
            end
            notify("Skill Rotation", ("Loaded %d equipped %s."):format(#eq, #eq == 1 and "skill" or "skills"), 2.5)
        end })

        gbRight:AddDivider()
        local eqAttr = LocalPlayer:GetAttribute("EqWeapon")
            or (LocalPlayer.Character and LocalPlayer.Character:GetAttribute("EqWeapon"))
        local holdingBowNow = ClientCtx.getWeaponCategory and ClientCtx.getWeaponCategory(eqAttr) == "Bow"
        local tgBowSec = gbRight:AddToggle("BowSettingsOpen", {
            Text = "Bow Settings", Default = holdingBowNow == true,
            Tooltip = "Show Bow aim, headshot, long shot, and charge controls",
        })
        local depBow = gbRight:AddDependencyBox()
        depBow:SetupDependencies({ { tgBowSec, true } })
        depBow:AddToggle("BowAutoAim", {
            Text = "Bow Auto-Aim", Default = S.farm.bowAutoAim ~= false,
            Tooltip = "Leads bow shots with distance-scaled prediction and gravity drop",
            Callback = function(v) S.farm.bowAutoAim = v end,
        })
        depBow:AddToggle("BowHeadshot", {
            Text = "Bow Headshot (2.6x)", Default = S.farm.bowHeadshot,
            Tooltip = "Targets enemy head for headshot multiplier (stabilized at close range)",
            Callback = function(v) S.farm.bowHeadshot = v end,
        })
        depBow:AddToggle("BowLongShot", {
            Text = "Bow Long Shot (44+ st)", Default = S.farm.bowLongShot,
            Tooltip = "Holds 44+ studs distance when using a bow for +15% Long Shot passive",
            Callback = function(v) S.farm.bowLongShot = v end,
        })
        depBow:AddSlider("BowChargeSec", {
            Text = "Bow Charge", Default = S.farm.bowChargeSec, Min = 0.45, Max = 1.50, Rounding = 2, Suffix = "s",
            Tooltip = "1.40s recommended for full charge damage",
            Callback = function(v) S.farm.bowChargeSec = v end,
        })

        gbRight:AddDivider()
        if ClientCtx.AllowInstaKill ~= false then
            local tgInstaKill = gbRight:AddToggle("AutoInstaKill", {
                Text = "Auto Insta Kill", Default = S.farm.instaKill,
                Tooltip = "Triggers on observed knock/stun recovery for current target",
                Callback = function(v)
                    S.farm.instaKill = v
                    if not v and type(ClientCtx.resetInstaKillRecovery) == "function" then ClientCtx.resetInstaKillRecovery() end
                end,
            })
            ClientCtx.Toggles.AutoInstaKill = tgInstaKill
            local depIK = gbRight:AddDependencyBox()
            depIK:SetupDependencies({ { tgInstaKill, true } })
            depIK:AddSlider("InstaKillRange", {
                Text = "Trigger Range", Default = S.farm.instaKillRange, Min = 20, Max = 500, Rounding = 0, Suffix = " st",
                Callback = function(v) S.farm.instaKillRange = v end,
            })
            ui.lblInstaKillStatus = depIK:AddLabel("IK: Idle", true)
        else
            S.farm.instaKill = false
            S.farm.instaKillVis = false
            gbRight:AddLabel("Auto Insta Kill — Premium Only", true)
        end
    end

    -- ========================================================================
    -- 2. COMBAT -> PARRY
    -- ========================================================================
    do
        local tab    = catCombat:AddTab("Parry", "shield", "Auto parry, hitboxes & timing")
        local gbLeft = tab:AddLeftGroupbox("Defense")
        local gbRight= tab:AddRightGroupbox("Timing & Recorder")

        local tgParry = gbLeft:AddToggle("ParryEnabled", {
            Text = "Auto Parry", Default = S.parry.enabled,
            Tooltip = "Automatically parries, blocks, or dodges mob, boss, skill, and projectile threats",
            Callback = function(v) S.parry.enabled = v; notifyToggle("Auto Parry", v) end,
        })
        ClientCtx.Toggles.ParryEnabled = tgParry
        tgParry:AddKeyPicker("ParryKey", { Default = "None", Mode = "Toggle", Text = "Auto Parry", Callback = function(v) tgParry:SetValue(v) end })

        gbLeft:AddDropdown("ParryMode", {
            Text = "Style", Default = S.parry.mode,
            Values = { "Block & Perfect", "Block Then Dodge", "Smart (Cue+Evade)", "Dodge Only" },
            Callback = function(v) S.parry.mode = v end,
        })
        bindFlags(gbLeft, "ParryTargets", "Defend Against", S.parry, {
            { "Mobs",    "ignoreMobs",    true },
            { "Players", "ignorePlayers", true },
        })
        bindFlags(gbLeft, "ParryAssists", "Assists", S.parry, {
            { "Face attacker",    "faceAttacker" },
            { "Hitbox check",     "hitboxCheck" },
            { "Auto clash",       "autoClash" },
            { "Auto QTE",         "autoQte" },
            { "Projectile parry", "projectileParry" },
            { "Response alerts",  "notifyResponse" },
        })

        gbLeft:AddDivider()
        local tgParryViz = gbLeft:AddToggle("ParryVisualizer", {
            Text = "3D Hitbox Visualizer", Default = S.parry.visualizer,
            Tooltip = "Green = safe, Amber = incoming, Red = parry window, Magenta = unblockable dodge",
            Callback = function(v)
                S.parry.visualizer = v
                if not v and PE and type(PE.clearHitboxViz) == "function" then PE.clearHitboxViz() end
            end,
        })
        local depParryViz = gbLeft:AddDependencyBox()
        depParryViz:SetupDependencies({ { tgParryViz, true } })
        depParryViz:AddToggle("ParryHitboxLabels", {
            Text = "Show Hitbox Labels", Default = S.parry.hitboxShowLabels ~= false,
            Tooltip = "Shows move name, countdown (ms), and threat badge above 3D hitboxes",
            Callback = function(v) S.parry.hitboxShowLabels = v end,
        })
        ui.lblParryStats = gbLeft:AddLabel("No defenses yet", true)

        gbRight:AddSlider("ParryRange", {
            Text = "Detect Range", Default = S.parry.range, Min = 12, Max = 65, Rounding = 0, Suffix = " st",
            Callback = function(v) S.parry.range = v end,
        })
        local tgAdv = gbRight:AddToggle("ParryAdvancedTiming", {
            Text = "Advanced Timing", Default = false,
            Tooltip = "Reveal fine-tuning sliders (defaults are already calibrated for Eldforge)",
        })
        local depAdv = gbRight:AddDependencyBox()
        depAdv:SetupDependencies({ { tgAdv, true } })
        depAdv:AddSlider("ParryLeadMs", {
            Text = "Lead Time", Default = S.parry.leadMs, Min = 0, Max = 160, Rounding = 0, Suffix = " ms",
            Tooltip = "How early before impact to raise guard",
            Callback = function(v) S.parry.leadMs = v end,
        })
        depAdv:AddSlider("ParryHoldMs", {
            Text = "Guard Hold", Default = S.parry.holdMs, Min = 80, Max = 420, Rounding = 0, Suffix = " ms",
            Callback = function(v) S.parry.holdMs = v end,
        })
        depAdv:AddSlider("ParryHitboxPad", {
            Text = "Hitbox Padding", Default = S.parry.hitboxPadding, Min = 0, Max = 4, Rounding = 1, Suffix = " st",
            Callback = function(v) S.parry.hitboxPadding = v end,
        })

        gbRight:AddDivider()
        local tgRec = gbRight:AddToggle("ParryRecording", {
            Text = "Timing Recorder", Default = S.parry.recording,
            Tooltip = "Opt-in combat telemetry recorder (keep off for max FPS)",
            Callback = function(v) S.parry.recording = v end,
        })
        local depRec = gbRight:AddDependencyBox()
        depRec:SetupDependencies({ { tgRec, true } })
        bindFlags(depRec, "RecorderOptions", "Recorder", S.parry, {
            { "Learn from hits", "learnFromHits" },
            { "Show HUD",        "logHud" },
            { "Verbose logs",    "verboseLog" },
        })
        ui.lblRecorder = depRec:AddLabel("Recorder idle", true)
        depRec:AddButton({ Text = "Export JSON", Func = function()
            local ok = PE.saveLogsToFile()
            if type(setclipboard) == "function" then pcall(setclipboard, PE.exportLogsJSON()) end
            notify("Parry Recorder", ok and "Saved recording and copied JSON to clipboard." or "Copied recording JSON to clipboard.", 3)
        end })
        depRec:AddButton({ Text = "Clear / Reset", DoubleClick = true, Func = function()
            table.clear(PE.records); PE.recordSeq = 0; PE.resetCalibrations()
            notify("Parry Recorder", "Cleared recorded timings and calibrations.", 2.5)
        end })
    end

    -- ========================================================================
    -- 3. COMBAT -> AIM
    -- ========================================================================
    do
        local tab    = catCombat:AddTab("Aim", "crosshair", "Silent aim & camera lock")
        local gbLeft = tab:AddLeftGroupbox("Aim Modes")
        local gbRight= tab:AddRightGroupbox("Range, Filters & Overlay")

        local tgSilent = gbLeft:AddToggle("SilentAimEnabled", {
            Text = "Silent Aim", Default = S.lockon.silentAim,
            Tooltip = "Redirects Bow shots & skills to the target inside FOV without moving your camera",
            Callback = function(v)
                S.lockon.silentAim = v
                if not v and not S.lockon.enabled and ClientCtx.LockState then ClientCtx.LockState.target = nil end
            end,
        })
        ClientCtx.Toggles.SilentAimEnabled = tgSilent
        tgSilent:AddKeyPicker("SilentAimKey", { Default = "None", Mode = "Toggle", Text = "Silent Aim", Callback = function(v) tgSilent:SetValue(v) end })

        local tgLock = gbLeft:AddToggle("LockEnabled", {
            Text = "Camera Lock-On", Default = S.lockon.enabled,
            Tooltip = "Smoothly locks camera, facing, and skill/bow aim onto a selected target",
            Callback = function(v)
                S.lockon.enabled = v
                if not v and not S.lockon.silentAim and ClientCtx.LockState then ClientCtx.LockState.target = nil end
            end,
        })
        ClientCtx.Toggles.LockEnabled = tgLock
        tgLock:AddKeyPicker("LockKey", { Default = "None", Mode = "Toggle", Text = "Lock-On", Callback = function() ClientCtx.toggleLockOnTarget() end })

        local depLockSmooth = gbLeft:AddDependencyBox()
        depLockSmooth:SetupDependencies({ { tgLock, true } })
        depLockSmooth:AddSlider("LockSmooth", {
            Text = "Camera Smoothness", Default = S.lockon.smooth, Min = 0.08, Max = 1.0, Rounding = 2,
            Tooltip = "Lower = smoother camera tracking, 1.0 = instant snap",
            Callback = function(v) S.lockon.smooth = v end,
        })

        gbLeft:AddDropdown("LockPool",     { Text = "Targets",  Default = S.lockon.pool,     Values = { "Mobs & Players", "Mobs Only", "Players Only", "Bosses Only" }, Callback = function(v) S.lockon.pool = v end })
        gbLeft:AddDropdown("LockPriority", { Text = "Priority", Default = S.lockon.priority, Values = { "Cursor", "Distance", "Lowest HP" }, Callback = function(v) S.lockon.priority = v end })
        gbLeft:AddDropdown("LockAimPart",  { Text = "Aim Part", Default = S.lockon.aimPart,  Values = { "HumanoidRootPart", "Head", "Torso" }, Callback = function(v) S.lockon.aimPart = v end })
        bindFlags(gbLeft, "LockAssists", "Assists", S.lockon, {
            { "Camera lock",      "camLock" },
            { "Face target",      "faceTarget" },
            { "Skill aim",        "skillAim" },
            { "Velocity predict", "predict" },
        })
        ui.lblLockStatus = gbLeft:AddLabel("Aim: Idle", true)

        gbRight:AddSlider("LockMaxDist",   { Text = "Max Range",  Default = S.lockon.maxDist,   Min = 40, Max = 800, Rounding = 0, Suffix = " st", Callback = function(v) S.lockon.maxDist = v end })
        gbRight:AddSlider("LockFovRadius", { Text = "FOV Radius", Default = S.lockon.fovRadius, Min = 40, Max = 600, Rounding = 0, Suffix = " px", Callback = function(v) S.lockon.fovRadius = v end })
        gbRight:AddDivider()
        bindFlags(gbRight, "LockFilters", "Filters", S.lockon, {
            { "Line of sight",  "losCheck" },
            { "Ignore friends", "ignoreFriends" },
            { "Ignore guild",   "ignoreGuild" },
            { "Ignore party",   "ignoreParty" },
        })
        bindFlags(gbRight, "LockOverlays", "Overlay", S.lockon, {
            { "Highlight",  "showHighlight" },
            { "Reticle",    "showReticle" },
            { "Tracer",     "showTracer" },
            { "FOV circle", "showFov" },
            { "HP banner",  "showBanner" },
        })
    end

    -- ========================================================================
    -- 4. WORLD -> QUESTS
    -- ========================================================================
    do
        local tab    = catWorld:AddTab("Quests", "scroll", "Story, side quests & guild board")
        local gbLeft = tab:AddLeftGroupbox("Story & Side Quests")
        local gbRight= tab:AddRightGroupbox("Guild Board & Bounties")

        local tgQuest = gbLeft:AddToggle("AutoStoryQuest", {
            Text = "Auto Quest", Default = S.quests.autoStoryQuest,
            Tooltip = "Runs quest objectives, combat, and turn-ins automatically",
            Callback = function(v)
                S.quests.autoStoryQuest = v
                if v then ClientCtx.resetCombatMovement() end
                if not v and not S.farm.enabled then
                    ClientCtx.cancelMove()
                    ClientCtx.clearCombatHold()
                end
                notifyToggle("Auto Quest", v)
            end,
        })
        ClientCtx.Toggles.AutoStoryQuest = tgQuest
        tgQuest:AddKeyPicker("QuestKey", { Default = "None", Mode = "Toggle", Text = "Auto Quest", Callback = function(v) tgQuest:SetValue(v) end })

        gbLeft:AddDropdown("StoryMode", {
            Text = "Flow", Default = S.quests.storyMode,
            Values = { "Everything", "Story & Side Quests", "Tutorial Only", "Guild Hunts Only" },
            Callback = function(v) S.quests.storyMode = v end,
        })
        bindFlags(gbLeft, "QuestSteps", "Automation", S.quests, {
            { "Auto accept",    "autoAcceptQuests" },
            { "Auto turn-in",   "autoTurnIn" },
            { "Quest spots",    "autoInteractSpots" },
            { "Mini events",    "autoMiniEvents" },
            { "Guild fallback", "fallbackGuildLvl" },
        }, "Choose which quest steps run automatically")
        ui.lblStoryStatus = gbLeft:AddLabel("Quest: Idle", true)

        gbLeft:AddDivider()
        local storyOpts = ClientCtx.getStoryQuestOptions()
        if type(setthreadidentity) == "function" then pcall(setthreadidentity, 8) end
        if #storyOpts == 0 then storyOpts = { "01. [Lv.1] SlimeI (SlimeI)" } end
        local selStoryOpt = storyOpts[1]
        gbLeft:AddDropdown("SelectStoryQuest", {
            Text = "Manual Quest", Default = selStoryOpt, Values = storyOpts, Searchable = true,
            Callback = function(v) selStoryOpt = v end,
        })
        gbLeft:AddButton({ Text = "Accept Selected", Func = function() task.spawn(ClientCtx.acceptSpecificStoryQuest, selStoryOpt) end })

        local tgGuildHunts = gbRight:AddToggle("AutoGuildBoard", {
            Text = "Auto Guild Hunts", Default = S.quests.autoGuildBoard,
            Tooltip = "Automatically accepts and tracks guild board hunts & promotion trials",
            Callback = function(v) S.quests.autoGuildBoard = v end,
        })
        ClientCtx.Toggles.AutoGuildBoard = tgGuildHunts

        local tgAutoPromo = gbRight:AddToggle("AutoAcceptPromo", {
            Text = "Auto Promotion Trial", Default = S.quests.autoAcceptPromo,
            Tooltip = "Accept and prioritize Guild Rank Promotion Trials (turn OFF to skip promo and farm regular hunts)",
            Callback = function(v) S.quests.autoAcceptPromo = v end,
        })
        ClientCtx.Toggles.AutoAcceptPromo = tgAutoPromo

        local depGuild = gbRight:AddDependencyBox()
        depGuild:SetupDependencies({ { tgGuildHunts, true } })
        depGuild:AddDropdown("PreferHuntType", {
            Text = "Hunt Filter", Default = S.quests.preferHuntType,
            Values = { "All Available", "Non-Boss Only", "Boss Only" },
            Callback = function(v) S.quests.preferHuntType = v end,
        })
        local huntOpts = type(ClientCtx.getGuildHuntOptions) == "function" and ClientCtx.getGuildHuntOptions() or { "Auto (Easiest)" }
        if type(setthreadidentity) == "function" then pcall(setthreadidentity, 8) end
        if #huntOpts == 0 then huntOpts = { "Auto (Easiest)" } end
        local ddHuntTarget = depGuild:AddDropdown("PreferHuntTarget", {
            Text = "Hunt Target", Default = S.quests.preferHuntTarget or "Auto (Easiest)", Values = huntOpts, Searchable = true,
            Callback = function(v) S.quests.preferHuntTarget = v or "Auto (Easiest)" end,
        })
        ClientCtx.onGuildHuntOptions = function(newOpts)
            if ddHuntTarget and type(ddHuntTarget.SetValues) == "function" and type(newOpts) == "table" and #newOpts > 0 then
                ddHuntTarget:SetValues(newOpts)
            end
        end
        depGuild:AddButton({ Text = "Refresh Hunts", Func = function()
            local fresh = type(ClientCtx.getGuildHuntOptions) == "function" and ClientCtx.getGuildHuntOptions() or { "Auto (Easiest)" }
            if #fresh > 0 and ddHuntTarget then ddHuntTarget:SetValues(fresh) end
            notify("Guild Board", ("Refreshed hunt list (%d %s)."):format(math.max(0, #fresh - 1), (#fresh - 1) == 1 and "target" or "targets"), 2.5)
        end })

        local tgBounty = gbRight:AddToggle("AutoBossBounty", {
            Text = "Auto Boss Bounty", Default = S.quests.autoBossBounty,
            Tooltip = "Automatically claims completed boss bounties and accepts the next one",
            Callback = function(v) S.quests.autoBossBounty = v end,
        })
        ClientCtx.Toggles.AutoBossBounty = tgBounty
        ui.lblQuestStatus = gbRight:AddLabel("Guild: ? | Hunt: None", true)
    end

    -- ========================================================================
    -- 5. WORLD -> GATHER & FISH
    -- ========================================================================
    do
        local function syncGatherToggle()
            S.gather.enabled = (S.gather.mineEnabled or S.gather.chopEnabled or S.gather.harvestEnabled) and true or false
            if S.gather.enabled and type(ClientCtx.resetCombatMovement) == "function" then
                ClientCtx.resetCombatMovement()
            end
            if not S.gather.enabled and not S.farm.enabled and not S.quests.autoStoryQuest then
                ClientCtx.cancelMove()
            end
        end

        local tab    = catWorld:AddTab("Gather & Fish", "pickaxe", "Mining, woodcutting, herbs & fishing")
        local gbLeft = tab:AddLeftGroupbox("Gathering")
        local gbRight= tab:AddRightGroupbox("Fishing")

        local tgMine = gbLeft:AddToggle("MineEnabled", {
            Text = "Auto Mine", Default = S.gather.mineEnabled,
            Callback = function(v) S.gather.mineEnabled = v; syncGatherToggle() end,
        })
        ClientCtx.Toggles.MineEnabled = tgMine
        local depMine = gbLeft:AddDependencyBox()
        depMine:SetupDependencies({ { tgMine, true } })
        bindMulti(depMine, "MineOres", "Ore Filter", S.gather, "oreTargets", { "Rock", "Copper Ore", "Iron Ore", "Silver Ore", "Mithril Ore", "Eldrite Ore" }, "Empty = all ores")

        local tgChop = gbLeft:AddToggle("ChopEnabled", {
            Text = "Auto Chop", Default = S.gather.chopEnabled,
            Callback = function(v) S.gather.chopEnabled = v; syncGatherToggle() end,
        })
        ClientCtx.Toggles.ChopEnabled = tgChop
        local depChop = gbLeft:AddDependencyBox()
        depChop:SetupDependencies({ { tgChop, true } })
        bindMulti(depChop, "ChopTrees", "Tree Filter", S.gather, "treeTargets", { "Oak", "Pine", "Elderwood", "Ancient" }, "Empty = all trees")

        local tgHarv = gbLeft:AddToggle("HarvestEnabled", {
            Text = "Auto Harvest", Default = S.gather.harvestEnabled,
            Callback = function(v) S.gather.harvestEnabled = v; syncGatherToggle() end,
        })
        ClientCtx.Toggles.HarvestEnabled = tgHarv
        local depHarv = gbLeft:AddDependencyBox()
        depHarv:SetupDependencies({ { tgHarv, true } })
        bindFlags(depHarv, "HarvestTargets", "Harvest Items", S.gather, {
            { "Herbs",          "herbs" },
            { "Coin chests",    "coinChests" },
            { "Relics & drops", "relicsDrops" },
        })
        bindMulti(depHarv, "HarvestHerbs", "Herb Filter", S.gather, "herbTargets", { "Moss", "Cotton", "Vitalcap", "Honeycomb", "Pineroot", "Glowcap", "Emberthorn" }, "Empty = all herbs")

        gbLeft:AddDivider()
        gbLeft:AddSlider("GatherRange", {
            Text = "Scan Range", Default = S.gather.scanRange, Min = 200, Max = 3000, Rounding = 0, Suffix = " st",
            Callback = function(v) S.gather.scanRange = v end,
        })
        bindFlags(gbLeft, "GatherTravel", "Travel Mode", S.gather, {
            { "Smooth glide", "glideNodes" },
            { "Underground",  "stealthUnder" },
        })
        gbLeft:AddButton({ Text = "Collect Ready Chests", Func = function() task.spawn(ClientCtx.collectAllReadyCoinChestsNow) end })
        ui.lblGatherStatus = gbLeft:AddLabel("Gather: Idle | Nodes: 0 | Chests: 0", true)

        local tgFish = gbRight:AddToggle("AutoFish", {
            Text = "Auto Fish", Default = S.fish.enabled,
            Tooltip = "Equips rod, casts, and auto-reels catches at the selected water spot",
            Callback = function(v) S.fish.enabled = v; notifyToggle("Auto Fish", v) end,
        })
        ClientCtx.Toggles.AutoFish = tgFish
        tgFish:AddKeyPicker("FishKey", { Default = "None", Mode = "Toggle", Text = "Auto Fish", Callback = function(v) tgFish:SetValue(v) end })
        local depFish = gbRight:AddDependencyBox()
        depFish:SetupDependencies({ { tgFish, true } })
        depFish:AddDropdown("FishSpot", {
            Text = "Water Spot", Default = S.fish.locationMode,
            Values = { "Nearest Water", "Hearthvale Dock", "Cloud Sea", "Jade Lake" },
            Callback = function(v) S.fish.locationMode = v end,
        })
        ui.lblFishStats = gbRight:AddLabel("Fish: Idle | Catches: 0", true)
    end

    -- ========================================================================
    -- 6. WORLD -> TRAVEL
    -- ========================================================================
    do
        local tab    = catWorld:AddTab("Travel", "compass", "Teleports, servers & codes")
        local gbLeft = tab:AddLeftGroupbox("Teleport")
        local gbRight= tab:AddRightGroupbox("Server & Codes")

        local destinations = { Zone = zoneNames, Landmark = {}, Boss = bossNameList, Service = {}, NPC = ClientCtx.getNPCList() }
        for _, place in ipairs(ELD.PLACES) do table.insert(destinations.Landmark, place.name) end
        for _, service in ipairs(ELD.SERVICES) do table.insert(destinations.Service, service.name) end
        if #destinations.NPC == 0 then destinations.NPC = { "Bram the Guildmaster", "Sutz the Blacksmith", "Nils Netmender" } end
        local travelKind, travelDestination = "Zone", zoneNames[1]
        local ddDestination
        local ddTravelKind = gbLeft:AddDropdown("TravelKind", {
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
        ddDestination = gbLeft:AddDropdown("TravelDestination", {
            Text = "Destination", Default = travelDestination, Values = destinations.Zone, Searchable = true,
            Callback = function(value) travelDestination = value end,
        })
        gbLeft:AddButton({ Text = "Travel Now", Func = function()
            if not travelDestination then
                notify("Teleport", "Select a destination first.", 2.5)
                return
            end
            notify("Teleport", "Traveling to " .. tostring(travelDestination) .. "...", 2)
            task.spawn(travelKind == "NPC" and ClientCtx.teleportToNPC or ClientCtx.teleportToPlace, travelDestination)
        end })
        local depNpc = gbLeft:AddDependencyBox()
        depNpc:SetupDependencies({ { ddTravelKind, "NPC" } })
        depNpc:AddButton({ Text = "Refresh NPCs", Func = function()
            destinations.NPC = ClientCtx.getNPCList()
            if travelKind == "NPC" then
                ddDestination:SetValues(destinations.NPC)
                ddDestination:SetValue(destinations.NPC[1])
            end
            notify("NPC List", ("Found %d nearby %s."):format(#destinations.NPC, #destinations.NPC == 1 and "NPC" or "NPCs"), 2.5)
        end })

        gbRight:AddButton({ Text = "Server Hop", Func = function() ClientCtx.hopServer() end })
        gbRight:AddButton({ Text = "Rejoin",     Func = function() ClientCtx.rejoinServer() end })
        gbRight:AddDivider()
        local customCode = "RELEASE"
        gbRight:AddInput("CodeInput", { Text = "Promo Code", Default = "RELEASE", Placeholder = "Enter code...", Finished = false, Callback = function(v) customCode = v end })
        gbRight:AddButton({ Text = "Redeem Code",      Func = function() ClientCtx.redeemCode(customCode) end })
        gbRight:AddButton({ Text = "Redeem All Known", Func = function() task.spawn(ClientCtx.redeemAllKnownCodes) end })
    end

    -- ========================================================================
    -- 7. PLAYER -> CHARACTER
    -- ========================================================================
    do
        local tab    = catPlayer:AddTab("Character", "user", "Movement, progression & survival")
        local gbLeft = tab:AddLeftGroupbox("Movement & Transit")
        local gbRight= tab:AddRightGroupbox("Survival & Progression")

        gbLeft:AddDropdown("MovementMode", {
            Text = "Transit Engine", Default = S.ui.groundedMovement and "Grounded" or "Fast Physics",
            Values = { "Fast Physics", "Grounded" },
            Tooltip = "Fast Physics uses bounded velocity transit; Grounded uses native pathfinding",
            Callback = function(value)
                ClientCtx.cancelMove()
                S.ui.groundedMovement = value == "Grounded"
                if ClientCtx.clearMovementOwners then ClientCtx.clearMovementOwners() end
                if ClientCtx.clearCombatHold then ClientCtx.clearCombatHold() end
                if ClientCtx.updateMovementCallbackGuard then ClientCtx.updateMovementCallbackGuard() end
            end,
        })
        gbLeft:AddDropdown("TravelStyle", {
            Text = "Travel Style", Default = S.ui.safeGlide and "Glide" or "Direct",
            Values = { "Glide", "Direct" },
            Callback = function(value) S.ui.safeGlide = value == "Glide" end,
        })
        gbLeft:AddSlider("GlideSpeed", { Text = "Transit Speed", Default = S.ui.glideSpeed, Min = 45, Max = 380, Rounding = 0, Suffix = " st/s", Callback = function(v) S.ui.glideSpeed = v end })

        gbLeft:AddDivider()
        local tgFly = gbLeft:AddToggle("FlyEnabled", {
            Text = "Fly", Default = S.player.flyEnabled,
            Callback = function(v) S.player.flyEnabled = v; notifyToggle("Fly", v) end,
        })
        ClientCtx.Toggles.FlyEnabled = tgFly
        tgFly:AddKeyPicker("FlyKey", { Default = "None", Mode = "Toggle", Text = "Fly", Callback = function(v) tgFly:SetValue(v) end })
        local depFly = gbLeft:AddDependencyBox()
        depFly:SetupDependencies({ { tgFly, true } })
        depFly:AddSlider("FlySpeed", { Text = "Fly Speed", Default = S.player.flySpeed, Min = 20, Max = 320, Rounding = 0, Suffix = " st/s", Callback = function(v) S.player.flySpeed = v end })

        local tgWs = gbLeft:AddToggle("WsEnabled", {
            Text = "Walk Speed", Default = S.player.wsEnabled,
            Callback = function(v) S.player.wsEnabled = v end,
        })
        local depWs = gbLeft:AddDependencyBox()
        depWs:SetupDependencies({ { tgWs, true } })
        depWs:AddSlider("WsVal", { Text = "Speed", Default = S.player.walkSpeed, Min = 16, Max = 140, Rounding = 0, Callback = function(v) S.player.walkSpeed = v end })

        local tgJh = gbLeft:AddToggle("JhEnabled", {
            Text = "Jump Height", Default = S.player.jhEnabled,
            Callback = function(v) S.player.jhEnabled = v end,
        })
        local depJh = gbLeft:AddDependencyBox()
        depJh:SetupDependencies({ { tgJh, true } })
        depJh:AddSlider("JhVal", { Text = "Height", Default = S.player.jumpHeight, Min = 7, Max = 90, Rounding = 0, Callback = function(v) S.player.jumpHeight = v end })

        local tgNoclip = gbLeft:AddToggle("Noclip", {
            Text = "Noclip", Default = S.player.noclip,
            Callback = function(v) S.player.noclip = v end,
        })
        tgNoclip:AddKeyPicker("NoclipKey", { Default = "None", Mode = "Toggle", Text = "Noclip", Callback = function(v) tgNoclip:SetValue(v) end })

        bindFlags(gbLeft, "MovementPerks", "Perks", S.player, {
            { "Inf stamina",      "infStamina" },
            { "No dash cooldown", "noDashCd" },
            { "Instant prompts",  "instantPrompts" },
            { "Ctrl + click TP",  "clickTp" },
        })

        local tgHeal = gbRight:AddToggle("AutoHealItem", {
            Text = "Auto Heal", Default = S.prog.autoHealItem,
            Tooltip = "Automatically uses healing items when HP drops below threshold",
            Callback = function(v) S.prog.autoHealItem = v end,
        })
        local depHeal = gbRight:AddDependencyBox()
        depHeal:SetupDependencies({ { tgHeal, true } })
        depHeal:AddSlider("HealItemPct", { Text = "Heal Below", Default = S.prog.healItemPct, Min = 15, Max = 90, Rounding = 0, Suffix = "% HP", Callback = function(v) S.prog.healItemPct = v end })

        local tgStats = gbRight:AddToggle("AutoStats", {
            Text = "Auto Stats", Default = S.prog.autoStats,
            Tooltip = "Automatically invests unspent stat points according to your build",
            Callback = function(v) S.prog.autoStats = v end,
        })
        local depStats = gbRight:AddDependencyBox()
        depStats:SetupDependencies({ { tgStats, true } })
        depStats:AddDropdown("StatPriority", { Text = "Build", Default = S.prog.statPriority, Values = { "Balanced", "Strength", "Stamina", "Intellect", "Agility", "Spirit" }, Callback = function(v) S.prog.statPriority = v end })
        depStats:AddSlider("StatReserve",    { Text = "Keep Unspent", Default = S.prog.statReserve, Min = 0, Max = 50, Rounding = 0, Suffix = " SP", Callback = function(v) S.prog.statReserve = v end })

        gbRight:AddDivider()
        gbRight:AddToggle("AutoRespawn", {
            Text = "Auto Respawn", Default = S.player.autoRespawn,
            Tooltip = "Automatically confirms the Eldforge death screen respawn prompt",
            Callback = function(v)
                S.player.autoRespawn = v
                if v and type(ClientCtx.tryAutoRespawn) == "function" then
                    task.spawn(ClientCtx.tryAutoRespawn, false)
                end
            end,
        })
        gbRight:AddToggle("TpDeath", {
            Text = "Return on Death", Default = S.player.tpBackOnDeath,
            Tooltip = "Moves back to your last death position right after respawning",
            Callback = function(v) S.player.tpBackOnDeath = v end,
        })
        bindFlags(gbRight, "PlayerProtection", "Protection", S.player, {
            { "No fall damage", "noFallDmg" },
            { "Anti-AFK",       "antiAfk" },
        })
    end

    -- ========================================================================
    -- 8. PLAYER -> SAFETY
    -- ========================================================================
    do
        local tab    = catPlayer:AddTab("Safety", "shield-alert", "Guards, anti-staff & webhooks")
        local gbLeft = tab:AddLeftGroupbox("Guards & Detection")
        local gbRight= tab:AddRightGroupbox("Discord Webhook")

        gbLeft:AddToggle("AcAlertGuard", {
            Text = "Pause on Server Alert", Default = S.guard.acAlertGuard,
            Tooltip = "Temporarily pauses automated loops if a server alert fires",
            Callback = function(v) S.guard.acAlertGuard = v end,
        })
        gbLeft:AddDivider()

        local tgPlrGuard = gbLeft:AddToggle("PlayerGuard", {
            Text = "Pause Near Players", Default = S.guard.playerGuard,
            Callback = function(v) S.guard.playerGuard = v end,
        })
        local depPlrGuard = gbLeft:AddDependencyBox()
        depPlrGuard:SetupDependencies({ { tgPlrGuard, true } })
        depPlrGuard:AddSlider("GuardRange", { Text = "Pause Radius", Default = S.guard.guardRange, Min = 30, Max = 250, Rounding = 0, Suffix = " st", Callback = function(v) S.guard.guardRange = v end })

        local tgRetreat = gbLeft:AddToggle("NearbyRetreat", {
            Text = "Retreat Near Players", Default = S.guard.nearbyRetreat,
            Callback = function(v) S.guard.nearbyRetreat = v end,
        })
        local depRetreat = gbLeft:AddDependencyBox()
        depRetreat:SetupDependencies({ { tgRetreat, true } })
        depRetreat:AddSlider("RetreatRange", { Text = "Retreat Radius", Default = S.guard.retreatRange, Min = 20, Max = 200, Rounding = 0, Suffix = " st", Callback = function(v) S.guard.retreatRange = v end })
        depRetreat:AddDropdown("RetreatAct", { Text = "Retreat To", Default = S.guard.retreatAction, Values = { "Sky Retreat", "Hearthvale Safe", "Server Hop" }, Callback = function(v) S.guard.retreatAction = v end })

        local tgStaff = gbLeft:AddToggle("StaffDetect", {
            Text = "Staff Alerts", Default = S.guard.staffDetect,
            Callback = function(v) S.guard.staffDetect = v end,
        })
        local depStaff = gbLeft:AddDependencyBox()
        depStaff:SetupDependencies({ { tgStaff, true } })
        depStaff:AddDropdown("StaffAct", { Text = "On Staff Join", Default = S.guard.staffAction, Values = { "Notify", "Sky Hide", "Server Hop" }, Callback = function(v) S.guard.staffAction = v end })

        local tgHook = gbRight:AddToggle("WebhookEnabled", {
            Text = "Discord Webhook", Default = S.guard.webhookEnabled,
            Tooltip = "Send Staff, Boss, Death, and Rare Drop alerts to Discord",
            Callback = function(v) S.guard.webhookEnabled = v end,
        })
        local depHook = gbRight:AddDependencyBox()
        depHook:SetupDependencies({ { tgHook, true } })
        depHook:AddInput("WebhookUrl", { Text = "URL", Default = S.guard.webhookUrl, Placeholder = "https://discord.com/api/webhooks/...", Finished = true, Callback = function(v) S.guard.webhookUrl = v end })
        bindMulti(depHook, "WebhookEvents", "Events", S.guard, "webhookEvents", { "Staff", "Boss", "Death", "Drop" }, "Alerts sent to Discord")
        depHook:AddButton({ Text = "Test Webhook", Func = function()
            local prev = S.guard.webhookEnabled
            S.guard.webhookEnabled = true
            local ok = ClientCtx.sendWebhook("Fluffy · Test", "Eldforge webhook connection verified!", 65380)
            S.guard.webhookEnabled = prev
            notify("Webhook", ok and "Test embed sent." or "Failed — check your webhook URL.", 3)
        end })
    end

    -- ========================================================================
    -- 9. PLAYER -> VISUALS
    -- ========================================================================
    do
        local tab    = catPlayer:AddTab("Visuals", "eye", "ESP, radar & camera")
        local gbLeft = tab:AddLeftGroupbox("Entity ESP")
        local gbRight= tab:AddRightGroupbox("HUD & Camera")

        local tgEsp = gbLeft:AddToggle("EspEnabled", {
            Text = "Enable ESP Overlay", Default = S.esp.enabled,
            Callback = function(v) S.esp.enabled = v end,
        })
        local depEsp = gbLeft:AddDependencyBox()
        depEsp:SetupDependencies({ { tgEsp, true } })
        bindFlags(depEsp, "EspTargets", "Show", S.esp, {
            { "Players",         "players" },
            { "Distant players", "farPlayers" },
            { "Mobs",            "mobs" },
            { "Bosses",          "bosses" },
            { "Chests",          "chests" },
            { "Resources",       "resources" },
            { "NPCs",            "npcs" },
        })
        bindFlags(depEsp, "EspDetails", "Details", S.esp, {
            { "Boxes",    "boxes" },
            { "Names",    "names" },
            { "Health",   "healthBar" },
            { "Distance", "distance" },
            { "Tracers",  "tracers" },
            { "Chams",    "chams" },
        })
        depEsp:AddSlider("EspMaxDist", { Text = "Max Range", Default = S.esp.maxDist, Min = 150, Max = 4000, Rounding = 0, Suffix = " st", Callback = function(v) S.esp.maxDist = v end })

        local tgRadar = gbRight:AddToggle("RadarHud", {
            Text = "Radar HUD", Default = S.esp.radarHud,
            Callback = function(v) S.esp.radarHud = v end,
        })
        local depRadar = gbRight:AddDependencyBox()
        depRadar:SetupDependencies({ { tgRadar, true } })
        depRadar:AddSlider("RadarRange", { Text = "Radar Range", Default = S.esp.radarRange, Min = 200, Max = 1500, Rounding = 0, Suffix = " st", Callback = function(v) S.esp.radarRange = v end })

        gbRight:AddToggle("BossNotifier", {
            Text = "Boss & Drop Alerts", Default = S.esp.bossNotifier,
            Tooltip = "Notifies when world bosses, relics, or raid satchels spawn",
            Callback = function(v) S.esp.bossNotifier = v end,
        })

        gbRight:AddDivider()
        local tgFov = gbRight:AddToggle("FovEnabled", {
            Text = "Custom FOV", Default = S.vis.fovEnabled,
            Callback = function(v) S.vis.fovEnabled = v end,
        })
        local depFov = gbRight:AddDependencyBox()
        depFov:SetupDependencies({ { tgFov, true } })
        depFov:AddSlider("FovVal", { Text = "Camera FOV", Default = S.vis.fov, Min = 45, Max = 120, Rounding = 0, Callback = function(v) S.vis.fov = v end })

        bindFlags(gbRight, "CameraOptions", "Camera & Lighting", S.vis, {
            { "Full bright",   "fullBright", false, function(v) ClientCtx.setFullBrightEnabled(v) end },
            { "No shake",      "noShake" },
            { "Infinite zoom", "infZoom" },
        })
        gbRight:AddButton({ Text = "FPS Boost", Func = function() ClientCtx.runFPSBoost() end })
    end

    -- ========================================================================
    -- 10. SETTINGS -> SETTINGS
    -- ========================================================================
    local tabCfg = catSettings:AddTab("Settings", "settings", "Interface & saved profiles")
    do
        local gbUiCfg = tabCfg:AddLeftGroupbox("Interface & Account")

        local themeNames = {}
        for k in pairs(THEMES) do table.insert(themeNames, k) end
        table.sort(themeNames)

        gbUiCfg:AddDropdown("ThemeSelect", {
            Text = "Theme", Default = S.ui.theme, Values = themeNames,
            Callback = function(v) applyTheme(v) end,
        })
        gbUiCfg:AddDropdown("NotifySide", {
            Text = "Notifications", Default = S.ui.notifySide or "Right", Values = { "Right", "Left" },
            Callback = function(v)
                S.ui.notifySide = v
                if Library and type(Library.SetNotifySide) == "function" then pcall(Library.SetNotifySide, Library, v) end
            end,
        })
        gbUiCfg:AddToggle("HideName", {
            Text = "Hide Name", Default = S.ui.hideName,
            Tooltip = "Masks username and display name in UI and webhooks",
            Callback = function(v) applyHideName(v) end,
        })
        gbUiCfg:AddButton({ Text = "Unload", DoubleClick = true, Tooltip = "Double-click to cleanly unload hooks and UI", Func = function() ClientCtx.Unload() end })
        gbUiCfg:AddDivider()
        ui.lblAccount = gbUiCfg:AddLabel("Level: ? | Class: ? | Weapon: None", true)
        ui.lblStats   = gbUiCfg:AddLabel("Race: ? | SP: 0 | Ping: 0ms", true)
    end

    -- SaveManager gets the full clean right column of Settings
    if SaveManager then
        pcall(function()
            SaveManager:SetLibrary(Library)
            SaveManager:IgnoreThemeSettings()
            SaveManager:SetIgnoreIndexes({ "MenuKeybind", "AcReportGuard", "TravelKind", "TravelDestination", "BowSettingsOpen", "ParryAdvancedTiming" })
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
            SaveManager:SetFolder("Fluffy/Eldforge")
            SaveManager:BuildConfigSection(tabCfg)
            if not ClientCtx.SkipUIAutoload then SaveManager:LoadAutoloadConfig() end
        end)
    end
    applyHideName(S.ui.hideName)

    -- Always-on client guard policy; do not globally hold PlatformStand/noclip.
    local function enableAlwaysOnGuard()
        S.player.acReportGuard = true
        local toggle = Library.Toggles and Library.Toggles.AcReportGuard
        if toggle and type(toggle.SetValue) == "function" then toggle:SetValue(true) end
        if type(ClientCtx.ensureNamecallHook) == "function" then ClientCtx.ensureNamecallHook() end
    end
    enableAlwaysOnGuard()
    uiReady = true

    -- ========================================================================
    -- LIVE HEARTBEAT & TELEMETRY REFRESH LOOP
    -- ========================================================================
    if ClientCtx.UIHeartbeatThread then pcall(task.cancel, ClientCtx.UIHeartbeatThread) end
    ClientCtx.UIHeartbeatThread = spawnLoop("UIHeartbeat", function()
        if not isAliveEpoch() then return end

        local lv  = tostring(getStatVal("Level") or 0)
        local sp  = tostring(getStatVal("SkillPoints") or 0)
        local rc  = tostring(getStatVal("Race") or LocalPlayer:GetAttribute("Race") or "Human")
        local cls = tostring(LocalPlayer:GetAttribute("Class") or "None")
        local wUid = tostring(getEquippedToolInfo() or LocalPlayer:GetAttribute("EqWeapon") or "Unarmed")
        if type(setthreadidentity) == "function" then pcall(setthreadidentity, 8) end
        local pingMs = math.floor(getPingSec() * 1000)

        pcall(function()
            Window:ReportScriptHeartbeat(("Lv.%s · %s · %dfps"):format(lv, wUid, math.round(curFps)))
            Window:SetFooterRight(("Lv.%s · %dms · %dfps · %s"):format(lv, pingMs, math.round(curFps), editionBadge))
        end)

        pcall(function()
            if type(ClientCtx.updateMenuPill) == "function" then
                local cs = ClientCtx.Combat
                local paused = cs and ((cs.movement and cs.movement.blocked) or cs.playerGuardPaused or cs.acAlertPaused)
                local pillTxt = ("%d fps · %d ms"):format(math.round(curFps), pingMs)
                local pillCol = paused and Color3.fromRGB(248, 113, 113) or Color3.fromRGB(156, 163, 180)
                ClientCtx.updateMenuPill(pillTxt, pillCol)
            end
        end)

        pcall(function()
            local cs = ClientCtx.Combat
            local targetTxt = cs and cs.currentTargetName or "Idle"
            local wCatTxt = (cs and cs.currentWeaponCat) and (" [" .. tostring(cs.currentWeaponCat) .. "]") or ""
            local guardTxt = (cs and cs.playerGuardPaused) and " [PAUSED: PLAYER]" or ""
            local movementTxt = (cs and cs.movement and cs.movement.blocked) and " [PAUSED: CORRECTION]" or ""
            ui.lblFarmStatus:SetText(("Target: %s%s%s%s"):format(targetTxt, wCatTxt, guardTxt, movementTxt))
            if ui.lblInstaKillStatus and ClientCtx.InstaKill then ui.lblInstaKillStatus:SetText("IK: " .. ClientCtx.InstaKill.status) end
            if cs and cs.movement and cs.movement.blocked then
                for _, id in ipairs({ "FarmEnabled", "AutoStoryQuest", "AutoGuildBoard", "AutoBossBounty", "FastM1" }) do
                    local toggle = Library.Toggles and Library.Toggles[id]
                    if toggle and toggle.Value then toggle:SetValue(false) end
                end
            end

            ui.lblRecorder:SetText(("%s | Events: %d | Sets: %d"):format(S.parry.recording and "Recording" or "Idle", #PE.records, PE.learnedCount))
            ui.lblParryStats:SetText(("DB: %d · Blk %d (%d perf) · Ddg %d (%d perf)")
                :format(PE.verifiedDbCount or PE.catalogCount, PE.totalBlocks, PE.perfectBlocks, PE.totalDodges, PE.perfectDodges))

            local ls = ClientCtx.LockState
            if (S.lockon.enabled or S.lockon.silentAim) and ls then
                local prefix = S.lockon.silentAim and (S.lockon.enabled and "Lock+Silent" or "Silent") or "Locked"
                if ls.target then
                    ui.lblLockStatus:SetText(("%s: %s · %dm (%d%% HP)"):format(prefix, tostring(ls.targetName or "?"), tonumber(ls.dist) or 0, tonumber(ls.hpPct) or 0))
                else
                    ui.lblLockStatus:SetText(prefix .. ": Scanning...")
                end
            else
                ui.lblLockStatus:SetText("Aim: Idle")
            end

            local qs = ClientCtx.QuestsState
            if qs then
                ui.lblStoryStatus:SetText(("Quest: %s (%s) · %d/%d"):format(qs.storyQuestName, qs.storyObjText, qs.storyDoneCount, qs.storyTotalCount))
                ui.lblQuestStatus:SetText(("Rank %s (%d/%d) | Hunt: %s | Bounty: %s"):format(qs.guildRank, qs.guildDone, qs.guildTotal, qs.activeHuntText, qs.bountyText))
                ui.lblGatherStatus:SetText(("Gather: %s | Nodes: %d | Chests: %d"):format(tostring(qs.gatherStatus or "Idle"), tonumber(qs.nodesGathered) or 0, tonumber(qs.chestsLooted) or 0))
            end

            local fs = ClientCtx.FishState
            if fs then
                ui.lblFishStats:SetText(("Fish: %s | Catches: %d | Last: %s"):format(fs.status, fs.catches, fs.lastFishName))
            end

            local acctPrefix = S.ui.hideName and "Hidden" or tostring(LocalPlayer.DisplayName or LocalPlayer.Name or "Player")
            ui.lblAccount:SetText(("%s | Lv.%s | %s | %s"):format(acctPrefix, lv, cls, wUid))
            ui.lblStats:SetText(("Race: %s | SP: %s | %dms | %d FPS"):format(rc, sp, pingMs, math.round(curFps)))
        end)

        task.wait(0.6)
    end)

    notify("Fluffy", ("Eldforge %s ready. Press RightShift to toggle the menu."):format(editionBadge), 4)
    end, debug.traceback)
    if not okUI then
        _G.__ClientUIErr = tostring(errUI)
        warn("[Eldforge UI Error] " .. tostring(errUI))
    end
end
