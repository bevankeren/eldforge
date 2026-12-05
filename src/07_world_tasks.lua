-- ============================================================================
-- FLUFFY — 07 WORLD TASKS & NAVIGATION
-- ============================================================================
do
    local S              = ClientCtx.S
    local ELD            = ClientCtx.ELD
    local isAliveEpoch   = ClientCtx.isAliveEpoch
    local regConn        = ClientCtx.regConn
    local regTask        = ClientCtx.regTask
    local spawnLoop      = ClientCtx.spawnLoop
    local getChar        = ClientCtx.getChar
    local getHRP         = ClientCtx.getHRP
    local getHum         = ClientCtx.getHum
    local isLocalAlive   = ClientCtx.isLocalAlive
    local getAddonRemote = ClientCtx.getAddonRemote
    local findGroundY    = ClientCtx.findGroundY
    local moveToCFrame   = ClientCtx.moveToCFrame
    local moveToXZ       = ClientCtx.moveToXZ
    local notify         = ClientCtx.notify

    ClientCtx.FishState = {
        catches      = 0,
        lastFishName = "None",
        isWaitingBite= false,
        isReeling    = false,
        status       = "Idle",
    }
    local FS = ClientCtx.FishState
    local function isGuardPaused()
        local c = ClientCtx.Combat
        return c ~= nil and (c.playerGuardPaused == true or c.acAlertPaused == true)
    end

    -- Measured Eldforge stand spots + preferred cast points (Y verified against live Overworld / OceanBodyLayer)
    local WATER_SPOTS = {
        ["Hearthvale Dock"] = { stand = Vector3.new(1938, -78, 35),  cast = Vector3.new(1958, -95, 58) },
        ["Cloud Sea"]       = { stand = Vector3.new(2940, -79, 180), cast = Vector3.new(2972, -95, 180) },
        ["Jade Lake"]       = { stand = Vector3.new(-614, 64, 1083), cast = nil },
    }

    local function findNearestWaterSurface(originPos, maxRadius)
        if not originPos then return nil end

        -- Eldforge water uses CollectionService tag "OceanBodyLayer" (Terrain.BodyLayer + Camera.Waveform1..4.Root)
        local waterList = {}
        if CollectionService and type(CollectionService.GetTagged) == "function" then
            for _, inst in ipairs(CollectionService:GetTagged("OceanBodyLayer")) do
                if inst and inst:IsA("BasePart") then
                    waterList[#waterList + 1] = inst
                end
            end
        end
        if Workspace.Terrain then
            waterList[#waterList + 1] = Workspace.Terrain
        end

        local rpWater = RaycastParams.new()
        rpWater.FilterType = Enum.RaycastFilterType.Include
        rpWater.FilterDescendantsInstances = waterList
        rpWater.IgnoreWater = false
        rpWater.RespectCanCollide = false

        local rpSolid = RaycastParams.new()
        rpSolid.FilterType = Enum.RaycastFilterType.Exclude
        rpSolid.RespectCanCollide = true
        rpSolid.IgnoreWater = true
        local char = getChar()
        rpSolid.FilterDescendantsInstances = char and { char } or {}

        local limit = math.min(maxRadius or 42, 42)
        for _, r in ipairs({ 16, 24, 32, 38, 12 }) do
            if r <= limit then
                for a = 0, 11 do
                    local ang = a * (math.pi / 6)
                    local testX = originPos.X + math.cos(ang) * r
                    local testZ = originPos.Z + math.sin(ang) * r
                    local topY = originPos.Y + 25
                    local wHit = Workspace:Raycast(Vector3.new(testX, topY, testZ), Vector3.new(0, -180, 0), rpWater)
                    if wHit then
                        local isWater = (wHit.Instance ~= Workspace.Terrain) or (wHit.Material == Enum.Material.Water)
                        if isWater then
                            -- Reject points covered by dry solid land above the water surface
                            local sHit = Workspace:Raycast(Vector3.new(testX, topY, testZ), Vector3.new(0, -180, 0), rpSolid)
                            if (not sHit) or (sHit.Position.Y <= wHit.Position.Y + 0.5) then
                                return wHit.Position
                            end
                        end
                    end
                end
            end
        end
        return nil
    end

    -- Track seen reel tokens (bounded) so QteKit + FishingEvent listener never double-invoke
    local seenTokens = {}
    local seenTokenCount = 0
    local castSeq = 0
    local fishEv = getAddonRemote("FishingEvent")
    if fishEv and fishEv:IsA("RemoteEvent") then
        regConn(fishEv.OnClientEvent:Connect(function(kind, payload)
            if not isAliveEpoch() then return end
            if kind == "Catch" and type(payload) == "table" and payload.Owner == LocalPlayer then
                FS.isReeling = false
                FS.isWaitingBite = false
                FS.catches = FS.catches + 1
                FS.lastFishName = tostring(payload.Name or payload.Id or payload.Kind or "Catch")
                FS.status = "Caught " .. FS.lastFishName
                return
            end
            if kind == "Reel" and type(payload) == "table" and payload.Token then
                castSeq = castSeq + 1
                FS.isWaitingBite = false
                if S.fish.enabled and S.fish.autoReel and not isGuardPaused() and not seenTokens[payload.Token] then
                    if seenTokenCount >= 200 then
                        table.clear(seenTokens)
                        seenTokenCount = 0
                    end
                    seenTokens[payload.Token] = true
                    seenTokenCount = seenTokenCount + 1
                    FS.isReeling = true
                    FS.status = "Reeling..."
                    local fishFn = getAddonRemote("Fishing")
                    if fishFn and fishFn:IsA("RemoteFunction") then
                        local th = task.spawn(function()
                            -- Wait briefly for RojoClient.Fishing + our QteKit.Run hook to claim the reel natively
                            task.wait(0.35)
                            if not isAliveEpoch() or not S.fish.enabled or isGuardPaused() then
                                FS.isReeling = false
                                FS.status = isGuardPaused() and "Paused" or "Idle"
                                return
                            end
                            -- If QteKit.Run hook is actively solving (including Rare/Epic/Legendary Shake), let it finish cleanly!
                            if FS._qteActive or (FS._qteHandledAt and (os.clock() - FS._qteHandledAt) < 2.5) then
                                local waitUntil = os.clock() + 8.0
                                while isAliveEpoch() and FS._qteActive and os.clock() < waitUntil do
                                    task.wait(0.15)
                                end
                                task.wait(0.55)
                                FS.isReeling = false
                                return
                            end
                            -- Fallback only if QteKit.Run wasn't hooked: pace by rarity Count + Shake before invoking Reel
                            local cnt = tonumber(payload.Count) or 3
                            local pace = cnt * 0.26 + (payload.Shake and 0.65 or 0)
                            task.wait(math.clamp(pace, 0.35, 3.0))
                            if not isAliveEpoch() or not S.fish.enabled or isGuardPaused() then
                                FS.isReeling = false
                                return
                            end
                            local ok, res = pcall(function() return fishFn:InvokeServer("Reel", payload.Token, true) end)
                            FS.isReeling = false
                            if not isAliveEpoch() then return end
                            if ok and type(res) == "table" and res.Caught then
                                FS.catches = FS.catches + 1
                                FS.lastFishName = tostring(res.Name or res.Kind or "Catch")
                                FS.status = "Caught " .. FS.lastFishName
                            else
                                FS.status = "Idle"
                            end
                        end)
                        if type(regTask) == "function" then regTask(th) end
                    end
                end
            end
        end))
    end

    spawnLoop("AutoFish", function()
        if not S.fish.enabled or isGuardPaused() then
            if FS.isWaitingBite or FS.isReeling then
                castSeq = castSeq + 1
                FS.isWaitingBite = false
                FS.isReeling = false
                if ClientCtx.TaskTokens and type(ClientCtx.bumpTaskTokens) == "function" then
                    ClientCtx.bumpTaskTokens("fishCast")
                end
            end
            FS.status = (S.fish.enabled and isGuardPaused()) and "Paused" or "Idle"
            task.wait(0.35)
            return
        end
        if not isLocalAlive() then task.wait(0.3); return end
        if FS.isReeling then task.wait(0.2); return end

        local fishFn = getAddonRemote("Fishing")
        if not fishFn or not fishFn:IsA("RemoteFunction") then
            FS.status = "No Fishing remote"
            task.wait(1)
            return
        end

        local hrp = getHRP()
        local char = getChar()
        local hum = getHum(char)
        if not hrp or not hum then task.wait(0.2); return end

        -- Ensure weapon tool isn't blocking rod toggle
        if S.fish.autoEquipRod and LocalPlayer:GetAttribute("RodOutK0212i") ~= true then
            if char:FindFirstChildOfClass("Tool") then
                pcall(hum.UnequipTools, hum)
                task.wait(0.15)
            end
            pcall(function() fishFn:InvokeServer("Rod", true) end)
            task.wait(0.25)
        end

        if S.fish.autoCast and not FS.isWaitingBite then
            local spotKey = S.fish.locationMode
            local chosenSpot = WATER_SPOTS[spotKey]
            local waterPos = nil

            -- If user picked a specific spot (e.g. Cloud Sea / Hearthvale Dock / Jade Lake), travel there first
            if chosenSpot and (hrp.Position - chosenSpot.stand).Magnitude > 35 then
                FS.status = "Traveling to " .. tostring(spotKey) .. "..."
                moveToCFrame(CFrame.new(chosenSpot.stand), not S.ui.safeGlide, function()
                    return S.fish.enabled and not isGuardPaused()
                end)
                if not isAliveEpoch() or not S.fish.enabled or isGuardPaused() then return end
                task.wait(0.25)
                hrp = getHRP()
                if not hrp then return end
            end

            if chosenSpot and chosenSpot.cast and (hrp.Position - chosenSpot.stand).Magnitude <= 35 then
                waterPos = chosenSpot.cast
            else
                waterPos = findNearestWaterSurface(hrp.Position, 42)
                if not waterPos then
                    local fallback = WATER_SPOTS["Hearthvale Dock"]
                    FS.status = "Traveling to Hearthvale Dock..."
                    moveToCFrame(CFrame.new(fallback.stand), not S.ui.safeGlide, function()
                        return S.fish.enabled and not isGuardPaused()
                    end)
                    if not isAliveEpoch() or not S.fish.enabled or isGuardPaused() then return end
                    task.wait(0.25)
                    hrp = getHRP()
                    waterPos = fallback.cast or (hrp and findNearestWaterSurface(hrp.Position, 42))
                end
            end

            if waterPos then
                -- Face water & cast
                hrp = getHRP()
                if hrp then
                    local lookFlat = Vector3.new(waterPos.X, hrp.Position.Y, waterPos.Z)
                    if (lookFlat - hrp.Position).Magnitude > 1 then
                        hrp.CFrame = CFrame.lookAt(hrp.Position, lookFlat)
                    end
                end
                local okC, resC = pcall(function() return fishFn:InvokeServer("Cast", waterPos) end)
                if okC and type(resC) == "table" and resC.Ok then
                    castSeq = castSeq + 1
                    local myCast = castSeq
                    local castTok = ClientCtx.TaskTokens and ClientCtx.TaskTokens.fishCast or 0
                    FS.isWaitingBite = true
                    FS.status = "Waiting for bite..."
                    -- Safety timeout reset if bite packet missed (BiteWait is 16-24s + 3s ApproachTime = 27s)
                    local delayHandle = task.delay(35, function()
                        local curTok = ClientCtx.TaskTokens and ClientCtx.TaskTokens.fishCast or 0
                        if isAliveEpoch() and curTok == castTok and castSeq == myCast and FS.isWaitingBite then
                            FS.isWaitingBite = false
                        end
                    end)
                    if type(regTask) == "function" then regTask(delayHandle) end
                else
                    FS.status = (type(resC) == "table" and resC.Error) and tostring(resC.Error) or "Cast retry..."
                end
            else
                FS.status = "No water nearby"
            end
        end

        task.wait(0.6)
    end)

    -- ========================================================================
    -- WORLD NAVIGATION / TELEPORTS API (Zones, Landmarks, Services, Bosses, NPCs)
    -- ========================================================================
    function ClientCtx.teleportToPlace(name)
        for _, z in ipairs(ELD.ZONES) do
            if z.name == name or z.display == name then
                moveToXZ(z.center.X, z.center.Z, not S.ui.safeGlide)
                notify("Teleport", "Arrived at " .. z.name .. ".", 2.5)
                return true
            end
        end
        for _, p in ipairs(ELD.PLACES) do
            if p.name == name then
                moveToXZ(p.x, p.z, not S.ui.safeGlide)
                notify("Teleport", "Arrived at " .. p.name .. ".", 2.5)
                return true
            end
        end
        for _, sv in ipairs(ELD.SERVICES) do
            if sv.name == name then
                moveToXZ(sv.x, sv.z, not S.ui.safeGlide)
                notify("Teleport", "Arrived at " .. sv.name .. ".", 2.5)
                return true
            end
        end
        for _, b in ipairs(ELD.BOSSES) do
            if b.name == name or b.id == name then
                moveToXZ(b.x, b.z, not S.ui.safeGlide)
                notify("Teleport", "Arrived at " .. b.name .. " (Boss).", 2.5)
                return true
            end
        end
        return false
    end

    function ClientCtx.getNPCList()
        local out = {}
        local inter = Workspace:FindFirstChild("Interactive")
        local npcs = inter and inter:FindFirstChild("NPCs")
        if npcs then
            for _, npc in ipairs(npcs:GetChildren()) do
                table.insert(out, npc.Name)
            end
            table.sort(out)
        end
        return out
    end

    function ClientCtx.teleportToNPC(npcName)
        local inter = Workspace:FindFirstChild("Interactive")
        local npcs = inter and inter:FindFirstChild("NPCs")
        local npc = npcs and npcs:FindFirstChild(npcName)
        if npc then
            local ok, pv = pcall(function() return npc:GetPivot() end)
            if ok and pv then
                moveToCFrame(pv * CFrame.new(0, 0, -4.5), not S.ui.safeGlide)
                notify("NPC Teleport", "Arrived at " .. npcName .. ".", 2.5)
                return true
            end
        end
        notify("NPC Teleport", "NPC not found nearby: " .. tostring(npcName) .. ".", 3)
        return false
    end
end
