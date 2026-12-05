-- ============================================================================
-- FLUFFY — 09 SESSION, WEBHOOK, RADAR HUD & CLEANUP
-- ============================================================================
do
    local S              = ClientCtx.S
    local ELD            = ClientCtx.ELD
    local isAliveEpoch   = ClientCtx.isAliveEpoch
    local regConn        = ClientCtx.regConn
    local regCleanup     = ClientCtx.regCleanup
    local spawnLoop      = ClientCtx.spawnLoop
    local getHRP         = ClientCtx.getHRP
    local getModelPos    = ClientCtx.getModelPos
    local isMobAlive     = ClientCtx.isMobAlive
    local isBossModel    = ClientCtx.isBossModel
    local getMobDisplayName = ClientCtx.getMobDisplayName
    local getAllMobs      = ClientCtx.getAllMobs
    local getAddonRemote = ClientCtx.getAddonRemote
    local notify         = ClientCtx.notify
    local cancelMove     = ClientCtx.cancelMove

    -- ========================================================================
    -- 1. DISCORD WEBHOOK HELPER
    -- ========================================================================
    local httpRequest = request or http_request or (syn and syn.request) or (fluxus and fluxus.request)
    function ClientCtx.sendWebhook(title, desc, colorDec)
        if not S.guard.webhookEnabled then return false end
        local url = tostring(S.guard.webhookUrl or "")
        if url == "" or not url:find("^https://discord") then return false end
        if type(httpRequest) ~= "function" then return false end

        local payload = HttpService:JSONEncode({
            username = "Fluffy · Eldforge",
            embeds = {
                {
                    title       = tostring(title or "Event"),
                    description = tostring(desc or ""),
                    color       = tonumber(colorDec) or 10742325,
                    footer      = { text = ("Player: %s | Place: %s"):format(S.ui.hideName and "Hidden" or LocalPlayer.Name, tostring(game.PlaceId)) },
                    timestamp   = os.date("!%Y-%m-%dT%H:%M:%SZ"),
                }
            }
        })
        local th = task.spawn(function()
            if not isAliveEpoch() then return end
            pcall(httpRequest, {
                Url     = url,
                Method  = "POST",
                Headers = { ["Content-Type"] = "application/json" },
                Body    = payload,
            })
        end)
        if type(ClientCtx.regTask) == "function" then ClientCtx.regTask(th) end
        return true
    end

    -- ========================================================================
    -- 2. SERVER HOP & REJOIN
    -- ========================================================================
    function ClientCtx.rejoinServer()
        notify("Server", "Rejoining current server...", 3)
        pcall(function()
            TeleportService:TeleportToPlaceInstance(game.PlaceId, game.JobId, LocalPlayer)
        end)
    end

    function ClientCtx.hopServer()
        notify("Server Hop", "Searching for an open public server...", 3.5)
        local th = task.spawn(function()
            if not isAliveEpoch() then return end
            local ok, raw = pcall(function()
                return game:HttpGet(("https://games.roblox.com/v1/games/%d/servers/Public?sortOrder=Asc&limit=100"):format(game.PlaceId))
            end)
            if not isAliveEpoch() then return end
            if ok and type(raw) == "string" then
                local okJ, data = pcall(HttpService.JSONDecode, HttpService, raw)
                if okJ and type(data) == "table" and type(data.data) == "table" then
                    local candidates = {}
                    for _, srv in ipairs(data.data) do
                        if type(srv) == "table" and srv.id and srv.id ~= game.JobId then
                            if (tonumber(srv.playing) or 0) < (tonumber(srv.maxPlayers) or 999) then
                                table.insert(candidates, srv.id)
                            end
                        end
                    end
                    if #candidates > 0 then
                        local pick = candidates[math.random(1, #candidates)]
                        notify("Server Hop", ("Joining a new server (%d available)..."):format(#candidates), 3)
                        pcall(function()
                            TeleportService:TeleportToPlaceInstance(game.PlaceId, pick, LocalPlayer)
                        end)
                        return
                    end
                end
            end
            notify("Server Hop", "No public server list found — joining a random server...", 3)
            pcall(function() TeleportService:Teleport(game.PlaceId, LocalPlayer) end)
        end)
        if type(ClientCtx.regTask) == "function" then ClientCtx.regTask(th) end
    end

    -- ========================================================================
    -- 3. PROMO CODE REDEEMER
    -- ========================================================================
    ClientCtx.KNOWN_CODES = { "RELEASE", "SORRYFORBUG" }

    function ClientCtx.redeemCode(codeStr)
        local c = tostring(codeStr or ""):gsub("^%s+", ""):gsub("%s+$", "")
        if c == "" then return false end
        local rem = getAddonRemote("RedeemCode")
        if not rem or not rem:IsA("RemoteFunction") then
            notify("Redeem Code", "Code redemption is unavailable right now.", 3)
            return false
        end
        local ok, res = pcall(function() return rem:InvokeServer(c) end)
        local msg = (type(res) == "table" and (res.Message or res.Error or res.Msg)) or tostring(res)
        notify("Redeem Code", ("%s: %s"):format(c, ok and msg or "request failed."), 4)
        return ok
    end

    function ClientCtx.redeemAllKnownCodes()
        for _, c in ipairs(ClientCtx.KNOWN_CODES) do
            ClientCtx.redeemCode(c)
            task.wait(0.35)
        end
    end

    -- ========================================================================
    -- 4. BOSS & RARE DROP NOTIFIER
    -- ========================================================================
    do
        local mobs = Workspace:FindFirstChild("Mobs")
        if mobs then
            regConn(mobs.ChildAdded:Connect(function(m)
                if not isAliveEpoch() or not S.esp.bossNotifier then return end
                local th = task.delay(0.25, function()
                    if not isAliveEpoch() or not m.Parent then return end
                    if isBossModel(m) and isMobAlive(m) then
                        local nm = getMobDisplayName(m)
                        local lv = m:GetAttribute("MobLevel") or "?"
                        notify("Boss Spawned", ("%s (Lv.%s) spawned."):format(nm, tostring(lv)), 5)
                        if S.guard.webhookEvents.Boss then
                            ClientCtx.sendWebhook("Boss Spawned", ("%s (Lv.%s) spawned in world!"):format(nm, tostring(lv)), 16492075)
                        end
                    end
                end)
                if type(ClientCtx.regTask) == "function" then ClientCtx.regTask(th) end
            end))
        end

        for _, dropFolderName in ipairs({ "RelicSpawns", "RaidSatchelDrops" }) do
            local f = Workspace:FindFirstChild(dropFolderName)
            if f then
                regConn(f.ChildAdded:Connect(function(ch)
                    if not isAliveEpoch() or not S.esp.bossNotifier then return end
                    notify("World Drop", ("%s dropped: %s."):format(dropFolderName == "RelicSpawns" and "Relic" or "Raid Satchel", ch.Name), 4)
                    if S.guard.webhookEvents.Drop then
                        ClientCtx.sendWebhook("Rare Drop Spawned", ("%s: %s"):format(dropFolderName, ch.Name), 5763719)
                    end
                end))
            end
        end
    end

    -- ========================================================================
    -- 5. FLOATING DRAGGABLE PLAYER RADAR HUD (ClientRadarGui)
    -- ========================================================================
    local radarGui, radarCanvas, radarCoordsLbl = nil, nil, nil
    local blipPool = {}

    local function ensureRadarHud()
        if radarGui and radarGui.Parent then return radarGui end
        local parent = pcall(function() return CoreGui.Name end) and CoreGui or LocalPlayer:WaitForChild("PlayerGui")
        local sg = Instance.new("ScreenGui")
        sg.Name = "ClientRadarGui"
        sg.ResetOnSpawn = false
        sg.IgnoreGuiInset = true
        sg.DisplayOrder = 40
        sg.Enabled = (S.esp.radarHud == true)
        sg:SetAttribute("FluffyOwner", "Eldforge")
        sg.Parent = parent

        local frame = Instance.new("Frame")
        frame.Name = "RadarCard"
        frame.Size = UDim2.fromOffset(186, 214)
        frame.Position = UDim2.new(1, -206, 0, 90)
        frame.BackgroundColor3 = Color3.fromRGB(16, 17, 21)
        frame.BackgroundTransparency = 0.08
        frame.BorderSizePixel = 0
        frame.Parent = sg
        Instance.new("UICorner", frame).CornerRadius = UDim.new(0, 8)
        Instance.new("UIStroke", frame).Color = Color3.fromRGB(52, 56, 68)

        local header = Instance.new("Frame")
        header.Size = UDim2.new(1, 0, 0, 24)
        header.BackgroundColor3 = Color3.fromRGB(24, 26, 33)
        header.BorderSizePixel = 0
        header.Parent = frame
        Instance.new("UICorner", header).CornerRadius = UDim.new(0, 8)

        local title = Instance.new("TextLabel")
        title.Position = UDim2.fromOffset(8, 0)
        title.Size = UDim2.new(1, -16, 1, 0)
        title.BackgroundTransparency = 1
        title.Font = Enum.Font.GothamBold
        title.TextSize = 10
        title.TextColor3 = Color3.fromRGB(225, 228, 240)
        title.TextXAlignment = Enum.TextXAlignment.Left
        title.Text = "RADAR · PLAYERS & BOSSES"
        title.Parent = header

        -- Draggable radar frame
        do
            local drag, ds, sp = false, nil, nil
            regConn(header.InputBegan:Connect(function(inp)
                if inp.UserInputType == Enum.UserInputType.MouseButton1 then
                    drag = true; ds = inp.Position; sp = frame.Position
                end
            end))
            regConn(UserInputService.InputChanged:Connect(function(inp)
                if drag and inp.UserInputType == Enum.UserInputType.MouseMovement then
                    local d = inp.Position - ds
                    frame.Position = UDim2.new(sp.X.Scale, sp.X.Offset + d.X, sp.Y.Scale, sp.Y.Offset + d.Y)
                end
            end))
            regConn(UserInputService.InputEnded:Connect(function(inp)
                if inp.UserInputType == Enum.UserInputType.MouseButton1 then drag = false end
            end))
        end

        radarCanvas = Instance.new("Frame")
        radarCanvas.Position = UDim2.fromOffset(8, 28)
        radarCanvas.Size = UDim2.fromOffset(170, 162)
        radarCanvas.BackgroundColor3 = Color3.fromRGB(11, 12, 16)
        radarCanvas.BorderSizePixel = 0
        radarCanvas.ClipsDescendants = true
        radarCanvas.Parent = frame
        Instance.new("UICorner", radarCanvas).CornerRadius = UDim.new(0, 6)
        local ring = Instance.new("UIStroke", radarCanvas)
        ring.Color = Color3.fromRGB(40, 44, 54)

        local centerDot = Instance.new("Frame")
        centerDot.AnchorPoint = Vector2.new(0.5, 0.5)
        centerDot.Position = UDim2.fromScale(0.5, 0.5)
        centerDot.Size = UDim2.fromOffset(7, 7)
        centerDot.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
        centerDot.BorderSizePixel = 0
        centerDot.ZIndex = 5
        centerDot.Parent = radarCanvas
        Instance.new("UICorner", centerDot).CornerRadius = UDim.new(1, 0)

        radarCoordsLbl = Instance.new("TextLabel")
        radarCoordsLbl.Position = UDim2.fromOffset(8, 192)
        radarCoordsLbl.Size = UDim2.new(1, -16, 0, 18)
        radarCoordsLbl.BackgroundTransparency = 1
        radarCoordsLbl.Font = Enum.Font.Code
        radarCoordsLbl.TextSize = 10
        radarCoordsLbl.TextColor3 = Color3.fromRGB(160, 168, 182)
        radarCoordsLbl.Text = "X:0 Y:0 Z:0"
        radarCoordsLbl.Parent = frame

        for i = 1, 36 do
            local dot = Instance.new("Frame")
            dot.AnchorPoint = Vector2.new(0.5, 0.5)
            dot.Size = UDim2.fromOffset(6, 6)
            dot.BorderSizePixel = 0
            dot.Visible = false
            dot.ZIndex = 3
            dot.Parent = radarCanvas
            Instance.new("UICorner", dot).CornerRadius = UDim.new(1, 0)
            blipPool[i] = dot
        end

        radarGui = sg
        return sg
    end
    regCleanup(function()
        if radarGui then pcall(function() radarGui:Destroy() end) end
    end)

    spawnLoop("RadarHudLoop", function()
        if not S.esp.radarHud then
            if radarGui then radarGui.Enabled = false end
            task.wait(0.3)
            return
        end
        local sg = ensureRadarHud()
        sg.Enabled = true
        local hrp = getHRP()
        local cam = Workspace.CurrentCamera
        if not hrp then task.wait(0.2); return end

        local myPos = hrp.Position
        if radarCoordsLbl then
            local z = tostring(LocalPlayer:GetAttribute("CurrentZone") or "?")
            radarCoordsLbl.Text = ("%s · %d,%d,%d"):format(z, math.floor(myPos.X), math.floor(myPos.Y), math.floor(myPos.Z))
        end

        local look = cam and cam.CFrame.LookVector or hrp.CFrame.LookVector
        local yaw = math.atan2(look.X, look.Z)
        local cosY, sinY = math.cos(yaw), math.sin(yaw)
        local range = math.clamp(tonumber(S.esp.radarRange) or 600, 100, 2500)

        local idx = 0
        local function plotPoint(worldPos, col, sz)
            if idx >= #blipPool then return end
            local dx = worldPos.X - myPos.X
            local dz = worldPos.Z - myPos.Z
            local rx = (-dx * cosY + dz * sinY) / range
            local ry = (dx * sinY + dz * cosY) / range
            local ux = math.clamp(0.5 + rx * 0.45, 0.04, 0.96)
            local uy = math.clamp(0.5 - ry * 0.45, 0.04, 0.96)
            idx = idx + 1
            local b = blipPool[idx]
            b.BackgroundColor3 = col
            b.Size = UDim2.fromOffset(sz, sz)
            b.Position = UDim2.fromScale(ux, uy)
            b.Visible = true
        end

        for _, plr in ipairs(Players:GetPlayers()) do
            if plr ~= LocalPlayer and plr.Character then
                local p = getModelPos(plr.Character)
                if p then plotPoint(p, Color3.fromRGB(96, 165, 250), 7) end
            end
        end

        for _, mob in ipairs(getAllMobs(range)) do
            if isBossModel(mob) then
                local p = getModelPos(mob)
                if p then plotPoint(p, Color3.fromRGB(251, 146, 60), 8) end
            end
        end

        local decor = Workspace:FindFirstChild("EldforgeAddonsDecor")
        local chests = decor and decor:FindFirstChild("GoblinCoinChests")
        if chests then
            local srvNow = Workspace:GetServerTimeNow()
            for _, ch in ipairs(chests:GetChildren()) do
                if (tonumber(ch:GetAttribute("ChestReadyAt")) or 0) <= srvNow then
                    local p = getModelPos(ch)
                    if p and (p - myPos).Magnitude <= range then
                        plotPoint(p, Color3.fromRGB(74, 222, 128), 5)
                    end
                end
            end
        end

        for i = idx + 1, #blipPool do
            blipPool[i].Visible = false
        end
        task.wait(0.08)
    end)

    -- ========================================================================
    -- 6. STRICT 6-PHASE CLEAN UNLOAD & BASELINE VERIFICATION
    -- ========================================================================
    function ClientCtx.Unload(opts)
        if ClientCtx.Unloaded or ClientCtx.Unloading then return end

        -- Phase 1: Stop all work producers & immediately pass-through global hook dispatchers
        ClientCtx.UnloadMode = (type(opts) == "table" and opts.isReexec == true) and "reexec" or "full"
        ClientCtx.Unloading = true
        ClientCtx.Unloaded = true
        _G.__ClientMoveReportState = nil
        _G.__ClientExtLinksGuardState = nil
        _G.__ClientMouseHitRedirect = nil
        if S.farm then
            S.farm.enabled = false
            S.farm.fastM1 = false
            S.farm.instaKill = false
            S.farm.instaKillVis = false
        end
        if S.quests then
            S.quests.autoStoryQuest = false
            S.quests.autoGuildBoard = false
            S.quests.autoBossBounty = false
        end
        if S.gather then
            S.gather.enabled = false
            S.gather.mineEnabled = false
            S.gather.chopEnabled = false
            S.gather.harvestEnabled = false
        end
        if S.fish then S.fish.enabled = false end
        if S.player then
            S.player.flyEnabled = false
            S.player.wsEnabled = false
            S.player.jhEnabled = false
            S.player.noclip = false
        end
        if S.parry then
            S.parry.enabled = false
            S.parry.recording = false
            S.parry.autoClash = false
            S.parry.autoQte = false
        end
        if S.lockon then S.lockon.enabled = false end
        if S.esp then
            S.esp.enabled = false
            S.esp.radarHud = false
        end
        -- Avoid calling UI toggle:SetValue(false) during teardown; their callbacks can spawn tasks or GC scans mid-unload.
        if type(cancelMove) == "function" then pcall(cancelMove) end
        if type(ClientCtx.clearCombatHold) == "function" then pcall(ClientCtx.clearCombatHold) end
        if type(ClientCtx.stopFlightCleanly) == "function" then pcall(ClientCtx.stopFlightCleanly) end
        if type(ClientCtx.releaseFallExemption) == "function" then pcall(ClientCtx.releaseFallExemption) end
        if ClientCtx.PE and type(ClientCtx.PE.clearHitboxViz) == "function" then
            pcall(ClientCtx.PE.clearHitboxViz)
        end

        -- Phase 2: Lock against any new installs / deferred re-arms
        ClientCtx.InstallLocked = true

        -- Phase 3: Cancel & drain all hub threads and pending tasks (zero backlog flush)
        if type(ClientCtx.bumpTaskTokens) == "function" then
            pcall(ClientCtx.bumpTaskTokens)
        end
        for _, th in ipairs(ClientCtx.Threads or {}) do
            pcall(task.cancel, th)
        end
        table.clear(ClientCtx.Threads)
        if type(ClientCtx.PendingTasks) == "table" then
            for _, th in ipairs(ClientCtx.PendingTasks) do
                pcall(task.cancel, th)
            end
            table.clear(ClientCtx.PendingTasks)
        end

        -- Phase 4: Restore interventions (ownership-checked via Cleanups)
        for _, fn in ipairs(ClientCtx.Cleanups or {}) do
            pcall(fn)
        end
        table.clear(ClientCtx.Cleanups)

        -- Phase 5: Disconnect all listeners, unbind RenderSteps, and unload UI
        for _, conn in ipairs(ClientCtx.Connections or {}) do
            pcall(function() conn:Disconnect() end)
        end
        table.clear(ClientCtx.Connections)
        local ep = tostring(ClientCtx.Epoch or "")
        if RunService and type(RunService.UnbindFromRenderStep) == "function" then
            for _, bindName in ipairs({
                "ClientCombatHold_" .. ep,
                "ClientTargetLock_" .. ep,
                "ClientPlayer_" .. ep,
                "ClientOverlay_" .. ep,
            }) do
                pcall(function() RunService:UnbindFromRenderStep(bindName) end)
            end
        end
        pcall(function()
            local lib = ClientCtx.Library
            if type(lib) == "table" then
                -- Destroy ScreenGui first so UI is never left orphaned if Library:Unload() yields or errors
                if lib.ScreenGui then
                    pcall(function() lib.ScreenGui:Destroy() end)
                end
                if type(lib.Unload) == "function" then
                    if ClientCtx.UnloadMode == "reexec" then
                        -- Detach asynchronously on re-exec so a yielding Library:Unload() cannot stall boot
                        task.spawn(function() pcall(function() lib:Unload() end) end)
                    else
                        pcall(function() lib:Unload() end)
                    end
                end
            end
        end)

        -- Phase 6: Verify baseline & write LastUnloadReport
        local ledger = rawget(_G, "__ClientOwnership")
        local restoredCount, conflictCount, untouchedCount = 0, 0, 0
        local function tally(tbl)
            if type(tbl) ~= "table" then return end
            for _, entry in pairs(tbl) do
                if type(entry) == "table" then
                    if entry.state == "restored" then
                        restoredCount = restoredCount + 1
                    elseif entry.state == "restoreConflict" then
                        conflictCount = conflictCount + 1
                    elseif entry.state == "observedDisabled" or entry.state == "externallyOwned" then
                        untouchedCount = untouchedCount + 1
                    end
                end
            end
        end
        if type(ledger) == "table" then
            tally(ledger.callbacks)
            tally(ledger.upvalues)
            tally(ledger.extLinks)
            tally(ledger.closureHooks)
            if type(ledger.sprint) == "table" then
                if ledger.sprint.state == "restored" then
                    restoredCount = restoredCount + 1
                elseif ledger.sprint.state == "restoreConflict" then
                    conflictCount = conflictCount + 1
                elseif ledger.sprint.state == "observedDisabled" or ledger.sprint.state == "externallyOwned" then
                    untouchedCount = untouchedCount + 1
                end
            end
            if type(ledger.conflicts) == "table" then
                conflictCount = math.max(conflictCount, #ledger.conflicts)
            end
        end
        local remConn = #(ClientCtx.Connections or {})
        local remThreads = #(ClientCtx.Threads or {})
        local remTasks = #(ClientCtx.PendingTasks or {})
        ClientCtx.LastUnloadReport = {
            ok = (conflictCount == 0 and remConn == 0 and remThreads == 0 and remTasks == 0 and ClientCtx.Unloaded == true and ClientCtx.InstallLocked == true),
            epoch = ClientCtx.Epoch,
            at = os.clock(),
            restoredCount = restoredCount,
            conflictCount = conflictCount,
            untouchedCount = untouchedCount,
            remainingConnections = remConn,
            remainingThreads = remThreads,
            remainingPendingTasks = remTasks,
            installLocked = ClientCtx.InstallLocked == true,
        }
        ClientCtx.Unloading = false
    end
end
