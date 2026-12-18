-- ============================================================================
-- FLUFFY — 10 UI BUILDER (OBSIDIAN-PLATINUM MODULES & LEGACY CONFIG COMPATIBILITY)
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
    local ThemeManager= ClientCtx.ThemeManager
    local S           = ClientCtx.S
    local ELD         = ClientCtx.ELD
    local PE          = ClientCtx.PE
    local isAliveEpoch= ClientCtx.isAliveEpoch
    local spawnLoop   = ClientCtx.spawnLoop
    local getPingSec  = ClientCtx.getPingSec
    local getStatVal  = ClientCtx.getStatVal
    local getEquippedToolInfo = ClientCtx.getEquippedToolInfo
    local notify      = ClientCtx.notify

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
        IconSize               = brandLogo and UDim2.fromOffset(22, 22) or nil,
        Version                = isFreeEdition and "Eldforge Free" or "Eldforge",
        TabLayout              = "Top",
        IconRail               = true,
        ExpandIconRail         = true,
        ModuleAccents          = true,
        ShowProfile            = true,
        Username               = true,
        AdaptiveColumns        = true,
        ScriptStatus           = true,
        ScriptHeartbeatTimeout = 12,
        GlobalSearch           = true,
        Badge                  = editionBadge,
        Footer                 = "",
        FooterLeft             = isFreeEdition and "Fluffy · Eldforge Free" or "Fluffy · Eldforge",
        FooterRight            = editionBadge,
        Size                   = UDim2.fromOffset(900, 520),
        SideTabsWidth          = 180,
        Center                 = true,
        AutoShow               = true,
        AlwaysOnTop            = true,
        CornerRadius           = 10,
        ToggleButtonIcon       = "layout-grid",
        Resizable              = true,
        NotifySide             = S.ui.notifySide or "Right",
        ToggleKeybind          = Enum.KeyCode.RightShift,
        Animations             = {
            ToggleWindow = false,
            TabSwitch    = false,
            Groupbox     = false,
            Dropdown     = true,
            KeyPicker    = false,
            ScriptPulse  = true,
        },
    })
    ClientCtx.Window = Window
    Window:SetProfile({ Name = LocalPlayer.DisplayName, Game = "Eldforge" })
    if not brandLogo and type(ClientCtx.resolveBrandLogo) == "function" then
        task.spawn(function()
            local fetched = ClientCtx.resolveBrandLogo(true)
            if fetched and isAliveEpoch() and type(ClientCtx.mountHeaderBrandLogo) == "function" then
                pcall(ClientCtx.mountHeaderBrandLogo, fetched)
            end
        end)
    end

    if Library.ScreenGui then
        pcall(function() Library.ScreenGui:SetAttribute("FluffyOwner", "Eldforge") end)
    end
    if Library.OverlayScreenGui then
        pcall(function() Library.OverlayScreenGui:SetAttribute("FluffyOwner", "Eldforge") end)
    end
    Window:SetScriptStatus("Idle", "Eldforge")

    local origNameLabels = {}
    local function applyHideName(on)
        S.ui.hideName = on and true or false
        Window:SetUsername(S.ui.hideName and "Hidden" or LocalPlayer.Name)
        Window:SetProfile({ Name = S.ui.hideName and "Hidden" or LocalPlayer.DisplayName, Game = "Eldforge" })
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
        MovementPerks     = { "InfStam", "NoDashCd", "InstPrompt" },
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
                    for _, lbl in ipairs({ "Inf stamina", "No dash cooldown", "Instant prompts" }) do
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
            Searchable = #values > 6, MaxVisibleDropdownItems = 6,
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

    local function bindMulti(box, id, text, tbl, key, keysOrder, tooltip, onChange)
        local entries = {}
        for _, keyName in ipairs(keysOrder) do
            table.insert(entries, { keyName, keyName, false, function(on)
                if type(tbl[key]) ~= "table" then tbl[key] = {} end
                tbl[key][keyName] = on or nil
                if type(onChange) == "function" then onChange(keyName, on) end
            end })
        end
        return bindFlags(box, id, text, tbl[key], entries, tooltip)
    end

    -- Shared option lists
    local zoneNames = {}
    for _, z in ipairs(ELD.ZONES) do table.insert(zoneNames, z.name) end
    local bossNameList = {}
    for _, b in ipairs(ELD.BOSSES) do table.insert(bossNameList, b.name) end

    -- Flagship IconRail modules; section tabs remain available in both Top and Side layouts.
    local catCombat   = Window:AddTab({ Name = "Combat", Icon = "swords", Description = isFreeEdition and "Auto Farm Mob & Auto Parry (Free)" or "Combat controls & telemetry" })
    local catWorld    = Window:AddTab({ Name = "World", Icon = "globe", Description = isFreeEdition and "Guild Hunts (<= Promo 2), Auto Chop & Auto Fish" or "Quests, gathering & travel" })
    local catXmas     = (not isFreeEdition) and Window:AddTab({ Name = "Christmas", Icon = "snowflake", Description = "Snow Rift, Krampus & Xmas Event" }) or nil
    local catPlayer   = (not isFreeEdition) and Window:AddTab({ Name = "Player", Icon = "user", Description = "Character, safety & visuals" }) or nil
    local catSettings = Window:AddTab({ Name = "Settings", Icon = "settings", Description = "Interface, themes & saved profiles" })

    -- ========================================================================
    -- 1. COMBAT -> FARM
    -- ========================================================================
    do
        local tab    = catCombat:AddSubTab("Farm", "sword", "Targets, positioning & rotation")
        local gbLeft = tab:AddGroupbox({ Side = "Left", Name = "Target & Position", IconName = "crosshair", Description = "Target selection & positioning" })
        local gbRight= tab:AddGroupbox({ Side = "Right", Name = "Attack & Bow", IconName = "flame", Description = "Rotation, equipped skills & bow controls" })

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
            end,
        })
        ClientCtx.Toggles.FarmEnabled = tgFarm
        tgFarm:AddKeyPicker("FarmKey", { Default = "None", Mode = "Toggle", Text = "Auto Farm", SyncToggleState = true })

        local farmModes = isFreeEdition
            and { "Nearest Mob", "Specific Mob", "Selected Zone", "Guild Hunt / Bounty" }
            or  { "Nearest Mob", "Festive Mobs (Xmas)", "Specific Mob", "Selected Zone", "Bosses Only", "Guild Hunt / Bounty" }
        if isFreeEdition and (S.farm.mode == "Bosses Only" or S.farm.mode == "Festive Mobs (Xmas)") then
            S.farm.mode = "Nearest Mob"
        end
        local ddFarmMode = gbLeft:AddDropdown("FarmMode", {
            Text = "Target Mode", Default = S.farm.mode,
            Values = farmModes,
            Callback = function(v) S.farm.mode = v end,
        })

        local depSpecific = gbLeft:AddDependencyBox()
        depSpecific:SetupDependencies({ { ddFarmMode, "Specific Mob" } })
        depSpecific:AddDropdown("FarmSpecificMob", { Searchable = true, MaxVisibleDropdownItems = 6,
            Text = "Mob", Default = S.farm.specificMob, Values = ELD.MOB_NAMES,
            Callback = function(v) S.farm.specificMob = v end,
        })

        local depZone = gbLeft:AddDependencyBox()
        depZone:SetupDependencies({ { ddFarmMode, "Selected Zone" } })
        depZone:AddDropdown("FarmSelectedZone", { Searchable = true, MaxVisibleDropdownItems = 6,
            Text = "Zone", Default = S.farm.selectedZone, Values = zoneNames,
            Callback = function(v) S.farm.selectedZone = v end,
        })

        if not isFreeEdition then
        local depBoss = gbLeft:AddDependencyBox()
        depBoss:SetupDependencies({ { ddFarmMode, "Bosses Only" } })
        bindMulti(depBoss, "FarmBossTargets", "Boss Filter", S.farm, "bossTargets", bossNameList, "Pick which bosses to farm (leave empty for all bosses). Priority 1-4 bosses are always included.", function()
            if type(ClientCtx.resetBossRotation) == "function" then ClientCtx.resetBossRotation() end
        end)
        depBoss:AddDropdown("FarmBossOrder", {
            Text = "Boss Order", Default = S.farm.bossOrder or "Priority",
            Values = { "Priority", "Rotation", "Nearest" },
            Tooltip = "Priority: always chase Priority 1 -> 4 first, then other selected bosses | Rotation: cycle Priority 1 -> 4 -> rest in order after each kill or empty spawn | Nearest: closest selected boss",
            Callback = function(v)
                S.farm.bossOrder = v or "Priority"
                if type(ClientCtx.resetBossRotation) == "function" then ClientCtx.resetBossRotation() end
            end,
        })
        local bossPrioVals = { "None" }
        for _, bn in ipairs(bossNameList) do table.insert(bossPrioVals, bn) end
        for idx = 1, 4 do
            local key = "bossPrio" .. tostring(idx)
            depBoss:AddDropdown("FarmBossPrio" .. tostring(idx), { Searchable = true, MaxVisibleDropdownItems = 6,
                Text = "Boss Priority " .. tostring(idx), Default = S.farm[key] or "None", Values = bossPrioVals,
                Tooltip = "Sets top priority (in Priority mode) or cycle order (in Rotation mode)",
                Callback = function(v)
                    S.farm[key] = v or "None"
                    if type(ClientCtx.resetBossRotation) == "function" then ClientCtx.resetBossRotation() end
                end,
            })
        end
        local tgBossHop = depBoss:AddToggle("FarmBossAutoHop", {
            Text = "Auto Hop on Boss Kill", Default = S.farm.bossAutoHop,
            Tooltip = "Hops to a fresh server after killing your selected boss(es). Enable Auto Re-Execute + Auto Pick Slot (Player tab) and Config Autoload (Settings tab) for hands-free looping.",
            Callback = function(v)
                S.farm.bossAutoHop = v
                if type(ClientCtx.resetBossRotation) == "function" then ClientCtx.resetBossRotation() end
            end,
        })
        local depBossHop = depBoss:AddDependencyBox()
        depBossHop:SetupDependencies({ { tgBossHop, true } })
        depBossHop:AddToggle("FarmBossAutoHopEmpty", {
            Text = "Hop if Boss Not Spawned", Default = S.farm.bossAutoHopEmpty ~= false,
            Tooltip = "Also hop to a fresh server if your selected boss(es) are already dead when you arrive.",
            Callback = function(v) S.farm.bossAutoHopEmpty = v end,
        })
        depBossHop:AddSlider("FarmBossAutoHopDelay", {
            Text = "Loot Delay Before Hop", Default = S.farm.bossAutoHopDelay or 2.5, Min = 0.5, Max = 8.0, Rounding = 1, Suffix = " s",
            Tooltip = "Seconds to wait after boss dies before hopping so drops can be collected.",
            Callback = function(v) S.farm.bossAutoHopDelay = v end,
        })
        end

        gbLeft:AddDropdown("FarmPosMode", {
            Text = "Position", Default = (S.farm.posMode == "Above") and "Below" or S.farm.posMode,
            Values = { "Behind", "Kiting", "Below", "Stand Front" },
            Tooltip = "Below hovers safely under the mob; Behind/Stand Front stay close; Kiting holds ranged standoff with LOS",
            Callback = function(v)
                local norm = (v == "Above") and "Below" or v
                S.farm.posMode = norm
            end,
        })
        gbLeft:AddSlider("FarmDist", {
            Text = "Distance", Default = S.farm.dist, Min = 2, Max = 45, Rounding = 1, Suffix = " st",
            Tooltip = "Standoff distance (Kiting enforces >= 16 st for bows; Long Shot uses 44+ st)",
            Callback = function(v) S.farm.dist = v end,
        })
        gbLeft:AddToggle("FarmAirborneHold", {
            Text = "Boss Airborne / Far Hold", Default = S.farm.airborneHold ~= false,
            Tooltip = "Pauses attacks & skills when a boss is flying (e.g. Magma Dragon) or out of reach, staying safely underground following it until it lands",
            Callback = function(v) S.farm.airborneHold = v end,
        })
        gbLeft:AddToggle("FarmWaitForSpawn", {
            Text = "Wait For Spawn (Hold Spot)", Default = S.farm.waitForSpawn == true,
            Tooltip = "Stays stationary without patrolling or attacking when target mob/boss has not spawned yet; auto-glides and farms once it spawns",
            Callback = function(v) S.farm.waitForSpawn = v end,
        })
        if isFreeEdition then
            bindFlags(gbLeft, "FarmOptions", "Farm Rules", S.farm, {
                { "Auto equip",          "autoEquip" },
                { "Auto unleash spider", "autoSpiderUnleash" },
            }, "Keep weapon equipped and auto break free from spider webs")
            gbLeft:AddLabel("Bosses Only, Boss Auto Hop & Festive Xmas — Premium Only", true)
        else
            bindFlags(gbLeft, "FarmOptions", "Farm Rules", S.farm, {
                { "Prioritize Xmas mobs", "prioritizeXmasMobs" },
                { "Boss route",           "bossRoute" },
                { "Auto equip",           "autoEquip" },
                { "Auto unleash spider",  "autoSpiderUnleash" },
            }, "Prioritize festive Xmas mobs (falls back to regular mobs), cycle boss spawns, keep weapon equipped, and auto break free from spider webs")
        end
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
        tgFastM1:AddKeyPicker("FastM1Key", { Default = "None", Mode = "Toggle", Text = "Fast M1", SyncToggleState = true })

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
        local ddSkillFilter = depSkillRot:AddDropdown("SkillFilter", { Searchable = true, MaxVisibleDropdownItems = 6,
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
            ddPrios[idx] = depSkillRot:AddDropdown("SkillPrio" .. tostring(idx), { Searchable = true, MaxVisibleDropdownItems = 6,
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
        if not isFreeEdition then
            do
                local tgRaceForm = gbRight:AddToggle("AutoRaceForm", {
                    Text = "Auto Race Form (V2 / V3)", Default = S.farm.autoRaceForm,
                    Tooltip = "Auto-pops Half Form (V2) on cooldown while fighting mobs to level Mastery 1->5; optionally evolves into Full Form (V3) and fires its Ult",
                    Callback = function(v) S.farm.autoRaceForm = v end,
                })
                ClientCtx.Toggles.AutoRaceForm = tgRaceForm
                tgRaceForm:AddKeyPicker("RaceFormKey", { Default = "None", Mode = "Toggle", Text = "Auto Race Form", SyncToggleState = true })
                local depRaceForm = gbRight:AddDependencyBox()
                depRaceForm:SetupDependencies({ { tgRaceForm, true } })
                depRaceForm:AddDropdown("RaceFormMode", {
                    Text = "Form Mode", Default = S.farm.raceFormMode or "Half Form (V2)",
                    Values = { "Half Form (V2)", "Smart (V3 + V2)", "Full Form (V3)" },
                    Tooltip = "Half Form (V2): level V2 Mastery (90s cycle) | Smart: pop V3 when blood is full, V2 on cooldown | Full Form (V3): V3 only",
                    Callback = function(v) S.farm.raceFormMode = v or "Half Form (V2)" end,
                })
                depRaceForm:AddToggle("RaceFormCombatOnly", {
                    Text = "Only in Combat", Default = S.farm.raceFormCombatOnly ~= false,
                    Tooltip = "Only activates Race Form when a live mob is in combat range so the transform timer isn't wasted while traveling",
                    Callback = function(v) S.farm.raceFormCombatOnly = v end,
                })
                depRaceForm:AddToggle("RaceFormStopAtM5", {
                    Text = "Stop at Mastery 5", Default = S.farm.raceFormStopAtM5 == true,
                    Tooltip = "Stops auto-transforming once Half Form Mastery hits level 5 (MAX)",
                    Callback = function(v) S.farm.raceFormStopAtM5 = v end,
                })
                depRaceForm:AddToggle("AutoFullFormUlt", {
                    Text = "Auto V3 Ult", Default = S.farm.autoFullFormUlt ~= false,
                    Tooltip = "Automatically casts Full Form (V3) Ultimate when transformed in combat",
                    Callback = function(v) S.farm.autoFullFormUlt = v end,
                })
            end
            ui.lblRaceFormStatus = gbRight:AddLabel("Race Form: Checking...", true)
        else
            S.farm.autoRaceForm = false
            gbRight:AddLabel("Auto Race Form (V2 / V3) — Premium Only", true)
        end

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
            depIK:AddSlider("InstaKillThreshold", {
                Text = "HP Threshold", Default = S.farm.instaKillThreshold, Min = 5, Max = 100, Rounding = 0, Suffix = "%",
                Tooltip = "Only procs once target HP is at or below this % (<=99% ensures damage credit for XP/drops)",
                Callback = function(v) S.farm.instaKillThreshold = v end,
            })
            ui.lblInstaKillStatus = depIK:AddLabel("IK: Idle", true)
        else
            S.farm.instaKill = false
            S.farm.instaKillVis = false
            gbRight:AddLabel("Auto Insta Kill — Premium Only", true)
        end
    end

    -- ========================================================================
    -- 2. COMBAT -> PARRY (AVAILABLE IN FREE & PREMIUM)
    -- ========================================================================
    do
        local tab    = catCombat:AddSubTab("Parry", "shield", "Auto parry, hitboxes & timing")
        local gbLeft = tab:AddGroupbox({ Side = "Left", Name = "Defense", IconName = "shield-check", Description = "Defensive assists & visualization" })
        local gbRight= tab:AddGroupbox({ Side = "Right", Name = "Timing & Recorder", IconName = "timer", Description = "Fine timing & event recording" })

        local tgParry = gbLeft:AddToggle("ParryEnabled", {
            Text = "Auto Parry", Default = S.parry.enabled,
            Tooltip = "Automatically parries, blocks, or dodges mob, boss, skill, and projectile threats",
            Callback = function(v) S.parry.enabled = v end,
        })
        ClientCtx.Toggles.ParryEnabled = tgParry
        tgParry:AddKeyPicker("ParryKey", { Default = "None", Mode = "Toggle", Text = "Auto Parry", SyncToggleState = true })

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
        end }):AddButton({ Text = "Clear / Reset", DoubleClick = true, Risky = true, Func = function()
            table.clear(PE.records); PE.recordSeq = 0; PE.resetCalibrations()
            notify("Parry Recorder", "Cleared recorded timings and calibrations.", 2.5)
        end })
    end

    -- ========================================================================
    -- 3. COMBAT -> AIM (PREMIUM ONLY)
    -- ========================================================================
    if not isFreeEdition then
    do
        local tab    = catCombat:AddSubTab("Aim", "crosshair", "Silent aim & camera lock")
        local gbLeft = tab:AddGroupbox({ Side = "Left", Name = "Aim Modes", IconName = "target", Description = "Targeting modes & camera assistance" })
        local gbRight= tab:AddGroupbox({ Side = "Right", Name = "Range, Filters & Overlay", IconName = "scan-line", Description = "Range limits, filters & indicators" })

        local tgSilent = gbLeft:AddToggle("SilentAimEnabled", {
            Text = "Silent Aim", Default = S.lockon.silentAim,
            Tooltip = "Redirects Bow shots & skills to the target inside FOV without moving your camera",
            Callback = function(v)
                S.lockon.silentAim = v
                if not v and not S.lockon.enabled and ClientCtx.LockState then ClientCtx.LockState.target = nil end
            end,
        })
        ClientCtx.Toggles.SilentAimEnabled = tgSilent
        tgSilent:AddKeyPicker("SilentAimKey", { Default = "None", Mode = "Toggle", Text = "Silent Aim", SyncToggleState = true })

        local tgLock = gbLeft:AddToggle("LockEnabled", {
            Text = "Camera Lock-On", Default = S.lockon.enabled,
            Tooltip = "Smoothly locks camera, facing, and skill/bow aim onto a selected target",
            Callback = function(v)
                if type(ClientCtx.setLockOnEnabled) == "function" then
                    ClientCtx.setLockOnEnabled(v)
                else
                    S.lockon.enabled = v
                    if not v and not S.lockon.silentAim and ClientCtx.LockState then ClientCtx.LockState.target = nil end
                end
            end,
        })
        ClientCtx.Toggles.LockEnabled = tgLock
        tgLock:AddKeyPicker("LockKey", { Default = "None", Mode = "Toggle", Text = "Lock-On", SyncToggleState = true })

        local depLockSmooth = gbLeft:AddDependencyBox()
        depLockSmooth:SetupDependencies({ { tgLock, true } })
        depLockSmooth:AddSlider("LockSmooth", {
            Text = "Camera Smoothness", Default = S.lockon.smooth, Min = 0.08, Max = 1.0, Rounding = 2,
            FormatDisplayValue = function(_, v) return ("%d%%"):format(math.round((tonumber(v) or 0) * 100)) end,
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
    end

    -- ========================================================================
    -- 4. WORLD -> QUESTS
    -- ========================================================================
    do
        local tab    = catWorld:AddSubTab("Quests", "scroll", isFreeEdition and "Guild Hunts (Free: up to 2nd Promotion)" or "Story, side quests & guild board")
        local gbLeft = tab:AddGroupbox({ Side = "Left", Name = "Story & Side Quests", IconName = "scroll-text", Description = isFreeEdition and "Premium Only" or "Story progression & side quests" })
        local gbRight= tab:AddGroupbox({ Side = "Right", Name = isFreeEdition and "Guild Board (Free)" or "Guild Board & Bounties", IconName = "clipboard-list", Description = isFreeEdition and "Guild hunts up to 2nd Promotion (Rank E -> D)" or "Guild hunts, promotion & bounties" })

        if isFreeEdition then
            gbLeft:AddLabel("Auto Story Quest & Side Quests — Premium Only", true)
            gbLeft:AddLabel("Free Edition includes Auto Guild Hunts up to 2nd Promotion (Rank F -> E -> D). Rank D+ (Scorpion / Viperstone & above) requires Premium.", true)
        else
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
            end,
        })
        ClientCtx.Toggles.AutoStoryQuest = tgQuest
        tgQuest:AddKeyPicker("QuestKey", { Default = "None", Mode = "Toggle", Text = "Auto Quest", SyncToggleState = true })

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
        gbLeft:AddDropdown("SelectStoryQuest", { Searchable = true, MaxVisibleDropdownItems = 6,
            Text = "Manual Quest", Default = selStoryOpt, Values = storyOpts,
            Callback = function(v) selStoryOpt = v end,
        })
        gbLeft:AddButton({ Text = "Accept Selected", Func = function() task.spawn(ClientCtx.acceptSpecificStoryQuest, selStoryOpt) end })
        end

        local tgGuildHunts = gbRight:AddToggle("AutoGuildBoard", {
            Text = "Auto Guild Hunts", Default = S.quests.autoGuildBoard,
            Tooltip = isFreeEdition and "Free Edition: Rank F -> E (up to 2nd Promotion). Auto-disables at Rank D+ (Scorpion / Viperstone)." or "Automatically accepts and tracks guild board hunts & promotion trials",
            Callback = function(v)
                S.quests.autoGuildBoard = v
                if v and isFreeEdition and type(ClientCtx.checkFreeGuildHuntLimit) == "function" and ClientCtx.checkFreeGuildHuntLimit() then
                    return
                end
                if v and type(ClientCtx.resetCombatMovement) == "function" then
                    ClientCtx.resetCombatMovement()
                end
                if not v and not S.farm.enabled and not S.quests.autoStoryQuest then
                    ClientCtx.cancelMove()
                    ClientCtx.clearCombatHold()
                end
            end,
        })
        ClientCtx.Toggles.AutoGuildBoard = tgGuildHunts

        local tgAutoPromo = gbRight:AddToggle("AutoAcceptPromo", {
            Text = "Auto Promotion Trial", Default = S.quests.autoAcceptPromo,
            Tooltip = "Accept and prioritize Guild Rank Promotion Trials (turn OFF to skip promo and farm regular hunts)",
            Callback = function(v) S.quests.autoAcceptPromo = v end,
        })
        ClientCtx.Toggles.AutoAcceptPromo = tgAutoPromo

        local tgAutoSpawn = gbRight:AddToggle("AutoSetSpawn", {
            Text = "Auto Nearest Spawn", Default = S.quests.autoSetSpawn ~= false,
            Tooltip = "Auto-binds Hearthvale or Elderbough spawn point to whichever village is closest to your active quest/hunt",
            Callback = function(v) S.quests.autoSetSpawn = v end,
        })
        ClientCtx.Toggles.AutoSetSpawn = tgAutoSpawn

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
        local ddHuntTarget = depGuild:AddDropdown("PreferHuntTarget", { Searchable = true, MaxVisibleDropdownItems = 6,
            Text = "Hunt Target", Default = S.quests.preferHuntTarget or "Auto (Easiest)", Values = huntOpts,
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

        if isFreeEdition then
            gbRight:AddLabel("Free Limit: up to 2nd Promotion (Rank E -> D). Rank D+ / Scorpion is Premium Only.", true)
            gbRight:AddLabel("Auto Boss Bounty — Premium Only", true)
        else
        local tgBounty = gbRight:AddToggle("AutoBossBounty", {
            Text = "Auto Boss Bounty", Default = S.quests.autoBossBounty,
            Tooltip = "Automatically accepts, hunts, and claims Boss Bounties",
            Callback = function(v)
                S.quests.autoBossBounty = v
                if v and type(ClientCtx.resetCombatMovement) == "function" then
                    ClientCtx.resetCombatMovement()
                end
                if not v and not S.farm.enabled and not S.quests.autoStoryQuest then
                    ClientCtx.cancelMove()
                    ClientCtx.clearCombatHold()
                end
            end,
        })
        ClientCtx.Toggles.AutoBossBounty = tgBounty
        end
        ui.lblQuestStatus = gbRight:AddLabel("Guild: ? | Hunt: None", true)
    end

    -- ========================================================================
    -- 5. WORLD -> GATHER & FISH
    -- ========================================================================
    do
        local function syncGatherToggle()
            S.gather.enabled = (S.gather.mineEnabled or S.gather.chopEnabled or S.gather.harvestEnabled or S.gather.autoUpgradeTools) and true or false
            if S.gather.enabled and type(ClientCtx.resetCombatMovement) == "function" then
                ClientCtx.resetCombatMovement()
            end
            if not S.gather.enabled and not S.farm.enabled and not S.quests.autoStoryQuest then
                ClientCtx.cancelMove()
            end
        end

        local tab    = catWorld:AddSubTab("Gather & Fish", "pickaxe", isFreeEdition and "Auto Chop & Auto Fish (Free)" or "Mining, kaitun, woodcutting, herbs & fishing")
        local gbLeft = tab:AddGroupbox({ Side = "Left", Name = isFreeEdition and "Woodcutting (Auto Chop)" or "Gathering", IconName = "gem", Description = isFreeEdition and "Tree chopping (Mine, Harvest & Tool Upgrade are Premium Only)" or "Resources, mining & woodcutting" })
        local gbKaitun = (not isFreeEdition) and tab:AddGroupbox({ Side = "Right", Name = "Kaitun Mining", IconName = "sparkles", Description = "1-click fresh alt -> Lv 30 Mithril Pickaxe -> Stealth Mine" }) or nil
        local gbRight= tab:AddGroupbox({ Side = "Right", Name = "Fishing", IconName = "fish", Description = isFreeEdition and "Auto Fish (Free)" or "Fishing options & crafting access" })

        if not isFreeEdition and gbKaitun then
        local tgKaitun = gbKaitun:AddToggle("KaitunMiningEnabled", {
            Text = "Enable Kaitun Mining", Default = S.kaitun.enabled,
            Tooltip = "Auto onboard (Oath/Sword) -> skip tutorial -> Lv 30 InstaKill Guild Hunt + Promo + Gear -> Mithril Pickaxe -> Stealth Glimmerdeep Mine",
            Callback = function(v)
                S.kaitun.enabled = v
                if v and type(ClientCtx.resetCombatMovement) == "function" then
                    ClientCtx.resetCombatMovement()
                end
            end,
        })
        ClientCtx.Toggles.KaitunMiningEnabled = tgKaitun
        ui.lblKaitunStatus = gbKaitun:AddLabel("Kaitun: Idle | Off", true)
        gbKaitun:AddDropdown("KaitunMineArea", {
            Text = "Lv 30 Mining Area", Default = S.kaitun.mineArea,
            Values = { "Glimmerdeep Cavern", "Glimmerdeep + Gloomfen", "All Areas", "Silvervein Mine", "Gloomfen North" },
            Callback = function(v) S.kaitun.mineArea = v end,
        })
        bindMulti(gbKaitun, "KaitunTargetOres", "Target Ores (Lv 30+)", S.kaitun, "targetOres", { "Mithril Ore", "Eldrite Ore", "Silver Ore", "Iron Ore", "Copper Ore" }, "Default: Mithril + Eldrite")
        gbKaitun:AddDropdown("KaitunFaction", {
            Text = "Default Faction", Default = S.kaitun.defaultFaction,
            Values = { "Oath", "Outlaw" },
            Callback = function(v) S.kaitun.defaultFaction = v end,
        })
        gbKaitun:AddToggle("KaitunStealth", {
            Text = "Underground Stealth Transit", Default = S.kaitun.stealthUnderground,
            Tooltip = "Travel and wait for respawn underneath terrain so players cannot see you flying",
            Callback = function(v) S.kaitun.stealthUnderground = v end,
        })
        local tgKaitunHop = gbKaitun:AddToggle("KaitunProxHop", {
            Text = "Mining Proximity Auto Hop", Default = S.kaitun.proxHopEnabled,
            Tooltip = "Hop to another low-pop server when another player gets close while mining",
            Callback = function(v) S.kaitun.proxHopEnabled = v end,
        })
        local depKaitunHop = gbKaitun:AddDependencyBox()
        depKaitunHop:SetupDependencies({ { tgKaitunHop, true } })
        depKaitunHop:AddSlider("KaitunProxRange", {
            Text = "Hop Range", Default = S.kaitun.proxHopRange, Min = 50, Max = 100, Rounding = 0, Suffix = " st",
            Callback = function(v) S.kaitun.proxHopRange = v end,
        })
        depKaitunHop:AddToggle("KaitunIgnoreFriends", {
            Text = "Ignore Friends", Default = S.kaitun.proxHopIgnoreFriends,
            Tooltip = "Do not hop if the nearby player is on your Friends list (safe for friended alts)",
            Callback = function(v) S.kaitun.proxHopIgnoreFriends = v end,
        })
        gbKaitun:AddToggle("KaitunGearLv15", {
            Text = "Upgrade Gear at Lv 15", Default = S.kaitun.gearUpgradeLv15,
            Callback = function(v) S.kaitun.gearUpgradeLv15 = v end,
        })
        gbKaitun:AddToggle("KaitunGearLv30", {
            Text = "Upgrade Gear at Lv 30", Default = S.kaitun.gearUpgradeLv30,
            Callback = function(v) S.kaitun.gearUpgradeLv30 = v end,
        })
        gbKaitun:AddToggle("KaitunAutoEquip", {
            Text = "Auto-Equip Dropped Gear", Default = S.kaitun.autoEquipDrops,
            Callback = function(v) S.kaitun.autoEquipDrops = v end,
        })
        end

        if not isFreeEdition then
        local tgMine = gbLeft:AddToggle("MineEnabled", {
            Text = "Auto Mine", Default = S.gather.mineEnabled,
            Callback = function(v)
                S.gather.mineEnabled = v
                if v and S.gather.mineArea == "Current Area" and typeof(S.gather.mineAnchorPos) ~= "Vector3" and type(ClientCtx.setMineAnchorFromCurrent) == "function" then
                    ClientCtx.setMineAnchorFromCurrent()
                end
                syncGatherToggle()
            end,
        })
        ClientCtx.Toggles.MineEnabled = tgMine
        local depMine = gbLeft:AddDependencyBox()
        depMine:SetupDependencies({ { tgMine, true } })
        bindMulti(depMine, "MineOres", "Ore Filter", S.gather, "oreTargets", { "Rock", "Copper Ore", "Iron Ore", "Silver Ore", "Mithril Ore", "Eldrite Ore" }, "Empty = all ores")
        local ddMineArea = depMine:AddDropdown("MineArea", {
            Text = "Mining Area", Default = S.gather.mineArea,
            Values = { "All Areas", "Current Area", "Glimmerdeep Cavern", "Glimmerdeep + Gloomfen", "Silvervein Mine", "Goblin Warrens", "Hearthvale East", "Gloomfen North", "Fangwood Ridge", "Hearthvale" },
            Tooltip = "Lock mining to one area (or Glimmerdeep + Gloomfen rotation) instead of flying cross-map",
            Callback = function(v)
                S.gather.mineArea = v
                if v == "Current Area" and type(ClientCtx.setMineAnchorFromCurrent) == "function" then
                    local p = ClientCtx.setMineAnchorFromCurrent()
                    if p then
                        notify("Auto Mine", ("Locked anchor at (%.0f, %.0f, %.0f)"):format(p.X, p.Y, p.Z), 2.5)
                    end
                end
            end,
        })
        depMine:AddSlider("MineAreaRadius", {
            Text = "Area Radius", Default = S.gather.mineAreaRadius, Min = 80, Max = 800, Rounding = 0, Suffix = " st",
            Tooltip = "Max radius from the selected mining area center or locked anchor",
            Callback = function(v) S.gather.mineAreaRadius = v end,
        })
        depMine:AddToggle("StealthUndergroundMine", {
            Text = "Stealth Underground Transit", Default = S.gather.stealthUnderground,
            Tooltip = "Drop beneath terrain before gliding to the next ore node (clamped safely above void)",
            Callback = function(v) S.gather.stealthUnderground = v end,
        })
        depMine:AddButton({
            Text = "Lock Current Pos as Anchor",
            Func = function()
                if type(ClientCtx.setMineAnchorFromCurrent) == "function" then
                    local p = ClientCtx.setMineAnchorFromCurrent()
                    if p then
                        S.gather.mineArea = "Current Area"
                        pcall(function() ddMineArea:SetValue("Current Area") end)
                        notify("Auto Mine", ("Mining anchor set: (%.0f, %.0f, %.0f) | Radius: %dst"):format(p.X, p.Y, p.Z, tonumber(S.gather.mineAreaRadius) or 220), 3)
                    else
                        notify("Auto Mine", "Character not found — cannot lock anchor.", 2.5)
                    end
                end
            end,
        })
        end

        local tgChop = gbLeft:AddToggle("ChopEnabled", {
            Text = "Auto Chop", Default = S.gather.chopEnabled,
            Callback = function(v) S.gather.chopEnabled = v; syncGatherToggle() end,
        })
        ClientCtx.Toggles.ChopEnabled = tgChop
        local depChop = gbLeft:AddDependencyBox()
        depChop:SetupDependencies({ { tgChop, true } })
        bindMulti(depChop, "ChopTrees", "Tree Filter", S.gather, "treeTargets", { "Oak", "Pine", "Elderwood", "Ancient" }, "Empty = all trees")

        if isFreeEdition then
            gbLeft:AddLabel("Auto Mine, Auto Harvest, Tool Upgrade & Kaitun Mining — Premium Only", true)
        else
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
        local tgUpgradeTools = gbLeft:AddToggle("AutoUpgradeTools", {
            Text = "Auto Upgrade Tools", Default = S.gather.autoUpgradeTools,
            Tooltip = "1-click: gathers ores/logs, smelts bars, crafts & equips the highest Pickaxe/Axe usable for your level",
            Callback = function(v)
                S.gather.autoUpgradeTools = v
                syncGatherToggle()
            end,
        })
        ClientCtx.Toggles.AutoUpgradeTools = tgUpgradeTools
        local depUpgradeTools = gbLeft:AddDependencyBox()
        depUpgradeTools:SetupDependencies({ { tgUpgradeTools, true } })
        depUpgradeTools:AddDropdown("UpgradeToolScope", {
            Text = "Upgrade Target", Default = S.gather.upgradeToolScope,
            Values = { "Both (Pickaxe + Axe)", "Pickaxe Only", "Axe Only" },
            Tooltip = "Choose whether to upgrade both Pickaxe and Axe, or only one",
            Callback = function(v) S.gather.upgradeToolScope = v end,
        })
        ui.lblToolUpgrade = gbLeft:AddLabel("Tools: Pick T0 · Axe T0 | Idle", true)
        end

        gbLeft:AddDivider()
        gbLeft:AddSlider("GatherRange", {
            Text = "Scan Range", Default = S.gather.scanRange, Min = 200, Max = 3000, Rounding = 0, Suffix = " st",
            Callback = function(v) S.gather.scanRange = v end,
        })
        if not isFreeEdition then
            gbLeft:AddButton({ Text = "Collect Ready Chests", Func = function() task.spawn(ClientCtx.collectAllReadyCoinChestsNow) end })
        end
        ui.lblGatherStatus = gbLeft:AddLabel("Gather: Idle | Nodes: 0 | Chests: 0", true)

        local tgFish = gbRight:AddToggle("AutoFish", {
            Text = "Auto Fish", Default = S.fish.enabled,
            Tooltip = "Equips rod, casts, and auto-reels catches at the selected water spot",
            Callback = function(v) S.fish.enabled = v end,
        })
        ClientCtx.Toggles.AutoFish = tgFish
        tgFish:AddKeyPicker("FishKey", { Default = "None", Mode = "Toggle", Text = "Auto Fish", SyncToggleState = true })
        local depFish = gbRight:AddDependencyBox()
        depFish:SetupDependencies({ { tgFish, true } })
        depFish:AddDropdown("FishSpot", {
            Text = "Water Spot", Default = S.fish.locationMode,
            Values = { "Nearest Water", "Hearthvale Dock", "Cloud Sea", "Jade Lake" },
            Callback = function(v) S.fish.locationMode = v end,
        })
        ui.lblFishStats = gbRight:AddLabel("Fish: Idle | Catches: 0", true)
        if not isFreeEdition then
        gbRight:AddDivider()
        gbRight:AddButton({
            Text = "Open Craft HUD (Remote)",
            Tooltip = "Toggle native Crafting UI from anywhere to view recipes & materials",
            Func = function() ClientCtx.openCraftHud() end,
        }):AddButton({
            Text = "Open Smelt HUD (Remote)",
            Tooltip = "Toggle native Smelting UI from anywhere (view ores/bars; smelting requires furnace range)",
            Func = function() ClientCtx.openSmeltHud() end,
        })
        end
    end

    -- ========================================================================
    -- 6. WORLD -> TRAVEL (PREMIUM ONLY)
    -- ========================================================================
    if not isFreeEdition then
    do
        local tab    = catWorld:AddSubTab("Travel", "compass", "Safe travel, servers & codes")
        local gbLeft = tab:AddGroupbox({ Side = "Left", Name = "Safe Travel", IconName = "map-pin", Description = "Destinations via safe glide transit" })
        local gbRight= tab:AddGroupbox({ Side = "Right", Name = "Server & Codes", IconName = "server", Description = "Server actions & reward codes" })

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
        ddDestination = gbLeft:AddDropdown("TravelDestination", { Searchable = true, MaxVisibleDropdownItems = 6,
            Text = "Destination", Default = travelDestination, Values = destinations.Zone,
            Callback = function(value) travelDestination = value end,
        })
        gbLeft:AddButton({ Text = "Travel Now", Func = function()
            if not travelDestination then
                notify("Safe Travel", "Select a destination first.", 2.5)
                return
            end
            notify("Safe Travel", "Gliding to " .. tostring(travelDestination) .. "...", 2)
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

        gbRight:AddButton({ Text = "Server Hop", Func = function() ClientCtx.hopServer() end }):AddButton({ Text = "Rejoin",     Func = function() ClientCtx.rejoinServer() end })
        gbRight:AddDivider()
        local tgAutoRec = gbRight:AddToggle("AutoReconnect", {
            Text = "Auto Reconnect", Default = S.session.autoReconnect,
            Tooltip = "Automatically rejoins after a kick or disconnect prompt",
            Callback = function(v) S.session.autoReconnect = v end,
        })
        ClientCtx.Toggles.AutoReconnect = tgAutoRec
        local depAutoRec = gbRight:AddDependencyBox()
        depAutoRec:SetupDependencies({ { tgAutoRec, true } })
        depAutoRec:AddDropdown("ReconnectMode", {
            Text = "Reconnect Target", Default = S.session.reconnectMode,
            Values = { "Same Server", "Public Server" },
            Tooltip = "Same Server falls back to Public Server if full or rejected",
            Callback = function(v) S.session.reconnectMode = v end,
        })
        depAutoRec:AddSlider("ReconnectDelay", {
            Text = "Reconnect Delay", Default = S.session.reconnectDelay, Min = 1, Max = 30, Rounding = 0, Suffix = "s",
            Callback = function(v) S.session.reconnectDelay = v end,
        })
        depAutoRec:AddToggle("AutoReexec", {
            Text = "Auto Re-execute Hub", Default = S.session.autoReexec,
            Tooltip = "Queues Fluffy via queue_on_teleport (enable Config Autoload to resume farming)",
            Callback = function(v) S.session.autoReexec = v end,
        })

        local tgAutoSlot = gbRight:AddToggle("AutoPickSlot", {
            Text = "Auto Pick Slot", Default = S.session.autoPickSlot,
            Tooltip = "Automatically selects your save slot and deploys when joining",
            Callback = function(v)
                S.session.autoPickSlot = v
                if v and type(ClientCtx.tryAutoPickSlot) == "function" and not ClientCtx.isCharacterDeployed() then
                    task.spawn(ClientCtx.tryAutoPickSlot, false)
                end
            end,
        })
        ClientCtx.Toggles.AutoPickSlot = tgAutoSlot
        local depAutoSlot = gbRight:AddDependencyBox()
        depAutoSlot:SetupDependencies({ { tgAutoSlot, true } })
        depAutoSlot:AddDropdown("SlotChoice", {
            Text = "Character Slot", Default = S.session.slotChoice,
            Values = { "slot_1", "slot_2", "slot_3", "slot_4", "slot_5", "Last Used" },
            Callback = function(v) S.session.slotChoice = v end,
        })
        depAutoSlot:AddToggle("AutoDeploy", {
            Text = "Auto Deploy", Default = S.session.autoDeploy,
            Tooltip = "Automatically clicks Deploy after selecting the slot",
            Callback = function(v) S.session.autoDeploy = v end,
        })
        depAutoSlot:AddButton({
            Text = "Pick & Deploy Now",
            Func = function()
                if type(ClientCtx.tryAutoPickSlot) == "function" then
                    task.spawn(function()
                        local ok, status = ClientCtx.tryAutoPickSlot(true)
                        notify("Auto Slot", ok and ("Done (" .. tostring(status) .. ")") or ("Skipped/Failed: " .. tostring(status)), 3)
                    end)
                end
            end,
        })

        local tgAutoFaction = gbRight:AddToggle("AutoPickFaction", {
            Text = "Auto Pick Faction", Default = S.session.autoPickFaction,
            Tooltip = "Automatically chooses your Faction (Oath or Outlaw) when the Choose Your Side screen appears on join",
            Callback = function(v)
                S.session.autoPickFaction = v
                if v and type(ClientCtx.tryAutoPickFaction) == "function" then
                    task.spawn(ClientCtx.tryAutoPickFaction, false)
                end
            end,
        })
        ClientCtx.Toggles.AutoPickFaction = tgAutoFaction
        local depAutoFaction = gbRight:AddDependencyBox()
        depAutoFaction:SetupDependencies({ { tgAutoFaction, true } })
        depAutoFaction:AddDropdown("FactionChoice", {
            Text = "Faction", Default = S.session.factionChoice or "Oath",
            Values = { "Oath", "Outlaw" },
            Callback = function(v) S.session.factionChoice = v or "Oath" end,
        })
        depAutoFaction:AddButton({
            Text = "Pick Faction Now",
            Func = function()
                if type(ClientCtx.tryAutoPickFaction) == "function" then
                    task.spawn(function()
                        local ok, status = ClientCtx.tryAutoPickFaction(true)
                        notify("Auto Faction", ok and ("Done (" .. tostring(status) .. ")") or ("Skipped/Failed: " .. tostring(status)), 3)
                    end)
                end
            end,
        })
        gbRight:AddDivider()
        local customCode = "RELEASE"
        gbRight:AddInput("CodeInput", { Text = "Promo Code", Default = "RELEASE", Placeholder = "Enter code...", Finished = false, Callback = function(v) customCode = v end })
        gbRight:AddButton({ Text = "Redeem Code",      Func = function() ClientCtx.redeemCode(customCode) end }):AddButton({ Text = "Redeem All Known", Func = function() task.spawn(ClientCtx.redeemAllKnownCodes) end })
    end
    end

    -- ========================================================================
    -- 7-9B. PLAYER (CHARACTER / SAFETY / VISUALS) & CHRISTMAS (PREMIUM ONLY)
    -- ========================================================================
    if not isFreeEdition then
    do
        local tab    = catPlayer:AddSubTab("Character", "user", "Movement, progression & survival")
        local gbLeft = tab:AddGroupbox({ Side = "Left", Name = "Movement & Transit", IconName = "footprints", Description = "Safe glide transit & movement" })
        local gbRight= tab:AddGroupbox({ Side = "Right", Name = "Survival & Progression", IconName = "heart", Description = "Healing, stats & recovery" })

        local GLIDE_PRESETS = {
            ["Legit (26 st/s)"]    = 26,
            ["Balanced (52 st/s)"] = 52,
            ["Max Safe (65 st/s)"] = 65,
        }
        local function presetForSpeed(spd)
            local s = math.floor((tonumber(spd) or 65) + 0.5)
            if s == 26 then return "Legit (26 st/s)" end
            if s == 52 then return "Balanced (52 st/s)" end
            if s == 65 then return "Max Safe (65 st/s)" end
            return "Custom"
        end
        local syncingGlideUi = false
        local ddGlidePreset, slGlideSpeed
        ddGlidePreset = gbLeft:AddDropdown("TransitPreset", {
            Text = "Glide Preset", Default = presetForSpeed(S.ui.glideSpeed),
            Values = { "Max Safe (65 st/s)", "Balanced (52 st/s)", "Legit (26 st/s)", "Custom" },
            Tooltip = "Verified 0-rubberband ceiling is 65 st/s (80+ st/s triggers server rubberband/Error 267)",
            Callback = function(value)
                if syncingGlideUi then return end
                local spd = GLIDE_PRESETS[value]
                if spd then
                    S.ui.safeGlide = true
                    S.ui.groundedMovement = false
                    S.ui.glideSpeed = spd
                    if slGlideSpeed and type(slGlideSpeed.SetValue) == "function" then
                        syncingGlideUi = true
                        slGlideSpeed:SetValue(spd)
                        syncingGlideUi = false
                    end
                end
            end,
        })
        slGlideSpeed = gbLeft:AddSlider("GlideSpeed", {
            Text = "Safe Glide Speed", Default = math.clamp(tonumber(S.ui.glideSpeed) or 65, 26, 65),
            Min = 26, Max = 65, Rounding = 0, Suffix = " st/s",
            Tooltip = "Verified 0-rubberband band: 26-65 st/s. Instant TP disabled.",
            Callback = function(v)
                local clamped = math.clamp(tonumber(v) or 65, 26, 65)
                S.ui.safeGlide = true
                S.ui.groundedMovement = false
                S.ui.glideSpeed = clamped
                if type(ClientCtx.resetTransitSpeedCap) == "function" then ClientCtx.resetTransitSpeedCap() end
                if not syncingGlideUi and ddGlidePreset and type(ddGlidePreset.SetValue) == "function" then
                    local want = presetForSpeed(clamped)
                    if ddGlidePreset.Value ~= want then
                        syncingGlideUi = true
                        ddGlidePreset:SetValue(want)
                        syncingGlideUi = false
                    end
                end
            end,
        })

        gbLeft:AddDivider()
        local tgFly = gbLeft:AddToggle("FlyEnabled", {
            Text = "Fly", Default = S.player.flyEnabled,
            Callback = function(v) S.player.flyEnabled = v end,
        })
        ClientCtx.Toggles.FlyEnabled = tgFly
        tgFly:AddKeyPicker("FlyKey", { Default = "None", Mode = "Toggle", Text = "Fly", SyncToggleState = true })
        local depFly = gbLeft:AddDependencyBox()
        depFly:SetupDependencies({ { tgFly, true } })
        depFly:AddSlider("FlySpeed", { Text = "Fly Speed", Default = math.clamp(tonumber(S.player.flySpeed) or 52, 20, 65), Min = 20, Max = 65, Rounding = 0, Suffix = " st/s", Callback = function(v) S.player.flySpeed = math.clamp(tonumber(v) or 52, 20, 65) end })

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
            Text = "Noclip", Default = S.player.noclip, Risky = true,
            Callback = function(v) S.player.noclip = v end,
        })
        tgNoclip:AddKeyPicker("NoclipKey", { Default = "None", Mode = "Toggle", Text = "Noclip", SyncToggleState = true })

        bindFlags(gbLeft, "MovementPerks", "Perks", S.player, {
            { "Inf stamina",      "infStamina" },
            { "No dash cooldown", "noDashCd" },
            { "Instant prompts",  "instantPrompts" },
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
        depStats:AddDropdown("StatPriority", { Searchable = true, MaxVisibleDropdownItems = 6, Text = "Build", Default = S.prog.statPriority, Values = { "Balanced", "Strength", "Stamina", "Intellect", "Agility", "Spirit" }, Callback = function(v) S.prog.statPriority = v end })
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
            Tooltip = "Safely glides back to your last death position right after respawning",
            Callback = function(v) S.player.tpBackOnDeath = v end,
        })
        gbRight:AddToggle("StealthTransit", {
            Text = "Stealth Underground Transit", Default = S.player.stealthTransit,
            Tooltip = "Travels underneath terrain between mobs, bosses, and nodes so other players cannot see you flying (clamped safely above void)",
            Callback = function(v) S.player.stealthTransit = v end,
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
        local tab    = catPlayer:AddSubTab("Safety", "shield-alert", "Guards, anti-staff & webhooks")
        local gbLeft = tab:AddGroupbox({ Side = "Left", Name = "Guards & Detection", IconName = "radar", Description = "Client guards & detection" })
        local gbRight= tab:AddGroupbox({ Side = "Right", Name = "Discord Webhook", IconName = "message-square", Description = "Webhook delivery preferences" })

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
        depRetreat:AddDropdown("RetreatAct", { Text = "Retreat To", Default = S.guard.retreatAction, Values = { "Sky Retreat", "Hearthvale Safe", "Hide Underground", "Server Hop" }, Callback = function(v) S.guard.retreatAction = v end })

        local tgAutoHide = gbLeft:AddToggle("AutoHideUnderground", {
            Text = "Auto Hide Underground", Default = S.guard.autoHideUnderground == true,
            Tooltip = "Automatically ducks underground wherever you are (farming or idle) when a player approaches, waits until they leave, then returns & resumes",
            Callback = function(v)
                S.guard.autoHideUnderground = v
                if not v and type(ClientCtx.stopAutoHideUnderground) == "function" then
                    task.spawn(ClientCtx.stopAutoHideUnderground, false)
                end
            end,
        })
        local depAutoHide = gbLeft:AddDependencyBox()
        depAutoHide:SetupDependencies({ { tgAutoHide, true } })
        depAutoHide:AddSlider("AutoHideRange", { Text = "Hide Radius", Default = S.guard.hideRange or 65, Min = 25, Max = 200, Rounding = 0, Suffix = " st", Callback = function(v) S.guard.hideRange = v end })
        depAutoHide:AddSlider("AutoHideDepth", { Text = "Hide Depth", Default = S.guard.hideDepth or 14, Min = 8, Max = 26, Rounding = 0, Suffix = " st", Callback = function(v) S.guard.hideDepth = v end })
        depAutoHide:AddSlider("AutoHideClearDelay", { Text = "Resume Delay", Default = S.guard.hideClearDelay or 2.5, Min = 0.5, Max = 15.0, Rounding = 1, Suffix = " s", Callback = function(v) S.guard.hideClearDelay = v end })
        ui.lblAutoHideStatus = depAutoHide:AddLabel("Hide: Idle", true)

        local tgStaff = gbLeft:AddToggle("StaffDetect", {
            Text = "Staff Alerts", Default = S.guard.staffDetect,
            Callback = function(v) S.guard.staffDetect = v end,
        })
        local depStaff = gbLeft:AddDependencyBox()
        depStaff:SetupDependencies({ { tgStaff, true } })
        depStaff:AddDropdown("StaffAct", { Text = "On Staff Join", Default = S.guard.staffAction, Values = { "Notify", "Sky Hide", "Server Hop" }, Callback = function(v) S.guard.staffAction = v end })

        local tgHook = gbRight:AddToggle("WebhookEnabled", {
            Text = "Discord Webhook", Default = S.guard.webhookEnabled,
            Tooltip = "Send clean Discord embeds for Epic/Legendary drops, bosses, staff, and deaths",
            Callback = function(v) S.guard.webhookEnabled = v end,
        })
        local depHook = gbRight:AddDependencyBox()
        depHook:SetupDependencies({ { tgHook, true } })
        depHook:AddInput("WebhookUrl", { Text = "URL", Default = S.guard.webhookUrl, Placeholder = "https://discord.com/api/webhooks/...", Finished = true, Callback = function(v) S.guard.webhookUrl = v end })
        bindMulti(depHook, "WebhookEvents", "Events", S.guard, "webhookEvents", { "Staff", "Boss", "Death", "Drop", "Join" }, "Alerts sent to Discord (Join sends a clean silent server-entry embed)")
        depHook:AddDropdown("WebhookDropRarity", {
            Text = "Min Drop Rarity", Default = S.guard.webhookDropRarity or "Epic",
            Values = { "Rare", "Epic", "Legendary" },
            Tooltip = "Minimum item rarity for inventory drop alerts (Limited items match Legendary)",
            Callback = function(v) S.guard.webhookDropRarity = v or "Epic" end,
        })
        local ddHookPing = depHook:AddDropdown("WebhookPing", {
            Text = "Mention Ping", Default = S.guard.webhookPing or "None",
            Values = { "None", "@everyone", "@here", "Custom" },
            Tooltip = "Ping role/everyone on qualifying drop alerts",
            Callback = function(v) S.guard.webhookPing = v or "None" end,
        })
        local depHookCustom = depHook:AddDependencyBox()
        depHookCustom:SetupDependencies({ { ddHookPing, "Custom" } })
        depHookCustom:AddInput("WebhookPingCustom", {
            Text = "Custom Mention", Default = S.guard.webhookPingCustom or "",
            Placeholder = "<@123456789012345678>", Finished = true,
            Callback = function(v) S.guard.webhookPingCustom = v or "" end,
        })
        depHook:AddButton({ Text = "Test Webhook", Func = function()
            local prev = S.guard.webhookEnabled
            S.guard.webhookEnabled = true
            local ok = ClientCtx.sendWebhook("Webhook Connected", nil, 0xF5B942, {
                fields = {
                    { name = "Min Rarity", value = tostring(S.guard.webhookDropRarity or "Epic"), inline = true },
                    { name = "Ping",       value = tostring(S.guard.webhookPing or "None"),       inline = true },
                    { name = "Status",     value = "Ready",                                       inline = true },
                },
                ping = true,
            })
            S.guard.webhookEnabled = prev
            notify("Webhook", ok and "Test embed sent." or "Failed — check your webhook URL.", 3)
        end })
    end

    -- ========================================================================
    -- 9. PLAYER -> VISUALS
    -- ========================================================================
    do
        local tab    = catPlayer:AddSubTab("Visuals", "eye", "ESP, radar & camera")
        local gbLeft = tab:AddGroupbox({ Side = "Left", Name = "Entity ESP", IconName = "scan-eye", Description = "Entity overlay & display filters" })
        local gbRight= tab:AddGroupbox({ Side = "Right", Name = "HUD & Camera", IconName = "camera", Description = "Radar, alerts & camera controls" })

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
        gbRight:AddToggle("BossTrackerHud", {
            Text = "Live Boss Tracker HUD", Default = S.esp.bossTrackerHud == true,
            Tooltip = "Persistent draggable HUD listing active bosses (HP & distance) and live respawn countdowns from server BossEvents",
            Callback = function(v) S.esp.bossTrackerHud = v end,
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
    -- 9B. CHRISTMAS (COMPACT 1-TAB OVERHAUL)
    -- ========================================================================
    do
        local tabXmas  = catXmas:AddSubTab("Christmas", "snowflake", "Compact Snow Rift AFK, dual-gate bosses & rewards")
        local gbLeft   = tabXmas:AddGroupbox({ Side = "Left",  Name = "AFK & Rift",       IconName = "activity", Description = "Keys -> Rift -> Bosses -> Mobs (built-in InstaKill, Respawn, Escape, Warmup & AoE Dodge)" })
        local gbRight  = tabXmas:AddGroupbox({ Side = "Right", Name = "Bosses & Rewards", IconName = "skull",    Description = "Dual-gate Coalgrin, Krampus & Candy capsules" })

        ui.lblXmasRift   = gbLeft:AddLabel("Overworld | Keys: 0 | Candy: 0", true)
        ui.lblXmasInfo   = gbLeft:AddLabel("Island: Overworld | Gate: None", true)
        ui.lblXmasStatus = gbLeft:AddLabel("Status: Idle", true)

        gbLeft:AddToggle("XmasAutoCycle", {
            Text = "Full Auto Christmas AFK", Default = S.xmas.autoCycle,
            Tooltip = "24/7 loop: Keys (< Min Keys) -> Surface & Enter Rift -> Auto-Equip Cape -> Krampus -> Mobs (enable Auto Coalgrin separately for Juniper Quest & Coalgrin). Auto-enables InstaKill, Auto Respawn, Re-Execute & Auto Slot.",
            Callback = function(v)
                S.xmas.autoCycle = v
                if v and type(ClientCtx.resetCombatMovement) == "function" then ClientCtx.resetCombatMovement() end
            end,
        })

        gbLeft:AddToggle("XmasAutoFarmKeys", {
            Text = "Farm Rift Keys", Default = S.xmas.autoFarmKeys,
            Tooltip = "Farms overworld bosses (30%) and festive mobs (5%) until reaching Min Keys.",
            Callback = function(v)
                S.xmas.autoFarmKeys = v
                if v and type(ClientCtx.resetCombatMovement) == "function" then ClientCtx.resetCombatMovement() end
            end,
        })
        gbLeft:AddDropdown("XmasKeyMethod", {
            Text = "Key Source", Default = S.xmas.keyFarmMethod,
            Values = { "Festive + Bosses", "World Bosses (30%)", "Festive Mobs (5%)" },
            Callback = function(v) S.xmas.keyFarmMethod = v end,
        })
        gbLeft:AddSlider("XmasTargetKeys", {
            Text = "Min Keys", Default = S.xmas.targetKeys, Min = 1, Max = 10, Rounding = 0, Suffix = " key",
            Callback = function(v) S.xmas.targetKeys = v end,
        })

        gbLeft:AddToggle("XmasRiftMobs", {
            Text = "Farm Rift Mobs", Default = S.xmas.autoRiftMobs,
            Tooltip = "Farms Rift mobs with built-in InstaKill, Escape, Warmup, AoE Dodge & early-break patrol.",
            Callback = function(v)
                S.xmas.autoRiftMobs = v
                if v and type(ClientCtx.resetCombatMovement) == "function" then ClientCtx.resetCombatMovement() end
                if not v and not S.xmas.autoCycle and S.farm.enabled and ClientCtx.XmasState and ClientCtx.XmasState.inRift then
                    S.farm.enabled = false
                    if Library.Toggles.FarmEnabled and Library.Toggles.FarmEnabled.Value ~= false then
                        pcall(function() Library.Toggles.FarmEnabled:SetValue(false) end)
                    end
                end
            end,
        })
        gbLeft:AddDropdown("XmasRiftFocus", {
            Text = "Target Priority", Default = S.xmas.riftDropFocus,
            Values = { "All Mobs", "Cape Drops (Pelt + Wick)", "Frostbitten Pelt", "Ember Wick", "Bosses Only" },
            Callback = function(v) S.xmas.riftDropFocus = v end,
        })

        gbLeft:AddButton({
            Text = "Enter Rift",
            Func = function()
                if type(ClientCtx.openAndEnterSnowRift) == "function" then
                    task.spawn(ClientCtx.openAndEnterSnowRift)
                end
            end,
        }):AddButton({
            Text = "Leave Rift",
            Func = function()
                if type(ClientCtx.leaveSnowRift) == "function" then
                    ClientCtx.leaveSnowRift()
                end
            end,
        })

        local tgCoal = gbRight:AddToggle("XmasAutoCoalgrin", {
            Text = "Auto Coalgrin", Default = S.xmas.autoCoalgrin,
            Tooltip = "Dual-gate: wakes Coalgrin at RedBossSpawn in Red Rifts and unlocks/enters Frozen Door -> SnowmanRoom in Normal Rifts.",
            Callback = function(v) S.xmas.autoCoalgrin = v end,
        })
        local depCoal = gbRight:AddDependencyBox()
        depCoal:SetupDependencies({ { tgCoal, true } })
        depCoal:AddDropdown("XmasCoalgrinTiming", {
            Text = "Coalgrin Timing", Default = S.xmas.coalgrinTiming,
            Values = { "Last 3 Min", "Immediate" },
            Tooltip = "Last 3 Min farms mobs & Krampus first (since killing Coalgrin closes the Rift in 45s). Always fights immediately if Coalgrin is already awake.",
            Callback = function(v) S.xmas.coalgrinTiming = v end,
        })

        gbRight:AddToggle("XmasAutoKrampus", {
            Text = "Auto Krampus", Default = S.xmas.autoKrampus,
            Tooltip = "Built-in Gate Alert + ESP: enters BossGate immediately, re-enters if you die while open, and dodges Coal/Slam AoE.",
            Callback = function(v) S.xmas.autoKrampus = v end,
        })
        gbRight:AddToggle("XmasAutoCape", {
            Text = "Auto White Fur Cape", Default = S.xmas.autoCraftCape,
            Tooltip = "Collects up to 12 Snow Cotton, then crafts & equips White Fur Cape once 4 Pelt and 2 Wick are ready.",
            Callback = function(v) S.xmas.autoCraftCape = v end,
        })

        local tgRewards = gbRight:AddToggle("XmasAutoRewards", {
            Text = "Auto Daily & Capsules", Default = S.xmas.autoDailyAndCapsules,
            Tooltip = "Claims daily reward and rolls 150-Candy capsules (pauses during boss fights) while keeping your reserve.",
            Callback = function(v) S.xmas.autoDailyAndCapsules = v end,
        })
        local depRewards = gbRight:AddDependencyBox()
        depRewards:SetupDependencies({ { tgRewards, true } })
        depRewards:AddSlider("XmasKeepCandy", {
            Text = "Keep Candy", Default = S.xmas.capsuleKeepCandy, Min = 0, Max = 10000, Rounding = 0, Suffix = " candy",
            Callback = function(v) S.xmas.capsuleKeepCandy = v end,
        })
        gbRight:AddButton({
            Text = "Roll 10 Capsules (1,500 Candy)",
            Func = function()
                if type(ClientCtx.openXmasCapsulesNow) == "function" then
                    task.spawn(ClientCtx.openXmasCapsulesNow, 10)
                end
            end,
        })
    end
    end

    -- ========================================================================
    -- 10. SETTINGS -> GENERAL / THEMES & CONFIGS
    -- ========================================================================
    local tabGeneral = catSettings:AddSubTab("General", "sliders-horizontal", "Navigation, privacy & engine status")
    local tabCfg = catSettings:AddSubTab("Themes & Configs", "palette", "Obsidian-Platinum themes & saved profiles")
    do
        local gbUiCfg = tabGeneral:AddGroupbox({ Side = "Left", Name = "Interface", IconName = "layout-dashboard", Description = "Navigation, scale & window behavior" })
        local gbAccount = tabGeneral:AddGroupbox({ Side = "Right", Name = "Account & Engine", IconName = "activity", Description = "Privacy, keybinds & session telemetry" })

        gbUiCfg:AddDropdown("TabLayoutSelect", {
            Text = "Navigation Layout", Default = "Top", Values = { "Top", "Side" },
            Callback = function(v) Window:SetTabLayout(v) end,
        })
        gbUiCfg:AddDropdown("NotifySide", {
            Text = "Notifications", Default = S.ui.notifySide or "Right", Values = { "Right", "Left" },
            Callback = function(v)
                S.ui.notifySide = v
                Library:SetNotifySide(v)
            end,
        })
        gbUiCfg:AddDropdown("DPIScaleSelect", {
            Text = "DPI Scale", Default = "100%", Values = { "75%", "90%", "100%", "110%", "125%", "150%" },
            Callback = function(v) Library:SetDPIScale(tonumber((v or "100"):match("%d+")) or 100) end,
        })
        gbUiCfg:AddSlider("CornerRadius", {
            Text = "Corner Radius", Default = 10, Min = 0, Max = 20, Rounding = 0, Suffix = " px",
            Callback = function(v) Window:SetCornerRadius(v) end,
        })
        gbUiCfg:AddDivider("Window")
        gbUiCfg:AddCheckbox("KeybindMenuOpen", {
            Text = "Show Keybind List", Default = Library.KeybindFrame.Visible,
            Callback = function(v) Library.KeybindFrame.Visible = v end,
        })
        gbUiCfg:AddCheckbox("AlwaysOnTop", {
            Text = "Always On Top", Default = true,
            Callback = function(v) Window:SetAlwaysOnTop(v) end,
        })
        gbAccount:AddToggle("HideName", {
            Text = "Hide Name", Default = S.ui.hideName,
            Tooltip = "Masks username and display name in UI and webhooks",
            Callback = function(v) applyHideName(v) end,
        })
        gbAccount:AddLabel("Menu Keybind"):AddKeyPicker("MenuKeybind", { Default = "RightShift", NoUI = true, Text = "Menu Keybind" })
        Library.ToggleKeybind = Library.Options.MenuKeybind
        gbAccount:AddDivider("Session")
        ui.lblAccount = gbAccount:AddLabel("Level: ? | Class: ? | Weapon: None", true)
        ui.lblStats   = gbAccount:AddLabel("Race: ? | SP: 0 | Ping: 0ms", true)
        gbAccount:AddLabel(("Engine: %s · UI: BeverlyLIB"):format(tostring(ClientCtx.Edition or "Premium")), true)
        if isFreeEdition then
            gbAccount:AddLabel("Free Features: Auto Farm Mob · Auto Parry · Auto Chop · Auto Fish · Auto Guild Hunts (<= Promo 2) · Speed 25 st/s", true)
        end
        gbAccount:AddButton({ Text = "Unload Hub", Risky = true, Tooltip = "Confirm before unloading the UI and session resources", Func = function()
            Window:AddDialog("Fluffy_UnloadHub", {
                Title = "Unload Hub?",
                Description = "Stop this Fluffy session and clean up its connections, hooks and overlays? Saved profiles are kept.",
                FooterButtons = {
                    { Id = "Cancel", Title = "Cancel", Variant = "Secondary", Order = 1 },
                    { Id = "Unload", Title = "Unload", Variant = "Destructive", Order = 2, Callback = function() ClientCtx.Unload() end },
                },
            })
        end })
    end

    -- The addon owns theme colors; legacy profiles with ThemeSelect are migrated on load without polluting new configs.
    if ThemeManager then
        local requestedLegacyTheme = S.ui.theme
        ThemeManager:SetLibrary(Library)
        ThemeManager:SetFolder("Fluffy")
        local themeBox = ThemeManager:ApplyToTab(tabCfg, "palette")
        local legacyThemeAliases = {
            ["Obsidian Rose"] = "Jester", ["Nordic Slate"] = "Nord",
            ["Catppuccin Mocha"] = "Catppuccin", ["Midnight Espresso"] = "Gruvbox",
            ["Deep Ocean"] = "Oceanic Next", ["Strawberry Milk"] = "Jester",
        }
        local themePicker = Library.Options and Library.Options.ThemeManager_ThemeList
        if themeBox and themePicker then
            local themeNames = {}
            for name in pairs(ThemeManager.BuiltInThemes) do table.insert(themeNames, name) end
            for name in pairs(legacyThemeAliases) do table.insert(themeNames, name) end
            table.sort(themeNames)
            if themePicker.Value and not table.find(themeNames, themePicker.Value) then table.insert(themeNames, themePicker.Value) end
            local syncingTheme = true
            local function applyLegacyThemeName(rawName)
                if type(rawName) ~= "string" or rawName == "" then return end
                local name = legacyThemeAliases[rawName] or rawName
                S.ui.theme = name
                syncingTheme = true
                if not table.find(themePicker.Values, name) then
                    local values = table.clone(themePicker.Values)
                    table.insert(values, name)
                    themePicker:SetValues(values)
                end
                themePicker:SetValue(name)
                syncingTheme = false
            end
            ui.applyLegacyTheme = applyLegacyThemeName
            local legacyTheme = themeBox:AddDropdown("ThemeSelect", {
                Text = "Legacy Theme", Default = themePicker.Value or "Default", Values = themeNames,
                Visible = false, Searchable = true, MaxVisibleDropdownItems = 6,
                Callback = function(v)
                    if syncingTheme then return end
                    applyLegacyThemeName(v)
                end,
            })
            local originalThemeChanged = themePicker.Changed
            themePicker:OnChanged(function(v)
                if originalThemeChanged then originalThemeChanged(v) end
                S.ui.theme = v or "Default"
                if not v or syncingTheme then return end
                syncingTheme = true
                if not table.find(legacyTheme.Values, v) then
                    local values = table.clone(legacyTheme.Values)
                    table.insert(values, v)
                    legacyTheme:SetValues(values)
                end
                legacyTheme:SetValue(v)
                syncingTheme = false
            end)
            syncingTheme = false
            if requestedLegacyTheme and requestedLegacyTheme ~= "Default" then legacyTheme:SetValue(requestedLegacyTheme) end
        end
    end

    -- Preserve the existing folder, migration wrapper and auto-exec autoload override.
    if SaveManager then
        local okConfig, configError = pcall(function()
            SaveManager:SetLibrary(Library)
            SaveManager:IgnoreThemeSettings()
            SaveManager:SetIgnoreIndexes({ "ThemeSelect", "MenuKeybind", "KeybindMenuOpen", "TabLayoutSelect", "DPIScaleSelect", "AcReportGuard", "TravelKind", "TravelDestination", "BowSettingsOpen", "ParryAdvancedTiming" })
            if type(SaveManager.LoadJSON) == "function" then
                local originalLoadJSON = SaveManager.__CompactOriginalLoadJSON or SaveManager.LoadJSON
                SaveManager.__CompactOriginalLoadJSON = originalLoadJSON
                SaveManager.LoadJSON = function(self, content)
                    local ok, decoded = pcall(HttpService.JSONDecode, HttpService, content)
                    if ok and type(decoded) == "table" and type(decoded.objects) == "table" then
                        local legacyThemeValue, hasThemeManagerKey = nil, false
                        for _, obj in ipairs(decoded.objects) do
                            if obj.idx == "ThemeSelect" and type(obj.value) == "string" then
                                legacyThemeValue = obj.value
                            elseif type(obj.idx) == "string" and obj.idx:sub(1, 13) == "ThemeManager_" then
                                hasThemeManagerKey = true
                            end
                        end
                        if legacyThemeValue and not hasThemeManagerKey and type(ui.applyLegacyTheme) == "function" then
                            pcall(ui.applyLegacyTheme, legacyThemeValue)
                        end
                        content = HttpService:JSONEncode(migrateCompactConfig(decoded))
                    end
                    local okLoad, errLoad = originalLoadJSON(self, content)
                    if isFreeEdition and type(ClientCtx.enforceFreeEditionLimits) == "function" then
                        ClientCtx.enforceFreeEditionLimits()
                    end
                    return okLoad, errLoad
                end
            end
            SaveManager:SetFolder("Fluffy/Eldforge")
            local configBox = SaveManager:BuildConfigSection(tabCfg, "folder-cog")
            if configBox and type(configBox.Elements) == "table" then
                for _, element in ipairs(configBox.Elements) do
                    if element.Text == "Clear Autoload" or element.Text == "Delete" then
                        element.Risky = true
                        if element.Label then
                            element.Label.TextColor3 = Library.Scheme.RedColor
                            if Library.Registry and Library.Registry[element.Label] then
                                Library.Registry[element.Label].TextColor3 = "RedColor"
                            end
                        end
                        if element.Stroke then
                            element.Stroke.Color = Library.Scheme.RedColor
                            if Library.Registry and Library.Registry[element.Stroke] then
                                Library.Registry[element.Stroke].Color = "RedColor"
                            end
                        end
                        if type(element.UpdateColors) == "function" then element:UpdateColors() end
                    end
                end
            end
            if not ClientCtx.SkipUIAutoload then SaveManager:LoadAutoloadConfig() end
            if isFreeEdition and type(ClientCtx.enforceFreeEditionLimits) == "function" then
                ClientCtx.enforceFreeEditionLimits()
            end
        end)
        if not okConfig then
            warn("[Eldforge UI Config] " .. tostring(configError))
            notify("Configuration", "Profile controls could not initialize: " .. tostring(configError), 4)
        end
    end
    applyHideName(S.ui.hideName)

    -- Always-on client guard & Safe Glide transit policy; do not allow legacy instant TP.
    local function enableAlwaysOnGuard()
        S.player.acReportGuard = true
        S.ui.safeGlide = true
        S.ui.groundedMovement = false
        S.gather.glideNodes = true
        S.gather.stealthUnder = nil
        local maxSpd = tonumber(ClientCtx.MaxSafeSpeed) or 65
        local minSpd = math.min(26, maxSpd)
        S.ui.glideSpeed = math.clamp(tonumber(S.ui.glideSpeed) or maxSpd, minSpd, maxSpd)
        S.player.flySpeed = math.clamp(tonumber(S.player.flySpeed) or math.min(52, maxSpd), 20, maxSpd)
        if S.farm.posMode == "Above" then
            S.farm.posMode = "Below"
            local ddPos = Library.Options and Library.Options.FarmPosMode
            if ddPos and type(ddPos.SetValue) == "function" then ddPos:SetValue("Below") end
        end
        local slGlide = Library.Options and Library.Options.GlideSpeed
        if slGlide and type(slGlide.SetValue) == "function" and slGlide.Value ~= S.ui.glideSpeed then
            slGlide:SetValue(S.ui.glideSpeed)
        end
        local slFly = Library.Options and Library.Options.FlySpeed
        if slFly and type(slFly.SetValue) == "function" and slFly.Value ~= S.player.flySpeed then
            slFly:SetValue(S.player.flySpeed)
        end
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

        -- Safety guard must remain active even while the menu is minimized.
        if isFreeEdition and type(ClientCtx.enforceFreeEditionLimits) == "function" then
            ClientCtx.enforceFreeEditionLimits()
        end
        local cs = ClientCtx.Combat
        if cs and cs.movement and cs.movement.blocked then
            for _, id in ipairs({ "FarmEnabled", "AutoStoryQuest", "AutoGuildBoard", "AutoBossBounty", "FastM1" }) do
                local toggle = Library.Toggles and Library.Toggles[id]
                if toggle and toggle.Value then toggle:SetValue(false) end
            end
        end

        local lv  = tostring(getStatVal("Level") or 0)
        local wUid = tostring(getEquippedToolInfo() or LocalPlayer:GetAttribute("EqWeapon") or "Unarmed")
        if type(setthreadidentity) == "function" then pcall(setthreadidentity, 8) end

        pcall(function()
            local active = false
            for _, id in ipairs({ "FarmEnabled", "FastM1", "AutoRaceForm", "AutoInstaKill", "ParryEnabled", "ParryVisualizer", "ParryRecording", "SilentAimEnabled", "LockEnabled", "AutoStoryQuest", "AutoGuildBoard", "AutoBossBounty", "KaitunMiningEnabled", "MineEnabled", "ChopEnabled", "HarvestEnabled", "AutoFish", "XmasAutoCycle", "XmasAutoFarmKeys", "XmasRiftMobs", "XmasAutoCoalgrin", "XmasAutoKrampus", "XmasAutoCape", "XmasAutoRewards", "FlyEnabled", "WsEnabled", "JhEnabled", "Noclip", "AutoHealItem", "AutoStats", "AutoRespawn", "TpDeath", "AutoHideUnderground", "EspEnabled", "RadarHud", "BossTrackerHud", "BossNotifier", "FovEnabled" }) do
                local toggle = Library.Toggles[id]
                if toggle and toggle.Value then active = true; break end
            end
            local paused = cs and ((cs.movement and cs.movement.blocked) or cs.playerGuardPaused or cs.acAlertPaused)
            local detail = ("Lv.%s · %s · %dfps"):format(lv, wUid, math.round(curFps))
            if active then
                if paused then
                    Window:SetScriptStatus("Paused", "Client guard paused active features")
                else
                    Window:ReportScriptHeartbeat(detail)
                end
            else
                Window:SetScriptStatus("Idle", "No active features")
            end
        end)

        -- Skip hidden label & footer mutations while minimized so background overhead stays near zero.
        if Library.Toggled == false then
            task.wait(0.6)
            return
        end

        local sp  = tostring(getStatVal("SkillPoints") or 0)
        local rc  = tostring(getStatVal("Race") or LocalPlayer:GetAttribute("Race") or "Human")
        local cls = tostring(LocalPlayer:GetAttribute("Class") or "None")
        local pingMs = math.floor(getPingSec() * 1000)

        pcall(function()
            local footerRight = ("Lv.%s · %dms · %dfps"):format(lv, pingMs, math.round(curFps))
            if ui.lastFooterRight ~= footerRight then
                ui.lastFooterRight = footerRight
                Window:SetFooterRight(footerRight)
            end
        end)

        pcall(function()
            local targetTxt = cs and cs.currentTargetName or "Idle"
            local wCatTxt = (cs and cs.currentWeaponCat) and (" [" .. tostring(cs.currentWeaponCat) .. "]") or ""
            local guardTxt = (cs and cs.playerGuardPaused) and " [PAUSED: PLAYER]" or ""
            local movementTxt = (cs and cs.movement and cs.movement.blocked) and " [PAUSED: CORRECTION]" or ""
            if ui.lblFarmStatus then
                ui.lblFarmStatus:SetText(("Target: %s%s%s%s"):format(targetTxt, wCatTxt, guardTxt, movementTxt))
            end
            if ui.lblInstaKillStatus and ClientCtx.InstaKill then ui.lblInstaKillStatus:SetText("IK: " .. ClientCtx.InstaKill.status) end
            if ui.lblRaceFormStatus and type(ClientCtx.getRaceFormStatus) == "function" then
                local rf = ClientCtx.getRaceFormStatus()
                if type(rf) == "table" and rf.stateText then
                    ui.lblRaceFormStatus:SetText("Race Form: " .. tostring(rf.stateText))
                end
            end

            if ui.lblRecorder then
                ui.lblRecorder:SetText(("%s | Events: %d | Sets: %d"):format(S.parry.recording and "Recording" or "Idle", #PE.records, PE.learnedCount))
            end
            if ui.lblParryStats then
                ui.lblParryStats:SetText(("DB: %d · Blk %d (%d perf) · Ddg %d (%d perf)")
                    :format(PE.verifiedDbCount or PE.catalogCount, PE.totalBlocks, PE.perfectBlocks, PE.totalDodges, PE.perfectDodges))
            end

            local ls = ClientCtx.LockState
            if ui.lblLockStatus then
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
            end

            local qs = ClientCtx.QuestsState
            if qs then
                if ui.lblStoryStatus then
                    ui.lblStoryStatus:SetText(("Quest: %s (%s) · %d/%d"):format(qs.storyQuestName, qs.storyObjText, qs.storyDoneCount, qs.storyTotalCount))
                end
                if ui.lblQuestStatus then
                    ui.lblQuestStatus:SetText(("Rank %s (%d/%d) | Hunt: %s | Bounty: %s"):format(qs.guildRank, qs.guildDone, qs.guildTotal, qs.activeHuntText, qs.bountyText))
                end
                if ui.lblGatherStatus then
                    local trapSuffix = ((tonumber(qs.honeypotsSkipped) or 0) > 0) and (" | Traps: " .. tostring(qs.honeypotsSkipped)) or ""
                    ui.lblGatherStatus:SetText(("Gather: %s | Nodes: %d | Chests: %d%s"):format(tostring(qs.gatherStatus or "Idle"), tonumber(qs.nodesGathered) or 0, tonumber(qs.chestsLooted) or 0, trapSuffix))
                end
                if ui.lblToolUpgrade then
                    local pt = type(ClientCtx.getBestGatherToolTier) == "function" and ClientCtx.getBestGatherToolTier("Ore") or 0
                    local at = type(ClientCtx.getBestGatherToolTier) == "function" and ClientCtx.getBestGatherToolTier("Tree") or 0
                    ui.lblToolUpgrade:SetText(("Tools: Pick T%d · Axe T%d | %s"):format(pt, at, tostring(qs.toolUpgradeStatus or "Idle")))
                end
                if ui.lblKaitunStatus then
                    ui.lblKaitunStatus:SetText(("Kaitun: %s | %s"):format(tostring(qs.kaitunPhase or "Idle"), tostring(qs.kaitunStatus or "Off")))
                end
            end

            local fs = ClientCtx.FishState
            if fs and ui.lblFishStats then
                ui.lblFishStats:SetText(("Fish: %s | Catches: %d | Last: %s"):format(fs.status, fs.catches, fs.lastFishName))
            end

            local xs = ClientCtx.XmasState
            if xs and ui.lblXmasRift then
                if xs.inRift then
                    local mins = math.floor((xs.timeLeftSec or 0) / 60)
                    local secs = (xs.timeLeftSec or 0) % 60
                    local modeTag = xs.isRed and "Red Rift" or "Snow Rift"
                    local capeTag = ("Warmth %d%%%s"):format(xs.warmthPct or 100, xs.wearingWarmCape and " · Cape" or "")
                    ui.lblXmasRift:SetText(("%s (%02d:%02d) | %s | Candy: %d"):format(modeTag, mins, secs, capeTag, xs.candyCount or 0))
                else
                    ui.lblXmasRift:SetText(("Overworld | Keys: %d | Candy: %d"):format(xs.keysCount or 0, xs.candyCount or 0))
                end
                local gateTxt = xs.krampusBossAlive and "Krampus Live"
                    or (xs.krampusGateFound and ("Gate " .. tostring(xs.krampusGateDist) .. "m") or "No Gate")
                local capeProgress = (not xs.hasWarmCape)
                    and (" | Cape %d/12·%d/4·%d/2"):format(xs.cottonCount or 0, xs.peltCount or 0, xs.wickCount or 0) or ""
                if ui.lblXmasInfo then
                    ui.lblXmasInfo:SetText(("Island: %s | %s%s"):format(tostring(xs.familiesText or "-"), gateTxt, capeProgress))
                end
                if ui.lblXmasStatus then
                    ui.lblXmasStatus:SetText("Status: " .. tostring(xs.status or "Idle"))
                end
            end

            local ahs = ClientCtx.AutoHideState
            if ahs and ui.lblAutoHideStatus then
                ui.lblAutoHideStatus:SetText("Hide: " .. tostring(ahs.status or "Idle"))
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
