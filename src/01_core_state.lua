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
