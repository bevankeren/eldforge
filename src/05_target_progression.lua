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

    -- Native ScreenGui overlay for FOV circle, Reticle, and Tracer (works on all executors/renderers)
    local lockOverlayGui = nil
    local fovFrame, fovStroke, reticleFrame, tracerFrame = nil, nil, nil, nil
    local function ensureLockOverlay()
        if lockOverlayGui and lockOverlayGui.Parent then return lockOverlayGui end
        local parent = nil
        if type(gethui) == "function" then
            local okH, hui = pcall(gethui)
            if okH and hui then parent = hui end
        end
        if not parent then
            parent = pcall(function() return CoreGui.Name end) and CoreGui or LocalPlayer:FindFirstChild("PlayerGui")
        end
        if not parent then return nil end

        local sg = Instance.new("ScreenGui")
        sg.Name = "ClientLockOverlay"
        sg.ResetOnSpawn = false
        sg.IgnoreGuiInset = true
        sg.DisplayOrder = 105
        sg.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
        pcall(function() sg:SetAttribute("FluffyOwner", "Eldforge") end)
        sg.Parent = parent
        lockOverlayGui = sg

        fovFrame = Instance.new("Frame")
        fovFrame.BackgroundTransparency = 1
        fovFrame.BorderSizePixel = 0
        fovFrame.AnchorPoint = Vector2.new(0.5, 0.5)
        fovFrame.Visible = false
        fovFrame.Parent = sg
        Instance.new("UICorner", fovFrame).CornerRadius = UDim.new(1, 0)
        fovStroke = Instance.new("UIStroke")
        fovStroke.Thickness = 1.4
        fovStroke.Color = Color3.fromRGB(210, 214, 224)
        fovStroke.Transparency = 0.25
        fovStroke.Parent = fovFrame

        reticleFrame = Instance.new("Frame")
        reticleFrame.BackgroundTransparency = 1
        reticleFrame.BorderSizePixel = 0
        reticleFrame.AnchorPoint = Vector2.new(0.5, 0.5)
        reticleFrame.Size = UDim2.fromOffset(22, 22)
        reticleFrame.Visible = false
        reticleFrame.Parent = sg
        local rStroke = Instance.new("UIStroke")
        rStroke.Thickness = 1.8
        rStroke.Color = Color3.fromRGB(251, 191, 36)
        rStroke.Parent = reticleFrame

        tracerFrame = Instance.new("Frame")
        tracerFrame.BorderSizePixel = 0
        tracerFrame.AnchorPoint = Vector2.new(0.5, 0.5)
        tracerFrame.BackgroundColor3 = Color3.fromRGB(163, 230, 53)
        tracerFrame.BackgroundTransparency = 0.15
        tracerFrame.Visible = false
        tracerFrame.Parent = sg

        return sg
    end

    local lockHighlight = nil
    local function clearLockVisuals()
        if lockHighlight then pcall(function() lockHighlight:Destroy() end); lockHighlight = nil end
        if fovFrame then fovFrame.Visible = false end
        if tracerFrame then tracerFrame.Visible = false end
        if reticleFrame then reticleFrame.Visible = false end
    end
    regCleanup(function()
        if lockHighlight then pcall(function() lockHighlight:Destroy() end) end
        if lockOverlayGui then pcall(function() lockOverlayGui:Destroy() end); lockOverlayGui = nil end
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
        if S.lockon.silentAim and S.farm and S.farm.bowHeadshot ~= false then
            local uid = ClientCtx.getEquippedToolInfo and (ClientCtx.getEquippedToolInfo() or LocalPlayer:GetAttribute("EqWeapon"))
            if ClientCtx.getWeaponCategory and ClientCtx.getWeaponCategory(uid) == "Bow" then
                pref = "Head"
            end
        end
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

    -- Track actual manual bow hold duration so Silent Aim uses true arrow speed (80..400) even on partial draws
    local _manualBowHoldStart = nil
    do
        local lr = shared and shared.localReplication
        if type(lr) == "table" and type(lr.connect) == "function" then
            local okLr, conn = pcall(function()
                return lr:connect("archer.bow_holding", function(holding)
                    if not isAliveEpoch() then return end
                    _manualBowHoldStart = holding and os.clock() or nil
                end)
            end)
            if okLr and conn ~= nil then
                if type(conn) == "function" then
                    regCleanup(function() pcall(conn) end)
                elseif type(conn) == "table" or typeof(conn) == "RBXScriptConnection" then
                    if type(conn.Disconnect) == "function" then
                        regConn(conn)
                    elseif type(conn.disconnect) == "function" then
                        regCleanup(function() pcall(function() conn:disconnect() end) end)
                    end
                end
            end
        end
    end

    local function getPredictedPosition(model)
        local part = getAimPartInst(model)
        if not part then return nil end
        local pos = part.Position
        local hrp = getHRP()
        local origin = hrp and (hrp.Position + Vector3.new(0, 1.4, 0)) or pos
        local uid = ClientCtx.getEquippedToolInfo and (ClientCtx.getEquippedToolInfo() or LocalPlayer:GetAttribute("EqWeapon"))
        local isBow = ClientCtx.getWeaponCategory and (ClientCtx.getWeaponCategory(uid) == "Bow")

        local rawDist = (pos - origin).Magnitude
        if isBow and part.Name == "Head" and rawDist <= 14 then
            local torso = model:FindFirstChild("UpperTorso") or model:FindFirstChild("Torso")
            if torso and torso:IsA("BasePart") then
                pos = pos:Lerp(torso.Position, 0.28)
            end
        end
        local dist = (pos - origin).Magnitude

        local flightT
        if isBow then
            local heldSec = _manualBowHoldStart and (os.clock() - _manualBowHoldStart) or (tonumber(S.farm and S.farm.bowChargeSec) or 1.40)
            local cFrac = math.clamp(heldSec / 1.4, 0, 1)
            local arrowSpd = 80 + (400 - 80) * cFrac
            flightT = math.clamp(dist / arrowSpd, 0.005, 0.45)
        else
            flightT = math.clamp(dist / 160, 0.01, 0.35)
        end

        if S.lockon.predict then
            local vel = part.AssemblyLinearVelocity
            if vel.Magnitude < 160 then
                local pingScale = math.clamp((dist - 10) / 24, 0, 1)
                local pingLead = (S.lockon.pingComp and math.min(getPingSec() * 0.25, 0.06) or 0) * pingScale
                local leadFactor = (isBow and dist <= 12) and 0.55 or 1.0
                local leadT = (flightT * leadFactor) + pingLead
                local leadHoriz = Vector3.new(vel.X * leadT, 0, vel.Z * leadT)
                local maxLead = math.min(dist * 0.28, 8.0)
                if leadHoriz.Magnitude > maxLead and maxLead > 0.01 then
                    leadHoriz = leadHoriz.Unit * maxLead
                end
                local vy = (S.lockon.airPitch and dist > 10 and math.abs(vel.Y) > 6) and (vel.Y * flightT * 0.35) or 0
                pos = pos + Vector3.new(leadHoriz.X, vy, leadHoriz.Z)
            end
        end
        -- Pure physics gravity drop (skip negligible point-blank drop <= 8 st)
        if isBow and dist > 8 then
            pos = pos + Vector3.new(0, 0.5 * 35 * (flightT * flightT), 0)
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
                        if (S.lockon.silentAim or (S.lockon.enabled and S.lockon.skillAim)) and LockState.aimPos then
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
        if next(_G.__ClientAimHooks) == nil then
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
    end

    -- Native shared.EldforgeLockOnK0412b hook: PlayerAim & controllers read AimPosition()/AimCFrame() directly
    do
        local nativeLock = shared and shared.EldforgeLockOnK0412b
        if type(nativeLock) == "table" then
            local origAimPos = nativeLock.AimPosition
            local origAimCF  = nativeLock.AimCFrame
            if type(origAimPos) == "function" then
                nativeLock.AimPosition = function(...)
                    if isAliveEpoch() and (S.lockon.silentAim or (S.lockon.enabled and S.lockon.skillAim)) and LockState.aimPos then
                        return LockState.aimPos
                    end
                    return origAimPos(...)
                end
            end
            if type(origAimCF) == "function" then
                nativeLock.AimCFrame = function(...)
                    if isAliveEpoch() and (S.lockon.silentAim or (S.lockon.enabled and S.lockon.skillAim)) and LockState.aimPos then
                        return CFrame.new(LockState.aimPos)
                    end
                    return origAimCF(...)
                end
            end
            regCleanup(function()
                pcall(function()
                    if origAimPos then nativeLock.AimPosition = origAimPos end
                    if origAimCF then nativeLock.AimCFrame = origAimCF end
                end)
            end)
        end
    end

    -- Lock-On & Silent Aim RenderStep (zero-work idle gate, continuous cursor FOV tracking for Silent Aim)
    local lockWasActive = false
    local lastLockScanAt = 0
    local BIND_NAME = "ClientTargetLock_" .. tostring(ClientCtx.Epoch)
    RunService:BindToRenderStep(BIND_NAME, Enum.RenderPriority.Camera.Value + 2, function(dt)
        if not isAliveEpoch() then return end
        local anyActive = (S.lockon.enabled == true) or (S.lockon.silentAim == true)
        if not anyActive then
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
        ensureLockOverlay()

        local cam = Workspace.CurrentCamera
        if fovFrame then
            local showF = (S.lockon.showFov == true)
            fovFrame.Visible = showF
            if showF then
                local mLoc = UserInputService:GetMouseLocation()
                local rad = tonumber(S.lockon.fovRadius) or 260
                fovFrame.Position = UDim2.fromOffset(mLoc.X, mLoc.Y)
                fovFrame.Size = UDim2.fromOffset(rad * 2, rad * 2)
                if fovStroke then
                    fovStroke.Color = S.lockon.silentAim and Color3.fromRGB(251, 191, 36) or Color3.fromRGB(210, 214, 224)
                end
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
        -- Pure Silent Aim continuously re-evaluates best target inside cursor FOV; Lock-On holds current target
        local silentOnly = S.lockon.silentAim and not S.lockon.enabled
        if silentOnly then
            if (now - lastLockScanAt) >= 0.06 then
                lastLockScanAt = now
                LockState.target = pickLockTarget()
            end
        elseif not LockState.target and (now - lastLockScanAt) >= 0.10 then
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
            if tracerFrame then tracerFrame.Visible = false end
            if reticleFrame then reticleFrame.Visible = false end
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
                if tracerFrame then tracerFrame.Visible = false end
                if reticleFrame then reticleFrame.Visible = false end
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

        -- Camera lock & face target ONLY apply when Lock-On is enabled (never in pure Silent Aim)
        if S.lockon.enabled and hrp and aimPos then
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

        -- Tracer & Reticle (native ScreenGui)
        if cam and aimPos and (S.lockon.showTracer or S.lockon.showReticle) then
            local sp, onScr = cam:WorldToViewportPoint(aimPos)
            local validScr = onScr and sp.Z > 0
            if tracerFrame then
                tracerFrame.Visible = (S.lockon.showTracer and validScr) == true
                if tracerFrame.Visible then
                    local mLoc = UserInputService:GetMouseLocation()
                    local dx, dy = sp.X - mLoc.X, sp.Y - mLoc.Y
                    local len = math.sqrt(dx * dx + dy * dy)
                    tracerFrame.Position = UDim2.fromOffset((mLoc.X + sp.X) * 0.5, (mLoc.Y + sp.Y) * 0.5)
                    tracerFrame.Size = UDim2.fromOffset(len, 1.6)
                    tracerFrame.Rotation = math.deg(math.atan2(dy, dx))
                end
            end
            if reticleFrame then
                reticleFrame.Visible = (S.lockon.showReticle and validScr) == true
                if reticleFrame.Visible then
                    reticleFrame.Position = UDim2.fromOffset(sp.X, sp.Y)
                end
            end
        else
            if tracerFrame then tracerFrame.Visible = false end
            if reticleFrame then reticleFrame.Visible = false end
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
