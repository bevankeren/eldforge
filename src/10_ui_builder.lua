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
