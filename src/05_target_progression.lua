-- ============================================================================
-- FLUFFY — 05 TARGET TRACKING & PROGRESSION
-- ============================================================================
do
    local S              = ClientCtx.S
    local isAliveEpoch   = ClientCtx.isAliveEpoch
    local regConn        = ClientCtx.regConn
    local regCleanup     = ClientCtx.regCleanup
    local spawnLoop      = ClientCtx.spawnLoop
    local getChar        = ClientCtx.getChar
    local getHRP         = ClientCtx.getHRP
    local getHum         = ClientCtx.getHum
    local getModelPos    = ClientCtx.getModelPos
    local getMobHP       = ClientCtx.getMobHP
    local isMobAlive     = ClientCtx.isMobAlive
    local isBossModel    = ClientCtx.isBossModel
    local getMobDisplayName = ClientCtx.getMobDisplayName
    local getAllMobs      = ClientCtx.getAllMobs
    local isLocalAlive   = ClientCtx.isLocalAlive
    local getPingSec     = ClientCtx.getPingSec
    local getEvents      = ClientCtx.getEvents
    local getAddonRemote = ClientCtx.getAddonRemote
    local getStatVal     = ClientCtx.getStatVal
    local notify         = ClientCtx.notify

    local LockState = {
        target = nil,
        targetName = "None",
        aimPos = nil,
        dist = 0,
        hpPct = 0,
    }
    ClientCtx.LockState = LockState

    local hasDrawing = (type(Drawing) == "table" or type(Drawing) == "function")
    local fovCircle, tracerLine, reticleSq = nil, nil, nil
    if hasDrawing then
        pcall(function()
            fovCircle = Drawing.new("Circle")
            fovCircle.Visible = false
            fovCircle.Thickness = 1.4
            fovCircle.NumSides = 48
            fovCircle.Color = Color3.fromRGB(210, 214, 224)
            fovCircle.Transparency = 0.75
            fovCircle.Filled = false

            tracerLine = Drawing.new("Line")
            tracerLine.Visible = false
            tracerLine.Thickness = 1.4
            tracerLine.Color = Color3.fromRGB(163, 230, 53)
            tracerLine.Transparency = 0.85

            reticleSq = Drawing.new("Square")
            reticleSq.Visible = false
            reticleSq.Thickness = 1.6
            reticleSq.Color = Color3.fromRGB(251, 191, 36)
            reticleSq.Transparency = 0.9
            reticleSq.Filled = false
        end)
    end

    local lockHighlight = nil
    local function clearLockVisuals()
        if lockHighlight then pcall(function() lockHighlight:Destroy() end); lockHighlight = nil end
        if fovCircle then pcall(function() fovCircle.Visible = false end) end
        if tracerLine then pcall(function() tracerLine.Visible = false end) end
        if reticleSq then pcall(function() reticleSq.Visible = false end) end
    end
    regCleanup(function()
        if lockHighlight then pcall(function() lockHighlight:Destroy() end) end
        for _, d in ipairs({ fovCircle, tracerLine, reticleSq }) do
            if d then pcall(function() d:Remove() end) end
        end
    end)

    -- Compact Lock-On Target Banner HUD
    local bannerGui, bannerTitle, bannerHpFill = nil, nil, nil
    local function ensureBanner()
        if bannerGui and bannerGui.Parent then return bannerGui end
        local parent = pcall(function() return CoreGui.Name end) and CoreGui or LocalPlayer:WaitForChild("PlayerGui")
        local sg = Instance.new("ScreenGui")
        sg.Name = "ClientLockBanner"
        sg.ResetOnSpawn = false
        sg.Enabled = false
        sg:SetAttribute("FluffyOwner", "Eldforge")
        sg.Parent = parent

        local f = Instance.new("Frame")
        f.AnchorPoint = Vector2.new(0.5, 0)
        f.Position = UDim2.new(0.5, 0, 0, 14)
        f.Size = UDim2.fromOffset(250, 42)
        f.BackgroundColor3 = Color3.fromRGB(16, 17, 21)
        f.BackgroundTransparency = 0.12
        f.BorderSizePixel = 0
        f.Parent = sg
        Instance.new("UICorner", f).CornerRadius = UDim.new(0, 7)
        Instance.new("UIStroke", f).Color = Color3.fromRGB(55, 60, 72)

        bannerTitle = Instance.new("TextLabel")
        bannerTitle.Position = UDim2.fromOffset(8, 3)
        bannerTitle.Size = UDim2.new(1, -16, 0, 20)
        bannerTitle.BackgroundTransparency = 1
        bannerTitle.Font = Enum.Font.GothamBold
        bannerTitle.TextSize = 12
        bannerTitle.TextColor3 = Color3.fromRGB(238, 240, 246)
        bannerTitle.Text = "Locked Target"
        bannerTitle.Parent = f

        local bg = Instance.new("Frame")
        bg.Position = UDim2.fromOffset(8, 27)
        bg.Size = UDim2.new(1, -16, 0, 7)
        bg.BackgroundColor3 = Color3.fromRGB(36, 38, 46)
        bg.BorderSizePixel = 0
        bg.Parent = f
        Instance.new("UICorner", bg).CornerRadius = UDim.new(0, 4)

        bannerHpFill = Instance.new("Frame")
        bannerHpFill.Size = UDim2.fromScale(1, 1)
        bannerHpFill.BackgroundColor3 = Color3.fromRGB(239, 68, 68)
        bannerHpFill.BorderSizePixel = 0
        bannerHpFill.Parent = bg
        Instance.new("UICorner", bannerHpFill).CornerRadius = UDim.new(0, 4)

        bannerGui = sg
        return sg
    end
    regCleanup(function()
        if bannerGui then pcall(function() bannerGui:Destroy() end) end
    end)

    -- ========================================================================
    -- TARGET SELECTION & AIM PREDICTION
    -- ========================================================================
    local function getAimPartInst(model)
        if not model then return nil end
        local pref = S.lockon.aimPart
        if pref == "Head" then
            return model:FindFirstChild("Head") or model:FindFirstChild("HumanoidRootPart") or model.PrimaryPart
        elseif pref == "Torso" then
            return model:FindFirstChild("UpperTorso") or model:FindFirstChild("Torso") or model:FindFirstChild("HumanoidRootPart") or model.PrimaryPart
        end
        return model:FindFirstChild("HumanoidRootPart") or model.PrimaryPart or model:FindFirstChild("Head") or model:FindFirstChildWhichIsA("BasePart")
    end

    -- Async friend cache so RenderStepped lock-on never yields on IsFriendsWith
    local friendCache = {}
    local function cacheFriendStatus(plr)
        if not plr or plr == LocalPlayer or friendCache[plr.UserId] ~= nil then return end
        friendCache[plr.UserId] = false
        task.spawn(function()
            local okFr, isFr = pcall(function() return LocalPlayer:IsFriendsWith(plr.UserId) end)
            if okFr and isAliveEpoch() then
                friendCache[plr.UserId] = (isFr == true)
            end
        end)
    end
    for _, plr in ipairs(Players:GetPlayers()) do cacheFriendStatus(plr) end
    regConn(Players.PlayerAdded:Connect(cacheFriendStatus))
    regConn(Players.PlayerRemoving:Connect(function(plr)
        if plr then friendCache[plr.UserId] = nil end
    end))

    local function isTargetValid(model)
        if not model or not model.Parent or model == getChar() then return false end
        local plr = Players:GetPlayerFromCharacter(model)
        local pool = S.lockon.pool
        if plr then
            if pool == "Mobs Only" or pool == "Bosses Only" then return false end
            if S.lockon.ignoreFriends then
                if friendCache[plr.UserId] == nil then cacheFriendStatus(plr) end
                if friendCache[plr.UserId] == true then return false end
            end
            if S.lockon.ignoreGuild then
                local myG = LocalPlayer:GetAttribute("GuildId") or LocalPlayer:GetAttribute("Guild")
                local thG = plr:GetAttribute("GuildId") or plr:GetAttribute("Guild")
                if myG and myG ~= "" and myG == thG then return false end
            end
            if S.lockon.ignoreParty ~= false then
                local myParty = LocalPlayer:GetAttribute("PartyK0412c")
                local thParty = plr:GetAttribute("PartyK0412c")
                if myParty and myParty ~= "" and myParty == thParty then return false end
                local myTeam = LocalPlayer:GetAttribute("WarTeam")
                local thTeam = plr:GetAttribute("WarTeam")
                if myTeam and myTeam ~= "" and myTeam == thTeam then return false end
            end
            local hum = model:FindFirstChildOfClass("Humanoid")
            if not hum or hum.Health <= 0 then return false end
            return getAimPartInst(model) ~= nil
        else
            if pool == "Players Only" then return false end
            if not isMobAlive(model) then return false end
            if pool == "Bosses Only" and not isBossModel(model) then return false end
            return getAimPartInst(model) ~= nil
        end
    end

    local losRayParams = nil
    local function hasLineOfSight(part)
        if not S.lockon.losCheck or not part then return true end
        local cam = Workspace.CurrentCamera
        if not cam then return true end
        if not losRayParams then
            losRayParams = RaycastParams.new()
            losRayParams.FilterType = Enum.RaycastFilterType.Exclude
        end
        losRayParams.FilterDescendantsInstances = { getChar(), part.Parent }
        local dir = part.Position - cam.CFrame.Position
        local hit = Workspace:Raycast(cam.CFrame.Position, dir, losRayParams)
        return hit == nil
    end

    local function pickLockTarget()
        local hrp = getHRP()
        local cam = Workspace.CurrentCamera
        if not hrp or not cam then return nil end

        local mouseLoc = UserInputService:GetMouseLocation()
        local maxD = tonumber(S.lockon.maxDist) or 350
        local fovR = tonumber(S.lockon.fovRadius) or 260
        local prio = S.lockon.priority

        local candidates = {}
        local pool = S.lockon.pool
        if pool ~= "Players Only" then
            for _, m in ipairs(getAllMobs(maxD)) do
                table.insert(candidates, m)
            end
        end
        if pool ~= "Mobs Only" and pool ~= "Bosses Only" then
            for _, plr in ipairs(Players:GetPlayers()) do
                if plr ~= LocalPlayer and plr.Character then
                    table.insert(candidates, plr.Character)
                end
            end
        end

        local bestModel, bestScore = nil, math.huge
        for _, model in ipairs(candidates) do
            if isTargetValid(model) then
                local part = getAimPartInst(model)
                if part and hasLineOfSight(part) then
                    local dist = (part.Position - hrp.Position).Magnitude
                    if dist <= maxD then
                        local score = dist
                        if prio == "Cursor" then
                            local sp, onScr = cam:WorldToViewportPoint(part.Position)
                            if not onScr then
                                score = nil
                            else
                                local pixD = (Vector2.new(sp.X, sp.Y) - mouseLoc).Magnitude
                                if pixD > fovR then score = nil else score = pixD end
                            end
                        elseif prio == "Lowest HP" then
                            local hp = select(1, getMobHP(model))
                            score = hp + dist * 0.05
                        end
                        if score and score < bestScore then
                            bestScore = score
                            bestModel = model
                        end
                    end
                end
            end
        end
        return bestModel
    end

    local function getPredictedPosition(model)
        local part = getAimPartInst(model)
        if not part then return nil end
        local pos = part.Position
        if S.lockon.predict then
            local hrp = getHRP()
            local dist = hrp and (pos - hrp.Position).Magnitude or 30
            local uid = ClientCtx.getEquippedToolInfo and (ClientCtx.getEquippedToolInfo() or LocalPlayer:GetAttribute("EqWeapon"))
            local isBow = ClientCtx.getWeaponCategory and (ClientCtx.getWeaponCategory(uid) == "Bow")
            local lead
            if isBow then
                local cFrac = math.clamp((tonumber(S.farm and S.farm.bowChargeSec) or 1.35) / 1.4, 0, 1)
                local arrowSpd = 80 + (400 - 80) * cFrac
                lead = math.clamp(dist / arrowSpd, 0.01, 0.45) + (S.lockon.pingComp and getPingSec() * 0.55 or 0)
            else
                lead = math.clamp(dist / 160, 0.02, 0.35) + (S.lockon.pingComp and getPingSec() * 0.55 or 0)
            end
            local vel = part.AssemblyLinearVelocity
            if vel.Magnitude < 160 then
                pos = pos + Vector3.new(vel.X * lead, S.lockon.airPitch and vel.Y * lead * 0.5 or 0, vel.Z * lead)
            end
            if isBow then
                pos = pos + Vector3.new(0, 0.5 * 35 * (lead * lead), 0)
            end
        end
        return pos
    end

    -- BowCenterAim-safe singleton hook on MouseHitUtil (NO game.__index hook, ZERO recursion, ZERO reload stacking!)
    do
        local mhuMod = ReplicatedStorage:FindFirstChild("Modules")
            and ReplicatedStorage.Modules:FindFirstChild("Shared")
            and ReplicatedStorage.Modules.Shared:FindFirstChild("Common")
            and ReplicatedStorage.Modules.Shared.Common:FindFirstChild("MouseHitUtil")
        if mhuMod then
            local ok, mhu = pcall(require, mhuMod)
            if ok and type(mhu) == "table" and type(mhu.GetMouseHit) == "function" then
                if type(_G.__ClientCleanMouseHitFn) ~= "function" then
                    _G.__ClientCleanMouseHitFn = function()
                        local lpMouse = Players.LocalPlayer and Players.LocalPlayer:GetMouse()
                        return lpMouse and lpMouse.Hit or CFrame.new()
                    end
                end

                -- Store dynamic callback used by singleton wrapper so re-executions never stack hooks
                _G.__ClientMouseHitRedirect = function(origFn, ...)
                    if isAliveEpoch() then
                        if S.lockon.enabled and S.lockon.skillAim and LockState.aimPos then
                            return CFrame.new(LockState.aimPos)
                        end
                        local uid = ClientCtx.getEquippedToolInfo() or LocalPlayer:GetAttribute("EqWeapon")
                        local wCat = ClientCtx.getWeaponCategory(uid)
                        if S.farm.bowAutoAim and (wCat == "Bow" or wCat == "Staff" or wCat == "Gun") then
                            local cs = ClientCtx.Combat
                            if cs and cs.combatAimPos and (S.farm.enabled or S.quests.autoStoryQuest or S.farm.fastM1) then
                                return CFrame.new(cs.combatAimPos)
                            elseif wCat == "Bow" and type(ClientCtx.findManualBowAimPos) == "function" then
                                local mPos = ClientCtx.findManualBowAimPos()
                                if mPos then
                                    return CFrame.new(mPos)
                                end
                            end
                        end
                    end
                    if type(origFn) == "function" then
                        return origFn(...)
                    end
                    return _G.__ClientCleanMouseHitFn()
                end

                if _G.__ClientMHUInstalled ~= 3 then
                    _G.__ClientMHUInstalled = 3
                    local wrappedUpval = false
                    -- Prefer hooking BowCenterAim wrapper's GetMouseHit upvalue (NOT centerHit!) so mhu.GetMouseHit == wrapper stays untouched
                    if type(debug) == "table" and type(debug.getupvalues) == "function" and type(debug.setupvalue) == "function" then
                        pcall(function()
                            local fnSrc = debug.info and tostring(debug.info(mhu.GetMouseHit, "s") or "") or ""
                            if fnSrc:find("BowCenterAim", 1, true) then
                                local uvs = debug.getupvalues(mhu.GetMouseHit)
                                local targetIdx, baseFn = nil, nil
                                -- First pass: specifically locate MouseHitUtil's real GetMouseHit upvalue
                                for idx, uv in pairs(uvs) do
                                    if type(uv) == "function" then
                                        local uvSrc = debug.info and tostring(debug.info(uv, "s") or "") or ""
                                        if uvSrc:find("MouseHitUtil", 1, true) then
                                            targetIdx = idx
                                            baseFn = uv
                                            break
                                        end
                                    end
                                end
                                -- Second pass fallback if already replaced in same session
                                if not targetIdx then
                                    local highestLoadIdx = nil
                                    for idx, uv in pairs(uvs) do
                                        if type(uv) == "function" then
                                            local uvSrc = debug.info and tostring(debug.info(uv, "s") or "") or ""
                                            if uvSrc:find("loadstring", 1, true) and (not highestLoadIdx or idx > highestLoadIdx) then
                                                highestLoadIdx = idx
                                            end
                                        end
                                    end
                                    if highestLoadIdx then
                                        targetIdx = highestLoadIdx
                                        baseFn = _G.__ClientCleanMouseHitFn
                                    end
                                end
                                if targetIdx and baseFn then
                                    debug.setupvalue(mhu.GetMouseHit, targetIdx, function(...)
                                        local cb = _G.__ClientMouseHitRedirect
                                        if type(cb) == "function" then
                                            return cb(baseFn, ...)
                                        end
                                        return baseFn(...)
                                    end)
                                    wrappedUpval = true
                                end
                            end
                        end)
                    end
                    if not wrappedUpval then
                        local origFn = mhu.GetMouseHit
                        mhu.GetMouseHit = function(...)
                            local cb = _G.__ClientMouseHitRedirect
                            if type(cb) == "function" then
                                return cb(origFn, ...)
                            end
                            return origFn(...)
                        end
                    end
                end
            end
        end
    end

    -- Native PlayerAim streams every 0.05 s and otherwise overwrites the combat aim.
    -- Redirect its source too, using the same dynamic callback as MouseHitUtil.
    if type(filtergc) == "function" and type(hookfunction) == "function" then
        _G.__ClientAimHooks = _G.__ClientAimHooks or {}
        local okAimHook, aimHookErr = pcall(function()
            for _, fn in ipairs(filtergc("function", { Name = "currentAim" }, false)) do
                local src = debug.info(fn, "s")
                if type(src) == "string" and src:find("RojoClient.PlayerAim", 1, true)
                    and not _G.__ClientAimHooks[fn] then
                    local original
                    original = hookfunction(fn, function(...)
                        local redirect = _G.__ClientMouseHitRedirect
                        if type(redirect) == "function" then
                            local hit = redirect(function() return nil end)
                            if typeof(hit) == "CFrame" then return hit.Position end
                        end
                        return original(...)
                    end)
                    _G.__ClientAimHooks[fn] = true
                end
            end
        end)
        if not okAimHook then warn("[Eldforge PlayerAim] " .. tostring(aimHookErr)) end
    end

    -- Lock-On RenderStep (zero-work idle gate, 10 Hz idle target rescan, dt-normalized camera smoothing)
    local lockWasActive = false
    local lastLockScanAt = 0
    local BIND_NAME = "ClientTargetLock_" .. tostring(ClientCtx.Epoch)
    RunService:BindToRenderStep(BIND_NAME, Enum.RenderPriority.Camera.Value + 2, function(dt)
        if not isAliveEpoch() then return end
        if not S.lockon.enabled then
            if lockWasActive then
                lockWasActive = false
                LockState.target = nil
                LockState.targetName = "None"
                LockState.aimPos = nil
                LockState.dist = 0
                LockState.hpPct = 0
                clearLockVisuals()
                if bannerGui then bannerGui.Enabled = false end
            end
            return
        end
        lockWasActive = true

        local cam = Workspace.CurrentCamera
        if fovCircle then
            fovCircle.Visible = (S.lockon.showFov == true)
            if fovCircle.Visible then
                fovCircle.Position = UserInputService:GetMouseLocation()
                fovCircle.Radius = tonumber(S.lockon.fovRadius) or 260
            end
        end

        if not isLocalAlive() then
            LockState.target = nil
            LockState.targetName = "None"
            LockState.aimPos = nil
            LockState.dist = 0
            LockState.hpPct = 0
            clearLockVisuals()
            if bannerGui then bannerGui.Enabled = false end
            return
        end

        if LockState.target and not isTargetValid(LockState.target) then
            LockState.target = nil
        end
        local now = os.clock()
        if not LockState.target and (now - lastLockScanAt) >= 0.10 then
            lastLockScanAt = now
            LockState.target = pickLockTarget()
        end

        local target = LockState.target
        if not target then
            LockState.targetName = "Scanning..."
            LockState.aimPos = nil
            LockState.dist = 0
            LockState.hpPct = 0
            if lockHighlight then pcall(function() lockHighlight:Destroy() end); lockHighlight = nil end
            if tracerLine then tracerLine.Visible = false end
            if reticleSq then reticleSq.Visible = false end
            if bannerGui then bannerGui.Enabled = false end
            return
        end

        local aimPos = getPredictedPosition(target)
        local hrp = getHRP()
        if hrp and aimPos then
            local distNow = (aimPos - hrp.Position).Magnitude
            if distNow > (tonumber(S.lockon.maxDist) or 350) then
                LockState.target = nil
                LockState.aimPos = nil
                LockState.dist = 0
                if lockHighlight then pcall(function() lockHighlight:Destroy() end); lockHighlight = nil end
                if tracerLine then tracerLine.Visible = false end
                if reticleSq then reticleSq.Visible = false end
                if bannerGui then bannerGui.Enabled = false end
                return
            end
            LockState.dist = math.floor(distNow)
        end

        LockState.aimPos = aimPos
        local lockedPlr = Players:GetPlayerFromCharacter(target)
        LockState.targetName = lockedPlr and lockedPlr.DisplayName or getMobDisplayName(target)
        local hp, maxHp = getMobHP(target)
        LockState.hpPct = (maxHp > 0) and math.floor(math.clamp(hp / maxHp, 0, 1) * 100 + 0.5) or 0

        if hrp and aimPos then
            local grounded = ClientCtx.isGroundedMovement and ClientCtx.isGroundedMovement() or false
            local farmHolding = ClientCtx.Combat and ClientCtx.Combat.holdTarget ~= nil
            if S.lockon.faceTarget and not grounded and not farmHolding then
                local flat = Vector3.new(aimPos.X, hrp.Position.Y, aimPos.Z)
                if (flat - hrp.Position).Magnitude > 0.3 then
                    hrp.CFrame = CFrame.lookAt(hrp.Position, flat)
                end
            end
            if S.lockon.camLock and cam then
                local desired = CFrame.lookAt(cam.CFrame.Position, aimPos)
                local smooth = math.clamp(tonumber(S.lockon.smooth) or 0.42, 0.08, 0.99)
                local alpha = 1 - ((1 - smooth) ^ (math.clamp(tonumber(dt) or (1 / 60), 0.001, 0.1) * 60))
                cam.CFrame = cam.CFrame:Lerp(desired, alpha)
            end
        end

        -- Highlight
        if S.lockon.showHighlight then
            if not lockHighlight or lockHighlight.Parent ~= target then
                if lockHighlight then pcall(function() lockHighlight:Destroy() end) end
                local hl = Instance.new("Highlight")
                hl.Name = "TargetHighlight"
                hl.FillColor = Color3.fromRGB(251, 191, 36)
                hl.OutlineColor = Color3.fromRGB(255, 255, 255)
                hl.FillTransparency = 0.72
                hl.OutlineTransparency = 0.1
                hl.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
                hl.Parent = target
                lockHighlight = hl
            end
        elseif lockHighlight then
            pcall(function() lockHighlight:Destroy() end); lockHighlight = nil
        end

        -- Tracer & Reticle
        if cam and aimPos and (S.lockon.showTracer or S.lockon.showReticle) then
            local sp, onScr = cam:WorldToViewportPoint(aimPos)
            if tracerLine then
                tracerLine.Visible = (S.lockon.showTracer and onScr) == true
                if tracerLine.Visible then
                    tracerLine.From = Vector2.new(cam.ViewportSize.X * 0.5, cam.ViewportSize.Y * 0.5)
                    tracerLine.To = Vector2.new(sp.X, sp.Y)
                end
            end
            if reticleSq then
                reticleSq.Visible = (S.lockon.showReticle and onScr) == true
                if reticleSq.Visible then
                    reticleSq.Size = Vector2.new(26, 26)
                    reticleSq.Position = Vector2.new(sp.X - 13, sp.Y - 13)
                end
            end
        else
            if tracerLine then tracerLine.Visible = false end
            if reticleSq then reticleSq.Visible = false end
        end

        -- Banner HUD
        if S.lockon.showBanner then
            local b = ensureBanner()
            b.Enabled = true
            local lv = target:GetAttribute("MobLevel")
            local lvTxt = lv and ("Lv." .. tostring(lv) .. " ") or ""
            bannerTitle.Text = ("%s%s · %dm"):format(lvTxt, LockState.targetName, LockState.dist or 0)
            if maxHp > 0 then
                bannerHpFill.Size = UDim2.fromScale(math.clamp(hp / maxHp, 0, 1), 1)
            end
        elseif bannerGui then
            bannerGui.Enabled = false
        end
    end)

    regCleanup(function()
        pcall(function() RunService:UnbindFromRenderStep(BIND_NAME) end)
    end)

    function ClientCtx.toggleLockOnTarget()
        S.lockon.enabled = not S.lockon.enabled
        lastLockScanAt = 0
        if not S.lockon.enabled then
            LockState.target = nil
            LockState.targetName = "None"
            LockState.aimPos = nil
            LockState.dist = 0
            LockState.hpPct = 0
        else
            LockState.target = pickLockTarget()
        end
        if ClientCtx.Toggles.LockEnabled and ClientCtx.Toggles.LockEnabled.SetValue then
            pcall(function() ClientCtx.Toggles.LockEnabled:SetValue(S.lockon.enabled) end)
        end
    end

    -- ========================================================================
    -- AUTO STAT POINTS & AUTO FOOD / POTION HEALING
    -- ========================================================================
    local STAT_NAMES = { "Strength", "Stamina", "Intellect", "Agility", "Spirit" }
    local balancedIdx = 1

    spawnLoop("AutoProgression", function()
        if S.prog.autoStats and isAliveEpoch() then
            local pts = tonumber(getStatVal("SkillPoints")) or 0
            local reserve = tonumber(S.prog.statReserve) or 0
            if pts > reserve then
                local Events = getEvents()
                if Events and Events.Server then
                    local statName = S.prog.statPriority
                    if statName == "Balanced" then
                        statName = STAT_NAMES[balancedIdx]
                        balancedIdx = (balancedIdx % #STAT_NAMES) + 1
                    end
                    pcall(function()
                        Events.Server:Fire("StatsServer", "UpgradeStat", { statName = statName, amount = 1 })
                    end)
                    task.wait(0.22)
                end
            end
        end

        if S.prog.autoHealItem and isLocalAlive() then
            local hum = getHum()
            if hum and hum.MaxHealth > 0 and ((hum.Health / hum.MaxHealth) * 100) <= (tonumber(S.prog.healItemPct) or 45) then
                -- Try QuickSlots attribute first via QuickUse RemoteFunction, then Fishing Foods
                local qs = tostring(LocalPlayer:GetAttribute("QuickSlots") or "")
                local firstId = qs:match("([^;,]+)")
                local used = false
                if firstId and firstId ~= "" then
                    local qu = getAddonRemote("QuickUse")
                    if qu and qu:IsA("RemoteFunction") then
                        local ok, res = pcall(function() return qu:InvokeServer("Use", firstId) end)
                        used = ok and (res == true or (type(res) == "table" and (res.Ok == true or res.ok == true or res.Success == true or res.Used == true)))
                    end
                end
                if not used then
                    local fishRem = getAddonRemote("Fishing")
                    if fishRem and fishRem:IsA("RemoteFunction") then
                        local okF, foods = pcall(function() return fishRem:InvokeServer("Foods") end)
                        if okF and type(foods) == "table" then
                            for id, info in pairs(foods) do
                                local cnt = type(info) == "table" and (info.Count or info.Qty or 0) or (tonumber(info) or 0)
                                if cnt > 0 then
                                    pcall(function() fishRem:InvokeServer("Eat", id) end)
                                    break
                                end
                            end
                        end
                    end
                end
                task.wait(1.2)
            end
        end
        task.wait(0.45)
    end)
end
