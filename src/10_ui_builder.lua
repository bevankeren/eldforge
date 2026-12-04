-- ============================================================================
-- FLUFFY — 10 UI BUILDER (SAVEMANAGER & STATUS)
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

    -- Track screen FPS smoothly for footer readout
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
    ClientCtx.Window = Window
    applyTheme(S.ui.theme)
    if type(ClientCtx.styleBrandLogoImages) == "function" then
        ClientCtx.styleBrandLogoImages(brandLogo)
    end
    if not brandLogo and ClientCtx.Branding then
        notify("Logo", "Logo failed to load: " .. tostring(ClientCtx.Branding.state), 5)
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

    -- Translate old toggle profiles into compact dropdowns. New-format values win.
    local legacyIds = {
        FarmOptions = { "FarmBossRoute" },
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

    -- Compact multi-selects. ClientUI expects an array for Default, a map for Value.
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
    -- TAB 1: ACTION LOOP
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
            if v then ClientCtx.resetCombatMovement() end
            if not v and not S.quests.autoStoryQuest then
                ClientCtx.cancelMove()
                ClientCtx.clearCombatHold()
            end
        end,
    })
    ClientCtx.Toggles.FarmEnabled = tgFarm

    local ddFarmMode = gbFarmMain:AddDropdown("FarmMode", {
        Text = "Target",
        Default = S.farm.mode,
        Values = { "Nearest Mob", "Specific Mob", "Selected Zone", "Bosses Only", "Guild Hunt / Bounty" },
        Tooltip = "Choose which enemies Auto Farm targets and patrols for",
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
        Tooltip = "Stand position relative to target (Grounded mode projects Above/Below to Behind)",
        Callback = function(v) S.farm.posMode = v end,
    })
    gbFarmMain:AddSlider("FarmDist", {
        Text = "Distance", Default = S.farm.dist, Min = 2, Max = 30, Rounding = 1, Suffix = " studs",
        Tooltip = "Standoff distance from target (overridden to 42+ studs when Bow Long Shot is active)",
        Callback = function(v) S.farm.dist = v end,
    })

    bindFlags(gbFarmMain, "FarmOptions", "Options", S.farm, {
        { "Boss route", "bossRoute" },
        { "Auto equip", "autoEquip" },
        { "Bow auto-aim", "bowAutoAim" },
    }, "Boss route cycles spawns; Auto equip holds your weapon; Bow auto-aim leads Bow/Staff/Gun shots")

    local lblFarmStatus = gbFarmMain:AddLabel("Idle", true)

    -- Combat Rotation Right Box
    bindFlags(gbFarmAction, "FarmActions", "Attacks", S.farm, { { "Primary", "autoAttack" }, { "Heavy", "autoHeavy" }, { "Skills", "autoSkills" }, { "Weapon art", "autoWeaponArt" }, { "Race skill", "autoRaceSkill" }, { "Spirit", "autoSpirit" } }, "Cooldown-aware combat rotation (skips on-CD skills, gates Weapon Art by Fury, cycles Spirit moves)")
    local tgFastM1 = gbFarmAction:AddToggle("FastM1", {
        Text = "Fast M1", Default = S.farm.fastM1,
        Tooltip = "Pulses melee/bow/staff attacks rapidly even manually",
        Callback = function(v)
            S.farm.fastM1 = v
            if v then ClientCtx.resetCombatMovement() end
        end,
    })
    tgFastM1:AddKeyPicker("FastM1Key", { Default = "None", Mode = "Toggle", Text = "Fast M1", NoUI = false, Callback = function(v) tgFastM1:SetValue(v) end })
    local tgInstaKill = gbFarmAction:AddToggle("AutoInstaKill", {
        Text = "Auto Insta Kill", Default = S.farm.instaKill,
        Tooltip = "Waits for an observed knock/stun then recovery. One selected target; early-rise timing. Already-zero HP is skipped; retries only if HP becomes positive again. No global NPC wipe; credit unverified.",
        Callback = function(v)
            S.farm.instaKill = v
            if not v and type(ClientCtx.resetInstaKillRecovery) == "function" then ClientCtx.resetInstaKillRecovery() end
        end,
    })
    ClientCtx.Toggles.AutoInstaKill = tgInstaKill
    gbFarmAction:AddSlider("InstaKillRange", {
        Text = "Insta kill range", Default = S.farm.instaKillRange, Min = 20, Max = 500, Rounding = 0, Suffix = " studs",
        Callback = function(v) S.farm.instaKillRange = v end,
    })
    local lblInstaKillStatus = gbFarmAction:AddLabel("IK: Off", true)
    gbFarmAction:AddButton({ Text = "Copy insta-kill log", Func = function()
        local report = ClientCtx.getInstaKillReport()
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
    -- TAB 2: TIMING & LOGS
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
        Values = { "Block & Perfect", "Block Then Dodge", "Smart (Cue+Evade)", "Dodge Only" },
        Tooltip = "Block & Perfect blocks parriables; Block Then Dodge falls back to Dash if guard busy/unblockable; Smart (Cue+Evade) evades heavy/guard-break cues",
        Callback = function(v) S.parry.mode = v end,
    })
    bindFlags(gbParryCore, "ParryAssists", "Assists", S.parry, { { "Face attacker", "faceAttacker" }, { "Hitbox check", "hitboxCheck" }, { "Auto clash", "autoClash" }, { "Auto QTE", "autoQte" } }, "Combat defense assists: auto-face, 3D hitbox filter, Power Clash mash, QTE solve")
    bindFlags(gbParryCore, "ParryTargets", "Targets", S.parry, { { "Mobs", "ignoreMobs", true }, { "Players", "ignorePlayers", true } }, "Select which attacker types trigger Auto Parry")
    local gbRecorder = tabParry:AddRightGroupbox("Recorder")
    gbRecorder:AddToggle("ParryRecording", {Text="Record", Default=S.parry.recording, Tooltip="Opt-in telemetry recorder for timing diagnostics (off by default for best FPS)", Callback=function(v) S.parry.recording=v end})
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
        Tooltip = "Locks camera, facing, and ranged/skill aim onto a selected enemy",
        Callback = function(v)
            S.lockon.enabled = v
            if not v and ClientCtx.LockState then ClientCtx.LockState.target = nil end
        end,
    })
    ClientCtx.Toggles.LockEnabled = tgLock
    tgLock:AddKeyPicker("LockKey", { Default = "None", Mode = "Toggle", Text = "Lock-On Toggle", Callback = function() ClientCtx.toggleLockOnTarget() end })

    bindFlags(gbLockCore, "LockAssists", "Assists", S.lockon, {
        { "Camera lock", "camLock" },
        { "Face target", "faceTarget" },
        { "Skill aim", "skillAim" },
        { "Velocity predict", "predict" },
    }, "Camera tracking (dt-smoothed), character facing, skill/bow aim redirect, and target velocity lead")
    gbLockCore:AddDropdown("LockPool",     { Text = "Targets", Default = S.lockon.pool, Values = { "Mobs & Players", "Mobs Only", "Players Only", "Bosses Only" }, Tooltip = "Filter which entities can be locked", Callback = function(v) S.lockon.pool = v end })
    gbLockCore:AddDropdown("LockPriority", { Text = "Priority", Default = S.lockon.priority, Values = { "Cursor", "Distance", "Lowest HP" }, Tooltip = "Target acquisition priority when locking on", Callback = function(v) S.lockon.priority = v end })
    gbLockCore:AddDropdown("LockAimPart",  { Text = "Aim part", Default = S.lockon.aimPart, Values = { "HumanoidRootPart", "Head", "Torso" }, Tooltip = "Body part aimed at by camera & projectiles", Callback = function(v) S.lockon.aimPart = v end })
    gbLockCore:AddSlider("LockMaxDist",    { Text = "Range", Default = S.lockon.maxDist, Min = 40, Max = 800, Rounding = 0, Suffix = " studs", Tooltip = "Maximum lock acquisition and hold distance", Callback = function(v) S.lockon.maxDist = v end })
    gbLockCore:AddSlider("LockFovRadius",  { Text = "FOV radius", Default = S.lockon.fovRadius, Min = 40, Max = 600, Rounding = 0, Suffix = " px", Tooltip = "Cursor cone radius in pixels (used when Priority = Cursor)", Callback = function(v) S.lockon.fovRadius = v end })
    local lblLockStatus = gbLockCore:AddLabel("Lock-On: Idle", true)

    bindFlags(gbLockVis, "LockFilters", "Filters", S.lockon, { { "Line of sight", "losCheck" }, { "Ignore friends", "ignoreFriends" }, { "Ignore guild", "ignoreGuild" }, { "Ignore party", "ignoreParty" } }, "Skip obstructed targets, Roblox friends, guild, or party/war teammates")
    bindFlags(gbLockVis, "LockOverlays", "Overlay", S.lockon, { { "Highlight", "showHighlight" }, { "Reticle", "showReticle" }, { "Tracer", "showTracer" }, { "FOV circle", "showFov" }, { "HP banner", "showBanner" } }, "Visual indicators for the currently locked target")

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
            if v then ClientCtx.resetCombatMovement() end
            if not v and not S.farm.enabled then
                ClientCtx.cancelMove()
                ClientCtx.clearCombatHold()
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

    local storyOpts = ClientCtx.getStoryQuestOptions()
    if #storyOpts == 0 then storyOpts = { "01. [Lv.1] SlimeI (SlimeI)" } end
    local selStoryOpt = storyOpts[1]
    gbStory:AddDropdown("SelectStoryQuest", {
        Text = "Quest", Default = selStoryOpt, Values = storyOpts, Searchable = true,
        Callback = function(v) selStoryOpt = v end,
    })
    gbStory:AddButton({ Text = "Accept quest", Func = function() task.spawn(ClientCtx.acceptSpecificStoryQuest, selStoryOpt) end })
    gbStory:AddButton({ Text = "Advance tutorial", Func = function() task.spawn(ClientCtx.completeTutorialStepNow) end })
    local lblStoryStatus = gbStory:AddLabel("Story: Idle | Done: 0/27", true)

    bindFlags(gbGuild, "GuildTasks", "Tasks", S.quests, { { "Hunts", "autoGuildBoard" }, { "Bounties", "autoBossBounty" } })
    gbGuild:AddDropdown("PreferHuntType",{ Text = "Hunts", Default = S.quests.preferHuntType, Values = { "All Available", "Non-Boss Only", "Boss Only" }, Callback = function(v) S.quests.preferHuntType = v end })
    local huntOpts = type(ClientCtx.getGuildHuntOptions) == "function" and ClientCtx.getGuildHuntOptions() or { "Auto (Easiest)" }
    if #huntOpts == 0 then huntOpts = { "Auto (Easiest)" } end
    local ddHuntTarget = gbGuild:AddDropdown("PreferHuntTarget", {
        Text = "Hunt quest", Default = S.quests.preferHuntTarget or "Auto (Easiest)", Values = huntOpts, Searchable = true,
        Callback = function(v) S.quests.preferHuntTarget = v or "Auto (Easiest)" end,
    })
    ClientCtx.onGuildHuntOptions = function(newOpts)
        if ddHuntTarget and type(ddHuntTarget.SetValues) == "function" and type(newOpts) == "table" and #newOpts > 0 then
            ddHuntTarget:SetValues(newOpts)
        end
    end
    gbGuild:AddButton({ Text = "Refresh hunts", Func = function()
        local fresh = type(ClientCtx.getGuildHuntOptions) == "function" and ClientCtx.getGuildHuntOptions() or { "Auto (Easiest)" }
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
            ClientCtx.cancelMove()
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
    gbHarvest:AddButton({ Text = "Collect ready chests", Func = function() task.spawn(ClientCtx.collectAllReadyCoinChestsNow) end })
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
    gbTpLeft:AddButton({ Text = "Travel", Func = function()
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
    gbTpRight:AddDropdown("TravelStyle", {
        Text = "Travel style", Default = S.ui.safeGlide and "Glide" or "Direct", Values = { "Glide", "Direct" },
        Callback = function(value) S.ui.safeGlide = value == "Glide" end,
    })
    gbTpRight:AddDropdown("MovementMode", {
        Text = "Movement engine", Default = S.ui.groundedMovement and "Grounded" or "Fast Physics", Values = { "Fast Physics", "Grounded" },
        Tooltip = "Fast Physics retains configured glide/fly speeds without position teleports. Grounded is optional walking, not a bypass.",
        Callback = function(value)
            ClientCtx.cancelMove()
            S.ui.groundedMovement = value == "Grounded"
            if ClientCtx.clearMovementOwners then ClientCtx.clearMovementOwners() end
            if ClientCtx.clearCombatHold then ClientCtx.clearCombatHold() end
            if ClientCtx.updateMovementCallbackGuard then ClientCtx.updateMovementCallbackGuard() end
        end,
    })
    gbTpRight:AddSlider("GlideSpeed", { Text = "Speed", Default = S.ui.glideSpeed, Min = 50, Max = 380, Rounding = 0, Suffix = " st/s", Callback = function(v) S.ui.glideSpeed = v end })

    -- ========================================================================
    -- TAB 7: OVERLAY & VISUALS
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
        { "Full bright", "fullBright", false, function(v) ClientCtx.setFullBrightEnabled(v) end },
        { "No shake", "noShake" }, { "Custom FOV", "fovEnabled" }, { "Infinite zoom", "infZoom" },
    })
    gbEspWorld:AddSlider("FovVal",     { Text = "FOV", Default = S.vis.fov, Min = 45, Max = 120, Rounding = 0, Callback = function(v) S.vis.fov = v end })
    gbEspWorld:AddButton({ Text = "FPS boost", Func = function() ClientCtx.runFPSBoost() end })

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

    gbSrv:AddButton({ Text = "Server hop", Func = function() ClientCtx.hopServer() end })
    gbSrv:AddButton({ Text = "Rejoin", Func = function() ClientCtx.rejoinServer() end })
    gbSrv:AddDivider()
    local customCode = "RELEASE"
    gbSrv:AddInput("CodeInput", { Text = "Code", Default = "RELEASE", Placeholder = "Enter code...", Finished = false, Callback = function(v) customCode = v end })
    gbSrv:AddButton({ Text = "Redeem code", Func = function() ClientCtx.redeemCode(customCode) end })
    gbSrv:AddButton({ Text = "Redeem known codes", Func = function() task.spawn(ClientCtx.redeemAllKnownCodes) end })

    gbHook:AddToggle("WebhookEnabled", { Text = "Webhook", Default = S.guard.webhookEnabled, Callback = function(v) S.guard.webhookEnabled = v end })
    gbHook:AddInput("WebhookUrl", { Text = "Webhook URL", Default = S.guard.webhookUrl, Placeholder = "https://discord.com/api/webhooks/...", Finished = true, Callback = function(v) S.guard.webhookUrl = v end })
    bindMulti(gbHook, "WebhookEvents", "Events", S.guard, "webhookEvents", { "Staff", "Boss", "Death", "Drop" }, "Choose alerts sent to Discord")
    gbHook:AddButton({ Text = "Test webhook", Func = function()
        local prev = S.guard.webhookEnabled
        S.guard.webhookEnabled = true
        local ok = ClientCtx.sendWebhook("Fluffy · Test", "Eldforge webhook connection verified!", 65380)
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
    gbUiCfg:AddButton({ Text = "Unload", DoubleClick = true, Tooltip = "Double-click to restore hooks, Lighting, GUIs & unload", Func = function() ClientCtx.Unload() end })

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
            SaveManager:SetFolder("Fluffy/Eldforge")
            SaveManager:BuildConfigSection(tabCfg)
            if not ClientCtx.SkipUIAutoload then SaveManager:LoadAutoloadConfig() end
        end)
    end
    applyHideName(S.ui.hideName)

    -- Always-on client guard policy; do not globally hold PlatformStand/noclip.
    local function enableAlwaysOnGuard()
        S.player.acReportGuard=true
        local toggle=Library.Toggles and Library.Toggles.AcReportGuard
        if toggle and type(toggle.SetValue)=="function" then toggle:SetValue(true) end
        if type(ClientCtx.ensureNamecallHook)=="function" then ClientCtx.ensureNamecallHook() end
    end
    -- END ALWAYS-ON GUARD POLICY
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
            local movementTxt = (cs and cs.movement and cs.movement.blocked) and " [PAUSED: POSITION CORRECTION]" or ""
            lblFarmStatus:SetText(("Target: %s%s%s%s"):format(targetTxt, wCatTxt, guardTxt, movementTxt))
            if ClientCtx.InstaKill then lblInstaKillStatus:SetText("IK: " .. ClientCtx.InstaKill.status) end
            if cs and cs.movement and cs.movement.blocked then
                for _, id in ipairs({ "FarmEnabled", "AutoStoryQuest", "FastM1" }) do
                    local toggle = Library.Toggles and Library.Toggles[id]
                    if toggle and toggle.Value then toggle:SetValue(false) end
                end
            end

            lblRecorder:SetText(("%s | Events: %d | Timing sets: %d"):format(S.parry.recording and "Recording" or "Idle", #PE.records, PE.learnedCount))
            lblParryStats:SetText(("DB: %d verified · Blk %d (%d perf) · Ddg %d (%d perf)")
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
                lblStoryStatus:SetText(("Quest: %s (%s) · %d/%d · Tutorial %s")
                    :format(qs.storyQuestName, qs.storyObjText, qs.storyDoneCount, qs.storyTotalCount, qs.tutorialStep))
                lblQuestStatus:SetText(("Rank %s (%d/%d) | Hunt: %s | Bounty: %s")
                    :format(qs.guildRank, qs.guildDone, qs.guildTotal, qs.activeHuntText, qs.bountyText))
                lblGatherStatus:SetText(("Gather: %s | Nodes: %d | Chests: %d")
                    :format(tostring(qs.gatherStatus or "Idle"), tonumber(qs.nodesGathered) or 0, tonumber(qs.chestsLooted) or 0))
            end

            local fs = ClientCtx.FishState
            if fs then
                lblFishStats:SetText(("Status: %s | Catches: %d | Last: %s"):format(fs.status, fs.catches, fs.lastFishName))
            end

            local acctPrefix = S.ui.hideName and "Hidden" or tostring(LocalPlayer.DisplayName or LocalPlayer.Name or "Player")
            lblAccount:SetText(("%s | Lv.%s | %s | %s"):format(acctPrefix, lv, cls, wUid))
            lblStats:SetText(("Race: %s | Unspent SP: %s | Ping: %dms | FPS: %d"):format(rc, sp, pingMs, math.round(curFps)))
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
