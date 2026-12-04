-- ============================================================================
-- FLUFFY HUB: ELDFORGE — 02 COMBAT, MOB/BOSS FARM, SKILLS & INSTAKILL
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
    local matchesMobType = EldforgeHub.matchesMobType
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
    -- END EQUIPPED SKILL LIST

    -- Equip the selected weapon slot (E here), never the first numeric skill Tool.
    local _lastEquipTry, _equipCharacter, _equipUID = -math.huge, nil, nil
    local _equipData = nil
    local equipStatus = { state = "IDLE", attempts = 0 }
    EldforgeHub.WeaponEquipStatus = equipStatus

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
            if type(_equipData.func.getSkillData) == "function" then
                local ok, result = pcall(_equipData.func.getSkillData, uid)
                if ok then skill = result end
            end
            if type(_equipData.func.get) == "function" then
                local ok, result = pcall(_equipData.func.get, uid)
                if ok then item = result end
            end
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
            elseif mode == "Selected Zone" then
                allowed = (getMobZoneName(mob):lower() == tostring(S.farm.selectedZone or ""):lower())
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
    local function computeFarmTargetCF(mob)
        local mPos = getModelPos(mob)
        if not mPos then return nil end
        local mHrp = mob:FindFirstChild("HumanoidRootPart") or mob.PrimaryPart
        local look = (mHrp and mHrp:IsA("BasePart")) and mHrp.CFrame.LookVector or Vector3.new(0, 0, -1)
        local flatLook = Vector3.new(look.X, 0, look.Z)
        flatLook = (flatLook.Magnitude > 0.05) and flatLook.Unit or Vector3.new(0, 0, -1)

        local dist = math.clamp(tonumber(S.farm.dist) or 7, 2, 45)
        if S.farm.bowLongShot then
            local eqUid = getEquippedToolInfo() or LocalPlayer:GetAttribute("EqWeapon")
            if EldforgeHub.getWeaponCategory(eqUid) == "Bow" then
                dist = math.max(dist, 42)
            end
        end
        local posMode = S.farm.posMode
        if EldforgeHub.isGroundedMovement and EldforgeHub.isGroundedMovement()
            and (posMode == "Above" or posMode == "Below") then posMode = "Behind" end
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
        if EldforgeHub.resetGroundedMovement then EldforgeHub.resetGroundedMovement() end
        CombatState.movement.blocked = false
        reportGuardReady = false
        lastWrittenCF, lastWrittenRoot = nil, nil
    end

    local function resumeCombatMovementAfterCorrection(displacement, actual, expected)
        local movement = CombatState.movement
        movement.blocked = false
        movement.corrections = movement.corrections + 1
        local function xyz(v) return { x = v.X, y = v.Y, z = v.Z } end
        table.insert(movement.history, {
            time = os.clock(), displacement = displacement,
            actual = xyz(actual), expected = xyz(expected),
        })
        if #movement.history > 16 then table.remove(movement.history, 1) end
        -- Keep feature toggles and the intended target. Rebase the single writer on actual position.
        movement.lastAction = "CONTINUE_AFTER_CORRECTION"
        lastWrittenCF, lastWrittenRoot = nil, nil
        -- A displacement is evidence, not an identified server guard or kick counter.
        warn(("[Eldforge Movement] Continuing after external displacement: %.2f studs"):format(displacement))
        pcall(function()
            if type(writefile) == "function" and type(makefolder) == "function" then
                makefolder("BeverlyHub")
                makefolder("BeverlyHub/Eldforge")
                writefile("BeverlyHub/Eldforge/movement-last.json", HttpService:JSONEncode(movement))
            end
        end)
        if not movement.lastNoticeAt or os.clock()-movement.lastNoticeAt>5 then
            movement.lastNoticeAt=os.clock()
            notify("Movement continuing", "Position corrected; same target retained and bounded movement resumed.", 3)
        end
    end

    local function armCombatMovementGuard()
            CombatState.movement.guardUntil = os.clock() + 10
            if EldforgeHub.MovementCallbackStats and not EldforgeHub.MovementCallbackStats.ready then reportGuardReady=false end
            if not reportGuardReady then
                reportGuardReady = type(EldforgeHub.ensureNamecallHook) == "function" and EldforgeHub.ensureNamecallHook()
                if not reportGuardReady then
                    CombatState.movement.blocked = true
                    CombatState.movement.pauseReason = "movement report guard unavailable"
                    S.farm.enabled, S.farm.fastM1, S.quests.autoStoryQuest = false, false, false
                    clearCombatHold()
                    notify("Movement paused", "Movement report guard could not be installed; no automatic movement started.", 7)
                    return false
                end
            end
        return true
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
        if EldforgeHub.isGroundedMovement and EldforgeHub.isGroundedMovement() then
            releaseCombatHover()
            prevHoldActive = false
            lastWrittenCF, lastWrittenRoot = nil, nil
            return
        end
        local wantActive = (S.farm.enabled or S.quests.autoStoryQuest or (S.gather and S.gather.enabled))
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

        if S.farm.movementGuard and not armCombatMovementGuard() then return end

        if lastWrittenRoot == hrp and lastWrittenCF then
            local displacement = (hrp.Position - lastWrittenCF.Position).Magnitude
            CombatState.movement.maxExternalDisplacement = math.max(CombatState.movement.maxExternalDisplacement, displacement)
            if displacement > 8 then
                resumeCombatMovementAfterCorrection(displacement, hrp.Position, lastWrittenCF.Position)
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
        if EldforgeHub.applyMovementStep then
            nextCF = EldforgeHub.applyMovementStep(hrp, destCF, dt, speed)
        else
            hrp.CFrame = nextCF
        end
        lastWrittenCF, lastWrittenRoot = nextCF, hrp
        CombatState.holdCF = nextCF

        CombatState.combatAimPos = CombatState.holdTarget and getBallisticAimPos(CombatState.holdTarget, S.farm.bowChargeSec) or nil
    end)
    regCleanup(function()
        pcall(function() RunService:UnbindFromRenderStep(BIND_COMBAT_HOLD) end)
    end)

    -- Sky Retreat Heal
    local function maybeSkyHeal()
        if EldforgeHub.isGroundedMovement and EldforgeHub.isGroundedMovement() then return false end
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

        local ready, uid = ensureWeaponEquipped()
        if not ready then return end
        local cat = getWeaponCategory(uid)
        local chargeSec = math.clamp(tonumber(S.farm.bowChargeSec) or 1.40, 0.45, 1.50)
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
                                or ((S.farm.enabled or S.quests.autoStoryQuest or (S.gather and S.gather.enabled)) and CombatState.holdTarget == target))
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
        if S.farm.autoHeavy and (not CombatState._bowBusy)
            and (cat ~= "Bow" or now >= (CombatState._bowCooldownUntil or 0))
            and (now - CombatState.lastHeavyAt) >= 2.2 then
            CombatState.lastHeavyAt = now
            pcall(function()
                if cat == "Bow" then
                    Events.Combat:Fire({ action = "strongShoot", content = uid, args = { state = "startup", mouseHit = aimCF } })
                    CombatState._bowCooldownUntil = math.max(CombatState._bowCooldownUntil or 0, now + 0.18)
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
                if canAutoCastSkill(skId) and (now - last) >= math.max(cdGap, 1.8) then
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
            if type(waUid) == "string" and waUid ~= "" and canAutoCastSkill(waUid) and srvNow >= waReady then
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
            or (S.player.flyEnabled and not (EldforgeHub.isGroundedMovement and EldforgeHub.isGroundedMovement()))
            or CombatState.movement.blocked or EldforgeHub.isMoveActive() then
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
        if EldforgeHub.isGroundedMovement and EldforgeHub.isGroundedMovement() then
            releaseCombatHover()
            CombatState.holdTarget = target
            if not hrp or not destCF then return false end
            if (destCF.Position-hrp.Position).Magnitude > 4 then
                local arrived = EldforgeHub.moveToCFrame(destCF, false, function()
                    return (S.farm.enabled or S.quests.autoStoryQuest) and not CombatState.playerGuardPaused
                        and isMobAlive(target)
                end)
                if not arrived then return false end
            end
            hrp = getHRP()
            destCF = computeFarmTargetCF(target)
            if hrp and destCF and (destCF.Position-hrp.Position).Magnitude <= 8 then fireCombatRotation(target) end
            return true
        end
        -- A streamed mob can be thousands of studs away. Do not let the close-range
        -- combat writer cut a long unsupported chord through the map to reach it.
        if S.farm.movementGuard and hrp and destCF and (destCF.Position - hrp.Position).Magnitude > 80
            and type(EldforgeHub.getSurfaceTransitLeg) == "function" then
            if not armCombatMovementGuard() then return false end
            clearCombatHold()
            CombatState.approachActive = true
            local targetPos = getModelPos(target)
            local arrived = targetPos and EldforgeHub.moveToCFrame(CFrame.new(targetPos), false)
            CombatState.approachActive = false
            if not arrived or not isAliveEpoch() or not isMobAlive(target)
                or not (S.farm.enabled or S.quests.autoStoryQuest) then return false end
            hrp = getHRP()
            destCF = computeFarmTargetCF(target)
            if not hrp or not destCF then return false end
            if (destCF.Position - hrp.Position).Magnitude > 80 then return true end
        end
        -- Close-range target geometry, offsets and attack scheduling stay unchanged.
        CombatState.holdTarget = target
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
            -- A specific species may be outside the scan radius or not streamed.
            -- Reuse the verified spawner/zone patrol instead of waiting forever.
            if S.farm.mode == "Specific Mob" then
                local wanted = tostring(S.farm.specificMob or "")
                if wanted == "" then
                    CombatState.currentTargetName = "Select a specific mob"
                    task.wait(0.25)
                elseif type(EldforgeHub.patrolMissingMob) ~= "function" then
                    CombatState.currentTargetName = "Waiting patrol service: " .. wanted
                    task.wait(0.25)
                else
                    CombatState.currentTargetName = "Seeking -> " .. wanted
                    CombatState.approachActive = true
                    local ok, foundRoute = pcall(EldforgeHub.patrolMissingMob, wanted, nil, nil, false)
                    CombatState.approachActive = false
                    if not ok then error(foundRoute) end
                    if not foundRoute then
                        CombatState.currentTargetName = "No spawn route: " .. wanted
                        task.wait(0.5)
                    end
                end
            -- If Boss Route active and selected boss coords known, cycle through them!
            elseif S.farm.bossRoute and type(S.farm.bossTargets) == "table" then
                local routeBosses = {}
                for _, b in ipairs(ELD.BOSSES or {}) do
                    if S.farm.bossTargets[b.id] == true or S.farm.bossTargets[b.name] == true then
                        table.insert(routeBosses, b)
                    end
                end
                if #routeBosses > 0 then
                    CombatState.bossRouteIdx = ((tonumber(CombatState.bossRouteIdx) or 0) % #routeBosses) + 1
                    local b = routeBosses[CombatState.bossRouteIdx]
                    CombatState.currentTargetName = "Traveling -> " .. b.name
                    local y = EldforgeHub.findGroundY(b.x, b.z, 550)
                    moveToCFrame(CFrame.new(b.x, y, b.z), false)
                    task.wait(0.5)
                else
                    task.wait(0.25)
                end
            elseif S.farm.mode == "Guild Hunt / Bounty" then
                local qm = CombatState.activeBountyMob or CombatState.activeHuntMob
                if type(qm) == "string" and qm ~= "" and type(EldforgeHub.patrolMissingMob) == "function" then
                    EldforgeHub.patrolMissingMob(qm, nil, nil, false)
                else
                    task.wait(0.25)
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
    EldforgeHub.InstaKill = IKState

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
        if type(EldforgeHub.getStatVal) == "function" then
            for _, key in ipairs({ "XP", "Level" }) do
                local ok, value = pcall(EldforgeHub.getStatVal, key)
                if ok and type(value) == "number" and value == value then out[key] = value end
            end
        end
        local qs = EldforgeHub.QuestsState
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

    function EldforgeHub.getInstaKillReport()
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
    EldforgeHub.resetInstaKillRecovery = resetInstaKillRecovery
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

    local function observeInstaKillRecovery(mob, hum, record)
        local now = os.clock()
        local state = hum:GetState().Name
        local stun = tonumber(mob:GetAttribute("SE_Stun")) or 0
        local stunUntil = tonumber(mob:GetAttribute("QA_StunUntil")) or 0
        local stagger = mob:GetAttribute("Stagger")
        local staggered = mob:GetAttribute("Staggered")
        local staggerUntil = tonumber(mob:GetAttribute("StaggerUntil")) or 0
        local ragdoll = mob:GetAttribute("Ragdoll") == true
        local srvNow = Workspace:GetServerTimeNow()
        local isStaggered = stagger == true or (type(stagger) == "number" and stagger > 0)
            or staggered == true or (type(staggered) == "number" and staggered > 0)
            or staggerUntil > srvNow
        local down = ragdoll or stun > 0 or stunUntil > srvNow or isStaggered
            or state == "Ragdoll" or state == "FallingDown" or state == "Physics"
        local gettingUpEdge = record.lastState ~= nil and record.lastState ~= "GettingUp" and state == "GettingUp"
        local ragdollRelease = record.lastRagdoll == true and not ragdoll
        local newKnock = down and record.lastDown == false
        local earlyRise = false
        if record.armed and not record.waitForClear then
            earlyRise = sampleInstaKillRise(mob, record, now, down)
        end
        record.lastDown, record.lastState, record.lastRagdoll = down, state, ragdoll
        if record.recovering and newKnock then
            record.recovering, record.remaining, record.armed = false, 0, true
            record.waitForClear, record.poseAt = false, nil
        elseif record.armed and not record.waitForClear and (gettingUpEdge or ragdollRelease or earlyRise or not down) then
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
                or ragdollRelease and "Ragdoll release"
                or earlyRise and "Early pose rise (stun still active)" or "Stun release"
            IKState.lastTrigger, IKState.lastTriggerAt = record.trigger, now
            IKState.recoveryWindows = IKState.recoveryWindows + 1
        elseif down and not record.recovering and not record.waitForClear then
            if not record.armed then record.poseAt = nil end
            record.armed = true
            sampleInstaKillRise(mob, record, now, down)
        end
        if record.recovering and now > record.windowUntil then
            record.recovering, record.remaining = false, 0
            record.waitForClear = down
        end
        if record.waitForClear then
            record.armed = false
            if not down then record.waitForClear, record.poseAt = false, nil end
        end
        return record.recovering and record.remaining > 0 and now >= record.nextAttemptAt
    end

    local function killNearbyNPCs(onlyMob)
        pollInstaKillOutcomes()
        local result = { attempted = 0, written = 0, errors = 0, skippedLocalZero = 0, killCreditVerified = false }
        if not isAliveEpoch() or not S.farm.instaKill then
            result.status = "Off"
        elseif CombatState.playerGuardPaused or (CombatState.movement and CombatState.movement.blocked) then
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
                    for _, attribute in ipairs({ "Ragdoll", "SE_Stun", "QA_StunUntil", "Stagger", "Staggered", "StaggerUntil" }) do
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
    EldforgeHub.killNearbyNPCs = killNearbyNPCs
    EldforgeHub.regConn(RunService.Heartbeat:Connect(function()
        if not isAliveEpoch() or not S.farm.instaKill then return end
        local mob = IKState.activeTarget
        local record = mob and IKState.recovery[mob]
        if mob and mob.Parent and record and (record.armed or record.recovering) then killNearbyNPCs(mob) end
    end))
    -- END RECOVERY-GATED HP ZERO

    local function claimSimulationRadius()
        if not (S.farm.instaKill or S.farm.instaKillVis) then return end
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
                    h.Name = "FluffyIKOwned"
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

    EldforgeHub.regConn(RunService.Heartbeat:Connect(function()
        if isAliveEpoch() and (S.farm.instaKill or S.farm.instaKillVis) then
            claimSimulationRadius()
        end
    end))

    spawnLoop("InstaKill", function()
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
        if not target or not isMobAlive(target) or not isLocalAlive() or CombatState.movement.blocked or CombatState.playerGuardPaused then
            return false
        end
        stepCombatAgainst(target)
        local Events = getEvents()
        if not Events or not Events.Combat then return true end

        local ready, uid = ensureWeaponEquipped()
        if not ready then return false end
        local aimCF = getAimCFForTarget(target, 0.5)
        CombatState.combatAimPos = aimCF.Position
        if S.farm.bowAutoAim then pushPlayerAim(aimCF.Position) end

        local skills = getEquippedClassSkillList()
        table.sort(skills, function(a, b)
            return (FAST_BURST_SKILL_PRIORITY[a] or 10) < (FAST_BURST_SKILL_PRIORITY[b] or 10)
        end)
        local now = os.clock()
        for _, skId in ipairs(skills) do
            if canAutoCastSkill(skId) and (FAST_BURST_SKILL_PRIORITY[skId] or 10) < 50 then
                local last = CombatState.lastSkillCastAt[skId] or 0
                if (now - last) >= 0.45 then
                    CombatState.lastSkillCastAt[skId] = now
                    pcall(function()
                        Events.Combat:Fire({ action = skId, content = uid, args = { mouseHit = aimCF } })
                    end)
                end
            end
        end
        return true
    end

    EldforgeHub.canAutoCastSkill = canAutoCastSkill
    EldforgeHub.fireCombatRotation = fireCombatRotation
    EldforgeHub.tryInstaKill       = tryInstaKill
    EldforgeHub.clearIKHighlights  = clearIKHighlights
    EldforgeHub.burstAttackTarget  = burstAttackTarget
    EldforgeHub.stepCombatAgainst  = stepCombatAgainst
    EldforgeHub.clearCombatHold    = clearCombatHold
    EldforgeHub.resetCombatMovement = resetCombatMovement
    EldforgeHub.computeFarmTargetCF = computeFarmTargetCF
    EldforgeHub.findManualBowAimPos = findManualBowAimPos
    EldforgeHub.pickFarmTarget     = pickFarmTarget
    EldforgeHub.ensureWeaponEquipped = ensureWeaponEquipped
    EldforgeHub.getMobZoneName     = getMobZoneName
end
