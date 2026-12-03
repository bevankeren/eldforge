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

    -- Build skill catalog lookup once from RS.Modules.Client.Items & EldforgeAddons.SkillData
    local skillCatalog = nil
    local function getSkillCatalog()
        if skillCatalog then return skillCatalog end
        skillCatalog = {}
        local itemsDir = ReplicatedStorage:FindFirstChild("Modules")
            and ReplicatedStorage.Modules:FindFirstChild("Client")
            and ReplicatedStorage.Modules.Client:FindFirstChild("Items")
        if itemsDir then
            for _, itemFolder in ipairs(itemsDir:GetChildren()) do
                local skFolder = itemFolder:FindFirstChild("skills")
                if skFolder then
                    local list = {}
                    for _, skMod in ipairs(skFolder:GetChildren()) do
                        if skMod:IsA("ModuleScript") then
                            table.insert(list, skMod.Name)
                        end
                    end
                    skillCatalog[itemFolder.Name] = list
                end
            end
        end
        return skillCatalog
    end

    local function getEquippedClassSkillList()
        local list, seen = {}, {}
        local pd = getPlayerDataFolder()
        local eq = pd and pd:FindFirstChild("Equipment")
        local ecs = eq and eq:FindFirstChild("EquippedClassSkills")
        if ecs then
            for _, v in ipairs(ecs:GetChildren()) do
                local skName = v:IsA("ValueBase") and tostring(v.Value) or v.Name
                if skName ~= "" and not seen[skName] then
                    seen[skName] = true
                    table.insert(list, skName)
                end
            end
        end
        local ls = eq and eq:FindFirstChild("LearnedSkills")
        if ls then
            for _, v in ipairs(ls:GetChildren()) do
                local skName = v:IsA("ValueBase") and tostring(v.Value) or v.Name
                if skName ~= "" and not seen[skName] then
                    seen[skName] = true
                    table.insert(list, skName)
                end
            end
        end
        local uid = getEquippedToolInfo()
        if uid then
            local cat = getSkillCatalog()[uid]
            if cat then
                for _, skName in ipairs(cat) do
                    if not seen[skName] then
                        seen[skName] = true
                        table.insert(list, skName)
                    end
                end
            end
        end
        return list
    end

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

    local function getOtherPlayerPositions()
        local list = {}
        local plrsSvc = game:GetService("Players")
        if not plrsSvc or type(plrsSvc.GetPlayers) ~= "function" then return list end
        for _, p in ipairs(plrsSvc:GetPlayers()) do
            if p ~= LocalPlayer then
                local ch = p.Character
                local phrp = ch and ch:FindFirstChild("HumanoidRootPart")
                if phrp then
                    table.insert(list, phrp.Position)
                end
            end
        end
        return list
    end

    -- Target Scorer
    local function pickFarmTarget()
        local hrp = getHRP()
        if not hrp then return nil end
        local myPos = hrp.Position
        local maxRange = tonumber(S.farm.scanRange) or 900
        local mode = S.farm.mode
        local preferOwnership = (S.farm.instaKill == true)
        local otherPositions = preferOwnership and getOtherPlayerPositions() or nil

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
                local mPos = getModelPos(mob)
                if mPos then
                    local dist = (mPos - myPos).Magnitude
                    local hp, maxHp = getMobHP(mob)
                    local hpBonus = (maxHp > 0) and ((hp / maxHp) * 15) or 0
                    local score = dist + hpBonus
                    if preferOwnership then
                        if isMobOwned(mob) then
                            score = score - 180
                        elseif otherPositions and #otherPositions > 0 then
                            local minOther = math.huge
                            for _, oPos in ipairs(otherPositions) do
                                local od = (oPos - mPos).Magnitude
                                if od < minOther then minOther = od end
                            end
                            if minOther <= 45 and minOther < dist then
                                score = score + 140
                            elseif dist < minOther then
                                score = score - 45
                            end
                        end
                    end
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
        hrp.CFrame = nextCF
        lastWrittenCF, lastWrittenRoot = nextCF, hrp
        CombatState.holdCF = nextCF

        CombatState.combatAimPos = CombatState.holdTarget and getBallisticAimPos(CombatState.holdTarget, S.farm.bowChargeSec) or nil
    end)
    regCleanup(function()
        pcall(function() RunService:UnbindFromRenderStep(BIND_COMBAT_HOLD) end)
    end)

    -- Sky Retreat Heal
    local function maybeSkyHeal()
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
            if S.farm.instaKill and EldforgeHub.tryInstaKill then EldforgeHub.tryInstaKill(target) end
        end
        task.wait(math.clamp(tonumber(S.farm.fastM1Rate) or 0.14, 0.05, 0.5))
    end)

    -- Unified combat step helper shared by BOTH MobFarm (02) AND AutoStoryQuest (06)
    local function stepCombatAgainst(target)
        if not (S.farm.enabled or S.quests.autoStoryQuest) or CombatState.playerGuardPaused
            or S.player.flyEnabled or CombatState.movement.blocked or EldforgeHub.isMoveActive() then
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
            if S.farm.instaKill and EldforgeHub.tryInstaKill then EldforgeHub.tryInstaKill(target) end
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
            -- If Boss Route active and selected boss coords known, cycle through them!
            if S.farm.bossRoute and type(S.farm.bossTargets) == "table" then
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

    local ikLastKillAt = setmetatable({}, { __mode = "k" })
    local IKState = {
        kills = 0,
        ownedNearby = 0,
        totalNearby = 0,
        status = "Off",
        lastSimPulseAt = 0,
    }
    EldforgeHub.InstaKill = IKState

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

    local function getSafeVoidY()
        local fh = tonumber(Workspace.FallenPartsDestroyHeight)
        -- Guard against NaN (Eldforge sets FallenPartsDestroyHeight to NaN)
        if not fh or fh ~= fh or fh < -50000 then
            fh = -5000
        end
        return math.min(-2500, fh - 200)
    end

    local function executeInstaKill(mob, mHrp, hum)
        local mode = tostring(S.farm.instaKillMode or "Hybrid")
        local voidY = getSafeVoidY()

        if mode == "Void Drop" then
            if mHrp and mHrp.Parent then
                pcall(function()
                    mHrp.AssemblyLinearVelocity = Vector3.new(0, -1000, 0)
                    mHrp.AssemblyAngularVelocity = Vector3.zero
                    mHrp.CFrame = CFrame.new(mHrp.Position.X, voidY, mHrp.Position.Z)
                end)
            end
        elseif mode == "Hybrid" then
            pcall(function()
                hum.Health = 0
                hum:ChangeState(Enum.HumanoidStateType.Dead)
            end)
            task.delay(0.25, function()
                if not isAliveEpoch() or not S.farm.instaKill then return end
                if mob and mob.Parent and mHrp and mHrp.Parent and isMobAlive(mob) and isMobOwned(mob) then
                    pcall(function()
                        mHrp.AssemblyLinearVelocity = Vector3.new(0, -1000, 0)
                        mHrp.AssemblyAngularVelocity = Vector3.zero
                        mHrp.CFrame = CFrame.new(mHrp.Position.X, voidY, mHrp.Position.Z)
                    end)
                end
            end)
        else
            pcall(function()
                hum.Health = 0
                hum:ChangeState(Enum.HumanoidStateType.Dead)
            end)
        end
    end

    local function tryInstaKill(mob)
        if not S.farm.instaKill or not mob or not mob.Parent then return false end
        if not isMobAlive(mob) then return false end

        local hum = mob:FindFirstChildOfClass("Humanoid")
        local mHrp = getMobOwnerPart(mob)
        if not (hum and mHrp and hum.MaxHealth > 0 and hum.Health > 0) then return false end

        local thresh = math.clamp(tonumber(S.farm.instaKillThreshold) or 85, 10, 100)
        local hpPct = (hum.Health / hum.MaxHealth) * 100
        if thresh < 100 then
            if hpPct > thresh or hum.Health >= hum.MaxHealth then
                return false
            end
        end

        if not isMobOwned(mob) then return false end

        local now = os.clock()
        if (now - (ikLastKillAt[mob] or 0)) < 0.45 then
            return false
        end
        ikLastKillAt[mob] = now

        executeInstaKill(mob, mHrp, hum)
        IKState.kills = IKState.kills + 1
        IKState.status = "Killed " .. getMobDisplayName(mob)
        return true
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
        if not S.farm.instaKill and not S.farm.instaKillVis then
            if next(ikHighlights) ~= nil then
                clearIKHighlights()
            end
            IKState.status = "Off"
            IKState.ownedNearby = 0
            IKState.totalNearby = 0
            task.wait(0.35)
            return
        end
        if not isLocalAlive() then
            IKState.status = "Waiting character"
            task.wait(0.3)
            return
        end
        if not hasNetOwner then
            clearIKHighlights()
            IKState.status = "No isnetworkowner API"
            task.wait(1.0)
            return
        end

        claimSimulationRadius()
        local hrp = getHRP()
        local myPos = hrp and hrp.Position
        if not myPos then
            task.wait(0.25)
            return
        end

        local range = math.max(20, tonumber(S.farm.instaKillRange) or 150)
        local ownedCount = 0
        local totalCount = 0
        local killedAny = false
        local viewEntries = S.farm.instaKillVis and {} or nil

        for _, mob in ipairs(getAllMobs(range)) do
            local mHrp = getMobOwnerPart(mob)
            if mHrp then
                local dist = (mHrp.Position - myPos).Magnitude
                if dist <= range then
                    totalCount = totalCount + 1
                    local owned = isMobOwned(mob)
                    if owned then
                        ownedCount = ownedCount + 1
                        if S.farm.instaKill and tryInstaKill(mob) then
                            killedAny = true
                        end
                    end
                    if viewEntries then
                        table.insert(viewEntries, { mob = mob, dist = dist, owned = owned })
                    end
                end
            end
        end

        if viewEntries then
            syncIKHighlights(viewEntries)
        elseif next(ikHighlights) ~= nil then
            clearIKHighlights()
        end

        IKState.ownedNearby = ownedCount
        IKState.totalNearby = totalCount
        if not killedAny then
            if not S.farm.instaKill then
                IKState.status = ownedCount > 0 and "Viewing (Owned!)" or "Viewing"
            elseif ownedCount > 0 then
                IKState.status = ("Ready (<=%d%%)"):format(math.floor(tonumber(S.farm.instaKillThreshold) or 85))
            elseif totalCount > 0 then
                IKState.status = "Server-Owned (0 owned)"
            else
                IKState.status = "Scanning..."
            end
        end
        task.wait(0.12)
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
