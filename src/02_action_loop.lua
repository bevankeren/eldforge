-- ============================================================================
-- FLUFFY — 02 ACTION LOOP, TARGETING & SKILLS
-- ============================================================================
do (function()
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
        airborneHoldActive = false,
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

    local function isRiftFarmActive()
        return (S.xmas and S.xmas.autoRiftMobs == true)
            and (ClientCtx.XmasState and ClientCtx.XmasState.inRift == true)
    end
    local function isAnyFarmActive()
        return S.farm.enabled == true or isRiftFarmActive()
    end

    local function getBossEntryByNameOrId(key)
        if type(key) ~= "string" or key == "" or key == "None" then return nil end
        local kl = key:lower()
        for _, b in ipairs(ELD.BOSSES or {}) do
            if (b.name and b.name:lower() == kl) or (b.id and b.id:lower() == kl) then
                return b
            end
        end
        return nil
    end

    local function matchesBossEntry(mob, b)
        if not mob or not b then return false end
        return (b.id and matchesMobType(mob, b.id)) or (b.name and matchesMobType(mob, b.name))
    end

    local function findMatchingBossEntry(mob, list)
        if not mob then return nil end
        for _, b in ipairs(list or ELD.BOSSES or {}) do
            if matchesBossEntry(mob, b) then
                return b
            end
        end
        return nil
    end

    local function getConfiguredBossList()
        local prioEntries = {}
        local prioRank = {}
        local added = {}
        for idx = 1, 4 do
            local val = S.farm["bossPrio" .. tostring(idx)]
            local entry = getBossEntryByNameOrId(val)
            if entry and not added[entry] then
                added[entry] = true
                prioRank[entry] = idx
                table.insert(prioEntries, entry)
            end
        end
        local hasExplicitFilter = false
        if type(S.farm.bossTargets) == "table" then
            for _, on in pairs(S.farm.bossTargets) do
                if on == true then hasExplicitFilter = true; break end
            end
        end
        local ordered = {}
        for _, b in ipairs(prioEntries) do
            table.insert(ordered, b)
        end
        for _, b in ipairs(ELD.BOSSES or {}) do
            if not added[b] then
                local inFilter = (not hasExplicitFilter)
                    or (S.farm.bossTargets and (S.farm.bossTargets[b.id] == true or S.farm.bossTargets[b.name] == true))
                if inFilter then
                    added[b] = true
                    table.insert(ordered, b)
                end
            end
        end
        return ordered, prioRank, hasExplicitFilter
    end

    local function resolveBossCoord(b, inSnowRift)
        if not b then return nil end
        local pos = getBossWorldPos and getBossWorldPos(b)
        if pos and pos.X then
            local posInRift = (pos.Z or 0) > 15000
            if inSnowRift then
                if posInRift then return pos end
                return nil
            elseif not posInRift then
                if not (b.x and b.z) then
                    CombatState.dynamicBossCoords = CombatState.dynamicBossCoords or {}
                    CombatState.dynamicBossCoords[b.id] = { X = pos.X, Y = pos.Y, Z = pos.Z }
                end
                return pos
            end
        end
        if inSnowRift then return nil end
        if b.zone == "XmasRift" then return nil end
        local cached = CombatState.dynamicBossCoords and CombatState.dynamicBossCoords[b.id]
        if cached and cached.X then
            return cached
        end
        if b.x and b.z then
            local gy = tonumber(b.y) or ClientCtx.findGroundY(b.x, b.z, 550)
            return { X = b.x, Y = gy, Z = b.z }
        end
        return nil
    end

    local function getReachableBosses(inSnowRift)
        local orderedBosses = getConfiguredBossList()
        local reachable = {}
        for _, b in ipairs(orderedBosses) do
            local pos = resolveBossCoord(b, inSnowRift)
            if pos and pos.X then
                table.insert(reachable, { boss = b, pos = pos })
            end
        end
        return reachable
    end

    local function advanceBossRotation(reachable, afterBoss)
        if type(reachable) ~= "table" or #reachable == 0 then
            CombatState.bossRotationIdx = 0
            CombatState.bossRotationTarget = nil
            return nil
        end
        local idx = tonumber(CombatState.bossRotationIdx) or 0
        if afterBoss then
            for i, item in ipairs(reachable) do
                if item.boss == afterBoss then
                    idx = i
                    break
                end
            end
        end
        local nextIdx = (idx % #reachable) + 1
        CombatState.bossRotationIdx = nextIdx
        CombatState.bossRotationTarget = reachable[nextIdx].boss
        return reachable[nextIdx]
    end

    ClientCtx.resetBossRotation = function()
        CombatState.bossRotationIdx = 0
        CombatState.bossRotationTarget = nil
        CombatState.bossRouteIdx = 0
        CombatState.bossVisitedAt = {}
        CombatState.bossHopCleared = {}
        CombatState.bossHopTriggeredAt = 0
        CombatState.lastActiveBossModel = nil
        CombatState.lastActiveBossEntry = nil
    end

    local function allReachableBossesCleared(reachable, clearedMap)
        if type(reachable) ~= "table" or #reachable == 0 or type(clearedMap) ~= "table" then return false end
        for _, item in ipairs(reachable) do
            if not clearedMap[item.boss.name] then
                return false
            end
        end
        return true
    end

    local function triggerBossAutoHop(reasonLabel, waitLootSec)
        if type(ClientCtx.hopServer) ~= "function" then return false end
        local now = os.clock()
        if (now - (CombatState.bossHopTriggeredAt or 0)) < 15 then return true end
        CombatState.bossHopTriggeredAt = now
        if type(ClientCtx.clearCombatHold) == "function" then ClientCtx.clearCombatHold(true) end
        local delaySec = tonumber(waitLootSec) or 0
        if delaySec > 0 then
            CombatState.currentTargetName = ("%s (hop in %.1fs)"):format(tostring(reasonLabel or "Boss cleared"), delaySec)
            task.wait(delaySec)
            if not isAliveEpoch() or not S.farm.enabled or not S.farm.bossAutoHop then
                CombatState.bossHopTriggeredAt = 0
                return false
            end
        end
        CombatState.currentTargetName = tostring(reasonLabel or "Boss cleared") .. " -> Hopping..."
        ClientCtx.hopServer(true)
        task.wait(2.0)
        return true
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

        local configuredBosses, bossPrioRank, hasExplicitBossFilter = nil, nil, false
        local bossOrder = tostring(S.farm.bossOrder or "Priority")
        local rotTargetBoss = nil
        local inSnowRift = myPos.Z > 15000
        local playerInBossRoom = inSnowRift and (myPos.Y > 400)
        if playerInBossRoom then
            maxRange = math.max(maxRange, 1200)
        end
        if mode == "Bosses Only" then
            configuredBosses, bossPrioRank, hasExplicitBossFilter = getConfiguredBossList()
            if bossOrder == "Rotation" then
                rotTargetBoss = CombatState.bossRotationTarget
                if rotTargetBoss then
                    local stillConfigured = false
                    for _, b in ipairs(configuredBosses) do
                        if b == rotTargetBoss then stillConfigured = true; break end
                    end
                    if not stillConfigured then
                        rotTargetBoss = nil
                        CombatState.bossRotationTarget = nil
                    end
                end
                if not rotTargetBoss then
                    local reachable = getReachableBosses(inSnowRift)
                    if #reachable > 0 then
                        local idx = tonumber(CombatState.bossRotationIdx) or 0
                        if idx < 1 or idx > #reachable then idx = 1 end
                        CombatState.bossRotationIdx = idx
                        rotTargetBoss = reachable[idx].boss
                        CombatState.bossRotationTarget = rotTargetBoss
                    end
                end
            end
        end

        local wantedZone = (mode == "Selected Zone") and tostring(S.farm.selectedZone or ""):lower() or nil

        local bestMob, bestScore = nil, math.huge
        local bestFestive, bestFestiveScore = nil, math.huge
        local bestPerch, bestPerchScore = nil, math.huge
        local nowPick = os.clock()
        local isPerchedFn = ClientCtx.isCeilingAmbushMob
        local perchSkip = ClientCtx.CeilingPerchSkipUntil
        local isFestiveFn = ClientCtx.isFestiveXmasMob
        local wantFestivePrio = (mode == "Festive Mobs (Xmas)") or (S.farm.prioritizeXmasMobs == true)
        local xmasCfg = S.xmas
        local riftFocus = inSnowRift and xmasCfg and tostring(xmasCfg.riftDropFocus or "All Mobs") or nil
        if riftFocus == "Nearest (Recommended)" or riftFocus == "All Rift Mobs" then riftFocus = "All Mobs" end
        local bestRiftBoss, bestRiftBossScore = nil, math.huge
        local bestFocusMob, bestFocusScore = nil, math.huge
        for _, mob in ipairs(getAllMobs(maxRange)) do
            local mPosCheck = getModelPos(mob)
            local allowed = true
            local matchedBoss = nil
            local mobTypeLower = tostring(mob:GetAttribute("MobType") or mob.Name):lower()
            local isKrampus = mobTypeLower:find("krampus", 1, true) ~= nil
            local isCoalgrin = mobTypeLower:find("coalgrin", 1, true) ~= nil
            local mobInBossRoom = inSnowRift and mPosCheck and (mPosCheck.Y > 400) or false
            if inSnowRift and mPosCheck and mPosCheck.Z <= 15000 then
                allowed = false
            elseif inSnowRift and mPosCheck and (playerInBossRoom ~= mobInBossRoom) then
                -- Isolate floating Snow Rift boss rooms (SnowmanRoom / KrampusRoom at Y > 400) from main island (Y <= 400)
                -- so pre-spawned SnowmanRoom Coalgrin never causes cross-room glides or rubberbands from the island.
                allowed = false
            elseif inSnowRift and (riftFocus == "Bosses Only" or riftFocus == "Rift Bosses Only") then
                allowed = isBossModel(mob) or isKrampus or isCoalgrin
            elseif mode == "Festive Mobs (Xmas)" then
                -- Strictly target festive Xmas mobs only (plus bosses when Boss route is enabled for Festive + Bosses)
                local isFest = (type(isFestiveFn) == "function") and isFestiveFn(mob) or false
                allowed = isFest or (S.farm.bossRoute == true and isBossModel(mob))
            elseif mode == "Bosses Only" then
                allowed = isBossModel(mob)
                if allowed and configuredBosses then
                    matchedBoss = findMatchingBossEntry(mob, configuredBosses)
                    if hasExplicitBossFilter and not matchedBoss then
                        allowed = false
                    elseif bossOrder == "Rotation" and rotTargetBoss and matchedBoss ~= rotTargetBoss then
                        -- In strict Rotation mode, stay locked to the current rotation step so traveling isn't hijacked
                        allowed = false
                    end
                end
            elseif wantedZone then
                allowed = (getMobZoneName(mob):lower() == wantedZone)
            elseif desiredName and desiredName ~= "" then
                allowed = matchesMobType(mob, desiredName)
            end

            if allowed then
                local perched = (type(isPerchedFn) == "function") and isPerchedFn(mob) or false
                if perched and type(perchSkip) == "table" and (perchSkip[mob] or 0) > nowPick then
                    -- Temporarily skip stubborn ceiling spider that refused to drop
                else
                    local mPos = mPosCheck
                    local dist = mPos and (mPos - myPos).Magnitude or math.huge
                    local isPriorityRiftBoss = inSnowRift and xmasCfg and (
                        ((xmasCfg.autoCycle or xmasCfg.autoKrampus) and isKrampus)
                        or (xmasCfg.autoCoalgrin == true and isCoalgrin)
                    ) or false
                    local isRiftPriority = false
                    -- Prioritize Golden Lantern carrier mob (verified attr: KeyCarrierK0812e == true) only when Auto Coalgrin is enabled
                    local isLanternCarrier = false
                    if inSnowRift and xmasCfg and xmasCfg.autoCoalgrin == true then
                        if mob:GetAttribute("KeyCarrierK0812e") == true or mob:GetAttribute("LanternBearer") == true or mob:GetAttribute("KeyCarrier") == true or mob:GetAttribute("GoldenLantern") == true then
                            isLanternCarrier = true
                        elseif mob:FindFirstChild("GoldenLantern", true) or mob:FindFirstChild("KeyLantern", true) then
                            isLanternCarrier = true
                        end
                    end
                    if isLanternCarrier then
                        isRiftPriority = true
                    elseif inSnowRift and riftFocus and dist <= 160 then
                        -- Prioritize drop-target mobs within local pack range (<= 160 studs) so we never ping-pong across the island
                        local mt = tostring(mob:GetAttribute("MobType") or mob.Name)
                        if riftFocus == "Cape Drops (Pelt + Wick)" or riftFocus == "Cape Materials (Pelt + Wick)" then
                            isRiftPriority = (mt == "Rooftop Poacher" or mt == "Chimney Creeper" or mt == "Candle Acolyte" or mt == "Frostlantern Wisp")
                        elseif riftFocus == "Frostbitten Pelt" or riftFocus == "Frostbitten Pelt (Soot)" then
                            isRiftPriority = (mt == "Rooftop Poacher" or mt == "Chimney Creeper")
                        elseif riftFocus == "Ember Wick" or riftFocus == "Ember Wick (Candle/Wisp)" then
                            isRiftPriority = (mt == "Candle Acolyte" or mt == "Frostlantern Wisp")
                        end
                    end
                    local festive = wantFestivePrio and (type(isFestiveFn) == "function") and isFestiveFn(mob) or false
                    local hp, maxHp = getMobHP(mob)
                    local useBossPriorityScore = (mode == "Bosses Only" and bossOrder == "Priority" and not inSnowRift)
                    -- Keep a still-eligible grounded target; allow immediate switch to Krampus/Coalgrin or higher-priority boss
                    if mob == CombatState.currentTarget and not perched then
                        if isPriorityRiftBoss then
                            return mob
                        elseif (not useBossPriorityScore or (maxHp > 0 and hp < maxHp))
                            and (not wantFestivePrio or festive or (maxHp > 0 and hp < maxHp))
                            and not (inSnowRift and bestRiftBoss ~= nil) then
                            return mob
                        end
                    end
                    if mPos then
                        local hpBonus = (maxHp > 0) and ((hp / maxHp) * 15) or 0
                        local score = dist + hpBonus
                        if useBossPriorityScore then
                            local rank = (matchedBoss and bossPrioRank and bossPrioRank[matchedBoss]) or 999
                            score = (rank * 100000) + score
                        end
                        if isPriorityRiftBoss then
                            local bossScore = isKrampus and (score - 10000) or score
                            if bossScore < bestRiftBossScore then
                                bestRiftBossScore = bossScore
                                bestRiftBoss = mob
                            end
                        elseif perched then
                            if score < bestPerchScore then
                                bestPerchScore = score
                                bestPerch = mob
                            end
                        elseif isRiftPriority then
                            if score < bestFocusScore then
                                bestFocusScore = score
                                bestFocusMob = mob
                            end
                        elseif festive then
                            if score < bestFestiveScore then
                                bestFestiveScore = score
                                bestFestive = mob
                            end
                        else
                            if score < bestScore then
                                bestScore = score
                                bestMob = mob
                            end
                        end
                    end
                end
            end
        end
        if bestRiftBoss then return bestRiftBoss end
        if bestFocusMob then return bestFocusMob end
        return bestFestive or bestMob or bestPerch
    end

    -- Farm position geometry: keep the character upright at every offset.
    -- For grounded/Behind modes, clamp against walls behind the mob and snap Y to real ground
    -- so the character doesn't float over slopes or clip into cliffs/walls during combat.
    local _farmRayParams = nil
    local FARM_RAY_EXCLUDE_FOLDERS = {
        "Mobs", "Characters", "Visuals", "Interactive", "Spawners",
        "_BossFx", "_GoblinBossProps", "_SpiderAmbushFx",
        "EldforgeAddonsSummons", "EldforgeAddonsSummonProxies",
        "EldforgeAddonsFX", "EldforgeAddonsProps", "EldforgeAddonsThrown",
    }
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
        for _, folderName in ipairs(FARM_RAY_EXCLUDE_FOLDERS) do
            local folder = Workspace:FindFirstChild(folderName)
            if folder then excl[#excl + 1] = folder end
        end
        rp.FilterDescendantsInstances = excl
        return rp
    end

    local function getStandingClearance()
        local hum = getHum()
        local root = getHRP()
        if hum and root then
            local isR6 = Enum and Enum.HumanoidRigType and hum.RigType == Enum.HumanoidRigType.R6
            if isR6 and (hum.HipHeight or 0) <= 0.05 then
                return math.clamp(root.Size.Y * 0.5 + 2.0, 2.5, 4.0)
            end
            return math.clamp((hum.HipHeight or 2) + root.Size.Y * 0.5, 2.5, 5.0)
        end
        return 3.0
    end

    -- Resolve real floor standing Y at (x, z) from refY without hitting cave ceilings
    -- and without rejecting tall/mounted/airborne bosses whose HRP is >8 studs off the floor.
    local function resolveGroundStandingY(x, z, refY, rp, maxUp, maxDown)
        if not rp then return nil end
        local clearance = getStandingClearance()
        local upLimit = tonumber(maxUp) or 7
        local downLimit = tonumber(maxDown) or 120
        for _, lift in ipairs({ 4.5, 11.0 }) do
            local originY = refY + lift
            local gHit = Workspace:Raycast(Vector3.new(x, originY, z), Vector3.new(0, -(downLimit + lift), 0), rp)
            if gHit and (not gHit.Normal or gHit.Normal.Y >= 0.45)
                and (not Enum or not Enum.Material or gHit.Material ~= Enum.Material.Water) then
                local gy = gHit.Position.Y + clearance
                if gy <= refY + upLimit then
                    return gy
                end
            end
        end
        return nil
    end

    -- Resolve raw solid floor surface Y (hit.Position.Y) at (x, z) without adding standing clearance.
    -- Used by Below combat mode to lock the character strictly underground even when mobs jump or fly.
    local function resolveGroundSurfaceY(x, z, refY, rp, maxUp, maxDown)
        if not rp then return nil end
        local upLimit = tonumber(maxUp) or 7
        local downLimit = tonumber(maxDown) or 140
        for _, lift in ipairs({ 1.5, 4.5, 11.0 }) do
            local originY = refY + lift
            local gHit = Workspace:Raycast(Vector3.new(x, originY, z), Vector3.new(0, -(downLimit + lift), 0), rp)
            if gHit and gHit.Instance and gHit.Instance.CanCollide
                and (not gHit.Normal or gHit.Normal.Y >= 0.45)
                and (not Enum or not Enum.Material or gHit.Material ~= Enum.Material.Water) then
                local sy = gHit.Position.Y
                if sy <= refY + upLimit then
                    return sy
                end
            end
        end
        return nil
    end

    -- Pure floor-locked underground Y solver for combat Below mode:
    -- Never lets character surface or float when the mob jumps/leaps/flies, while smoothly
    -- tracking real terrain elevation and multi-level cave ramps without getting trapped below.
    local BELOW_MIN_HEAD_DEPTH = 3.8  -- HRP Y <= surfaceY - 3.8 keeps R6 head top (HRP+2.5) >= 1.3 st underground
    local BELOW_UPHILL_MAX_RATE = 28  -- bounded upward slope/ramp tracking rate (st/s)
    local function computeBelowUndergroundY(anchorSurfaceY, liveSurfaceY, mobY, dist, dt)
        local d = math.clamp(tonumber(dist) or 7, 2, 45)
        local stepDt = math.clamp(tonumber(dt) or 0.016, 0, 0.25)
        local surfaceY = anchorSurfaceY

        if liveSurfaceY ~= nil then
            if surfaceY == nil then
                surfaceY = liveSurfaceY
            elseif liveSurfaceY <= surfaceY then
                -- Downhill slope: drop immediately so character never pokes above declining ground
                surfaceY = liveSurfaceY
            elseif mobY == nil or liveSurfaceY <= mobY + 1.5 then
                -- Uphill slope or multi-level cave ramp underneath the mob: rise smoothly; reject ceilings above mob
                local maxStep = math.max(0.5, BELOW_UPHILL_MAX_RATE * stepDt)
                surfaceY = math.min(liveSurfaceY, surfaceY + maxStep)
            end
        end

        if surfaceY == nil then
            local fallbackBase = (mobY or 0) - 3.0
            return fallbackBase - math.max(d, BELOW_MIN_HEAD_DEPTH), nil
        end

        -- Standing mob HRP sits ~surfaceY + 3.0; desiredY preserves melee/skill reach while
        -- hardCeilingY guarantees the character stays strictly underground on every frame.
        local desiredY = (surfaceY + 3.0) - d
        local hardCeilingY = surfaceY - BELOW_MIN_HEAD_DEPTH
        if liveSurfaceY ~= nil and (mobY == nil or liveSurfaceY <= mobY + 1.5) then
            hardCeilingY = math.min(hardCeilingY, liveSurfaceY - BELOW_MIN_HEAD_DEPTH)
        end
        local targetY = math.min(desiredY, hardCeilingY)
        if mobY ~= nil then
            targetY = math.min(targetY, mobY - BELOW_MIN_HEAD_DEPTH)
        end
        -- Avoid dipping into Void Rescue (k1112t, Y < -92) & OceanController (-95) on low ground like Hearthvale / Stag King
        if surfaceY > -90 and targetY < -90.5 then
            targetY = math.min(-90.5, hardCeilingY)
        end
        -- Inside Mossroot Grotto (Box.Min.Y = -310, Floor = -300): stay safely above -307.5 so
        -- Eldforge Void rescue (k1112t) never triggers while keeping HRP >= 3.8 st below the floor.
        if surfaceY <= -250 and surfaceY >= -305 and targetY < -307.5 then
            targetY = math.min(-307.5, hardCeilingY)
        end
        return targetY, surfaceY
    end
    ClientCtx.computeBelowUndergroundY = computeBelowUndergroundY

    local function hasRangedLOS(fromPos, targetPos, mob)
        local rp = getFarmRayParams(mob)
        if not rp then return true end
        local function clearAt(yFromOff, yToOff)
            local eyeFrom = Vector3.new(fromPos.X, fromPos.Y + yFromOff, fromPos.Z)
            local eyeTo = Vector3.new(targetPos.X, targetPos.Y + yToOff, targetPos.Z)
            local delta = eyeTo - eyeFrom
            if delta.Magnitude < 1.5 then return true end
            local hit = Workspace:Raycast(eyeFrom, delta, rp)
            if not hit then return true end
            return (hit.Position - eyeTo).Magnitude <= 2.4
        end
        -- Check standard eye height first, then upper bow/cast height so low hill lips never block ranged shots.
        return clearAt(1.6, 1.6) or clearAt(3.0, 2.8)
    end
    local AIRBORNE_BOSS_ANIM_IDS = {
        ["87627014876711"]  = true, -- Dragon Fly
        ["134746320276788"] = true, -- Dragon Soar
        ["108719166311410"] = true, -- Dragon FlyBreath
        ["92477200347676"]  = true, -- Dragon FlySpit
        ["99772788304967"]  = true, -- Dragon Dive
    }
    local function isTargetAirborne(mob, mPos, farmRp)
        if not mob or not mob.Parent then return false, nil end
        if type(ClientCtx.isCeilingAmbushMob) == "function" and ClientCtx.isCeilingAmbushMob(mob) then
            return false, nil
        end
        if not isBossModel(mob) then return false, nil end
        local mRoot = mob:FindFirstChild("HumanoidRootPart") or mob.PrimaryPart
        if mRoot then
            local dfp = mRoot:FindFirstChild("DragonFlyPos")
            local dfr = mRoot:FindFirstChild("DragonFlyRot")
            if (dfp and dfp.Enabled ~= false) or (dfr and dfr.Enabled ~= false) then
                return true, "constraint:DragonFly"
            end
        end
        local mHum = mob:FindFirstChildOfClass("Humanoid")
        local mAnim = mHum and mHum:FindFirstChildOfClass("Animator")
        if mAnim and type(mAnim.GetPlayingAnimationTracks) == "function" then
            local okTr, trs = pcall(mAnim.GetPlayingAnimationTracks, mAnim)
            if okTr and type(trs) == "table" then
                for _, tr in ipairs(trs) do
                    local animObj = tr and tr.Animation
                    local aid = animObj and tostring(animObj.AnimationId or ""):match("%d+")
                    if aid and AIRBORNE_BOSS_ANIM_IDS[aid] then
                        return true, "anim:" .. aid
                    end
                end
            end
        end
        local pos = mPos or getModelPos(mob)
        if pos then
            local rp = farmRp or getFarmRayParams(mob)
            local floorY = resolveGroundSurfaceY(pos.X, pos.Z, pos.Y, rp, 2.0, 180)
            if floorY and (pos.Y - floorY) > 14.5 then
                return true, "altitude"
            end
        end
        return false, nil
    end
    ClientCtx.isTargetAirborne = isTargetAirborne

    local _smoothLookTarget, _smoothFlatLook, _smoothLookAt = nil, nil, 0
    local _belowAnchor = { mob = nil, surfaceY = nil, lastAt = 0 }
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
                -- Track turns immediately; only curve around rapidly (1440 deg/s) on sudden >145-deg flips
                -- so the character sticks tightly behind the mob without cutting straight through its body.
                if angle > math.rad(145) then
                    local maxStep = math.rad(1440) * dtL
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
        local posMode = (S.farm.posMode == "Above") and "Below" or S.farm.posMode
        local farmRp = getFarmRayParams(mob)
        local groundedNow = ClientCtx.isGroundedMovement and ClientCtx.isGroundedMovement() or false
        local bossAirborneNow = (S.farm.airborneHold == true) and isTargetAirborne(mob, mPos, farmRp)
        if mob == CombatState.holdTarget then
            CombatState.airborneHoldActive = bossAirborneNow and true or false
        end
        if bossAirborneNow and not groundedNow then
            posMode = "Below"
            dist = math.max(dist, 12)
        elseif groundedNow and posMode == "Below" then
            posMode = "Behind"
        end
        if posMode == "Kiting" then
            if isBow and S.farm.bowLongShot then
                dist = math.max(dist, 44)
            elseif isBow then
                dist = math.max(dist, 16)
            else
                dist = math.max(dist, 14)
            end
        elseif isBow and S.farm.bowLongShot and not bossAirborneNow then
            dist = math.max(dist, 44)
        end
        -- Find the real floor underneath the boss so giant/mounted/leaping bosses (e.g. Goblin Warlord,
        -- Werebear, Colossus, Beastforge Titan, Dragon) anchor ground combat to the arena floor, not mid-air HRP.
        local bossFloorY = (posMode ~= "Below")
            and resolveGroundStandingY(mPos.X, mPos.Z, mPos.Y, farmRp, 6, 120) or nil
        local bossRefY = bossFloorY or mPos.Y

        local standPos
        if posMode == "Kiting" then
            -- Dedicated Kiting mode: hold standoff band anchored to server MobHome leash
            -- with 3D Line-of-Sight + elevation parity so archers never fire into cliff walls.
            local myHrp = getHRP()
            local rawHome = mob.GetAttribute and mob:GetAttribute("MobHome") or nil
            local homePos = (typeof(rawHome) == "Vector3") and rawHome or mPos
            local away = myHrp and Vector3.new(myHrp.Position.X - mPos.X, 0, myHrp.Position.Z - mPos.Z) or nil
            local curHorizDist = away and away.Magnitude or 0
            local curVertDiff = myHrp and math.abs(myHrp.Position.Y - bossRefY) or 0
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

                local kiteRp = farmRp
                local rayOrigin = Vector3.new(mPos.X, bossRefY + 1.5, mPos.Z)

                local bestPos, bestScore = Vector3.new(mPos.X + baseDir.X * dist, bossRefY, mPos.Z + baseDir.Z * dist), math.huge
                local function evaluateRing(ringDist)
                    for _, cDir in ipairs(candidates) do
                        local cand = mPos + cDir * ringDist
                        local dHome = Vector3.new(cand.X - homePos.X, 0, cand.Z - homePos.Z).Magnitude
                        local dMe = myHrp and Vector3.new(cand.X - myHrp.Position.X, 0, cand.Z - myHrp.Position.Z).Magnitude or 0
                        -- Strongly penalize any spot outside the MobHome leash radius; prefer keeping near home
                        local leashPenalty = (dHome > maxLeash) and ((dHome - maxLeash) * 12 + 200) or (dHome * 0.65)
                        local wallPenalty = 0
                        local candY = bossRefY
                        if kiteRp then
                            local wHit = Workspace:Raycast(rayOrigin, cDir * (ringDist + 1.5), kiteRp)
                            if wHit then
                                wallPenalty = 180 + math.max(0, ringDist - wHit.Distance) * 10
                            end
                            -- Ground check: keep candidate on walkable ground AND reject cliff drop-offs (>6.5 st Y diff from boss floor)
                            local gY = resolveGroundStandingY(cand.X, cand.Z, bossRefY, kiteRp, 7, 120)
                            if not gY then
                                wallPenalty = wallPenalty + 160
                            else
                                candY = gY
                                local elevDiff = math.abs(candY - bossRefY)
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
        elseif posMode == "Below" then
            -- If a cave ambush spider is still perched upside-down on the ceiling (AmbushState = Perch/Crawl/Warn),
            -- stand on the real cave floor underneath it (never mid-air) so SpiderAmbush "Spot" has clear LOS to drop it.
            local perchedCeiling = type(ClientCtx.isCeilingAmbushMob) == "function" and ClientCtx.isCeilingAmbushMob(mob)
            if perchedCeiling then
                _belowAnchor.mob = nil; _belowAnchor.surfaceY = nil
                local floorY = resolveGroundSurfaceY(mPos.X, mPos.Z, mPos.Y, farmRp, 2, 140)
                if floorY then
                    standPos = Vector3.new(mPos.X, floorY + 3.0, mPos.Z)
                else
                    local myHrp = getHRP()
                    standPos = Vector3.new(mPos.X, myHrp and myHrp.Position.Y or (mPos.Y - 12), mPos.Z)
                end
            else
                local mobNameLow = tostring(mob:GetAttribute("MobType") or mob.Name):lower()
                local isXmasBoss = mobNameLow:find("coalgrin", 1, true) ~= nil or mobNameLow:find("krampus", 1, true) ~= nil
                -- Floor-locked underground positioning: probes the real floor underneath the mob's actual position
                -- so jumping/flying bosses never lift us into mid-air AND multi-level cave ramps never trap us below.
                -- Center directly beneath Coalgrin/Krampus (0 horiz offset) so short-reach weapons (Daggers) always hit!
                local tx = isXmasBoss and mPos.X or (mPos.X - flatLook.X * 1.6)
                local tz = isXmasBoss and mPos.Z or (mPos.Z - flatLook.Z * 1.6)
                local surfAtMob   = resolveGroundSurfaceY(mPos.X, mPos.Z, mPos.Y, farmRp, 1.5, 140)
                local surfAtStand = resolveGroundSurfaceY(tx, tz, mPos.Y, farmRp, 1.5, 140)
                local liveSurf
                if surfAtMob and ((not surfAtStand) or (surfAtMob - surfAtStand) > 3.5) then
                    -- Offset behind mob stepped off a narrow cave stair/ledge; center under the mob's solid floor.
                    tx, tz = mPos.X, mPos.Z
                    liveSurf = surfAtMob
                elseif surfAtMob and surfAtStand then
                    liveSurf = math.min(surfAtMob, surfAtStand)
                else
                    liveSurf = surfAtMob or surfAtStand
                end
                if not liveSurf then
                    local myHrp = getHRP()
                    if myHrp then
                        liveSurf = resolveGroundSurfaceY(myHrp.Position.X, myHrp.Position.Z, myHrp.Position.Y, farmRp, 2.0, 140)
                    end
                end
                local anchorY, dtBelow
                if _belowAnchor.mob ~= mob then
                    anchorY = liveSurf
                    dtBelow = 0.016
                else
                    anchorY = _belowAnchor.surfaceY
                    dtBelow = nowT - (_belowAnchor.lastAt or nowT)
                end
                -- Keep melee weapons (e.g. Daggers) strictly within hit reach under Coalgrin/Krampus (~6.8 st vertical, head still 1.3 st underground)
                -- while Auto Dodge Boss AoE sidesteps red circles radially before detonation.
                local effDist = dist
                local belowY, nextSurf = computeBelowUndergroundY(anchorY, liveSurf, mPos.Y, effDist, dtBelow)
                _belowAnchor.mob = mob
                _belowAnchor.surfaceY = nextSurf
                _belowAnchor.lastAt = nowT
                standPos = Vector3.new(tx, belowY, tz)
            end
        elseif posMode == "Stand Front" then
            _belowAnchor.mob = nil; _belowAnchor.surfaceY = nil
            standPos = Vector3.new(mPos.X + flatLook.X * dist, bossRefY, mPos.Z + flatLook.Z * dist)
        else -- "Behind"
            _belowAnchor.mob = nil; _belowAnchor.surfaceY = nil
            standPos = Vector3.new(mPos.X - flatLook.X * dist, bossRefY, mPos.Z - flatLook.Z * dist)
        end

        -- For Behind / Stand Front / Kiting, keep standPos out of walls and ALWAYS snapped to real ground
        if posMode ~= "Below" and farmRp then
            -- 1. Wall clearance check at grounded player chest height from boss toward standPos
            local horizOffset = Vector3.new(standPos.X - mPos.X, 0, standPos.Z - mPos.Z)
            if horizOffset.Magnitude > 0.5 then
                local rayStart = Vector3.new(mPos.X, bossRefY + 1.5, mPos.Z)
                local wallHit = Workspace:Raycast(rayStart, horizOffset, farmRp)
                if wallHit then
                    local safeDist = math.max(2.2, wallHit.Distance - 1.6)
                    local dirH = horizOffset.Unit
                    standPos = Vector3.new(mPos.X + dirH.X * safeDist, standPos.Y, mPos.Z + dirH.Z * safeDist)
                end
            end

            -- 2. Ground snap: unconditionally snap downward onto real floor (up to 120 st below tall/mounted bosses)
            local groundY = resolveGroundStandingY(standPos.X, standPos.Z, bossRefY, farmRp, 7, 120)
            if groundY then
                standPos = Vector3.new(standPos.X, groundY, standPos.Z)
            elseif bossFloorY then
                standPos = Vector3.new(standPos.X, bossFloorY, standPos.Z)
            else
                local myHrp = getHRP()
                if myHrp then
                    standPos = Vector3.new(standPos.X, math.min(standPos.Y, myHrp.Position.Y), standPos.Z)
                end
            end
        end

        if posMode == "Below" then
            -- Full 3D lookAt straight toward the mob (pitched up when Below)
            local toMob = mPos - standPos
            if toMob.Magnitude < 0.05 then
                return CFrame.new(standPos)
            end
            local flatDiff = Vector3.new(toMob.X, 0, toMob.Z)
            if flatDiff.Magnitude < 0.15 then
                return CFrame.lookAt(standPos, mPos, flatLook)
            end
            return CFrame.lookAt(standPos, mPos)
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
        if type(ClientCtx.setSwimHold) == "function" then
            ClientCtx.setSwimHold("Combat", false)
        end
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
        local wasAirborneHold = (CombatState.airborneHoldActive == true)
        CombatState.airborneHoldActive = false
        CombatState.holdTarget = nil
        CombatState.combatAimPos = nil
        CombatState._hoverLockCF = nil
        if keepPosition and prevHoldActive and not wasAirborneHold then return end
        _belowAnchor.mob = nil
        _belowAnchor.surfaceY = nil
        _belowAnchor.lastAt = 0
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
        if ClientCtx.resetTransitSpeedCap then ClientCtx.resetTransitSpeedCap() end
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
            if S.xmas then
                S.xmas.autoCycle = false
                S.xmas.autoFarmKeys = false
                S.xmas.autoEnterRift = false
                S.xmas.autoRiftMobs = false
                S.xmas.autoSnowCotton = false
            end
            if S.quests then
                S.quests.autoStoryQuest = false
                S.quests.autoBossBounty = false
            end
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

        if category == "hub-ordered" or category == "normal gameplay" or category == "void-rescue" then
            if category == "void-rescue" then
                clearCombatHold()
                if not movement.lastNoticeAt or (now - movement.lastNoticeAt) > 5 then
                    movement.lastNoticeAt = now
                    notify("Movement Safety", "Void rescue detected — resuming route from spawn.", 3)
                end
            end
            lastWrittenCF, lastWrittenRoot = nil, nil
            lastWriteInfo.at, lastWriteInfo.vel, lastWriteInfo.renderPos, lastWriteInfo.mode = nil, nil, nil, nil
            movement.lastAction = "IGNORED_" .. category:upper():gsub("[ %-]", "_")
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

        local closureOk = _G.__ClientMoveReportStats and _G.__ClientMoveReportStats.closureReady == true
        local isDegraded = (not closureOk) and ((qState == "DEGRADED") or (ClientCtx.MovementCallbackStats and ClientCtx.MovementCallbackStats.active == true and qReady == false))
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
        local maxBackoffSpd = tonumber(ClientCtx.MaxSafeSpeed) or 65
        local curSpeed = math.min(math.clamp(tonumber(S.ui and S.ui.glideSpeed) or maxBackoffSpd, 5, maxBackoffSpd),
            math.clamp(tonumber(S.player and S.player.flySpeed) or maxBackoffSpd, 5, maxBackoffSpd))
        movement.speedCap = math.max(math.min(48, maxBackoffSpd), math.min(movement.speedCap or curSpeed, curSpeed * 0.75))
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
                local active = (isAnyFarmActive() or (S.quests and (S.quests.autoStoryQuest or (S.quests.autoBossBounty and CombatState.activeBountyMob) or (S.quests.autoGuildBoard and CombatState.activeHuntMob))) or (S.kaitun and S.kaitun.enabled and CombatState.activeHuntMob ~= nil) or (S.gather and S.gather.enabled)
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
                local active = (isAnyFarmActive() or (S.quests and (S.quests.autoStoryQuest or (S.quests.autoBossBounty and CombatState.activeBountyMob) or (S.quests.autoGuildBoard and CombatState.activeHuntMob))) or (S.kaitun and S.kaitun.enabled and CombatState.activeHuntMob ~= nil) or (S.gather and S.gather.enabled)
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

    local _mobileFallbackNotified = false
    local function armCombatMovementGuard()
            CombatState.movement.guardUntil = os.clock() + 10
            if ClientCtx.MovementCallbackStats and not ClientCtx.MovementCallbackStats.ready then reportGuardReady=false end
            if not reportGuardReady then
                reportGuardReady = type(ClientCtx.ensureNamecallHook) == "function" and ClientCtx.ensureNamecallHook(true)
                if not reportGuardReady then
                    -- If closure hooks are installed (e.g. mobile/Delta where getconnections is partial),
                    -- ALSO require upvalue remote-proxy coverage on StandStill/MoveWatch/DriftGuard
                    -- so StandStillK2511p's task.spawn loop cannot leak CreepReportK2511p.
                    local closureOk = _G.__ClientMoveReportStats and _G.__ClientMoveReportStats.closureReady == true
                    local installedHooks = _G.__ClientMoveReportStats and _G.__ClientMoveReportStats.installed or {}
                    local sStats = ClientCtx.StealthStats
                    local cov = sStats and sStats.upvalueCoverage or {}
                    local function checkUpvals()
                        local standOk = cov.StandStillK2511p and cov.StandStillK2511p.state == "PATCHED"
                        local driftOk = cov.DriftGuardK2511j and cov.DriftGuardK2511j.state == "PATCHED"
                        local moveOk = (cov.MoveWatchK2611h and cov.MoveWatchK2611h.state == "PATCHED") or installedHooks["MoveWatchK2611h/send"] == true
                        return standOk and driftOk and moveOk
                    end
                    local upvalsOk = checkUpvals()
                    if closureOk and not upvalsOk and type(ClientCtx.installStealthGuard) == "function" then
                        pcall(ClientCtx.installStealthGuard, true)
                        cov = (ClientCtx.StealthStats and ClientCtx.StealthStats.upvalueCoverage) or {}
                        upvalsOk = checkUpvals()
                    end
                    if closureOk and upvalsOk then
                        reportGuardReady = true
                        if not _mobileFallbackNotified then
                            _mobileFallbackNotified = true
                            notify("Mobile Compatibility", "Closure + remote-proxy guard active (callback quarantine partial) — Auto Farm allowed.", 4)
                        end
                        return true
                    end
                    -- Fail-closed: never fall back to unguarded Grounded/MoveTo movement because
                    -- MoveWatchK2611h and StandStillK2511p report Humanoid:MoveTo() without keyboard/touch input.
                    stopCombatAndFarmSafely("GUARD_UNAVAILABLE", "movement report guard could not be installed safely on this executor")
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
        local wantActive = (isAnyFarmActive() or S.quests.autoStoryQuest or (S.quests.autoBossBounty and CombatState.activeBountyMob ~= nil) or (S.quests.autoGuildBoard and CombatState.activeHuntMob ~= nil) or (S.kaitun and S.kaitun.enabled and CombatState.activeHuntMob ~= nil) or (S.gather and S.gather.enabled))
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

        -- Auto Dodge Krampus/Coalgrin Red Circle AoE (Coal / Slam / Roll Staff-Burst):
        -- Keep hitting until ~0.38s before detonation (~75-85% full), evaluate 8 radial directions to escape ALL
        -- overlapping circles simultaneously (clamped Y >= -88), then snap right back once detonation passes.
        if type(CombatState.xmasTelegraphs) == "table" and #CombatState.xmasTelegraphs > 0 then
            if hrp.Position.Z <= 15000 or not isLocalAlive() then
                table.clear(CombatState.xmasTelegraphs)
            elseif S.xmas and (S.xmas.autoDodgeAoE or S.xmas.autoCycle or S.xmas.autoRiftMobs or S.xmas.autoKrampus or S.xmas.autoCoalgrin) then
                local srvNow = Workspace:GetServerTimeNow()
                local dp = destCF.Position
                local imminent = {}
                local insideAny = false
                local primaryPos, primarySafeR = nil, 0
                for i = #CombatState.xmasTelegraphs, 1, -1 do
                    local tg = CombatState.xmasTelegraphs[i]
                    if srvNow > (tg.detonateAt + 0.22) then
                        table.remove(CombatState.xmasTelegraphs, i)
                    elseif srvNow >= (tg.detonateAt - 0.38) then
                        local cPos = tg.pos
                        if tg.boss and tg.boss.Parent then
                            cPos = getModelPos(tg.boss) or cPos
                        end
                        if typeof(cPos) == "Vector3" then
                            local safeR = (tg.r or 12) + 5.5
                            table.insert(imminent, { pos = cPos, safeR = safeR })
                            local dx = dp.X - cPos.X
                            local dz = dp.Z - cPos.Z
                            local fd = math.sqrt(dx * dx + dz * dz)
                            if fd < safeR then
                                insideAny = true
                                if safeR > primarySafeR then
                                    primarySafeR = safeR
                                    primaryPos = cPos
                                end
                            end
                        end
                    end
                end
                if insideAny and primaryPos then
                    local bestCand, bestClear = nil, -math.huge
                    local stepR = primarySafeR + 2.0
                    local dodgeY = math.max(dp.Y - 2.0, -88)
                    for k = 0, 7 do
                        local ang = k * (math.pi * 0.25)
                        local cx = primaryPos.X + math.cos(ang) * stepR
                        local cz = primaryPos.Z + math.sin(ang) * stepR
                        local minClear = math.huge
                        for _, im in ipairs(imminent) do
                            local ddx = cx - im.pos.X
                            local ddz = cz - im.pos.Z
                            local clr = math.sqrt(ddx * ddx + ddz * ddz) - im.safeR
                            if clr < minClear then minClear = clr end
                        end
                        if minClear > bestClear then
                            bestClear = minClear
                            bestCand = Vector3.new(cx, dodgeY, cz)
                        end
                    end
                    if bestCand then
                        local rot = destCF - destCF.Position
                        destCF = CFrame.new(bestCand) * rot
                    end
                end
            end
        end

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
        local hoverMode = (S.farm.posMode == "Below" or S.farm.posMode == "Above" or CombatState.airborneHoldActive == true)
        local preVelY = hrp.AssemblyLinearVelocity.Y
        local isOnGround = (not Enum or not Enum.Material or hum.FloorMaterial ~= Enum.Material.Air)
        if hoverMode then
            if type(ClientCtx.releaseFallExemption) == "function" then
                ClientCtx.releaseFallExemption()
            end
            if type(ClientCtx.setSwimHold) == "function" then
                ClientCtx.setSwimHold("Combat", true)
            else
                ClientCtx.setPhysicsHold("Combat", true)
            end
            setFarmNoclip(true)
        else
            releaseCombatHover()
            -- Never zero Y velocity in grounded combat: doing so at 60 FPS cancels gravity and causes mid-air hovering.
            hrp.AssemblyLinearVelocity = Vector3.new(0, math.min(preVelY, 0), 0)
        end
        hrp.AssemblyAngularVelocity = Vector3.zero

        -- Combat always uses bounded steps inside the empirically verified safe band (Premium <=65 st/s, Free <=25 st/s).
        local maxCombatSpd = tonumber(ClientCtx.MaxSafeSpeed) or 65
        local speed = math.clamp(tonumber(S.ui.glideSpeed) or maxCombatSpd, 5, maxCombatSpd)
        if hoverMode then
            speed = math.min(speed, math.clamp(tonumber(S.player.flySpeed) or math.min(52, maxCombatSpd), 5, maxCombatSpd))
        elseif S.farm.movementGuard then
            speed = math.min(speed, maxCombatSpd)
        end
        if CombatState.movement.speedCap then
            local lastCorrAt = CombatState.movement.lastCorrectionAt or 0
            if (nowRender - lastCorrAt) >= 10 then
                CombatState.movement.speedCap = nil
            else
                speed = math.min(speed, CombatState.movement.speedCap)
            end
        end
        -- Velocity feedforward: lead moving targets slightly so Behind stays locked to their back instead of trailing.
        local targetVelFlat = Vector3.zero
        local holdMob = CombatState.holdTarget
        if holdMob and not hoverMode then
            local mRoot = holdMob:FindFirstChild("HumanoidRootPart") or holdMob.PrimaryPart
            if mRoot and mRoot:IsA("BasePart") then
                local okV, mv = pcall(function() return mRoot.AssemblyLinearVelocity end)
                if okV and typeof(mv) == "Vector3" then
                    targetVelFlat = Vector3.new(mv.X, 0, mv.Z)
                    if targetVelFlat.Magnitude > 0.5 then
                        local lead = targetVelFlat * 0.08
                        if lead.Magnitude > 3.0 then lead = lead.Unit * 3.0 end
                        local leadPos = destCF.Position + lead
                        local leadRp = getFarmRayParams(holdMob)
                        local leadGroundY = resolveGroundStandingY(leadPos.X, leadPos.Z, destCF.Position.Y, leadRp, 5, 120)
                        if leadGroundY then
                            leadPos = Vector3.new(leadPos.X, leadGroundY, leadPos.Z)
                        end
                        destCF = CFrame.lookAt(leadPos, leadPos + destCF.LookVector)
                    end
                end
            end
        end
        local preWritePos = hrp.Position
        local flatErr = Vector3.new(destCF.Position.X - preWritePos.X, 0, destCF.Position.Z - preWritePos.Z).Magnitude
        local vertErr = math.abs(destCF.Position.Y - preWritePos.Y)
        local inDeadband = (not hoverMode) and S.farm.movementGuard and isOnGround and flatErr <= 0.15 and vertErr <= 0.8
        local stepDt = math.clamp((tonumber(dt) == tonumber(dt) and tonumber(dt)) or 0, 0.001, 0.06)
        local nextCF
        local hoverUsedVelocity = false
        if hoverMode then
            -- Dedicated 3D Swim-Fly hover writer (matches Safe Glide & Fly):
            -- uses AssemblyLinearVelocity (<=65 st/s) while chasing/moving, and zero-velocity anchor when arrived.
            local aimPos = (holdMob and getModelPos(holdMob)) or (destCF.Position + destCF.LookVector * 10)
            local function buildHoverFaceCF(pos)
                local toAim = aimPos - pos
                if toAim.Magnitude < 0.05 then return CFrame.new(pos) end
                local flatTo = Vector3.new(toAim.X, 0, toAim.Z)
                if flatTo.Magnitude < 0.15 then
                    local fallbackUp = Vector3.new(destCF.LookVector.X, 0, destCF.LookVector.Z)
                    if fallbackUp.Magnitude < 0.05 then fallbackUp = Vector3.new(0, 0, -1) end
                    return CFrame.lookAt(pos, aimPos, fallbackUp.Unit)
                end
                return CFrame.lookAt(pos, aimPos)
            end
            local diff = destCF.Position - preWritePos
            local rem = diff.Magnitude
            hrp.AssemblyAngularVelocity = Vector3.zero
            if rem > 0.35 then
                local dir = diff / rem
                local stepSpeed = math.min(speed, rem / stepDt)
                local vel = dir * stepSpeed
                local nextPos = preWritePos + vel * stepDt
                nextCF = buildHoverFaceCF(nextPos)
                if type(ClientCtx.recordHubCommand) == "function" then
                    pcall(ClientCtx.recordHubCommand, "combat", preWritePos, nextPos)
                end
                CombatState.movement.maxStepStuds = math.max(CombatState.movement.maxStepStuds, stepSpeed * stepDt)
                hrp.CFrame = buildHoverFaceCF(preWritePos)
                hrp.AssemblyLinearVelocity = vel
                CombatState._hoverLockCF = nil
                hoverUsedVelocity = true
            else
                nextCF = buildHoverFaceCF(destCF.Position)
                hrp.AssemblyLinearVelocity = Vector3.zero
                hrp.CFrame = nextCF
                CombatState._hoverLockCF = nextCF
            end
        elseif inDeadband then
            CombatState._hoverLockCF = nil
            local lookFlat = Vector3.new(destCF.LookVector.X, 0, destCF.LookVector.Z)
            lookFlat = (lookFlat.Magnitude > 0.05) and lookFlat.Unit or hrp.CFrame.LookVector
            nextCF = CFrame.lookAt(preWritePos, preWritePos + lookFlat)
            local keepVy = math.min(preVelY, 0)
            if S.ui and S.ui.physicsMovement then
                hrp.AssemblyLinearVelocity = Vector3.new(targetVelFlat.X, keepVy, targetVelFlat.Z)
            else
                hrp.AssemblyLinearVelocity = Vector3.new(0, keepVy, 0)
            end
            hrp.AssemblyAngularVelocity = Vector3.zero
            hrp.CFrame = nextCF
        else
            CombatState._hoverLockCF = nil
            nextCF = ClientCtx.stepMovementCF(hrp.CFrame, destCF, dt, speed)
            CombatState.movement.maxStepStuds = math.max(CombatState.movement.maxStepStuds, (nextCF.Position - hrp.Position).Magnitude)
            if type(ClientCtx.recordHubCommand) == "function" then
                pcall(ClientCtx.recordHubCommand, "combat", preWritePos, nextCF.Position)
            end
            if ClientCtx.applyMovementStep then
                nextCF = ClientCtx.applyMovementStep(hrp, destCF, dt, speed)
                -- Keep non-hover combat strictly grounded: suppress unintended upward lift on flat ground
                -- and let gravity pull the character down onto the floor whenever airborne.
                if not hoverMode and S.ui and S.ui.physicsMovement then
                    local curV = hrp.AssemblyLinearVelocity
                    local dy = destCF.Position.Y - preWritePos.Y
                    if isOnGround and dy <= 1.2 then
                        hrp.AssemblyLinearVelocity = Vector3.new(curV.X, math.min(curV.Y, 0), curV.Z)
                    elseif (not isOnGround) and dy <= 0.6 then
                        hrp.AssemblyLinearVelocity = Vector3.new(curV.X, math.min(preVelY, curV.Y, -16), curV.Z)
                    end
                end
            else
                hrp.CFrame = nextCF
            end
        end
        lastWriteInfo.mode = (hoverMode and (hoverUsedVelocity and "PHYSICS_VELOCITY" or "CFRAME"))
            or ((S.ui and S.ui.physicsMovement) and "PHYSICS_VELOCITY" or "CFRAME")
        lastWriteInfo.renderPos = hrp.Position
        lastWriteInfo.at = nowRender
        lastWriteInfo.vel = ((hoverMode and hoverUsedVelocity) or ((not hoverMode) and S.ui and S.ui.physicsMovement)) and hrp.AssemblyLinearVelocity
            or ((stepDt > 0) and ((nextCF.Position - preWritePos) / stepDt) or Vector3.zero)
        lastWrittenCF, lastWrittenRoot = nextCF, hrp
        CombatState.holdCF = nextCF
        CInstr.push("RenderStep", hrp, hum, { expected = nextCF.Position, writer = "CombatHold" })

        CombatState.combatAimPos = CombatState.holdTarget and getBallisticAimPos(CombatState.holdTarget, S.farm.bowChargeSec) or nil
    end)
    if RunService.PreSimulation then
        regConn(RunService.PreSimulation:Connect(function()
            if not isAliveEpoch() or not prevHoldActive then return end
            local lockCF = CombatState._hoverLockCF
            if not lockCF or (S.farm.posMode ~= "Below" and S.farm.posMode ~= "Above" and CombatState.airborneHoldActive ~= true) then return end
            local hrpNow = getHRP()
            if hrpNow and hrpNow.Parent then
                hrpNow.AssemblyLinearVelocity = Vector3.zero
                hrpNow.AssemblyAngularVelocity = Vector3.zero
                hrpNow.CFrame = lockCF
            end
        end))
    end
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
                                or ((isAnyFarmActive() or (S.quests and (S.quests.autoStoryQuest or (S.quests.autoBossBounty and CombatState.activeBountyMob) or (S.quests.autoGuildBoard and CombatState.activeHuntMob))) or (S.kaitun and S.kaitun.enabled and CombatState.activeHuntMob ~= nil) or (S.gather and S.gather.enabled)) and CombatState.holdTarget == target)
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
                local isAir = (bwAir and srvNow < bwAir)
                    or (hum and (not hum.PlatformStand) and hum.FloorMaterial == Enum.Material.Air)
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
                            local stillActive = isAnyFarmActive() or S.farm.fastM1 or (S.quests and (S.quests.autoStoryQuest or (S.quests.autoBossBounty and CombatState.activeBountyMob) or (S.quests.autoGuildBoard and CombatState.activeHuntMob))) or (S.kaitun and S.kaitun.enabled and CombatState.activeHuntMob ~= nil) or (S.gather and S.gather.enabled) or (S.farm.enabled == nil and S.farm.autoSkills == true)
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

        -- 5B. Auto Race Form (Awakening V2 Half Form mastery leveling & optional V3 Full Form/Ult)
        if S.farm.autoRaceForm and type(ClientCtx.stepAutoRaceForm) == "function" then
            ClientCtx.stepAutoRaceForm(target, aimCF.Position)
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
        if target and not (S.farm.airborneHold and isTargetAirborne(target)) then
            fireCombatRotation(target)
        end
        task.wait(math.clamp(tonumber(S.farm.fastM1Rate) or 0.14, 0.05, 0.5))
    end)

    -- Hook XmasBossK0812b telegraph events (Coal / Slam circles) for precision pre-detonation dodge
    CombatState.xmasTelegraphs = {}
    task.spawn(function()
        local rem = getAddonRemote("XmasBossK0812b")
        if not rem and ReplicatedStorage then
            local ea = ReplicatedStorage:FindFirstChild("EldforgeAddons")
            local rems = ea and ea:FindFirstChild("Remotes")
            rem = rems and rems:WaitForChild("XmasBossK0812b", 15)
        end
        if rem and rem:IsA("RemoteEvent") then
            regConn(rem.OnClientEvent:Connect(function(tag, kind, v1)
                if not isAliveEpoch() or tag ~= "fx" or type(v1) ~= "table" then return end
                local srvNow = Workspace:GetServerTimeNow()
                if kind == "coal" and type(v1.pts) == "table" then
                    local r = tonumber(v1.r) or 9
                    local detAt = tonumber(v1.ti) or (srvNow + 1.3)
                    for _, pt in ipairs(v1.pts) do
                        if typeof(pt) == "Vector3" then
                            table.insert(CombatState.xmasTelegraphs, { pos = pt, r = r, detonateAt = detAt })
                        end
                    end
                elseif kind == "tele" and typeof(v1.c) == "Vector3" then
                    local r = tonumber(v1.r) or 16
                    local dur = tonumber(v1.t) or 0.9
                    table.insert(CombatState.xmasTelegraphs, { pos = v1.c, r = r, detonateAt = srvNow + dur })
                elseif kind == "staff" and typeof(v1.boss) == "Instance" then
                    -- Coalgrin Avalanche Roll spinning staff -> followed immediately by Burst (R = 26) at v1.t1
                    local r = math.max(tonumber(v1.r1) or 26, 26)
                    local endAt = tonumber(v1.t1) or (srvNow + 8.0)
                    local bPos = getModelPos(v1.boss)
                    table.insert(CombatState.xmasTelegraphs, { pos = bPos, boss = v1.boss, r = r, detonateAt = endAt })
                elseif kind == "burst" and typeof(v1.c) == "Vector3" then
                    local r = tonumber(v1.r) or 26
                    table.insert(CombatState.xmasTelegraphs, { pos = v1.c, r = r, detonateAt = srvNow + 0.15 })
                end
                while #CombatState.xmasTelegraphs > 32 do
                    table.remove(CombatState.xmasTelegraphs, 1)
                end
            end))
        end
    end)

    -- Unified combat step helper shared by BOTH MobFarm (02), AutoStoryQuest (06), AND KaitunMining (06)
    local function stepCombatAgainst(target)
        local gatherCombat = S.gather and S.gather.enabled and CombatState.gatherCombatActive
        local bountyCombat = S.quests and S.quests.autoBossBounty and CombatState.activeBountyMob ~= nil
        local guildCombat = S.quests and S.quests.autoGuildBoard and CombatState.activeHuntMob ~= nil
        local kaitunCombat = S.kaitun and S.kaitun.enabled and CombatState.activeHuntMob ~= nil
        if not (isAnyFarmActive() or S.quests.autoStoryQuest or bountyCombat or guildCombat or gatherCombat or kaitunCombat) or CombatState.playerGuardPaused or CombatState.acAlertPaused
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
                    local bActive = S.quests and S.quests.autoBossBounty and CombatState.activeBountyMob ~= nil
                    local gbActive = S.quests and S.quests.autoGuildBoard and CombatState.activeHuntMob ~= nil
                    local kActive = S.kaitun and S.kaitun.enabled and CombatState.activeHuntMob ~= nil
                    if not ((isAnyFarmActive() or S.quests.autoStoryQuest or bActive or gbActive or gActive or kActive) and not CombatState.playerGuardPaused and not CombatState.acAlertPaused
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
        local isHoverFarmMode = (S.farm.posMode == "Below" or S.farm.posMode == "Above" or CombatState.airborneHoldActive == true)
        local mobPosPre = getModelPos(target)
        local needCliffClimb = (not isHoverFarmMode) and hrp and destCF
            and ((destCF.Position.Y - hrp.Position.Y) > 6.5
                or (isRangedPre and (destCF.Position - hrp.Position).Magnitude > 8 and not hasRangedLOS(hrp.Position, mobPosPre or destCF.Position, target)))
            and (os.clock() - (CombatState._lastCliffTransitAt or 0)) >= 2.0
        local grottoCross = type(ClientCtx.isInMossrootGrottoPos) == "function" and hrp and destCF
            and (ClientCtx.isInMossrootGrottoPos(hrp.Position) ~= ClientCtx.isInMossrootGrottoPos(destCF.Position))
        local deepCaveCross = type(ClientCtx.needsDeepCaveTransit) == "function" and hrp and destCF
            and ClientCtx.needsDeepCaveTransit(hrp.Position, destCF.Position)
        if (S.farm.movementGuard or grottoCross or deepCaveCross) and hrp and destCF
            and ((destCF.Position - hrp.Position).Magnitude > approachThreshold or needCliffClimb or grottoCross or deepCaveCross)
            and type(ClientCtx.getSurfaceTransitLeg) == "function" then
            if not armCombatMovementGuard() then return false end
            if needCliffClimb then CombatState._lastCliffTransitAt = os.clock() end
            clearCombatHold()
            CombatState.approachActive = true
            local targetPos = getModelPos(target)
            local transitGoal = (needCliffClimb or isHoverFarmMode) and destCF or (targetPos and CFrame.new(targetPos) or destCF)
            local stopDist = (isRangedPre and not needCliffClimb and not grottoCross and not deepCaveCross) and math.max((tonumber(S.farm.dist) or 16) + 10, 44) or nil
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
            local bActive = S.quests and S.quests.autoBossBounty and CombatState.activeBountyMob ~= nil
            local gbActive = S.quests and S.quests.autoGuildBoard and CombatState.activeHuntMob ~= nil
            local kActive = S.kaitun and S.kaitun.enabled and CombatState.activeHuntMob ~= nil
            if not isAliveEpoch() or not isMobAlive(target) or CombatState.playerGuardPaused or CombatState.acAlertPaused or CombatState.movement.blocked
                or not (isAnyFarmActive() or S.quests.autoStoryQuest or bActive or gbActive or gActive or kActive) then return false end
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
        -- For ceiling-perched ambush spiders (AmbushState = Perch/Crawl/Warn), send the official
        -- SpiderAmbush "Spot" event from floor level so they drop down; skip for 25s if stuck > 5s.
        local isPerchedNow = type(ClientCtx.isCeilingAmbushMob) == "function" and ClientCtx.isCeilingAmbushMob(target)
        local mobPosNow = getModelPos(target)
        if isPerchedNow then
            CombatState._perchSpotAt = CombatState._perchSpotAt or setmetatable({}, { __mode = "k" })
            CombatState._perchSince  = CombatState._perchSince  or setmetatable({}, { __mode = "k" })
            local nowP = os.clock()
            if hrp and mobPosNow and (mobPosNow - hrp.Position).Magnitude <= 75 then
                if not CombatState._perchSince[target] then
                    CombatState._perchSince[target] = nowP
                end
                if (nowP - (CombatState._perchSpotAt[target] or 0)) >= 0.9 then
                    CombatState._perchSpotAt[target] = nowP
                    local saRem = type(ClientCtx.getAddonRemote) == "function" and ClientCtx.getAddonRemote("SpiderAmbush") or nil
                    if saRem and saRem:IsA("RemoteEvent") then
                        pcall(function() saRem:FireServer("Spot", target) end)
                    end
                end
                if (nowP - CombatState._perchSince[target]) > 5.0 then
                    if type(ClientCtx.CeilingPerchSkipUntil) == "table" then
                        ClientCtx.CeilingPerchSkipUntil[target] = nowP + 25
                    end
                    CombatState._perchSince[target] = nil
                    CombatState.currentTarget = nil
                    clearCombatHold()
                    return false
                end
            end
        elseif CombatState._perchSince and CombatState._perchSince[target] then
            CombatState._perchSince[target] = nil
        end

        -- For ranged weapons (Bow/Staff/Gun), allow firing while kiting up to 115 studs away.
        -- Pause all attacks/skills when a boss is airborne or out of real 3D reach while keeping underground follow active.
        CombatState.holdTarget = target
        local eqUidNow = getEquippedToolInfo() or LocalPlayer:GetAttribute("EqWeapon")
        local wCatNow = ClientCtx.getWeaponCategory(eqUidNow)
        local isRanged = (wCatNow == "Bow" or wCatNow == "Staff" or wCatNow == "Gun")
        local bossAirborne = (S.farm.airborneHold == true) and isTargetAirborne(target, mobPosNow, nil)
        CombatState.airborneHoldActive = bossAirborne and true or false
        local isHoverNow = (S.farm.posMode == "Below" or S.farm.posMode == "Above" or bossAirborne)
        local distToDest = (hrp and destCF) and (destCF.Position - hrp.Position).Magnitude or math.huge
        local distToMob = (hrp and mobPosNow) and (mobPosNow - hrp.Position).Magnitude or math.huge
        local maxMeleeReach = math.max(math.clamp(tonumber(S.farm.dist) or 9, 2, 45) + 10, 24)
        local hasClearShot = (not isRanged)
            or isHoverNow
            or distToDest <= 10
            or distToMob <= 18
            or (not hrp) or (not mobPosNow)
            or hasRangedLOS(hrp.Position, mobPosNow, target)
        local inStrikeReach
        if bossAirborne then
            inStrikeReach = false
            CombatState.currentTargetName = getMobDisplayName(target) .. " [Airborne · Following]"
        elseif isRanged then
            inStrikeReach = (mobPosNow ~= nil and distToMob <= 115)
            if not inStrikeReach then
                CombatState.currentTargetName = getMobDisplayName(target) .. " [Following]"
            end
        else
            inStrikeReach = (distToDest <= 8) and ((not mobPosNow) or distToMob <= maxMeleeReach)
            if not inStrikeReach and mobPosNow and distToMob > maxMeleeReach then
                CombatState.currentTargetName = getMobDisplayName(target) .. " [Following]"
            end
        end
        local inRange = hrp and destCF and hasClearShot and inStrikeReach
        if inRange then
            fireCombatRotation(target)
        end
        return true
    end

    -- Main Mob & Boss Farm Loop
    spawnLoop("MobFarm", function()
        local xmasBusy = ClientCtx.XmasState and ClientCtx.XmasState.busy == true
        local paused = CombatState.playerGuardPaused or CombatState.acAlertPaused or (CombatState.movement and CombatState.movement.blocked) or xmasBusy
        local riftFarmOn = (S.xmas and S.xmas.autoRiftMobs == true) and (ClientCtx.XmasState and ClientCtx.XmasState.inRift == true)
        if (not S.farm.enabled and not riftFarmOn) or paused then
            local bountyActive = S.quests and S.quests.autoBossBounty and CombatState.activeBountyMob ~= nil
            local guildActive = S.quests and S.quests.autoGuildBoard and CombatState.activeHuntMob ~= nil
            local kaitunActive = S.kaitun and S.kaitun.enabled and CombatState.activeHuntMob ~= nil
            if (not S.quests.autoStoryQuest and not bountyActive and not guildActive and not kaitunActive) or paused then
                CombatState.currentTarget = nil
                CombatState.currentTargetName = xmasBusy and ("Xmas: " .. tostring(ClientCtx.XmasState.status or "Busy"))
                    or (CombatState.acAlertPaused and "Paused (ACAlert)")
                    or (CombatState.playerGuardPaused and "Paused")
                    or ((CombatState.movement and CombatState.movement.blocked) and "Paused (Safety)")
                    or "Idle"
                clearCombatHold()
            end
            task.wait(0.2)
            return
        end
        if not isLocalAlive() or (type(ClientCtx.isCharacterDeployed) == "function" and not ClientCtx.isCharacterDeployed()) then
            clearCombatHold()
            task.wait(0.3)
            return
        end

        if S.farm.mode == "Bosses Only" and CombatState.lastActiveBossModel and not isMobAlive(CombatState.lastActiveBossModel) then
            local clearedEntry = CombatState.lastActiveBossEntry
            CombatState.lastActiveBossModel = nil
            CombatState.lastActiveBossEntry = nil
            if clearedEntry then
                CombatState.bossVisitedAt = CombatState.bossVisitedAt or {}
                CombatState.bossVisitedAt[clearedEntry.name] = os.clock()
                CombatState.bossHopCleared = CombatState.bossHopCleared or {}
                CombatState.bossHopCleared[clearedEntry.name] = true
                local hrpDone = getHRP()
                local inRiftDone = hrpDone and hrpDone.Position and hrpDone.Position.Z > 15000 or false
                local reachableDone = getReachableBosses(inRiftDone)
                if S.farm.bossAutoHop == true and not inRiftDone
                    and (#reachableDone <= 1 or allReachableBossesCleared(reachableDone, CombatState.bossHopCleared)) then
                    local lootDelay = math.clamp(tonumber(S.farm.bossAutoHopDelay) or 2.5, 0.5, 8.0)
                    if triggerBossAutoHop(clearedEntry.name .. " killed", lootDelay) then
                        return
                    end
                end
                if tostring(S.farm.bossOrder or "Priority") == "Rotation" and CombatState.bossRotationTarget == clearedEntry then
                    if #reachableDone > 1 then
                        advanceBossRotation(reachableDone, clearedEntry)
                    end
                end
            end
        end

        local target = pickFarmTarget()
        if not target then
            clearCombatHold(true)
            CombatState.currentTarget = nil
            CombatState.currentTargetName = "Scanning..."
            -- Wait For Spawn mode: stay completely stationary with zero patrol/attacks until target spawns
            if S.farm.waitForSpawn == true then
                if S.farm.mode == "Bosses Only" then
                    local cfgBosses = getConfiguredBossList()
                    local liveBossPos, liveBossName = nil, nil
                    if type(ClientCtx.findLiveTrackedBossForList) == "function" then
                        liveBossPos, liveBossName = ClientCtx.findLiveTrackedBossForList(cfgBosses)
                    end
                    local nowW = os.clock()
                    if liveBossPos and (nowW - (CombatState._lastSpawnGlideAt or 0)) >= 6.0 then
                        CombatState._lastSpawnGlideAt = nowW
                        CombatState.currentTargetName = "Boss Spawned -> " .. tostring(liveBossName or "Boss")
                        CombatState.approachActive = true
                        local lastScanW = 0
                        moveToCFrame(CFrame.new(liveBossPos.X, liveBossPos.Y + 3, liveBossPos.Z), false, function()
                            if not isAliveEpoch() or not isAnyFarmActive() or CombatState.playerGuardPaused or CombatState.acAlertPaused or CombatState.movement.blocked then
                                return false
                            end
                            local nt = os.clock()
                            if (nt - lastScanW) >= 0.3 then
                                lastScanW = nt
                                if pickFarmTarget() ~= nil then return false end
                            end
                            return true
                        end)
                        CombatState.approachActive = false
                    else
                        local labelWait = (#cfgBosses == 1 and cfgBosses[1] and cfgBosses[1].name) or "Boss"
                        local cdSuffix = ""
                        if #cfgBosses == 1 and cfgBosses[1] and type(ClientCtx.getBossTrackerCooldownText) == "function" then
                            local txt = ClientCtx.getBossTrackerCooldownText(cfgBosses[1].name, cfgBosses[1].id)
                            if type(txt) == "string" and txt ~= "" then cdSuffix = " (" .. txt .. ")" end
                        end
                        CombatState.currentTargetName = "Waiting spawn -> " .. tostring(labelWait) .. cdSuffix
                        task.wait(0.25)
                    end
                elseif S.farm.mode == "Specific Mob" then
                    CombatState.currentTargetName = "Waiting spawn -> " .. tostring(S.farm.specificMob or "Mob")
                    task.wait(0.25)
                elseif S.farm.mode == "Selected Zone" then
                    CombatState.currentTargetName = "Waiting spawn (" .. tostring(S.farm.selectedZone or "Zone") .. ")"
                    task.wait(0.25)
                elseif S.farm.mode == "Guild Hunt / Bounty" then
                    local qm = CombatState.activeBountyMob or CombatState.activeHuntMob or "Target"
                    CombatState.currentTargetName = "Waiting spawn -> " .. tostring(qm)
                    task.wait(0.25)
                else
                    CombatState.currentTargetName = "Waiting spawn..."
                    task.wait(0.25)
                end
                return
            end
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
            elseif S.farm.mode == "Bosses Only" or S.farm.bossRoute then
                local hrpNow = getHRP()
                local inSnowRift = hrpNow and hrpNow.Position and hrpNow.Position.Z > 15000 or false
                local reachable = getReachableBosses(inSnowRift)
                if #reachable == 0 then
                    CombatState.bossRotationTarget = nil
                    -- Dynamic bosses without static coordinates (e.g. Bandit Duelist) fall back to zone patrol
                    local patrolBoss = nil
                    if not inSnowRift then
                        for _, b in ipairs(getConfiguredBossList()) do
                            if b.zone and b.zone ~= "XmasRift" and b.zone ~= "Sea" then
                                patrolBoss = b
                                break
                            end
                        end
                    end
                    if patrolBoss and type(ClientCtx.patrolMissingMob) == "function" then
                        CombatState.currentTargetName = "Patrolling -> " .. tostring(patrolBoss.name)
                        CombatState.approachActive = true
                        local okP, foundP = pcall(ClientCtx.patrolMissingMob, patrolBoss.id, nil, patrolBoss.zone, false)
                        CombatState.approachActive = false
                        if not okP then error(foundP) end
                        if not foundP then
                            CombatState.currentTargetName = "No spawn route: " .. tostring(patrolBoss.name)
                            task.wait(0.5)
                        end
                    else
                        CombatState.currentTargetName = inSnowRift and "Scanning Rift bosses..." or "No reachable boss spawn"
                        task.wait(0.5)
                    end
                else
                    local bossOrder = (S.farm.mode == "Bosses Only") and tostring(S.farm.bossOrder or "Priority") or "Rotation"
                    if S.farm.bossRoute and bossOrder == "Nearest" then
                        bossOrder = "Rotation"
                    end
                    local now = os.clock()
                    CombatState.bossVisitedAt = CombatState.bossVisitedAt or {}
                    local function distToBossPos(pos)
                        if not (pos and hrpNow and hrpNow.Position and pos.X) then return math.huge end
                        local dx = pos.X - hrpNow.Position.X
                        local dy = (pos.Y or 0) - hrpNow.Position.Y
                        local dz = pos.Z - hrpNow.Position.Z
                        return math.sqrt(dx * dx + dy * dy + dz * dz)
                    end
                    local routeBoss, routePos, routeDist = nil, nil, math.huge
                    if bossOrder == "Rotation" then
                        local idx = tonumber(CombatState.bossRotationIdx) or 0
                        local curTarget = CombatState.bossRotationTarget
                        local matchedIdx = nil
                        if curTarget then
                            for i, item in ipairs(reachable) do
                                if item.boss == curTarget then matchedIdx = i; break end
                            end
                        end
                        if matchedIdx then
                            local dCur = distToBossPos(reachable[matchedIdx].pos)
                            if dCur <= 35 and #reachable > 1 then
                                CombatState.bossVisitedAt[curTarget.name] = now
                                idx = (matchedIdx % #reachable) + 1
                            else
                                idx = matchedIdx
                            end
                        else
                            idx = (idx % #reachable) + 1
                        end
                        CombatState.bossRotationIdx = idx
                        local chosen = reachable[idx]
                        routeBoss, routePos = chosen.boss, chosen.pos
                        routeDist = distToBossPos(routePos)
                        CombatState.bossRotationTarget = routeBoss
                    elseif bossOrder == "Priority" then
                        CombatState.bossRotationTarget = nil
                        local recheckCooldown = 35
                        local chosen = nil
                        for _, item in ipairs(reachable) do
                            local d = distToBossPos(item.pos)
                            if d <= 35 then
                                CombatState.bossVisitedAt[item.boss.name] = now
                            end
                        end
                        for _, item in ipairs(reachable) do
                            local visitedAt = CombatState.bossVisitedAt[item.boss.name]
                            if not visitedAt or (now - visitedAt) >= recheckCooldown then
                                chosen = item
                                break
                            end
                        end
                        if not chosen then
                            local oldestAt = math.huge
                            for _, item in ipairs(reachable) do
                                local visitedAt = CombatState.bossVisitedAt[item.boss.name] or -math.huge
                                if visitedAt < oldestAt then
                                    oldestAt = visitedAt
                                    chosen = item
                                end
                            end
                        end
                        if chosen then
                            routeBoss, routePos = chosen.boss, chosen.pos
                            routeDist = distToBossPos(routePos)
                        end
                    else
                        CombatState.bossRotationTarget = nil
                        for _, item in ipairs(reachable) do
                            local d = distToBossPos(item.pos)
                            if d <= 35 then
                                CombatState.bossVisitedAt[item.boss.name] = now
                            end
                            if d < routeDist then
                                routeDist, routePos, routeBoss = d, item.pos, item.boss
                            end
                        end
                        if routeBoss and routeDist <= 35 and #reachable > 1 then
                            local bestAlt, bestAltPos, bestVisited = nil, nil, math.huge
                            for _, item in ipairs(reachable) do
                                if item.boss ~= routeBoss then
                                    local visitedAt = CombatState.bossVisitedAt[item.boss.name] or -math.huge
                                    if visitedAt < bestVisited then
                                        bestVisited = visitedAt
                                        bestAlt = item.boss
                                        bestAltPos = item.pos
                                    end
                                end
                            end
                            if bestAlt and bestAltPos then
                                routeBoss, routePos, routeDist = bestAlt, bestAltPos, distToBossPos(bestAltPos)
                            end
                        end
                    end

                    if not routeBoss or not routePos then
                        CombatState.currentTargetName = "No boss spawn data"
                        task.wait(0.5)
                    elseif routeDist <= 35 and #reachable == 1 then
                        if S.farm.mode == "Bosses Only" and S.farm.bossAutoHop == true and S.farm.bossAutoHopEmpty == true and not inSnowRift then
                            local streamWaitEnd = os.clock() + 1.0
                            local spotted = nil
                            while os.clock() < streamWaitEnd and isAliveEpoch() and isAnyFarmActive() do
                                spotted = pickFarmTarget()
                                if spotted then break end
                                task.wait(0.15)
                            end
                            if not spotted then
                                triggerBossAutoHop(tostring(routeBoss.name) .. " not spawned", 0.3)
                            end
                        else
                            CombatState.currentTargetName = "Waiting respawn -> " .. tostring(routeBoss.name)
                            task.wait(0.5)
                        end
                    else
                        local labelPrefix = (bossOrder == "Rotation")
                            and ("Rotating (%d/%d) -> "):format(CombatState.bossRotationIdx or 1, #reachable)
                            or "Traveling -> "
                        CombatState.currentTargetName = labelPrefix .. tostring(routeBoss.name)
                        CombatState.approachActive = true
                        local lastScanAt = 0
                        moveToCFrame(CFrame.new(routePos.X, routePos.Y + 3, routePos.Z), false, (S.farm.mode == "Festive Mobs (Xmas)") and function()
                            if not isAliveEpoch() or not isAnyFarmActive() or CombatState.playerGuardPaused or CombatState.acAlertPaused or CombatState.movement.blocked then
                                return false
                            end
                            local nowT = os.clock()
                            if (nowT - lastScanAt) >= 0.4 then
                                lastScanAt = nowT
                                if pickFarmTarget() ~= nil then return false end
                            end
                            return true
                        end or nil)
                        CombatState.approachActive = false
                        -- Allow StreamingEnabled a short window to stream the boss model in before marking empty
                        local streamWait = (S.farm.bossAutoHop == true) and 1.1 or 0.6
                        local streamWaitEnd = os.clock() + streamWait
                        local spotted = nil
                        while os.clock() < streamWaitEnd and isAliveEpoch() and isAnyFarmActive() do
                            spotted = pickFarmTarget()
                            if spotted then break end
                            task.wait(0.15)
                        end
                        if not spotted then
                            CombatState.bossVisitedAt[routeBoss.name] = os.clock()
                            CombatState.bossHopCleared = CombatState.bossHopCleared or {}
                            CombatState.bossHopCleared[routeBoss.name] = true
                            if S.farm.mode == "Bosses Only" and S.farm.bossAutoHop == true and S.farm.bossAutoHopEmpty == true and not inSnowRift
                                and allReachableBossesCleared(reachable, CombatState.bossHopCleared) then
                                triggerBossAutoHop("All selected bosses empty", 0.3)
                            elseif bossOrder == "Rotation" and #reachable > 1 then
                                advanceBossRotation(reachable, routeBoss)
                            end
                        end
                    end
                end
            elseif S.farm.mode == "Festive Mobs (Xmas)" then
                -- No festive Xmas mob currently in scan range: patrol overworld zones instead of hitting regular mobs
                local zones = ELD.ZONES or {}
                if #zones > 0 then
                    CombatState.xmasZonePatrolIdx = ((tonumber(CombatState.xmasZonePatrolIdx) or 0) % #zones) + 1
                    local z = zones[CombatState.xmasZonePatrolIdx]
                    if z and z.center then
                        CombatState.currentTargetName = "Seeking Xmas -> " .. tostring(z.name or "Zone")
                        CombatState.approachActive = true
                        local gy = ClientCtx.findGroundY(z.center.X, z.center.Z, (z.center.Y or 80) + 250)
                        local lastScanAt = 0
                        moveToCFrame(CFrame.new(z.center.X, gy + 4, z.center.Z), false, function()
                            if not isAliveEpoch() or not isAnyFarmActive() or S.farm.mode ~= "Festive Mobs (Xmas)"
                                or CombatState.playerGuardPaused or CombatState.acAlertPaused or CombatState.movement.blocked then
                                return false
                            end
                            local nowT = os.clock()
                            if (nowT - lastScanAt) >= 0.35 then
                                lastScanAt = nowT
                                if pickFarmTarget() ~= nil then return false end
                            end
                            return true
                        end)
                        CombatState.approachActive = false
                        task.wait(0.25)
                    else
                        task.wait(0.3)
                    end
                else
                    task.wait(0.35)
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

        if S.farm.mode == "Bosses Only" then
            local matchedEntry = findMatchingBossEntry(target)
            if matchedEntry then
                CombatState.lastActiveBossModel = target
                CombatState.lastActiveBossEntry = matchedEntry
                if not (matchedEntry.x and matchedEntry.z) then
                    local livePos = getModelPos(target)
                    if livePos and livePos.Z <= 15000 then
                        CombatState.dynamicBossCoords = CombatState.dynamicBossCoords or {}
                        CombatState.dynamicBossCoords[matchedEntry.id] = { X = livePos.X, Y = livePos.Y, Z = livePos.Z }
                    end
                end
            end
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

        local threshold = tonumber(S.farm.instaKillThreshold) or 90
        if threshold ~= threshold then threshold = 90 end
        threshold = math.clamp(threshold, 5, 100)
        local mlIk = tostring(mob:GetAttribute("MobType") or mob.Name):lower()
        if mlIk:find("coalgrin", 1, true) or mlIk:find("krampus", 1, true) then
            -- Ensure >= 8% damage dealt (> 3% ContribMin) so Victory Candy & boss drops always register
            threshold = math.min(threshold, 92)
        end
        local addonHP = tonumber(mob:GetAttribute("AddonHP"))
        local addonMaxHP = tonumber(mob:GetAttribute("AddonMaxHP"))
        local hpCur = (addonHP and addonMaxHP and addonMaxHP > 0) and addonHP or hum.Health
        local hpMax = (addonHP and addonMaxHP and addonMaxHP > 0) and addonMaxHP or hum.MaxHealth
        local hpPct = (hpMax > 0) and ((hpCur / hpMax) * 100) or 100
        local damaged = (hpMax > 0 and hpCur < hpMax) or (hum.MaxHealth > 0 and hum.Health < hum.MaxHealth)
        local thresholdMet = (threshold >= 100) or (damaged and hpPct <= threshold)

        if not thresholdMet then
            record.recovering, record.remaining, record.waitForClear = false, 0, false
            record.lastNetOwner = false
            record.armed = down
            return false, ("Waiting HP <= %d%% (now %.0f%%)"):format(math.floor(threshold + 0.5), math.clamp(hpPct, 0, 100))
        end

        -- Fast trigger: when we actually hold network ownership of the mob (from launch, knockback,
        -- parry, SimulationRadius, or stagger) and HP is at/below threshold, fire immediately.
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
            local bountyActive = S.quests and S.quests.autoBossBounty and CombatState.activeBountyMob ~= nil
            local kaitunActive = S.kaitun and S.kaitun.enabled and CombatState.activeHuntMob ~= nil
            local farming = isAnyFarmActive() or S.quests.autoStoryQuest or bountyActive or kaitunActive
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
                    table.insert(record.connections, hum.HealthChanged:Connect(changed))
                    for _, attribute in ipairs({ "AddonHP", "Ragdoll", "SE_Stun", "QA_StunUntil", "Stagger", "Staggered", "StaggerUntil", "Launched", "Airborne", "Knockback" }) do
                        table.insert(record.connections, target:GetAttributeChangedSignal(attribute):Connect(changed))
                    end
                end
                local shouldWrite, waitReason = observeInstaKillRecovery(target, hum, record)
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
                    or waitReason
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

    -- ========================================================================
    -- AUTO RACE FORM CONTROLLER (HALF FORM V2 MASTERY + OPTIONAL FULL FORM V3)
    -- Verified against PlaceVersion 9046 HalfFormK1512hf / FullFormV3K1612v3
    -- ========================================================================
    do
        local hfDataCached = nil
        local v3DataCached = nil
        local lastToggleAt = -10
        local lastEvolveAt = -10
        local lastUltAt = -10
        local lastUnawakenedWarn = false

        local DEFAULT_MASTERY_XP = { 0, 5, 15, 30, 50 }

        local function loadRaceFormModules()
            if hfDataCached == nil and ReplicatedStorage and type(ReplicatedStorage.FindFirstChild) == "function" then
                local rs = ReplicatedStorage:FindFirstChild("RojoShared")
                local hfMod = rs and rs:FindFirstChild("HalfFormDataK1512hf")
                if hfMod then
                    local ok, mod = pcall(require, hfMod)
                    hfDataCached = (ok and type(mod) == "table") and mod or false
                else
                    hfDataCached = false
                end
            end
            if v3DataCached == nil and ReplicatedStorage and type(ReplicatedStorage.FindFirstChild) == "function" then
                local rs = ReplicatedStorage:FindFirstChild("RojoShared")
                local v3Mod = rs and rs:FindFirstChild("FullFormV3DataK1612v3")
                if v3Mod then
                    local ok, mod = pcall(require, v3Mod)
                    v3DataCached = (ok and type(mod) == "table") and mod or false
                else
                    v3DataCached = false
                end
            end
            return (hfDataCached or nil), (v3DataCached or nil)
        end

        local function fmtSecs(sec)
            sec = math.max(0, math.ceil(tonumber(sec) or 0))
            if sec >= 60 then
                return ("%d:%02d"):format(math.floor(sec / 60), sec % 60)
            end
            return tostring(sec) .. "s"
        end

        local function getRaceFormStatus()
            local hfData, v3Data = loadRaceFormModules()
            local hfAttr = (hfData and type(hfData.Attr) == "table") and hfData.Attr or {}
            local v3Attr = (v3Data and type(v3Data.Attr) == "table") and v3Data.Attr or {}

            local attrAwakened = hfAttr.Awakened or "HalfFormAwakenedK1512hf"
            local attrBlood    = hfAttr.Blood    or "HFBloodK1512hf"
            local attrReadyAt  = hfAttr.ReadyAt  or "HFReadyAtK1512hf"
            local attrMastery  = hfAttr.Mastery  or "HFMasteryK1512hf"
            local attrXP       = hfAttr.MasteryXP or "HFMasteryXPK1512hf"
            local attrHalfForm = hfAttr.Form     or "HalfFormK1512hf"
            local attrUntil    = hfAttr.Until    or "HFUntilK1512hf"
            local attrV3Charge = v3Attr.Charge   or "FFV3ChargeK1612v3"
            local attrUltUsed  = v3Attr.UltUsed  or "FFV3UltUsedK1612v3"
            local attrFullForm = "FullFormK1512ff"
            local attrV3Unlock = "FullFormUnlockedK1512ff"

            local barMax = 100
            if hfData and type(hfData.Bar) == "function" then
                local okB, bar = pcall(hfData.Bar)
                if okB and type(bar) == "table" and tonumber(bar.Max) then
                    barMax = tonumber(bar.Max)
                end
            end
            local v3ChargeMax = (v3Data and type(v3Data.Charge) == "table" and tonumber(v3Data.Charge.Max)) or 100
            local noFury = true
            if hfData and hfData.NoFuryK1712hv ~= nil then
                noFury = (hfData.NoFuryK1712hv == true)
            end
            local xpTable = (hfData and type(hfData.MasteryXP) == "table") and hfData.MasteryXP or DEFAULT_MASTERY_XP

            local char = getChar()
            local srvNow = (Workspace and type(Workspace.GetServerTimeNow) == "function") and Workspace:GetServerTimeNow() or os.clock()
            local race = tostring(LocalPlayer:GetAttribute("Race") or "Unknown")
            local formName = race
            if hfData and type(hfData.Of) == "function" then
                local okF, fDef = pcall(hfData.Of, race)
                if okF and type(fDef) == "table" and type(fDef.Name) == "string" and fDef.Name ~= "" then
                    formName = fDef.Name
                end
            end

            local awakened   = (LocalPlayer:GetAttribute(attrAwakened) == true)
            local v3Unlocked = (LocalPlayer:GetAttribute(attrV3Unlock) == true)
            local mastery    = math.max(1, math.floor(tonumber(LocalPlayer:GetAttribute(attrMastery)) or 1))
            local xp         = math.max(0, math.floor(tonumber(LocalPlayer:GetAttribute(attrXP)) or 0))
            local nextXp     = (mastery < 5) and tonumber(xpTable[mastery + 1]) or nil
            local blood      = tonumber(LocalPlayer:GetAttribute(attrBlood)) or 0
            local readyAt    = tonumber(LocalPlayer:GetAttribute(attrReadyAt)) or 0
            local readyIn    = math.max(0, readyAt - srvNow)
            local charge     = tonumber(LocalPlayer:GetAttribute(attrV3Charge)) or 0

            local inHalf   = char ~= nil and type(char:GetAttribute(attrHalfForm)) == "string"
            local inFull   = char ~= nil and type(char:GetAttribute(attrFullForm)) == "string"
            local ultUsed  = char ~= nil and char:GetAttribute(attrUltUsed) == true
            local formUntil = (char and tonumber(char:GetAttribute(attrUntil))) or 0
            local timeLeft = (inHalf or inFull) and math.max(0, formUntil - srvNow) or 0

            local xpPart = nextXp and ("%d/%d XP"):format(xp, nextXp) or "MAX"
            local mode = tostring(S.farm.raceFormMode or "Half Form (V2)")
            local stateText
            if not awakened then
                stateText = ("%s · Not Awakened (Vessa)"):format(race)
            elseif inFull then
                stateText = ("%s V3 · %s left%s"):format(race, fmtSecs(timeLeft), ultUsed and "" or " · Ult Ready")
            elseif inHalf then
                stateText = ("%s (M%d · %s) · Active %s"):format(formName, mastery, xpPart, fmtSecs(timeLeft))
            elseif S.farm.raceFormStopAtM5 and mastery >= 5 then
                stateText = ("%s (M%d · %s) · Done"):format(formName, mastery, xpPart)
            elseif mode == "Full Form (V3)" then
                if not v3Unlocked then
                    stateText = ("%s V3 · Locked (M%d · %s)"):format(race, mastery, xpPart)
                elseif noFury and blood < (barMax - 0.05) then
                    stateText = ("%s V3 · Blood %d%%"):format(race, math.floor(math.clamp(blood / barMax, 0, 1) * 100))
                elseif (not noFury) and charge < (v3ChargeMax - 0.05) then
                    stateText = ("%s V3 · Need Half Form + Charge %d%%"):format(race, math.floor(math.clamp(charge / v3ChargeMax, 0, 1) * 100))
                else
                    stateText = ("%s V3 · Ready"):format(race)
                end
            elseif readyIn > 0 then
                stateText = ("%s (M%d · %s) · CD %s"):format(formName, mastery, xpPart, fmtSecs(readyIn))
            elseif (not noFury) and blood < (barMax - 0.05) then
                stateText = ("%s (M%d · %s) · Fury %d%%"):format(formName, mastery, xpPart, math.floor(math.clamp(blood / barMax, 0, 1) * 100))
            else
                stateText = ("%s (M%d · %s) · Ready"):format(formName, mastery, xpPart)
            end

            return {
                awakened = awakened,
                v3Unlocked = v3Unlocked,
                race = race,
                formName = formName,
                mastery = mastery,
                xp = xp,
                nextXp = nextXp,
                inHalf = inHalf,
                inFull = inFull,
                ultUsed = ultUsed,
                timeLeft = timeLeft,
                readyIn = readyIn,
                blood = blood,
                bloodMax = barMax,
                charge = charge,
                chargeMax = v3ChargeMax,
                noFury = noFury,
                remoteV3Name = (v3Data and type(v3Data.Remote) == "string") and v3Data.Remote or "FullFormV3K1612v3",
                stateText = stateText,
            }
        end

        local function hasCombatTargetForRaceForm(hintTarget, char, hrp, srvNow)
            if hintTarget and isMobAlive(hintTarget) then
                local mp = getModelPos(hintTarget)
                if mp and hrp and (mp - hrp.Position).Magnitude <= 65 then
                    return hintTarget, mp
                end
            end
            for _, cand in ipairs({ CombatState.currentTarget, CombatState.holdTarget }) do
                if cand and isMobAlive(cand) then
                    local mp = getModelPos(cand)
                    if mp and hrp and (mp - hrp.Position).Magnitude <= 65 then
                        return cand, mp
                    end
                end
            end
            if hrp then
                local mobs = getAllMobs(48)
                local best, bestPos, bestD = nil, nil, math.huge
                for _, m in ipairs(mobs) do
                    local mp = getModelPos(m)
                    if mp then
                        local d = (mp - hrp.Position).Magnitude
                        if d < bestD then best, bestPos, bestD = m, mp, d end
                    end
                end
                local combatUntil = char and tonumber(char:GetAttribute("CombatUntil")) or 0
                if best and (srvNow < combatUntil or bestD <= 32) then
                    return best, bestPos
                end
            end
            return nil, nil
        end

        local function stepAutoRaceForm(hintTarget, hintAimPos)
            if not S.farm.autoRaceForm or ClientCtx.IsFreeEdition then
                lastUnawakenedWarn = false
                return false
            end
            if not isAliveEpoch() or not isLocalAlive() then return false end
            local xmasBusy = ClientCtx.XmasState and ClientCtx.XmasState.busy == true
            if CombatState.playerGuardPaused or CombatState.acAlertPaused or (CombatState.movement and CombatState.movement.blocked) or xmasBusy then
                return false
            end
            local char = getChar()
            local hrp = getHRP(char)
            if not char or not hrp or char:GetAttribute("Deployed") == false then return false end

            local st = getRaceFormStatus()
            if not st.awakened then
                if not lastUnawakenedWarn then
                    lastUnawakenedWarn = true
                    notify("Race Form", "Race Form (V2) is not awakened yet — complete Vessa the Blood Seer / Sleeping Blood first.", 5)
                end
                return false
            end
            lastUnawakenedWarn = false

            local now = os.clock()
            local srvNow = (Workspace and type(Workspace.GetServerTimeNow) == "function") and Workspace:GetServerTimeNow() or now
            local mode = tostring(S.farm.raceFormMode or "Half Form (V2)")
            local liveMob, liveMobPos = hasCombatTargetForRaceForm(hintTarget, char, hrp, srvNow)
            local aimPos = (typeof(hintAimPos) == "Vector3" and hintAimPos) or liveMobPos or (hrp.Position + hrp.CFrame.LookVector * 20)

            -- Never toggle OFF while transformed; in Full Form, optionally cast the V3 Ult once.
            if st.inFull then
                if S.farm.autoFullFormUlt ~= false and not st.ultUsed and liveMob ~= nil and (now - lastUltAt) >= 1.5 then
                    local v3Rem = getAddonRemote(st.remoteV3Name)
                    if v3Rem and v3Rem:IsA("RemoteEvent") then
                        lastUltAt = now
                        pcall(function() v3Rem:FireServer("ult", aimPos) end)
                        return true
                    end
                end
                return false
            end

            if S.farm.raceFormStopAtM5 == true and st.mastery >= 5 then
                return false
            end

            local combatOk = (S.farm.raceFormCombatOnly == false) or (liveMob ~= nil)
            if not combatOk then return false end

            local wantV3 = (mode == "Full Form (V3)" or mode == "Smart (V3 + V2)")
            local v3Ready = st.v3Unlocked and (
                (st.noFury and st.blood >= (st.bloodMax - 0.05))
                or ((not st.noFury) and st.inHalf and st.charge >= (st.chargeMax - 0.05))
            )

            -- Upgrade straight to Full Form (V3) when unlocked and full blood/charge
            if wantV3 and v3Ready and (now - lastEvolveAt) >= 2.0 then
                local v3Rem = getAddonRemote(st.remoteV3Name)
                if v3Rem and v3Rem:IsA("RemoteEvent") then
                    lastEvolveAt = now
                    pcall(function() v3Rem:FireServer("evolve") end)
                    return true
                end
            end

            if st.inHalf then return false end

            -- Activate Half Form (V2) when off cooldown (and blood full only if NoFuryK1712hv is ever turned off)
            local wantV2 = (mode == "Half Form (V2)" or mode == "Smart (V3 + V2)")
            local v2Ready = (st.readyIn <= 0) and (st.noFury or st.blood >= (st.bloodMax - 0.05))
            if wantV2 and v2Ready and (now - lastToggleAt) >= 2.0 then
                local hfRem = getAddonRemote("HalfFormK1512hf")
                if hfRem and hfRem:IsA("RemoteEvent") then
                    lastToggleAt = now
                    pcall(function() hfRem:FireServer("toggle") end)
                    return true
                end
            end
            return false
        end

        ClientCtx.getRaceFormStatus = getRaceFormStatus
        ClientCtx.stepAutoRaceForm  = stepAutoRaceForm

        spawnLoop("AutoRaceForm", function()
            if not S.farm.autoRaceForm or ClientCtx.IsFreeEdition then
                lastUnawakenedWarn = false
                task.wait(0.8)
                return
            end
            pcall(stepAutoRaceForm, CombatState.currentTarget, CombatState.combatAimPos)
            task.wait(0.45)
        end)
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
end)() end
