-- ============================================================================
-- FLUFFY — 10 UI BUILDER (CLEAN LAYOUT, CUSTOMIZABLE CONTROLS & SAVEMANAGER)
-- ============================================================================
do
    _G.__ClientPreUIId = type(getthreadidentity) == "function" and getthreadidentity() or -1
    if type(setthreadidentity) == "function" then
        pcall(setthreadidentity, 8)
    end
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

    -- Smooth FPS tracker for footer readout
    local curFps = 60
    if ClientCtx.UIFpsConnection then ClientCtx.UIFpsConnection:Disconnect() end
    ClientCtx.UIFpsConnection = ClientCtx.regConn(RunService.RenderStepped:Connect(function(dt)
        if dt > 0.001 then
            curFps = curFps * 0.9 + (1 / dt) * 0.1
        end
    end))

    local brandLogo = type(ClientCtx.resolveBrandLogo) == "function" and ClientCtx.resolveBrandLogo() or nil
    local Window = Library:CreateWindow({
        Title                  = "Fluffy",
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
        ClientCtx.styleBrandLogoImages(brandLogo)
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

    -- Legacy config migration so existing saved profiles stay compatible
    local legacyIds = {
        FarmOptions       = { "FarmBossRoute" },
        FarmActions       = { "AutoAttackM1", "AutoHeavy", "AutoSkills", "AutoWeaponArt", "AutoRaceSkill", "AutoSpirit" },
        ParryAssists      = { "ParryFaceAttacker", "ParryHitboxCheck", "AutoClash", "AutoQte" },
        ParryTargets      = { "ParryIgnoreMobs", "ParryIgnorePlrs" },
        RecorderOptions   = { "ParryLearnHits", "ParryLogHud", "ParryVerbose" },
        LockAssists       = { "LockCamLock", "LockFaceTarget", "LockSkillAim" },
        LockFilters       = { "LockLOS", "LockIgnFriends", "LockIgnGuild" },
        LockOverlays      = { "LockHighlight", "LockReticle", "LockTracer", "LockFovCircle", "LockBanner" },
        GuildTasks        = { "AutoGuildBoard", "AutoBossBounty" },
        HarvestTargets    = { "GatherHerbs", "GatherChests", "GatherRelics" },
        GatherTravel      = { "GatherGlide", "GatherStealth" },
        EspTargets        = { "EspPlayers", "EspFarPlrs", "EspMobs", "EspBosses", "EspChests", "EspResources", "EspNPCs" },
        EspDetails        = { "EspBoxes", "EspNames", "EspHP", "EspDist", "EspTracers", "EspChams" },
        WorldOverlays     = { "BossNotifier", "RadarHud" },
        CameraOptions     = { "FullBright", "NoShake", "FovEnabled", "InfZoom" },
        MovementOverrides = { "WsEnabled", "JhEnabled" },
        MovementExtras    = { "Noclip", "InfStam", "NoDashCd", "InstPrompt", "ClickTp", "TpDeath" },
        PlayerProtection  = { "NoFallDmg", "AntiAfk" },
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
                table.insert(decoded.objects, { type = "Dropdown", idx = "TravelStyle", value = object.value and "Glide" or "Direct", multi = false })
                present.TravelStyle = true
            end
        end
        for id, selected in pairs(merged) do
            table.insert(decoded.objects, { type = "Dropdown", idx = id, value = selected, multi = true })
        end
        return decoded
    end

    -- Compact multi-select helper (ClientUI expects array Default, map Value)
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

    -- Shared option lists
    local zoneNames = {}
    for _, z in ipairs(ELD.ZONES) do table.insert(zoneNames, z.name) end
    local bossNameList = {}
    for _, b in ipairs(ELD.BOSSES) do table.insert(bossNameList, b.name) end

    -- Categories
    local catCombat   = Window:AddCategory("Combat")
    local catWorld    = Window:AddCategory("World")
    local catPlayer   = Window:AddCategory("Player")
    local catSettings = Window:AddCategory("Settings")

    -- ========================================================================
    -- 1. COMBAT -> FARM
    -- ========================================================================
    local tabFarm      = catCombat:AddTab("Farm", "sword", "Targets & rotation")
    local gbFarmMain   = tabFarm:AddLeftGroupbox("Targeting")
    local gbFarmAction = tabFarm:AddRightGroupbox("Combat Rotation")

    local tgFarm = gbFarmMain:AddToggle("FarmEnabled", {
        Text = "Auto Farm", Default = S.farm.enabled,
        Tooltip = "Farms selected targets with automated positioning and attacks",
        Callback = function(v)
            S.farm.enabled = v
            if v then ClientCtx.resetCombatMovement() end
            if not v and not S.quests.autoStoryQuest then
                ClientCtx.cancelMove()
                ClientCtx.clearCombatHold()
            end
        end,
    })
    ClientCtx.Toggles.FarmEnabled = tgFarm
    tgFarm:AddKeyPicker("FarmKey", { Default = "None", Mode = "Toggle", Text = "Auto Farm", Callback = function(v) tgFarm:SetValue(v) end })

    local ddFarmMode = gbFarmMain:AddDropdown("FarmMode", {
        Text = "Target Mode", Default = S.farm.mode,
        Values = { "Nearest Mob", "Specific Mob", "Selected Zone", "Bosses Only", "Guild Hunt / Bounty" },
        Callback = function(v) S.farm.mode = v end,
    })

    local depSpecific = gbFarmMain:AddDependencyBox()
    depSpecific:SetupDependencies({ { ddFarmMode, "Specific Mob" } })
    depSpecific:AddDropdown("FarmSpecificMob", {
        Text = "Mob", Default = S.farm.specificMob, Values = ELD.MOB_NAMES, Searchable = true,
        Callback = function(v) S.farm.specificMob = v end,
    })

    local depZone = gbFarmMain:AddDependencyBox()
    depZone:SetupDependencies({ { ddFarmMode, "Selected Zone" } })
    depZone:AddDropdown("FarmSelectedZone", {
        Text = "Zone", Default = S.farm.selectedZone, Values = zoneNames,
        Callback = function(v) S.farm.selectedZone = v end,
    })

    local depBoss = gbFarmMain:AddDependencyBox()
    depBoss:SetupDependencies({ { ddFarmMode, "Bosses Only" } })
    bindMulti(depBoss, "FarmBossTargets", "Boss Filter", S.farm, "bossTargets", bossNameList, "Empty = all bosses")

    gbFarmMain:AddDropdown("FarmPosMode", {
        Text = "Position", Default = S.farm.posMode,
        Values = { "Behind", "Above", "Below", "Stand Front" },
        Tooltip = "Attachment offset around target (Grounded mode projects Above/Below to Behind)",
        Callback = function(v) S.farm.posMode = v end,
    })
    gbFarmMain:AddSlider("FarmDist", {
        Text = "Distance", Default = S.farm.dist, Min = 2, Max = 45, Rounding = 1, Suffix = " st",
        Tooltip = "Standoff distance (Bow Long Shot overrides to 42+ st when holding a bow)",
        Callback = function(v) S.farm.dist = v end,
    })
    bindFlags(gbFarmMain, "FarmOptions", "Options", S.farm, {
        { "Boss route",          "bossRoute" },
        { "Auto equip",          "autoEquip" },
        { "Bow auto-aim",        "bowAutoAim" },
        { "Auto unleash spider", "autoSpiderUnleash" },
    }, "Cycle boss spawns, keep weapon equipped, lead ranged aim, auto break free from Spider web")
    local lblFarmStatus = gbFarmMain:AddLabel("Target: Idle", true)

    bindFlags(gbFarmAction, "FarmActions", "Skills & Attacks", S.farm, {
        { "Primary",    "autoAttack" },
        { "Heavy",      "autoHeavy" },
        { "Skills",     "autoSkills" },
        { "Weapon art", "autoWeaponArt" },
        { "Race skill", "autoRaceSkill" },
        { "Spirit",     "autoSpirit" },
    }, "Cooldown-aware rotation")

    local tgFastM1 = gbFarmAction:AddToggle("FastM1", {
        Text = "Fast M1", Default = S.farm.fastM1,
        Tooltip = "Rapid M1 pulse (works manually even when Auto Farm is off)",
        Callback = function(v)
            S.farm.fastM1 = v
            if v then ClientCtx.resetCombatMovement() end
        end,
    })
    tgFastM1:AddKeyPicker("FastM1Key", { Default = "None", Mode = "Toggle", Text = "Fast M1", Callback = function(v) tgFastM1:SetValue(v) end })

    gbFarmAction:AddDivider()
    gbFarmAction:AddSlider("BowChargeSec", {
        Text = "Bow Charge", Default = S.farm.bowChargeSec, Min = 0.45, Max = 1.50, Rounding = 2, Suffix = "s",
        Tooltip = "1.40s recommended for max charge damage",
        Callback = function(v) S.farm.bowChargeSec = v end,
    })
    gbFarmAction:AddToggle("BowLongShot", {
        Text = "Bow Long Shot (44+ st)", Default = S.farm.bowLongShot,
        Tooltip = "Kites at 44+ studs when using a bow for +15% Long Shot passive",
        Callback = function(v) S.farm.bowLongShot = v end,
    })
    gbFarmAction:AddToggle("BowHeadshot", {
        Text = "Bow Headshot (2.6x)", Default = S.farm.bowHeadshot,
        Tooltip = "Aims bow shots & Deadeye Shot at target Head for crit/headshot multiplier",
        Callback = function(v) S.farm.bowHeadshot = v end,
    })

    gbFarmAction:AddDivider()
    local tgInstaKill = gbFarmAction:AddToggle("AutoInstaKill", {
        Text = "Auto Insta Kill", Default = S.farm.instaKill,
        Tooltip = "Triggers on observed knock/stun recovery for current target",
        Callback = function(v)
            S.farm.instaKill = v
            if not v and type(ClientCtx.resetInstaKillRecovery) == "function" then ClientCtx.resetInstaKillRecovery() end
        end,
    })
    ClientCtx.Toggles.AutoInstaKill = tgInstaKill
    local depIK = gbFarmAction:AddDependencyBox()
    depIK:SetupDependencies({ { tgInstaKill, true } })
    depIK:AddSlider("InstaKillRange", {
        Text = "Range", Default = S.farm.instaKillRange, Min = 20, Max = 500, Rounding = 0, Suffix = " st",
        Callback = function(v) S.farm.instaKillRange = v end,
    })
    local lblInstaKillStatus = depIK:AddLabel("IK: Idle", true)

    -- ========================================================================
    -- 2. COMBAT -> PARRY
    -- ========================================================================
    local tabParry     = catCombat:AddTab("Parry", "shield", "Defense & timing")
    local gbParryCore  = tabParry:AddLeftGroupbox("Defense")
    local gbParryTune  = tabParry:AddRightGroupbox("Timing & Diagnostics")

    local tgParry = gbParryCore:AddToggle("ParryEnabled", {
        Text = "Auto Parry", Default = S.parry.enabled,
        Tooltip = "Automatically blocks, parries, or dodges incoming threats",
        Callback = function(v) S.parry.enabled = v end,
    })
    tgParry:AddKeyPicker("ParryKey", { Default = "None", Mode = "Toggle", Text = "Auto Parry", Callback = function(v) tgParry:SetValue(v) end })

    gbParryCore:AddDropdown("ParryMode", {
        Text = "Style", Default = S.parry.mode,
        Values = { "Block & Perfect", "Block Then Dodge", "Smart (Cue+Evade)", "Dodge Only" },
        Callback = function(v) S.parry.mode = v end,
    })
    gbParryCore:AddToggle("ParryVisualizer", {
        Text = "3D Hitbox Visualizer", Default = S.parry.visualizer,
        Tooltip = "Draws live attack hitboxes (Red = inside, Green = safe)",
        Callback = function(v)
            S.parry.visualizer = v
            if not v and PE and type(PE.clearHitboxViz) == "function" then PE.clearHitboxViz() end
        end,
    })
    bindFlags(gbParryCore, "ParryAssists", "Assists", S.parry, {
        { "Face attacker", "faceAttacker" },
        { "Hitbox check",  "hitboxCheck" },
        { "Auto clash",    "autoClash" },
        { "Auto QTE",      "autoQte" },
    })
    bindFlags(gbParryCore, "ParryTargets", "Defend Against", S.parry, {
        { "Mobs",    "ignoreMobs",    true },
        { "Players", "ignorePlayers", true },
    })
    local lblParryStats = gbParryCore:AddLabel("No defenses yet", true)

    gbParryTune:AddSlider("ParryRange", {
        Text = "Detect Range", Default = S.parry.range, Min = 12, Max = 65, Rounding = 0, Suffix = " st",
        Callback = function(v) S.parry.range = v end,
    })
    gbParryTune:AddSlider("ParryLeadMs", {
        Text = "Lead Time", Default = S.parry.leadMs, Min = 0, Max = 160, Rounding = 0, Suffix = " ms",
        Tooltip = "How early before impact to raise guard",
        Callback = function(v) S.parry.leadMs = v end,
    })
    gbParryTune:AddSlider("ParryHoldMs", {
        Text = "Guard Hold", Default = S.parry.holdMs, Min = 80, Max = 420, Rounding = 0, Suffix = " ms",
        Callback = function(v) S.parry.holdMs = v end,
    })
    gbParryTune:AddSlider("ParryHitboxPad", {
        Text = "Hitbox Padding", Default = S.parry.hitboxPadding, Min = 0, Max = 4, Rounding = 1, Suffix = " st",
        Callback = function(v) S.parry.hitboxPadding = v end,
    })
    gbParryTune:AddDivider()
    local tgRec = gbParryTune:AddToggle("ParryRecording", {
        Text = "Timing Recorder", Default = S.parry.recording,
        Tooltip = "Opt-in combat telemetry recorder (keep off for max FPS)",
        Callback = function(v) S.parry.recording = v end,
    })
    local depRec = gbParryTune:AddDependencyBox()
    depRec:SetupDependencies({ { tgRec, true } })
    bindFlags(depRec, "RecorderOptions", "Recorder", S.parry, {
        { "Learn from hits", "learnFromHits" },
        { "Show HUD",        "logHud" },
        { "Verbose logs",    "verboseLog" },
    })
    local lblRecorder = depRec:AddLabel("Recorder idle", true)
    depRec:AddButton({ Text = "Export JSON", Func = function()
        local ok = PE.saveLogsToFile()
        if type(setclipboard) == "function" then pcall(setclipboard, PE.exportLogsJSON()) end
        notify("Recording", ok and "Saved & copied to clipboard." or "Copied to clipboard.", 3)
    end })
    depRec:AddButton({ Text = "Clear / Reset", DoubleClick = true, Func = function()
        table.clear(PE.records); PE.recordSeq = 0; PE.resetCalibrations()
    end })

    -- ========================================================================
    -- 3. COMBAT -> LOCK-ON
    -- ========================================================================
    local tabLock    = catCombat:AddTab("Lock-On", "crosshair", "Aim & tracking")
    local gbLockCore = tabLock:AddLeftGroupbox("Targeting")
    local gbLockVis  = tabLock:AddRightGroupbox("Filters & Overlay")

    local tgLock = gbLockCore:AddToggle("LockEnabled", {
        Text = "Lock-On", Default = S.lockon.enabled,
        Tooltip = "Tracks selected enemy for camera, facing, and skill/bow aim",
        Callback = function(v)
            S.lockon.enabled = v
            if not v and ClientCtx.LockState then ClientCtx.LockState.target = nil end
        end,
    })
    ClientCtx.Toggles.LockEnabled = tgLock
    tgLock:AddKeyPicker("LockKey", { Default = "None", Mode = "Toggle", Text = "Lock-On", Callback = function() ClientCtx.toggleLockOnTarget() end })

    bindFlags(gbLockCore, "LockAssists", "Assists", S.lockon, {
        { "Camera lock",      "camLock" },
        { "Face target",      "faceTarget" },
        { "Skill aim",        "skillAim" },
        { "Velocity predict", "predict" },
    })
    gbLockCore:AddDropdown("LockPool",     { Text = "Targets",  Default = S.lockon.pool,     Values = { "Mobs & Players", "Mobs Only", "Players Only", "Bosses Only" }, Callback = function(v) S.lockon.pool = v end })
    gbLockCore:AddDropdown("LockPriority", { Text = "Priority", Default = S.lockon.priority, Values = { "Cursor", "Distance", "Lowest HP" }, Callback = function(v) S.lockon.priority = v end })
    gbLockCore:AddDropdown("LockAimPart",  { Text = "Aim Part", Default = S.lockon.aimPart,  Values = { "HumanoidRootPart", "Head", "Torso" }, Callback = function(v) S.lockon.aimPart = v end })
    local lblLockStatus = gbLockCore:AddLabel("Lock-On: Idle", true)

    gbLockVis:AddSlider("LockMaxDist",   { Text = "Max Range",  Default = S.lockon.maxDist,   Min = 40,   Max = 800, Rounding = 0, Suffix = " st", Callback = function(v) S.lockon.maxDist = v end })
    gbLockVis:AddSlider("LockFovRadius", { Text = "FOV Radius", Default = S.lockon.fovRadius, Min = 40,   Max = 600, Rounding = 0, Suffix = " px", Callback = function(v) S.lockon.fovRadius = v end })
    gbLockVis:AddSlider("LockSmooth",    { Text = "Smoothness", Default = S.lockon.smooth,    Min = 0.08, Max = 1.0, Rounding = 2, Tooltip = "Lower = smoother camera, 1.0 = instant snap", Callback = function(v) S.lockon.smooth = v end })
    gbLockVis:AddDivider()
    bindFlags(gbLockVis, "LockFilters", "Filters", S.lockon, {
        { "Line of sight",  "losCheck" },
        { "Ignore friends", "ignoreFriends" },
        { "Ignore guild",   "ignoreGuild" },
        { "Ignore party",   "ignoreParty" },
    })
    bindFlags(gbLockVis, "LockOverlays", "Overlay", S.lockon, {
        { "Highlight",  "showHighlight" },
        { "Reticle",    "showReticle" },
        { "Tracer",     "showTracer" },
        { "FOV circle", "showFov" },
        { "HP banner",  "showBanner" },
    })

    -- ========================================================================
    -- 4. WORLD -> QUESTS
    -- ========================================================================
    local tabQuests = catWorld:AddTab("Quests", "scroll", "Story, guild & stats")
    local gbStory   = tabQuests:AddLeftGroupbox("Auto Quest")
    local gbGuild   = tabQuests:AddRightGroupbox("Guild & Progression")

    local tgQuest = gbStory:AddToggle("AutoStoryQuest", {
        Text = "Auto Quest", Default = S.quests.autoStoryQuest,
        Tooltip = "Runs quest objectives, combat, and turn-ins automatically",
        Callback = function(v)
            S.quests.autoStoryQuest = v
            if v then ClientCtx.resetCombatMovement() end
            if not v and not S.farm.enabled then
                ClientCtx.cancelMove()
                ClientCtx.clearCombatHold()
            end
        end,
    })
    tgQuest:AddKeyPicker("QuestKey", { Default = "None", Mode = "Toggle", Text = "Auto Quest", Callback = function(v) tgQuest:SetValue(v) end })

    gbStory:AddDropdown("StoryMode", {
        Text = "Flow", Default = S.quests.storyMode,
        Values = { "Everything", "Story & Side Quests", "Tutorial Only", "Guild Hunts Only" },
        Callback = function(v) S.quests.storyMode = v end,
    })
    bindFlags(gbStory, "QuestSteps", "Automation", S.quests, {
        { "Auto accept",   "autoAcceptQuests" },
        { "Auto turn-in",  "autoTurnIn" },
        { "Quest spots",   "autoInteractSpots" },
        { "Mini events",   "autoMiniEvents" },
        { "Guild fallback","fallbackGuildLvl" },
    }, "Control which quest phases run automatically")
    local lblStoryStatus = gbStory:AddLabel("Quest: Idle", true)

    gbStory:AddDivider()
    local storyOpts = ClientCtx.getStoryQuestOptions()
    if #storyOpts == 0 then storyOpts = { "01. [Lv.1] SlimeI (SlimeI)" } end
    local selStoryOpt = storyOpts[1]
    gbStory:AddDropdown("SelectStoryQuest", {
        Text = "Manual Quest", Default = selStoryOpt, Values = storyOpts, Searchable = true,
        Callback = function(v) selStoryOpt = v end,
    })
    gbStory:AddButton({ Text = "Accept Selected", Func = function() task.spawn(ClientCtx.acceptSpecificStoryQuest, selStoryOpt) end })

    bindFlags(gbGuild, "GuildTasks", "Guild Board", S.quests, {
        { "Hunts",    "autoGuildBoard" },
        { "Bounties", "autoBossBounty" },
    })
    gbGuild:AddDropdown("PreferHuntType", {
        Text = "Hunt Filter", Default = S.quests.preferHuntType,
        Values = { "All Available", "Non-Boss Only", "Boss Only" },
        Callback = function(v) S.quests.preferHuntType = v end,
    })
    local huntOpts = type(ClientCtx.getGuildHuntOptions) == "function" and ClientCtx.getGuildHuntOptions() or { "Auto (Easiest)" }
    if #huntOpts == 0 then huntOpts = { "Auto (Easiest)" } end
    local ddHuntTarget = gbGuild:AddDropdown("PreferHuntTarget", {
        Text = "Hunt Target", Default = S.quests.preferHuntTarget or "Auto (Easiest)", Values = huntOpts, Searchable = true,
        Callback = function(v) S.quests.preferHuntTarget = v or "Auto (Easiest)" end,
    })
    ClientCtx.onGuildHuntOptions = function(newOpts)
        if ddHuntTarget and type(ddHuntTarget.SetValues) == "function" and type(newOpts) == "table" and #newOpts > 0 then
            ddHuntTarget:SetValues(newOpts)
        end
    end
    gbGuild:AddButton({ Text = "Refresh Hunts", Func = function()
        local fresh = type(ClientCtx.getGuildHuntOptions) == "function" and ClientCtx.getGuildHuntOptions() or { "Auto (Easiest)" }
        if #fresh > 0 and ddHuntTarget then ddHuntTarget:SetValues(fresh) end
    end })
    local lblQuestStatus = gbGuild:AddLabel("Guild: ? | Hunt: None", true)

    gbGuild:AddDivider()
    local tgStats = gbGuild:AddToggle("AutoStats", { Text = "Auto Stats", Default = S.prog.autoStats, Callback = function(v) S.prog.autoStats = v end })
    local depStats = gbGuild:AddDependencyBox()
    depStats:SetupDependencies({ { tgStats, true } })
    depStats:AddDropdown("StatPriority", { Text = "Build", Default = S.prog.statPriority, Values = { "Balanced", "Strength", "Stamina", "Intellect", "Agility", "Spirit" }, Callback = function(v) S.prog.statPriority = v end })
    depStats:AddSlider("StatReserve",    { Text = "Keep Unspent", Default = S.prog.statReserve, Min = 0, Max = 50, Rounding = 0, Suffix = " SP", Callback = function(v) S.prog.statReserve = v end })

    local tgHeal = gbGuild:AddToggle("AutoHealItem", { Text = "Auto Heal", Default = S.prog.autoHealItem, Callback = function(v) S.prog.autoHealItem = v end })
    local depHeal = gbGuild:AddDependencyBox()
    depHeal:SetupDependencies({ { tgHeal, true } })
    depHeal:AddSlider("HealItemPct", { Text = "Heal Below", Default = S.prog.healItemPct, Min = 15, Max = 90, Rounding = 0, Suffix = "% HP", Callback = function(v) S.prog.healItemPct = v end })

    -- ========================================================================
    -- 5. WORLD -> GATHER & FISH
    -- ========================================================================
    local function syncGatherToggle()
        S.gather.enabled = (S.gather.mineEnabled or S.gather.chopEnabled or S.gather.harvestEnabled) and true or false
        if not S.gather.enabled and not S.farm.enabled and not S.quests.autoStoryQuest then
            ClientCtx.cancelMove()
        end
    end

    local tabGather  = catWorld:AddTab("Gather & Fish", "pickaxe", "Resources & fishing")
    local gbGather   = tabGather:AddLeftGroupbox("Gathering")
    local gbGathFilt = tabGather:AddRightGroupbox("Filters & Fishing")

    gbGather:AddToggle("MineEnabled",    { Text = "Auto Mine",    Default = S.gather.mineEnabled,    Callback = function(v) S.gather.mineEnabled = v; syncGatherToggle() end })
    gbGather:AddToggle("ChopEnabled",    { Text = "Auto Chop",    Default = S.gather.chopEnabled,    Callback = function(v) S.gather.chopEnabled = v; syncGatherToggle() end })
    gbGather:AddToggle("HarvestEnabled", { Text = "Auto Harvest", Default = S.gather.harvestEnabled, Callback = function(v) S.gather.harvestEnabled = v; syncGatherToggle() end })
    bindFlags(gbGather, "HarvestTargets", "Harvest Items", S.gather, {
        { "Herbs",          "herbs" },
        { "Coin chests",    "coinChests" },
        { "Relics & drops", "relicsDrops" },
    })
    bindFlags(gbGather, "GatherTravel", "Travel", S.gather, {
        { "Smooth glide", "glideNodes" },
        { "Underground",  "stealthUnder" },
    })
    gbGather:AddSlider("GatherRange", {
        Text = "Scan Range", Default = S.gather.scanRange, Min = 200, Max = 3000, Rounding = 0, Suffix = " st",
        Callback = function(v) S.gather.scanRange = v end,
    })
    gbGather:AddButton({ Text = "Collect Ready Chests", Func = function() task.spawn(ClientCtx.collectAllReadyCoinChestsNow) end })
    local lblGatherStatus = gbGather:AddLabel("Gather: Idle | Nodes: 0 | Chests: 0", true)

    bindMulti(gbGathFilt, "MineOres",     "Ore Filter",  S.gather, "oreTargets",  { "Rock", "Copper Ore", "Iron Ore", "Silver Ore", "Mithril Ore", "Eldrite Ore" }, "Empty = all ores")
    bindMulti(gbGathFilt, "ChopTrees",    "Tree Filter", S.gather, "treeTargets", { "Oak", "Pine", "Elderwood", "Ancient" }, "Empty = all trees")
    bindMulti(gbGathFilt, "HarvestHerbs", "Herb Filter", S.gather, "herbTargets", { "Moss", "Cotton", "Vitalcap", "Honeycomb", "Pineroot", "Glowcap", "Emberthorn" }, "Empty = all herbs")
    gbGathFilt:AddDivider()
    gbGathFilt:AddToggle("AutoFish", { Text = "Auto Fish", Default = S.fish.enabled, Callback = function(v) S.fish.enabled = v end })
    gbGathFilt:AddDropdown("FishSpot", {
        Text = "Water Spot", Default = S.fish.locationMode,
        Values = { "Nearest Water", "Hearthvale Dock", "Cloud Sea", "Jade Lake" },
        Callback = function(v) S.fish.locationMode = v end,
    })
    local lblFishStats = gbGathFilt:AddLabel("Fish: Idle | Catches: 0", true)

    -- ========================================================================
    -- 6. WORLD -> TRAVEL & SERVER
    -- ========================================================================
    local tabTP     = catWorld:AddTab("Travel", "compass", "Destinations & server")
    local gbTpLeft  = tabTP:AddLeftGroupbox("Destinations")
    local gbSrv     = tabTP:AddRightGroupbox("Server & Codes")

    local destinations = { Zone = zoneNames, Landmark = {}, Boss = bossNameList, Service = {}, NPC = ClientCtx.getNPCList() }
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
    gbTpLeft:AddButton({ Text = "Travel Now", Func = function()
        if not travelDestination then return end
        task.spawn(travelKind == "NPC" and ClientCtx.teleportToNPC or ClientCtx.teleportToPlace, travelDestination)
    end })
    gbTpLeft:AddButton({ Text = "Refresh NPCs", Func = function()
        destinations.NPC = ClientCtx.getNPCList()
        if travelKind == "NPC" then
            ddDestination:SetValues(destinations.NPC)
            ddDestination:SetValue(destinations.NPC[1])
        end
        notify("NPCs", ("%d nearby"):format(#destinations.NPC), 2.5)
    end })

    gbSrv:AddButton({ Text = "Server Hop", Func = function() ClientCtx.hopServer() end })
    gbSrv:AddButton({ Text = "Rejoin",     Func = function() ClientCtx.rejoinServer() end })
    gbSrv:AddDivider()
    local customCode = "RELEASE"
    gbSrv:AddInput("CodeInput", { Text = "Promo Code", Default = "RELEASE", Placeholder = "Enter code...", Finished = false, Callback = function(v) customCode = v end })
    gbSrv:AddButton({ Text = "Redeem Code",       Func = function() ClientCtx.redeemCode(customCode) end })
    gbSrv:AddButton({ Text = "Redeem All Known",  Func = function() task.spawn(ClientCtx.redeemAllKnownCodes) end })

    -- ========================================================================
    -- 7. PLAYER -> MOVEMENT & SAFETY
    -- ========================================================================
    local tabPlayer = catPlayer:AddTab("Movement", "user", "Travel, flight & safety")
    local gbMove    = tabPlayer:AddLeftGroupbox("Movement & Transit")
    local gbSafety  = tabPlayer:AddRightGroupbox("Safety & Guards")

    gbMove:AddDropdown("MovementMode", {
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
    gbMove:AddDropdown("TravelStyle", {
        Text = "Travel Style", Default = S.ui.safeGlide and "Glide" or "Direct",
        Values = { "Glide", "Direct" },
        Callback = function(value) S.ui.safeGlide = value == "Glide" end,
    })
    gbMove:AddSlider("GlideSpeed", { Text = "Transit Speed", Default = S.ui.glideSpeed, Min = 45, Max = 380, Rounding = 0, Suffix = " st/s", Callback = function(v) S.ui.glideSpeed = v end })

    gbMove:AddDivider()
    bindFlags(gbMove, "MovementOverrides", "Stat Overrides", S.player, {
        { "Walk speed",  "wsEnabled" },
        { "Jump height", "jhEnabled" },
    })
    gbMove:AddSlider("WsVal", { Text = "Walk Speed",  Default = S.player.walkSpeed,  Min = 16, Max = 140, Rounding = 0, Callback = function(v) S.player.walkSpeed = v end })
    gbMove:AddSlider("JhVal", { Text = "Jump Height", Default = S.player.jumpHeight, Min = 7,  Max = 90,  Rounding = 0, Callback = function(v) S.player.jumpHeight = v end })

    local tgFly = gbMove:AddToggle("FlyEnabled", { Text = "Fly", Default = S.player.flyEnabled, Callback = function(v) S.player.flyEnabled = v end })
    tgFly:AddKeyPicker("FlyKey", { Default = "None", Mode = "Toggle", Text = "Fly", Callback = function(v) tgFly:SetValue(v) end })
    local depFly = gbMove:AddDependencyBox()
    depFly:SetupDependencies({ { tgFly, true } })
    depFly:AddSlider("FlySpeed", { Text = "Fly Speed", Default = S.player.flySpeed, Min = 20, Max = 320, Rounding = 0, Suffix = " st/s", Callback = function(v) S.player.flySpeed = v end })

    bindFlags(gbMove, "MovementExtras", "Extras", S.player, {
        { "Noclip",           "noclip" },
        { "Inf stamina",      "infStamina" },
        { "No dash cooldown", "noDashCd" },
        { "Instant prompts",  "instantPrompts" },
        { "Ctrl + click TP",  "clickTp" },
        { "Return on death",  "tpBackOnDeath" },
    })

    bindFlags(gbSafety, "PlayerProtection", "Protection", S.player, {
        { "No fall damage", "noFallDmg" },
        { "Anti-AFK",       "antiAfk" },
    })
    gbSafety:AddToggle("AcAlertGuard", {
        Text = "Pause on Server Alert", Default = S.guard.acAlertGuard,
        Tooltip = "Temporarily pauses automated loops if a server alert fires",
        Callback = function(v) S.guard.acAlertGuard = v end,
    })
    gbSafety:AddDivider()

    local tgPlrGuard = gbSafety:AddToggle("PlayerGuard", { Text = "Pause Near Players", Default = S.guard.playerGuard, Callback = function(v) S.guard.playerGuard = v end })
    local depPlrGuard = gbSafety:AddDependencyBox()
    depPlrGuard:SetupDependencies({ { tgPlrGuard, true } })
    depPlrGuard:AddSlider("GuardRange", { Text = "Pause Radius", Default = S.guard.guardRange, Min = 30, Max = 250, Rounding = 0, Suffix = " st", Callback = function(v) S.guard.guardRange = v end })

    local tgRetreat = gbSafety:AddToggle("NearbyRetreat", { Text = "Retreat Near Players", Default = S.guard.nearbyRetreat, Callback = function(v) S.guard.nearbyRetreat = v end })
    local depRetreat = gbSafety:AddDependencyBox()
    depRetreat:SetupDependencies({ { tgRetreat, true } })
    depRetreat:AddSlider("RetreatRange",  { Text = "Retreat Radius", Default = S.guard.retreatRange, Min = 20, Max = 200, Rounding = 0, Suffix = " st", Callback = function(v) S.guard.retreatRange = v end })
    depRetreat:AddDropdown("RetreatAct",  { Text = "Retreat To", Default = S.guard.retreatAction, Values = { "Sky Retreat", "Hearthvale Safe", "Server Hop" }, Callback = function(v) S.guard.retreatAction = v end })

    local tgStaff = gbSafety:AddToggle("StaffDetect", { Text = "Staff Alerts", Default = S.guard.staffDetect, Callback = function(v) S.guard.staffDetect = v end })
    local depStaff = gbSafety:AddDependencyBox()
    depStaff:SetupDependencies({ { tgStaff, true } })
    depStaff:AddDropdown("StaffAct", { Text = "On Staff Join", Default = S.guard.staffAction, Values = { "Notify", "Sky Hide", "Server Hop" }, Callback = function(v) S.guard.staffAction = v end })

    -- ========================================================================
    -- 8. PLAYER -> VISUALS
    -- ========================================================================
    local tabESP     = catPlayer:AddTab("Visuals", "eye", "Overlay & camera")
    local gbEspMain  = tabESP:AddLeftGroupbox("Entity Overlay")
    local gbEspWorld = tabESP:AddRightGroupbox("HUD & Camera")

    gbEspMain:AddToggle("EspEnabled", { Text = "Enable Overlay", Default = S.esp.enabled, Callback = function(v) S.esp.enabled = v end })
    bindFlags(gbEspMain, "EspTargets", "Show", S.esp, {
        { "Players",         "players" },
        { "Distant players", "farPlayers" },
        { "Mobs",            "mobs" },
        { "Bosses",          "bosses" },
        { "Chests",          "chests" },
        { "Resources",       "resources" },
        { "NPCs",            "npcs" },
    })
    bindFlags(gbEspMain, "EspDetails", "Details", S.esp, {
        { "Boxes",    "boxes" },
        { "Names",    "names" },
        { "Health",   "healthBar" },
        { "Distance", "distance" },
        { "Tracers",  "tracers" },
        { "Chams",    "chams" },
    })
    gbEspMain:AddSlider("EspMaxDist", { Text = "Max Range", Default = S.esp.maxDist, Min = 150, Max = 4000, Rounding = 0, Suffix = " st", Callback = function(v) S.esp.maxDist = v end })

    bindFlags(gbEspWorld, "WorldOverlays", "HUD", S.esp, {
        { "Spawn alerts", "bossNotifier" },
        { "Radar",        "radarHud" },
    })
    gbEspWorld:AddSlider("RadarRange", { Text = "Radar Range", Default = S.esp.radarRange, Min = 200, Max = 1500, Rounding = 0, Suffix = " st", Callback = function(v) S.esp.radarRange = v end })
    gbEspWorld:AddDivider()
    bindFlags(gbEspWorld, "CameraOptions", "Camera", S.vis, {
        { "Full bright",   "fullBright", false, function(v) ClientCtx.setFullBrightEnabled(v) end },
        { "No shake",      "noShake" },
        { "Custom FOV",    "fovEnabled" },
        { "Infinite zoom", "infZoom" },
    })
    gbEspWorld:AddSlider("FovVal", { Text = "Camera FOV", Default = S.vis.fov, Min = 45, Max = 120, Rounding = 0, Callback = function(v) S.vis.fov = v end })
    gbEspWorld:AddButton({ Text = "FPS Boost", Func = function() ClientCtx.runFPSBoost() end })

    -- ========================================================================
    -- 9. SETTINGS -> SETTINGS
    -- ========================================================================
    local tabCfg  = catSettings:AddTab("Settings", "settings", "Interface, webhook & profiles")
    local gbUiCfg = tabCfg:AddLeftGroupbox("Interface & Account")
    local gbHook  = tabCfg:AddRightGroupbox("Webhook")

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
    gbUiCfg:AddButton({ Text = "Unload", DoubleClick = true, Tooltip = "Double-click to cleanly restore hooks, GUIs & unload", Func = function() ClientCtx.Unload() end })
    gbUiCfg:AddDivider()
    local lblAccount = gbUiCfg:AddLabel("Level: ? | Class: ? | Weapon: None", true)
    local lblStats   = gbUiCfg:AddLabel("Race: ? | SP: 0 | Ping: 0ms", true)

    local tgHook = gbHook:AddToggle("WebhookEnabled", { Text = "Discord Webhook", Default = S.guard.webhookEnabled, Callback = function(v) S.guard.webhookEnabled = v end })
    local depHook = gbHook:AddDependencyBox()
    depHook:SetupDependencies({ { tgHook, true } })
    depHook:AddInput("WebhookUrl", { Text = "URL", Default = S.guard.webhookUrl, Placeholder = "https://discord.com/api/webhooks/...", Finished = true, Callback = function(v) S.guard.webhookUrl = v end })
    bindMulti(depHook, "WebhookEvents", "Events", S.guard, "webhookEvents", { "Staff", "Boss", "Death", "Drop" }, "Alerts sent to Discord")
    depHook:AddButton({ Text = "Test Webhook", Func = function()
        local prev = S.guard.webhookEnabled
        S.guard.webhookEnabled = true
        local ok = ClientCtx.sendWebhook("Fluffy · Test", "Eldforge webhook connection verified!", 65380)
        S.guard.webhookEnabled = prev
        notify("Webhook", ok and "Sent test embed!" or "Check Webhook URL & executor request()", 3)
    end })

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
        local pingMs = math.floor(getPingSec() * 1000)

        pcall(function()
            Window:ReportScriptHeartbeat(("Lv.%s · %s · %dfps"):format(lv, wUid, math.round(curFps)))
            Window:SetFooterRight(("Lv.%s · %dms · %dfps · v%s"):format(lv, pingMs, math.round(curFps), S.version))
        end)

        pcall(function()
            local cs = ClientCtx.Combat
            local targetTxt = cs and cs.currentTargetName or "Idle"
            local wCatTxt = (cs and cs.currentWeaponCat) and (" [" .. tostring(cs.currentWeaponCat) .. "]") or ""
            local guardTxt = (cs and cs.playerGuardPaused) and " [PAUSED: PLAYER]" or ""
            local movementTxt = (cs and cs.movement and cs.movement.blocked) and " [PAUSED: CORRECTION]" or ""
            lblFarmStatus:SetText(("Target: %s%s%s%s"):format(targetTxt, wCatTxt, guardTxt, movementTxt))
            if ClientCtx.InstaKill then lblInstaKillStatus:SetText("IK: " .. ClientCtx.InstaKill.status) end
            if cs and cs.movement and cs.movement.blocked then
                for _, id in ipairs({ "FarmEnabled", "AutoStoryQuest", "FastM1" }) do
                    local toggle = Library.Toggles and Library.Toggles[id]
                    if toggle and toggle.Value then toggle:SetValue(false) end
                end
            end

            lblRecorder:SetText(("%s | Events: %d | Sets: %d"):format(S.parry.recording and "Recording" or "Idle", #PE.records, PE.learnedCount))
            lblParryStats:SetText(("DB: %d · Blk %d (%d perf) · Ddg %d (%d perf)")
                :format(PE.verifiedDbCount or PE.catalogCount, PE.totalBlocks, PE.perfectBlocks, PE.totalDodges, PE.perfectDodges))

            local ls = ClientCtx.LockState
            if S.lockon.enabled and ls then
                if ls.target then
                    lblLockStatus:SetText(("Locked: %s · %dm (%d%% HP)"):format(tostring(ls.targetName or "?"), tonumber(ls.dist) or 0, tonumber(ls.hpPct) or 0))
                else
                    lblLockStatus:SetText("Lock-On: Scanning...")
                end
            else
                lblLockStatus:SetText("Lock-On: Idle")
            end

            local qs = ClientCtx.QuestsState
            if qs then
                lblStoryStatus:SetText(("Quest: %s (%s) · %d/%d"):format(qs.storyQuestName, qs.storyObjText, qs.storyDoneCount, qs.storyTotalCount))
                lblQuestStatus:SetText(("Rank %s (%d/%d) | Hunt: %s | Bounty: %s"):format(qs.guildRank, qs.guildDone, qs.guildTotal, qs.activeHuntText, qs.bountyText))
                lblGatherStatus:SetText(("Gather: %s | Nodes: %d | Chests: %d"):format(tostring(qs.gatherStatus or "Idle"), tonumber(qs.nodesGathered) or 0, tonumber(qs.chestsLooted) or 0))
            end

            local fs = ClientCtx.FishState
            if fs then
                lblFishStats:SetText(("Fish: %s | Catches: %d | Last: %s"):format(fs.status, fs.catches, fs.lastFishName))
            end

            local acctPrefix = S.ui.hideName and "Hidden" or tostring(LocalPlayer.DisplayName or LocalPlayer.Name or "Player")
            lblAccount:SetText(("%s | Lv.%s | %s | %s"):format(acctPrefix, lv, cls, wUid))
            lblStats:SetText(("Race: %s | SP: %s | %dms | %d FPS"):format(rc, sp, pingMs, math.round(curFps)))
        end)

        task.wait(0.6)
    end)

    notify("Fluffy", ("Eldforge v%s loaded! RightShift to toggle UI."):format(S.version), 4)
    end, debug.traceback)
    if not okUI then
        _G.__ClientUIErr = tostring(errUI)
        warn("[Eldforge UI Error] " .. tostring(errUI))
    end
end
