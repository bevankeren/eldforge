-- ============================================================================
-- FLUFFY — 01 CORE STATE, LOADER, THEMES, GLIDE ENGINE & DATA
-- ============================================================================
if not ((tostring(game.GameId) == "9256885673") or (tostring(game.PlaceId) == "102667004801396")) then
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

-- Recover character if a previous epoch left PlatformStand poisoned before unload
do
    local ch = LocalPlayer.Character
    local hum = ch and ch:FindFirstChildOfClass("Humanoid")
    if hum and hum.PlatformStand then
        pcall(function() hum.PlatformStand = false end)
        pcall(function() hum.AutoRotate = true end)
        if Enum and Enum.HumanoidStateType then
            pcall(hum.ChangeState, hum, Enum.HumanoidStateType.GettingUp)
        end
    end
end

-- Clean orphaned ClientUI / Hub GUIs across gethui(), CoreGui & PlayerGui
do
    local names = {
        ClientTimingHud = true,
        ClientTiming = true,
        ClientRadarGui = true,
        ClientBossTrackerGui = true,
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
                    or ch.Name == "ObsidianOverlay"
                    or ch.Name == "ObsidianLoading"
                ) then
                    pcall(function() ch:Destroy() end)
                end
            end
        end
    end
end

-- Load the canonical BeverlyLIB and both addons; re-exec always tries HTTP first.
local Library, ThemeManager, SaveManager
do
    local LIB_REPO = "https://raw.githubusercontent.com/bevankeren/BeverlyLIB/refs/heads/main/"
    local LIB_PIN  = "https://raw.githubusercontent.com/bevankeren/BeverlyLIB/b2dc65c/"
    local LIB_REV  = "b2dc65c"
    if type(_G.__ClientUISrcCacheByUrl) ~= "table" then
        _G.__ClientUISrcCacheByUrl = {}
    end
    local sourceCache = _G.__ClientUISrcCacheByUrl

    local function safeFetchCode(url, fallbackPath)
        local ok, src = pcall(function() return game:HttpGet(url) end)
        if ok and type(src) == "string" and #src > 200 then
            sourceCache[url] = src
            return src
        end
        -- Memory/disk are offline fallbacks, never an override for a fresh response.
        local cached = sourceCache[url]
        if type(cached) == "string" and #cached > 200 then return cached end
        if type(readfile) == "function" and fallbackPath then
            local okF, fsrc = pcall(readfile, fallbackPath)
            if okF and type(fsrc) == "string" and #fsrc > 200 then
                sourceCache[url] = fsrc
                return fsrc
            end
        end
        return nil
    end

    local libSrc = safeFetchCode(LIB_REPO .. "Library.lua?v=" .. LIB_REV, "ClientUI/Library.lua")
    if type(libSrc) == "string" and not libSrc:find("ObsidianOverlay", 1, true) then
        local pinSrc = safeFetchCode(LIB_PIN .. "Library.lua", nil)
        if type(pinSrc) == "string" and #pinSrc > 200 then
            libSrc = pinSrc
        end
    end
    assert(libSrc, "[Fluffy Eldforge] Failed to load UI Library.lua")
    Library = loadstring(libSrc)()
    assert(type(Library) == "table", "[Fluffy Eldforge] UI Library returned invalid table")

    local function loadAddon(path)
        local src = safeFetchCode(LIB_REPO .. path .. "?v=" .. LIB_REV, "ClientUI/" .. path)
        if not src then
            src = safeFetchCode(LIB_PIN .. path, nil)
        end
        if not src then
            warn("[Fluffy Eldforge] Failed to load optional addon " .. path)
            return nil
        end
        local chunk, compileError = loadstring(src)
        if not chunk then
            warn("[Fluffy Eldforge] Invalid addon " .. path .. ": " .. tostring(compileError))
            return nil
        end
        local okAddon, mod = pcall(chunk)
        if not okAddon or type(mod) ~= "table" then
            warn("[Fluffy Eldforge] Failed to initialize addon " .. path .. ": " .. tostring(mod))
            return nil
        end
        return mod
    end
    ThemeManager = loadAddon("addons/ThemeManager.lua")
    SaveManager = loadAddon("addons/SaveManager.lua")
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
    Version       = "4.1",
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
    ThemeManager  = ThemeManager,
    SaveManager   = SaveManager,
    Window        = nil,
}
ClientCtx.IsFreeEdition = (ClientCtx.Edition == "Free") or (ClientCtx.AllowInstaKill == false)
ClientCtx.MaxSafeSpeed  = ClientCtx.IsFreeEdition and 25 or 65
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
    version = "4.1",
    farm = {
        enabled        = false,
        mode           = "Nearest Mob", -- Nearest Mob | Specific Mob | Selected Zone | Bosses Only | Guild Hunt / Bounty
        specificMob    = "Slime",
        selectedZone   = "Hearthvale",
        posMode        = "Below",       -- Behind | Kiting | Below | Stand Front
        dist           = 9,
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
        autoRaceForm   = false,
        raceFormMode   = "Half Form (V2)", -- Half Form (V2) | Smart (V3 + V2) | Full Form (V3)
        raceFormCombatOnly = true,
        raceFormStopAtM5 = false,
        autoFullFormUlt = true,
        autoSpirit     = true,
        autoEquip      = true,
        instaKill      = false,
        instaKillMode  = "Hybrid",      -- Hybrid | HP Zero | Void Drop
        instaKillThreshold = 90,
        instaKillRange = 150,
        instaKillRecoveryWindow = 0.65, -- bounded coverage, not a measured server window
        instaKillRetryInterval = 0.06,
        instaKillMaxAttempts = 10,
        instaKillVis   = false,
        bossRoute      = false,
        bossOrder      = "Priority",    -- Priority | Rotation | Nearest
        bossTargets    = {},
        bossPrio1      = "None",
        bossPrio2      = "None",
        bossPrio3      = "None",
        bossPrio4      = "None",
        bossAutoHop    = false,
        bossAutoHopEmpty = true,
        bossAutoHopDelay = 2.5,
        prioritizeXmasMobs = false,
        autoSpiderUnleash = true,
        airborneHold   = true,
        waitForSpawn   = false,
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
        autoSetSpawn      = true,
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
        mineArea       = "All Areas", -- All Areas | Current Area | Glimmerdeep Cavern | Glimmerdeep + Gloomfen | Silvervein Mine | Goblin Warrens | Hearthvale East | Gloomfen North | Fangwood Ridge | Hearthvale
        mineAreaRadius = 220,
        mineAnchorPos  = nil,
        autoUpgradeTools = false,
        upgradeToolScope = "Both (Pickaxe + Axe)", -- Both (Pickaxe + Axe) | Pickaxe Only | Axe Only
        stealthUnderground = false,
        stealthDepth       = 14,
    },
    kaitun = {
        enabled              = false,
        targetLevel          = 30,
        defaultFaction       = "Oath", -- Oath | Outlaw
        starterClass         = "Warrior", -- Sword / Warrior
        mineArea             = "Glimmerdeep Cavern",
        targetOres           = { ["Mithril Ore"] = true, ["Eldrite Ore"] = true },
        stealthUnderground   = true,
        stealthDepth         = 14,
        proxHopEnabled       = true,
        proxHopRange         = 75,
        proxHopIgnoreFriends = true,
        gearUpgradeLv15      = true,
        gearUpgradeLv30      = true,
        autoEquipDrops       = true,
    },
    session = {
        autoReconnect  = false,
        reconnectMode  = "Same Server", -- Same Server | Public Server
        reconnectDelay = 3,
        autoReexec     = true,
        autoPickSlot   = false,
        slotChoice     = "slot_1",      -- slot_1 .. slot_5 | Last Used
        autoDeploy     = true,
        autoPickFaction = false,
        factionChoice  = "Oath",        -- Oath | Outlaw
    },
    fish = {
        enabled        = false,
        autoEquipRod   = true,
        autoCast       = true,
        autoReel       = true,
        locationMode   = "Nearest Water", -- Nearest Water | Hearthvale Dock | Jade Lake
    },
    xmas = {
        autoCycle            = false,
        autoFarmKeys         = false,
        keyFarmMethod        = "Festive + Bosses", -- Festive + Bosses | World Bosses (30%) | Festive Mobs (5%)
        targetKeys           = 1,
        autoEnterRift        = false,
        autoRiftMobs         = false,
        riftDropFocus        = "All Mobs", -- All Mobs | Cape Drops (Pelt + Wick) | Frostbitten Pelt | Ember Wick | Bosses Only
        autoKrampus          = false,
        autoCoalgrin         = false,
        coalgrinTiming       = "Last 3 Min", -- Last 3 Min | Immediate
        autoCraftCape        = false,
        autoDailyAndCapsules = false,
        capsuleKeepCandy     = 0,
        -- Internal built-in flags (managed automatically when Christmas features are ON; all default OFF at rest)
        autoDodgeAoE         = false,
        autoSnowCotton       = false,
        autoWarmup           = false,
        warmupThreshold      = 30,
        autoEscapeSpecials   = false,
        krampusAlert         = false,
        krampusGateEsp       = false,
        autoClaimDaily       = false,
        autoOpenCapsules     = false,
    },
    player = {
        wsEnabled      = false,
        walkSpeed      = 26,
        jhEnabled      = false,
        jumpHeight     = 14,
        flyEnabled     = false,
        flySpeed       = 52,
        noclip         = false,
        infStamina     = true,
        noDashCd       = false,
        noFallDmg      = true,
        acReportGuard  = true,
        hookExternalLinks = false,
        instantPrompts = false,
        autoRespawn    = false,
        tpBackOnDeath  = false,
        antiAfk        = true,
        stealthTransit = true,
    },
    guard = {
        playerGuard    = false,
        guardRange     = 90,
        nearbyRetreat  = false,
        retreatRange   = 60,
        retreatAction  = "Sky Retreat", -- Sky Retreat | Hearthvale Safe | Hide Underground | Server Hop
        autoHideUnderground = false,
        hideRange      = 65,
        hideDepth      = 14,
        hideClearDelay = 2.5,
        staffDetect    = true,
        staffAction    = "Notify",      -- Notify | Sky Hide | Server Hop
        acAlertGuard   = true,
        webhookEnabled    = false,
        webhookUrl        = "",
        webhookEvents     = { Staff = true, Boss = false, Death = true, Drop = true, Join = true },
        webhookDropRarity = "Epic",     -- Rare | Epic | Legendary
        webhookPing       = "None",     -- None | @everyone | @here | Custom
        webhookPingCustom = "",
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
        bossTrackerHud = false,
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
        theme          = "Default",
        bgOpacity      = 0.08,
        notifySide     = "Right",
        safeGlide      = true,
        groundedMovement = false,
        physicsMovement = true,
        glideSpeed     = 65,
        hideName       = false,
    },
}

