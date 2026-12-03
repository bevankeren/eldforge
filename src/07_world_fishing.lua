-- ============================================================================
-- BEVERLY HUB: ELDFORGE — 07 AUTO FISHING & WORLD TELEPORTS
-- ============================================================================
do
    local S              = EldforgeHub.S
    local ELD            = EldforgeHub.ELD
    local isAliveEpoch   = EldforgeHub.isAliveEpoch
    local regConn        = EldforgeHub.regConn
    local spawnLoop      = EldforgeHub.spawnLoop
    local getChar        = EldforgeHub.getChar
    local getHRP         = EldforgeHub.getHRP
    local getHum         = EldforgeHub.getHum
    local isLocalAlive   = EldforgeHub.isLocalAlive
    local getAddonRemote = EldforgeHub.getAddonRemote
    local findGroundY    = EldforgeHub.findGroundY
    local moveToCFrame   = EldforgeHub.moveToCFrame
    local moveToXZ       = EldforgeHub.moveToXZ
    local notify         = EldforgeHub.notify

    EldforgeHub.FishState = {
        catches      = 0,
        lastFishName = "None",
        isWaitingBite= false,
        status       = "Idle",
    }
    local FS = EldforgeHub.FishState

    local WATER_SPOTS = {
        ["Hearthvale Dock"] = Vector3.new(1948, 12, 34),
        ["Jade Lake"]       = Vector3.new(-575, 42, 930),
    }

    local function findNearestWaterSurface(originPos, maxRadius)
        if not originPos then return nil end
        local rp = RaycastParams.new()
        rp.FilterType = Enum.RaycastFilterType.Include
        rp.FilterDescendantsInstances = { Workspace.Terrain }
        rp.IgnoreWater = false

        local step = 8
        for r = 8, (maxRadius or 64), step do
            for a = 0, 7 do
                local ang = a * (math.pi / 4)
                local testXZ = originPos + Vector3.new(math.cos(ang) * r, 35, math.sin(ang) * r)
                local res = Workspace:Raycast(testXZ, Vector3.new(0, -120, 0), rp)
                if res and res.Material == Enum.Material.Water then
                    return res.Position
                end
            end
        end
        return nil
    end

    -- Track seen reel tokens so QteKit + FishingEvent listener never double-invoke
    local seenTokens = {}
    local fishEv = getAddonRemote("FishingEvent")
    if fishEv and fishEv:IsA("RemoteEvent") then
        regConn(fishEv.OnClientEvent:Connect(function(kind, payload)
            if not isAliveEpoch() then return end
            if kind == "Reel" and type(payload) == "table" and payload.Token then
                FS.isWaitingBite = false
                if S.fish.enabled and S.fish.autoReel and not seenTokens[payload.Token] then
                    seenTokens[payload.Token] = true
                    FS.status = "Reeling..."
                    local fishFn = getAddonRemote("Fishing")
                    if fishFn and fishFn:IsA("RemoteFunction") then
                        task.spawn(function()
                            task.wait(0.18)
                            local ok, res = pcall(function() return fishFn:InvokeServer("Reel", payload.Token, true) end)
                            if ok and type(res) == "table" and res.Caught then
                                FS.catches = FS.catches + 1
                                FS.lastFishName = tostring(res.Name or res.Kind or "Catch")
                                FS.status = "Caught " .. FS.lastFishName
                            else
                                FS.status = "Idle"
                            end
                        end)
                    end
                end
            end
        end))
    end

    spawnLoop("AutoFish", function()
        if not S.fish.enabled then
            FS.isWaitingBite = false
            FS.status = "Idle"
            task.wait(0.35)
            return
        end
        if not isLocalAlive() then task.wait(0.3); return end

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
            local waterPos = findNearestWaterSurface(hrp.Position, 64)
            if not waterPos then
                local spotKey = S.fish.locationMode
                local targetSpot = WATER_SPOTS[spotKey] or WATER_SPOTS["Hearthvale Dock"]
                FS.status = "Traveling to water..."
                moveToCFrame(CFrame.new(targetSpot + Vector3.new(0, 4, 0)), not S.ui.safeGlide)
                task.wait(0.25)
                waterPos = findNearestWaterSurface(getHRP() and getHRP().Position or targetSpot, 64)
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
                    FS.isWaitingBite = true
                    FS.status = "Waiting for bite..."
                    -- Safety timeout reset if bite packet missed
                    task.delay(14, function()
                        if isAliveEpoch() and FS.isWaitingBite then
                            FS.isWaitingBite = false
                        end
                    end)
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
    function EldforgeHub.teleportToPlace(name)
        for _, z in ipairs(ELD.ZONES) do
            if z.name == name or z.display == name then
                moveToXZ(z.center.X, z.center.Z, not S.ui.safeGlide)
                notify("Teleport", "Arrived at Zone: " .. z.name, 2.5)
                return true
            end
        end
        for _, p in ipairs(ELD.PLACES) do
            if p.name == name then
                moveToXZ(p.x, p.z, not S.ui.safeGlide)
                notify("Teleport", "Arrived at " .. p.name, 2.5)
                return true
            end
        end
        for _, sv in ipairs(ELD.SERVICES) do
            if sv.name == name then
                moveToXZ(sv.x, sv.z, not S.ui.safeGlide)
                notify("Teleport", "Arrived at " .. sv.name, 2.5)
                return true
            end
        end
        for _, b in ipairs(ELD.BOSSES) do
            if b.name == name or b.id == name then
                moveToXZ(b.x, b.z, not S.ui.safeGlide)
                notify("Teleport", "Arrived at Boss: " .. b.name, 2.5)
                return true
            end
        end
        return false
    end

    function EldforgeHub.getNPCList()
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

    function EldforgeHub.teleportToNPC(npcName)
        local inter = Workspace:FindFirstChild("Interactive")
        local npcs = inter and inter:FindFirstChild("NPCs")
        local npc = npcs and npcs:FindFirstChild(npcName)
        if npc then
            local ok, pv = pcall(function() return npc:GetPivot() end)
            if ok and pv then
                moveToCFrame(pv * CFrame.new(0, 0, -4.5), not S.ui.safeGlide)
                notify("NPC Teleport", "Moved to " .. npcName, 2.5)
                return true
            end
        end
        notify("NPC Teleport", "NPC not streamed/found: " .. tostring(npcName), 3)
        return false
    end
end
