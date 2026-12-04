-- ============================================================================
-- FLUFFY HUB: ELDFORGE — 08 PLAYER MODS, AC SAFETY, GUARD & DRAWING ESP
-- ============================================================================
do
    local S              = EldforgeHub.S
    local ELD            = EldforgeHub.ELD
    local isAliveEpoch   = EldforgeHub.isAliveEpoch
    local regConn        = EldforgeHub.regConn
    local regCleanup     = EldforgeHub.regCleanup
    local spawnLoop      = EldforgeHub.spawnLoop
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
    local moveToCFrame   = EldforgeHub.moveToCFrame
    local setPhysicsHold = EldforgeHub.setPhysicsHold
    local setNoclipOwner = EldforgeHub.setNoclipOwner
    local isMoveActive   = EldforgeHub.isMoveActive
    local notify         = EldforgeHub.notify

    -- ========================================================================
    -- 1. SCOPED CLIENT MOVEMENT REPORT GUARD + FALL EXEMPT CUSHION
    -- Keep the legacy public function name; never replace game.__namecall.
    -- ========================================================================
    -- Registered callbacks may inline skip/report helpers. Hooking named helpers alone
    -- does not prevent those callback bodies from pulling the root or sending reports.
    -- Only exact, observed local guard sources are managed; other game code is untouched.
    -- BEGIN MOVEMENT CALLBACK GUARD
    local callbackEntries, callbackLastScan = {}, -math.huge
    local callbackStats = { supported=false, ready=false, active=false, disabled=0, discovered=0, byScript={} }
    EldforgeHub.MovementCallbackStats = callbackStats
    local function restoreMovementCallbacks()
        for _, entry in ipairs(callbackEntries) do
            if entry.owned then
                local ok, err = pcall(function() entry.connection:Enable() end)
                if ok then entry.owned=false else callbackStats.lastError=tostring(err) end
            end
        end
        callbackStats.active, callbackStats.ready, callbackStats.disabled = false, false, 0
    end
    local function updateMovementCallbackGuard(forceScan)
        local active = isAliveEpoch() and type(_G.__BeverlyMovementReportState)=="function"
            and _G.__BeverlyMovementReportState() == true
        callbackStats.active = active
        callbackStats.supported = type(getconnections)=="function"
        if not callbackStats.supported then restoreMovementCallbacks(); return false end
        local now = os.clock()
        if forceScan or now-callbackLastScan>=2 then
            callbackLastScan = now
            callbackStats.scanComplete=true
            local seen = {}
            local prefix = "Players."..LocalPlayer.Name..".PlayerScripts.RojoClient."
            local sources = {
                [prefix.."StandStillK2511p"]="StandStillK2511p",
                [prefix.."DriftGuardK2511j"]="DriftGuardK2511j",
                [prefix.."MoveWatchK2611h"]="MoveWatchK2611h",
            }
            for _, signalName in ipairs({"PreSimulation","PostSimulation","Heartbeat","RenderStepped"}) do
                local ok, connections = pcall(function() return getconnections(RunService[signalName]) end)
                if not ok then
                    callbackStats.lastError=tostring(connections)
                    callbackStats.scanComplete=false
                else
                    for _, connection in ipairs(connections) do
                        local inspected, inspectionError = pcall(function()
                            local fn = connection.Function
                            if type(fn)~="function" then return end
                            local source = debug.info(fn,"s")
                            local guard = sources[source]
                            if not guard then return end
                            local existing
                            for _, entry in ipairs(callbackEntries) do
                                if entry.fn==fn and entry.signal==signalName then existing=entry;break end
                            end
                            if existing then
                                existing.connection=connection
                                seen[existing]=true
                            elseif type(connection.Enabled)=="boolean" then
                                local entry={connection=connection,fn=fn,signal=signalName,
                                    guard=guard,wasEnabled=connection.Enabled,owned=false}
                                callbackEntries[#callbackEntries+1]=entry
                                seen[entry]=true
                            end
                        end)
                        if not inspected then callbackStats.lastError=tostring(inspectionError);callbackStats.scanComplete=false end
                    end
                end
            end
            local retained = {}
            for _, entry in ipairs(callbackEntries) do
                if seen[entry] then retained[#retained+1]=entry
                elseif entry.owned then pcall(function() entry.connection:Enable() end) end
            end
            callbackEntries=retained
        end
        local disabled, discovered, byScript, allDisabled = 0, 0, {}, true
        for _, entry in ipairs(callbackEntries) do
            local ok, err = pcall(function()
                discovered=discovered+1
                if active and entry.wasEnabled then
                    if entry.connection.Enabled then
                        entry.owned=true
                        entry.connection:Disable()
                    end
                    if entry.connection.Enabled then allDisabled=false;return end
                    disabled=disabled+1
                    byScript[entry.guard]=(byScript[entry.guard] or 0)+1
                elseif not active and entry.owned then
                    entry.connection:Enable()
                    entry.owned=false
                end
            end)
            if not ok then allDisabled=false;callbackStats.lastError=tostring(err) end
        end
        callbackStats.disabled,callbackStats.discovered,callbackStats.byScript=disabled,discovered,byScript
        callbackStats.ready=active and callbackStats.scanComplete and allDisabled and (byScript.StandStillK2511p or 0)>0
            and (byScript.DriftGuardK2511j or 0)>0 and (byScript.MoveWatchK2611h or 0)>0
        callbackStats.lastUpdate=now
        local reportStats=_G.__BeverlyMovementReportStats
        if reportStats then reportStats.ready=callbackStats.ready end
        return callbackStats.ready
    end
    EldforgeHub.updateMovementCallbackGuard=updateMovementCallbackGuard
    regCleanup(restoreMovementCallbacks)
    -- END MOVEMENT CALLBACK GUARD

    local function ensureNamecallHook()
        _G.__BeverlyMovementReportState = function()
            if EldforgeHub.isGroundedMovement and EldforgeHub.isGroundedMovement() then
                local nativeStats = _G.__BeverlyMovementReportStats
                if nativeStats then nativeStats.scope = "grounded-native" end
                return false
            end
            local movement = EldforgeHub.Combat and EldforgeHub.Combat.movement
            local glide = type(EldforgeHub.isMoveActive)=="function" and EldforgeHub.isMoveActive() or false
            local flight = S.player.flyEnabled == true
            local farmWindow = movement and os.clock() < (movement.guardUntil or 0) or false
            local automatic = S.farm.movementGuard and (glide or flight or farmWindow)
            local stats = _G.__BeverlyMovementReportStats
            if stats then
                stats.scope = S.player.acReportGuard and "manual" or (automatic and (glide and "glide" or flight and "flight" or "farm-grace") or "inactive")
            end
            return isAliveEpoch() and (S.player.acReportGuard or automatic)
        end
        if type(filtergc) ~= "function" or type(hookfunction) ~= "function" or type(restorefunction) ~= "function" then return false end
        if _G.__BeverlyMovementReportHookVersion ~= 4 then
            for fn in pairs(_G.__BeverlyMovementReportHooks or {}) do pcall(restorefunction, fn) end
            _G.__BeverlyMovementReportHooks = {}
            if _G.__BeverlyMovementReportStats then _G.__BeverlyMovementReportStats.installed = {} end
            _G.__BeverlyMovementReportHookVersion = 4
        end
        _G.__BeverlyMovementReportHooks = _G.__BeverlyMovementReportHooks or {}
        _G.__BeverlyMovementReportStats = _G.__BeverlyMovementReportStats or { blocked = 0, byScript = {}, installed = {} }
        local hooks, stats = _G.__BeverlyMovementReportHooks, _G.__BeverlyMovementReportStats
        local prefix = "Players." .. LocalPlayer.Name .. ".PlayerScripts.RojoClient."
        for _, entry in ipairs({
            { "send", "MoveWatchK2611h", "report" },
            { "report", "StandStillK2511p", "report" },
            { "skipChar", "StandStillK2511p", "skip" },
            { "report", "WeaponFloatGuardK2511j", "weapon" },
            -- Verified DriftGuard paths: skip prevents the local velocity latch; reports are local-character scoped.
            { "skipChar", "DriftGuardK2511j", "character-skip" },
            { "report", "DriftGuardK2511j", "character-report" },
            { "reportStuck", "DriftGuardK2511j", "character-report" },
            { "reportGhost", "DriftGuardK2511j", "character-report" },
        }) do
            local name, guardName, mode = entry[1], entry[2], entry[3]
            local ok, err = pcall(function()
                for _, fn in ipairs(filtergc("function", { Name = name }, false)) do
                    if debug.info(fn, "s") == prefix .. guardName and not hooks[fn] then
                        local original
                        original = hookfunction(fn, function(...)
                            local state = _G.__BeverlyMovementReportState
                            local owner = mode == "weapon" and select(1, ...) or nil
                            local characterScoped = mode == "character-skip" or mode == "character-report"
                            local currentChar = LocalPlayer.Character
                            local ownCharacter = not characterScoped or (currentChar ~= nil and select(1, ...) == currentChar)
                            if type(state) == "function" and state() and ownCharacter and (mode ~= "weapon" or owner == LocalPlayer) then
                                stats.blocked = stats.blocked + 1
                                local key = guardName .. "/" .. name
                                stats.byScript[key] = (stats.byScript[key] or 0) + 1
                                if mode == "skip" or mode == "character-skip" then
                                    stats.pullChecksBypassed = (stats.pullChecksBypassed or 0) + 1
                                    return true
                                end
                                stats.reportsSuppressed = (stats.reportsSuppressed or 0) + 1
                                return nil
                            end
                            if type(original) == "function" then return original(...) end
                        end)
                        if type(original) ~= "function" then
                            if type(restorefunction) == "function" then pcall(restorefunction, fn) end
                            error("report hook did not return its original function")
                        end
                        hooks[fn] = guardName
                        hooks[original] = guardName .. "/original"
                        stats.installed[guardName] = true
                        stats.installed[guardName .. "/" .. name] = true
                    end
                end
            end)
            if not ok then stats.lastError = tostring(err) end
        end
        stats.advancedReady = stats.installed["DriftGuardK2511j/skipChar"] == true
            and stats.installed["DriftGuardK2511j/report"] == true
            and stats.installed["DriftGuardK2511j/reportStuck"] == true
            and stats.installed["DriftGuardK2511j/reportGhost"] == true
        stats.lastScan = os.clock()
        stats.ready = stats.installed["MoveWatchK2611h/send"] == true and stats.installed["StandStillK2511p/skipChar"] == true and stats.installed["DriftGuardK2511j/skipChar"] == true
        stats.closureReady = stats.ready
        if EldforgeHub.updateMovementCallbackGuard then stats.ready=EldforgeHub.updateMovementCallbackGuard() end
        EldforgeHub.MovementReportStats = stats
        return stats.ready
    end
    EldforgeHub.ensureNamecallHook = ensureNamecallHook

    -- Hookless physical landing cushion for No Fall Damage (sets PlatformStand 1 tick near ground so FallDamageClient skips drop)
    local fallExemptHum = nil
    local function releaseFallExemption()
        fallExemptHum = nil
        setPhysicsHold("Fall", false)
    end
    EldforgeHub.releaseFallExemption = releaseFallExemption
    regCleanup(releaseFallExemption)
    EldforgeHub.regConn(RunService.Heartbeat:Connect(function()
        -- The landing cushion owns only one heartbeat, never a grounded-state latch.
        if fallExemptHum then
            releaseFallExemption()
            return
        end
        if not isAliveEpoch() or EldforgeHub.isGroundedMovement() or not S.player.noFallDmg or S.player.flyEnabled then
            return
        end
        local char = getChar()
        local hrp = getHRP(char)
        local hum = getHum(char)
        if not hrp or not hum or hum.Health <= 0 or hum.PlatformStand or isMoveActive() then return end
        local vy = hrp.AssemblyLinearVelocity.Y
        if vy < -42 and hum.FloorMaterial == Enum.Material.Air then
            local rp = RaycastParams.new()
            rp.FilterType = Enum.RaycastFilterType.Exclude
            rp.FilterDescendantsInstances = { char }
            local hit = Workspace:Raycast(hrp.Position, Vector3.new(0, -10, 0), rp)
            if hit then
                fallExemptHum = hum
                setPhysicsHold("Fall", true)
                hrp.AssemblyLinearVelocity = Vector3.new(hrp.AssemblyLinearVelocity.X, -15, hrp.AssemblyLinearVelocity.Z)
            end
        end
    end))

    -- SNAPBACK PHYSICS BRIDGE: preserve the existing target path without the ground solver pushing it away.
    local function updateSnapbackPhysicsBridge()
        local combat=EldforgeHub.Combat
        local movement=combat and combat.movement
        local ownsTarget=combat and (combat.holdTarget~=nil or combat.holdCF~=nil or combat.retreatCF~=nil)
        local active=isAliveEpoch() and S.farm.movementGuard and isLocalAlive()
            and not (EldforgeHub.isGroundedMovement and EldforgeHub.isGroundedMovement())
            and (S.farm.enabled or S.quests.autoStoryQuest) and ownsTarget
            and not combat.playerGuardPaused and not S.player.flyEnabled
            and not isMoveActive() and not (movement and movement.blocked)
        -- Use the existing reference-counted ownership helpers; never touch another feature's owner.
        setPhysicsHold("SnapbackGuard",active==true)
        setNoclipOwner("SnapbackGuard",active==true)
        local stats=_G.__BeverlyMovementReportStats
        if stats then stats.physicsBridgeActive=active==true end
    end
    -- END SNAPBACK PHYSICS BRIDGE FUNCTION
    regConn(RunService.PreSimulation:Connect(updateSnapbackPhysicsBridge))
    regCleanup(function()
        setPhysicsHold("SnapbackGuard",false)
        setNoclipOwner("SnapbackGuard",false)
        if _G.__BeverlyMovementReportStats then _G.__BeverlyMovementReportStats.physicsBridgeActive=false end
    end)

    -- Pre-arm only the identified local guard closures. No CFrame/speed/target writer is changed.
    ensureNamecallHook()
    function EldforgeHub.getSnapbackGuardStatus()
        local stats=_G.__BeverlyMovementReportStats or {}
        local active=type(_G.__BeverlyMovementReportState)=="function" and _G.__BeverlyMovementReportState() or false
        return {version=_G.__BeverlyMovementReportHookVersion,ready=stats.ready==true,active=active,
            scope=stats.scope,installed=stats.installed,advancedReady=stats.advancedReady==true,physicsBridgeActive=stats.physicsBridgeActive==true,
            driftChecksBypassed=stats.byScript and stats.byScript["DriftGuardK2511j/skipChar"] or 0,
            pullChecksBypassed=stats.pullChecksBypassed or 0,
            reportsSuppressed=stats.reportsSuppressed or 0,lastError=stats.lastError,lastScan=stats.lastScan,
            callbacks=EldforgeHub.MovementCallbackStats,closureReady=stats.closureReady,
            flight=EldforgeHub.FlightMovementStatus,physicsPhase="PreSimulation"}
    end
    regConn(LocalPlayer.CharacterAdded:Connect(function()
        task.defer(function() if isAliveEpoch() then ensureNamecallHook() end end)
    end))
    local guardScripts = LocalPlayer:FindFirstChild("PlayerScripts")
    guardScripts = guardScripts and guardScripts:FindFirstChild("RojoClient")
    if guardScripts then
        regConn(guardScripts.ChildAdded:Connect(function(child)
            if child.Name=="MoveWatchK2611h" or child.Name=="StandStillK2511p" or child.Name=="WeaponFloatGuardK2511j" or child.Name=="DriftGuardK2511j" then
                task.defer(function() if isAliveEpoch() then ensureNamecallHook() end end)
            end
        end))
    end
    spawnLoop("SnapbackGuardRefresh",function()
        updateMovementCallbackGuard()
        -- No repeated GC scans once all known closures are installed.
        local stats=EldforgeHub.MovementReportStats
        local installed=stats and stats.installed or {}
        if not installed["MoveWatchK2611h/send"] or not installed["StandStillK2511p/skipChar"]
            or not installed["StandStillK2511p/report"] or not installed["WeaponFloatGuardK2511j/report"]
            or not installed["DriftGuardK2511j/skipChar"] or not installed["DriftGuardK2511j/report"]
            or not installed["DriftGuardK2511j/reportStuck"] or not installed["DriftGuardK2511j/reportGhost"] then
            ensureNamecallHook()
        end
        task.wait(2)
    end)

    -- ========================================================================
    -- 2. WALKSPEED, JUMPHEIGHT, FLIGHT, NOCLIP, STAMINA, NO DASH CD, ZOOM/FOV
    -- ========================================================================
    local function setCharNoclip(state)
        setNoclipOwner("Player", state)
    end
    regCleanup(function() setCharNoclip(false) end)

    local prevFlyOn = false
    local flightRoot, flightCommand, flightStartedAt = nil, nil, nil
    local flightStats = { active = false, corrections = 0, maxCorrection = 0, history = {} }
    EldforgeHub.FlightMovementStatus = flightStats
    local function stopFlightCleanly()
        local hrp = getHRP()
        setPhysicsHold("Fly", false)
        setNoclipOwner("Fly", false)
        flightRoot, flightCommand, flightStartedAt = nil, nil, nil
        flightStats.active = false
        if hrp then
            hrp.AssemblyLinearVelocity = Vector3.zero
            hrp.AssemblyAngularVelocity = Vector3.zero
        end
    end
    regCleanup(stopFlightCleanly)

    local origCamFov = Workspace.CurrentCamera and Workspace.CurrentCamera.FieldOfView or 70
    local origMaxZoom = LocalPlayer.CameraMaxZoomDistance or 40

    regCleanup(function()
        local cam = Workspace.CurrentCamera
        if cam then cam.FieldOfView = origCamFov end
        pcall(function() LocalPlayer.CameraMaxZoomDistance = origMaxZoom end)
        local hum = getHum()
        if hum then
            hum.WalkSpeed = 16
            hum.JumpHeight = 7.2
        end
    end)

    -- Lighting backup for FullBright
    local origLighting = {
        Brightness    = Lighting.Brightness,
        ClockTime     = Lighting.ClockTime,
        FogEnd        = Lighting.FogEnd,
        GlobalShadows = Lighting.GlobalShadows,
        Ambient       = Lighting.Ambient,
    }
    local function restoreLighting()
        for k, v in pairs(origLighting) do
            pcall(function() Lighting[k] = v end)
        end
    end
    regCleanup(restoreLighting)

    -- FLIGHT PHYSICS WRITER: one bounded CFrame step per simulation frame.
    -- No timed ground/state spoofing and no extra catch-up teleport after a correction.
    local function updateFlightMovement(dt)
        if EldforgeHub.isGroundedMovement and EldforgeHub.isGroundedMovement() then
            if prevFlyOn then prevFlyOn = false; stopFlightCleanly() end
            setCharNoclip(false)
            return
        end
        if not isAliveEpoch() then
            if prevFlyOn then prevFlyOn = false; stopFlightCleanly() end
            return
        end
        local char = getChar()
        local hum = getHum(char)
        local hrp = getHRP(char)
        local cam = Workspace.CurrentCamera
        if S.player.flyEnabled and hrp and hum and hum.Health > 0 and cam then
            if not prevFlyOn then
                EldforgeHub.cancelMove()
            end
            prevFlyOn = true
            releaseFallExemption()
            setPhysicsHold("Fly", true)
            setNoclipOwner("Fly", true)
            hrp.AssemblyLinearVelocity = Vector3.zero
            hrp.AssemblyAngularVelocity = Vector3.zero

            local dir = Vector3.zero
            if UserInputService:IsKeyDown(Enum.KeyCode.W) then dir = dir + cam.CFrame.LookVector end
            if UserInputService:IsKeyDown(Enum.KeyCode.S) then dir = dir - cam.CFrame.LookVector end
            if UserInputService:IsKeyDown(Enum.KeyCode.D) then dir = dir + cam.CFrame.RightVector end
            if UserInputService:IsKeyDown(Enum.KeyCode.A) then dir = dir - cam.CFrame.RightVector end
            if UserInputService:IsKeyDown(Enum.KeyCode.Space) or UserInputService:IsKeyDown(Enum.KeyCode.E) then
                dir = dir + Vector3.yAxis
            end
            if UserInputService:IsKeyDown(Enum.KeyCode.LeftControl) or UserInputService:IsKeyDown(Enum.KeyCode.Q) then
                dir = dir - Vector3.yAxis
            end

            local spd = math.clamp(tonumber(S.player.flySpeed) or 80, 15, 350)
            local stepDt = tonumber(dt) or 0
            if stepDt ~= stepDt then stepDt = 0 end
            stepDt = math.clamp(stepDt, 0, 0.06)
            if flightRoot ~= hrp then
                flightRoot, flightCommand, flightStartedAt = hrp, nil, os.clock()
            end
            if flightCommand then
                local displacement = (hrp.Position - flightCommand.Position).Magnitude
                if displacement > math.max(2, spd * stepDt * 1.5) then
                    flightStats.corrections = flightStats.corrections + 1
                    flightStats.maxCorrection = math.max(flightStats.maxCorrection, displacement)
                    table.insert(flightStats.history, { time = os.clock(), displacement = displacement })
                    if #flightStats.history > 16 then table.remove(flightStats.history, 1) end
                    flightStats.lastAction = "REBASE_CONTINUE"
                end
            end
            flightStats.active = true
            flightStats.airSeconds = os.clock() - flightStartedAt
            flightStats.speed = spd
            local stepPos = hrp.Position
            if dir.Magnitude > 0.05 then
                stepPos = stepPos + dir.Unit * (spd * stepDt)
            end
            local flatCam = cam.CFrame.LookVector
            local flatDir = Vector3.new(flatCam.X, 0, flatCam.Z)
            local lookGoal = (flatDir.Magnitude > 0.05) and (stepPos + flatDir) or (stepPos + Vector3.new(0, 0, -1))
            local flightGoal = CFrame.lookAt(stepPos, lookGoal)
            if EldforgeHub.applyMovementStep then
                flightCommand = EldforgeHub.applyMovementStep(hrp, flightGoal, stepDt, spd)
            else
                hrp.CFrame = flightGoal
                flightCommand = hrp.CFrame
            end
        else
            if prevFlyOn then
                prevFlyOn = false
                stopFlightCleanly()
            end
        end
        setCharNoclip(S.player.noclip == true)
    end
    -- END FLIGHT PHYSICS WRITER
    regConn(RunService.PreSimulation:Connect(updateFlightMovement))

    local BIND_PLAYER = "BeverlyEldforgePlayer_" .. tostring(EldforgeHub.Epoch)
    RunService:BindToRenderStep(BIND_PLAYER, Enum.RenderPriority.Character.Value + 1, function(dt)
        if not isAliveEpoch() then return end

        local char = getChar()
        local hum  = getHum(char)
        local hrp  = getHRP(char)
        local cam  = Workspace.CurrentCamera

        -- WalkSpeed / JumpHeight
        if hum and hum.Health > 0 then
            if S.player.wsEnabled and not EldforgeHub.isGroundedMovement() then
                hum.WalkSpeed = tonumber(S.player.walkSpeed) or 32
            end
            if S.player.jhEnabled and not EldforgeHub.isGroundedMovement() then
                hum.JumpHeight = tonumber(S.player.jumpHeight) or 14
            end
        end

        -- Infinite Stamina
        if S.player.infStamina and char then
            local maxS = tonumber(char:GetAttribute("MaxStamina")) or 100
            if (tonumber(char:GetAttribute("Stamina")) or 0) < maxS then
                pcall(function() char:SetAttribute("Stamina", maxS) end)
            end
        end

        -- No Dash Cooldown
        if S.player.noDashCd and char then
            local cds = ReplicatedStorage:FindFirstChild("GameData") and ReplicatedStorage.GameData:FindFirstChild("Cooldowns")
            local myCd = cds and cds:FindFirstChild(char.Name)
            if myCd then
                local dashNode = myCd:FindFirstChild("Dash")
                if dashNode then pcall(function() dashNode:Destroy() end) end
            end
        end

        -- Visuals: FOV, Zoom, FullBright, No Screen Shake
        if cam then
            if S.vis.fovEnabled then
                cam.FieldOfView = tonumber(S.vis.fov) or 80
            elseif S.vis.noShake then
                cam.FieldOfView = origCamFov
            end
        end
        if S.vis.infZoom then
            LocalPlayer.CameraMaxZoomDistance = 400
        end
        if S.vis.fullBright then
            Lighting.Brightness = 2.4
            Lighting.ClockTime = 14
            Lighting.FogEnd = 100000
            Lighting.GlobalShadows = false
            Lighting.Ambient = Color3.fromRGB(165, 165, 175)
        end
    end)

    regCleanup(function()
        pcall(function() RunService:UnbindFromRenderStep(BIND_PLAYER) end)
    end)

    function EldforgeHub.setFullBrightEnabled(on)
        S.vis.fullBright = on
        if not on then restoreLighting() end
    end

    -- ========================================================================
    -- 3. INSTANT PROMPTS, CLICK TP, DEATH TP BACK & ANTI-AFK
    -- ========================================================================
    local origPromptHolds = {}
    local function restorePrompts()
        for pp, orig in pairs(origPromptHolds) do
            if pp and pp.Parent then pcall(function() pp.HoldDuration = orig end) end
            origPromptHolds[pp] = nil
        end
    end
    regCleanup(restorePrompts)

    regConn(ProximityPromptService.PromptShown:Connect(function(pp)
        if not isAliveEpoch() or not S.player.instantPrompts then return end
        -- Leave Trees/Ores (math.huge hold mechanic) intact so gather mechanics work naturally
        if pp.HoldDuration > 15 then return end
        if origPromptHolds[pp] == nil then
            origPromptHolds[pp] = pp.HoldDuration
        end
        pcall(function() pp.HoldDuration = 0 end)
    end))

    -- Click TP (Ctrl + Left Click)
    regConn(UserInputService.InputBegan:Connect(function(inp, gp)
        if gp or not isAliveEpoch() then return end
        if S.player.clickTp and inp.UserInputType == Enum.UserInputType.MouseButton1 then
            if UserInputService:IsKeyDown(Enum.KeyCode.LeftControl) or UserInputService:IsKeyDown(Enum.KeyCode.RightControl) then
                local cam = Workspace.CurrentCamera
                local hrp = getHRP()
                if cam and hrp then
                    local mp = UserInputService:GetMouseLocation()
                    local ray = cam:ViewportPointToRay(mp.X, mp.Y)
                    local rp = RaycastParams.new()
                    rp.FilterType = Enum.RaycastFilterType.Exclude
                    rp.FilterDescendantsInstances = { getChar() }
                    local res = Workspace:Raycast(ray.Origin, ray.Direction * 1500, rp)
                    if res then
                        moveToCFrame(CFrame.new(res.Position + Vector3.new(0, 4, 0)), true)
                    end
                end
            end
        end
    end))

    -- TP Back On Death
    local lastDeathCF = nil
    local function hookCharDeath(char)
        if not char then return end
        local hum = char:WaitForChild("Humanoid", 5)
        if hum then
            regConn(hum.Died:Connect(function()
                if not isAliveEpoch() then return end
                local hrp = char:FindFirstChild("HumanoidRootPart")
                if hrp then lastDeathCF = hrp.CFrame end
            end))
        end
    end
    if LocalPlayer.Character then hookCharDeath(LocalPlayer.Character) end
    regConn(LocalPlayer.CharacterAdded:Connect(function(newChar)
        hookCharDeath(newChar)
        if isAliveEpoch() and S.player.tpBackOnDeath and lastDeathCF then
            local saved = lastDeathCF
            lastDeathCF = nil
            task.spawn(function()
                local hrp = newChar:WaitForChild("HumanoidRootPart", 8)
                task.wait(0.35)
                if hrp and isAliveEpoch() then
                    moveToCFrame(saved + Vector3.new(0, 3, 0), not S.ui.safeGlide)
                    notify("Death Return", "Returned to last location!", 3)
                end
            end)
        end
    end))

    -- Anti-AFK
    regConn(LocalPlayer.Idled:Connect(function()
        if not isAliveEpoch() or not S.player.antiAfk then return end
        pcall(function()
            local vu = game:GetService("VirtualUser")
            vu:CaptureController()
            vu:ClickButton2(Vector2.new())
        end)
    end))

    -- ========================================================================
    -- 4. STAFF DETECTOR, PLAYERGUARD & NEARBY RETREAT
    -- ========================================================================
    local alertedStaff = {}
    local function checkPlayerStaff(plr)
        if not plr or plr == LocalPlayer or alertedStaff[plr.UserId] then return false end
        local isStaff, reason = false, ""
        if ELD.ADMIN_IDS[plr.UserId] then
            isStaff = true; reason = "ADMINISTRATORS list"
        else
            local okR, rank = pcall(function() return plr:GetRankInGroup(ELD.GROUP_ID) end)
            if okR and type(rank) == "number" and rank >= 50 then
                isStaff = true; reason = "Group Rank " .. tostring(rank)
            else
                local okRole, role = pcall(function() return plr:GetRoleInGroup(ELD.GROUP_ID) end)
                if okRole and type(role) == "string" then
                    local low = role:lower()
                    for _, kw in ipairs({ "owner", "dev", "admin", "mod", "staff", "manager", "tester", "creator" }) do
                        if low:find(kw, 1, true) then
                            isStaff = true; reason = "Role: " .. role; break
                        end
                    end
                end
            end
        end
        if isStaff then
            alertedStaff[plr.UserId] = true
            notify("STAFF DETECTED", ("%s (@%s) · %s"):format(plr.DisplayName, plr.Name, reason), 8)
            if type(EldforgeHub.sendWebhook) == "function" and S.guard.webhookEvents.Staff then
                EldforgeHub.sendWebhook("Staff Detected", ("%s (@%s) joined server (%s)"):format(plr.DisplayName, plr.Name, reason), 16729156)
            end
            if S.guard.staffAction == "Server Hop" and type(EldforgeHub.hopServer) == "function" then
                EldforgeHub.hopServer()
            elseif S.guard.staffAction == "Sky Hide" then
                local hrp = getHRP()
                if hrp then moveToCFrame(hrp.CFrame + Vector3.new(0, 260, 0), true) end
            end
        end
        return isStaff
    end

    regConn(Players.PlayerAdded:Connect(function(plr)
        if isAliveEpoch() and S.guard.staffDetect then
            task.delay(0.5, function() checkPlayerStaff(plr) end)
        end
    end))

    spawnLoop("SafetyGuard", function()
        if not isAliveEpoch() then return end

        if S.guard.staffDetect then
            for _, plr in ipairs(Players:GetPlayers()) do
                checkPlayerStaff(plr)
            end
        end

        if isLocalAlive() and (S.guard.playerGuard or S.guard.nearbyRetreat) then
            local hrp = getHRP()
            local myPos = hrp and hrp.Position
            if myPos then
                local nearestPlrDist, nearestPlrName = math.huge, nil
                for _, plr in ipairs(Players:GetPlayers()) do
                    if plr ~= LocalPlayer and plr.Character then
                        local okFr, isFr = pcall(function() return LocalPlayer:IsFriendsWith(plr.UserId) end)
                        if not (okFr and isFr) then
                            local pPos = getModelPos(plr.Character)
                            if pPos then
                                local d = (pPos - myPos).Magnitude
                                if d < nearestPlrDist then
                                    nearestPlrDist = d
                                    nearestPlrName = plr.Name
                                end
                            end
                        end
                    end
                end

                if S.guard.playerGuard then
                    local gRange = tonumber(S.guard.guardRange) or 90
                    local shouldPause = nearestPlrDist <= gRange
                    if shouldPause ~= EldforgeHub.Combat.playerGuardPaused then
                        EldforgeHub.Combat.playerGuardPaused = shouldPause
                        notify("PlayerGuard", shouldPause and ("Paused farming (" .. tostring(nearestPlrName) .. " within " .. gRange .. "m)") or "Player left range — resuming!", 3)
                    end
                else
                    EldforgeHub.Combat.playerGuardPaused = false
                end

                if S.guard.nearbyRetreat and nearestPlrDist <= (tonumber(S.guard.retreatRange) or 60) then
                    local act = S.guard.retreatAction
                    if act == "Server Hop" and type(EldforgeHub.hopServer) == "function" then
                        EldforgeHub.hopServer()
                    elseif act == "Hearthvale Safe" then
                        EldforgeHub.teleportToPlace("Adventurers' Guild")
                    else
                        moveToCFrame(CFrame.new(myPos.X, myPos.Y + 240, myPos.Z), true)
                    end
                    task.wait(2.5)
                end
            end
        else
            EldforgeHub.Combat.playerGuardPaused = false
        end

        task.wait(0.45)
    end)

    -- ========================================================================
    -- 5. STREAMING-PROOF DRAWING ESP + PLAYER CHAMS
    -- ========================================================================
    local hasDrawing = (type(Drawing) == "table" or type(Drawing) == "function")
    local espPool = {} -- [key] = { box, name, hpBg, hpFill, tracer }
    local chamPool = {} -- [model] = Highlight

    local function newDrawingObj(kind, props)
        if not hasDrawing then return nil end
        local ok, obj = pcall(Drawing.new, kind)
        if not ok or not obj then return nil end
        for k, v in pairs(props) do
            pcall(function() obj[k] = v end)
        end
        return obj
    end

    local function getOrAllocSlot(key)
        if espPool[key] then return espPool[key] end
        local slot = {
            box    = newDrawingObj("Square", { Visible = false, Thickness = 1.4, Filled = false }),
            name   = newDrawingObj("Text",   { Visible = false, Center = true, Outline = true, Size = 13, Font = 2 }),
            hpBg   = newDrawingObj("Line",   { Visible = false, Thickness = 3, Color = Color3.new(0, 0, 0) }),
            hpFill = newDrawingObj("Line",   { Visible = false, Thickness = 2, Color = Color3.fromRGB(74, 222, 128) }),
            tracer = newDrawingObj("Line",   { Visible = false, Thickness = 1.2 }),
            active = false,
        }
        espPool[key] = slot
        return slot
    end

    local function hideAllESP()
        for _, slot in pairs(espPool) do
            if slot.box then slot.box.Visible = false end
            if slot.name then slot.name.Visible = false end
            if slot.hpBg then slot.hpBg.Visible = false end
            if slot.hpFill then slot.hpFill.Visible = false end
            if slot.tracer then slot.tracer.Visible = false end
        end
        for m, hl in pairs(chamPool) do
            pcall(function() hl:Destroy() end)
            chamPool[m] = nil
        end
    end

    regCleanup(function()
        for _, slot in pairs(espPool) do
            for _, obj in ipairs({ slot.box, slot.name, slot.hpBg, slot.hpFill, slot.tracer }) do
                if obj then pcall(function() obj:Remove() end) end
            end
        end
        table.clear(espPool)
        hideAllESP()
    end)

    local function drawEntitySlot(key, worldPos, labelText, col, hpFrac, modelForCham, dist)
        local cam = Workspace.CurrentCamera
        if not cam or not worldPos then return end
        local slot = getOrAllocSlot(key)
        local sp, onScr = cam:WorldToViewportPoint(worldPos + Vector3.new(0, 2, 0))
        local maxD = tonumber(S.esp.maxDist) or 1500
        if dist > maxD then return end

        -- Chams for players (cap active highlights cleanly at 25)
        if modelForCham and S.esp.chams then
            if not chamPool[modelForCham] or not chamPool[modelForCham].Parent then
                local chamCount = 0
                for _ in pairs(chamPool) do chamCount = chamCount + 1 end
                if chamCount < 25 then
                    local hl = Instance.new("Highlight")
                    hl.Name = "BeverlyCham"
                    hl.FillColor = col
                    hl.OutlineColor = Color3.new(1, 1, 1)
                    hl.FillTransparency = 0.72
                    hl.OutlineTransparency = 0.2
                    hl.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
                    hl.Parent = modelForCham
                    chamPool[modelForCham] = hl
                end
            end
        end

        if not onScr or sp.Z <= 0 then return end
        slot.active = true
        local scaleH = math.clamp(1600 / math.max(sp.Z, 4), 16, 110)
        local boxW = scaleH * 0.65

        if slot.box and S.esp.boxes then
            slot.box.Size = Vector2.new(boxW, scaleH)
            slot.box.Position = Vector2.new(sp.X - boxW * 0.5, sp.Y - scaleH * 0.4)
            slot.box.Color = col
            slot.box.Visible = true
        end

        if slot.name and S.esp.names then
            local dTxt = S.esp.distance and (" [" .. math.floor(dist) .. "m]") or ""
            slot.name.Text = labelText .. dTxt
            slot.name.Color = col
            slot.name.Position = Vector2.new(sp.X, sp.Y - scaleH * 0.4 - 16)
            slot.name.Visible = true
        end

        if hpFrac and S.esp.healthBar and slot.hpBg and slot.hpFill then
            local bx = sp.X - boxW * 0.5 - 5
            local topY = sp.Y - scaleH * 0.4
            local botY = topY + scaleH
            slot.hpBg.From = Vector2.new(bx, topY)
            slot.hpBg.To   = Vector2.new(bx, botY)
            slot.hpBg.Visible = true

            local f = math.clamp(hpFrac, 0, 1)
            slot.hpFill.From = Vector2.new(bx, botY)
            slot.hpFill.To   = Vector2.new(bx, botY - scaleH * f)
            slot.hpFill.Color = Color3.fromRGB(math.floor(255 * (1 - f)), math.floor(220 * f), 80)
            slot.hpFill.Visible = true
        end

        if slot.tracer and S.esp.tracers then
            slot.tracer.From = Vector2.new(cam.ViewportSize.X * 0.5, cam.ViewportSize.Y - 12)
            slot.tracer.To   = Vector2.new(sp.X, sp.Y)
            slot.tracer.Color = col
            slot.tracer.Visible = true
        end
    end

    local BIND_ESP = "BeverlyEldforgeESP_" .. tostring(EldforgeHub.Epoch)
    RunService:BindToRenderStep(BIND_ESP, Enum.RenderPriority.Last.Value, function()
        if not isAliveEpoch() then return end
        if not S.esp.enabled or not hasDrawing then
            hideAllESP()
            return
        end

        for _, slot in pairs(espPool) do
            slot.active = false
        end

        local myPos = getHRP() and getHRP().Position
        local cam = Workspace.CurrentCamera
        local refPos = myPos or (cam and cam.CFrame.Position) or Vector3.zero
        local srvNow = Workspace:GetServerTimeNow()

        -- 1. Players
        if S.esp.players then
            for _, plr in ipairs(Players:GetPlayers()) do
                if plr ~= LocalPlayer and plr.Character then
                    local pos = getModelPos(plr.Character)
                    if pos then
                        local dist = (pos - refPos).Magnitude
                        if dist <= 180 or S.esp.farPlayers then
                            local hum = plr.Character:FindFirstChildOfClass("Humanoid")
                            local frac = (hum and hum.MaxHealth > 0) and (hum.Health / hum.MaxHealth) or 1
                            drawEntitySlot("P_" .. plr.UserId, pos, plr.DisplayName, Color3.fromRGB(96, 165, 250), frac, plr.Character, dist)
                        end
                    end
                end
            end
        end

        -- 2. Mobs & Bosses
        if S.esp.mobs or S.esp.bosses then
            for _, mob in ipairs(getAllMobs(S.esp.maxDist)) do
                local boss = isBossModel(mob)
                if (boss and S.esp.bosses) or ((not boss) and S.esp.mobs) then
                    local pos = getModelPos(mob)
                    if pos then
                        local dist = (pos - refPos).Magnitude
                        local hp, maxHp = getMobHP(mob)
                        local frac = (maxHp > 0) and (hp / maxHp) or 1
                        local lv = mob:GetAttribute("MobLevel")
                        local lbl = (lv and ("Lv." .. tostring(lv) .. " ") or "") .. getMobDisplayName(mob)
                        local col = boss and Color3.fromRGB(251, 146, 60) or Color3.fromRGB(248, 113, 113)
                        drawEntitySlot("M_" .. mob:GetDebugId(), pos, lbl, col, frac, nil, dist)
                    end
                end
            end
        end

        -- 3. Coin Chests
        if S.esp.chests then
            local decor = Workspace:FindFirstChild("EldforgeAddonsDecor")
            local chests = decor and decor:FindFirstChild("GoblinCoinChests")
            if chests then
                for _, ch in ipairs(chests:GetChildren()) do
                    local pos = getModelPos(ch)
                    if pos then
                        local readyAt = tonumber(ch:GetAttribute("ChestReadyAt")) or 0
                        local rem = readyAt - srvNow
                        local txt = (rem <= 0) and "Coin Chest [READY]" or ("Coin Chest (" .. math.ceil(rem) .. "s)")
                        local col = (rem <= 0) and Color3.fromRGB(74, 222, 128) or Color3.fromRGB(161, 161, 170)
                        drawEntitySlot("C_" .. ch:GetDebugId(), pos, txt, col, nil, nil, (pos - refPos).Magnitude)
                    end
                end
            end
        end

        -- 4. Resources (Trees / Ores / Herbs)
        if S.esp.resources then
            local hf = Workspace:FindFirstChild("HerbNodes")
            if hf then
                for _, h in ipairs(hf:GetChildren()) do
                    local pos = getModelPos(h)
                    if pos then
                        drawEntitySlot("H_" .. h:GetDebugId(), pos, h.Name, Color3.fromRGB(52, 211, 153), nil, nil, (pos - refPos).Magnitude)
                    end
                end
            end
            local sp = Workspace:FindFirstChild("Spawners")
            local ores = sp and sp:FindFirstChild("Resources") and sp.Resources:FindFirstChild("Ores")
            if ores then
                for _, o in ipairs(ores:GetChildren()) do
                    local hp = tonumber(o:GetAttribute("Health"))
                    if (not hp or hp > 0) then
                        local pos = getModelPos(o)
                        if pos then
                            drawEntitySlot("O_" .. o:GetDebugId(), pos, o.Name, Color3.fromRGB(167, 139, 250), nil, nil, (pos - refPos).Magnitude)
                        end
                    end
                end
            end
        end

        -- 5. NPCs
        if S.esp.npcs then
            local inter = Workspace:FindFirstChild("Interactive")
            local npcs = inter and inter:FindFirstChild("NPCs")
            if npcs then
                for _, n in ipairs(npcs:GetChildren()) do
                    local pos = getModelPos(n)
                    if pos then
                        drawEntitySlot("N_" .. n:GetDebugId(), pos, n.Name, Color3.fromRGB(250, 204, 21), nil, nil, (pos - refPos).Magnitude)
                    end
                end
            end
        end

        -- Hide unused slots
        for _, slot in pairs(espPool) do
            if not slot.active then
                if slot.box then slot.box.Visible = false end
                if slot.name then slot.name.Visible = false end
                if slot.hpBg then slot.hpBg.Visible = false end
                if slot.hpFill then slot.hpFill.Visible = false end
                if slot.tracer then slot.tracer.Visible = false end
            end
        end
    end)

    regCleanup(function()
        pcall(function() RunService:UnbindFromRenderStep(BIND_ESP) end)
    end)

    function EldforgeHub.runFPSBoost()
        S.vis.fpsBoost = true
        pcall(function() Lighting.GlobalShadows = false end)
        for _, d in ipairs(Workspace:GetDescendants()) do
            if d:IsA("ParticleEmitter") or d:IsA("Trail") or d:IsA("Beam") then
                pcall(function() d.Enabled = false end)
            elseif d:IsA("Decal") or d:IsA("Texture") then
                pcall(function() d.Transparency = 1 end)
            end
        end
        notify("FPS Booster", "Disabled non-essential particles, trails & textures!", 3)
    end
end