-- Hard runtime feature gate for Free Edition (main_free.lua):
-- Free includes ONLY: Auto Farm Mob, Auto Parry, Auto Chop, Auto Fish, and Auto Guild Hunts (capped at Rank F -> E / up to 2nd Promotion; Rank D+ / Scorpion auto-disables), speed capped at 25 st/s.
function ClientCtx.enforceFreeEditionLimits()
    if not ClientCtx.IsFreeEdition then return false end
    -- Combat / Farm: allow core Auto Farm Mob & Auto Parry; lock InstaKill, Bosses Only, Festive Xmas, Boss Route & Boss Auto Hop
    S.farm.instaKill = false
    S.farm.instaKillVis = false
    S.farm.autoRaceForm = false
    S.farm.bossRoute = false
    S.farm.bossAutoHop = false
    S.farm.bossAutoHopEmpty = false
    S.farm.prioritizeXmasMobs = false
    if S.farm.mode == "Bosses Only" or S.farm.mode == "Festive Mobs (Xmas)" then
        S.farm.mode = "Nearest Mob"
    end
    -- Aim (Silent Aim & Camera Lock-On): Premium Only
    S.lockon.enabled = false
    S.lockon.silentAim = false
    -- Progression: Premium Only
    S.prog.autoStats = false
    S.prog.autoHealItem = false
    -- Quests: Auto Guild Hunts allowed (capped at Rank F-E in 06_task_runner); Story & Boss Bounty Premium Only
    S.quests.autoStoryQuest = false
    S.quests.autoBossBounty = false
    S.quests.bountyLoop = false
    S.quests.autoTutorialReg = false
    -- Gather: Auto Chop allowed; Auto Mine, Auto Harvest, Tool Upgrade & Kaitun Mining Premium Only
    S.gather.mineEnabled = false
    S.gather.harvestEnabled = false
    S.gather.autoUpgradeTools = false
    S.gather.stealthUnderground = false
    S.gather.enabled = (S.gather.chopEnabled == true)
    S.kaitun.enabled = false
    -- Session / Travel: Premium Only
    S.session.autoReconnect = false
    S.session.autoReexec = false
    S.session.autoPickSlot = false
    S.session.autoPickFaction = false
    -- Christmas: Premium Only
    for k, v in pairs(S.xmas) do
        if type(v) == "boolean" then S.xmas[k] = false end
    end
    -- Player: Premium Only (keep acReportGuard & antiAfk silently for movement safety/stability)
    S.player.wsEnabled = false
    S.player.jhEnabled = false
    S.player.flyEnabled = false
    S.player.noclip = false
    S.player.infStamina = false
    S.player.noDashCd = false
    S.player.noFallDmg = false
    S.player.instantPrompts = false
    S.player.autoRespawn = false
    S.player.tpBackOnDeath = false
    S.player.stealthTransit = false
    -- Safety / Guards / Webhook: Premium Only (keep acAlertGuard silently)
    S.guard.playerGuard = false
    S.guard.nearbyRetreat = false
    S.guard.autoHideUnderground = false
    S.guard.staffDetect = false
    S.guard.webhookEnabled = false
    -- ESP / Visuals: Premium Only
    S.esp.enabled = false
    S.esp.bossNotifier = false
    S.esp.bossTrackerHud = false
    S.esp.radarHud = false
    S.vis.fullBright = false
    S.vis.noShake = false
    S.vis.fovEnabled = false
    S.vis.infZoom = false
    -- Free Edition Swim-Fly / Tween speed cap: 25 st/s (Premium: 65 st/s)
    S.ui.glideSpeed = 25
    S.player.flySpeed = 25
    return true
end
ClientCtx.enforceFreeEditionLimits()

-- ============================================================================
-- LIVE BEVERLYLIB PALETTE (THEME MANAGER OWNS ALL COLOR MUTATIONS)
-- ============================================================================
local function getThemePalette()
    return {
        Background = Library:GetSchemeColor("BackgroundColor"),
        Main = Library:GetSchemeColor("MainColor"),
        Card = Library:GetSchemeColor("SurfaceColor"),
        Accent = Library:GetSchemeColor("AccentColor"),
        Outline = Library:GetSchemeColor("OutlineColor"),
        FontColor = Library:GetSchemeColor("FontColor"),
        MutedFont = Library:GetSchemeColor("MutedFontColor"),
    }
end

