-- ============================================================================
-- FLUFFY — 06 TASK RUNNER, BOARDS & GATHERING
-- ============================================================================
do (function()
    local S                  = ClientCtx.S
    local ELD                = ClientCtx.ELD
    local isAliveEpoch       = ClientCtx.isAliveEpoch
    local regConn            = ClientCtx.regConn
    local spawnLoop          = ClientCtx.spawnLoop
    local getChar            = ClientCtx.getChar
    local getHRP             = ClientCtx.getHRP
    local getModelPos        = ClientCtx.getModelPos
    local isMobAlive         = ClientCtx.isMobAlive
    local getMobDisplayName  = ClientCtx.getMobDisplayName
    local matchesMobType     = ClientCtx.matchesMobType
    local getAllMobs          = ClientCtx.getAllMobs
    local isLocalAlive       = ClientCtx.isLocalAlive
    local getAddonRemote     = ClientCtx.getAddonRemote
    local getPlayerDataFolder= ClientCtx.getPlayerDataFolder
    local getStatVal         = ClientCtx.getStatVal
    local findGroundY        = ClientCtx.findGroundY
    local moveToCFrame       = ClientCtx.moveToCFrame
    local triggerPrompt      = ClientCtx.triggerPrompt
    local notify             = ClientCtx.notify

    ClientCtx.QuestsState = {
        guildRank       = "?",
        guildDone       = 0,
        guildTotal      = 0,
        activeHuntText  = "None",
        bountyText      = "None",
        tutorialStep    = "?",
        registered      = false,
        storyQuestName  = "Idle",
        storyObjText    = "None",
        storyDoneCount  = 0,
        storyTotalCount = 27,
        chestsLooted    = 0,
        nodesGathered   = 0,
        gatherStatus    = "Idle",
    }
    local QS = ClientCtx.QuestsState
    local function isGuardPaused()
        local c = ClientCtx.Combat
        return c ~= nil and (c.playerGuardPaused == true or c.acAlertPaused == true or (c.movement and c.movement.blocked == true))
    end

    -- Known item drop / resource / craft sources for HaveItem quest objectives
    local ITEM_SOURCE_MAP = {
        slime_gel         = { kind = "Mob",  target = "Slime" },
        raccoon_tail      = { kind = "Mob",  target = "Raccoon" },
        wolf_fang         = { kind = "Mob",  target = "Wolf" },
        goblin_ear        = { kind = "Mob",  target = "Goblin Warrior" },
        boar_hide         = { kind = "Mob",  target = "Boar" },
        bear_pelt         = { kind = "Mob",  target = "Bear" },
        mosquito_needle   = { kind = "Mob",  target = "Mosquito" },
        mantis_blade      = { kind = "Mob",  target = "Mantis" },
        elite_silk        = { kind = "Mob",  target = "Elite Spider" },
        pine_log          = { kind = "Tree", target = "pine" },
        herb_moss         = { kind = "Herb", target = "Herb_moss" },
        herb_vitalcap     = { kind = "Herb", target = "Herb_vitalcap" },
        herb_pineroot     = { kind = "Herb", target = "Herb_pineroot" },
        herb_glowcap      = { kind = "Herb", target = "Herb_glowcap" },
        herb_cotton       = { kind = "Herb", target = "Herb_cotton" },
        herb_emberthorn   = { kind = "Herb", target = "Herb_emberthorn" },
        herb_honeycomb    = { kind = "Herb", target = "Herb_honeycomb" },
        potion_heal_minor = { kind = "Brew", target = "potion_heal_minor" },
        potion_antidote   = { kind = "Brew", target = "potion_antidote" },
        potion_stamina    = { kind = "Brew", target = "potion_stamina" },
        potion_heal       = { kind = "Brew", target = "potion_heal" },
    }

    -- Zone / NPC coordinate fallback table if NPC isn't streamed yet
    local NPC_ZONE_FALLBACK = {
        ["Bram the Guildmaster"]    = Vector3.new(1656.5, -35.9, 374.6),
        ["Old Corvin"]              = Vector3.new(1790.5, -78.3, 217.1),
        ["Fern Mossgrove"]          = Vector3.new(1810.4, -72.6, 114.0),
        ["Captain Halvard"]         = Vector3.new(1670.1, -36.1, 319.9),
        ["Tobin the Stable Master"] = Vector3.new(2147.5, -80.3, 77.9),
        ["Nils Netmender"]          = Vector3.new(1938.2, -75.7, 41.8),
        ["Greta Ashford"]           = Vector3.new(1696.7, -18.8, 343.5),
        ["Joren Thorne"]            = Vector3.new(1695.1, -18.0, 404.4),
        ["Farmer Hollis"]           = Vector3.new(1997.0, -80.5, 156.0),
        ["Dorn Stonebeard"]         = Vector3.new(1769.7, -78.1, 189.9),
        ["Bjorn Timberfell"]        = Vector3.new(1721.5, -76.9, 95.4),
        ["Scout Wren"]              = Vector3.new(1313.3, -85.6, -358.0),
        ["Hunter Kael"]             = Vector3.new(1316.9, 37.0, 567.4),
        ["Rook the Trapper"]        = Vector3.new(1310.9, 36.3, 555.7),
        ["Hayato the Ronin"]        = Vector3.new(1377.0, -12.0, 330.0),
        ["Foreman Gritt"]           = Vector3.new(33.0, 55.5, 1562.0),
        ["Corran Vale"]             = Vector3.new(-1463.3, 744.9, -208.5),
        ["Mother Hesper"]           = Vector3.new(-822.3, 90.7, 104.0),
        ["Gravekeeper Mott"]        = Vector3.new(-1158.0, 78.2, -1676.0),
    }

    local MOB_ZONE_FALLBACK = {
        slime           = "Hearthvale",
        raccoon         = "Hearthvale",
        calf            = "Hearthvale",
        ["big gloop"]   = "Hearthvale",
        goblin          = "GoblinWarrens",
        boar            = "Fangwood",
        wolf            = "Fangwood",
        bear            = "Fangwood",
        tiger           = "Fangwood",
        buffalo         = "Fangwood",
        deer            = "Fangwood",
        mossback        = "Fangwood",
        ["mutant bear"] = "Fangwood",
        greyhowl        = "Fangwood",
        werebear        = "Fangwood",
        scorpion        = "Viperstone",
        centipede       = "Viperstone",
        dragon          = "Viperstone",
        mosquito        = "Gloomfen",
        mantis          = "Gloomfen",
        lizard          = "Gloomfen",
        toad            = "Gloomfen",
        ape             = "Gloomfen",
        ["king kong"]   = "Gloomfen",
        ["marsh croc"]  = "Gloomfen",
        bloodmother     = "Gloomfen",
        golem           = "Gloomfen",
        snake           = "HydraLair",
        hydra           = "HydraLair",
        spider          = "Bonegrave",
        skeleton        = "Bonegrave",
    }

    -- Cache RojoShared.SideQuestData & ProfessionData cleanly
    local _sqData, _profData = nil, nil
    local function getSideQuestData()
        if _sqData ~= nil then return _sqData end
        local rs = ReplicatedStorage:FindFirstChild("RojoShared")
        local m = rs and rs:FindFirstChild("SideQuestData")
        if m then
            local ok, tbl = pcall(require, m)
            _sqData = (ok and type(tbl) == "table") and tbl or false
        else
            _sqData = false
        end
        return _sqData
    end

    local function getProfessionData()
        if _profData ~= nil then return _profData end
        local rs = ReplicatedStorage:FindFirstChild("RojoShared")
        local m = rs and rs:FindFirstChild("ProfessionData")
        if m then
            local ok, tbl = pcall(require, m)
            _profData = (ok and type(tbl) == "table") and tbl or false
        else
            _profData = false
        end
        return _profData
    end

    function ClientCtx.getStoryQuestOptions()
        local out = {}
        local sqd = getSideQuestData()
        if type(sqd) == "table" and type(sqd.Order) == "table" and type(sqd.Quests) == "table" then
            QS.storyTotalCount = #sqd.Order
            for i, qid in ipairs(sqd.Order) do
                local q = sqd.Quests[qid]
                if q then
                    table.insert(out, ("%02d. [Lv.%d] %s (%s)"):format(i, tonumber(q.MinLevel) or 1, tostring(q.Name or qid), tostring(qid)))
                end
            end
        end
        return out
    end

    -- SideQuests.OnClientEvent marker + active-step cache
    local activeNpcMarkers = {}
    local activeQuestStepMap = {}
    local markersVersion = 0
    local lastMarkersPoll = 0
    do
        local sqEv = getAddonRemote("SideQuests")
        if sqEv and sqEv:IsA("RemoteEvent") then
            regConn(sqEv.OnClientEvent:Connect(function(kind, payload, stepMap)
                if not isAliveEpoch() then return end
                if kind == "Markers" and type(payload) == "table" then
                    activeNpcMarkers = payload
                    if type(stepMap) == "table" then
                        activeQuestStepMap = stepMap
                    end
                    markersVersion = markersVersion + 1
                elseif kind == "QuestDone" then
                    QS.storyObjText = "Quest Completed!"
                    lastMarkersPoll = 0
                end
            end))
        end
    end

    local function refreshSideQuestMarkers(forceWait)
        local sqFn = getAddonRemote("SideQuestsFn")
        if not sqFn or not sqFn:IsA("RemoteFunction") then return false end
        local prevVer = markersVersion
        lastMarkersPoll = os.clock()
        local ok = pcall(function() return sqFn:InvokeServer("Markers") end)
        if not ok then return false end
        if forceWait then
            local t0 = os.clock()
            while isAliveEpoch() and markersVersion == prevVer and (os.clock() - t0) < 0.65 do
                task.wait(0.05)
            end
        end
        return true
    end

    local function findPromptIn(inst, preferredName)
        if not inst then return nil end
        if inst:IsA("ProximityPrompt") then return inst end
        if preferredName then
            local exact = inst:FindFirstChild(preferredName, true)
            if exact and exact:IsA("ProximityPrompt") then return exact end
        end
        return inst:FindFirstChildWhichIsA("ProximityPrompt", true)
    end

    local function dismissSideQuestModal()
        local pg = LocalPlayer and LocalPlayer:FindFirstChild("PlayerGui")
        local sqGui = pg and pg:FindFirstChild("SideQuests")
        if sqGui then
            for _, ch in ipairs(sqGui:GetChildren()) do
                if ch:IsA("Frame") and ch.Visible and ch.Name ~= "GloopStir" then
                    ch.Visible = false
                end
            end
        end
    end

    local function getLiveNpc(npcName)
        local inter = Workspace:FindFirstChild("Interactive")
        local npcs = inter and inter:FindFirstChild("NPCs")
        local npc = npcs and npcs:FindFirstChild(npcName)
        if npc then
            local ok, pv = pcall(function() return npc:GetPivot() end)
            if ok and pv then return npc, pv end
        end
        return nil, nil
    end

    local function computeGroundedNpcApproach(pv)
        local npcPos = pv.Position
        local frontPos = (pv * CFrame.new(0, 0, -4.0)).Position
        local gy = findGroundY(frontPos.X, frontPos.Z, npcPos.Y + 8)
        if math.abs(gy - npcPos.Y) > 10 then
            gy = npcPos.Y + 0.5
        end
        local standPos = Vector3.new(frontPos.X, gy, frontPos.Z)
        local lookPos = Vector3.new(npcPos.X, gy, npcPos.Z)
        if (lookPos - standPos).Magnitude < 0.2 then
            return CFrame.new(standPos)
        end
        return CFrame.lookAt(standPos, lookPos)
    end

    -- Move reliably within SideQuest / Dialogue interaction range
    local function travelToNPC(npcName, maxDist)
        if type(ClientCtx.clearCombatHold) == "function" then
            ClientCtx.clearCombatHold()
        end
        local limit = tonumber(maxDist) or 12.0
        local npc, pv = getLiveNpc(npcName)
        local targetPos = pv and pv.Position or NPC_ZONE_FALLBACK[npcName]
        if not targetPos then return false, nil end

        local approachCF = pv and computeGroundedNpcApproach(pv) or CFrame.new(targetPos.X, findGroundY(targetPos.X, targetPos.Z, targetPos.Y + 12), targetPos.Z)
        moveToCFrame(approachCF, not S.ui.safeGlide)
        task.wait(0.15)

        -- Re-check after streaming in; finish close approach if still outside server Talk radius
        npc, pv = getLiveNpc(npcName)
        local hrp = getHRP()
        if pv and hrp and (hrp.Position - pv.Position).Magnitude > math.min(limit - 1.0, 10.0) then
            moveToCFrame(computeGroundedNpcApproach(pv), not S.ui.safeGlide)
            task.wait(0.12)
            hrp = getHRP()
        end
        local finalRef = pv and pv.Position or targetPos
        local arrived = hrp ~= nil and (hrp.Position - finalRef).Magnitude <= limit
        return arrived, npc
    end

    -- ========================================================================
    -- AUTO GUILD BOARD & BOSS BOUNTY
    -- ========================================================================
    local lastGuildPoll = 0
    local lastBountyPoll = 0

    local function formatHuntOption(h)
        local id = tostring(h.Id or "")
        local mob = tostring(h.Mob or h.Target or id)
        local lv = tonumber(h.Level)
        local tag = h.Boss and ("Boss Lv." .. tostring(lv or "?")) or ("Lv." .. tostring(lv or "?"))
        return ("%s · %s (%s)"):format(id, mob, tag)
    end

    local function buildHuntOptionsFromList(hunts)
        local opts = { "Auto (Easiest)" }
        local seen = { ["Auto (Easiest)"] = true }
        for _, h in ipairs(type(hunts) == "table" and hunts or {}) do
            if type(h) == "table" and h.Id and h.Status ~= "locked" and h.Status ~= "soon" and h.Available ~= false then
                local label = formatHuntOption(h)
                if not seen[label] then
                    seen[label] = true
                    table.insert(opts, label)
                end
            end
        end
        return opts
    end

    function ClientCtx.getGuildHuntOptions()
        local gbFn = getAddonRemote("GuildBoardFn")
        if gbFn and gbFn:IsA("RemoteFunction") then
            local ok, st = pcall(function() return gbFn:InvokeServer("State") end)
            if ok and type(st) == "table" and type(st.Hunts) == "table" then
                return buildHuntOptionsFromList(st.Hunts)
            end
        end
        local rs = ReplicatedStorage:FindFirstChild("RojoShared")
        local gbdMod = rs and rs:FindFirstChild("GuildBoardData")
        if gbdMod then
            local ok, gbd = pcall(require, gbdMod)
            if ok and type(gbd) == "table" and type(gbd.Hunts) == "table" then
                local rank = tostring(LocalPlayer:GetAttribute("GuildRank") or "F")
                return buildHuntOptionsFromList(gbd.Hunts[rank] or {})
            end
        end
        return { "Auto (Easiest)" }
    end

    local lastHuntOptsSig = ""
    local function pollGuildBoard(forceAccept)
        local gbFn = getAddonRemote("GuildBoardFn")
        if not gbFn or not gbFn:IsA("RemoteFunction") then return nil end

        local ok, st = pcall(function() return gbFn:InvokeServer("State") end)
        if not ok or type(st) ~= "table" then return nil end

        QS.guildRank  = tostring(st.Rank or "?")
        QS.guildDone  = tonumber(st.Done) or 0
        QS.guildTotal = tonumber(st.Total) or 0

        local hunts = type(st.Hunts) == "table" and st.Hunts or {}
        if type(ClientCtx.onGuildHuntOptions) == "function" then
            local opts = buildHuntOptionsFromList(hunts)
            local sig = table.concat(opts, "|")
            if sig ~= lastHuntOptsSig then
                lastHuntOptsSig = sig
                pcall(ClientCtx.onGuildHuntOptions, opts)
            end
        end

        if type(st.Promo) == "table" then
            if st.Promo.Status == "active" then
                local pm = tostring(st.Promo.Mob or "")
                ClientCtx.Combat.activeHuntMob = pm
                QS.activeHuntText = "PROMO: " .. pm
                return pm, st
            elseif st.Promo.Status == "ready" and (S.quests.autoAcceptPromo or forceAccept) then
                local okP, resP = pcall(function() return gbFn:InvokeServer("AcceptPromo") end)
                if okP and resP then
                    notify("Guild Board", "Accepted Promotion Trial: " .. tostring(st.Promo.Mob), 4)
                    ClientCtx.Combat.activeHuntMob = tostring(st.Promo.Mob or "")
                    QS.activeHuntText = "PROMO: " .. tostring(st.Promo.Mob or "")
                    return tostring(st.Promo.Mob or ""), st
                end
            end
        end

        for _, h in ipairs(hunts) do
            if type(h) == "table" and h.Status == "active" then
                local hm = tostring(h.Mob or h.Target or "")
                ClientCtx.Combat.activeHuntMob = hm
                QS.activeHuntText = ("%s (%d/%d)"):format(hm, tonumber(h.Progress) or 0, tonumber(h.Count) or 1)
                return hm, st
            end
        end

        ClientCtx.Combat.activeHuntMob = nil
        QS.activeHuntText = "Idle"

        local eligible = {}
        for _, h in ipairs(hunts) do
            if type(h) == "table"
                and h.Available ~= false
                and (h.Status == "open" or h.Status == "available" or h.Status == "ready" or h.Status == nil)
                and h.Status ~= "done" and h.Status ~= "locked" and h.Status ~= "soon" then
                table.insert(eligible, h)
            end
        end

        local bestHunt = nil
        local wanted = tostring(S.quests.preferHuntTarget or "Auto (Easiest)")
        if wanted ~= "" and wanted ~= "Auto (Easiest)" then
            local wantedId = wanted:match("^(.-)%s*·") or wanted
            for _, h in ipairs(eligible) do
                if tostring(h.Id or "") == wantedId or tostring(h.Mob or "") == wanted or tostring(h.Mob or "") == wantedId then
                    bestHunt = h
                    break
                end
            end
        end

        if not bestHunt then
            local pref = S.quests.preferHuntType
            local bestScore = math.huge
            for _, h in ipairs(eligible) do
                local allow = true
                if pref == "Non-Boss Only" and h.Boss then allow = false end
                if pref == "Boss Only" and not h.Boss then allow = false end
                if allow then
                    local score = (h.Boss and 10000 or 0) + (tonumber(h.Level) or 99) * 100 + (tonumber(h.Count) or 10)
                    if score < bestScore then
                        bestScore = score
                        bestHunt = h
                    end
                end
            end
        end

        if bestHunt and bestHunt.Id then
            local okA = pcall(function() return gbFn:InvokeServer("Accept", bestHunt.Id) end)
            if okA then
                local hm = tostring(bestHunt.Mob or bestHunt.Id)
                ClientCtx.Combat.activeHuntMob = hm
                QS.activeHuntText = "Accepted: " .. hm
                notify("Guild Board", "Accepted Hunt: " .. hm, 3)
                return hm, st
            end
        end
        return nil, st
    end

    local function pollBossBounty()
        local bbFn = getAddonRemote("BossBountyFn")
        if not bbFn or not bbFn:IsA("RemoteFunction") then return end

        local ok, st = pcall(function() return bbFn:InvokeServer("State") end)
        if not ok or type(st) ~= "table" then return end

        if st.state == "claim" then
            pcall(function() return bbFn:InvokeServer("Claim") end)
            notify("Boss Bounty", "Claimed Boss Bounty reward!", 4)
            ClientCtx.Combat.activeBountyMob = nil
            QS.bountyText = "Claimed"
        elseif st.state == "offer" then
            local okA, res = pcall(function() return bbFn:InvokeServer("Accept") end)
            if okA and type(res) == "table" then
                local mob = tostring(res.mob or res.boss or st.mob or "")
                ClientCtx.Combat.activeBountyMob = (mob ~= "") and mob or nil
                QS.bountyText = "Accepted: " .. (mob ~= "" and mob or "Bounty")
                notify("Boss Bounty", "Accepted Boss Bounty: " .. tostring(mob), 3.5)
            end
        elseif st.state == "active" then
            local mob = tostring(st.mob or st.boss or "")
            ClientCtx.Combat.activeBountyMob = (mob ~= "") and mob or nil
            QS.bountyText = mob ~= "" and ("Active: " .. mob) or "Active"
        else
            ClientCtx.Combat.activeBountyMob = nil
            QS.bountyText = tostring(st.state or "Cooldown")
        end
    end

    -- ========================================================================
    -- AUTO STORY & SIDE QUEST ENGINE HELPERS (REWORKED)
    -- ========================================================================
    local npcSkipUntil = {}
    local nodeSkipUntil = {}

    local function getCompletedSideQuestSet()
        local done = {}
        local count = 0
        local pd = getPlayerDataFolder()
        local ap = pd and pd:FindFirstChild("AddonProgress")
        local side = ap and ap:FindFirstChild("Side")
        local doneFolder = side and side:FindFirstChild("Done")
        if doneFolder then
            for _, v in ipairs(doneFolder:GetChildren()) do
                done[v.Name] = true
                count = count + 1
            end
        end
        QS.storyDoneCount = count
        return done
    end

    local function parseSideQuestIdFromTypeId(typeId, folderName)
        local raw = tostring(typeId or folderName or "")
        local qid = raw:match("^Side_([^_]+)_%d+")
        if qid then return qid end
        local qid2 = raw:match("^Side_([^_]+)")
        return qid2
    end

    local function getActiveQuestState()
        local activeIds = {}
        local objs = {}
        for qid, stepNum in pairs(activeQuestStepMap) do
            if stepNum then activeIds[qid] = true end
        end

        local pd = getPlayerDataFolder()
        local qf = pd and pd:FindFirstChild("Quests")
        if not qf then return activeIds, objs end

        local sqd = getSideQuestData()
        for _, qFolder in ipairs(qf:GetChildren()) do
            local isComp = qFolder:FindFirstChild("IsCompleted")
            local statusVal = qFolder:FindFirstChild("Status")
            local ratingVal = qFolder:FindFirstChild("Rating")
            local typeIdVal = qFolder:FindFirstChild("TypeId")
            local nameVal = qFolder:FindFirstChild("Name")
            local reqVal = qFolder:FindFirstChild("RequirementsJSON")

            local isDone = (isComp and isComp:IsA("BoolValue") and isComp.Value == true)
                or (statusVal and statusVal:IsA("StringValue") and statusVal.Value == "Completed")

            local typeId = typeIdVal and typeIdVal:IsA("StringValue") and typeIdVal.Value or qFolder.Name
            local isSide = (ratingVal and ratingVal:IsA("StringValue") and ratingVal.Value == "Side")
                or tostring(typeId):sub(1, 5) == "Side_"

            if not isDone and isSide then
                local qid = parseSideQuestIdFromTypeId(typeId, qFolder.Name)
                if qid then activeIds[qid] = true end

                if reqVal and reqVal:IsA("StringValue") then
                    local ok, reqs = pcall(HttpService.JSONDecode, HttpService, reqVal.Value)
                    if ok and type(reqs) == "table" then
                        local qMeta = (type(sqd) == "table" and sqd.Quests and qid) and sqd.Quests[qid] or nil
                        local pendingNonTalk = 0
                        local parsed = {}
                        for idx, obj in ipairs(reqs) do
                            if type(obj) == "table" then
                                local prog = tonumber(obj.Progress) or 0
                                local goal = math.max(tonumber(obj.Goal) or tonumber(obj.Amount) or 1, 1)
                                local kind = tostring(obj.Type or "KillEnemy")
                                local doneObj = (obj.Completed == true) or (prog >= goal)
                                if not doneObj then
                                    if kind ~= "Talk" then
                                        pendingNonTalk = pendingNonTalk + 1
                                    end
                                    table.insert(parsed, {
                                        questId        = qid,
                                        questFolder    = qFolder.Name,
                                        questName      = tostring((nameVal and nameVal.Value) or (qMeta and qMeta.Name) or qFolder.Name),
                                        zone           = qMeta and qMeta.Zone or nil,
                                        giver          = qMeta and qMeta.Giver or nil,
                                        objIndex       = idx,
                                        kind           = kind,
                                        target         = tostring(obj.Target or ""),
                                        text           = tostring(obj.Text or obj.Target or qFolder.Name),
                                        prog           = prog,
                                        goal           = goal,
                                        take           = obj.Take == true,
                                    })
                                end
                            end
                        end
                        for _, entry in ipairs(parsed) do
                            entry.nonTalkRemaining = pendingNonTalk
                            table.insert(objs, entry)
                        end
                    end
                end
            end
        end
        return activeIds, objs
    end

    local _worldZonesData = nil
    local function getWorldZonesData()
        if _worldZonesData ~= nil then return _worldZonesData end
        local rs = ReplicatedStorage and ReplicatedStorage:FindFirstChild("RojoShared")
        local wz = rs and rs:FindFirstChild("WorldZones")
        if wz then
            local ok, mod = pcall(require, wz)
            _worldZonesData = (ok and type(mod) == "table") and mod or false
        else
            _worldZonesData = false
        end
        return _worldZonesData
    end

    local function normalizeMobKey(s)
        if type(s) ~= "string" then return "" end
        return s:lower():gsub("_%d+$", ""):gsub("[^%w]", "")
    end

    local function pointInPolyXZ(x, z, poly)
        if type(poly) ~= "table" or #poly < 3 then return false end
        local inside = false
        local j = #poly
        for i = 1, #poly do
            local xi, zi = poly[i][1], poly[i][2]
            local xj, zj = poly[j][1], poly[j][2]
            if ((zi > z) ~= (zj > z)) and (x < (xj - xi) * (z - zi) / ((zj - zi) ~= 0 and (zj - zi) or 1e-9) + xi) then
                inside = not inside
            end
            j = i
        end
        return inside
    end

    local function resolveZoneNameForMob(mobTypeName, preferredZone)
        if type(preferredZone) == "string" and preferredZone ~= "" then
            return preferredZone
        end
        local normTarget = normalizeMobKey(mobTypeName)
        if type(ELD.BOSSES) == "table" then
            for _, b in ipairs(ELD.BOSSES) do
                if normalizeMobKey(b.id) == normTarget or normalizeMobKey(b.name) == normTarget then
                    return b.zone
                end
            end
        end
        local wz = getWorldZonesData()
        if type(wz) == "table" and type(wz.Mobs) == "table" then
            for zName, mobList in pairs(wz.Mobs) do
                if type(mobList) == "table" then
                    for _, entry in ipairs(mobList) do
                        local mName = type(entry) == "table" and entry[1] or entry
                        if normalizeMobKey(mName) == normTarget then
                            return zName
                        end
                    end
                end
            end
        end
        local low = tostring(mobTypeName or ""):lower()
        for key, zn in pairs(MOB_ZONE_FALLBACK) do
            if low == key or low:find(key, 1, true) then
                return zn
            end
        end
        return nil
    end

    local function resolveZoneCenterForMob(mobTypeName, preferredZone)
        local normTarget = normalizeMobKey(mobTypeName)
        if type(ELD.BOSSES) == "table" then
            for _, b in ipairs(ELD.BOSSES) do
                if normalizeMobKey(b.id) == normTarget or normalizeMobKey(b.name) == normTarget then
                    return Vector3.new(b.x, findGroundY(b.x, b.z, 550), b.z)
                end
            end
        end
        local zoneName = resolveZoneNameForMob(mobTypeName, preferredZone)
        if zoneName and type(ELD.ZONES) == "table" then
            for _, z in ipairs(ELD.ZONES) do
                if z.name == zoneName then
                    return Vector3.new(z.center.X, findGroundY(z.center.X, z.center.Z, 500), z.center.Z)
                end
            end
        end
        return nil
    end

    local function appendUniqueXZPoint(list, x, y, z, minGap)
        local gapSq = (minGap or 120) ^ 2
        for _, p in ipairs(list) do
            local dx, dz = p.X - x, p.Z - z
            if (dx * dx + dz * dz) < gapSq then
                return false
            end
        end
        table.insert(list, Vector3.new(x, y, z))
        return true
    end

    local function buildZonePatrolPoints(zoneName, fallbackCenter)
        local pts = {}
        local wz = getWorldZonesData()
        local zInfo = (type(wz) == "table" and type(wz.Zones) == "table" and zoneName) and wz.Zones[zoneName] or nil
        local poly = zInfo and zInfo.Poly
        if type(poly) == "table" and #poly >= 3 then
            local minX, maxX, minZ, maxZ = math.huge, -math.huge, math.huge, -math.huge
            local sumX, sumZ = 0, 0
            for _, v in ipairs(poly) do
                local vx, vz = v[1], v[2]
                if vx < minX then minX = vx end
                if vx > maxX then maxX = vx end
                if vz < minZ then minZ = vz end
                if vz > maxZ then maxZ = vz end
                sumX = sumX + vx
                sumZ = sumZ + vz
            end
            local cx, cz = sumX / #poly, sumZ / #poly
            local baseY = fallbackCenter and fallbackCenter.Y or 80
            if pointInPolyXZ(cx, cz, poly) then
                appendUniqueXZPoint(pts, cx, baseY, cz, 220)
            elseif fallbackCenter then
                appendUniqueXZPoint(pts, fallbackCenter.X, fallbackCenter.Y, fallbackCenter.Z, 220)
            end
            for _, fx in ipairs({ 0.2, 0.4, 0.6, 0.8 }) do
                for _, fz in ipairs({ 0.2, 0.4, 0.6, 0.8 }) do
                    local px = minX + (maxX - minX) * fx
                    local pz = minZ + (maxZ - minZ) * fz
                    if pointInPolyXZ(px, pz, poly) then
                        appendUniqueXZPoint(pts, px, baseY, pz, 230)
                    end
                end
            end
            if #pts < 4 then
                for _, v in ipairs(poly) do
                    local mx, mz = (cx + v[1]) * 0.5, (cz + v[2]) * 0.5
                    if pointInPolyXZ(mx, mz, poly) then
                        appendUniqueXZPoint(pts, mx, baseY, mz, 200)
                    end
                end
            end
            if #pts > 2 then
                local atan2Fn = math.atan2 or math.atan
                table.sort(pts, function(a, b)
                    return atan2Fn(a.Z - cz, a.X - cx) < atan2Fn(b.Z - cz, b.X - cx)
                end)
            end
            return pts
        end
        if fallbackCenter then
            local cx, cy, cz = fallbackCenter.X, fallbackCenter.Y, fallbackCenter.Z
            local step = 220
            appendUniqueXZPoint(pts, cx, cy, cz, 50)
            appendUniqueXZPoint(pts, cx + step, cy, cz + step, 50)
            appendUniqueXZPoint(pts, cx - step, cy, cz + step, 50)
            appendUniqueXZPoint(pts, cx - step, cy, cz - step, 50)
            appendUniqueXZPoint(pts, cx + step, cy, cz - step, 50)
        end
        return pts
    end

    local mobPatrolState = { key = nil, idx = 0 }
    local function buildPatrolPointsForMob(mobTypeName, fallbackPos, preferredZone)
        local pts = {}
        local normTarget = normalizeMobKey(mobTypeName)
        if fallbackPos then
            appendUniqueXZPoint(pts, fallbackPos.X, fallbackPos.Y, fallbackPos.Z, 80)
        end
        if type(ELD.BOSSES) == "table" then
            for _, b in ipairs(ELD.BOSSES) do
                if normalizeMobKey(b.id) == normTarget or normalizeMobKey(b.name) == normTarget then
                    if tonumber(b.x) and tonumber(b.z) then
                        appendUniqueXZPoint(pts, b.x, findGroundY(b.x, b.z, 550), b.z, 50)
                        return pts
                    end
                    break
                end
            end
        end

        local spawners = Workspace and Workspace:FindFirstChild("Spawners")
        local wildPts = spawners and spawners:FindFirstChild("WildPoints")
        if wildPts and normTarget ~= "" then
            for _, folder in ipairs(wildPts:GetChildren()) do
                for _, pt in ipairs(folder:GetChildren()) do
                    local rawMob = tostring((pt.GetAttribute and pt:GetAttribute("Mob")) or pt.Name or "")
                    if normalizeMobKey(rawMob) == normTarget then
                        local okP, pv = pcall(function() return pt:GetPivot() end)
                        local pos = (okP and pv and pv.Position) or getModelPos(pt)
                        if pos then
                            appendUniqueXZPoint(pts, pos.X, pos.Y, pos.Z, 90)
                        end
                    end
                end
            end
        end

        local zoneName = resolveZoneNameForMob(mobTypeName, preferredZone)
        local zoneCenter = resolveZoneCenterForMob(mobTypeName, zoneName)
        for _, zp in ipairs(buildZonePatrolPoints(zoneName, zoneCenter)) do
            appendUniqueXZPoint(pts, zp.X, zp.Y, zp.Z, 220)
        end
        return pts
    end

    local function patrolMissingMob(mobTypeName, fallbackPos, preferredZone, useInstant)
        local pts = buildPatrolPointsForMob(mobTypeName, fallbackPos, preferredZone)
        if #pts == 0 then return false end
        local key = tostring(mobTypeName or ""):lower() .. "|" .. tostring(preferredZone or "")
        if mobPatrolState.key ~= key then
            mobPatrolState.key = key
            mobPatrolState.idx = 0
        end
        mobPatrolState.idx = (mobPatrolState.idx % #pts) + 1
        local dest = pts[mobPatrolState.idx]
        if ClientCtx.Combat then
            ClientCtx.Combat.currentTargetName = ("Patrolling -> %s (%d/%d)"):format(tostring(mobTypeName), mobPatrolState.idx, #pts)
        end
        local gy = findGroundY(dest.X, dest.Z, (dest.Y or 80) + 250)
        local lastMobCheck = 0
        local function patrolStillWanted()
            if not (S.farm.enabled or S.quests.autoStoryQuest) then return false end
            if isGuardPaused() then return false end
            local now = os.clock()
            if (now - lastMobCheck) >= 0.35 then
                lastMobCheck = now
                if type(getAllMobs) == "function" and type(matchesMobType) == "function" then
                    for _, m in ipairs(getAllMobs(650)) do
                        local isFriendly = m.GetAttribute and (m:GetAttribute("PetOwner") ~= nil or m:GetAttribute("AddonHPFriendly") == true)
                        if not isFriendly and matchesMobType(m, mobTypeName) then
                            return false
                        end
                    end
                end
            end
            return true
        end
        moveToCFrame(CFrame.new(dest.X, gy, dest.Z), useInstant == true, patrolStillWanted)
        task.wait(0.25)
        return true
    end
    ClientCtx.patrolMissingMob = patrolMissingMob

    local zonePatrolState = { key = nil, idx = 0 }
    local function patrolZone(zoneName, useInstant)
        local wanted = tostring(zoneName or "")
        if wanted == "" then return false end
        local wantedLow = wanted:lower()
        local fallbackCenter = nil
        for _, z in ipairs(ELD.ZONES or {}) do
            if tostring(z.name or ""):lower() == wantedLow then
                fallbackCenter = z.center
                wanted = z.name
                break
            end
        end
        local pts = buildZonePatrolPoints(wanted, fallbackCenter)
        if #pts == 0 then return false end
        if zonePatrolState.key ~= wantedLow then
            zonePatrolState.key = wantedLow
            zonePatrolState.idx = 0
        end
        zonePatrolState.idx = (zonePatrolState.idx % #pts) + 1
        local dest = pts[zonePatrolState.idx]
        if ClientCtx.Combat then
            ClientCtx.Combat.currentTargetName = ("Patrolling %s (%d/%d)"):format(wanted, zonePatrolState.idx, #pts)
        end
        local gy = findGroundY(dest.X, dest.Z, (dest.Y or 80) + 250)
        local lastMobCheck = 0
        local function zonePatrolStillWanted()
            if not S.farm.enabled or S.farm.mode ~= "Selected Zone" then return false end
            if isGuardPaused() then return false end
            local now = os.clock()
            if (now - lastMobCheck) >= 0.35 then
                lastMobCheck = now
                if type(getAllMobs) == "function" and type(ClientCtx.getMobZoneName) == "function" then
                    for _, m in ipairs(getAllMobs(650)) do
                        if tostring(ClientCtx.getMobZoneName(m) or ""):lower() == wantedLow then
                            return false
                        end
                    end
                end
            end
            return true
        end
        moveToCFrame(CFrame.new(dest.X, gy, dest.Z), useInstant == true, zonePatrolStillWanted)
        task.wait(0.25)
        return true
    end
    ClientCtx.patrolZone = patrolZone

    -- Find and fight a specific mob by MobType / Name / PlateName / SideBoss cleanly
    local function fightMobType(mobTypeName, fallbackPos, preferredZone)
        if not mobTypeName or mobTypeName == "" then return false end
        local combat = ClientCtx.Combat
        if combat and combat.holdTarget and not matchesMobType(combat.holdTarget, mobTypeName) then
            if type(ClientCtx.clearCombatHold) == "function" then ClientCtx.clearCombatHold() end
            combat.currentTarget, combat.currentTargetName = nil, "Searching: " .. mobTypeName
        end
        local hrp = getHRP()
        if not hrp then return false end

        local bestMob, bestD = nil, math.huge
        for _, m in ipairs(getAllMobs(3000)) do
            local isFriendly = m:GetAttribute("PetOwner") ~= nil or m:GetAttribute("AddonHPFriendly") == true
            if not isFriendly then
                local matched = matchesMobType(m, mobTypeName)
                if matched then
                    local p = getModelPos(m)
                    if p then
                        local d = (p - hrp.Position).Magnitude
                        if d < bestD then bestD = d; bestMob = m end
                    end
                end
            end
        end

        if not bestMob then
            if not S.farm.enabled and type(ClientCtx.clearCombatHold) == "function" then
                ClientCtx.clearCombatHold()
            end
            if type(ClientCtx.patrolMissingMob) == "function" then
                ClientCtx.patrolMissingMob(mobTypeName, fallbackPos, preferredZone, not S.ui.safeGlide)
            else
                local dest = fallbackPos or resolveZoneCenterForMob(mobTypeName, preferredZone)
                if dest then
                    local gy = findGroundY(dest.X, dest.Z, dest.Y + 250)
                    moveToCFrame(CFrame.new(dest.X, gy, dest.Z), not S.ui.safeGlide)
                end
            end
            return false
        end

        if type(ClientCtx.stepCombatAgainst) == "function" then
            ClientCtx.stepCombatAgainst(bestMob)
        elseif type(ClientCtx.fireCombatRotation) == "function" then
            ClientCtx.fireCombatRotation(bestMob)
        end
        return true
    end

    -- Collect nearest spot from Workspace._SideQuestSpots (optionally filtered by group name)
    local function handleSideQuestSpots(preferredGroup)
        local spots = Workspace:FindFirstChild("_SideQuestSpots")
        if not spots then return false end
        local hrp = getHRP()
        if not hrp then return false end

        local prefLow = preferredGroup and preferredGroup ~= "" and preferredGroup:lower() or nil
        local bestModel, bestPP, bestD = nil, nil, math.huge
        for _, child in ipairs(spots:GetChildren()) do
            local matchGroup = (not prefLow) or child.Name:lower():find(prefLow, 1, true) ~= nil
            if matchGroup then
                local pp = findPromptIn(child)
                local p = getModelPos(child)
                if p and pp and pp.Enabled then
                    local d = (p - hrp.Position).Magnitude
                    if d < bestD then bestD = d; bestModel = child; bestPP = pp end
                end
            end
        end

        if bestModel and bestPP then
            if not S.farm.enabled and type(ClientCtx.clearCombatHold) == "function" then
                ClientCtx.clearCombatHold()
            end
            local p = getModelPos(bestModel)
            local gy = findGroundY(p.X, p.Z, p.Y + 12)
            if math.abs(gy - p.Y) > 10 then gy = p.Y + 1.5 end
            moveToCFrame(CFrame.new(p.X, gy, p.Z) * CFrame.new(0, 0, 2.5), not S.ui.safeGlide)
            task.wait(0.15)
            triggerPrompt(bestPP, math.min(bestPP.HoldDuration or 0.5, 1.8))
            task.wait(0.2)
            return true
        end
        return false
    end

    -- Talk & handle Offer / Begin / Turn-in (Done) seamlessly with arrival verification
    local function talkAndAcceptSideQuest(npcName, specificQuestId, allowAccept, allowBegin)
        local sqFn = getAddonRemote("SideQuestsFn")
        if not sqFn or not sqFn:IsA("RemoteFunction") then return false, "No SideQuestsFn" end

        local canAccept = S.quests.autoAcceptQuests
        if allowAccept ~= nil then canAccept = allowAccept == true end
        local canBegin = S.quests.autoMiniEvents
        if allowBegin ~= nil then canBegin = allowBegin == true end

        local arrived, npc = travelToNPC(npcName)
        if not arrived then
            return false, "Could not reach " .. tostring(npcName)
        end

        local anyAction = false
        local lastKind = "None"
        for _turn = 1, 3 do
            local ok, dlg = pcall(function() return sqFn:InvokeServer("Talk", npcName) end)
            if (not ok or type(dlg) ~= "table" or dlg.Kind == "None") then
                task.wait(0.25)
                ok, dlg = pcall(function() return sqFn:InvokeServer("Talk", npcName) end)
            end
            if not ok or type(dlg) ~= "table" then
                return anyAction, anyAction and "Done" or "Talk failed"
            end

            lastKind = tostring(dlg.Kind or "None")
            if lastKind == "Offer" then
                if not canAccept then
                    return anyAction, "Accept disabled"
                end
                local qid = dlg.Quest or dlg.QuestId or specificQuestId
                if qid then
                    local okA, resA = pcall(function() return sqFn:InvokeServer("Accept", qid) end)
                    if okA and type(resA) == "table" and (resA.Ok or resA.ok) then
                        anyAction = true
                        npcSkipUntil[npcName] = nil
                        notify("Auto Quest", "Accepted: " .. tostring(dlg.Title or qid), 3)
                        refreshSideQuestMarkers(true)
                        task.wait(0.18)
                    else
                        return anyAction, "Accept rejected: " .. tostring(resA and resA.Text or qid)
                    end
                else
                    return anyAction, "Missing Quest id"
                end
            elseif lastKind == "Begin" then
                if not canBegin then
                    return anyAction, "Mini-event disabled"
                end
                local qid = dlg.Quest or dlg.QuestId or specificQuestId
                if qid then
                    local okB, resB = pcall(function() return sqFn:InvokeServer("Begin", qid) end)
                    if okB and type(resB) == "table" and (resB.Ok or resB.ok) then
                        anyAction = true
                        npcSkipUntil[npcName] = nil
                        notify("Auto Quest", "Started: " .. tostring(dlg.Title or qid), 3)
                        refreshSideQuestMarkers(true)
                        return true, "Started " .. tostring(qid)
                    else
                        return anyAction, "Begin rejected"
                    end
                else
                    return anyAction, "Missing Begin Quest id"
                end
            elseif lastKind == "Done" then
                anyAction = true
                npcSkipUntil[npcName] = nil
                dismissSideQuestModal()
                notify("Auto Quest", "Completed: " .. tostring(dlg.Title or npcName), 3)
                refreshSideQuestMarkers(true)
                task.wait(0.2)
                -- Loop again so if NPC immediately offers the next step/quest, we pick it up seamlessly
            else
                -- Close-range fallback: if SideQuestPrompt is enabled, trigger it once
                if not anyAction and npc then
                    local sqPrompt = findPromptIn(npc, "SideQuestPrompt")
                    if sqPrompt and sqPrompt.Enabled then
                        triggerPrompt(sqPrompt, 0)
                        task.wait(0.25)
                        dismissSideQuestModal()
                        refreshSideQuestMarkers(true)
                    end
                end
                break
            end
        end

        return anyAction, anyAction and "Handled" or lastKind
    end

    -- Learn a profession (Herbalism, Alchemy, Mining, Woodcutting) via NPC DialogueServer
    local function handleLearnObjective(profName)
        if not profName or profName == "" then return false end
        if LocalPlayer:GetAttribute("Prof" .. profName .. "Learned") == true then
            return true
        end

        local profData = getProfessionData()
        local info = type(profData) == "table" and profData.Info and profData.Info[profName]
        local trainerName = info and info.Trainer
        local trainerId = info and info.TrainerId
        if not trainerName or not trainerId then return false end

        QS.storyObjText = ("Learning %s from %s"):format(profName, trainerName)
        local arrived, npc = travelToNPC(trainerName, 6.5)
        if not arrived or not npc then return false end

        local talkPP = findPromptIn(npc, "TalkPrompt") or findPromptIn(npc)
        if not talkPP or not talkPP.Enabled then return false end

        triggerPrompt(talkPP, 0)
        local pg = LocalPlayer:FindFirstChild("PlayerGui")
        local hud = pg and pg:FindFirstChild("HUD")
        local dlgFrame = hud and hud:FindFirstChild("Root") and hud.Root:FindFirstChild("GameplayHUD") and hud.Root.GameplayHUD:FindFirstChild("Dialogue")

        local t0 = os.clock()
        while isAliveEpoch() and (os.clock() - t0) < 1.8 do
            if dlgFrame and dlgFrame.Visible then break end
            task.wait(0.05)
        end

        local Events = type(ClientCtx.getEvents) == "function" and ClientCtx.getEvents() or nil
        if not Events then
            local net = ReplicatedStorage:FindFirstChild("Modules") and ReplicatedStorage.Modules:FindFirstChild("Shared") and ReplicatedStorage.Modules.Shared:FindFirstChild("Network") and ReplicatedStorage.Modules.Shared.Network:FindFirstChild("Events")
            if net then
                local okE, tblE = pcall(require, net)
                if okE then Events = tblE end
            end
        end
        if Events and Events.Server and type(Events.Server.Fire) == "function" then
            pcall(function()
                Events.Server:Fire("DialogueServer", "SelectOption", { NpcId = trainerId, OptionIndex = 1 })
            end)
        end

        local t1 = os.clock()
        while isAliveEpoch() and (os.clock() - t1) < 2.0 do
            if LocalPlayer:GetAttribute("Prof" .. profName .. "Learned") == true then
                break
            end
            task.wait(0.1)
        end

        if Events and Events.Server and type(Events.Server.Fire) == "function" then
            pcall(function()
                Events.Server:Fire("DialogueServer", "SelectOption", { NpcId = trainerId, OptionIndex = 2 })
            end)
        end
        if dlgFrame and dlgFrame.Visible then
            pcall(function() dlgFrame.Visible = false end)
        end
        return LocalPlayer:GetAttribute("Prof" .. profName .. "Learned") == true
    end

    local gatherQuestNode
    local handleHaveItemObjective

    -- Brew required potions at the Alchemy Cauldron (auto-learning Alchemy & gathering missing herbs!)
    local function handleBrewObjective(potionId, needAmount)
        local alch = getAddonRemote("Alchemy")
        if not alch or not alch:IsA("RemoteFunction") then return false end

        local ok, info = pcall(function() return alch:InvokeServer("Info") end)
        if not ok or type(info) ~= "table" then return false end

        if not info.Learned then
            if not handleLearnObjective("Alchemy") then return false end
            ok, info = pcall(function() return alch:InvokeServer("Info") end)
            if not ok or type(info) ~= "table" or not info.Learned then return false end
        end

        local recipe = nil
        for _, r in ipairs(info.Recipes or {}) do
            if r.Id == potionId then recipe = r; break end
        end
        if not recipe then return false end

        if (tonumber(recipe.Can) or 0) >= 1 and not recipe.Locked then
            if not S.farm.enabled and type(ClientCtx.clearCombatHold) == "function" then
                ClientCtx.clearCombatHold()
            end
            local cauldronPos = Vector3.new(1792, -78, 212)
            local brewPP = nil
            local mapModel = Workspace:FindFirstChild("Map")
            if mapModel then
                local pp = mapModel:FindFirstChild("BrewPrompt", true)
                if pp and pp:IsA("ProximityPrompt") then
                    brewPP = pp
                    local p = getModelPos(pp.Parent)
                    if p then cauldronPos = p end
                end
            end
            local gy = findGroundY(cauldronPos.X, cauldronPos.Z, cauldronPos.Y + 12)
            if math.abs(gy - cauldronPos.Y) > 10 then gy = cauldronPos.Y + 1 end
            moveToCFrame(CFrame.new(cauldronPos.X + 3, gy, cauldronPos.Z + 3), not S.ui.safeGlide)
            if brewPP then
                local hrp = getHRP()
                if hrp and (hrp.Position - cauldronPos).Magnitude > 10 then
                    moveToCFrame(CFrame.new(cauldronPos + Vector3.new(0, 1.5, 3)), not S.ui.safeGlide)
                end
            end

            local count = math.min(math.max(tonumber(needAmount) or 1, 1), tonumber(recipe.Can) or 1, tonumber(info.Max) or 10)
            QS.storyObjText = ("Brewing %dx %s"):format(count, tostring(recipe.Name or potionId))
            local okB, resB = pcall(function() return alch:InvokeServer("Brew", potionId, count) end)
            if okB and type(resB) == "table" and resB.Ok ~= false then
                local waitSecs = (tonumber(recipe.Time) or 2.5) * count + 0.6
                local t0 = os.clock()
                while isAliveEpoch() and S.quests.autoStoryQuest and not isGuardPaused() and (os.clock() - t0) < waitSecs do
                    task.wait(0.25)
                end
                return true
            end
            return false
        end

        -- Missing ingredients: gather the first missing ingredient automatically!
        for _, ing in ipairs(recipe.Ingredients or {}) do
            if (tonumber(ing.Have) or 0) < (tonumber(ing.Need) or 1) then
                QS.storyObjText = ("Need %s for %s"):format(tostring(ing.Name or ing.Id), tostring(recipe.Name or potionId))
                return handleHaveItemObjective(ing.Id)
            end
        end
        return false
    end

    gatherQuestNode = function(kind, targetName)
        local hrpNow = getHRP()
        local myPos = hrpNow and hrpNow.Position
        if not myPos then return false end

        if kind == "Herb" and LocalPlayer:GetAttribute("ProfHerbalismLearned") == false then
            handleLearnObjective("Herbalism")
        end

        local folder = (kind == "Herb") and Workspace:FindFirstChild("HerbNodes")
            or (Workspace:FindFirstChild("Spawners") and Workspace.Spawners:FindFirstChild("Resources") and Workspace.Spawners.Resources:FindFirstChild("Trees"))
        if not folder then return false end

        local now = os.clock()
        local tLow = tostring(targetName or ""):lower()
        local bestNode, bestPP, bestD = nil, nil, math.huge
        for _, node in ipairs(folder:GetChildren()) do
            if (nodeSkipUntil[node] or 0) <= now then
                local hp = tonumber(node:GetAttribute("Health"))
                if not hp or hp > 0 then
                    local pp = findPromptIn(node)
                    local p = getModelPos(node)
                    local nameMatch = (tLow == "" or node.Name:lower():find(tLow, 1, true) ~= nil)
                    if pp and pp.Enabled and p and nameMatch then
                        local d = (p - myPos).Magnitude
                        if d < bestD then bestD = d; bestNode = node; bestPP = pp end
                    end
                end
            end
        end
        -- Fallback to any tree if specific tree name (e.g. pine) isn't streamed nearby
        if not bestNode and kind == "Tree" and tLow ~= "" then
            for _, node in ipairs(folder:GetChildren()) do
                if (nodeSkipUntil[node] or 0) <= now then
                    local hp = tonumber(node:GetAttribute("Health"))
                    if not hp or hp > 0 then
                        local pp = findPromptIn(node)
                        local p = getModelPos(node)
                        if pp and pp.Enabled and p then
                            local d = (p - myPos).Magnitude
                            if d < bestD then bestD = d; bestNode = node; bestPP = pp end
                        end
                    end
                end
            end
        end

        if not bestNode or not bestPP then return false end
        if not S.farm.enabled and type(ClientCtx.clearCombatHold) == "function" then
            ClientCtx.clearCombatHold()
        end
        local nPos = getModelPos(bestNode)
        local gy = findGroundY(nPos.X, nPos.Z, nPos.Y + 12)
        if math.abs(gy - nPos.Y) > 10 then gy = nPos.Y + 1.5 end
        moveToCFrame(CFrame.new(nPos.X, gy, nPos.Z) * CFrame.new(0, 0, 2.5), not S.ui.safeGlide)
        task.wait(0.12)

        if kind == "Tree" then
            pcall(function() bestPP:InputHoldBegin() end)
            local t0 = os.clock()
            while isAliveEpoch() and S.quests.autoStoryQuest and not isGuardPaused() and bestNode.Parent do
                local hp = tonumber(bestNode:GetAttribute("Health"))
                if (hp and hp <= 0) or not bestPP.Enabled or (os.clock() - t0) > 10 then break end
                task.wait(0.25)
            end
            pcall(function() bestPP:InputHoldEnd() end)
        else
            local okP = triggerPrompt(bestPP, math.min((bestPP.HoldDuration or 0.5) + 0.1, 2.2))
            if not okP then
                nodeSkipUntil[bestNode] = os.clock() + 8
            end
        end
        task.wait(0.2)
        return true
    end

    handleHaveItemObjective = function(itemId, needQty, zoneHint)
        local src = ITEM_SOURCE_MAP[itemId]
        if not src then return false end
        if src.kind == "Brew" then
            return handleBrewObjective(src.target, needQty or 1)
        elseif src.kind == "Mob" then
            return fightMobType(src.target, nil, zoneHint)
        elseif src.kind == "Herb" or src.kind == "Tree" then
            return gatherQuestNode(src.kind, src.target)
        end
        return false
    end

    local function handleInteractObjective(obj)
        if handleSideQuestSpots(obj.target) then
            return true
        end
        local sqd = getSideQuestData()
        local spotDef = type(sqd) == "table" and sqd.Spots and sqd.Spots[obj.target]
        if type(spotDef) == "table" and type(spotDef.Points) == "table" and #spotDef.Points > 0 then
            local hrp = getHRP()
            local pt = nil
            if spotDef.Ordered then
                local idx = math.clamp((tonumber(obj.prog) or 0) + 1, 1, #spotDef.Points)
                pt = spotDef.Points[idx]
            elseif hrp then
                local bestD = math.huge
                for _, cand in ipairs(spotDef.Points) do
                    local d = (cand - hrp.Position).Magnitude
                    if d < bestD then bestD = d; pt = cand end
                end
            else
                pt = spotDef.Points[1]
            end
            if typeof(pt) == "Vector3" then
                if not S.farm.enabled and type(ClientCtx.clearCombatHold) == "function" then
                    ClientCtx.clearCombatHold()
                end
                local gy = findGroundY(pt.X, pt.Z, pt.Y + 12)
                if math.abs(gy - pt.Y) > 10 then gy = pt.Y + 1.5 end
                moveToCFrame(CFrame.new(pt.X, gy, pt.Z), not S.ui.safeGlide)
                task.wait(0.25)
                if handleSideQuestSpots(obj.target) then
                    return true
                end
                -- Try direct SideQuestsFn Interact if spot is active server-side
                local sqFn = getAddonRemote("SideQuestsFn")
                if sqFn and sqFn:IsA("RemoteFunction") then
                    local idx = spotDef.Ordered and math.clamp((tonumber(obj.prog) or 0) + 1, 1, #spotDef.Points) or 1
                    pcall(function() return sqFn:InvokeServer("Interact", obj.target, idx) end)
                end
                return true
            end
        end
        return false
    end

    local function findBeeCatchRing(beeBody)
        local pg = LocalPlayer and LocalPlayer:FindFirstChild("PlayerGui")
        local sh = pg and pg:FindFirstChild("SideHearth")
        if not sh then return nil end
        for _, d in ipairs(sh:GetChildren()) do
            if d:IsA("BillboardGui") and d.Name == "CatchRing" and d.Adornee == beeBody then
                return d
            end
        end
        return nil
    end

    local function handleEventObjective(obj)
        local target = obj.target
        if target == "BigGloop" then
            local sqFolder = ReplicatedStorage:FindFirstChild("EldforgeAddons") and ReplicatedStorage.EldforgeAddons:FindFirstChild("SideQuests")
            local gloopUp = sqFolder and sqFolder:GetAttribute("GloopUp") == true
            if gloopUp then
                QS.storyObjText = "Slaying Big Gloop!"
                return fightMobType("Big Gloop", Vector3.new(2070, -73.5, 170), "Hearthvale")
            else
                local stir = sqFolder and tonumber(sqFolder:GetAttribute("GloopStir")) or 0
                local need = sqFolder and tonumber(sqFolder:GetAttribute("GloopNeed")) or 40
                QS.storyObjText = ("Stirring Big Gloop (%d/%d slimes)"):format(stir, need)
                return fightMobType("Slime", Vector3.new(1900, -78, 140), "Hearthvale")
            end
        elseif target == "MossbackDown" then
            return fightMobType("Mossback", Vector3.new(1090, -80, 960), "Fangwood")
        elseif target == "HutApe" then
            return fightMobType("Ape", Vector3.new(-816, 77, 105), "Gloomfen")
        elseif target == "BeeCaught" then
            local fx = Workspace:FindFirstChild("_SideHearthFx")
            local hrp = getHRP()
            if fx and hrp then
                local bestBee, bestPP, bestBody, bestD = nil, nil, nil, math.huge
                for _, ch in ipairs(fx:GetChildren()) do
                    if ch:IsA("Model") and ch.Name == "Bee" then
                        local pp = ch:FindFirstChild("CatchPrompt", true)
                        local body = ch.PrimaryPart or ch:FindFirstChild("Body")
                        if pp and pp:IsA("ProximityPrompt") and body and body:IsA("BasePart") then
                            local d = (body.Position - hrp.Position).Magnitude
                            if d < bestD then bestD = d; bestBee = ch; bestPP = pp; bestBody = body end
                        end
                    end
                end
                if bestBee and bestPP and bestBody then
                    if not S.farm.enabled and type(ClientCtx.clearCombatHold) == "function" then
                        ClientCtx.clearCombatHold()
                    end
                    local bPos = bestBody.Position
                    local gy = findGroundY(bPos.X, bPos.Z, bPos.Y + 10)
                    moveToCFrame(CFrame.new(bPos.X, gy, bPos.Z), not S.ui.safeGlide)
                    local ring = findBeeCatchRing(bestBody)
                    local t0 = os.clock()
                    while isAliveEpoch() and S.quests.autoStoryQuest and not isGuardPaused() and bestBee.Parent and (os.clock() - t0) < 2.4 do
                        local hrpNow = getHRP()
                        if hrpNow then
                            if ClientCtx.isGroundedMovement and ClientCtx.isGroundedMovement() then
                                local humNow = getHum()
                                if humNow and (hrpNow.Position - bestBody.Position).Magnitude > 7.5 then
                                    pcall(humNow.MoveTo, humNow, Vector3.new(bestBody.Position.X, hrpNow.Position.Y, bestBody.Position.Z))
                                end
                            else
                                hrpNow.AssemblyLinearVelocity = Vector3.zero
                                if (hrpNow.Position - bestBody.Position).Magnitude > 7.5 then
                                    hrpNow.CFrame = CFrame.new(bestBody.Position.X, hrpNow.Position.Y, bestBody.Position.Z)
                                end
                            end
                        end
                        local moving = ring and ring:FindFirstChild("Moving")
                        local scaleX = moving and moving:IsA("GuiObject") and moving.Size.X.Scale or nil
                        if bestPP.Enabled and (not scaleX or (scaleX >= 0.34 and scaleX <= 0.54)) then
                            triggerPrompt(bestPP, 0)
                            task.wait(0.2)
                            return true
                        end
                        task.wait(0.05)
                    end
                    return true
                end
            end
            -- No bees flying yet: harvest a honeycomb hive to spawn them
            return gatherQuestNode("Herb", "Herb_honeycomb")
        end
        return false
    end

    local function scoreObjective(obj)
        local k = obj.kind
        if k == "Talk" then
            if obj.nonTalkRemaining == 0 and S.quests.autoTurnIn then
                return 1
            end
            return 99
        elseif k == "Learn" then
            local profData = getProfessionData()
            return (type(profData) == "table" and profData.Info and profData.Info[obj.target]) and 2 or 99
        elseif k == "Interact" then
            if not S.quests.autoInteractSpots then return 99 end
            local sqd = getSideQuestData()
            local hasSpot = (type(sqd) == "table" and sqd.Spots and sqd.Spots[obj.target] ~= nil)
            local liveSpots = Workspace:FindFirstChild("_SideQuestSpots")
            if liveSpots then
                local tLow = obj.target:lower()
                for _, ch in ipairs(liveSpots:GetChildren()) do
                    if ch.Name:lower():find(tLow, 1, true) then hasSpot = true; break end
                end
            end
            return hasSpot and 3 or 99
        elseif k == "Brew" then
            return 4
        elseif k == "KillEnemy" or k == "KillMob" or k == "Kill" then
            return 5
        elseif k == "HaveItem" or k == "Collect" then
            return ITEM_SOURCE_MAP[obj.target] and 5 or 99
        elseif k == "Event" then
            if obj.target == "BigGloop" then
                local sqFolder = ReplicatedStorage:FindFirstChild("EldforgeAddons") and ReplicatedStorage.EldforgeAddons:FindFirstChild("SideQuests")
                return (sqFolder and sqFolder:GetAttribute("GloopUp") == true) and 4 or 6
            elseif obj.target == "MossbackDown" or obj.target == "HutApe" or obj.target == "BeeCaught" then
                return 5
            end
            return 99
        end
        return 99
    end

    local function pickBestObjective(objs)
        local best, bestScore = nil, 98
        for _, obj in ipairs(objs) do
            local s = scoreObjective(obj)
            if s < bestScore then
                bestScore = s
                best = obj
            end
        end
        return best, bestScore
    end

    local function arePrereqsMet(q, doneMap)
        if type(q.Requires) ~= "table" then return true end
        for _, reqId in ipairs(q.Requires) do
            if not doneMap[reqId] then
                return false
            end
        end
        return true
    end

    local function pickNextEligibleStoryQuest(doneMap, activeMap, sqd, myLv, now)
        if type(sqd) ~= "table" or type(sqd.Order) ~= "table" or type(sqd.Quests) ~= "table" then
            return nil, nil
        end
        local hrp = getHRP()
        local myPos = hrp and hrp.Position
        local bestOfferQid, bestOfferQ, bestOfferDist = nil, nil, math.huge
        local fallbackQid, fallbackQ = nil, nil

        for _, qid in ipairs(sqd.Order) do
            local q = sqd.Quests[qid]
            if q and not doneMap[qid] and not activeMap[qid] and myLv >= (tonumber(q.MinLevel) or 1) and arePrereqsMet(q, doneMap) then
                local giver = tostring(q.Giver or "")
                local skipAt = npcSkipUntil[giver] or 0
                local mark = activeNpcMarkers[giver]
                local blockedByMark = (mark == "low" or mark == "chat")
                if giver ~= "" and skipAt <= now and not blockedByMark then
                    if mark ~= nil and mark ~= "low" and mark ~= "chat" then
                        local _, pv = getLiveNpc(giver)
                        local pos = pv and pv.Position or NPC_ZONE_FALLBACK[giver]
                        local d = (myPos and pos) and (pos - myPos).Magnitude or 9999
                        if d < bestOfferDist then
                            bestOfferDist = d
                            bestOfferQid = qid
                            bestOfferQ = q
                        end
                    elseif not fallbackQ then
                        fallbackQid = qid
                        fallbackQ = q
                    end
                end
            end
        end

        if bestOfferQ then return bestOfferQid, bestOfferQ end
        return fallbackQid, fallbackQ
    end

    function ClientCtx.acceptSpecificStoryQuest(optionLabel)
        local qid = tostring(optionLabel or ""):match("%(([^%)]+)%)$") or tostring(optionLabel or "")
        local sqd = getSideQuestData()
        local q = sqd and sqd.Quests and sqd.Quests[qid]
        if not q then
            notify("Story Quest", "Select a story quest first.", 3)
            return
        end
        local ok, msg = talkAndAcceptSideQuest(q.Giver, q.Id or qid, true, true)
        if not ok then
            notify("Story Quest", ("%s (%s): %s"):format(tostring(q.Name), tostring(q.Giver), tostring(msg)), 4)
        end
    end

    function ClientCtx.completeTutorialStepNow()
        local adv = getAddonRemote("AdventurerFn")
        if not adv then
            notify("Tutorial", "Guild registration service is unavailable.", 3)
            return
        end
        local okS, st = pcall(function() return adv:InvokeServer("State") end)
        if okS and type(st) == "table" then
            QS.tutorialStep = tostring(st.tutorial or "?")
            QS.registered   = st.registered == true
            if not st.registered or st.tutorial == "toBram" then
                travelToNPC("Bram the Guildmaster")
                pcall(function() adv:InvokeServer("Register") end)
                notify("Tutorial", "Registered with Bram the Guildmaster.", 3)
            elseif st.tutorial == "toBoard" then
                pollGuildBoard(true)
            else
                pcall(function() adv:InvokeServer("Done") end)
                notify("Tutorial", "Completed Adventurer tutorial step.", 3)
            end
        end
    end

    -- Legacy alias kept cleanly
    ClientCtx.registerTutorialGuildNow = ClientCtx.completeTutorialStepNow

    -- Main Auto Story Quest & Guild / Bounty Coordination Loop
    local lastStoryNpcCheck = 0

    spawnLoop("StoryAndGuildLoop", function()
        local now = os.clock()

        -- 1. Independent Guild Board / Boss Bounty toggles (if enabled directly)
        if S.quests.autoGuildBoard and not S.quests.autoStoryQuest and not isGuardPaused() then
            if (now - lastGuildPoll) >= 4.0 then
                lastGuildPoll = now
                pollGuildBoard(false)
            end
        elseif not S.quests.autoGuildBoard and not S.quests.autoStoryQuest then
            if ClientCtx.Combat then ClientCtx.Combat.activeHuntMob = nil end
        end

        if S.quests.autoBossBounty and not isGuardPaused() then
            if (now - lastBountyPoll) >= 5.0 then
                lastBountyPoll = now
                pollBossBounty()
            end
        elseif not S.quests.autoBossBounty then
            if ClientCtx.Combat then ClientCtx.Combat.activeBountyMob = nil end
        end

        -- 2. Master Auto Story / Main Quest Loop
        if not S.quests.autoStoryQuest or isGuardPaused() then
            if not S.quests.autoStoryQuest then
                QS.storyQuestName = "Idle"
                QS.storyObjText = "Off"
            elseif isGuardPaused() then
                QS.storyObjText = "Paused"
            end
            if not S.farm.enabled and type(ClientCtx.clearCombatHold) == "function" then
                ClientCtx.clearCombatHold()
            end
            task.wait(0.4)
            return
        end
        if not isLocalAlive() then
            if not S.farm.enabled and type(ClientCtx.clearCombatHold) == "function" then
                ClientCtx.clearCombatHold()
            end
            task.wait(0.3)
            return
        end

        local mode = S.quests.storyMode
        local allowTutorial = (mode == "Everything" or mode == "Auto All (Tutorial + Story + Guild)" or mode == "Tutorial Only")
        local allowStory    = (mode == "Everything" or mode == "Auto All (Tutorial + Story + Guild)" or mode == "Story & Side Quests" or mode == "Story / Side Quests Only")
        local allowGuild    = (mode == "Everything" or mode == "Auto All (Tutorial + Story + Guild)" or mode == "Guild Hunts Only")

        -- Phase A: Tutorial / Adventurer Onboarding (Lion Brando -> Bram -> Guild Board)
        if allowTutorial then
            local adv = getAddonRemote("AdventurerFn")
            if adv and adv:IsA("RemoteFunction") then
                local okA, stA = pcall(function() return adv:InvokeServer("State") end)
                if okA and type(stA) == "table" then
                    QS.tutorialStep = tostring(stA.tutorial or "done")
                    QS.registered   = stA.registered == true
                    if QS.tutorialStep ~= "done" then
                        QS.storyQuestName = "Tutorial: " .. QS.tutorialStep
                        if (not QS.registered) or QS.tutorialStep == "toBram" then
                            QS.storyObjText = "Registering at Bram the Guildmaster"
                            travelToNPC("Bram the Guildmaster")
                            pcall(function() adv:InvokeServer("Register") end)
                            task.wait(0.5)
                            return
                        elseif QS.tutorialStep == "toBoard" then
                            if not S.farm.enabled and type(ClientCtx.clearCombatHold) == "function" then
                                ClientCtx.clearCombatHold()
                            end
                            QS.storyObjText = "Accepting 1st Guild Board Hunt"
                            moveToCFrame(CFrame.new(1650, findGroundY(1650, 345, 300), 345), not S.ui.safeGlide)
                            pollGuildBoard(true)
                            task.wait(0.6)
                            return
                        elseif QS.tutorialStep == "finishing" then
                            QS.storyObjText = "Finishing Tutorial..."
                            pcall(function() adv:InvokeServer("Done") end)
                            task.wait(0.5)
                            return
                        end
                    end
                end
            end
        end

        if mode == "Tutorial Only" then
            task.wait(0.6)
            return
        end

        -- Keep NPC quest markers fresh periodically
        if allowStory and (now - lastMarkersPoll) >= 4.0 then
            refreshSideQuestMarkers(false)
        end

        -- Phase B: Active Quests from PlayerData.Quests (prioritize ready Turn-ins -> Learn -> Interact -> Brew -> Combat/Gather -> Events)
        local activeMap, activeObjs = getActiveQuestState()
        if allowStory and #activeObjs > 0 then
            local obj = pickBestObjective(activeObjs)
            if obj then
                QS.storyQuestName = obj.questName
                QS.storyObjText   = ("%s: %s (%d/%d)"):format(obj.kind, obj.text, obj.prog, obj.goal)

                if obj.kind == "Talk" and S.quests.autoTurnIn then
                    local okTurn = talkAndAcceptSideQuest(obj.target, obj.questId, S.quests.autoAcceptQuests, S.quests.autoMiniEvents)
                    if not okTurn then
                        npcSkipUntil[obj.target] = os.clock() + 10
                    end
                    task.wait(0.35)
                    return
                elseif obj.kind == "Learn" then
                    handleLearnObjective(obj.target)
                    task.wait(0.25)
                    return
                elseif obj.kind == "Interact" and S.quests.autoInteractSpots then
                    if handleInteractObjective(obj) then
                        task.wait(0.25)
                        return
                    end
                elseif obj.kind == "Brew" then
                    if handleBrewObjective(obj.target, math.max(obj.goal - obj.prog, 1)) then
                        task.wait(0.25)
                        return
                    end
                elseif obj.kind == "KillEnemy" or obj.kind == "KillMob" or obj.kind == "Kill" then
                    fightMobType(obj.target, nil, obj.zone)
                    task.wait(0.14)
                    return
                elseif obj.kind == "HaveItem" or obj.kind == "Collect" then
                    if handleHaveItemObjective(obj.target, math.max(obj.goal - obj.prog, 1), obj.zone) then
                        task.wait(0.14)
                        return
                    end
                elseif obj.kind == "Event" then
                    if handleEventObjective(obj) then
                        task.wait(0.14)
                        return
                    end
                end
            end
        end

        -- Phase C: Opportunistic nearby _SideQuestSpots (for quests using world spots)
        if allowStory and S.quests.autoInteractSpots and handleSideQuestSpots(nil) then
            QS.storyQuestName = "Side Quest Spot"
            QS.storyObjText = "Interacting with quest spot"
            task.wait(0.25)
            return
        end

        -- Phase D: Eligible Next Story / Side Quest (Marker-guided + Prerequisite/Active filtered)
        if allowStory and S.quests.autoAcceptQuests then
            local doneMap = getCompletedSideQuestSet()
            local sqd = getSideQuestData()
            local myLv = tonumber(getStatVal("Level")) or 0
            if (now - lastStoryNpcCheck) >= 2.5 then
                lastStoryNpcCheck = now
                local qid, q = pickNextEligibleStoryQuest(doneMap, activeMap, sqd, myLv, now)
                if qid and q then
                    QS.storyQuestName = tostring(q.Name or qid)
                    QS.storyObjText   = "Talking to " .. tostring(q.Giver)
                    local accepted, reason = talkAndAcceptSideQuest(q.Giver, qid, true, S.quests.autoMiniEvents)
                    if accepted then
                        task.wait(0.3)
                        return
                    else
                        npcSkipUntil[tostring(q.Giver)] = os.clock() + 20
                        QS.storyObjText = ("%s: %s"):format(tostring(q.Giver), tostring(reason))
                    end
                end
            end
        end

        -- Phase E: Guild Board Hunt (when mode includes Guild OR fallback leveling when side quests locked/unready)
        if allowGuild or (S.quests.fallbackGuildLvl and (mode == "Story & Side Quests" or mode == "Story / Side Quests Only")) then
            if (now - lastGuildPoll) >= 4.0 or not ClientCtx.Combat.activeHuntMob then
                lastGuildPoll = now
                pollGuildBoard(true)
            end
            if ClientCtx.Combat.activeHuntMob and ClientCtx.Combat.activeHuntMob ~= "" then
                QS.storyQuestName = "Guild Hunt"
                QS.storyObjText   = QS.activeHuntText
                fightMobType(ClientCtx.Combat.activeHuntMob)
                task.wait(0.12)
                return
            end
        end

        if not S.farm.enabled and type(ClientCtx.clearCombatHold) == "function" then
            ClientCtx.clearCombatHold()
        end
        task.wait(0.35)
    end)

    -- ========================================================================
    -- AUTO GATHER 2.0 (TREES, ORES, HERBS, COIN CHESTS, RELICS & SATCHELS)
    -- ========================================================================
    local gatherBlacklist = {}
    local _gatherData, _herbData = nil, nil

    local function getGatherData()
        if _gatherData ~= nil then return _gatherData end
        local rs = ReplicatedStorage:FindFirstChild("RojoShared")
        local m = rs and rs:FindFirstChild("GatherData")
        if m then
            local ok, tbl = pcall(require, m)
            _gatherData = (ok and type(tbl) == "table") and tbl or false
        else
            _gatherData = false
        end
        return _gatherData
    end

    local function getHerbData()
        if _herbData ~= nil then return _herbData end
        local rs = ReplicatedStorage:FindFirstChild("RojoShared")
        local m = rs and rs:FindFirstChild("HerbData")
        if m then
            local ok, tbl = pcall(require, m)
            _herbData = (ok and type(tbl) == "table") and tbl or false
        else
            _herbData = false
        end
        return _herbData
    end

    local function getPromptWorldPos(pp, inst)
        if pp and pp.Parent then
            local p = pp.Parent
            if p:IsA("Attachment") then return p.WorldPosition end
            if p:IsA("BasePart") then return p.Position end
            if p:IsA("Model") then
                local ok, pv = pcall(function() return p:GetPivot() end)
                if ok and pv then return pv.Position end
            end
        end
        return getModelPos(inst)
    end

    local function getBestGatherToolTier(kind)
        local gd = getGatherData()
        local toolTierMap = type(gd) == "table" and gd.ToolTier or nil
        if type(toolTierMap) ~= "table" then return 5 end

        local bestTier = 0
        local pd = getPlayerDataFolder()
        local eq = pd and pd:FindFirstChild("Equipment")
        local hidden = eq and eq:FindFirstChild("HiddenTools")
        local slotName = (kind == "Tree") and "Axe" or "Pickaxe"
        local slotVal = hidden and hidden:FindFirstChild(slotName)
        local inv = pd and pd:FindFirstChild("Inventory")

        if slotVal and slotVal:IsA("StringValue") and slotVal.Value ~= "" and inv then
            local item = inv:FindFirstChild(slotVal.Value)
            local uid = item and item:FindFirstChild("uid") and item.uid.Value
            if uid and toolTierMap[uid] ~= nil then
                bestTier = math.max(bestTier, tonumber(toolTierMap[uid]) or 0)
            end
        end

        if inv then
            local pattern = (kind == "Tree") and "axe" or "pick"
            for _, item in ipairs(inv:GetChildren()) do
                local isEq = item:FindFirstChild("isEquip")
                local uidV = item:FindFirstChild("uid")
                if isEq and isEq:IsA("BoolValue") and isEq.Value and uidV and uidV:IsA("StringValue") then
                    if uidV.Value:lower():find(pattern, 1, true) and toolTierMap[uidV.Value] ~= nil then
                        bestTier = math.max(bestTier, tonumber(toolTierMap[uidV.Value]) or 0)
                    end
                end
            end
        end

        local pattern = (kind == "Tree") and "axe" or "pick"
        for _, loc in ipairs({ LocalPlayer:FindFirstChild("Backpack"), getChar() }) do
            if loc then
                for _, t in ipairs(loc:GetChildren()) do
                    local tLow = t.Name:lower()
                    if tLow:find(pattern, 1, true) and toolTierMap[t.Name] ~= nil then
                        bestTier = math.max(bestTier, tonumber(toolTierMap[t.Name]) or 0)
                    end
                end
            end
        end
        return bestTier
    end

    local function oreDisplayName(inst)
        local nLow = tostring(inst and inst.Name or ""):lower()
        if nLow:find("copper", 1, true) then return "Copper Ore", 1
        elseif nLow:find("iron", 1, true) then return "Iron Ore", 2
        elseif nLow:find("silver", 1, true) then return "Silver Ore", 3
        elseif nLow:find("mithril", 1, true) then return "Mithril Ore", 4
        elseif nLow:find("eldrite", 1, true) then return "Eldrite Ore", 5
        else return "Rock", 0 end
    end

    local function treeCategoryName(inst)
        local tid = tostring((inst and inst:GetAttribute("TreeId")) or (inst and inst.Name) or ""):lower()
        if tid:find("pine", 1, true) then return "Pine"
        elseif tid:find("forest", 1, true) or tid:find("swamp_small", 1, true) then return "Elderwood"
        elseif tid:find("ancient", 1, true) or tid:find("swamp_big", 1, true) then return "Ancient"
        else return "Oak" end
    end

    local HERB_DISPLAY_NAMES = {
        moss       = "Moss",
        cotton     = "Cotton",
        vitalcap   = "Vitalcap",
        honeycomb  = "Honeycomb",
        pineroot   = "Pineroot",
        glowcap    = "Glowcap",
        emberthorn = "Emberthorn",
    }

    local function herbDisplayName(inst)
        local hid = tostring((inst and inst:GetAttribute("HerbId")) or (inst and tostring(inst.Name):gsub("^Herb_", "")) or ""):lower()
        if HERB_DISPLAY_NAMES[hid] then return HERB_DISPLAY_NAMES[hid] end
        local hd = getHerbData()
        local meta = type(hd) == "table" and hd.Herbs and hd.Herbs[hid]
        if type(meta) == "table" and type(meta.Name) == "string" and meta.Name ~= "" then
            return meta.Name
        end
        return hid ~= "" and (hid:sub(1, 1):upper() .. hid:sub(2)) or "Herb"
    end

    local function hasSelectedFilter(map)
        if type(map) ~= "table" then return false end
        for _, v in pairs(map) do
            if v then return true end
        end
        return false
    end

    local function canGatherNode(kind, inst)
        if kind == "Herb" then
            if hasSelectedFilter(S.gather.herbTargets) then
                local disp = herbDisplayName(inst)
                if not S.gather.herbTargets[disp] then
                    return false, nil
                end
            end
            if LocalPlayer:GetAttribute("ProfHerbalismLearned") == false then
                return false, "Learn Herbalism"
            end
            local hd = getHerbData()
            local herbId = tostring(inst:GetAttribute("HerbId") or inst.Name:gsub("^Herb_", "")):lower()
            local herbMeta = type(hd) == "table" and hd.Herbs and hd.Herbs[herbId]
            local reqLv = herbMeta and tonumber(herbMeta.Level) or 1
            if reqLv > 1 then
                local profData = getProfessionData()
                local xp = tonumber(LocalPlayer:GetAttribute("ProfHerbalismXP")) or 0
                local curLv = (type(profData) == "table" and type(profData.LevelFromXP) == "function")
                    and (select(1, profData.LevelFromXP(xp)) or 1)
                    or 1
                if curLv < reqLv then
                    return false, "Need Herb Lv." .. tostring(reqLv)
                end
            end
            return true, nil
        elseif kind == "Tree" or kind == "Ore" then
            if kind == "Ore" and hasSelectedFilter(S.gather.oreTargets) then
                local disp = oreDisplayName(inst)
                if not S.gather.oreTargets[disp] then
                    return false, nil
                end
            elseif kind == "Tree" and hasSelectedFilter(S.gather.treeTargets) then
                local cat = treeCategoryName(inst)
                if not S.gather.treeTargets[cat] then
                    return false, nil
                end
            end

            local gd = getGatherData()
            if type(gd) ~= "table" or type(gd.CanGather) ~= "function" then
                return true, nil
            end
            local myTier = getBestGatherToolTier(kind)
            local nodeTier = 0
            if kind == "Tree" then
                local tid = tostring(inst:GetAttribute("TreeId") or inst.Name)
                nodeTier = tonumber(gd.TreeTier and gd.TreeTier[tid]) or 1
            else
                local _, tier = oreDisplayName(inst)
                nodeTier = tier
            end
            local okCan, allowed = pcall(gd.CanGather, myTier, nodeTier)
            if okCan and allowed == false then
                local needToolTier = math.max(1, nodeTier - 1)
                local toolLabel = (kind == "Tree") and "Axe" or "Pickaxe"
                return false, ("Need Tier %d+ %s (now Tier %d)"):format(needToolTier, toolLabel, myTier)
            end
            return true, nil
        end
        return true, nil
    end

    local function setGatherStealth(on)
        if ClientCtx.isGroundedMovement and ClientCtx.isGroundedMovement() then on = false end
        if type(ClientCtx.setPhysicsHold) == "function" then
            ClientCtx.setPhysicsHold("Gather", on == true)
        end
        if type(ClientCtx.setNoclipOwner) == "function" then
            ClientCtx.setNoclipOwner("Gather", on == true)
        end
    end
    if type(ClientCtx.regCleanup) == "function" then
        ClientCtx.regCleanup(function() setGatherStealth(false) end)
    end

    local function findAggressiveHiveBees()
        local out = {}
        local hrp = getHRP()
        local myPos = hrp and hrp.Position
        local myUid = LocalPlayer and LocalPlayer.UserId
        if not myPos then return out end

        for _, m in ipairs(getAllMobs(140)) do
            local mt = tostring(m:GetAttribute("MobType") or m:GetAttribute("NPCType") or ""):lower()
            if mt == "bee" or m.Name:lower():find("^bee_") then
                local owner = m:GetAttribute("BeeOwner")
                local p = getModelPos(m)
                if p and ((myUid and owner == myUid) or (p - myPos).Magnitude <= 75) then
                    table.insert(out, { mob = m, dist = (p - myPos).Magnitude })
                end
            end
        end
        table.sort(out, function(a, b) return a.dist < b.dist end)
        return out
    end

    local function clearHiveBeesIfAny(waitSpawnSecs)
        if (waitSpawnSecs or 0) > 0 then
            local tWait = os.clock()
            while isAliveEpoch() and S.gather.enabled and not isGuardPaused() and (os.clock() - tWait) < waitSpawnSecs do
                if #findAggressiveHiveBees() > 0 then break end
                task.wait(0.08)
            end
        end

        local startAt = os.clock()
        local killed = 0
        while isAliveEpoch() and S.gather.enabled and not isGuardPaused() and (os.clock() - startAt) < 16 do
            local list = findAggressiveHiveBees()
            local first = list[1]
            if not first then break end
            setGatherStealth(false)
            local bee = first.mob
            QS.gatherStatus = ("Killing Bee (%d left)"):format(#list)
            local beeStart = os.clock()
            while isAliveEpoch() and S.gather.enabled and not isGuardPaused() and isMobAlive(bee) and (os.clock() - beeStart) < 10 do
                if type(ClientCtx.burstAttackTarget) == "function" then
                    ClientCtx.burstAttackTarget(bee)
                elseif type(ClientCtx.stepCombatAgainst) == "function" then
                    ClientCtx.stepCombatAgainst(bee)
                end
                task.wait(0.12)
            end
            if not isMobAlive(bee) then
                killed = killed + 1
            end
        end
        if killed > 0 or (ClientCtx.Combat and ClientCtx.Combat.holdTarget ~= nil) then
            if not S.farm.enabled and not S.quests.autoStoryQuest and type(ClientCtx.clearCombatHold) == "function" then
                ClientCtx.clearCombatHold()
            end
        end
        return killed
    end

    local RESOURCE_ZONE_ANCHORS = {
        Oak = { Vector3.new(1704, -75, 136) },
        Pine = { Vector3.new(1304, -74, 237), Vector3.new(1103, 52, 623) },
        Elderwood = { Vector3.new(-750, 86, -400) },
        Ancient = { Vector3.new(-1291, 88, -1120) },
        Rock = { Vector3.new(1940, -72, 84) },
        ["Copper Ore"] = { Vector3.new(1807, -76, -447) },
        ["Iron Ore"] = { Vector3.new(1274, -70, -72) },
        ["Silver Ore"] = { Vector3.new(1462, -48, -224) },
        ["Mithril Ore"] = { Vector3.new(-240, 60, 1884) },
        ["Eldrite Ore"] = { Vector3.new(-1048, 84, -221) },
        Moss            = { Vector3.new(1768, -64, 324), Vector3.new(1367, -85, 104) },
        Cotton          = { Vector3.new(1450, -78, 70), Vector3.new(970, -88, 85) },
        Vitalcap        = { Vector3.new(1504, -81, -63), Vector3.new(1686, 54, 849) },
        Honeycomb       = { Vector3.new(1915, -83, 121), Vector3.new(1760, -81, -45) },
        Pineroot        = { Vector3.new(1007, 50, 667), Vector3.new(1640, 66, 998) },
        Glowcap         = { Vector3.new(1431, 52, -468), Vector3.new(1300, 15, -800) },
        Emberthorn      = { Vector3.new(-276, 92, 877), Vector3.new(-200, 80, 1300) },
    }
    local lastTierWarnAt = 0
    local gatherAnchorIdx = 0

    local function collectGatherTargets(ignoreScanRange)
        local myPos = getHRP() and getHRP().Position
        if not myPos then return {}, nil end
        local maxD = ignoreScanRange and math.huge or (tonumber(S.gather.scanRange) or 1500)
        local now = os.clock()
        local list = {}
        local skipReason = nil

        local function pushNode(inst, kind, pp, isHoldResource, priorityBonus)
            if (gatherBlacklist[inst] or 0) > now then return end
            local pos = getPromptWorldPos(pp, inst)
            if not pos then return end
            local d = (pos - myPos).Magnitude
            if d > maxD then return end

            local allowed, reason = canGatherNode(kind, inst)
            if not allowed then
                skipReason = skipReason or reason
                return
            end

            local score = d + (priorityBonus or 0)
            -- Strongly favor finishing clusters within 120 studs instead of cross-map ping-pong
            if d <= 120 then
                score = score - 90
            end
            -- Prefer partially damaged nodes so we finish them instead of abandoning
            local hp = tonumber(inst:GetAttribute("Health"))
            if isHoldResource and hp and hp > 0 and hp <= 25 then
                score = score - 25
            end
            table.insert(list, {
                inst = inst,
                kind = kind,
                pos = pos,
                dist = d,
                score = score,
                prompt = pp,
                isHold = isHoldResource,
            })
        end

        if S.gather.harvestEnabled and S.gather.relicsDrops then
            for _, folderName in ipairs({ "RelicSpawns", "RaidSatchelDrops" }) do
                local f = Workspace:FindFirstChild(folderName)
                if f then
                    for _, item in ipairs(f:GetChildren()) do
                        local pp = findPromptIn(item)
                        if (pp and pp.Enabled) or item:IsA("BasePart") then
                            pushNode(item, folderName, pp, false, -350)
                        end
                    end
                end
            end
        end

        if S.gather.harvestEnabled and S.gather.coinChests then
            local decor = Workspace:FindFirstChild("EldforgeAddonsDecor")
            local chests = decor and decor:FindFirstChild("GoblinCoinChests")
            if chests then
                local srvNow = Workspace:GetServerTimeNow()
                for _, ch in ipairs(chests:GetChildren()) do
                    local readyAt = tonumber(ch:GetAttribute("ChestReadyAt")) or 0
                    if readyAt <= srvNow then
                        local pp = findPromptIn(ch)
                        if pp and pp.Enabled then
                            pushNode(ch, "CoinChest", pp, false, -140)
                        end
                    end
                end
            end
        end

        if S.gather.harvestEnabled and S.gather.herbs then
            local hf = Workspace:FindFirstChild("HerbNodes")
            if hf then
                for _, node in ipairs(hf:GetChildren()) do
                    local pp = findPromptIn(node)
                    if pp and pp.Enabled then
                        pushNode(node, "Herb", pp, false, -45)
                    end
                end
            end
        end

        local spawners = Workspace:FindFirstChild("Spawners")
        local res = spawners and spawners:FindFirstChild("Resources")
        if res then
            if S.gather.mineEnabled then
                local ores = res:FindFirstChild("Ores")
                if ores then
                    for _, ore in ipairs(ores:GetChildren()) do
                        local hp = tonumber(ore:GetAttribute("Health"))
                        if not hp or hp > 0 then
                            local pp = findPromptIn(ore)
                            if pp and pp.Enabled then
                                pushNode(ore, "Ore", pp, true, -10)
                            end
                        end
                    end
                end
            end
            if S.gather.chopEnabled then
                local trees = res:FindFirstChild("Trees")
                if trees then
                    for _, tr in ipairs(trees:GetChildren()) do
                        local hp = tonumber(tr:GetAttribute("Health"))
                        if not hp or hp > 0 then
                            local pp = findPromptIn(tr)
                            if pp and pp.Enabled then
                                pushNode(tr, "Tree", pp, true, 0)
                            end
                        end
                    end
                end
            end
        end

        table.sort(list, function(a, b) return a.score < b.score end)
        return list, skipReason
    end

    local function getTreeGatherParts(target)
        if target._treeParts then return target._treeParts end
        local parts = {}
        if target.inst:IsA("BasePart") then parts[1] = target.inst end
        for _, part in ipairs(target.inst:GetDescendants()) do
            if part:IsA("BasePart") and part.CanCollide then parts[#parts + 1] = part end
        end
        target._treeParts = parts
        return parts
    end

    local function treeBodyPadding()
        local root = getHRP()
        local size = root and root.Size
        return size and math.max(2.25, math.max(size.X,size.Y,size.Z)*0.5+0.75) or 2.25
    end

    local function isTreeGatherPositionClear(target, position)
        local pad = treeBodyPadding()
        for _, part in ipairs(getTreeGatherParts(target)) do
            if part.Parent and part.CanCollide then
                local p = part.CFrame:PointToObjectSpace(position)
                local half = part.Size * 0.5
                if math.abs(p.X) <= half.X + pad and math.abs(p.Y) <= half.Y + pad and math.abs(p.Z) <= half.Z + pad then return false end
            end
        end
        return true
    end

    local function treeStandDistance(target, promptPos, direction, y, preferred)
        local intervals = {}
        local pad = treeBodyPadding()
        for _, part in ipairs(getTreeGatherParts(target)) do
            if part.Parent and part.CanCollide then
                local o = part.CFrame:PointToObjectSpace(Vector3.new(promptPos.X,y,promptPos.Z))
                local d = part.CFrame:VectorToObjectSpace(direction)
                local half = part.Size * 0.5
                local enter, leave, intersects = -math.huge, math.huge, true
                for _, axis in ipairs({"X","Y","Z"}) do
                    local extent = half[axis] + pad
                    if math.abs(d[axis]) < 1e-8 then
                        if math.abs(o[axis]) > extent then intersects = false; break end
                    else
                        local a,b = (-extent-o[axis])/d[axis], (extent-o[axis])/d[axis]
                        if a > b then a,b=b,a end
                        enter,leave = math.max(enter,a),math.min(leave,b)
                        if enter > leave then intersects = false; break end
                    end
                end
                if intersects and leave >= 0 then intervals[#intervals+1] = {enter,leave} end
            end
        end
        table.sort(intervals,function(a,b)return a[1]<b[1]end)
        local distance = preferred
        for _, interval in ipairs(intervals) do
            if distance >= interval[1]-1e-5 and distance <= interval[2]+1e-5 then distance = interval[2]+0.2 end
        end
        return distance
    end

    local function computeTreeGatherStandCF(target, promptPos, maxAct, preferred)
        local root = getHRP()
        local toward = root and Vector3.new(root.Position.X-promptPos.X,0,root.Position.Z-promptPos.Z) or Vector3.new(0,0,1)
        if toward.Magnitude < 0.05 then toward = Vector3.new(0,0,1) end
        toward = toward.Unit
        local cached = target._treeStandCF
        if cached and (cached.Position-promptPos).Magnitude <= maxAct-0.6 and isTreeGatherPositionClear(target,cached.Position) then
            local offset = cached.Position-promptPos
            if offset.X*toward.X+offset.Z*toward.Z > 0 then return cached end
        end
        local hum = type(ClientCtx.getHum)=="function" and ClientCtx.getHum() or nil
        local groundOffset = math.max(3,(hum and hum.HipHeight or 0)+(root and root.Size and root.Size.Y*0.5 or 1))
        local rp = RaycastParams.new()
        rp.FilterType = Enum.RaycastFilterType.Exclude
        rp.FilterDescendantsInstances = {getChar(),target.inst}
        rp.RespectCanCollide = true
        local function groundY(x,z)
            -- Never stand on the tree's own roots, branches or canopy.
            local hit = Workspace:Raycast(Vector3.new(x,promptPos.Y+12,z),Vector3.new(0,-1200,0),rp)
            if hit and hit.Normal.Y >= 0.45 then return hit.Position.Y+groundOffset end
            return nil
        end
        local best,bestScore
        for i=0,7 do
            local angle = i*math.pi/4
            local c,s = math.cos(angle),math.sin(angle)
            local dir = Vector3.new(toward.X*c-toward.Z*s,0,toward.X*s+toward.Z*c)
            local distance,y = preferred,nil
            for _=1,3 do
                y = groundY(promptPos.X+dir.X*distance,promptPos.Z+dir.Z*distance)
                if not y then break end
                local nextDistance = treeStandDistance(target,promptPos,dir,y,preferred)
                if math.abs(nextDistance-distance)<0.05 then distance=nextDistance;break end
                distance = nextDistance
            end
            if y then
                y = groundY(promptPos.X+dir.X*distance,promptPos.Z+dir.Z*distance)
                if y then
                    local position = Vector3.new(promptPos.X+dir.X*distance,y,promptPos.Z+dir.Z*distance)
                    if (position-promptPos).Magnitude <= maxAct-0.8 and isTreeGatherPositionClear(target,position) then
                        local score = root and (position-root.Position).Magnitude or distance
                        if not bestScore or score<bestScore then
                            best,bestScore = CFrame.lookAt(position,Vector3.new(promptPos.X,y,promptPos.Z)),score
                        end
                    end
                end
            end
        end
        target._treeStandCF = best
        return best
    end

    local function computeGatherStandCF(target)
        local grounded = ClientCtx.isGroundedMovement and ClientCtx.isGroundedMovement()
        local pp = target.prompt
        local maxAct = (pp and pp.MaxActivationDistance) or 8
        local safeDist = math.clamp(maxAct * 0.55, 2.2, 4.8)
        local p = getPromptWorldPos(pp,target.inst) or target.pos
        if target.kind=="Tree" and (grounded or not S.gather.stealthUnder) then
            return computeTreeGatherStandCF(target,p,maxAct,safeDist)
        end
        if S.gather.stealthUnder and not grounded then
            return CFrame.new(p.X, p.Y - math.min(4.2, safeDist), p.Z)
        end
        local hrp = getHRP()
        local dir = hrp and Vector3.new(hrp.Position.X - p.X, 0, hrp.Position.Z - p.Z) or Vector3.new(0, 0, 1)
        if dir.Magnitude < 0.05 then dir = Vector3.new(0, 0, 1) end
        dir = dir.Unit
        local standXZ = p + dir * safeDist
        local gy = findGroundY(standXZ.X, standXZ.Z, p.Y + 10)
        if math.abs(gy - p.Y) > 8 then
            gy = p.Y + 0.5
        end
        local standPos = Vector3.new(standXZ.X, gy, standXZ.Z)
        return CFrame.lookAt(standPos, Vector3.new(p.X, gy, p.Z))
    end
    ClientCtx.computeGatherStandCF = computeGatherStandCF
    ClientCtx.isTreeGatherPositionClear = isTreeGatherPositionClear

    spawnLoop("AutoGather", function()
        S.gather.enabled = (S.gather.mineEnabled == true) or (S.gather.chopEnabled == true) or (S.gather.harvestEnabled == true)
        if not S.gather.enabled or isGuardPaused() then
            setGatherStealth(false)
            QS.gatherStatus = S.gather.enabled and "Paused" or "Idle"
            task.wait(0.35)
            return
        end
        if not isLocalAlive() then
            setGatherStealth(false)
            QS.gatherStatus = "Dead / Respawning"
            task.wait(0.3)
            return
        end

        -- Kill any angry hive bees chasing us BEFORE chopping trees / mining / moving to next node
        if #findAggressiveHiveBees() > 0 then
            clearHiveBeesIfAny(0)
            task.wait(0.1)
            return
        end

        local nodes, skipReason = collectGatherTargets(false)
        if #nodes == 0 and not skipReason then
            -- Cross-map fallback: travel even > 1500 studs to reach filtered trees/ores (Pine, Mithril, Eldrite, etc.)
            nodes, skipReason = collectGatherTargets(true)
        end
        local target = nodes[1]
        if not target then
            setGatherStealth(false)
            if skipReason then
                QS.gatherStatus = "Waiting (" .. skipReason .. ")"
                if (os.clock() - lastTierWarnAt) >= 15 and skipReason:find("Need Tier", 1, true) then
                    lastTierWarnAt = os.clock()
                    notify("Auto Gather", skipReason, 4)
                end
                task.wait(0.6)
                return
            end

            -- StreamingEnabled fallback: move toward a known biome anchor matching selected tree/ore filters
            local anchors = {}
            if S.gather.chopEnabled and hasSelectedFilter(S.gather.treeTargets) then
                for cat, on in pairs(S.gather.treeTargets) do
                    if on and RESOURCE_ZONE_ANCHORS[cat] then
                        for _, pos in ipairs(RESOURCE_ZONE_ANCHORS[cat]) do table.insert(anchors, pos) end
                    end
                end
            end
            if S.gather.mineEnabled and hasSelectedFilter(S.gather.oreTargets) then
                for ore, on in pairs(S.gather.oreTargets) do
                    if on and RESOURCE_ZONE_ANCHORS[ore] then
                        for _, pos in ipairs(RESOURCE_ZONE_ANCHORS[ore]) do table.insert(anchors, pos) end
                    end
                end
            end
            if S.gather.harvestEnabled and S.gather.herbs and hasSelectedFilter(S.gather.herbTargets) then
                for herb, on in pairs(S.gather.herbTargets) do
                    if on and RESOURCE_ZONE_ANCHORS[herb] then
                        for _, pos in ipairs(RESOURCE_ZONE_ANCHORS[herb]) do table.insert(anchors, pos) end
                    end
                end
            end
            if #anchors > 0 then
                gatherAnchorIdx = (gatherAnchorIdx % #anchors) + 1
                local anchorPos = anchors[gatherAnchorIdx]
                local hrpCur = getHRP()
                if hrpCur and (hrpCur.Position - anchorPos).Magnitude > 140 then
                    QS.gatherStatus = ("Traveling -> biome (%.0fm)"):format((hrpCur.Position - anchorPos).Magnitude)
                    local gy = findGroundY(anchorPos.X, anchorPos.Z, anchorPos.Y + 40)
                    moveToCFrame(CFrame.new(anchorPos.X, gy + 2, anchorPos.Z), not S.gather.glideNodes, function()
                        return S.gather.enabled and not isGuardPaused()
                    end)
                    task.wait(0.4)
                    return
                end
            end

            QS.gatherStatus = "Scanning (no nodes)"
            task.wait(0.6)
            return
        end

        if not S.farm.enabled and not S.quests.autoStoryQuest and type(ClientCtx.clearCombatHold) == "function" then
            ClientCtx.clearCombatHold()
        end

        QS.gatherStatus = ("Moving -> %s (%.0fm)"):format(tostring(target.inst.Name), target.dist)
        local destCF = computeGatherStandCF(target)
        if not destCF then
            gatherBlacklist[target.inst] = os.clock()+20
            QS.gatherStatus = "No safe position outside tree"
            setGatherStealth(false)
            task.wait(0.2)
            return
        end
        local okMove = moveToCFrame(destCF, not S.gather.glideNodes, function()
            return S.gather.enabled and not isGuardPaused()
        end)
        if not okMove or not S.gather.enabled or isGuardPaused() or not target.inst.Parent then
            setGatherStealth(false)
            task.wait(0.15)
            return
        end

        local livePos = getPromptWorldPos(target.prompt, target.inst)
        local maxAct = (target.prompt and target.prompt.MaxActivationDistance) or 8
        local hrpNow = getHRP()
        local treeOutside = target.kind=="Tree" and (ClientCtx.isGroundedMovement() or not S.gather.stealthUnder)
        if livePos and hrpNow and ((hrpNow.Position - livePos).Magnitude > (maxAct - 0.3)
            or (treeOutside and not isTreeGatherPositionClear(target,hrpNow.Position))) then
            -- Re-snap closer if target shifted slightly
            local retryCF = computeGatherStandCF(target)
            if retryCF then
                moveToCFrame(retryCF, not S.gather.glideNodes, function()
                    return S.gather.enabled and not isGuardPaused()
                end)
            end
            hrpNow = getHRP()
            livePos = getPromptWorldPos(target.prompt, target.inst)
            if not retryCF or (livePos and hrpNow and ((hrpNow.Position - livePos).Magnitude > maxAct
                or (treeOutside and not isTreeGatherPositionClear(target,hrpNow.Position)))) then
                gatherBlacklist[target.inst] = os.clock() + 15
                setGatherStealth(false)
                task.wait(0.1)
                return
            end
        end

        if S.gather.stealthUnder then
            setGatherStealth(true)
        else
            setGatherStealth(false)
        end

        if target.prompt and target.prompt.Parent and target.prompt.Enabled then
            local pp = target.prompt
            if target.isHold then
                local startHp = tonumber(target.inst:GetAttribute("Health")) or 20
                local lastHp = startHp
                local t0 = os.clock()
                local lastDropAt = t0
                pcall(function() pp:InputHoldBegin() end)
                while isAliveEpoch() and S.gather.enabled and not isGuardPaused() and target.inst.Parent do
                    local hpNow = tonumber(target.inst:GetAttribute("Health"))
                    local now = os.clock()
                    if hpNow and hpNow <= 0 then break end
                    if not pp.Enabled then break end
                    if hpNow and hpNow < lastHp then
                        lastHp = hpNow
                        lastDropAt = now
                    end
                    QS.gatherStatus = ("%s %s (%d HP)"):format(target.kind == "Ore" and "Mining" or "Chopping", target.inst.Name, math.ceil(hpNow or 0))
                    -- Stall guard: if node takes no damage for 4.2s, abort & blacklist
                    if (now - lastDropAt) > 4.2 or (now - t0) > 45 then
                        if lastHp >= startHp then
                            gatherBlacklist[target.inst] = now + 30
                        end
                        break
                    end
                    local hrp = getHRP()
                    local curPos = getPromptWorldPos(pp, target.inst) or target.pos
                    if hrp then
                        if S.gather.stealthUnder and not ClientCtx.isGroundedMovement() then
                            hrp.AssemblyLinearVelocity = Vector3.zero
                            hrp.AssemblyAngularVelocity = Vector3.zero
                        end
                        if (hrp.Position - curPos).Magnitude > (maxAct - 0.6)
                            or (treeOutside and not isTreeGatherPositionClear(target,hrp.Position)) then
                            local recoveryCF = computeGatherStandCF(target)
                            if not recoveryCF then gatherBlacklist[target.inst]=now+20;break end
                            if treeOutside or ClientCtx.isGroundedMovement() then
                                if not moveToCFrame(recoveryCF, not S.gather.glideNodes, function()
                                    return S.gather.enabled and not isGuardPaused()
                                end) then break end
                            else
                                hrp.CFrame = recoveryCF
                            end
                        end
                    end
                    task.wait(0.18)
                end
                pcall(function() pp:InputHoldEnd() end)
                local endHp = tonumber(target.inst:GetAttribute("Health"))
                if not target.inst.Parent or not pp.Enabled or (endHp and endHp < startHp) then
                    QS.nodesGathered = QS.nodesGathered + 1
                else
                    gatherBlacklist[target.inst] = os.clock() + 20
                end
            else
                QS.gatherStatus = ("Gathering %s"):format(target.inst.Name)
                local holdDur = math.min((pp.HoldDuration or 0.35) + 0.15, 3.0)
                triggerPrompt(pp, holdDur)
                task.wait(0.12)
                -- Verify collection; if prompt still enabled, try pure hold once
                if target.inst.Parent and pp.Parent and pp.Enabled then
                    pcall(function() pp:InputHoldBegin() end)
                    local t0 = os.clock()
                    while isAliveEpoch() and S.gather.enabled and not isGuardPaused() and target.inst.Parent and pp.Parent and pp.Enabled and (os.clock() - t0) < (holdDur + 0.4) do
                        if S.gather.stealthUnder and not (ClientCtx.isGroundedMovement and ClientCtx.isGroundedMovement()) then
                            local hrp = getHRP()
                            if hrp then
                                hrp.AssemblyLinearVelocity = Vector3.zero
                                hrp.AssemblyAngularVelocity = Vector3.zero
                            end
                        end
                        task.wait(0.1)
                    end
                    pcall(function() pp:InputHoldEnd() end)
                end
                local collected = (not target.inst.Parent)
                    or (not pp.Parent)
                    or (not pp.Enabled)
                    or (target.kind == "CoinChest" and (tonumber(target.inst:GetAttribute("ChestReadyAt")) or 0) > Workspace:GetServerTimeNow())
                if collected then
                    if target.kind == "CoinChest" then
                        QS.chestsLooted = QS.chestsLooted + 1
                    else
                        QS.nodesGathered = QS.nodesGathered + 1
                        local herbId = tostring(target.inst:GetAttribute("HerbId") or ""):lower()
                        if target.kind == "Herb" and (herbId == "honeycomb" or target.inst.Name:lower():find("honeycomb", 1, true)) then
                            setGatherStealth(false)
                            clearHiveBeesIfAny(0.9)
                        end
                    end
                else
                    gatherBlacklist[target.inst] = os.clock() + 20
                end
            end
        elseif target.inst:IsA("BasePart") and type(firetouchinterest) == "function" then
            local hrp = getHRP()
            if hrp then
                pcall(firetouchinterest, hrp, target.inst, 0)
                task.wait(0.05)
                pcall(firetouchinterest, hrp, target.inst, 1)
                QS.nodesGathered = QS.nodesGathered + 1
            end
        else
            gatherBlacklist[target.inst] = os.clock() + 15
        end

        setGatherStealth(false)
        task.wait(0.12)
    end)

    function ClientCtx.collectAllReadyCoinChestsNow()
        local hrp = getHRP()
        if not hrp then return end
        local origCF = hrp.CFrame
        local decor = Workspace:FindFirstChild("EldforgeAddonsDecor")
        local chests = decor and decor:FindFirstChild("GoblinCoinChests")
        if not chests then
            notify("Coin Chests", "No coin chests found in this area.", 3)
            return
        end
        local srvNow = Workspace:GetServerTimeNow()
        local count = 0
        for _, ch in ipairs(chests:GetChildren()) do
            if not isAliveEpoch() then break end
            local readyAt = tonumber(ch:GetAttribute("ChestReadyAt")) or 0
            local pp = findPromptIn(ch)
            if readyAt <= srvNow and pp and pp.Enabled then
                local pos = getPromptWorldPos(pp, ch)
                if pos then
                    local gy = findGroundY(pos.X, pos.Z, pos.Y + 8)
                    if math.abs(gy - pos.Y) > 8 then gy = pos.Y + 0.5 end
                    moveToCFrame(CFrame.new(pos.X, gy, pos.Z + 2), not S.ui.safeGlide)
                    task.wait(0.1)
                    triggerPrompt(pp, math.min((pp.HoldDuration or 0.5) + 0.15, 1.5))
                    count = count + 1
                    QS.chestsLooted = QS.chestsLooted + 1
                    task.wait(0.12)
                end
            end
        end
        moveToCFrame(origCF, not S.ui.safeGlide)
        notify("Coin Chests", count > 0 and ("Collected %d ready coin %s."):format(count, count == 1 and "chest" or "chests") or "No ready coin chests to collect.", 3.5)
    end
end)() end
