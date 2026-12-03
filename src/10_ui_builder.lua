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