-- Custom HUDs share the native registry, including derived colors and theme reloads.
local function bindThemeProperties(instance, properties)
    Library:AddToRegistry(instance, properties)
    for property, key in pairs(properties) do
        instance[property] = Library:GetSchemeColor(key)
    end
    regConn(instance.Destroying:Connect(function()
        Library:RemoveFromRegistry(instance)
    end))
    return instance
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
    ADMIN_IDS = { [0] = true, [-1] = true, [-2] = true, [635246103] = true, [tonumber("11217036752")] = true },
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
        { id = "Deer",           name = "Stag King",          level = 10, zone = "Hearthvale",    x = 1800,  y = -83,  z = -280 },
        { id = "Boss Goblin",    name = "Goblin Warlord",     level = 20, zone = "GoblinWarrens", x = 1300,  y = -84,  z = -850 },
        { id = "Mossback",       name = "Mossback",           level = 18, zone = "Fangwood",      x = 1068,  y = -296, z = 960 },
        { id = "Mutant Bear",    name = "Mutant Bear",        level = 20, zone = "Fangwood",      x = 1520,  z = 1240 },
        { id = "Greyhowl",       name = "Greyhowl",           level = 22, zone = "Fangwood",      x = 1776,  z = 1880 },
        { id = "Centipede Boss", name = "Great Centipede",    level = 30, zone = "Viperstone",    x = 670,   y = 54,   z = 1835 },
        { id = "Bloodmother",    name = "Bloodmother",        level = 33, zone = "Gloomfen",      x = -2040, y = 80,   z = 228 },
        { id = "Snake",          name = "Hydra",              level = 40, zone = "HydraLair",     x = -2482, z = -709 },
        { id = "Werebear",       name = "Werebear (WB)",      level = 50, zone = "Fangwood",      x = 1915,  z = 1475 },
        { id = "Dragon",         name = "Magma Dragon (WB)",  level = 50, zone = "Viperstone",    x = -420,  z = 850 },
        { id = "Golem",          name = "Colossus (WB)",      level = 50, zone = "Gloomfen",      x = -1116, z = -1268 },
        { id = "Skeleton King",   name = "Skeleton King (WB)", level = 50, zone = "Bonegrave",     x = -1509, y = -165, z = -1878 },
        { id = "Shellbreaker",        name = "Shellbreaker",        level = 50, zone = "Sea" },
        { id = "BeastforgeTitan",     name = "Beastforge Titan",    level = 50, zone = "Hearthvale",    x = 2075,  z = 180 },
        -- Verified from CombatCurve / DropData / PowerClashData (server-side dynamic spawn, no client WildPoint; patrols Fangwood & caches observed pos)
        { id = "Bandit Duelist",      name = "Bandit Duelist",      level = 24, zone = "Fangwood" },
        -- Verified from XmasBossData (Xmas Snow Rift / Red Gate)
        { id = "KrampusClaus",        name = "Krampus Claus",       level = 50, zone = "XmasRift" },
        { id = "Coalgrin",            name = "Coalgrin",            level = 50, zone = "XmasRift" },
        -- Verified from SeaIslandData / SeaKrakenData / SeaKingsData / SeaBeastData
        { id = "Corsair Captain",     name = "Corsair Captain",     level = 50, zone = "Sea" },
        { id = "Brinemaw",            name = "Brinemaw",            level = 50, zone = "Sea" },
        { id = "Brine Eel",           name = "Brine Eel",           level = 50, zone = "Sea" },
        { id = "Shell Tyrant",        name = "Shell Tyrant",        level = 50, zone = "Sea" },
        { id = "Gloomwake",           name = "Gloomwake",           level = 50, zone = "Sea" },
        { id = "Stormcoil",           name = "Stormcoil",           level = 50, zone = "Sea" },
        { id = "The Abyss Sovereign", name = "The Abyss Sovereign", level = 50, zone = "Sea" },
        { id = "Lantern Angler",      name = "Lantern Angler",      level = 50, zone = "Sea" },
        { id = "Drowned Diver",       name = "Drowned Diver",       level = 50, zone = "Sea" },
        { id = "The Lightkeeper",     name = "The Lightkeeper",     level = 50, zone = "Sea" },
        { id = "Reef Siren",          name = "Reef Siren",          level = 50, zone = "Sea" },
        { id = "The Vane King",       name = "The Vane King",       level = 50, zone = "Sea" },
        { id = "Drake Matriarch",     name = "Drake Matriarch",     level = 50, zone = "Sea" },
        { id = "The Tidecaller",      name = "The Tidecaller",      level = 50, zone = "Sea" },
        { id = "The Magma Tyrant",    name = "The Magma Tyrant",    level = 50, zone = "Sea" },
        { id = "Storm Ray",           name = "Storm Ray",           level = 50, zone = "Sea" },
        { id = "Ink Horror",          name = "Ink Horror",          level = 50, zone = "Sea" },
        { id = "Abyss Maw",           name = "Abyss Maw",           level = 50, zone = "Sea" },
        { id = "Black Tide Admiral",  name = "Black Tide Admiral",  level = 50, zone = "Sea" },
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
        { name = "Beastforge Arena",     x = 2075,  z = 180 },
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
        "Slime", "Raccoon", "Calf", "Lake Lurker",
        "Boar", "Wolf", "Buffalo", "Tiger", "Bear",
        "Goblin Warrior", "Goblin Archer", "Goblin Mage", "Goblin Brute",
        "Bandit", "Bandit Duelist",
        "Scorpion", "Centipede",
        "Mosquito", "Mantis", "Lizard", "King Kong", "Bog Toad", "Marsh Croc",
        "Spider", "Elite Spider",
        "Deer", "Boss Goblin", "Mossback", "Mutant Bear", "Greyhowl",
        "Centipede Boss", "Bloodmother", "Snake", "Werebear", "Dragon", "Golem", "Skeleton King", "Shellbreaker", "Beastforge Titan",
        -- Xmas Rift mobs & bosses (XmasRiftMobsData / XmasBossData)
        "Nutcracker Sentry", "Drum Major", "Tin Grenadier", "Jack Boxer",
        "Chimney Creeper", "Soot Slinger", "Stocking Snatcher", "Rooftop Poacher",
        "Snowglobe Hex", "Bauble Watcher", "Frostlantern Wisp", "Tinsel Wyrm",
        "Bellwisp", "Candle Acolyte", "Star Seraph", "Hymn Wisps",
        "Krampus Claus", "Coalgrin",
        -- Sea Island mobs & bosses (SeaIslandData / SeaKrakenData / SeaKingsData / SeaBeastData)
        "Goblin Corsair", "Goblin Harpooner", "Gravecap Crab", "Powderkeg Hermit",
        "Tide Guard", "Bellbound Drowned", "Wreck-light", "Conch-blower",
        "Galvanic Gull", "Anchortail Drake", "Eggshell Hatchling",
        "Chestmaw Krakenling", "Slag Hound", "Cinder Crab",
        "Corsair Captain", "Brinemaw", "Brine Eel", "Shell Tyrant",
        "Gloomwake", "Stormcoil", "The Abyss Sovereign",
        "Lantern Angler", "Drowned Diver", "The Lightkeeper", "Reef Siren",
        "The Vane King", "Drake Matriarch", "The Tidecaller", "The Magma Tyrant",
        "Storm Ray", "Ink Horror", "Abyss Maw", "Black Tide Admiral",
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
mobTypeAliases["wanderingcolossus"] = "golem"
mobTypeAliases["colossus"] = "golem"
mobTypeAliases["coalgrinthefriendmaker"] = "coalgrin"
mobTypeAliases["abysssovereign"] = "theabysssovereign"
mobTypeAliases["krampus"] = "krampusclaus"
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
    -- A named boss overrides a generic family/type, but still falls through to MobType if unaliased.
    for _, attribute in ipairs({ "AddonBossName", "SideBoss" }) do
        local identity = normalizeMobType(mob:GetAttribute(attribute))
        if identity and (mobTypeAliases[identity] or identity) == expected then
            return true
        end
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
        local xmasBossFolder = Workspace:FindFirstChild("XmasBossK0812b")
        if xmasBossFolder then
            for _, desc in ipairs(xmasBossFolder:GetDescendants()) do
                if desc:IsA("Model") and (desc:FindFirstChildOfClass("Humanoid") or desc:GetAttribute("MobBoss") == true or desc:GetAttribute("NPC") == true) then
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
        local y = tonumber(boss.y) or findGroundY(x, z, 550)
        local pos = Vector3.new(x, y, z)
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
local _swimOwners, _swimBaselines = {}, {}
local _noclipOwners, _noclipBaselines = {}, {}
local _noclipParts, _noclipPartsChar, _noclipPartConns = {}, nil, {}

