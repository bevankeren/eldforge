-- ============================================================================
-- BEVERLY HUB: ELDFORGE — 04 PARRY RUNTIME, TELEGRAPHS, CLASH, QTE & HUD
-- ============================================================================
do
    local S              = EldforgeHub.S
    local ELD            = EldforgeHub.ELD
    local PE             = EldforgeHub.PE
    local isAliveEpoch   = EldforgeHub.isAliveEpoch
    local regConn        = EldforgeHub.regConn
    local regCleanup     = EldforgeHub.regCleanup
    local spawnLoop      = EldforgeHub.spawnLoop
    local getChar        = EldforgeHub.getChar
    local getHRP         = EldforgeHub.getHRP
    local getHum         = EldforgeHub.getHum
    local getModelPos    = EldforgeHub.getModelPos
    local isMobAlive     = EldforgeHub.isMobAlive
    local isLocalAlive   = EldforgeHub.isLocalAlive
    local getPingSec     = EldforgeHub.getPingSec
    local getEvents      = EldforgeHub.getEvents
    local getAddonRemote = EldforgeHub.getAddonRemote
    local getEquippedToolInfo = EldforgeHub.getEquippedToolInfo
    local notify         = EldforgeHub.notify

    local lastParryAt   = 0
    local lastDodgeAt   = 0
    local parryReleaseTok = 0
    local lastTriggeredId = nil
    local lastTriggeredClock = 0

    local hookedAnimators = setmetatable({}, { __mode = "k" })
    local hookedTracks    = setmetatable({}, { __mode = "k" })
    local hookedBosses    = setmetatable({}, { __mode = "k" })
    local activeThreats   = {} -- [attackerModel] = { expiresAt, impactAt, isHeavy, shape, center, range }

    -- ========================================================================
    -- 3D HITBOX & BOSS TELEGRAPH VISUALIZER
    -- ========================================================================
    local vizParts = {}
    local function clearVisualizers()
        for _, p in ipairs(vizParts) do
            pcall(function() p:Destroy() end)
        end
        table.clear(vizParts)
    end
    regCleanup(clearVisualizers)

    local function spawnTelegraphBox(cf, sizeVec, col, lifeSec, shapeName)
        if not S.parry.visualizer then return end
        local part = Instance.new("Part")
        part.Name = "BeverlyTelegraphViz"
        part.Anchored = true
        part.CanCollide = false
        part.CanQuery = false
        part.CanTouch = false
        part.CastShadow = false
        part.Material = Enum.Material.Neon
        part.Color = col or Color3.fromRGB(248, 113, 113)
        part.Transparency = 0.68
        part.Size = sizeVec
        part.CFrame = cf
        if shapeName == "Ball" then
            part.Shape = Enum.PartType.Ball
        elseif shapeName == "Cylinder" then
            part.Shape = Enum.PartType.Cylinder
        end
        part.Parent = Workspace
        table.insert(vizParts, part)
        task.delay(lifeSec or 0.75, function()
            pcall(function() part:Destroy() end)
        end)
    end

    -- ========================================================================
    -- THREAT GEOMETRY & RANGE CHECKER
    -- ========================================================================
    local function isIncomingThreat(attacker, maxRange, checkFacing)
        if not attacker or not attacker.Parent or attacker == getChar() then return false, 999 end
        local hrp = getHRP()
        local aPos = getModelPos(attacker)
        if not hrp or not aPos then return false, 999 end

        local range = maxRange or tonumber(S.parry.range) or 26
        local delta = hrp.Position - aPos
        local dist = delta.Magnitude
        if dist > range then return false, dist end

        if checkFacing then
            local aHrp = attacker:IsA("Model") and (attacker:FindFirstChild("HumanoidRootPart") or attacker.PrimaryPart)
            if aHrp and aHrp:IsA("BasePart") then
                local flatDelta = Vector3.new(delta.X, 0, delta.Z)
                local flatLook = Vector3.new(aHrp.CFrame.LookVector.X, 0, aHrp.CFrame.LookVector.Z)
                if flatDelta.Magnitude > 2.5 and flatLook.Magnitude > 0.05 then
                    local dot = flatDelta.Unit:Dot(flatLook.Unit)
                    if dot < -0.25 and dist > 9 then
                        return false, dist
                    end
                end
            end
        end
        return true, dist
    end

    local function computeEvadeVector(centerPos, dirVec)
        local hrp = getHRP()
        if not hrp then return Vector3.new(1, 0, 0) end
        local away = Vector3.new(hrp.Position.X - centerPos.X, 0, hrp.Position.Z - centerPos.Z)
        if dirVec and typeof(dirVec) == "Vector3" and Vector3.new(dirVec.X, 0, dirVec.Z).Magnitude > 0.05 then
            local fwd = Vector3.new(dirVec.X, 0, dirVec.Z).Unit
            local right = Vector3.new(-fwd.Z, 0, fwd.X)
            return (away:Dot(right) >= 0) and right or -right
        end
        return (away.Magnitude > 0.1) and away.Unit or Vector3.new(1, 0, 0)
    end

    -- ========================================================================
    -- EXECUTE BLOCK / PARRY / DODGE / SMART EVADE
    -- ========================================================================
    local function faceModelXZ(attacker)
        if not S.parry.faceAttacker or not attacker then return end
        local hrp = getHRP()
        local aPos = getModelPos(attacker)
        if not hrp or not aPos then return end
        local lookAt = Vector3.new(aPos.X, hrp.Position.Y, aPos.Z)
        if (lookAt - hrp.Position).Magnitude > 0.2 then
            pcall(function()
                hrp.CFrame = CFrame.lookAt(hrp.Position, lookAt)
            end)
        end
    end

    local function executeBlock(attacker, reasonTag, animIdStr)
        local now = os.clock()
        local minGap = S.parry.multiAttacker and 0.16 or 0.34
        if (now - lastParryAt) < minGap then return false end

        local Events = getEvents()
        if not Events or not Events.Combat then return false end

        local uid = getEquippedToolInfo()
        if not uid then
            uid = tostring(LocalPlayer:GetAttribute("EqWeapon") or "stone_sword")
        end

        faceModelXZ(attacker)
        lastParryAt = now
        parryReleaseTok = parryReleaseTok + 1
        local myTok = parryReleaseTok
        lastTriggeredId = animIdStr
        lastTriggeredClock = now

        pcall(function()
            Events.Combat:Fire({ action = "block", content = uid, args = { toggle = true } })
        end)

        if LocalPlayer:GetAttribute("FS_Summoned") == true then
            local addonIn = getAddonRemote("AddonInput")
            if addonIn then pcall(function() addonIn:FireServer("Spirit", "block") end) end
        end

        PE.recordOutcome(animIdStr, "BLOCK")
        PE.pushLog("PARRY", attacker and attacker.Name or "Unknown", reasonTag or "Attack", ("uid=%s"):format(uid))

        local holdSec = math.clamp((tonumber(S.parry.holdMs) or 145) / 1000, 0.08, 0.45)
        task.delay(holdSec, function()
            if not isAliveEpoch() or parryReleaseTok ~= myTok then return end
            pcall(function()
                Events.Combat:Fire({ action = "block", content = uid, args = { toggle = false } })
            end)
        end)
        return true
    end

    local function executeDodge(attacker, reasonTag, evadeVec)
        local now = os.clock()
        if (now - lastDodgeAt) < 0.38 then return false end
        local Events = getEvents()
        if not Events or not Events.Server then return false end

        local hrp = getHRP()
        if hrp and evadeVec and S.parry.smartEvade then
            local flat = Vector3.new(evadeVec.X, 0, evadeVec.Z)
            if flat.Magnitude > 0.05 then
                pcall(function()
                    hrp.CFrame = CFrame.lookAt(hrp.Position, hrp.Position + flat.Unit)
                end)
            end
        end

        lastDodgeAt = now
        pcall(function()
            Events.Server:Fire("CombatServer", "Dash", {})
        end)
        -- Safe micro step outside AoE when Smart Evade is active and vector provided
        if hrp and evadeVec and S.parry.smartEvade then
            pcall(function()
                hrp.CFrame = hrp.CFrame + evadeVec.Unit * 6.5
            end)
        end

        PE.recordOutcome(nil, "DODGE")
        PE.pushLog("DODGE", attacker and attacker.Name or "AoE", reasonTag or "Evade", "Dash+Evade")
        return true
    end

    local function respondToThreat(attacker, srcName, isHeavy, animIdStr, evadeVec)
        if not S.parry.enabled or not isLocalAlive() then return end
        local mode = S.parry.mode
        local onBlockCd = (os.clock() - lastParryAt) < 0.28

        if mode == "Dodge Only" then
            executeDodge(attacker, srcName, evadeVec)
        elseif mode == "Block Then Dodge" then
            if onBlockCd or isHeavy then
                executeDodge(attacker, srcName, evadeVec)
            else
                executeBlock(attacker, srcName, animIdStr)
            end
        elseif mode == "Smart (Cue+Evade)" then
            if isHeavy and (evadeVec or S.parry.smartEvade) then
                executeDodge(attacker, srcName, evadeVec)
            else
                executeBlock(attacker, srcName, animIdStr)
            end
        else -- "Block & Perfect"
            executeBlock(attacker, srcName, animIdStr)
        end
    end

    -- Schedule trigger respecting ping compensation, timing offset & reaction delay
    local function scheduleDefensiveResponse(attacker, srcName, windupSec, isHeavy, animIdStr, maxRange, evadeVec)
        if not S.parry.enabled then return end
        local ping = S.parry.pingComp and getPingSec() or 0
        local offset = tonumber(S.parry.timingOffset) or 0
        local react = tonumber(S.parry.reactionDelay) or 0
        -- Eldforge Perfect Block window is 0.15s before hit; trigger slightly inside active window
        local waitSec = math.max(0, (windupSec or 0) - 0.07 - (ping * 0.65) + offset + react)

        if S.parry.visualizer and attacker then
            local aPos = getModelPos(attacker)
            if aPos then
                spawnTelegraphBox(CFrame.new(aPos), Vector3.new(10, 4, 10), isHeavy and Color3.fromRGB(249, 115, 22) or Color3.fromRGB(239, 68, 68), math.clamp(waitSec + 0.25, 0.2, 1.5), "Ball")
            end
        end

        if waitSec <= 0.025 then
            local inRange = isIncomingThreat(attacker, maxRange, S.parry.hitboxCheck)
            if inRange then
                respondToThreat(attacker, srcName, isHeavy, animIdStr, evadeVec)
            end
            return
        end

        task.delay(waitSec, function()
            if not isAliveEpoch() or not S.parry.enabled then return end
            if attacker and attacker.Parent then
                if attacker.Parent == Workspace:FindFirstChild("Mobs") and not isMobAlive(attacker) then return end
            end
            local inRange = isIncomingThreat(attacker, maxRange, S.parry.hitboxCheck)
            if inRange then
                respondToThreat(attacker, srcName, isHeavy, animIdStr, evadeVec)
            end
        end)
    end

    -- ========================================================================
    -- LAYER 1: ANIMATOR.ANIMATIONPLAYED + MOBFX MARKERS HOOK
    -- ========================================================================
    local function attachTrack(model, track, isPlayer)
        if hookedTracks[track] then return end
        hookedTracks[track] = true
        if isPlayer and S.parry.ignorePlayers then return end
        if (not isPlayer) and S.parry.ignoreMobs then return end

        local animIdStr = track.Animation and PE.extractAnimDigits(track.Animation.AnimationId)
        local entry = animIdStr and PE.animDb[animIdStr] or nil
        local firedForTrack = false

        local conns = {}
        -- Listen directly to MobFx strike markers (zero-latency hit cue!)
        for markerName in pairs(PE.STRIKE_MARKERS) do
            table.insert(conns, track:GetMarkerReachedSignal(markerName):Connect(function()
                if firedForTrack or not S.parry.enabled or not isAliveEpoch() then return end
                local inRange = isIncomingThreat(model, S.parry.range, S.parry.hitboxCheck)
                if inRange then
                    firedForTrack = true
                    respondToThreat(model, (entry and entry.name or "Marker") .. ":" .. markerName, entry and entry.isHeavy or false, animIdStr)
                end
            end))
        end

        -- Early telegraph markers schedule preemptive block right before impact
        for markerName in pairs(PE.TELEGRAPH_MARKERS) do
            table.insert(conns, track:GetMarkerReachedSignal(markerName):Connect(function()
                if firedForTrack or not S.parry.enabled or not isAliveEpoch() then return end
                local len = (track.Length > 0.05) and track.Length or (entry and entry.defaultLen or 0.9)
                local rem = math.max(0.08, (len - track.TimePosition) * 0.55)
                if S.parry.verboseLog then
                    PE.pushLog("CUE", model.Name, markerName, ("est=%.0fms"):format(rem * 1000))
                end
                scheduleDefensiveResponse(model, "Cue:" .. markerName, rem, true, animIdStr, S.parry.range)
            end))
        end

        -- Fallback fraction timer if animDb entry exists & marker doesn't fire first
        if entry then
            task.spawn(function()
                local len = track.Length
                if len <= 0.05 then
                    task.wait(0.04)
                    len = track.Length
                end
                if len <= 0.05 then len = entry.defaultLen or 0.72 end
                local frac = PE.learned[animIdStr] or entry.hitFrac or 0.45
                local targetTime = math.max(0.04, (len * frac) - track.TimePosition)
                local delayT = math.max(0, targetTime - 0.07 - (S.parry.pingComp and getPingSec() * 0.65 or 0) + (tonumber(S.parry.timingOffset) or 0))
                task.wait(delayT)
                if firedForTrack or not isAliveEpoch() or not track.IsPlaying or not S.parry.enabled then return end
                local inRange = isIncomingThreat(model, S.parry.range, S.parry.hitboxCheck)
                if inRange then
                    firedForTrack = true
                    respondToThreat(model, entry.name, entry.isHeavy, animIdStr)
                end
            end)
        end

        table.insert(conns, track.Stopped:Connect(function()
            hookedTracks[track] = nil
            for _, c in ipairs(conns) do
                pcall(function() c:Disconnect() end)
            end
        end))
    end

    local function hookCombatModel(model, isPlayer)
        if not model or not model:IsA("Model") or model == getChar() then return end
        if model.Name:sub(1, 8) == "Hurtbox_" then return end

        local function bindAnimator(animator)
            if not animator or hookedAnimators[animator] then return end
            hookedAnimators[animator] = true
            regConn(animator.AnimationPlayed:Connect(function(tr)
                attachTrack(model, tr, isPlayer)
            end))
        end

        local existing = model:FindFirstChildOfClass("Animator") or model:FindFirstChildWhichIsA("Animator", true)
        if existing then bindAnimator(existing) end
        regConn(model.DescendantAdded:Connect(function(d)
            if d:IsA("Animator") then bindAnimator(d) end
        end))

        -- Layer 3B: Boss MobCastAt attribute watcher
        if not isPlayer and not hookedBosses[model] then
            hookedBosses[model] = true
            regConn(model:GetAttributeChangedSignal("MobCastAt"):Connect(function()
                if not S.parry.enabled or not isAliveEpoch() then return end
                local mt = tostring(model:GetAttribute("MobType") or model.Name)
                local key = tostring(model:GetAttribute("MobCastKey") or "Skill")
                local cueTbl = PE.BOSS_CUE_KEYS and PE.BOSS_CUE_KEYS[mt]
                local isCue = cueTbl and cueTbl[key] == true
                local inRange = isIncomingThreat(model, (S.parry.range or 26) + 12, false)
                if inRange then
                    if S.parry.verboseLog or isCue then
                        PE.pushLog("CAST", mt, key, isCue and "Heavy Cue" or "Skill Cast")
                    end
                    scheduleDefensiveResponse(model, mt .. ":" .. key, isCue and 0.42 or 0.30, isCue, nil, (S.parry.range or 26) + 12, computeEvadeVector(getModelPos(model) or Vector3.zero))
                end
            end))
        end
    end

    local function initModelHooks()
        local mobs = Workspace:FindFirstChild("Mobs")
        if mobs then
            for _, m in ipairs(mobs:GetChildren()) do hookCombatModel(m, false) end
            regConn(mobs.ChildAdded:Connect(function(m)
                task.wait(0.05)
                if isAliveEpoch() then hookCombatModel(m, false) end
            end))
        end
        local chars = Workspace:FindFirstChild("Characters")
        if chars then
            for _, c in ipairs(chars:GetChildren()) do hookCombatModel(c, true) end
            regConn(chars.ChildAdded:Connect(function(c)
                task.wait(0.05)
                if isAliveEpoch() then hookCombatModel(c, true) end
            end))
        end
    end
    initModelHooks()

    -- ========================================================================
    -- LAYER 2: ATTACKSTATE REPLICATION WATCHER + PROJECTILE SCANNER
    -- ========================================================================
    local seenWindups = {}
    spawnLoop("ParryRepWatcher", function()
        if not S.parry.enabled or not isLocalAlive() then
            task.wait(0.12)
            return
        end
        local hrp = getHRP()
        local myPos = hrp and hrp.Position
        local srvNow = Workspace:GetServerTimeNow()
        local reps = shared and shared.replications

        if myPos and type(reps) == "table" then
            for profKey, prof in pairs(reps) do
                if type(prof) == "table" and prof.data and prof.instance ~= getChar() then
                    local endsAt = tonumber(prof.data["combat.attackWindupEndsAt"]) or 0
                    local startedAt = tonumber(prof.data["combat.attackStartedAt"]) or 0
                    if endsAt > srvNow and (endsAt - srvNow) <= 0.22 and seenWindups[profKey] ~= startedAt then
                        local model = prof.instance
                        if typeof(model) == "Instance" and model:IsA("Model") then
                            local isPlr = Players:GetPlayerFromCharacter(model) ~= nil
                            if (isPlr and not S.parry.ignorePlayers) or ((not isPlr) and not S.parry.ignoreMobs) then
                                if isIncomingThreat(model, S.parry.range, S.parry.hitboxCheck) then
                                    seenWindups[profKey] = startedAt
                                    scheduleDefensiveResponse(model, "Windup", math.max(0.02, endsAt - srvNow), false, nil, S.parry.range)
                                end
                            end
                        end
                    end
                end
            end
        end

        -- Layer 4: Fast projectile watcher in EldforgeAddonsFX
        local fxFolder = Workspace:FindFirstChild("EldforgeAddonsFX")
        if fxFolder and myPos then
            for _, obj in ipairs(fxFolder:GetChildren()) do
                if obj:IsA("BasePart") then
                    local vel = obj.AssemblyLinearVelocity
                    if vel.Magnitude > 18 then
                        local toMe = myPos - obj.Position
                        local d = toMe.Magnitude
                        if d <= 28 and toMe.Magnitude > 0.1 and vel.Unit:Dot(toMe.Unit) > 0.72 then
                            local eta = d / vel.Magnitude
                            if eta <= 0.24 then
                                respondToThreat(obj, "Projectile", false, nil, computeEvadeVector(obj.Position, vel))
                                break
                            end
                        end
                    end
                end
            end
        end

        task.wait(0.04)
    end)

    -- ========================================================================
    -- LAYER 3A: EVENTS.CLIENT & ADDONFX BOSS TELEGRAPH / OUTCOME HOOKS
    -- ========================================================================
    do
        local Events = getEvents()
        if Events and Events.Client then
            pcall(function()
                regConn(Events.Client:Connect(function(kind, path)
                    if not isAliveEpoch() then return end
                    if kind == "Effects" and type(path) == "string" then
                        if path:find("PerfectBlock", 1, true) then
                            local frac = nil
                            if lastTriggeredId and PE.animDb[lastTriggeredId] and (os.clock() - lastTriggeredClock) < 1.5 then
                                frac = PE.animDb[lastTriggeredId].hitFrac
                            end
                            PE.recordOutcome(lastTriggeredId, "PERFECT_BLOCK", frac)
                            PE.pushLog("PERF-B", "LocalPlayer", "Perfect Block!", "Triggered within 0.15s")
                        elseif path:find("PerfectDodge", 1, true) then
                            PE.recordOutcome(nil, "PERFECT_DODGE")
                            PE.pushLog("PERF-D", "LocalPlayer", "Perfect Dodge!", "Triggered within 0.20s")
                        elseif path:find("BreakBlock", 1, true) then
                            PE.recordOutcome(lastTriggeredId, "MISS")
                            PE.pushLog("BREAK", "LocalPlayer", "Guard Broken", "Durability depleted")
                        end
                    end
                end))
            end)
        end

        local addonFx = getAddonRemote("AddonFx")
        if addonFx and addonFx:IsA("RemoteEvent") then
            regConn(addonFx.OnClientEvent:Connect(function(kind, actor, sub, tbl)
                if not isAliveEpoch() then return end
                if kind == "Skill" and actor == "Boss" and type(tbl) == "table" then
                    local hrp = getHRP()
                    if not hrp then return end
                    local center = tbl.pos or tbl.center or tbl.origin or (typeof(tbl.model) == "Instance" and getModelPos(tbl.model))
                    local radius = tonumber(tbl.radius or tbl.range or 18) or 18
                    local warnTime = tonumber(tbl.time or tbl.duration or tbl.delay or 0.75) or 0.75
                    local dir = tbl.dir or tbl.look

                    if typeof(center) == "Vector3" then
                        if S.parry.visualizer then
                            if sub == "warn_line" then
                                local len = tonumber(tbl.len or tbl.range or 30) or 30
                                local w = tonumber(tbl.width or 8) or 8
                                local fwd = (typeof(dir) == "Vector3" and dir.Magnitude > 0.01) and dir.Unit or Vector3.new(0, 0, -1)
                                spawnTelegraphBox(CFrame.lookAt(center + fwd * (len * 0.5), center + fwd * len), Vector3.new(w, 2, len), Color3.fromRGB(249, 115, 22), warnTime)
                            else
                                spawnTelegraphBox(CFrame.new(center), Vector3.new(radius * 2, 2.5, radius * 2), Color3.fromRGB(248, 113, 113), warnTime, "Cylinder")
                            end
                        end

                        if S.parry.enabled then
                            local flatD = Vector3.new(hrp.Position.X - center.X, 0, hrp.Position.Z - center.Z).Magnitude
                            if flatD <= (radius + 6) then
                                local evadeV = computeEvadeVector(center, dir)
                                if S.parry.verboseLog then
                                    PE.pushLog("TELE", tostring(tbl.name or sub), ("%s r=%.0f"):format(tostring(sub), radius), ("%.2fs"):format(warnTime))
                                end
                                scheduleDefensiveResponse(tbl.model, "BossWarn:" .. tostring(sub), warnTime * 0.78, true, nil, radius + 16, evadeV)
                            end
                        end
                    end
                end
            end))
        end
    end

    -- ========================================================================
    -- AUTO POWERCLASH & AUTO QTEKIT SOLVER
    -- ========================================================================
    spawnLoop("AutoClash", function()
        if not S.parry.autoClash or not isLocalAlive() then
            task.wait(0.25)
            return
        end
        local pg = LocalPlayer:FindFirstChild("PlayerGui")
        local pcGui = pg and pg:FindFirstChild("PowerClashUI")
        local char = getChar()
        local isClashing = (pcGui and pcGui.Enabled == true) or (char and char:GetAttribute("PowerClash") == true)
        if isClashing then
            local rem = ReplicatedStorage:FindFirstChild("PowerClashRemote")
            if rem then
                pcall(function() rem:FireServer("Mash") end)
                PE.hudDirty = true
            end
            local rate = math.clamp(tonumber(S.parry.clashRate) or 24, 5, 45)
            task.wait(1 / rate)
        else
            task.wait(0.15)
        end
    end)

    -- Wrap RojoClient.QteKit.Run cleanly + restore on Unload
    do
        local rc = LocalPlayer.PlayerScripts:FindFirstChild("RojoClient")
        local qteMod = rc and rc:FindFirstChild("QteKit")
        if qteMod then
            local ok, QteKit = pcall(require, qteMod)
            if ok and type(QteKit) == "table" and type(QteKit.Run) == "function" then
                local origRun = QteKit.Run
                QteKit.Run = function(opts)
                    if not isAliveEpoch() or not S.parry.autoQte then
                        return origRun(opts)
                    end
                    local cnt = (type(opts) == "table" and tonumber(opts.Count)) or 3
                    PE.pushLog("QTE", "QteKit", type(opts) == "table" and tostring(opts.Title or "Prompt") or "Prompt", ("Auto x%d"):format(cnt))
                    if S.parry.qteInstant then
                        if type(opts) == "table" and type(opts.OnStep) == "function" then
                            for i = 1, cnt do
                                pcall(opts.OnStep, i, true)
                                task.wait(0.06)
                            end
                        else
                            task.wait(0.15)
                        end
                        return true
                    end
                    -- Realistic fallback: let QteKit show briefly then solve step callbacks
                    return origRun(opts)
                end
                regCleanup(function()
                    pcall(function() QteKit.Run = origRun end)
                end)
            end
        end
    end

    -- ========================================================================
    -- FLOATING DRAGGABLE MILLISECOND COMBAT LOG HUD (BeverlyParryHud)
    -- ========================================================================
    local parryHudGui, statsLbl, logLinesFrame, rowLabels = nil, nil, nil, {}
    local function ensureParryHud()
        if parryHudGui and parryHudGui.Parent then return parryHudGui end
        local parent = pcall(function() return CoreGui.Name end) and CoreGui or LocalPlayer:WaitForChild("PlayerGui")
        local sg = Instance.new("ScreenGui")
        sg.Name = "BeverlyParryHud"
        sg.ResetOnSpawn = false
        sg.IgnoreGuiInset = true
        sg.DisplayOrder = 45
        sg.Enabled = (S.parry.logHud == true)
        sg:SetAttribute("BeverlyHubOwner", "Eldforge")
        sg.Parent = parent

        local frame = Instance.new("Frame")
        frame.Name = "Main"
        frame.Size = UDim2.fromOffset(390, 225)
        frame.Position = UDim2.new(0, 18, 0.5, -110)
        frame.BackgroundColor3 = Color3.fromRGB(16, 17, 21)
        frame.BackgroundTransparency = 0.08
        frame.BorderSizePixel = 0
        frame.Parent = sg
        Instance.new("UICorner", frame).CornerRadius = UDim.new(0, 8)
        local stroke = Instance.new("UIStroke", frame)
        stroke.Color = Color3.fromRGB(52, 56, 68)
        stroke.Thickness = 1

        local topBar = Instance.new("Frame")
        topBar.Size = UDim2.new(1, 0, 0, 28)
        topBar.BackgroundColor3 = Color3.fromRGB(24, 26, 33)
        topBar.BorderSizePixel = 0
        topBar.Parent = frame
        Instance.new("UICorner", topBar).CornerRadius = UDim.new(0, 8)

        local title = Instance.new("TextLabel")
        title.BackgroundTransparency = 1
        title.Position = UDim2.fromOffset(10, 0)
        title.Size = UDim2.new(0.6, 0, 1, 0)
        title.Font = Enum.Font.GothamBold
        title.Text = "PARRY TELEMETRY · ELDFORGE"
        title.TextSize = 11
        title.TextColor3 = Color3.fromRGB(230, 234, 244)
        title.TextXAlignment = Enum.TextXAlignment.Left
        title.Parent = topBar

        local function mkBtn(txt, xOff, w, cb)
            local b = Instance.new("TextButton")
            b.Size = UDim2.fromOffset(w, 20)
            b.Position = UDim2.new(1, xOff, 0, 4)
            b.BackgroundColor3 = Color3.fromRGB(38, 42, 52)
            b.BorderSizePixel = 0
            b.Font = Enum.Font.GothamMedium
            b.Text = txt
            b.TextSize = 10
            b.TextColor3 = Color3.fromRGB(215, 220, 232)
            b.Parent = topBar
            Instance.new("UICorner", b).CornerRadius = UDim.new(0, 4)
            b.Activated:Connect(cb)
        end

        mkBtn("Export", -136, 44, function()
            local ok = PE.saveLogsToFile()
            if type(setclipboard) == "function" then pcall(setclipboard, PE.exportLogsJSON()) end
            notify("Parry Telemetry", ok and "Exported JSON to workspace + clipboard" or "Copied JSON to clipboard", 3)
        end)
        mkBtn("Reset", -88, 42, function() PE.resetCalibrations() end)
        mkBtn("Clear", -42, 36, function()
            table.clear(PE.logs)
            PE.hudDirty = true
        end)

        -- Draggable header
        do
            local dragging, dragStart, startPos = false, nil, nil
            regConn(topBar.InputBegan:Connect(function(inp)
                if inp.UserInputType == Enum.UserInputType.MouseButton1 then
                    dragging = true; dragStart = inp.Position; startPos = frame.Position
                end
            end))
            regConn(UserInputService.InputChanged:Connect(function(inp)
                if dragging and inp.UserInputType == Enum.UserInputType.MouseMovement then
                    local d = inp.Position - dragStart
                    frame.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + d.X, startPos.Y.Scale, startPos.Y.Offset + d.Y)
                end
            end))
            regConn(UserInputService.InputEnded:Connect(function(inp)
                if inp.UserInputType == Enum.UserInputType.MouseButton1 then dragging = false end
            end))
        end

        statsLbl = Instance.new("TextLabel")
        statsLbl.Position = UDim2.fromOffset(10, 31)
        statsLbl.Size = UDim2.new(1, -20, 0, 18)
        statsLbl.BackgroundTransparency = 1
        statsLbl.Font = Enum.Font.Code
        statsLbl.TextSize = 11
        statsLbl.TextColor3 = Color3.fromRGB(163, 230, 53)
        statsLbl.TextXAlignment = Enum.TextXAlignment.Left
        statsLbl.Text = "Blk:0  PerfB:0  Dodg:0  PerfD:0  Cal:0"
        statsLbl.Parent = frame

        logLinesFrame = Instance.new("ScrollingFrame")
        logLinesFrame.Position = UDim2.fromOffset(8, 52)
        logLinesFrame.Size = UDim2.new(1, -16, 1, -60)
        logLinesFrame.BackgroundColor3 = Color3.fromRGB(12, 13, 16)
        logLinesFrame.BorderSizePixel = 0
        logLinesFrame.ScrollBarThickness = 3
        logLinesFrame.CanvasSize = UDim2.fromOffset(0, 0)
        logLinesFrame.AutomaticCanvasSize = Enum.AutomaticSize.Y
        logLinesFrame.Parent = frame
        Instance.new("UICorner", logLinesFrame).CornerRadius = UDim.new(0, 5)
        local lay = Instance.new("UIListLayout", logLinesFrame)
        lay.Padding = UDim.new(0, 2)

        for i = 1, 14 do
            local r = Instance.new("TextLabel")
            r.Size = UDim2.new(1, -6, 0, 15)
            r.BackgroundTransparency = 1
            r.Font = Enum.Font.Code
            r.TextSize = 10
            r.TextColor3 = Color3.fromRGB(205, 210, 224)
            r.TextXAlignment = Enum.TextXAlignment.Left
            r.TextTruncate = Enum.TextTruncate.AtEnd
            r.Text = ""
            r.Parent = logLinesFrame
            rowLabels[i] = r
        end

        parryHudGui = sg
        return sg
    end

    regCleanup(function()
        if parryHudGui then pcall(function() parryHudGui:Destroy() end) end
    end)

    spawnLoop("ParryHudSync", function()
        if S.parry.logHud then
            local hud = ensureParryHud()
            hud.Enabled = true
            if PE.hudDirty then
                PE.hudDirty = false
                if statsLbl then
                    statsLbl.Text = ("Blk:%d  PerfB:%d  Dodg:%d  PerfD:%d  Cal:%d  Anims:%d")
                        :format(PE.totalBlocks, PE.perfectBlocks, PE.totalDodges, PE.perfectDodges, PE.learnedCount, PE.catalogCount)
                end
                for i, lbl in ipairs(rowLabels) do
                    local entry = PE.logs[i]
                    lbl.Text = entry and PE.formatLogLine(entry) or ""
                    if entry then
                        if entry.kind == "PERF-B" or entry.kind == "PERF-D" then
                            lbl.TextColor3 = Color3.fromRGB(163, 230, 53)
                        elseif entry.kind == "BREAK" then
                            lbl.TextColor3 = Color3.fromRGB(248, 113, 113)
                        elseif entry.kind == "TELE" or entry.kind == "CAST" then
                            lbl.TextColor3 = Color3.fromRGB(251, 191, 36)
                        else
                            lbl.TextColor3 = Color3.fromRGB(205, 210, 224)
                        end
                    end
                end
            end
        elseif parryHudGui and parryHudGui.Parent then
            parryHudGui.Enabled = false
        end
        PE.flushCalibrations(false)
        task.wait(0.12)
    end)
end
