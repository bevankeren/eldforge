-- ============================================================================
-- FLUFFY — 08 CHARACTER STATE, RUNTIME GUARDS & OVERLAY
-- ============================================================================
do (function()
    local S              = ClientCtx.S
    local ELD            = ClientCtx.ELD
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
    local moveToCFrame   = ClientCtx.moveToCFrame
    local setSwimHold    = ClientCtx.setSwimHold
    local setPhysicsHold = ClientCtx.setPhysicsHold
    local setNoclipOwner = ClientCtx.setNoclipOwner
    local isMoveActive   = ClientCtx.isMoveActive
    local notify         = ClientCtx.notify

    -- ========================================================================
    -- 1. SCOPED CLIENT MOVEMENT REPORT GUARD + FALL EXEMPT CUSHION
    -- Keep the legacy public function name; never replace game.__namecall.
    -- ========================================================================
    -- Registered callbacks may inline skip/report helpers. Hooking named helpers alone
    -- does not prevent those callback bodies from pulling the root or sending reports.
    -- Only exact, observed local guard sources are managed; other game code is untouched.
    -- BEGIN MOVEMENT CALLBACK GUARD
    local function getOwnershipLedger()
        local ledger = rawget(_G, "__ClientOwnership")
        if type(ledger) ~= "table" or ledger.version ~= 1 then
            ledger = {
                version = 1,
                callbacks = {},
                upvalues = {},
                extLinks = {},
                closureHooks = {},
                sprint = nil,
                conflicts = {},
                runtimeMap = {},
            }
            _G.__ClientOwnership = ledger
        end
        ledger.callbacks = ledger.callbacks or {}
        ledger.upvalues = ledger.upvalues or {}
        ledger.extLinks = ledger.extLinks or {}
        ledger.closureHooks = ledger.closureHooks or {}
        ledger.conflicts = ledger.conflicts or {}
        ledger.runtimeMap = ledger.runtimeMap or {}
        return ledger
    end
    local function setQuarantineState(stats, nextState)
        stats.state = nextState
        stats.quarantineState = nextState
    end
    local callbackEntries, callbackLastScan = {}, -math.huge
    local callbackStats = {
        supported=false, ready=false, active=false, state="DISCOVERING", quarantineState="DISCOVERING",
        disabled=0, discovered=0, byScript={}, conflicts=0, runtimeMap={},
    }
    ClientCtx.MovementCallbackStats = callbackStats
    local function restoreMovementCallbacks()
        local ledger = getOwnershipLedger()
        local hadOwned = false
        for _, entry in ipairs(callbackEntries) do
            if entry.owned then hadOwned = true; break end
        end
        if hadOwned then setQuarantineState(callbackStats, "RESTORING") end
        local anyConflict = false
        for _, entry in ipairs(callbackEntries) do
            if entry.owned then
                local okCur, curEnabled = pcall(function() return entry.connection.Enabled end)
                if okCur and curEnabled == true then
                    entry.owned = false
                    entry.ownershipState = "restoreConflict"
                    anyConflict = true
                    callbackStats.conflicts = (callbackStats.conflicts or 0) + 1
                    table.insert(ledger.conflicts, {
                        kind = "callback", guard = entry.guard, signal = entry.signal,
                        reason = "externally re-enabled before restore", at = os.clock(),
                    })
                else
                    local ok, err = pcall(function() entry.connection:Enable() end)
                    if ok and entry.connection.Enabled == true then
                        entry.owned = false
                        entry.ownershipState = "restored"
                    else
                        entry.ownershipState = "restoreConflict"
                        anyConflict = true
                        callbackStats.conflicts = (callbackStats.conflicts or 0) + 1
                        callbackStats.lastError = tostring(err or "enable failed")
                        table.insert(ledger.conflicts, {
                            kind = "callback", guard = entry.guard, signal = entry.signal,
                            reason = callbackStats.lastError, at = os.clock(),
                        })
                    end
                end
                if entry.ledgerKey and ledger.callbacks[entry.ledgerKey] then
                    ledger.callbacks[entry.ledgerKey].state = entry.ownershipState
                end
            end
        end
        callbackStats.active, callbackStats.ready, callbackStats.disabled = false, false, 0
        setQuarantineState(callbackStats, anyConflict and "DEGRADED" or "RESTORED")
    end
    local function updateMovementCallbackGuard(forceScan)
        local ledger = getOwnershipLedger()
        local myEpoch = ClientCtx.Epoch or 1
        local active = isAliveEpoch() and type(_G.__ClientMoveReportState)=="function"
            and _G.__ClientMoveReportState() == true
        callbackStats.active = active
        callbackStats.supported = type(getconnections)=="function"
        if not callbackStats.supported then
            restoreMovementCallbacks()
            setQuarantineState(callbackStats, "DEGRADED")
            return false
        end
        local now = os.clock()
        local scanInterval = (callbackStats.scanComplete and #callbackEntries > 0) and 8 or 4
        local shouldScan = (forceScan and (now - callbackLastScan) >= 1.5)
            or ((active or #callbackEntries == 0) and (now - callbackLastScan) >= scanInterval)
        if shouldScan then
            callbackLastScan = now
            callbackStats.scanComplete=true
            setQuarantineState(callbackStats, "DISCOVERING")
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
                            -- Preserve RenderStepped FPS smoothers in StandStillK2511p & MoveWatchK2611h.
                            local isFps = (signalName == "RenderStepped")
                                and (guard == "StandStillK2511p" or guard == "MoveWatchK2611h")
                            local category = isFps and "fps_lifecycle" or "movement_guard"
                            local ledgerKey = signalName .. "|" .. guard .. "|" .. tostring(fn)
                            local existing
                            for _, entry in ipairs(callbackEntries) do
                                if entry.fn==fn and entry.signal==signalName then existing=entry;break end
                            end
                            if existing then
                                existing.connection=connection
                                existing.category=category
                                existing.quarantineTarget=not isFps
                                seen[existing]=true
                            elseif type(connection.Enabled)=="boolean" then
                                local prior = ledger.callbacks[ledgerKey]
                                local inherited = (not connection.Enabled) and prior
                                    and (prior.state == "disabledByThisEpoch" or prior.state == "inheritedOwned")
                                local initState = connection.Enabled and "active"
                                    or (inherited and "inheritedOwned" or "observedDisabled")
                                local entry={
                                    connection=connection, fn=fn, signal=signalName,
                                    guard=guard, category=category, quarantineTarget=not isFps,
                                    wasEnabled=connection.Enabled or (inherited == true),
                                    owned=(inherited == true), ownershipState=initState,
                                    ownerEpoch=inherited and myEpoch or nil, ledgerKey=ledgerKey,
                                }
                                ledger.callbacks[ledgerKey] = {
                                    guard=guard, signal=signalName, category=category,
                                    state=initState, ownerEpoch=entry.ownerEpoch,
                                }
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
                elseif entry.owned then
                    pcall(function() entry.connection:Enable() end)
                    if entry.ledgerKey and ledger.callbacks[entry.ledgerKey] then
                        ledger.callbacks[entry.ledgerKey].state = "restored"
                    end
                end
            end
            callbackEntries=retained
            -- Record explicit non-connection / UNSUPPORTED guard surfaces in runtimeMap.
            ledger.runtimeMap["StandStillK2511p/StandStillAfkK2611h"] = {
                kind = "BindToRenderStep", category = "correction", status = "UNSUPPORTED",
                note = "RenderStep binding calling Humanoid:Move(Vector3.zero) when state_2.engaged",
            }
            ledger.runtimeMap["StandStillK2511p/slowLoop"] = {
                kind = "task.spawn", category = "reporter", status = "UNSUPPORTED_TELEMETRY_COVERED",
                coveredBy = "CreepReportK2511p_proxy",
            }
            ledger.runtimeMap["WeaponFloatGuardK2511j/loop"] = {
                kind = "task.spawn", category = "correction_and_reporter", status = "UNSUPPORTED_TELEMETRY_COVERED",
                coveredBy = "WeaponFloatGuard_hook+DriftReportK2511j_proxy",
            }
            callbackStats.runtimeMap = ledger.runtimeMap
        end
        local disabled, discovered, byScript, allDisabled = 0, 0, {}, true
        local externalEnableDetected = false
        for _, entry in ipairs(callbackEntries) do
            local ok, err = pcall(function()
                discovered=discovered+1
                if not entry.quarantineTarget then
                    ledger.runtimeMap[entry.guard.."/"..entry.signal] = {
                        kind = "RBXScriptConnection", category = entry.category, status = "PRESERVED",
                    }
                    return
                end
                if active and entry.wasEnabled then
                    if entry.connection.Enabled then
                        entry.owned=true
                        entry.ownerEpoch=myEpoch
                        entry.ownershipState=entry.ownershipState=="inheritedOwned" and "inheritedOwned" or "disabledByThisEpoch"
                        entry.connection:Disable()
                    end
                    if entry.connection.Enabled then
                        allDisabled=false
                        entry.ownershipState="externallyOwned"
                        externalEnableDetected=true
                        return
                    end
                    disabled=disabled+1
                    byScript[entry.guard]=(byScript[entry.guard] or 0)+1
                elseif active and not entry.connection.Enabled then
                    entry.ownershipState=entry.owned and entry.ownershipState or "observedDisabled"
                    disabled=disabled+1
                    byScript[entry.guard]=(byScript[entry.guard] or 0)+1
                elseif active and entry.connection.Enabled and not entry.wasEnabled then
                    -- Pre-disabled connection was externally enabled while guard is active: do not silently ignore.
                    entry.ownershipState="externallyOwned"
                    externalEnableDetected=true
                    allDisabled=false
                elseif not active and entry.owned then
                    local okCur, curEn = pcall(function() return entry.connection.Enabled end)
                    if okCur and curEn == true then
                        entry.owned=false
                        entry.ownershipState="restoreConflict"
                        callbackStats.conflicts=(callbackStats.conflicts or 0)+1
                        table.insert(ledger.conflicts, {
                            kind="callback", guard=entry.guard, signal=entry.signal,
                            reason="externally re-enabled before inactive restore", at=now,
                        })
                    else
                        entry.connection:Enable()
                        entry.owned=false
                        entry.ownershipState="restored"
                    end
                end
                if entry.ledgerKey and ledger.callbacks[entry.ledgerKey] then
                    ledger.callbacks[entry.ledgerKey].state = entry.ownershipState
                    ledger.callbacks[entry.ledgerKey].ownerEpoch = entry.ownerEpoch
                end
                ledger.runtimeMap[entry.guard.."/"..entry.signal] = {
                    kind = "RBXScriptConnection", category = entry.category,
                    status = entry.ownershipState, enabled = entry.connection.Enabled,
                }
            end)
            if not ok then allDisabled=false;callbackStats.lastError=tostring(err) end
        end
        callbackStats.disabled,callbackStats.discovered,callbackStats.byScript=disabled,discovered,byScript
        local mandatoryCovered = (byScript.StandStillK2511p or 0)>0
            and (byScript.DriftGuardK2511j or 0)>0 and (byScript.MoveWatchK2611h or 0)>0
        local verified = active and callbackStats.scanComplete and allDisabled and mandatoryCovered and not externalEnableDetected
        if not active then
            callbackStats.ready = false
            setQuarantineState(callbackStats, "RESTORED")
        elseif verified then
            setQuarantineState(callbackStats, "VERIFIED")
            callbackStats.ready = true
            setQuarantineState(callbackStats, "ACTIVE")
        else
            local prevState = callbackStats.state
            callbackStats.ready = false
            setQuarantineState(callbackStats, "DEGRADED")
            local closureOk = _G.__ClientMoveReportStats and _G.__ClientMoveReportStats.closureReady == true
            if prevState ~= "DEGRADED" and (externalEnableDetected or not closureOk) and type(ClientCtx.stopAutomatedMovement) == "function" then
                local S = ClientCtx.S
                local moving = S and ((S.farm and S.farm.enabled) or (S.quests and S.quests.autoStoryQuest)
                    or (S.gather and S.gather.enabled) or (S.player and S.player.flyEnabled))
                local hasHold = ClientCtx.Combat and (ClientCtx.Combat.holdTarget ~= nil or ClientCtx.Combat.holdCF ~= nil)
                if moving or hasHold then
                    pcall(ClientCtx.stopAutomatedMovement, "GUARD_DEGRADED",
                        externalEnableDetected and "external_callback_reenable" or (callbackStats.lastError or "missing_mandatory_guard_coverage"))
                end
            end
        end
        callbackStats.lastUpdate=now
        local reportStats=_G.__ClientMoveReportStats
        if reportStats then reportStats.ready=callbackStats.ready; reportStats.quarantineState=callbackStats.state end
        return callbackStats.ready
    end
    ClientCtx.updateMovementCallbackGuard=updateMovementCallbackGuard
    regCleanup(restoreMovementCallbacks)
    -- END MOVEMENT CALLBACK GUARD

    local function ensureNamecallHook(forceScan)
        if ClientCtx.InstallLocked or not isAliveEpoch() then return false end
        local function computeGuardState()
            local grounded = ClientCtx.isGroundedMovement and ClientCtx.isGroundedMovement() or false
            local movement = ClientCtx.Combat and ClientCtx.Combat.movement
            local glide = type(ClientCtx.isMoveActive)=="function" and ClientCtx.isMoveActive() or false
            local flight = S.player.flyEnabled == true
            local farmWindow = movement and os.clock() < (movement.guardUntil or 0) or false
            local automatic = S.farm.movementGuard and (glide or flight or farmWindow)
            local stats = _G.__ClientMoveReportStats
            if stats then
                local baseScope = S.player.acReportGuard and "manual" or (automatic and (glide and "glide" or flight and "flight" or "farm-grace") or "inactive")
                stats.scope = grounded and ("grounded+" .. baseScope) or baseScope
            end
            return isAliveEpoch() and (S.player.acReportGuard or automatic)
        end
        _G.__ClientMoveReportState = computeGuardState
        _G.__ClientExtLinksGuardState = computeGuardState
        if type(filtergc) ~= "function" or type(hookfunction) ~= "function" then return false end
        if _G.__ClientMoveReportHookVer ~= 4 then
            _G.__ClientMoveReportHooks = _G.__ClientMoveReportHooks or {}
            if _G.__ClientMoveReportStats then _G.__ClientMoveReportStats.installed = _G.__ClientMoveReportStats.installed or {} end
            _G.__ClientMoveReportHookVer = 4
        end
        _G.__ClientMoveReportHooks = _G.__ClientMoveReportHooks or {}
        _G.__ClientMoveReportStats = _G.__ClientMoveReportStats or { blocked = 0, byScript = {}, installed = {} }
        local hooks, stats = _G.__ClientMoveReportHooks, _G.__ClientMoveReportStats
        local nowScan = os.clock()
        local ps = LocalPlayer and LocalPlayer:FindFirstChild("PlayerScripts")
        local rojoClient = ps and ps:FindFirstChild("RojoClient")
        local prefix = "Players." .. LocalPlayer.Name .. ".PlayerScripts.RojoClient."
        local canScan = (forceScan == true) or (stats.lastScan == nil) or ((nowScan - stats.lastScan) >= 8)
        if canScan then
            local ranAnyScan = false
            for _, entry in ipairs({
                { "send", "MoveWatchK2611h", "report" },
                { "send", "StandStillK2511p", "report" },
                { "report", "StandStillK2511p", "report" },
                { "skipChar", "StandStillK2511p", "skip" },
                { "report", "WeaponFloatGuardK2511j", "weapon" },
                { "report", "ForeignMoverWatchK1112r", "report" },
                -- Verified DriftGuard paths: skip prevents the local velocity latch; reports are local-character scoped.
                { "skipChar", "DriftGuardK2511j", "character-skip" },
                { "report", "DriftGuardK2511j", "character-report" },
                { "reportStuck", "DriftGuardK2511j", "character-report" },
                { "reportGhost", "DriftGuardK2511j", "character-report" },
            }) do
                local name, guardName, mode = entry[1], entry[2], entry[3]
                local fullKey = guardName .. "/" .. name
                local scriptPresent = (rojoClient == nil) or (rojoClient:FindFirstChild(guardName) ~= nil)
                if not stats.installed[fullKey] and scriptPresent then
                    ranAnyScan = true
                    local ok, err = pcall(function()
                        for _, fn in ipairs(filtergc("function", { Name = name }, false)) do
                            if debug.info(fn, "s") == prefix .. guardName and not hooks[fn] then
                                local original
                                original = hookfunction(fn, function(...)
                                    local state = _G.__ClientMoveReportState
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
                                    error("report hook did not return its original function")
                                end
                                hooks[fn] = guardName
                                hooks[original] = guardName .. "/original"
                                local ledger = rawget(_G, "__ClientOwnership")
                                if type(ledger) == "table" and type(ledger.closureHooks) == "table" then
                                    ledger.closureHooks[fn] = { guard = guardName, name = name, state = "disabledByThisEpoch", ownerEpoch = ClientCtx.Epoch }
                                end
                                stats.installed[guardName] = true
                                stats.installed[fullKey] = true
                            end
                        end
                    end)
                    if not ok then stats.lastError = tostring(err) end
                end
            end
            if ranAnyScan or stats.lastScan == nil then
                stats.lastScan = nowScan
            end
        end
        stats.advancedReady = stats.installed["DriftGuardK2511j/skipChar"] == true
            and stats.installed["DriftGuardK2511j/report"] == true
            and stats.installed["DriftGuardK2511j/reportStuck"] == true
            and stats.installed["DriftGuardK2511j/reportGhost"] == true
        stats.ready = stats.installed["MoveWatchK2611h/send"] == true and stats.installed["StandStillK2511p/skipChar"] == true and stats.installed["DriftGuardK2511j/skipChar"] == true
        stats.closureReady = stats.ready
        if ClientCtx.updateMovementCallbackGuard then stats.ready=ClientCtx.updateMovementCallbackGuard() end
        ClientCtx.MovementReportStats = stats
        return stats.ready
    end
    ClientCtx.ensureNamecallHook = ensureNamecallHook

    -- Hookless physical landing cushion for No Fall Damage (sets PlatformStand 1 tick near ground so FallDamageClient skips drop)
    local fallExemptHum = nil
    local function releaseFallExemption()
        fallExemptHum = nil
        setPhysicsHold("Fall", false)
    end
    ClientCtx.releaseFallExemption = releaseFallExemption
    regCleanup(releaseFallExemption)
    local fallRayParams = RaycastParams.new()
    fallRayParams.FilterType = Enum.RaycastFilterType.Exclude
    ClientCtx.regConn(RunService.Heartbeat:Connect(function()
        -- The landing cushion owns only one heartbeat, never a grounded-state latch.
        if fallExemptHum then
            releaseFallExemption()
            return
        end
        if not isAliveEpoch() or ClientCtx.isGroundedMovement() or not S.player.noFallDmg or S.player.flyEnabled then
            return
        end
        local char = getChar()
        local hrp = getHRP(char)
        local hum = getHum(char)
        if not hrp or not hum or hum.Health <= 0 or hum.PlatformStand or isMoveActive() then return end
        local vy = hrp.AssemblyLinearVelocity.Y
        if vy < -42 and hum.FloorMaterial == Enum.Material.Air then
            fallRayParams.FilterDescendantsInstances = { char }
            local fallRayLen = math.clamp(math.abs(vy) * 0.16, 10, 40)
            local hit = Workspace:Raycast(hrp.Position, Vector3.new(0, -fallRayLen, 0), fallRayParams)
            if hit then
                fallExemptHum = hum
                setPhysicsHold("Fall", true)
                hrp.AssemblyLinearVelocity = Vector3.new(hrp.AssemblyLinearVelocity.X, -15, hrp.AssemblyLinearVelocity.Z)
            end
        end
    end))

    -- PHYSICS BRIDGE: preserve the existing target path without the ground solver pushing it away.
    local function updateSnapbackPhysicsBridge()
        local combat=ClientCtx.Combat
        local movement=combat and combat.movement
        local ownsTarget=combat and (combat.holdTarget~=nil or combat.holdCF~=nil)
        local active=isAliveEpoch() and S.farm.movementGuard and isLocalAlive()
            and not (ClientCtx.isGroundedMovement and ClientCtx.isGroundedMovement())
            and (S.farm.enabled or S.quests.autoStoryQuest) and ownsTarget
            and not combat.playerGuardPaused and not combat.acAlertPaused and not S.player.flyEnabled
            and not isMoveActive() and not (movement and movement.blocked)
        -- Use the existing reference-counted ownership helpers; never touch another feature's owner.
        setPhysicsHold("SnapbackGuard",active==true)
        setNoclipOwner("SnapbackGuard",active==true)
        local stats=_G.__ClientMoveReportStats
        if stats then stats.physicsBridgeActive=active==true end
    end
    -- END PHYSICS BRIDGE FUNCTION
    regConn(RunService.PreSimulation:Connect(updateSnapbackPhysicsBridge))
    regCleanup(function()
        setPhysicsHold("SnapbackGuard",false)
        setNoclipOwner("SnapbackGuard",false)
        if _G.__ClientMoveReportStats then _G.__ClientMoveReportStats.physicsBridgeActive=false end
    end)

    -- Pre-arm only the identified local guard closures. No CFrame/speed/target writer is changed.
    ensureNamecallHook()
    function ClientCtx.getSnapbackGuardStatus()
        local stats=_G.__ClientMoveReportStats or {}
        local active=type(_G.__ClientMoveReportState)=="function" and _G.__ClientMoveReportState() or false
        return {version=_G.__ClientMoveReportHookVer,ready=stats.ready==true,active=active,
            scope=stats.scope,installed=stats.installed,advancedReady=stats.advancedReady==true,physicsBridgeActive=stats.physicsBridgeActive==true,
            driftChecksBypassed=stats.byScript and stats.byScript["DriftGuardK2511j/skipChar"] or 0,
            pullChecksBypassed=stats.pullChecksBypassed or 0,
            reportsSuppressed=stats.reportsSuppressed or 0,lastError=stats.lastError,lastScan=stats.lastScan,
            callbacks=ClientCtx.MovementCallbackStats,closureReady=stats.closureReady,
            flight=ClientCtx.FlightMovementStatus,physicsPhase="PreSimulation"}
    end
    local lastLazyStealthAt = 0
    local lastGuardRefreshAt = 0
    local guardBackoffSec = 4
    local function resetGuardBackoff()
        guardBackoffSec = 4
        lastGuardRefreshAt = 0
    end
    regConn(LocalPlayer.CharacterAdded:Connect(function()
        resetGuardBackoff()
        task.defer(function() if isAliveEpoch() then ensureNamecallHook(true) end end)
    end))
    local function attachRojoChildListener(rojoFolder)
        if not rojoFolder or ClientCtx.InstallLocked then return false end
        regConn(rojoFolder.ChildAdded:Connect(function(child)
            if child.Name=="MoveWatchK2611h" or child.Name=="StandStillK2511p" or child.Name=="WeaponFloatGuardK2511j" or child.Name=="DriftGuardK2511j" or child.Name=="ForeignMoverWatchK1112r" then
                resetGuardBackoff()
                task.defer(function()
                    if isAliveEpoch() and not ClientCtx.InstallLocked then
                        ensureNamecallHook(true)
                        if type(ClientCtx.installStealthGuard) == "function" then
                            ClientCtx.installStealthGuard(true)
                        end
                    end
                end)
            end
        end))
        return true
    end
    local guardScripts = LocalPlayer:FindFirstChild("PlayerScripts")
    guardScripts = guardScripts and guardScripts:FindFirstChild("RojoClient")
    local rojoListenerAttached = attachRojoChildListener(guardScripts)
    spawnLoop("SnapbackGuardRefresh",function()
        if ClientCtx.InstallLocked then task.wait(3); return end
        local ps = LocalPlayer:FindFirstChild("PlayerScripts")
        local rc = ps and ps:FindFirstChild("RojoClient")
        if not rojoListenerAttached and rc then
            rojoListenerAttached = attachRojoChildListener(rc)
        end
        updateMovementCallbackGuard()
        local nowTick = os.clock()
        if (nowTick - lastGuardRefreshAt) >= guardBackoffSec then
            lastGuardRefreshAt = nowTick
            -- Only scan when a missing guard script is actually present in RojoClient.
            local stats = ClientCtx.MovementReportStats
            local installed = stats and stats.installed or {}
            local needHookScan = false
            for _, pair in ipairs({
                { "MoveWatchK2611h", "MoveWatchK2611h/send" },
                { "StandStillK2511p", "StandStillK2511p/send" },
                { "StandStillK2511p", "StandStillK2511p/skipChar" },
                { "StandStillK2511p", "StandStillK2511p/report" },
                { "WeaponFloatGuardK2511j", "WeaponFloatGuardK2511j/report" },
                { "ForeignMoverWatchK1112r", "ForeignMoverWatchK1112r/report" },
                { "DriftGuardK2511j", "DriftGuardK2511j/skipChar" },
                { "DriftGuardK2511j", "DriftGuardK2511j/report" },
                { "DriftGuardK2511j", "DriftGuardK2511j/reportStuck" },
                { "DriftGuardK2511j", "DriftGuardK2511j/reportGhost" },
            }) do
                if not installed[pair[2]] and (rc == nil or rc:FindFirstChild(pair[1]) ~= nil) then
                    needHookScan = true
                    break
                end
            end
            if needHookScan then
                ensureNamecallHook()
            end
            local sStats = ClientCtx.StealthStats
            local cov = sStats and sStats.upvalueCoverage or {}
            local needCore = (not sStats or not sStats.sprintHooked or not sStats.acAlertConnected)
                or ((rc == nil or rc:FindFirstChild("StandStillK2511p") ~= nil) and not (cov.StandStillK2511p and cov.StandStillK2511p.state == "PATCHED"))
                or ((rc == nil or rc:FindFirstChild("DriftGuardK2511j") ~= nil) and not (cov.DriftGuardK2511j and cov.DriftGuardK2511j.state == "PATCHED"))
                or ((rc == nil or rc:FindFirstChild("MoveWatchK2611h") ~= nil) and not (cov.MoveWatchK2611h and cov.MoveWatchK2611h.state == "PATCHED"))
                or ((rc ~= nil and rc:FindFirstChild("ForeignMoverWatchK1112r") ~= nil) and not (cov.ForeignMoverWatchK1112r and cov.ForeignMoverWatchK1112r.state == "PATCHED"))
            local needLazyWeapon = (rc == nil or rc:FindFirstChild("WeaponFloatGuardK2511j") ~= nil)
                and not (cov.WeaponFloatGuardK2511j and cov.WeaponFloatGuardK2511j.state == "PATCHED")
                and (nowTick - lastLazyStealthAt) >= 20
            if (needCore or needLazyWeapon) and type(ClientCtx.installStealthGuard) == "function" then
                if needLazyWeapon then lastLazyStealthAt = nowTick end
                ClientCtx.installStealthGuard()
            end
            if needHookScan or needCore or needLazyWeapon then
                guardBackoffSec = math.min(guardBackoffSec * 2, 30)
            else
                guardBackoffSec = 10
            end
        end
        task.wait(3)
    end)

    -- ========================================================================
    -- RUNTIME GUARD: Direct upvalue filtering, externalLinks handling,
    -- SprintController speed hook, and ACAlert listener (all restored on Unload).
    -- ========================================================================
    local stealthStats = {
        installed = false,
        directRemotesBlocked = 0,
        upvaluesPatched = 0,
        externalLinksHooked = 0,
        sprintHooked = false,
        sprintRestoreMode = nil,
        acAlertConnected = false,
        acAlerts = 0,
        restoreConflicts = 0,
        remotes = {
            attempted = 0,
            dropped = 0,
            forwarded = 0,
            byRemote = {},
        },
        upvalueCoverage = {},
    }
    ClientCtx.StealthStats = stealthStats
    ClientCtx.ACAlerts = ClientCtx.ACAlerts or {}

    local function getStealthLedger()
        local ledger = rawget(_G, "__ClientOwnership")
        if type(ledger) ~= "table" or ledger.version ~= 1 then
            ledger = {
                version = 1,
                callbacks = {},
                upvalues = {},
                extLinks = {},
                closureHooks = {},
                sprint = nil,
                conflicts = {},
                runtimeMap = {},
            }
            _G.__ClientOwnership = ledger
        end
        ledger.upvalues = ledger.upvalues or {}
        ledger.extLinks = ledger.extLinks or {}
        ledger.closureHooks = ledger.closureHooks or {}
        ledger.conflicts = ledger.conflicts or {}
        return ledger
    end

    local patchedUpvalues = {}
    local hookedExternalFns = {}
    local remoteProxyCache = {}
    local sprintHookData = nil
    local acAlertConn = nil
    local stunModCached = nil
    local charStatsCached = nil

    local function isLocalStunnedOrRooted(char)
        if ReplicatedStorage and type(ReplicatedStorage.FindFirstChild) == "function" then
            local gd = ReplicatedStorage:FindFirstChild("GameData")
            local stuns = gd and gd:FindFirstChild("Stuns")
            local pName = LocalPlayer and LocalPlayer.Name
            local myStuns = (stuns and pName) and stuns:FindFirstChild(pName) or nil
            if myStuns and type(myStuns.GetChildren) == "function" and #myStuns:GetChildren() > 0 then
                return true
            end
        end
        if char and type(char.GetAttribute) == "function" then
            local seRoot = char:GetAttribute("SE_Root")
            if seRoot == true or (type(seRoot) == "number" and seRoot > 0) then
                return true
            end
        end
        if stunModCached == nil and ReplicatedStorage and type(ReplicatedStorage.FindFirstChild) == "function" and type(require) == "function" then
            local okM, mod = pcall(function()
                return require(ReplicatedStorage.Modules.Shared.Frameworks.CombatFramework.Stun)
            end)
            stunModCached = (okM and type(mod) == "table" and type(mod.NoStun) == "function") and mod or false
        end
        if stunModCached and char then
            local okNs, noStun = pcall(stunModCached.NoStun, char)
            if okNs and noStun == false then
                return true
            end
        end
        return false
    end
    ClientCtx.isLocalStunnedOrRooted = isLocalStunnedOrRooted

    local function getCharacterStatsMod()
        if charStatsCached ~= nil then return charStatsCached or nil end
        if ReplicatedStorage and type(ReplicatedStorage.FindFirstChild) == "function" and type(require) == "function" then
            local okC, cs = pcall(function()
                local cfgs = ReplicatedStorage:FindFirstChild("Configs")
                local mod = cfgs and cfgs:FindFirstChild("CHARACTER_STATS")
                return mod and require(mod) or nil
            end)
            if okC and type(cs) == "table" then
                charStatsCached = cs
                return cs
            end
        end
        charStatsCached = false
        return nil
    end

    local function isWeaponForeignPayload(remName, firstArg)
        if remName ~= "DriftReportK2511j" or type(firstArg) ~= "table" or firstArg.kind ~= "weapon" then
            return false
        end
        local owner = firstArg.player or firstArg.Player or firstArg.target
        if owner ~= nil and LocalPlayer ~= nil and owner ~= LocalPlayer then
            return true
        end
        local uid = firstArg.userId or firstArg.UserId
        if uid ~= nil and LocalPlayer and LocalPlayer.UserId ~= nil and uid ~= LocalPlayer.UserId then
            return true
        end
        local pname = firstArg.playerName or firstArg.PlayerName
        if type(pname) == "string" and LocalPlayer and type(LocalPlayer.Name) == "string" and pname ~= LocalPlayer.Name then
            return true
        end
        return false
    end

    local function getOrMakeRemoteProxy(realRemote, remNameHint)
        if type(realRemote) == "table" then
            local existingMeta = rawget(realRemote, "__clientProxy")
            if type(existingMeta) == "table" and existingMeta.real then
                realRemote = existingMeta.real
            end
        end
        local cached = remoteProxyCache[realRemote]
        if cached then
            local meta = rawget(cached, "__clientProxy")
            if meta and not meta.revoked then
                return cached
            end
        end
        local okN, actualName = pcall(function() return realRemote.Name end)
        local remName = (okN and type(actualName) == "string" and actualName) or tostring(remNameHint or "UnknownRemote")
        local proxyMeta = {
            real = realRemote,
            epoch = ClientCtx.Epoch,
            remoteName = remName,
            revoked = false,
        }
        local unpackFn = table.unpack or unpack
        local proxy
        proxy = {
            __clientProxy = proxyMeta,
            FireServer = function(selfArg, ...)
                local nArgs = select("#", ...)
                local args = { ... }
                local rStats = stealthStats.remotes
                rStats.attempted = rStats.attempted + 1
                local byR = rStats.byRemote[remName]
                if not byR then
                    byR = { attempted = 0, dropped = 0, forwarded = 0 }
                    rStats.byRemote[remName] = byR
                end
                byR.attempted = byR.attempted + 1

                local activeProxy = (not proxyMeta.revoked) and isAliveEpoch()
                local guardOn = activeProxy and type(_G.__ClientMoveReportState) == "function"
                    and _G.__ClientMoveReportState() == true
                if guardOn and not isWeaponForeignPayload(remName, args[1]) then
                    rStats.dropped = rStats.dropped + 1
                    byR.dropped = byR.dropped + 1
                    stealthStats.directRemotesBlocked = rStats.dropped
                    return nil
                end

                rStats.forwarded = rStats.forwarded + 1
                byR.forwarded = byR.forwarded + 1
                if selfArg == nil or selfArg == proxy then
                    return realRemote:FireServer(unpackFn(args, 1, nArgs))
                end
                return realRemote.FireServer(selfArg, unpackFn(args, 1, nArgs))
            end,
            IsA = function(_, cls)
                return realRemote:IsA(cls)
            end,
        }
        setmetatable(proxy, {
            __index = realRemote,
            __tostring = function() return tostring(realRemote) end,
        })
        remoteProxyCache[realRemote] = proxy
        return proxy
    end

    local TARGET_GUARD_SCRIPTS = {
        StandStillK2511p = true,
        MoveWatchK2611h = true,
        DriftGuardK2511j = true,
        WeaponFloatGuardK2511j = true,
        ForeignMoverWatchK1112r = true,
    }
    local EXTERNAL_LINKS_SCRIPTS = {
        StandStillK2511p = true,
        MoveWatchK2611h = true,
    }
    local TARGET_REPORT_REMOTES = {
        CreepReportK2511p = true,
        MoveReportK2611h = true,
        DriftReportK2511j = true,
        ForeignMoverK1112r = true,
    }

    local stealthScanInProgress = false
    local function installStealthGuard(forceScan)
        if ClientCtx.InstallLocked or not isAliveEpoch() then return false end
        if stealthScanInProgress then return false end
        stealthScanInProgress = true
        stealthStats.installed = true
        local ledger = getStealthLedger()
        local myEpoch = ClientCtx.Epoch
        local getUps = getupvalues or (debug and debug.getupvalues)
        local setUp = setupvalue or (debug and debug.setupvalue)
        local fnInfo = debug and debug.info

        local playerName = LocalPlayer and type(LocalPlayer.Name) == "string" and LocalPlayer.Name ~= "" and LocalPlayer.Name or nil
        local prefix = playerName and ("Players." .. playerName .. ".PlayerScripts.RojoClient.") or nil
        local ps = LocalPlayer and type(LocalPlayer.FindFirstChild) == "function" and LocalPlayer:FindFirstChild("PlayerScripts") or nil
        local rojoClient = ps and type(ps.FindFirstChild) == "function" and ps:FindFirstChild("RojoClient") or nil

        local targetSourceMap = nil
        if prefix then
            targetSourceMap = {}
            for k in pairs(TARGET_GUARD_SCRIPTS) do
                targetSourceMap[prefix .. k] = k
            end
        end

        local function resolveTargetScript(fn)
            if type(fnInfo) == "function" then
                local okS, s = pcall(fnInfo, fn, "s")
                if okS and type(s) == "string" and s ~= "" then
                    -- Fast path: never fall through to getfenv(fn) on tens of thousands of unrelated functions
                    if targetSourceMap then
                        return targetSourceMap[s]
                    end
                    return TARGET_GUARD_SCRIPTS[s] and s or nil
                end
            end
            if type(getfenv) == "function" then
                local okEnv, env = pcall(getfenv, fn)
                local scr = okEnv and type(env) == "table" and rawget(env, "script") or nil
                if scr and type(scr.Name) == "string" and TARGET_GUARD_SCRIPTS[scr.Name] then
                    if rojoClient then
                        if scr.Parent == rojoClient then
                            return scr.Name
                        end
                    elseif not prefix then
                        return scr.Name
                    end
                end
            end
            return nil
        end

        local wantExtHook = (S and S.player and S.player.hookExternalLinks == true) or false
        ledger.extLinksByScript = ledger.extLinksByScript or {}
        local allCov = stealthStats.upvalueCoverage
        local function isScriptCovered(name)
            if rojoClient and not rojoClient:FindFirstChild(name) then return true end
            return allCov[name] and allCov[name].state == "PATCHED"
        end
        local allPatched = not forceScan
            and isScriptCovered("StandStillK2511p")
            and isScriptCovered("DriftGuardK2511j")
            and isScriptCovered("MoveWatchK2611h")
            and isScriptCovered("WeaponFloatGuardK2511j")
            and isScriptCovered("ForeignMoverWatchK1112r")
            and (not wantExtHook or stealthStats.externalLinksHooked >= 2)

        if not allPatched and type(getgc) == "function" then
            local okGc, objs = pcall(getgc, false)
            if okGc and type(objs) == "table" then
                local sliceStart = os.clock()
                for idxGc, fn in ipairs(objs) do
                    if idxGc % 1500 == 0 and (os.clock() - sliceStart) >= 0.004 then
                        task.wait()
                        if ClientCtx.InstallLocked or not isAliveEpoch() then
                            stealthScanInProgress = false
                            return false
                        end
                        sliceStart = os.clock()
                    end
                    if type(fn) == "function" then
                        local srcName = resolveTargetScript(fn)
                        if srcName then
                            local cov = stealthStats.upvalueCoverage[srcName]
                            if not cov then
                                cov = { closures = 0, patched = 0, state = "UNSEEN" }
                                stealthStats.upvalueCoverage[srcName] = cov
                            end
                            cov.closures = cov.closures + 1
                            if cov.state == "UNSEEN" then cov.state = "NIL_UNINIT" end

                            -- Never mutate upvalues of closures already patched/cloned by hookfunction().
                            -- Do not mark upvalue coverage as PATCHED solely from a hooked closure:
                            -- StandStillK2511p has a task.spawn loop that fires the remote upvalue directly.
                            local moveHooks = _G.__ClientMoveReportHooks
                            local isHookedClosure = type(moveHooks) == "table" and moveHooks[fn] ~= nil
                            if isHookedClosure then
                                cov.hookedClosures = (cov.hookedClosures or 0) + 1
                            elseif type(getUps) == "function" and type(setUp) == "function" then
                                local okU, ups = pcall(getUps, fn)
                                if okU and type(ups) == "table" then
                                    for idx, val in pairs(ups) do
                                        local proxyMeta = (type(val) == "table") and rawget(val, "__clientProxy") or nil
                                        if type(proxyMeta) == "table" and proxyMeta.real and TARGET_REPORT_REMOTES[proxyMeta.remoteName] then
                                            cov.state = "PATCHED"
                                            local key = tostring(fn) .. "#" .. tostring(idx)
                                            if proxyMeta.epoch ~= myEpoch or proxyMeta.revoked then
                                                local newProxy = getOrMakeRemoteProxy(proxyMeta.real, proxyMeta.remoteName)
                                                local okSet = pcall(setUp, fn, idx, newProxy)
                                                if okSet then
                                                    local rec = {
                                                        fn = fn, idx = idx, orig = proxyMeta.real, proxy = newProxy,
                                                        script = srcName, remote = proxyMeta.remoteName,
                                                        state = "inheritedOwned", ownerEpoch = myEpoch,
                                                    }
                                                    patchedUpvalues[key] = rec
                                                    ledger.upvalues[key] = rec
                                                    cov.patched = cov.patched + 1
                                                    stealthStats.upvaluesPatched = stealthStats.upvaluesPatched + 1
                                                end
                                            elseif not patchedUpvalues[key] then
                                                patchedUpvalues[key] = {
                                                    fn = fn, idx = idx, orig = proxyMeta.real, proxy = val,
                                                    script = srcName, remote = proxyMeta.remoteName,
                                                    state = "disabledByThisEpoch", ownerEpoch = myEpoch,
                                                }
                                            end
                                        else
                                            local isInst = false
                                            if type(typeof) == "function" and typeof(val) == "Instance" then
                                                local okIsA, resIsA = pcall(val.IsA, val, "RemoteEvent")
                                                isInst = okIsA and resIsA == true
                                            elseif type(val) == "table" and not proxyMeta then
                                                isInst = type(rawget(val, "FireServer")) == "function" and type(rawget(val, "Name")) == "string"
                                            end
                                            if isInst then
                                                local okN, remName = pcall(function() return val.Name end)
                                                if okN and type(remName) == "string" and TARGET_REPORT_REMOTES[remName] then
                                                    cov.state = "PATCHED"
                                                    local key = tostring(fn) .. "#" .. tostring(idx)
                                                    if not patchedUpvalues[key] then
                                                        local proxy = getOrMakeRemoteProxy(val, remName)
                                                        local okSet = pcall(setUp, fn, idx, proxy)
                                                        if okSet then
                                                            local rec = {
                                                                fn = fn, idx = idx, orig = val, proxy = proxy,
                                                                script = srcName, remote = remName,
                                                                state = "disabledByThisEpoch", ownerEpoch = myEpoch,
                                                            }
                                                            patchedUpvalues[key] = rec
                                                            ledger.upvalues[key] = rec
                                                            cov.patched = cov.patched + 1
                                                            stealthStats.upvaluesPatched = stealthStats.upvaluesPatched + 1
                                                        end
                                                    end
                                                end
                                            end
                                        end
                                    end
                                end
                            end

                            if wantExtHook and EXTERNAL_LINKS_SCRIPTS[srcName]
                                and type(hookfunction) == "function" and type(fnInfo) == "function"
                                and not ledger.extLinksByScript[srcName]
                                and not hookedExternalFns[fn] and not ledger.extLinks[fn] then
                                local okN, fnName = pcall(fnInfo, fn, "n")
                                if okN and fnName == "externalLinks" then
                                    ledger.extLinksByScript[srcName] = fn
                                    local origFn
                                    origFn = hookfunction(fn, function(...)
                                        local stateFn = _G.__ClientExtLinksGuardState
                                        if type(stateFn) == "function" and stateFn() == true then
                                            return ""
                                        end
                                        return origFn(...)
                                    end)
                                    if type(origFn) == "function" then
                                        hookedExternalFns[fn] = origFn
                                        hookedExternalFns[origFn] = true
                                        ledger.extLinks[fn] = {
                                            fn = fn, orig = origFn, script = srcName,
                                            state = "disabledByThisEpoch", ownerEpoch = myEpoch,
                                        }
                                        ledger.extLinks[origFn] = { isOriginalClone = true, ownerEpoch = myEpoch }
                                        stealthStats.externalLinksHooked = stealthStats.externalLinksHooked + 1
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end

        if not sprintHookData and ReplicatedStorage and type(require) == "function" then
            pcall(function()
                local mods = ReplicatedStorage:FindFirstChild("Modules")
                local cl = mods and mods:FindFirstChild("Client")
                local ctrls = cl and cl:FindFirstChild("Controllers")
                local scMod = ctrls and ctrls:FindFirstChild("SprintController")
                if scMod then
                    local okSc, sc = pcall(require, scMod)
                    if okSc and type(sc) == "table" and type(sc.GetSprintSpeed) == "function" and type(sc.GetWalkSpeed) == "function" then
                        local existingSlot = ledger.sprint
                        if type(existingSlot) == "table" and existingSlot.mod == sc
                            and type(existingSlot.origSprint) == "function" and type(existingSlot.origWalk) == "function" then
                            existingSlot.active = true
                            existingSlot.epoch = myEpoch
                            existingSlot.state = "inheritedOwned"
                            existingSlot.handler = function(isSprint, ...)
                                local origFn = isSprint and existingSlot.origSprint or existingSlot.origWalk
                                local base = origFn(...)
                                if not existingSlot.active or existingSlot.epoch ~= ClientCtx.Epoch or not isAliveEpoch() then
                                    return base
                                end
                                local grounded = ClientCtx.isGroundedMovement and ClientCtx.isGroundedMovement() or false
                                local char = type(ClientCtx.getChar) == "function" and ClientCtx.getChar() or (LocalPlayer and LocalPlayer.Character)
                                if S.player.wsEnabled == true and not grounded and not isLocalStunnedOrRooted(char) then
                                    local target = tonumber(S.player.walkSpeed) or 32
                                    local cs = getCharacterStatsMod()
                                    local def = cs and (isSprint and cs.RUN_SPEED or cs.WALK_SPEED) or nil
                                    if type(base) == "number" and base > 0 and type(def) == "number" and def > 0 then
                                        return target * (base / def)
                                    end
                                    return target
                                end
                                return base
                            end
                            sprintHookData = existingSlot
                            stealthStats.sprintHooked = true
                        else
                            local origSprint, origWalk = sc.GetSprintSpeed, sc.GetWalkSpeed
                            local slot = {
                                active = true,
                                epoch = myEpoch,
                                mod = sc,
                                origSprint = origSprint,
                                origWalk = origWalk,
                                state = "disabledByThisEpoch",
                            }
                            slot.handler = function(isSprint, ...)
                                local origFn = isSprint and slot.origSprint or slot.origWalk
                                local base = origFn(...)
                                if not slot.active or slot.epoch ~= ClientCtx.Epoch or not isAliveEpoch() then
                                    return base
                                end
                                local grounded = ClientCtx.isGroundedMovement and ClientCtx.isGroundedMovement() or false
                                local char = type(ClientCtx.getChar) == "function" and ClientCtx.getChar() or (LocalPlayer and LocalPlayer.Character)
                                if S.player.wsEnabled == true and not grounded and not isLocalStunnedOrRooted(char) then
                                    local target = tonumber(S.player.walkSpeed) or 32
                                    local cs = getCharacterStatsMod()
                                    local def = cs and (isSprint and cs.RUN_SPEED or cs.WALK_SPEED) or nil
                                    if type(base) == "number" and base > 0 and type(def) == "number" and def > 0 then
                                        return target * (base / def)
                                    end
                                    return target
                                end
                                return base
                            end
                            slot.ourSprint = function(...) return slot.handler(true, ...) end
                            slot.ourWalk = function(...) return slot.handler(false, ...) end
                            sc.GetSprintSpeed = slot.ourSprint
                            sc.GetWalkSpeed = slot.ourWalk
                            sprintHookData = slot
                            ledger.sprint = slot
                            stealthStats.sprintHooked = true
                        end
                    end
                end
            end)
        end

        if not acAlertConn and ReplicatedStorage and type(ReplicatedStorage.FindFirstChild) == "function" then
            pcall(function()
                local ea = ReplicatedStorage:FindFirstChild("EldforgeAddons")
                local rems = ea and ea:FindFirstChild("Remotes")
                local acEv = rems and rems:FindFirstChild("ACAlert")
                if acEv and acEv.OnClientEvent then
                    acAlertConn = regConn(acEv.OnClientEvent:Connect(function(msg)
                        if not isAliveEpoch() then return end
                        local text = tostring(msg or "")
                        local log = ClientCtx.ACAlerts
                        table.insert(log, { at = os.clock(), msg = text })
                        while #log > 50 do table.remove(log, 1) end
                        stealthStats.acAlerts = #log
                        notify("Anti-Cheat Alert", text ~= "" and text or "Server alert received — pausing automation.", 6)
                        if S.guard and S.guard.acAlertGuard ~= false and ClientCtx.Combat then
                            ClientCtx.Combat.acAlertPaused = true
                            ClientCtx.Combat.playerGuardPaused = true
                            if type(ClientCtx.cancelMove) == "function" then pcall(ClientCtx.cancelMove) end
                            if type(ClientCtx.clearCombatHold) == "function" then pcall(ClientCtx.clearCombatHold) end
                            local tok = nil
                            if ClientCtx.TaskTokens then
                                ClientCtx.TaskTokens.acAlert = (ClientCtx.TaskTokens.acAlert or 0) + 1
                                tok = ClientCtx.TaskTokens.acAlert
                            end
                            local h = task.delay(6, function()
                                if not isAliveEpoch() or not ClientCtx.Combat then return end
                                if tok ~= nil and ClientCtx.TaskTokens and ClientCtx.TaskTokens.acAlert ~= tok then
                                    return
                                end
                                ClientCtx.Combat.acAlertPaused = false
                                if not (S.guard and S.guard.playerGuard) then
                                    ClientCtx.Combat.playerGuardPaused = false
                                end
                            end)
                            if type(ClientCtx.regTask) == "function" then ClientCtx.regTask(h) end
                        end
                    end))
                    stealthStats.acAlertConnected = acAlertConn ~= nil
                end
            end)
        end
        stealthScanInProgress = false
    end

    ClientCtx.installStealthGuard = installStealthGuard
    ClientCtx.getStealthStatus = function()
        return stealthStats
    end
    installStealthGuard(true)
    regConn(LocalPlayer.CharacterAdded:Connect(function()
        task.defer(function()
            if isAliveEpoch() and not ClientCtx.InstallLocked then installStealthGuard() end
        end)
    end))
    regCleanup(function()
        local ledger = getStealthLedger()
        for _, proxy in pairs(remoteProxyCache) do
            local meta = type(proxy) == "table" and rawget(proxy, "__clientProxy") or nil
            if type(meta) == "table" then meta.revoked = true end
        end
        local getUps = getupvalues or (debug and debug.getupvalues)
        local getUpVal = getupvalue or (debug and debug.getupvalue)
        local setUp = setupvalue or (debug and debug.setupvalue)
        if type(setUp) == "function" then
            for key, entry in pairs(patchedUpvalues) do
                local curOk, curVal = false, nil
                if type(getUpVal) == "function" then
                    curOk, curVal = pcall(getUpVal, entry.fn, entry.idx)
                elseif type(getUps) == "function" then
                    local okU, ups = pcall(getUps, entry.fn)
                    if okU and type(ups) == "table" then
                        curOk, curVal = true, ups[entry.idx]
                    end
                end
                if curOk and curVal == entry.orig then
                    entry.state = "restored"
                elseif curOk and entry.proxy ~= nil and curVal ~= entry.proxy then
                    entry.state = "restoreConflict"
                    stealthStats.restoreConflicts = (stealthStats.restoreConflicts or 0) + 1
                    table.insert(ledger.conflicts, {
                        kind = "upvalue", key = key, script = entry.script, remote = entry.remote,
                        reason = "upvalue modified externally before unload", at = os.clock(),
                    })
                else
                    local okSet = pcall(setUp, entry.fn, entry.idx, entry.orig)
                    entry.state = okSet and "restored" or "restoreConflict"
                end
                ledger.upvalues[key] = nil
            end
        end
        table.clear(patchedUpvalues)

        -- Deactivate closure hooks via global pass-through instead of calling restorefunction()
        -- on live RunService closures (avoids executor VM deadlocks/crashes during re-exec & unload).
        _G.__ClientMoveReportState = nil
        _G.__ClientExtLinksGuardState = nil
        for fn, origFn in pairs(hookedExternalFns) do
            if type(origFn) == "function" then
                local rec = ledger.extLinks[fn]
                if type(rec) == "table" then
                    rec.state = "restored"
                end
            end
        end
        table.clear(hookedExternalFns)

        if type(_G.__ClientMoveReportHooks) == "table" then
            for fn, tag in pairs(_G.__ClientMoveReportHooks) do
                if type(fn) == "function" and type(tag) == "string" and not tag:find("/original", 1, true) then
                    if ledger.closureHooks[fn] then
                        ledger.closureHooks[fn].state = "restored"
                    end
                end
            end
        end

        if sprintHookData then
            local slot = sprintHookData
            slot.active = false
            local sc = slot.mod
            local restoredSprint, restoredWalk = false, false
            pcall(function()
                if sc.GetSprintSpeed == slot.ourSprint then
                    sc.GetSprintSpeed = slot.origSprint
                    restoredSprint = true
                end
                if sc.GetWalkSpeed == slot.ourWalk then
                    sc.GetWalkSpeed = slot.origWalk
                    restoredWalk = true
                end
            end)
            if restoredSprint and restoredWalk then
                slot.state = "restored"
                stealthStats.sprintRestoreMode = "RESTORED"
                if ledger.sprint == slot then ledger.sprint = nil end
            else
                slot.state = "restoreConflict"
                stealthStats.sprintRestoreMode = "PASSTHROUGH_CHAIN_PRESERVED"
                table.insert(ledger.conflicts, {
                    kind = "sprint", reason = "external wrapper chained after hub hook; preserved via pass-through",
                    at = os.clock(),
                })
            end
            sprintHookData = nil
            stealthStats.sprintHooked = false
        end

        if acAlertConn then
            pcall(function() acAlertConn:Disconnect() end)
            acAlertConn = nil
            stealthStats.acAlertConnected = false
        end
    end)

    -- ========================================================================
    -- 2. WALKSPEED, JUMPHEIGHT, FLIGHT, NOCLIP, STAMINA, NO DASH CD, ZOOM/FOV
    -- ========================================================================
    local function setCharNoclip(state)
        setNoclipOwner("Player", state)
    end
    regCleanup(function() setCharNoclip(false) end)

    local prevFlyOn = false
    local flightRoot, flightCommand, flightStartedAt, flightHoldPos = nil, nil, nil, nil
    local flightStats = { active = false, corrections = 0, maxCorrection = 0, history = {} }
    ClientCtx.FlightMovementStatus = flightStats
    local function stopFlightCleanly()
        local hrp = getHRP()
        if type(setSwimHold) == "function" then setSwimHold("Fly", false) end
        setPhysicsHold("Fly", false)
        setNoclipOwner("Fly", false)
        flightRoot, flightCommand, flightStartedAt, flightHoldPos = nil, nil, nil, nil
        flightStats.active = false
        if hrp then
            hrp.AssemblyLinearVelocity = Vector3.zero
            hrp.AssemblyAngularVelocity = Vector3.zero
        end
    end
    regCleanup(stopFlightCleanly)
    ClientCtx.stopFlightCleanly = stopFlightCleanly

    local origCamFov = Workspace.CurrentCamera and Workspace.CurrentCamera.FieldOfView or 70
    local origMaxZoom = LocalPlayer.CameraMaxZoomDistance or 40
    local prevWsActive, prevJhActive = false, false
    local origJumpHeight = nil

    local function getSprintDesiredWalkSpeed()
        if ReplicatedStorage and type(ReplicatedStorage.FindFirstChild) == "function" and type(require) == "function" then
            local okSc, sc = pcall(function()
                return require(ReplicatedStorage.Modules.Client.Controllers.SprintController)
            end)
            if okSc and type(sc) == "table" and type(sc.GetWalkSpeed) == "function" then
                local isSpr = type(sc.IsSprinting) == "function" and sc.IsSprinting() or false
                if isSpr and type(sc.GetSprintSpeed) == "function" then
                    local okS, v = pcall(sc.GetSprintSpeed)
                    if okS and type(v) == "number" then return v end
                end
                local okW, v = pcall(sc.GetWalkSpeed)
                if okW and type(v) == "number" then return v end
            end
        end
        return 16
    end

    regCleanup(function()
        local cam = Workspace.CurrentCamera
        if cam then cam.FieldOfView = origCamFov end
        pcall(function() LocalPlayer.CameraMaxZoomDistance = origMaxZoom end)
        local char = getChar()
        local hum = getHum(char)
        if hum and not isLocalStunnedOrRooted(char) then
            if prevWsActive then
                hum.WalkSpeed = getSprintDesiredWalkSpeed()
            end
            if prevJhActive then
                hum.JumpHeight = origJumpHeight or 7.2
            end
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

    -- SWIM-FLY PHYSICS WRITER: verified <=65 st/s Swim state + baseline Noclip.
    -- Rock-steady sky hover (0 bobbing) when idle; bounded velocity flight when steered.
    local function updateFlightMovement(dt)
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
                ClientCtx.cancelMove()
                flightHoldPos = hrp.Position
            end
            prevFlyOn = true
            releaseFallExemption()
            if type(setSwimHold) == "function" then
                setSwimHold("Fly", true)
            else
                setPhysicsHold("Fly", true)
            end
            setNoclipOwner("Fly", true)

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

            local maxFlySpd = tonumber(ClientCtx.MaxSafeSpeed) or 65
            local spd = math.clamp(tonumber(S.player.flySpeed) or math.min(52, maxFlySpd), 20, maxFlySpd)
            local stepDt = tonumber(dt) or 0
            if stepDt ~= stepDt then stepDt = 0 end
            stepDt = math.clamp(stepDt, 0, 0.06)
            if flightRoot ~= hrp then
                flightRoot, flightCommand, flightStartedAt, flightHoldPos = hrp, nil, os.clock(), hrp.Position
            end
            if flightCommand then
                local displacement = (hrp.Position - flightCommand.Position).Magnitude
                if displacement > math.max(8, spd * stepDt * 2.5) then
                    flightStats.corrections = flightStats.corrections + 1
                    flightStats.maxCorrection = math.max(flightStats.maxCorrection, displacement)
                    local nowClk = os.clock()
                    table.insert(flightStats.history, { time = nowClk, displacement = displacement })
                    if #flightStats.history > 16 then table.remove(flightStats.history, 1) end
                    if type(ClientCtx.classifyDisplacement) == "function" then
                        pcall(ClientCtx.classifyDisplacement, "FLIGHT", hrp.Position, flightCommand.Position, { correction = displacement })
                    end
                    local recentTotal, recentLarge = 0, 0
                    for _, ev in ipairs(flightStats.history) do
                        if (nowClk - ev.time) <= 20 then
                            recentTotal = recentTotal + 1
                            if ev.displacement > 30 then recentLarge = recentLarge + 1 end
                        end
                    end
                    if (recentLarge >= 2 or recentTotal >= 3) and type(ClientCtx.stopAutomatedMovement) == "function" then
                        flightStats.lastAction = "STOPPED_REPEATED_CORRECTIONS"
                        pcall(ClientCtx.stopAutomatedMovement, "REPEATED_CORRECTIONS", ("flight displacement %.1f"):format(displacement))
                        prevFlyOn = false
                        stopFlightCleanly()
                        return
                    else
                        flightStats.lastAction = "REBASE_CONTINUE"
                        flightHoldPos = hrp.Position
                    end
                end
            end
            flightStats.active = true
            flightStats.airSeconds = os.clock() - flightStartedAt
            flightStats.speed = spd
            local flatCam = cam.CFrame.LookVector
            local flatDir = Vector3.new(flatCam.X, 0, flatCam.Z)
            local lookVec = (flatDir.Magnitude > 0.05) and flatDir.Unit or Vector3.new(0, 0, -1)
            hrp.AssemblyAngularVelocity = Vector3.zero
            if dir.Magnitude > 0.05 then
                local moveDir = dir.Unit
                local curPos = hrp.Position
                local nextPos = curPos + moveDir * (spd * stepDt)
                flightHoldPos = nextPos
                hrp.CFrame = CFrame.lookAt(curPos, curPos + lookVec)
                hrp.AssemblyLinearVelocity = moveDir * spd
                flightCommand = CFrame.lookAt(nextPos, nextPos + lookVec)
            else
                local anchor = flightHoldPos or hrp.Position
                local holdCF = CFrame.lookAt(anchor, anchor + lookVec)
                hrp.AssemblyLinearVelocity = Vector3.zero
                hrp.CFrame = holdCF
                flightCommand = holdCF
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
    if RunService.PostSimulation then
        regConn(RunService.PostSimulation:Connect(function()
            if not isAliveEpoch() or not S.player.flyEnabled then return end
            if type(ClientCtx.recordPhaseSample) == "function" then
                local char = getChar()
                local hrp = getHRP(char)
                local hum = getHum(char)
                if hrp and hum then
                    pcall(ClientCtx.recordPhaseSample, "PostSimulation_Fly", hrp, hum, flightCommand)
                end
            end
        end))
    end

    local restorePrompts
    local prevFovActive, prevZoomActive, prevInstantPrompts = false, false, false

    local BIND_PLAYER = "ClientPlayer_" .. tostring(ClientCtx.Epoch)
    RunService:BindToRenderStep(BIND_PLAYER, Enum.RenderPriority.Character.Value + 1, function(dt)
        if not isAliveEpoch() then return end

        local char = getChar()
        local hum  = getHum(char)
        local hrp  = getHRP(char)
        local cam  = Workspace.CurrentCamera
        local grounded = ClientCtx.isGroundedMovement and ClientCtx.isGroundedMovement() or false

        -- WalkSpeed / JumpHeight: respect StunHandler & Controls; let hooked SprintController drive WalkSpeed cleanly.
        local stunned = isLocalStunnedOrRooted(char)
        local noJump = char and type(char.GetAttribute) == "function" and char:GetAttribute("LimbNoJump")
        local wsActive = S.player.wsEnabled == true and not grounded and not stunned
        local jhActive = S.player.jhEnabled == true and not grounded and not stunned and not noJump
        if hum and hum.Health > 0 then
            if jhActive and origJumpHeight == nil then
                origJumpHeight = hum.JumpHeight
            end
            if wsActive then
                if not stealthStats.sprintHooked then
                    hum.WalkSpeed = tonumber(S.player.walkSpeed) or 32
                end
            elseif prevWsActive then
                if not stunned then hum.WalkSpeed = getSprintDesiredWalkSpeed() end
            end
            if jhActive then
                hum.JumpHeight = tonumber(S.player.jumpHeight) or 14
            elseif prevJhActive then
                if not stunned and not noJump then hum.JumpHeight = origJumpHeight or 7.2 end
            end
        end
        prevWsActive = wsActive
        prevJhActive = jhActive

        -- Instant Prompts toggle-off restore
        local instantOn = S.player.instantPrompts == true
        if prevInstantPrompts and not instantOn and restorePrompts then
            restorePrompts()
        end
        prevInstantPrompts = instantOn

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

        -- Visuals: FOV, Zoom, FullBright, No Screen Shake (restore defaults on toggle OFF)
        local fovActive = S.vis.fovEnabled == true
        if cam then
            if fovActive then
                cam.FieldOfView = tonumber(S.vis.fov) or 80
            elseif prevFovActive or S.vis.noShake then
                cam.FieldOfView = origCamFov
            end
        end
        prevFovActive = fovActive

        local zoomActive = S.vis.infZoom == true
        if zoomActive then
            LocalPlayer.CameraMaxZoomDistance = 400
        elseif prevZoomActive then
            pcall(function() LocalPlayer.CameraMaxZoomDistance = origMaxZoom end)
        end
        prevZoomActive = zoomActive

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

    function ClientCtx.setFullBrightEnabled(on)
        S.vis.fullBright = on
        if not on then restoreLighting() end
    end

    -- ========================================================================
    -- 3. INSTANT PROMPTS, DEATH RETURN (SAFE GLIDE) & ANTI-AFK
    -- ========================================================================
    local origPromptHolds = {}
    restorePrompts = function()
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

    -- Auto Respawn (verified EldforgeAddons.Remotes.DeathScreen -> FireServer("Respawn")) + Safe Glide Return + Death Webhook
    local lastDeathCF = nil
    local deathConn = nil
    local lastAutoRespawnAt = 0
    local function isCharacterDeadNow()
        local ch = LocalPlayer and LocalPlayer.Character
        if not ch then return true end
        local h = ch:FindFirstChildOfClass("Humanoid")
        if not h or h.Health <= 0 or h:GetState() == Enum.HumanoidStateType.Dead then return true end
        if ch:GetAttribute("Died") == true or ch:GetAttribute("FS_Ash") ~= nil then return true end
        return false
    end
    local function tryAutoRespawn(isRetry)
        if not isAliveEpoch() or not S.player.autoRespawn then return false end
        if LocalPlayer:GetAttribute("WarTeam") then return false end
        if LocalPlayer:GetAttribute("RaidOut") == true and LocalPlayer:GetAttribute("InRaid") ~= nil then return false end
        local pg = LocalPlayer:FindFirstChild("PlayerGui")
        local dGui = pg and pg:FindFirstChild("EldforgeDeathScreen")
        local screenOpen = dGui and dGui:IsA("ScreenGui") and dGui.Enabled == true
        if not screenOpen and not isCharacterDeadNow() then return false end
        local now = os.clock()
        if (now - lastAutoRespawnAt) < 2.0 then return false end
        local rem = getAddonRemote("DeathScreen")
        if not rem or not rem:IsA("RemoteEvent") then return false end
        lastAutoRespawnAt = now
        local ok = pcall(function() rem:FireServer("Respawn") end)
        if ok then
            notify("Auto Respawn", isRetry and "Retrying respawn confirmation..." or "Confirmed respawn.", 2.5)
            local th = task.delay(4.2, function()
                if not isAliveEpoch() or not S.player.autoRespawn then return end
                local curPg = LocalPlayer:FindFirstChild("PlayerGui")
                local curGui = curPg and curPg:FindFirstChild("EldforgeDeathScreen")
                if (curGui and curGui:IsA("ScreenGui") and curGui.Enabled) or isCharacterDeadNow() then
                    tryAutoRespawn(true)
                end
            end)
            if type(ClientCtx.regTask) == "function" then ClientCtx.regTask(th) end
        end
        return ok
    end
    ClientCtx.tryAutoRespawn = tryAutoRespawn

    do
        local dsRem = getAddonRemote("DeathScreen")
        if dsRem and dsRem:IsA("RemoteEvent") then
            regConn(dsRem.OnClientEvent:Connect(function(kind)
                if not isAliveEpoch() or not S.player.autoRespawn then return end
                if kind == "Show" then
                    local th = task.delay(0.35, function() tryAutoRespawn(false) end)
                    if type(ClientCtx.regTask) == "function" then ClientCtx.regTask(th) end
                end
            end))
        end
        local pg = LocalPlayer:FindFirstChild("PlayerGui")
        local dGui = pg and pg:FindFirstChild("EldforgeDeathScreen")
        if dGui and dGui:IsA("ScreenGui") then
            regConn(dGui:GetPropertyChangedSignal("Enabled"):Connect(function()
                if not isAliveEpoch() or not S.player.autoRespawn then return end
                if dGui.Enabled then
                    local th = task.delay(0.35, function() tryAutoRespawn(false) end)
                    if type(ClientCtx.regTask) == "function" then ClientCtx.regTask(th) end
                end
            end))
        end
    end

    local function hookCharDeath(char)
        if not char then return end
        local hum = char:WaitForChild("Humanoid", 5)
        if hum and isAliveEpoch() then
            if deathConn then pcall(function() deathConn:Disconnect() end) end
            deathConn = regConn(hum.Died:Connect(function()
                if not isAliveEpoch() then return end
                local hrp = char:FindFirstChild("HumanoidRootPart")
                if hrp then lastDeathCF = hrp.CFrame end
                if S.player.autoRespawn then
                    local th = task.delay(1.5, function()
                        if isAliveEpoch() and S.player.autoRespawn and LocalPlayer.Character == char then
                            tryAutoRespawn(false)
                        end
                    end)
                    if type(ClientCtx.regTask) == "function" then ClientCtx.regTask(th) end
                end
                if type(ClientCtx.sendWebhook) == "function"
                    and S.guard.webhookEvents and S.guard.webhookEvents.Death then
                    local posTxt = hrp and ("%d, %d, %d"):format(math.floor(hrp.Position.X), math.floor(hrp.Position.Y), math.floor(hrp.Position.Z)) or "unknown"
                    ClientCtx.sendWebhook("Player Died", "Character died at (" .. posTxt .. ").", 15158332)
                end
            end))
        end
    end
    if LocalPlayer.Character then task.spawn(hookCharDeath, LocalPlayer.Character) end
    regConn(LocalPlayer.CharacterAdded:Connect(function(newChar)
        task.spawn(hookCharDeath, newChar)
        if isAliveEpoch() and S.player.tpBackOnDeath and lastDeathCF then
            local saved = lastDeathCF
            lastDeathCF = nil
            task.spawn(function()
                local hrp = newChar:WaitForChild("HumanoidRootPart", 8)
                task.wait(0.35)
                if hrp and isAliveEpoch() then
                    moveToCFrame(saved + Vector3.new(0, 3, 0), false)
                    notify("Death Return", "Glided back to your previous location.", 3)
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
    local staffCheckCache = {} -- [userId] = lastCheckedAt (TTL 120s; PlayerAdded checks new joiners immediately)
    local guardFriendCache = {} -- [userId] = { isFriend = bool, at = os.clock() } (TTL 60s)
    local function isPlayerFriendCached(plr)
        if not plr or plr == LocalPlayer then return false end
        local uid = plr.UserId
        local now = os.clock()
        local entry = guardFriendCache[uid]
        if entry and (now - entry.at) < 60 then
            return entry.isFriend
        end
        local okFr, isFr = pcall(function() return LocalPlayer:IsFriendsWith(uid) end)
        local val = (okFr and isFr == true)
        guardFriendCache[uid] = { isFriend = val, at = now }
        return val
    end
    regConn(Players.PlayerRemoving:Connect(function(plr)
        if plr then
            staffCheckCache[plr.UserId] = nil
            guardFriendCache[plr.UserId] = nil
        end
    end))

    local function checkPlayerStaff(plr, forceRecheck)
        if not plr or plr == LocalPlayer or alertedStaff[plr.UserId] then return false end
        local uid = plr.UserId
        local now = os.clock()
        if not forceRecheck and staffCheckCache[uid] and (now - staffCheckCache[uid]) < 120 then
            return false
        end
        staffCheckCache[uid] = now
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
            notify("Staff Detected", ("%s (@%s) · %s"):format(plr.DisplayName, plr.Name, reason), 8)
            if type(ClientCtx.sendWebhook) == "function" and S.guard.webhookEvents.Staff then
                ClientCtx.sendWebhook("Staff Detected", ("%s (@%s) joined server (%s)"):format(plr.DisplayName, plr.Name, reason), 16729156)
            end
            if S.guard.staffAction == "Server Hop" and type(ClientCtx.hopServer) == "function" then
                ClientCtx.hopServer()
            elseif S.guard.staffAction == "Sky Hide" then
                if ClientCtx.isGroundedMovement and ClientCtx.isGroundedMovement() and type(ClientCtx.teleportToPlace) == "function" then
                    ClientCtx.teleportToPlace("Adventurers' Guild")
                else
                    local hrp = getHRP()
                    if hrp then moveToCFrame(hrp.CFrame + Vector3.new(0, 260, 0), false) end
                end
            end
        end
        return isStaff
    end

    regConn(Players.PlayerAdded:Connect(function(plr)
        if isAliveEpoch() and S.guard.staffDetect then
            local tok = ClientCtx.TaskTokens and ClientCtx.TaskTokens.staffCheck or nil
            local h = task.delay(0.5, function()
                if not isAliveEpoch() or not S.guard.staffDetect then return end
                if tok ~= nil and ClientCtx.TaskTokens and ClientCtx.TaskTokens.staffCheck ~= tok then return end
                checkPlayerStaff(plr, true)
            end)
            if type(ClientCtx.regTask) == "function" then ClientCtx.regTask(h) end
        end
    end))

    -- ========================================================================
    -- 4B. AUTO HIDE UNDERGROUND (WORKS WHILE FARMING OR IDLE ANYWHERE)
    -- ========================================================================
    local AutoHideState = {
        active            = false,
        inTransit         = false,
        savedCF           = nil,
        anchorPos         = nil,
        hideCF            = nil,
        clearSince        = nil,
        lastTriggerPlayer = nil,
        status            = "Idle",
    }
    ClientCtx.AutoHideState = AutoHideState

    local function computeSafeHideY(anchorPos, depth)
        local d = math.clamp(tonumber(depth) or 14, 8, 26)
        local gY = type(ClientCtx.findGroundY) == "function"
            and ClientCtx.findGroundY(anchorPos.X, anchorPos.Z, anchorPos.Y + 45)
            or anchorPos.Y
        local surfaceY = (type(gY) == "number") and gY or anchorPos.Y
        if type(ClientCtx.isInMossrootGrottoPos) == "function" and ClientCtx.isInMossrootGrottoPos(anchorPos) then
            return math.clamp(surfaceY - d, -307.5, surfaceY - 4.5)
        end
        -- Hard-clamped >= -86 so Eldforge Void Rescue (k1112t, Y < -92) & OceanController (-95) are never triggered.
        local desiredY = math.min(surfaceY, anchorPos.Y) - d
        local clampedY = math.max(-86, desiredY)
        if surfaceY > -81.5 then
            clampedY = math.min(clampedY, surfaceY - 4.5)
        end
        return clampedY
    end
    ClientCtx.computeSafeHideY = computeSafeHideY

    local BIND_AUTO_HIDE = "ClientAutoHide_" .. tostring(ClientCtx.Epoch)
    RunService:BindToRenderStep(BIND_AUTO_HIDE, Enum.RenderPriority.Character.Value + 4, function()
        if not isAliveEpoch() then return end
        if not (AutoHideState.active and not AutoHideState.inTransit and AutoHideState.hideCF) then return end
        local hrpH = getHRP()
        if not hrpH or not hrpH.Parent then return end
        if type(setSwimHold) == "function" then setSwimHold("AutoHide", true) end
        if type(setNoclipOwner) == "function" then setNoclipOwner("AutoHide", true) end
        hrpH.AssemblyLinearVelocity = Vector3.zero
        hrpH.AssemblyAngularVelocity = Vector3.zero
        hrpH.CFrame = AutoHideState.hideCF
    end)
    if RunService.PreSimulation then
        regConn(RunService.PreSimulation:Connect(function()
            if not isAliveEpoch() then return end
            if not (AutoHideState.active and not AutoHideState.inTransit and AutoHideState.hideCF) then return end
            local hrpH = getHRP()
            if hrpH and hrpH.Parent then
                hrpH.AssemblyLinearVelocity = Vector3.zero
                hrpH.AssemblyAngularVelocity = Vector3.zero
                hrpH.CFrame = AutoHideState.hideCF
            end
        end))
    end

    local function exitAutoHideUnderground(immediate)
        local wasActive = AutoHideState.active or AutoHideState.inTransit
        local returnCF = AutoHideState.savedCF
        AutoHideState.hideCF = nil
        AutoHideState.clearSince = nil
        if not wasActive then
            if type(setSwimHold) == "function" then setSwimHold("AutoHide", false) end
            if type(setNoclipOwner) == "function" then setNoclipOwner("AutoHide", false) end
            AutoHideState.status = "Idle"
            return
        end
        AutoHideState.inTransit = true
        AutoHideState.status = "Returning"
        if (not immediate) and returnCF and isLocalAlive() and isAliveEpoch() then
            pcall(function()
                moveToCFrame(returnCF, false)
            end)
        end
        if type(setSwimHold) == "function" then setSwimHold("AutoHide", false) end
        if type(setNoclipOwner) == "function" then setNoclipOwner("AutoHide", false) end
        AutoHideState.active = false
        AutoHideState.inTransit = false
        AutoHideState.savedCF = nil
        AutoHideState.anchorPos = nil
        AutoHideState.lastTriggerPlayer = nil
        AutoHideState.status = "Idle"
        if ClientCtx.Combat and not ClientCtx.Combat.acAlertPaused and not (S.guard and S.guard.playerGuard) then
            ClientCtx.Combat.playerGuardPaused = false
        end
        if not immediate and isAliveEpoch() then
            notify("Auto Hide", "Area clear — returned to surface & resumed.", 3)
        end
    end
    ClientCtx.stopAutoHideUnderground = exitAutoHideUnderground
    regCleanup(function()
        exitAutoHideUnderground(true)
        pcall(function() RunService:UnbindFromRenderStep(BIND_AUTO_HIDE) end)
    end)

    local function enterAutoHideUnderground(hrp, triggerName, triggerDist)
        if AutoHideState.active or AutoHideState.inTransit or not hrp or not hrp.Parent then return end
        local anchor = hrp.Position
        -- Skip inside floating instanced Snow Rift boss rooms (Y > 400)
        if anchor.Z > 15000 and anchor.Y > 400 then return end
        if type(ClientCtx.isCharacterDeployed) == "function" and not ClientCtx.isCharacterDeployed() then return end

        local savedCF = hrp.CFrame
        AutoHideState.active = true
        AutoHideState.inTransit = true
        AutoHideState.savedCF = savedCF
        AutoHideState.anchorPos = anchor
        AutoHideState.clearSince = nil
        AutoHideState.lastTriggerPlayer = triggerName
        AutoHideState.status = ("Hiding (%s · %dm)"):format(tostring(triggerName or "Player"), math.floor((triggerDist or 0) + 0.5))

        if ClientCtx.Combat then
            ClientCtx.Combat.playerGuardPaused = true
        end
        if type(ClientCtx.clearCombatHold) == "function" then
            pcall(ClientCtx.clearCombatHold, false)
        end
        if type(ClientCtx.cancelMove) == "function" then
            pcall(ClientCtx.cancelMove)
        end
        if type(ClientCtx.ensureNamecallHook) == "function" then
            pcall(ClientCtx.ensureNamecallHook)
        end

        local hideDepth = (S.guard and tonumber(S.guard.hideDepth)) or 14
        local hideY = computeSafeHideY(anchor, hideDepth)
        local rotOnly = savedCF - savedCF.Position
        local targetHideCF = CFrame.new(anchor.X, hideY, anchor.Z) * rotOnly

        notify("Auto Hide", ("Player %s within %dm — hiding underground..."):format(tostring(triggerName or "nearby"), math.floor((triggerDist or 0) + 0.5)), 3)
        if type(setSwimHold) == "function" then setSwimHold("AutoHide", true) end
        if type(setNoclipOwner) == "function" then setNoclipOwner("AutoHide", true) end
        pcall(function()
            moveToCFrame(targetHideCF, false)
        end)

        local stillWanted = isAliveEpoch() and isLocalAlive() and (
            (S.guard and S.guard.autoHideUnderground == true)
            or (S.guard and S.guard.nearbyRetreat == true and S.guard.retreatAction == "Hide Underground")
        )
        if not stillWanted then
            exitAutoHideUnderground(not isLocalAlive())
            return
        end
        AutoHideState.hideCF = targetHideCF
        AutoHideState.inTransit = false
    end

    local lastMiningProxHopAt = 0
    spawnLoop("SafetyGuard", function()
        if not isAliveEpoch() then return end

        if S.guard.staffDetect then
            for _, plr in ipairs(Players:GetPlayers()) do
                checkPlayerStaff(plr)
            end
        end

        local miningProxHop = (S.kaitun and S.kaitun.enabled and S.kaitun.proxHopEnabled and S.gather and S.gather.mineEnabled) == true
        local hideViaToggle = (S.guard and S.guard.autoHideUnderground == true)
        local hideViaRetreat = (S.guard and S.guard.nearbyRetreat == true and S.guard.retreatAction == "Hide Underground")
        local autoHideWanted = (hideViaToggle or hideViaRetreat) and not (ClientCtx.isGroundedMovement and ClientCtx.isGroundedMovement())

        if AutoHideState.active and (not autoHideWanted or not isLocalAlive()) then
            exitAutoHideUnderground(not isLocalAlive())
            task.wait(0.3)
            return
        end

        if isLocalAlive() and (S.guard.playerGuard or S.guard.nearbyRetreat or autoHideWanted or miningProxHop) then
            local hrp = getHRP()
            local myPos = hrp and hrp.Position
            if myPos then
                local refPos = (AutoHideState.active and AutoHideState.anchorPos) or myPos
                local nearestPlrDist, nearestPlrName = math.huge, nil
                local nearestRefDist, nearestRefName = math.huge, nil
                local nearestMineDist, nearestMineName = math.huge, nil
                local ignoreMineFriends = (S.kaitun == nil) or (S.kaitun.proxHopIgnoreFriends ~= false)
                for _, plr in ipairs(Players:GetPlayers()) do
                    if plr ~= LocalPlayer and plr.Character then
                        local pPos = getModelPos(plr.Character)
                        if pPos then
                            local d = (pPos - myPos).Magnitude
                            local dRef = (pPos - refPos).Magnitude
                            local isFr = isPlayerFriendCached(plr)
                            if not isFr and d < nearestPlrDist then
                                nearestPlrDist = d
                                nearestPlrName = plr.Name
                            end
                            if not isFr and dRef < nearestRefDist then
                                nearestRefDist = dRef
                                nearestRefName = plr.Name
                            end
                            if (not ignoreMineFriends or not isFr) and d < nearestMineDist then
                                nearestMineDist = d
                                nearestMineName = plr.Name
                            end
                        end
                    end
                end

                if miningProxHop then
                    local hopRange = math.clamp(tonumber(S.kaitun.proxHopRange) or 75, 50, 100)
                    if nearestMineDist <= hopRange and (os.clock() - lastMiningProxHopAt) >= 8.0 then
                        lastMiningProxHopAt = os.clock()
                        if type(ClientCtx.clearCombatHold) == "function" then
                            pcall(ClientCtx.clearCombatHold, true)
                        end
                        notify("Kaitun Mining", ("Player %s within %.0fm — hopping server..."):format(tostring(nearestMineName), nearestMineDist), 4)
                        if type(ClientCtx.hopServer) == "function" then
                            task.spawn(ClientCtx.hopServer, true)
                        end
                        task.wait(2.5)
                        return
                    end
                end

                -- Auto Hide Underground state machine (runs whether farming or idle)
                if autoHideWanted then
                    local trigRange = hideViaToggle
                        and math.clamp(tonumber(S.guard.hideRange) or 65, 25, 220)
                        or math.clamp(tonumber(S.guard.retreatRange) or 60, 20, 220)
                    local clearDelay = math.clamp(tonumber(S.guard.hideClearDelay) or 2.5, 0.5, 15.0)
                    if AutoHideState.active then
                        if ClientCtx.Combat then
                            ClientCtx.Combat.playerGuardPaused = true
                        end
                        local exitRange = trigRange + 15
                        if nearestRefDist <= exitRange then
                            AutoHideState.clearSince = nil
                            AutoHideState.lastTriggerPlayer = nearestRefName
                            AutoHideState.status = ("Hidden (%s · %dm)"):format(tostring(nearestRefName or "Player"), math.floor(nearestRefDist + 0.5))
                        else
                            local nowH = os.clock()
                            AutoHideState.clearSince = AutoHideState.clearSince or nowH
                            local rem = clearDelay - (nowH - AutoHideState.clearSince)
                            if rem <= 0 then
                                exitAutoHideUnderground(false)
                            else
                                AutoHideState.status = ("Returning in %.1fs"):format(rem)
                            end
                        end
                        task.wait(0.3)
                        return
                    elseif nearestPlrDist <= trigRange then
                        enterAutoHideUnderground(hrp, nearestPlrName, nearestPlrDist)
                        task.wait(0.3)
                        return
                    else
                        AutoHideState.status = "Watching"
                    end
                end

                if S.guard.playerGuard then
                    local gRange = tonumber(S.guard.guardRange) or 90
                    local shouldPause = nearestPlrDist <= gRange
                    if shouldPause ~= ClientCtx.Combat.playerGuardPaused then
                        if shouldPause or (not ClientCtx.Combat.acAlertPaused and not AutoHideState.active) then
                            ClientCtx.Combat.playerGuardPaused = shouldPause
                            notify("Player Guard", shouldPause and ("Paused near %s (%dm)."):format(tostring(nearestPlrName), gRange) or "Area clear — resuming automation.", 3)
                        end
                    end
                elseif not ClientCtx.Combat.acAlertPaused and not AutoHideState.active then
                    ClientCtx.Combat.playerGuardPaused = false
                end

                if S.guard.nearbyRetreat and not hideViaRetreat and nearestPlrDist <= (tonumber(S.guard.retreatRange) or 60) then
                    local act = S.guard.retreatAction
                    if act == "Server Hop" and type(ClientCtx.hopServer) == "function" then
                        ClientCtx.hopServer()
                    elseif act == "Hearthvale Safe" or (ClientCtx.isGroundedMovement and ClientCtx.isGroundedMovement()) then
                        ClientCtx.teleportToPlace("Adventurers' Guild")
                    else
                        moveToCFrame(CFrame.new(myPos.X, myPos.Y + 240, myPos.Z), false)
                    end
                    task.wait(2.5)
                end
            end
        elseif not ClientCtx.Combat.acAlertPaused and not AutoHideState.active then
            ClientCtx.Combat.playerGuardPaused = false
        end

        task.wait(autoHideWanted and 0.3 or 0.45)
    end)

    -- ========================================================================
    -- 5. STREAMING-SAFE NATIVE SCREENGUI OVERLAY + PLAYER CHAMS
    -- ========================================================================
    local espGui = nil
    local espPool = {} -- [key] = { box, boxStroke, name, hpBg, hpFill, tracer, active, lastSeen }
    local chamPool = {} -- [model] = Highlight

    local function getEspGui()
        if espGui and espGui.Parent then return espGui end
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
        sg.Name = "ClientEspGui"
        sg.ResetOnSpawn = false
        sg.IgnoreGuiInset = true
        sg.DisplayOrder = 100
        sg.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
        pcall(function() sg:SetAttribute("FluffyOwner", "Eldforge") end)
        sg.Parent = parent
        espGui = sg
        return sg
    end

    local function getOrAllocSlot(key)
        if espPool[key] then return espPool[key] end
        local parent = getEspGui()
        if not parent then return nil end

        local box = Instance.new("Frame")
        box.BackgroundTransparency = 1
        box.BorderSizePixel = 0
        box.Visible = false
        box.Parent = parent
        local stroke = Instance.new("UIStroke")
        stroke.Thickness = 1.4
        stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
        stroke.Parent = box

        local name = Instance.new("TextLabel")
        name.BackgroundTransparency = 1
        name.BorderSizePixel = 0
        name.Font = Enum.Font.GothamSemibold
        name.TextSize = 13
        name.TextStrokeTransparency = 0.25
        name.TextStrokeColor3 = Color3.new(0, 0, 0)
        name.AnchorPoint = Vector2.new(0.5, 1)
        name.Size = UDim2.fromOffset(220, 18)
        name.Visible = false
        name.Parent = parent

        local hpBg = Instance.new("Frame")
        hpBg.BackgroundColor3 = Color3.new(0, 0, 0)
        hpBg.BorderSizePixel = 0
        hpBg.Visible = false
        hpBg.Parent = parent

        local hpFill = Instance.new("Frame")
        hpFill.BackgroundColor3 = Color3.fromRGB(74, 222, 128)
        hpFill.BorderSizePixel = 0
        hpFill.AnchorPoint = Vector2.new(0, 1)
        hpFill.Position = UDim2.fromScale(0, 1)
        hpFill.Size = UDim2.fromScale(1, 1)
        hpFill.Parent = hpBg

        local tracer = Instance.new("Frame")
        tracer.BorderSizePixel = 0
        tracer.AnchorPoint = Vector2.new(0.5, 0.5)
        tracer.Visible = false
        tracer.Parent = parent

        local slot = {
            box       = box,
            boxStroke = stroke,
            name      = name,
            hpBg      = hpBg,
            hpFill    = hpFill,
            tracer    = tracer,
            active    = false,
        }
        espPool[key] = slot
        return slot
    end

    local function destroySlot(slot)
        if not slot then return end
        for _, obj in ipairs({ slot.box, slot.name, slot.hpBg, slot.tracer }) do
            if obj then pcall(function() obj:Destroy() end) end
        end
    end

    local function hideAllESP()
        for _, slot in pairs(espPool) do
            if slot.box then slot.box.Visible = false end
            if slot.name then slot.name.Visible = false end
            if slot.hpBg then slot.hpBg.Visible = false end
            if slot.tracer then slot.tracer.Visible = false end
        end
        for m, hl in pairs(chamPool) do
            pcall(function() hl:Destroy() end)
            chamPool[m] = nil
        end
    end

    regCleanup(function()
        for _, slot in pairs(espPool) do destroySlot(slot) end
        table.clear(espPool)
        hideAllESP()
        if espGui then pcall(function() espGui:Destroy() end); espGui = nil end
    end)

    local activeChams = {}

    local function drawEntitySlot(key, worldPos, labelText, col, hpFrac, modelForCham, dist, frameNow)
        local cam = Workspace.CurrentCamera
        if not cam or not worldPos then return end
        local maxD = tonumber(S.esp.maxDist) or 1500
        if dist > maxD then return end

        -- Chams for players (cap active highlights cleanly at 25)
        if modelForCham and S.esp.chams then
            activeChams[modelForCham] = true
            if not chamPool[modelForCham] or not chamPool[modelForCham].Parent then
                local chamCount = 0
                for _ in pairs(chamPool) do chamCount = chamCount + 1 end
                if chamCount < 25 then
                    local hl = Instance.new("Highlight")
                    hl.Name = "Highlight"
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

        local sp, onScr = cam:WorldToViewportPoint(worldPos + Vector3.new(0, 2, 0))
        if not onScr or sp.Z <= 0 then return end
        local slot = getOrAllocSlot(key)
        if not slot then return end
        slot.active = true
        slot.lastSeen = frameNow or os.clock()
        local scaleH = math.clamp(1600 / math.max(sp.Z, 4), 16, 110)
        local boxW = scaleH * 0.65
        local leftX = sp.X - boxW * 0.5
        local topY = sp.Y - scaleH * 0.4

        if slot.box then
            if S.esp.boxes then
                slot.box.Size = UDim2.fromOffset(boxW, scaleH)
                slot.box.Position = UDim2.fromOffset(leftX, topY)
                if slot.boxStroke then slot.boxStroke.Color = col end
                slot.box.Visible = true
            else
                slot.box.Visible = false
            end
        end

        if slot.name then
            if S.esp.names then
                local dTxt = S.esp.distance and (" [" .. math.floor(dist) .. "m]") or ""
                slot.name.Text = labelText .. dTxt
                slot.name.TextColor3 = col
                slot.name.Position = UDim2.fromOffset(sp.X, topY - 2)
                slot.name.Visible = true
            else
                slot.name.Visible = false
            end
        end

        if slot.hpBg and slot.hpFill then
            if hpFrac and S.esp.healthBar then
                local f = math.clamp(hpFrac, 0, 1)
                slot.hpBg.Position = UDim2.fromOffset(leftX - 6, topY)
                slot.hpBg.Size = UDim2.fromOffset(3, scaleH)
                slot.hpFill.Size = UDim2.fromScale(1, f)
                slot.hpFill.BackgroundColor3 = Color3.fromRGB(math.floor(255 * (1 - f)), math.floor(220 * f), 80)
                slot.hpBg.Visible = true
            else
                slot.hpBg.Visible = false
            end
        end

        if slot.tracer then
            if S.esp.tracers then
                local fx, fy = cam.ViewportSize.X * 0.5, cam.ViewportSize.Y - 12
                local dx, dy = sp.X - fx, sp.Y - fy
                local len = math.sqrt(dx * dx + dy * dy)
                slot.tracer.Position = UDim2.fromOffset((fx + sp.X) * 0.5, (fy + sp.Y) * 0.5)
                slot.tracer.Size = UDim2.fromOffset(len, 1.5)
                slot.tracer.Rotation = math.deg(math.atan2(dy, dx))
                slot.tracer.BackgroundColor3 = col
                slot.tracer.Visible = true
            else
                slot.tracer.Visible = false
            end
        end
    end

    local espHidden = true
    local lastEspPrune = 0
    local BIND_ESP = "ClientOverlay_" .. tostring(ClientCtx.Epoch)
    RunService:BindToRenderStep(BIND_ESP, Enum.RenderPriority.Last.Value, function()
        if not isAliveEpoch() then return end
        if not S.esp.enabled then
            if not espHidden then
                hideAllESP()
                espHidden = true
            end
            return
        end
        espHidden = false
        local frameNow = os.clock()
        table.clear(activeChams)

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
                            drawEntitySlot("P_" .. plr.UserId, pos, plr.DisplayName, Color3.fromRGB(96, 165, 250), frac, plr.Character, dist, frameNow)
                        end
                    end
                end
            end
        end

        -- 2. Mobs & Bosses
        if S.esp.mobs or S.esp.bosses then
            local isFestiveFn = ClientCtx.isFestiveXmasMob
            for _, mob in ipairs(getAllMobs(S.esp.maxDist)) do
                local boss = isBossModel(mob)
                if (boss and S.esp.bosses) or ((not boss) and S.esp.mobs) then
                    local pos = getModelPos(mob)
                    if pos then
                        local dist = (pos - refPos).Magnitude
                        local hp, maxHp = getMobHP(mob)
                        local frac = (maxHp > 0) and (hp / maxHp) or 1
                        local lv = mob:GetAttribute("MobLevel")
                        local festive = (type(isFestiveFn) == "function") and isFestiveFn(mob) or false
                        local lbl = (lv and ("Lv." .. tostring(lv) .. " ") or "") .. getMobDisplayName(mob) .. (festive and " [XMAS]" or "")
                        local col = festive and Color3.fromRGB(56, 189, 248)
                            or (boss and Color3.fromRGB(251, 146, 60) or Color3.fromRGB(248, 113, 113))
                        drawEntitySlot(mob, pos, lbl, col, frac, nil, dist, frameNow)
                    end
                end
            end
        end

        -- 3. Coin Chests
        local isHoneypotFn = ClientCtx.isHoneypotNode
        if S.esp.chests then
            local decor = Workspace:FindFirstChild("EldforgeAddonsDecor")
            local chests = decor and decor:FindFirstChild("GoblinCoinChests")
            if chests then
                for _, ch in ipairs(chests:GetChildren()) do
                    local pos = getModelPos(ch)
                    if pos then
                        local isTrap = type(isHoneypotFn) == "function" and isHoneypotFn(ch) == true
                        local readyAt = tonumber(ch:GetAttribute("ChestReadyAt")) or 0
                        local rem = readyAt - srvNow
                        local txt = isTrap and "Coin Chest [TRAP]" or ((rem <= 0) and "Coin Chest [READY]" or ("Coin Chest (" .. math.ceil(rem) .. "s)"))
                        local col = isTrap and Color3.fromRGB(239, 68, 68) or ((rem <= 0) and Color3.fromRGB(74, 222, 128) or Color3.fromRGB(161, 161, 170))
                        drawEntitySlot(ch, pos, txt, col, nil, nil, (pos - refPos).Magnitude, frameNow)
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
                        local isTrap = type(isHoneypotFn) == "function" and isHoneypotFn(h) == true
                        local lbl = isTrap and (h.Name .. " [TRAP]") or h.Name
                        local col = isTrap and Color3.fromRGB(239, 68, 68) or Color3.fromRGB(52, 211, 153)
                        drawEntitySlot(h, pos, lbl, col, nil, nil, (pos - refPos).Magnitude, frameNow)
                    end
                end
            end
            local sp = Workspace:FindFirstChild("Spawners")
            local resFolder = sp and sp:FindFirstChild("Resources")
            local ores = resFolder and resFolder:FindFirstChild("Ores")
            if ores then
                for _, o in ipairs(ores:GetChildren()) do
                    local hp = tonumber(o:GetAttribute("Health"))
                    if (not hp or hp > 0) then
                        local pos = getModelPos(o)
                        if pos then
                            local isTrap = type(isHoneypotFn) == "function" and isHoneypotFn(o) == true
                            local lbl = isTrap and (o.Name .. " [TRAP]") or o.Name
                            local col = isTrap and Color3.fromRGB(239, 68, 68) or Color3.fromRGB(167, 139, 250)
                            drawEntitySlot(o, pos, lbl, col, nil, nil, (pos - refPos).Magnitude, frameNow)
                        end
                    end
                end
            end
            local trees = resFolder and resFolder:FindFirstChild("Trees")
            if trees then
                for _, t in ipairs(trees:GetChildren()) do
                    local hp = tonumber(t:GetAttribute("Health"))
                    if (not hp or hp > 0) then
                        local pos = getModelPos(t)
                        if pos then
                            local isTrap = type(isHoneypotFn) == "function" and isHoneypotFn(t) == true
                            local lbl = isTrap and (t.Name .. " [TRAP]") or t.Name
                            local col = isTrap and Color3.fromRGB(239, 68, 68) or Color3.fromRGB(163, 230, 53)
                            drawEntitySlot(t, pos, lbl, col, nil, nil, (pos - refPos).Magnitude, frameNow)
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
                        drawEntitySlot(n, pos, n.Name, Color3.fromRGB(250, 204, 21), nil, nil, (pos - refPos).Magnitude, frameNow)
                    end
                end
            end
        end

        -- Prune stale/disabled player chams immediately
        for m, hl in pairs(chamPool) do
            if (not S.esp.chams) or (not activeChams[m]) or (not m.Parent) or (not hl.Parent) then
                pcall(function() hl:Destroy() end)
                chamPool[m] = nil
            end
        end

        -- Hide unused slots and periodically prune stale ScreenGui elements
        local doPrune = (frameNow - lastEspPrune) >= 5
        if doPrune then lastEspPrune = frameNow end
        for key, slot in pairs(espPool) do
            if not slot.active then
                if doPrune and (frameNow - (slot.lastSeen or 0)) > 15 then
                    destroySlot(slot)
                    espPool[key] = nil
                else
                    if slot.box then slot.box.Visible = false end
                    if slot.name then slot.name.Visible = false end
                    if slot.hpBg then slot.hpBg.Visible = false end
                    if slot.tracer then slot.tracer.Visible = false end
                end
            end
        end
    end)

    regCleanup(function()
        pcall(function() RunService:UnbindFromRenderStep(BIND_ESP) end)
    end)

    function ClientCtx.runFPSBoost()
        S.vis.fpsBoost = true
        pcall(function() Lighting.GlobalShadows = false end)
        task.spawn(function()
            local topChildren = Workspace:GetChildren()
            local sliceStart = os.clock()
            local visited = 0
            local function processObj(d)
                if d and d.Parent then
                    if d:IsA("ParticleEmitter") or d:IsA("Trail") or d:IsA("Beam") then
                        pcall(function() d.Enabled = false end)
                    elseif d:IsA("Decal") or d:IsA("Texture") then
                        pcall(function() d.Transparency = 1 end)
                    end
                end
            end
            for _, top in ipairs(topChildren) do
                if not isAliveEpoch() then return end
                processObj(top)
                local list = top:GetDescendants()
                for i = 1, #list do
                    if not isAliveEpoch() then return end
                    processObj(list[i])
                    visited = visited + 1
                    if visited % 300 == 0 and (os.clock() - sliceStart) >= 0.004 then
                        task.wait()
                        sliceStart = os.clock()
                    end
                end
                if (os.clock() - sliceStart) >= 0.004 then
                    task.wait()
                    sliceStart = os.clock()
                end
            end
            if isAliveEpoch() then
                notify("FPS Booster", "Disabled particles, trails, and textures for better FPS.", 3)
            end
        end)
    end
end)() end