local SWIM_DISABLED_STATES = Enum and Enum.HumanoidStateType and {
    Enum.HumanoidStateType.Climbing,
    Enum.HumanoidStateType.FallingDown,
    Enum.HumanoidStateType.Freefall,
    Enum.HumanoidStateType.GettingUp,
    Enum.HumanoidStateType.Jumping,
    Enum.HumanoidStateType.Landed,
    Enum.HumanoidStateType.Physics,
    Enum.HumanoidStateType.PlatformStanding,
    Enum.HumanoidStateType.Ragdoll,
    Enum.HumanoidStateType.Running,
    Enum.HumanoidStateType.RunningNoPhysics,
    Enum.HumanoidStateType.Seated,
    Enum.HumanoidStateType.StrafingNoPhysics,
} or {}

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

local function restoreSwimHumanoid(hum, state)
    if not (hum and hum.Parent) then return end
    for st, wasEnabled in pairs(state.states or {}) do
        pcall(hum.SetStateEnabled, hum, st, wasEnabled)
    end
    local keepPlatform = _physicsBaselines[hum] ~= nil and next(_physicsBaselines[hum].owners) ~= nil
    pcall(function() hum.PlatformStand = keepPlatform end)
    pcall(function() hum.AutoRotate = (state.autoRotateBaseline ~= false) end)
    if not keepPlatform and Enum and Enum.HumanoidStateType then
        pcall(hum.ChangeState, hum, Enum.HumanoidStateType.GettingUp)
    end
end

local function clearMovementOwners()
    stopNativeMovement()
    if ClientCtx.MovementStatus then ClientCtx.MovementStatus.active=false; ClientCtx.MovementStatus.reason="CHARACTER_OR_UNLOAD" end
    _moveToken = _moveToken + 1
    _moveActive = false
    local swimToRestore = _swimBaselines
    local physToRestore = _physicsBaselines
    local noclipToRestore = _noclipBaselines
    _swimOwners, _swimBaselines = {}, {}
    _physicsOwners, _physicsBaselines = {}, {}
    _noclipOwners, _noclipBaselines = {}, {}
    for hum, state in pairs(swimToRestore) do
        restoreSwimHumanoid(hum, state)
    end
    for hum in pairs(physToRestore) do
        if hum.Parent then
            pcall(function() hum.PlatformStand = false end)
            if Enum and Enum.HumanoidStateType then
                pcall(hum.ChangeState, hum, Enum.HumanoidStateType.GettingUp)
            end
        end
    end
    for part, baseline in pairs(noclipToRestore) do
        if part.Parent then pcall(function() part.CanCollide = baseline end) end
    end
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
        _physicsBaselines[hum] = nil
        if hum.Parent then
            pcall(function() hum.PlatformStand = false end)
            if not _swimBaselines[hum] and Enum and Enum.HumanoidStateType then
                pcall(hum.ChangeState, hum, Enum.HumanoidStateType.GettingUp)
            end
        end
    elseif hum.Parent then
        hum.PlatformStand = true
    end
end

local function releaseSwimOwner(owner)
    local hum = _swimOwners[owner]
    if not hum then return end
    _swimOwners[owner] = nil
    local state = _swimBaselines[hum]
    if not state then return end
    state.owners[owner] = nil
    if next(state.owners) == nil then
        restoreSwimHumanoid(hum, state)
        _swimBaselines[hum] = nil
    elseif hum.Parent and Enum and Enum.HumanoidStateType then
        hum.PlatformStand = false
        if hum:GetState() ~= Enum.HumanoidStateType.Swimming then
            pcall(hum.ChangeState, hum, Enum.HumanoidStateType.Swimming)
        end
    end
end

local function setSwimHold(owner, on)
    if type(owner) ~= "string" or owner == "" then return false end
    local char = syncMovementCharacter()
    if not on then
        releaseSwimOwner(owner)
        return true
    end
    if not isAliveEpoch() then return false end
    local hum = char and getHum(char)
    if not hum then return false end
    if _swimOwners[owner] ~= hum then
        releaseSwimOwner(owner)
        local state = _swimBaselines[hum]
        if not state then
            local savedStates = {}
            for _, st in ipairs(SWIM_DISABLED_STATES) do
                local okE, en = pcall(hum.GetStateEnabled, hum, st)
                savedStates[st] = (okE and en ~= nil) and en or true
            end
            if Enum and Enum.HumanoidStateType then
                local okS, enS = pcall(hum.GetStateEnabled, hum, Enum.HumanoidStateType.Swimming)
                savedStates[Enum.HumanoidStateType.Swimming] = (okS and enS ~= nil) and enS or true
            end
            state = {
                platformBaseline = false,
                autoRotateBaseline = true,
                states = savedStates,
                owners = {},
            }
            _swimBaselines[hum] = state
        end
        state.owners[owner] = true
        _swimOwners[owner] = hum
    end
    hum.PlatformStand = false
    hum.AutoRotate = false
    for _, st in ipairs(SWIM_DISABLED_STATES) do
        pcall(hum.SetStateEnabled, hum, st, false)
    end
    if Enum and Enum.HumanoidStateType then
        pcall(hum.SetStateEnabled, hum, Enum.HumanoidStateType.Swimming, true)
        if hum:GetState() ~= Enum.HumanoidStateType.Swimming then
            pcall(hum.ChangeState, hum, Enum.HumanoidStateType.Swimming)
        end
    end
    return true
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
            state = { baseline = false, owners = {} }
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
    for hum, state in pairs(_swimBaselines) do
        if hum.Parent and next(state.owners) ~= nil then
            hum.PlatformStand = false
            hum.AutoRotate = false
            if Enum and Enum.HumanoidStateType and hum:GetState() ~= Enum.HumanoidStateType.Swimming then
                pcall(hum.ChangeState, hum, Enum.HumanoidStateType.Swimming)
            end
        end
    end
    for hum, state in pairs(_physicsBaselines) do
        if hum.Parent and next(state.owners) ~= nil and not _swimBaselines[hum] then
            hum.PlatformStand = true
        end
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
    setSwimHold("Glide", false)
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
    table.clear(transitProfiles)
    table.clear(transitProfileOrder)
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

local MOSSROOT_GROTTO = {
    min = Vector3.new(1020, -310, 900),
    max = Vector3.new(1250, -230, 1020),
    enterPos = Vector3.new(2037, -79, 65),
    exitPos  = Vector3.new(1233, -296, 960),
}

local function findMossrootPrompt(isEnter)
    local decor = Workspace and Workspace:FindFirstChild("EldforgeAddonsDecor")
    if not decor then return nil end
    if isEnter then
        local mouth = decor:FindFirstChild("MossrootGrottoMouth")
        local gate = mouth and mouth:FindFirstChild("GrottoEnter")
        return gate and gate:FindFirstChild("GrottoPrompt") or nil
    else
        local grotto = decor:FindFirstChild("MossrootGrotto")
        local marks = grotto and grotto:FindFirstChild("Marks")
        local gate = marks and marks:FindFirstChild("GrottoExit")
        return gate and gate:FindFirstChild("GrottoPrompt") or nil
    end
end

local function isInMossrootGrottoPos(p)
    return isInsideBox(p, MOSSROOT_GROTTO.min, MOSSROOT_GROTTO.max)
end

local function wantsMossrootGrottoPos(p)
    return isInsideXZ(p, MOSSROOT_GROTTO.min, MOSSROOT_GROTTO.max) and p.Y <= -220 and p.Y >= -340
end

