-- ============================================================================
-- BEVERLY HUB: ELDFORGE — 02 COMBAT, MOB/BOSS FARM, SKILLS & INSTAKILL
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
        currentTargetName  = "None",
        activeHuntMob      = nil,   -- Populated by 06 Guild Board / Boss Bounty
        activeBountyMob    = nil,
        playerGuardPaused  = false, -- Populated by 08 PlayerGuard
        inSkyHeal          = false,
        killsSession       = 0,
        lastSkillCastAt    = {},
        lastFastM1At       = 0,
        lastHeavyAt        = 0,
        lastBowHoldAt      = 0,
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

    -- Equip weapon automatically if character doesn't hold one
    local _lastEquipTry = 0
    local function ensureWeaponEquipped()
        if not S.farm.autoEquip then return end
        local char = getChar()
        if not char then return end
        if char:FindFirstChildOfClass("Tool") then return end
        if (os.clock() - _lastEquipTry) < 1.2 then return end
        _lastEquipTry = os.clock()

        local bp = LocalPlayer:FindFirstChildOfClass("Backpack")
        if not bp then return end
        local bestTool = nil
        for _, t in ipairs(bp:GetChildren()) do
            if t:IsA("Tool") then
                local low = (tostring(t:GetAttribute("UID") or t.Name)):lower()
                if not low:find("pickaxe") and not low:find("axe") and not low:find("rod") then
                    bestTool = t
                    break
                end
            end
        end
        if bestTool then
            local tm = getToolManager()
            if tm and type(tm.equipTool) == "function" then
                pcall(tm.equipTool, LocalPlayer, bestTool)
            else
                local hum = getHum(char)
                if hum then pcall(hum.EquipTool, hum, bestTool) end
            end
        end
    end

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

        local bestMob, bestScore = nil, math.huge
        for _, mob in ipairs(getAllMobs(maxRange)) do
            local mt = tostring(mob:GetAttribute("MobType") or mob.Name)
            local dn = getMobDisplayName(mob)
            local mtLow, dnLow = mt:lower(), dn:lower()

            local allowed = true
            if mode == "Bosses Only" then
                allowed = isBossModel(mob)
            elseif mode == "Selected Zone" then
                allowed = (getMobZoneName(mob):lower() == tostring(S.farm.selectedZone or ""):lower())
            elseif desiredName and desiredName ~= "" then
                allowed = (mtLow == desiredName) or (dnLow == desiredName) or (mtLow:find(desiredName, 1, true) ~= nil)
            end

            if allowed then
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

    -- Farm Position Geometry
    local function computeFarmTargetCF(mob)
        local mPos = getModelPos(mob)
        if not mPos then return nil end
        local mHrp = mob:FindFirstChild("HumanoidRootPart") or mob.PrimaryPart
        local look = (mHrp and mHrp:IsA("BasePart")) and mHrp.CFrame.LookVector or Vector3.new(0, 0, -1)
        local flatLook = Vector3.new(look.X, 0, look.Z)
        flatLook = (flatLook.Magnitude > 0.05) and flatLook.Unit or Vector3.new(0, 0, -1)

        local dist = math.clamp(tonumber(S.farm.dist) or 7, 2, 45)
        local posMode = S.farm.posMode
        local standPos
        if posMode == "Above" then
            standPos = mPos + Vector3.new(0, dist, 0)
        elseif posMode == "Below" then
            standPos = mPos - Vector3.new(0, dist, 0)
        elseif posMode == "Stand Front" then
            standPos = mPos + flatLook * dist
        else -- "Behind"
            standPos = mPos - flatLook * dist
        end
        return CFrame.lookAt(standPos, mPos)
    end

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
        local safeCF = CFrame.new(hrp.Position.X, hrp.Position.Y + 135, hrp.Position.Z)
        local resumeAt = tonumber(S.farm.resumePct) or 80
        while isAliveEpoch() and S.farm.enabled and S.farm.skyHeal do
            hum = getHum()
            hrp = getHRP()
            if not hum or not hrp or hum.Health <= 0 then break end
            if ((hum.Health / hum.MaxHealth) * 100) >= resumeAt then
                break
            end
            hum.PlatformStand = true
            hrp.AssemblyLinearVelocity = Vector3.zero
            hrp.CFrame = safeCF
            task.wait(0.1)
        end
        CombatState.inSkyHeal = false
        if hum and hum.Parent then hum.PlatformStand = false end
        return true
    end

    -- Unified Combat Action Dispatcher across Weapons / Bows / Staffs / Brawler / Spirit / Race / Art
    local function getAimCFForTarget(target)
        local tPos = getModelPos(target)
        if tPos then
            return CFrame.new(tPos)
        end
        local hrp = getHRP()
        return hrp and (hrp.CFrame * CFrame.new(0, 0, -25)) or CFrame.new()
    end

    local function fireCombatRotation(target)
        if not target or not isLocalAlive() then return end
        local Events = getEvents()
        if not Events or not Events.Combat then return end

        ensureWeaponEquipped()
        local uid, _ = getEquippedToolInfo()
        if not uid then uid = tostring(LocalPlayer:GetAttribute("EqWeapon") or "brawler") end
        local cat = getWeaponCategory(uid)
        local aimCF = getAimCFForTarget(target)
        local now = os.clock()

        -- 1. Primary Attack (Bow / Staff / Gun / Melee)
        if S.farm.autoAttack or S.farm.fastM1 then
            local baseRate = (cat == "Bow") and 0.65 or 0.32
            local rate = S.farm.fastM1 and math.clamp(tonumber(S.farm.fastM1Rate) or 0.14, 0.05, 0.6) or baseRate
            if (now - CombatState.lastFastM1At) >= rate then
                CombatState.lastFastM1At = now
                if cat == "Bow" then
                    if not CombatState._bowBusy then
                        CombatState._bowBusy = true
                        local holdSec = S.farm.fastM1 and 0.32 or 0.50
                        pcall(function()
                            Events.Combat:Fire({ action = "fire", content = uid, args = { doAction = "hold", mouseHit = aimCF } })
                        end)
                        task.delay(holdSec, function()
                            CombatState._bowBusy = false
                            if isAliveEpoch() then
                                local freshCF = target and target.Parent and getAimCFForTarget(target) or aimCF
                                pcall(function()
                                    Events.Combat:Fire({ action = "fire", content = uid, args = { doAction = "release", mouseHit = freshCF } })
                                end)
                            end
                        end)
                    end
                elseif cat == "Staff" or cat == "Gun" then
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

        -- 2. Heavy / Critical / Staff Special / Bow StrongShoot
        if S.farm.autoHeavy and (now - CombatState.lastHeavyAt) >= 1.65 then
            CombatState.lastHeavyAt = now
            pcall(function()
                if cat == "Bow" then
                    Events.Combat:Fire({ action = "strongShoot", content = uid, args = { state = "startup", mouseHit = aimCF } })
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
                if (now - last) >= math.max(cdGap, 1.8) then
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
            if type(waUid) == "string" and waUid ~= "" and srvNow >= waReady then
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
        if not S.farm.fastM1 or S.farm.enabled then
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

    -- Main Mob & Boss Farm Loop
    spawnLoop("MobFarm", function()
        if not S.farm.enabled or CombatState.playerGuardPaused then
            CombatState.currentTarget = nil
            CombatState.currentTargetName = "Idle"
            task.wait(0.2)
            return
        end
        if not isLocalAlive() then
            task.wait(0.3)
            return
        end
        if maybeSkyHeal() then
            return
        end

        local target = pickFarmTarget()
        CombatState.currentTarget = target
        if not target then
            CombatState.currentTargetName = "Scanning..."
            -- If Boss Route active and specific boss coords known, fly there!
            if S.farm.bossRoute and S.farm.bossTargets then
                for _, b in ipairs(ELD.BOSSES) do
                    if S.farm.bossTargets[b.id] or S.farm.bossTargets[b.name] then
                        CombatState.currentTargetName = "Traveling -> " .. b.name
                        local y = EldforgeHub.findGroundY(b.x, b.z, 550)
                        moveToCFrame(CFrame.new(b.x, y, b.z), not S.ui.safeGlide)
                        task.wait(0.5)
                        break
                    end
                end
            else
                task.wait(0.25)
            end
            return
        end

        CombatState.currentTargetName = getMobDisplayName(target)
        local destCF = computeFarmTargetCF(target)
        if destCF then
            local hrp = getHRP()
            if hrp and (hrp.Position - destCF.Position).Magnitude > 22 then
                moveToCFrame(destCF, not S.ui.safeGlide)
            elseif hrp then
                local hum = getHum()
                if hum and (S.farm.posMode == "Above" or S.farm.posMode == "Below") then
                    hum.PlatformStand = true
                end
                hrp.AssemblyLinearVelocity = Vector3.zero
                hrp.CFrame = destCF
            end
        end

        fireCombatRotation(target)
        task.wait(S.farm.fastM1 and math.clamp(tonumber(S.farm.fastM1Rate) or 0.14, 0.05, 0.3) or 0.16)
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

    local function trySetSimRadius()
        if type(setsimulationradius) == "function" then
            pcall(setsimulationradius, 1000, 1000)
        elseif type(sethiddenproperty) == "function" then
            pcall(sethiddenproperty, LocalPlayer, "SimulationRadius", 1000)
            pcall(sethiddenproperty, LocalPlayer, "MaximumSimulationRadius", 1000)
        end
    end

    spawnLoop("InstaKill", function()
        if not S.farm.instaKill then
            clearIKHighlights()
            task.wait(0.35)
            return
        end
        if not isLocalAlive() then task.wait(0.3); return end
        trySetSimRadius()

        local hrp = getHRP()
        local myPos = hrp and hrp.Position
        local activeSet = {}

        for _, mob in ipairs(getAllMobs(S.farm.scanRange or 250)) do
            local mHrp = mob:FindFirstChild("HumanoidRootPart") or mob:FindFirstChildWhichIsA("BasePart")
            if mHrp and myPos and (mHrp.Position - myPos).Magnitude <= 140 then
                local owned = true
                if type(isnetworkowner) == "function" then
                    local okOw, resOw = pcall(isnetworkowner, mHrp)
                    owned = (okOw and resOw == true)
                end

                if S.farm.instaKillVis then
                    activeSet[mob] = true
                    if not ikHighlights[mob] and countHighlights() < 24 then
                        local hl = Instance.new("Highlight")
                        hl.Name = "BeverlyIKOwned"
                        hl.FillTransparency = 0.72
                        hl.OutlineTransparency = 0.1
                        hl.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
                        hl.FillColor = owned and Color3.fromRGB(74, 222, 128) or Color3.fromRGB(248, 113, 113)
                        hl.OutlineColor = hl.FillColor
                        hl.Parent = mob
                        ikHighlights[mob] = hl
                    elseif ikHighlights[mob] then
                        local col = owned and Color3.fromRGB(74, 222, 128) or Color3.fromRGB(248, 113, 113)
                        ikHighlights[mob].FillColor = col
                        ikHighlights[mob].OutlineColor = col
                    end
                end

                if owned then
                    local hum = mob:FindFirstChildOfClass("Humanoid")
                    local mode = S.farm.instaKillMode
                    if mode == "HP Zero" or mode == "Hybrid" then
                        if hum and hum.Health > 0 then
                            pcall(function() hum.Health = 0 end)
                        end
                    end
                    if mode == "Void Drop" or (mode == "Hybrid" and hum and hum.Health > 0) then
                        pcall(function()
                            mHrp.AssemblyLinearVelocity = Vector3.new(0, -180, 0)
                            mHrp.CFrame = CFrame.new(mHrp.Position.X, -450, mHrp.Position.Z)
                        end)
                    end
                end
            end
        end

        for mob, hl in pairs(ikHighlights) do
            if not activeSet[mob] or not mob.Parent then
                pcall(function() hl:Destroy() end)
                ikHighlights[mob] = nil
            end
        end
        task.wait(0.18)
    end)

    EldforgeHub.fireCombatRotation = fireCombatRotation
    EldforgeHub.pickFarmTarget     = pickFarmTarget
    EldforgeHub.ensureWeaponEquipped = ensureWeaponEquipped
    EldforgeHub.getMobZoneName     = getMobZoneName
end