local function needsDeepCaveTransit(fromPos, toPos)
    if not fromPos or not toPos then return false end
    local flatDist = Vector3.new(toPos.X - fromPos.X, 0, toPos.Z - fromPos.Z).Magnitude
    if flatDist <= 55 then return false end
    local fromDeep = (fromPos.Y < -90) and not isInMossrootGrottoPos(fromPos)
    local toDeep   = (toPos.Y < -90)   and not wantsMossrootGrottoPos(toPos)
    return fromDeep or toDeep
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

    -- Route cleanly through Mossroot Grotto's real portal prompts instead of flying across the
    -- Y = -95..-230 empty void gap (which triggers Eldforge's Void rescue k1112t).
    if not _viaCaveEntry then
        local tp = targetCF.Position
        local inGrottoNow = isInMossrootGrottoPos(hrp.Position)
        local wantGrotto = wantsMossrootGrottoPos(tp)
        if wantGrotto and tp.Y < -307.5 then
            local rot = targetCF - targetCF.Position
            targetCF = CFrame.new(tp.X, -307.5, tp.Z) * rot
            tp = targetCF.Position
        end
        if wantGrotto and not inGrottoNow then
            local okEnt = moveToCFrame(CFrame.new(MOSSROOT_GROTTO.enterPos), false, stillWanted, true)
            if not okEnt or not isAliveEpoch() then return false end
            if stillWanted and not stillWanted() then return false end
            local pp = findMossrootPrompt(true)
            if pp and pp:IsA("ProximityPrompt") and pp.Enabled and type(ClientCtx.triggerPrompt) == "function" then
                ClientCtx.triggerPrompt(pp, math.max(tonumber(pp.HoldDuration) or 0.35, 0.35) + 0.15)
                local wt = os.clock()
                while isAliveEpoch() and (os.clock() - wt) < 4.0 do
                    if stillWanted and not stillWanted() then return false end
                    local curHrp = getHRP()
                    if curHrp and isInMossrootGrottoPos(curHrp.Position) then break end
                    task.wait(0.1)
                end
            end
            local postHrp = getHRP()
            if not postHrp or not isInMossrootGrottoPos(postHrp.Position) then
                return false
            end
            return moveToCFrame(targetCF, false, stillWanted, true)
        elseif inGrottoNow and not wantGrotto then
            local okEx = moveToCFrame(CFrame.new(MOSSROOT_GROTTO.exitPos), false, stillWanted, true)
            if not okEx or not isAliveEpoch() then return false end
            if stillWanted and not stillWanted() then return false end
            local pp = findMossrootPrompt(false)
            if pp and pp:IsA("ProximityPrompt") and pp.Enabled and type(ClientCtx.triggerPrompt) == "function" then
                ClientCtx.triggerPrompt(pp, math.max(tonumber(pp.HoldDuration) or 0.35, 0.35) + 0.15)
                local wt = os.clock()
                while isAliveEpoch() and (os.clock() - wt) < 4.0 do
                    if stillWanted and not stillWanted() then return false end
                    local curHrp = getHRP()
                    if curHrp and not isInMossrootGrottoPos(curHrp.Position) then break end
                    task.wait(0.1)
                end
            end
            local postHrp = getHRP()
            if not postHrp or isInMossrootGrottoPos(postHrp.Position) then
                return false
            end
            return moveToCFrame(targetCF, false, stillWanted, true)
        end
    end

    -- Deep underground cave safety (e.g. Bonegrave Crypt at Y = -175):
    -- Never fly a diagonal or horizontal chord across Y < -92 outside the cave footprint (triggers Void rescue k1112t).
    -- Always rise vertically inside the origin cave before horizontal travel, and descend vertically into a deep cave.
    if not _viaCaveEntry then
        local sp = hrp.Position
        local tp = targetCF.Position
        local flatDist = Vector3.new(tp.X - sp.X, 0, tp.Z - sp.Z).Magnitude
        if flatDist > 55 then
            local fromDeep = (sp.Y < -90) and not isInMossrootGrottoPos(sp)
            local toDeep   = (tp.Y < -90) and not wantsMossrootGrottoPos(tp)
            if fromDeep and toDeep then
                local transitY = -55
                local okRise = moveToCFrame(CFrame.new(sp.X, transitY, sp.Z), false, stillWanted, true)
                if not okRise or not isAliveEpoch() then return false end
                if stillWanted and not stillWanted() then return false end
                local okOver = moveToCFrame(CFrame.new(tp.X, transitY, tp.Z), false, stillWanted, true)
                if not okOver or not isAliveEpoch() then return false end
                if stillWanted and not stillWanted() then return false end
                return moveToCFrame(targetCF, false, stillWanted, true)
            elseif fromDeep then
                local riseY = math.max(tp.Y, -55)
                local okRise = moveToCFrame(CFrame.new(sp.X, riseY, sp.Z), false, stillWanted, true)
                if not okRise or not isAliveEpoch() then return false end
                if stillWanted and not stillWanted() then return false end
                return moveToCFrame(targetCF, false, stillWanted, true)
            elseif toDeep then
                local approachY = math.max(sp.Y, -55)
                local okOver = moveToCFrame(CFrame.new(tp.X, approachY, tp.Z), false, stillWanted, true)
                if not okOver or not isAliveEpoch() then return false end
                if stillWanted and not stillWanted() then return false end
                return moveToCFrame(targetCF, false, stillWanted, true)
            end
        end
    end

    -- If a cave destination's Y was raycast onto the mountain roof above the cave ceiling, clamp Y into the cave.
    if not _viaCaveEntry then
        local tp = targetCF.Position
        for _, cave in ipairs(CAVE_WAYPOINTS) do
            if isInsideXZ(tp, cave.min, cave.max) then
                if tp.Y > cave.max.Y then
                    targetCF = CFrame.new(tp.X, cave.entry.Y, tp.Z)
                end
                break
            end
        end
    end

    -- Universal Underground Stealth Transit (Auto Farm Mob, Boss, Gather, Kaitun):
    -- 3-leg: descend vertically -> glide horizontally beneath terrain -> ascend at target.
    -- Hard-clamped >= -86 so Eldforge's Y < -92 Void Rescue (k1112t) is never triggered,
    -- and skipped inside instanced Rift boss rooms (Y > 400) or deep caves / Mossroot Grotto.
    local wantStealthTransit = (S.player and S.player.stealthTransit == true)
        or (S.gather and S.gather.stealthUnderground == true and S.gather.mineEnabled == true)
    if not _viaCaveEntry and wantStealthTransit then
        local sp = hrp.Position
        local tp = targetCF.Position
        local flatDist = Vector3.new(tp.X - sp.X, 0, tp.Z - sp.Z).Magnitude
        local notDeepOrGrotto = (sp.Y > -88) and (tp.Y > -88)
            and not isInMossrootGrottoPos(sp) and not wantsMossrootGrottoPos(tp)
        local inFloatingBossRoom = (sp.Z > 15000 and sp.Y > 400 and tp.Y > 400)
        if flatDist > 22 and notDeepOrGrotto and not inFloatingBossRoom then
            local depth = math.clamp(tonumber(S.gather and S.gather.stealthDepth) or 14, 8, 28)
            local gStart = findGroundY(sp.X, sp.Z, sp.Y + 60)
            local gDest  = findGroundY(tp.X, tp.Z, tp.Y + 60)
            local startAlreadyUnder = (sp.Y <= gStart - 3.0)
            local destAlreadyUnder  = (tp.Y <= gDest - 3.0)
            if startAlreadyUnder and destAlreadyUnder then
                -- Both origin & destination are already underground (e.g. Below mob-to-mob): glide cleanly beneath terrain with zero extra bounce
                local cruiseY = math.clamp(math.min(sp.Y, tp.Y), -86, math.min(gStart, gDest) - 4.0)
                if math.abs(sp.Y - cruiseY) > 2.5 then
                    local okAdj = moveToCFrame(CFrame.new(sp.X, cruiseY, sp.Z), false, stillWanted, true)
                    if not okAdj or not isAliveEpoch() then return false end
                    if stillWanted and not stillWanted() then return false end
                end
                local okAcross = moveToCFrame(CFrame.new(tp.X, cruiseY, tp.Z), false, stillWanted, true)
                if not okAcross or not isAliveEpoch() then return false end
                if stillWanted and not stillWanted() then return false end
                return moveToCFrame(targetCF, false, stillWanted, true)
            elseif startAlreadyUnder or sp.Y <= (tp.Y - 6) then
                -- Origin is underground (e.g. Below farm or stealth wait) heading to a surface target: cruise horizontally then rise at target
                local cruiseY = math.clamp(sp.Y, -86, tp.Y - 5)
                local okAcross = moveToCFrame(CFrame.new(tp.X, cruiseY, tp.Z), false, stillWanted, true)
                if not okAcross or not isAliveEpoch() then return false end
                if stillWanted and not stillWanted() then return false end
                return moveToCFrame(targetCF, false, stillWanted, true)
            else
                local transitY = math.clamp(math.min(sp.Y, tp.Y) - depth, -86, sp.Y - 4)
                if transitY < (sp.Y - 3) and transitY < (tp.Y - 3) then
                    local okDown = moveToCFrame(CFrame.new(sp.X, transitY, sp.Z), false, stillWanted, true)
                    if not okDown or not isAliveEpoch() then return false end
                    if stillWanted and not stillWanted() then return false end
                    local okAcross = moveToCFrame(CFrame.new(tp.X, transitY, tp.Z), false, stillWanted, true)
                    if not okAcross or not isAliveEpoch() then return false end
                    if stillWanted and not stillWanted() then return false end
                    return moveToCFrame(targetCF, false, stillWanted, true)
                end
            end
        end
    end

    cancelMove()
    -- Direct Swim-Fly transit (<= 65 st/s): verified 0-rubberband across >4,000 studs of solid terrain.
    -- Uses RAII Swimming state + baseline-preserving Noclip + AssemblyLinearVelocity (no instant TP / no BodyMovers).
    local tok = _moveToken
    local maxSpd = tonumber(ClientCtx.MaxSafeSpeed) or 65
    local minSpd = math.min(26, maxSpd)
    local speed = math.clamp(tonumber(S.ui.glideSpeed) or maxSpd, minSpd, maxSpd)
    local moveHum = hum
    if not setSwimHold("Glide", true) or not setNoclipOwner("Glide", true) then
        setSwimHold("Glide", false)
        setNoclipOwner("Glide", false)
        return false
    end
    _moveActive = true
    local completed = false
    local lastT = os.clock()
    local lastCommandedCF, stableArrivalAt = nil, nil
    local profileKey = string.format("%.0f:%.0f:%.0f", targetCF.Position.X / 32, targetCF.Position.Y / 32, targetCF.Position.Z / 32)
    local profile = transitProfiles[profileKey]
    if not profile then
        profile = { corrections = 0 }
        transitProfiles[profileKey] = profile
        table.insert(transitProfileOrder, profileKey)
        if #transitProfileOrder > 16 then transitProfiles[table.remove(transitProfileOrder, 1)] = nil end
    end
    if profile and profile.speedCap then speed = math.min(speed, profile.speedCap) end
    if _globalTransitSpeedCap then speed = math.min(speed, _globalTransitSpeedCap) end
    local lastWantedCheck = os.clock()
    local progressPos = hrp.Position
    local lastProgressAt = os.clock()
    local stallCount = 0
    -- Protect above-ground routes from dipping below OceanTop (-95) and triggering OceanController/drowning.
    local keepAboveOcean = (hrp.Position.Y > -88) and (targetCF.Position.Y > -88)
    ClientCtx.MovementStatus = {
        active = true,
        engine = "SWIM_FLY_VELOCITY",
        route = "SWIM_DIRECT",
        target = { x = targetCF.Position.X, y = targetCF.Position.Y, z = targetCF.Position.Z },
        corrections = 0, largeCorrections = 0, maxExternalDisplacement = 0,
        surfaceLegs = 0, groundedPauses = 0,
        effectiveSpeed = speed, globalSpeedCap = _globalTransitSpeedCap,
    }

    while isAliveEpoch() and tok == _moveToken do
        if LocalPlayer and LocalPlayer.GameplayPaused then
            while LocalPlayer.GameplayPaused and isAliveEpoch() and tok == _moveToken do
                task.wait(0.05)
            end
            lastT = os.clock()
            lastCommandedCF = nil
            lastProgressAt = lastT
        end
        char = getChar()
        hrp = getHRP(char)
        hum = getHum(char)
        if not hrp or not hum or hum ~= moveHum or hum.Health <= 0 then break end
        local now = os.clock()
        if stillWanted and (now - lastWantedCheck) >= 0.2 then
            lastWantedCheck = now
            if not stillWanted() then break end
        end
        setSwimHold("Glide", true)
        setNoclipOwner("Glide", true)

        local dt = math.clamp(now - lastT, 0.001, 0.06)
        lastT = now

        local curPos = hrp.Position
        local diff = targetCF.Position - curPos
        local rem = diff.Magnitude
        if (curPos - progressPos).Magnitude >= 4 then
            progressPos = curPos
            lastProgressAt = now
            stallCount = 0
        elseif rem > 6 and (now - lastProgressAt) >= 4.0 then
            stallCount = stallCount + 1
            lastProgressAt = now
            if stallCount >= 3 then
                ClientCtx.MovementStatus.reason = "STALLED"
                break
            end
        end

        if lastCommandedCF then
            local correction = (curPos - lastCommandedCF.Position).Magnitude
            ClientCtx.MovementStatus.maxExternalDisplacement = math.max(ClientCtx.MovementStatus.maxExternalDisplacement, correction)
            if correction > 10 then
                local cls, action = "UNKNOWN", "CONTINUE"
                if type(ClientCtx.classifyDisplacement) == "function" then
                    cls, action = ClientCtx.classifyDisplacement("GLIDE", curPos, lastCommandedCF.Position, {
                        correction = correction,
                        surfaceTravel = false,
                        hum = hum,
                    })
                    ClientCtx.MovementStatus.lastClassification = cls
                end
                if cls == "void-rescue" then
                    ClientCtx.MovementStatus.reason = "VOID_RESCUE"
                    break
                elseif cls ~= "hub-ordered" and cls ~= "normal gameplay" then
                    ClientCtx.MovementStatus.largeCorrections = ClientCtx.MovementStatus.largeCorrections + 1
                    profile.corrections = profile.corrections + 1
                    local minimum = math.clamp(tonumber(hum.WalkSpeed) or 16, 16, math.min(28, maxSpd))
                    local globalFloor = math.min(minSpd, math.clamp(tonumber(S.ui.glideSpeed) or minSpd, minSpd, maxSpd))
                    local newCap = math.max(minimum, globalFloor, speed * 0.5)
                    profile.speedCap = newCap
                    _globalTransitSpeedCap = math.min(_globalTransitSpeedCap or math.huge, newCap)
                    speed = math.min(speed, newCap)
                    ClientCtx.MovementStatus.effectiveSpeed = speed
                    ClientCtx.MovementStatus.globalSpeedCap = _globalTransitSpeedCap
                    ClientCtx.MovementStatus.adaptation = "CORRECTION_SPEED_BACKOFF"
                    if action == "STOP" then
                        ClientCtx.MovementStatus.reason = "REPEATED_CORRECTIONS"
                        break
                    end
                end
            elseif correction > 1.5 then
                ClientCtx.MovementStatus.corrections = ClientCtx.MovementStatus.corrections + 1
                ClientCtx.MovementStatus.lastCorrection = correction
            end
        end

        if rem <= 2.2 then
            hrp.AssemblyLinearVelocity = Vector3.zero
            hrp.AssemblyAngularVelocity = Vector3.zero
            stableArrivalAt = stableArrivalAt or now
            if (now - stableArrivalAt) >= 0.08 then
                completed = true
                break
            end
        else
            stableArrivalAt = nil
            local stepGoalPos = targetCF.Position
            if keepAboveOcean and rem > 16 then
                local frac = math.min(1, (speed * dt) / rem)
                local nextY = curPos.Y + (stepGoalPos.Y - curPos.Y) * frac
                if nextY < -85 then
                    stepGoalPos = Vector3.new(stepGoalPos.X, math.max(stepGoalPos.Y, -85), stepGoalPos.Z)
                end
            end
            local stepDiff = stepGoalPos - curPos
            local stepDist = stepDiff.Magnitude
            local dir = (stepDist > 0.001) and (stepDiff / stepDist) or Vector3.new(0, 0, -1)
            local stepSpeed = math.min(speed, stepDist / dt)
            local flatDir = Vector3.new(dir.X, 0, dir.Z)
            local lookFlat = (flatDir.Magnitude > 0.05) and flatDir.Unit or Vector3.new(hrp.CFrame.LookVector.X, 0, hrp.CFrame.LookVector.Z)
            if lookFlat.Magnitude < 0.05 then lookFlat = Vector3.new(0, 0, -1) end
            hrp.AssemblyAngularVelocity = Vector3.zero
            hrp.CFrame = CFrame.lookAt(curPos, curPos + lookFlat.Unit)
            hrp.AssemblyLinearVelocity = dir * stepSpeed
            local expectedPos = curPos + dir * (stepSpeed * dt)
            if ClientCtx and type(ClientCtx.recordHubCommand) == "function" then
                ClientCtx.recordHubCommand("applyMovementStep", curPos, expectedPos)
            end
            lastCommandedCF = CFrame.lookAt(expectedPos, expectedPos + lookFlat.Unit)
        end
        RunService.Heartbeat:Wait()
    end

    -- A cancelled coroutine must never restore over its replacement's state.
    if tok == _moveToken then
        if ClientCtx.MovementStatus then ClientCtx.MovementStatus.active = false end
        _moveActive = false
        setSwimHold("Glide", false)
        setPhysicsHold("Glide", false)
        setNoclipOwner("Glide", false)
        if tok == _moveToken and hrp and hrp.Parent then
            hrp.AssemblyLinearVelocity = Vector3.zero
            hrp.AssemblyAngularVelocity = Vector3.zero
        end
    end
    return completed and tok == _moveToken and isAliveEpoch()
end

local function moveToXZ(x, z, forceInstant)
    local hrp = getHRP()
    local curPos = hrp and hrp.Position
    local flatDist = curPos and Vector2.new(x - curPos.X, z - curPos.Z).Magnitude or 0
    local y = findGroundY(x, z, 650)
    -- If destination is far (potentially unstreamed under StreamingEnabled), cruise above OceanTop first,
    -- then re-raycast the real streamed-in ground at (x, z) and settle cleanly onto the floor.
    if flatDist > 260 and y == 45 then
        local cruiseY = math.max(curPos and curPos.Y or 85, 90)
        local ok1 = moveToCFrame(CFrame.new(x, cruiseY, z), false)
        if not ok1 then return false end
        task.wait(0.15)
        local realY = findGroundY(x, z, math.max((getHRP() and getHRP().Position.Y or 90) + 140, 320))
        return moveToCFrame(CFrame.new(x, realY, z), false)
    end
    local ok = moveToCFrame(CFrame.new(x, y, z), false)
    if ok and flatDist > 180 then
        task.wait(0.1)
        local cur = getHRP()
        if cur then
            local realY = findGroundY(x, z, math.max(cur.Position.Y + 120, 320))
            if math.abs(realY - cur.Position.Y) > 6 then
                return moveToCFrame(CFrame.new(x, realY, z), false)
            end
        end
    end
    return ok
end

-- Helper to trigger a ProximityPrompt safely (instant OR sustained hold for Trees/Ores)
local function triggerPrompt(pp, holdSecs)
    if not pp or not pp:IsA("ProximityPrompt") or not pp.Enabled then return false end
    if type(ClientCtx.isHoneypotNode) == "function" then
        local owner = pp.Parent
        local cur = owner
        for _ = 1, 3 do
            if not cur or cur == Workspace then break end
            if cur:IsA("Model") then owner = cur; break end
            cur = cur.Parent
        end
        if ClientCtx.isHoneypotNode(owner or pp, pp) then
            return false
        end
    end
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
ClientCtx.getThemePalette = getThemePalette
ClientCtx.bindThemeProperties = bindThemeProperties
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
    ClientCtx.LastVoidRescueAt = 0
    ClientCtx.LastVoidRescueMsg = nil

    -- Listen for Eldforge's Void Rescue UI notification so server void-return teleports
    -- are recognized as normal game rescues rather than anti-cheat server corrections.
    task.spawn(function()
        local ev = type(getEvents) == "function" and getEvents() or nil
        if ev and ev.Client and type(ev.Client.Connect) == "function" then
            regConn(ev.Client:Connect(function(kind, action, payload)
                if kind == "UI" and action == "Notification" then
                    local raw = (type(payload) == "table" and (payload.message or payload.text or payload.msg))
                        or (type(payload) == "string" and payload) or ""
                    local low = tostring(raw):lower()
                    if low ~= "" and (
                        low:find("void", 1, true)
                        or low:find("fell", 1, true)
                        or low:find("safe ground", 1, true)
                        or low:find("brought back", 1, true)
                        or low:find("returned to", 1, true)
                        or low:find("rescued", 1, true)
                        or low:find("out of bounds", 1, true)
                        or low:find("under the map", 1, true)
                    ) then
                        ClientCtx.LastVoidRescueAt = os.clock()
                        ClientCtx.LastVoidRescueMsg = tostring(raw)
                    end
                end
            end))
        end
    end)

    local HEARTHVALE_SPAWN_POS = Vector3.new(1694, -74, 159)
    local function isVoidRescueDisplacement(actualPos, expectedPos, dist, now)
        if dist > 40 and (now - (ClientCtx.LastVoidRescueAt or 0)) <= 3.5 then
            return true
        end
        -- Snow Rift boss room transitions (Island Y <= 400 <-> SnowmanRoom / KrampusRoom Y > 400)
        if dist > 80 and actualPos and expectedPos and actualPos.Z > 15000 and expectedPos.Z > 15000 then
            if (actualPos.Y > 400) ~= (expectedPos.Y > 400) then
                return true
            end
        end
        if dist > 120 and actualPos then
            local nearHearthSpawn = (actualPos - HEARTHVALE_SPAWN_POS).Magnitude <= 145
            local inSafeZone = LocalPlayer and tostring(LocalPlayer:GetAttribute("InSafeZone") or "") ~= ""
            local wasLow = expectedPos and (expectedPos.Y < -88)
            if (nearHearthSpawn and (wasLow or inSafeZone)) or (inSafeZone and wasLow) then
                ClientCtx.LastVoidRescueAt = now
                return true
            end
        end
        return false
    end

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
        elseif isVoidRescueDisplacement(actualPos, expectedPos, dist, now) then
            cls = "void-rescue"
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
        if cls ~= "hub-ordered" and cls ~= "normal gameplay" and cls ~= "void-rescue" and dist > 14 then
            -- Debounce per-incident: a single rubberband often spans 2-3 frames or both GLIDE and CombatHold.
            local lastEv = corrEvents[#corrEvents]
            if lastEv and (now - lastEv.at) < 1.2 then
                if dist > lastEv.dist then lastEv.dist = dist end
                local qState = ClientCtx.MovementCallbackStats and ClientCtx.MovementCallbackStats.quarantineState
                local closureOk = _G.__ClientMoveReportStats and _G.__ClientMoveReportStats.closureReady == true
                if qState == "DEGRADED" and not closureOk then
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
            local closureOk = _G.__ClientMoveReportStats and _G.__ClientMoveReportStats.closureReady == true
            if largeCount >= 3 or medCount >= 5 or (qState == "DEGRADED" and not closureOk) then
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
local HONEYPOT_ATTR_PATTERNS = {
    "honeypot", "honey_pot",
    "baitore", "baitnode", "baitchest",
    "trapore", "trapnode", "trapchest",
    "fakeore", "fakenode", "fakechest",
    "decoyore", "decoynode", "decoychest",
    "ac_trap", "actrap", "acflag", "anticheat",
}
-- Verified server-spawned Glimmerdeep Cavern honeypot ore coordinates:
-- PlaceVersion 8781 (K1112r): both spawned as EldriteOre; PlaceVersion 8800: HP1=EldriteOre, HP2=MithrilOre.
-- Nearest verified real ore is MithrilOre at (-1047.7, 77.3, -220.5) (19.3 st from HP2), so radius 12 st has >7 st margin.
local KNOWN_HONEYPOT_ORE_POS = {
    { pos = Vector3.new(-1044.3, 77.3, -154.8), radius = 12, label = "GlimmerdeepHoneypotOre1" },
    { pos = Vector3.new(-1028.4, 77.3, -220.5), radius = 12, label = "GlimmerdeepHoneypotOre2" },
}
local HONEYPOT_CONTAINER_NAMES = {
    Workspace = true, Spawners = true, Resources = true, Ores = true, Trees = true, Herbs = true, Map = true,
}

local function matchHoneypotPattern(str)
    if type(str) ~= "string" or str == "" then return nil end
    local low = string.lower(str)
    for _, pat in ipairs(HONEYPOT_ATTR_PATTERNS) do
        if low:find(pat, 1, true) then
            return pat
        end
    end
    return nil
end

local function hasHoneypotAttrOn(obj)
    if not obj or type(obj.GetAttribute) ~= "function" then return false, nil end
    local okExact, exactVal = pcall(obj.GetAttribute, obj, "HoneypotOreK1112r")
    if okExact and exactVal ~= nil and exactVal ~= false and exactVal ~= 0 and exactVal ~= "" then
        return true, "attr:HoneypotOreK1112r"
    end
    if type(obj.GetAttributes) == "function" then
        local okA, attrs = pcall(obj.GetAttributes, obj)
        if okA and type(attrs) == "table" then
            for k, v in pairs(attrs) do
                if v ~= nil and v ~= false and v ~= 0 and v ~= "" then
                    if matchHoneypotPattern(tostring(k)) then
                        return true, "attr:" .. tostring(k)
                    end
                end
            end
        end
    end
    return false, nil
end

local function hasHoneypotTagOn(obj)
    if not obj or not CollectionService or type(CollectionService.GetTags) ~= "function" then
        return false, nil
    end
    local okT, tags = pcall(CollectionService.GetTags, CollectionService, obj)
    if okT and type(tags) == "table" then
        for _, tag in ipairs(tags) do
            if matchHoneypotPattern(tostring(tag)) then
                return true, "tag:" .. tostring(tag)
            end
        end
    end
    return false, nil
end

local function inspectHoneypotObject(obj, prefix)
    if not obj then return false, nil end
    local hit, reason = hasHoneypotAttrOn(obj)
    if hit then return true, prefix and (prefix .. reason) or reason end
    hit, reason = hasHoneypotTagOn(obj)
    if hit then return true, prefix and (prefix .. reason) or reason end
    local okN, nm = pcall(function() return obj.Name end)
    if okN and matchHoneypotPattern(nm) then
        return true, (prefix or "") .. "name:" .. tostring(nm)
    end
    return false, nil
end

local function isHoneypotNode(inst, prompt)
    if not inst and not prompt then return false, nil end
    local hit, reason
    if inst then
        hit, reason = inspectHoneypotObject(inst, nil)
        if hit then return true, reason end
        if inst:IsA("Model") and inst.PrimaryPart then
            hit, reason = inspectHoneypotObject(inst.PrimaryPart, "primary_")
            if hit then return true, reason end
        end
        -- Walk up to 2 non-container ancestors in case a wrapper Model carries the flag
        local anc = inst.Parent
        for _ = 1, 2 do
            if not anc or anc == Workspace or HONEYPOT_CONTAINER_NAMES[anc.Name] then break end
            hit, reason = inspectHoneypotObject(anc, "parent_")
            if hit then return true, reason end
            anc = anc.Parent
        end
        -- Bounded child scan in case a future server patch moves the flag onto a child Part/Value/Config
        if type(inst.GetChildren) == "function" then
            local okCh, children = pcall(inst.GetChildren, inst)
            if okCh and type(children) == "table" then
                local limit = math.min(#children, 24)
                for i = 1, limit do
                    local ch = children[i]
                    if ch and ch ~= prompt and (ch:IsA("BasePart") or ch:IsA("ValueBase") or ch:IsA("Configuration") or ch:IsA("ProximityPrompt")) then
                        hit, reason = inspectHoneypotObject(ch, "child_")
                        if hit then return true, reason end
                    end
                end
            end
        end
    end
    if prompt then
        hit, reason = inspectHoneypotObject(prompt, "prompt_")
        if hit then return true, reason end
        local okObjTxt, objTxt = pcall(function() return prompt.ObjectText end)
        if okObjTxt and matchHoneypotPattern(objTxt) then
            return true, "prompt_objectText:" .. tostring(objTxt)
        end
        if prompt.Parent and prompt.Parent ~= inst and not HONEYPOT_CONTAINER_NAMES[prompt.Parent.Name] then
            hit, reason = inspectHoneypotObject(prompt.Parent, "promptParent_")
            if hit then return true, reason end
        end
    end
    -- Coordinate belt-and-suspenders fallback for ALL ore types (EldriteOre, MithrilOre, etc.)
    -- at the verified Glimmerdeep Cavern honeypot coordinates.
    local targetObj = inst or (prompt and prompt.Parent)
    local nLow = string.lower(tostring(targetObj and targetObj.Name or ""))
    local parentName = (targetObj and targetObj.Parent) and tostring(targetObj.Parent.Name) or ""
    if nLow:find("ore", 1, true) or parentName == "Ores" then
        local pos = (inst and getModelPos(inst)) or (prompt and prompt.Parent and getModelPos(prompt.Parent)) or nil
        if pos then
            for _, hp in ipairs(KNOWN_HONEYPOT_ORE_POS) do
                if (pos - hp.pos).Magnitude <= (hp.radius or 12) then
                    return true, "coord:" .. tostring(hp.label or "GlimmerdeepHoneypotOre")
                end
            end
        end
    end
    return false, nil
end

ClientCtx.getChar        = getChar
ClientCtx.getHRP         = getHRP
ClientCtx.getHum         = getHum
ClientCtx.getModelPos    = getModelPos
ClientCtx.isHoneypotNode = isHoneypotNode
ClientCtx.HoneypotLog    = {}
ClientCtx.getMobHP       = getMobHP
ClientCtx.isMobAlive     = isMobAlive
ClientCtx.isBossModel    = isBossModel
ClientCtx.CeilingPerchSkipUntil = setmetatable({}, { __mode = "k" })
do
    local CEILING_AMBUSH_STATES = { Perch = true, Crawl = true, Warn = true }
    ClientCtx.isCeilingAmbushMob = function(mob)
        if not mob or type(mob.GetAttribute) ~= "function" then return false end
        local st = mob:GetAttribute("AmbushState")
        return type(st) == "string" and CEILING_AMBUSH_STATES[st] == true
    end
    ClientCtx.isFestiveXmasMob = function(mob)
        if not mob or not mob.Parent then return false end
        if type(mob.GetAttribute) == "function" and mob:GetAttribute("XmasDressedK0512k") ~= nil then
            return true
        end
        return type(mob.FindFirstChild) == "function" and mob:FindFirstChild("XmasCosmeticK0512k") ~= nil
    end
end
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
ClientCtx.isInMossrootGrottoPos = isInMossrootGrottoPos
ClientCtx.needsDeepCaveTransit = needsDeepCaveTransit
ClientCtx.cancelMove     = cancelMove
ClientCtx.setSwimHold    = setSwimHold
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
