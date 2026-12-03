-- ============================================================================
-- BEVERLY HUB: ELDFORGE — 06 AUTO STORY QUESTS, GUILD BOARD, BOUNTY & GATHER
-- ============================================================================
do
    local S                  = EldforgeHub.S
    local ELD                = EldforgeHub.ELD
    local isAliveEpoch       = EldforgeHub.isAliveEpoch
    local regConn            = EldforgeHub.regConn
    local spawnLoop          = EldforgeHub.spawnLoop
    local getChar            = EldforgeHub.getChar
    local getHRP             = EldforgeHub.getHRP
    local getModelPos        = EldforgeHub.getModelPos
    local isMobAlive         = EldforgeHub.isMobAlive
    local getMobDisplayName  = EldforgeHub.getMobDisplayName
    local getAllMobs          = EldforgeHub.getAllMobs
    local isLocalAlive       = EldforgeHub.isLocalAlive
    local getAddonRemote     = EldforgeHub.getAddonRemote
    local getPlayerDataFolder= EldforgeHub.getPlayerDataFolder
    local getStatVal         = EldforgeHub.getStatVal
    local findGroundY        = EldforgeHub.findGroundY
    local moveToCFrame       = EldforgeHub.moveToCFrame
    local triggerPrompt      = EldforgeHub.triggerPrompt
    local notify             = EldforgeHub.notify

    EldforgeHub.QuestsState = {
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
    }
    local QS = EldforgeHub.QuestsState

    -- Known item drop / resource sources for HaveItem quest objectives
    local ITEM_SOURCE_MAP = {
        slime_gel        = { kind = "Mob", target = "Slime" },
        raccoon_tail     = { kind = "Mob", target = "Raccoon" },
        wolf_fang        = { kind = "Mob", target = "Wolf" },
        goblin_ear       = { kind = "Mob", target = "Goblin Warrior" },
        boar_hide        = { kind = "Mob", target = "Boar" },
        bear_pelt        = { kind = "Mob", target = "Bear" },
        mosquito_needle  = { kind = "Mob", target = "Mosquito" },
        mantis_blade     = { kind = "Mob", target = "Mantis" },
        elite_silk       = { kind = "Mob", target = "Elite Spider" },
        pine_log         = { kind = "Tree", target = "Tree" },
        herb_moss        = { kind = "Herb", target = "Herb_moss" },
        herb_vitalcap    = { kind = "Herb", target = "Herb_vitalcap" },
        herb_pineroot    = { kind = "Herb", target = "Herb_pineroot" },
        herb_glowcap     = { kind = "Herb", target = "Herb_glowcap" },
        herb_cotton      = { kind = "Herb", target = "Herb_cotton" },
        herb_honeycomb   = { kind = "Herb", target = "Bee" },
    }

    -- Zone / NPC coordinate fallback table if NPC isn't streamed yet
    local NPC_ZONE_FALLBACK = {
        ["Bram the Guildmaster"] = Vector3.new(1657, -36, 375),
        ["Old Corvin"]           = Vector3.new(1791, -78, 217),
        ["Fern Mossgrove"]       = Vector3.new(1810, -73, 114),
        ["Captain Halvard"]      = Vector3.new(1670, -36, 320),
        ["Tobin the Stable Master"] = Vector3.new(2147, -80, 78),
        ["Nils Netmender"]       = Vector3.new(1938, -76, 42),
        ["Greta Ashford"]        = Vector3.new(1697, -19, 344),
        ["Joren Thorne"]         = Vector3.new(1695, -18, 404),
        ["Farmer Hollis"]        = Vector3.new(1997, -81, 156),
        ["Dorn Stonebeard"]      = Vector3.new(1770, -78, 190),
        ["Scout Wren"]           = Vector3.new(1313, -86, -358),
        ["Hunter Kael"]          = Vector3.new(1317, 37, 567),
        ["Rook the Trapper"]     = Vector3.new(1311, 36, 556),
        ["Hayato the Ronin"]     = Vector3.new(1377, -12, 330),
        ["Foreman Gritt"]        = Vector3.new(33, 55, 1562),
        ["Corran Vale"]          = Vector3.new(-1463, 745, -208),
        ["Mother Hesper"]        = Vector3.new(-822, 91, 104),
        ["Gravekeeper Mott"]     = Vector3.new(-1158, 78, -1676),
    }

    -- Cache RojoShared.SideQuestData cleanly
    local _sqData = nil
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

    function EldforgeHub.getStoryQuestOptions()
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

    -- SideQuests.OnClientEvent marker cache
    local activeNpcMarkers = {}
    do
        local sqEv = getAddonRemote("SideQuests")
        if sqEv and sqEv:IsA("RemoteEvent") then
            regConn(sqEv.OnClientEvent:Connect(function(kind, payload)
                if not isAliveEpoch() then return end
                if kind == "Markers" and type(payload) == "table" then
                    activeNpcMarkers = payload
                elseif kind == "QuestDone" then
                    QS.storyObjText = "Quest Completed!"
                end
            end))
        end
    end

    -- Move to NPC (live Interactive.NPCs first, fallback coordinate + terrain raycast)
    local function travelToNPC(npcName)
        if type(EldforgeHub.clearCombatHold) == "function" then
            EldforgeHub.clearCombatHold()
        end
        local inter = Workspace:FindFirstChild("Interactive")
        local npcs = inter and inter:FindFirstChild("NPCs")
        local npc = npcs and npcs:FindFirstChild(npcName)
        if npc then
            local ok, pv = pcall(function() return npc:GetPivot() end)
            if ok and pv then
                moveToCFrame(pv * CFrame.new(0, 0, -4.5), not S.ui.safeGlide)
                return true
            end
        end
        local fb = NPC_ZONE_FALLBACK[npcName]
        if fb then
            local y = findGroundY(fb.X, fb.Z, fb.Y + 250)
            moveToCFrame(CFrame.new(fb.X, y, fb.Z), not S.ui.safeGlide)
            task.wait(0.25)
            -- Check again after streaming in
            npc = npcs and npcs:FindFirstChild(npcName)
            if npc then
                local ok, pv = pcall(function() return npc:GetPivot() end)
                if ok and pv then
                    moveToCFrame(pv * CFrame.new(0, 0, -4.5), not S.ui.safeGlide)
                end
            end
            return true
        end
        return false
    end

    local function findPromptIn(inst)
        if not inst then return nil end
        if inst:IsA("ProximityPrompt") then return inst end
        return inst:FindFirstChildWhichIsA("ProximityPrompt", true)
    end

    -- ========================================================================
    -- AUTO GUILD BOARD & BOSS BOUNTY
    -- ========================================================================
    local lastGuildPoll = 0
    local lastBountyPoll = 0

    local function pollGuildBoard(forceAccept)
        local gbFn = getAddonRemote("GuildBoardFn")
        if not gbFn or not gbFn:IsA("RemoteFunction") then return nil end

        local ok, st = pcall(function() return gbFn:InvokeServer("State") end)
        if not ok or type(st) ~= "table" then return nil end

        QS.guildRank  = tostring(st.Rank or "?")
        QS.guildDone  = tonumber(st.Done) or 0
        QS.guildTotal = tonumber(st.Total) or 0

        if type(st.Promo) == "table" then
            if st.Promo.Status == "active" then
                local pm = tostring(st.Promo.Mob or "")
                EldforgeHub.Combat.activeHuntMob = pm
                QS.activeHuntText = "PROMO: " .. pm
                return pm, st
            elseif st.Promo.Status == "ready" and (S.quests.autoAcceptPromo or forceAccept) then
                local okP, resP = pcall(function() return gbFn:InvokeServer("AcceptPromo") end)
                if okP and resP then
                    notify("Guild Board", "Accepted Promotion Trial: " .. tostring(st.Promo.Mob), 4)
                    EldforgeHub.Combat.activeHuntMob = tostring(st.Promo.Mob or "")
                    QS.activeHuntText = "PROMO: " .. tostring(st.Promo.Mob or "")
                    return tostring(st.Promo.Mob or ""), st
                end
            end
        end

        local hunts = type(st.Hunts) == "table" and st.Hunts or {}
        for _, h in ipairs(hunts) do
            if type(h) == "table" and h.Status == "active" then
                local hm = tostring(h.Mob or h.Target or "")
                EldforgeHub.Combat.activeHuntMob = hm
                QS.activeHuntText = ("%s (%d/%d)"):format(hm, tonumber(h.Progress) or 0, tonumber(h.Count) or 1)
                return hm, st
            end
        end

        EldforgeHub.Combat.activeHuntMob = nil
        QS.activeHuntText = "Idle"
        local bestHunt = nil
        for _, h in ipairs(hunts) do
            if type(h) == "table" and (h.Status == "open" or h.Status == "available" or h.Status == "ready" or h.Status == nil) then
                local pref = S.quests.preferHuntType
                local allow = true
                if pref == "Non-Boss Only" and h.Boss then allow = false end
                if pref == "Boss Only" and not h.Boss then allow = false end
                if allow and h.Status ~= "done" and h.Status ~= "locked" and h.Status ~= "soon" then
                    bestHunt = h
                    break
                end
            end
        end

        if bestHunt and bestHunt.Id then
            local okA = pcall(function() return gbFn:InvokeServer("Accept", bestHunt.Id) end)
            if okA then
                local hm = tostring(bestHunt.Mob or bestHunt.Id)
                EldforgeHub.Combat.activeHuntMob = hm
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
            EldforgeHub.Combat.activeBountyMob = nil
            QS.bountyText = "Claimed"
        elseif st.state == "offer" then
            local okA, res = pcall(function() return bbFn:InvokeServer("Accept") end)
            if okA and type(res) == "table" then
                local mob = tostring(res.mob or res.boss or st.mob or "")
                EldforgeHub.Combat.activeBountyMob = (mob ~= "") and mob or nil
                QS.bountyText = "Accepted: " .. (mob ~= "" and mob or "Bounty")
                notify("Boss Bounty", "Accepted Boss Bounty: " .. tostring(mob), 3.5)
            end
        elseif st.state == "active" then
            local mob = tostring(st.mob or st.boss or "")
            EldforgeHub.Combat.activeBountyMob = (mob ~= "") and mob or nil
            QS.bountyText = mob ~= "" and ("Active: " .. mob) or "Active"
        else
            EldforgeHub.Combat.activeBountyMob = nil
            QS.bountyText = tostring(st.state or "Cooldown")
        end
    end

    -- ========================================================================
    -- AUTO STORY & SIDE QUEST ENGINE HELPERS
    -- ========================================================================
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

    local function getActiveQuestObjectives()
        local out = {}
        local pd = getPlayerDataFolder()
        local qf = pd and pd:FindFirstChild("Quests")
        if not qf then return out end

        for _, qFolder in ipairs(qf:GetChildren()) do
            local reqVal = qFolder:FindFirstChild("RequirementsJSON")
            local isComp = qFolder:FindFirstChild("IsCompleted")
            if reqVal and reqVal:IsA("StringValue") then
                local ok, reqs = pcall(HttpService.JSONDecode, HttpService, reqVal.Value)
                if ok and type(reqs) == "table" then
                    for _, obj in ipairs(reqs) do
                        if type(obj) == "table" then
                            local prog = tonumber(obj.Progress) or 0
                            local goal = math.max(tonumber(obj.Goal) or tonumber(obj.Amount) or 1, 1)
                            if prog < goal then
                                table.insert(out, {
                                    questName = qFolder.Name,
                                    completed = isComp and isComp.Value == true,
                                    kind      = tostring(obj.Type or "KillEnemy"),
                                    target    = tostring(obj.Target or ""),
                                    text      = tostring(obj.Text or obj.Target or qFolder.Name),
                                    prog      = prog,
                                    goal      = goal,
                                })
                            end
                        end
                    end
                end
            end
        end
        return out
    end

    -- Find and fight a specific mob by MobType / Name cleanly
    local function fightMobType(mobTypeName)
        if not mobTypeName or mobTypeName == "" then return false end
        local low = mobTypeName:lower()
        local hrp = getHRP()
        if not hrp then return false end

        local bestMob, bestD = nil, math.huge
        for _, m in ipairs(getAllMobs(3000)) do
            local mt = tostring(m:GetAttribute("MobType") or m.Name):lower()
            local dn = getMobDisplayName(m):lower()
            if mt == low or dn == low or mt:find(low, 1, true) then
                local p = getModelPos(m)
                if p then
                    local d = (p - hrp.Position).Magnitude
                    if d < bestD then bestD = d; bestMob = m end
                end
            end
        end

        if not bestMob then
            if not S.farm.enabled and type(EldforgeHub.clearCombatHold) == "function" then
                EldforgeHub.clearCombatHold()
            end
            -- If mob isn't spawned nearby, glide toward its matching zone center
            for _, z in ipairs(ELD.ZONES) do
                if z.name == "Hearthvale" and (low == "slime" or low == "raccoon" or low == "calf") then
                    moveToCFrame(CFrame.new(z.center.X, findGroundY(z.center.X, z.center.Z, 400), z.center.Z), not S.ui.safeGlide)
                    break
                elseif z.name == "GoblinWarrens" and low:find("goblin") then
                    moveToCFrame(CFrame.new(z.center.X, findGroundY(z.center.X, z.center.Z, 400), z.center.Z), not S.ui.safeGlide)
                    break
                elseif z.name == "Fangwood" and (low == "boar" or low == "wolf" or low == "bear" or low == "tiger" or low == "buffalo") then
                    moveToCFrame(CFrame.new(z.center.X, findGroundY(z.center.X, z.center.Z, 400), z.center.Z), not S.ui.safeGlide)
                    break
                end
            end
            return false
        end

        if type(EldforgeHub.stepCombatAgainst) == "function" then
            EldforgeHub.stepCombatAgainst(bestMob)
        elseif type(EldforgeHub.fireCombatRotation) == "function" then
            EldforgeHub.fireCombatRotation(bestMob)
        end
        return true
    end

    -- Collect nearest spot from Workspace._SideQuestSpots
    local function handleSideQuestSpots()
        local spots = Workspace:FindFirstChild("_SideQuestSpots")
        if not spots then return false end
        local hrp = getHRP()
        if not hrp then return false end

        local bestModel, bestPP, bestD = nil, nil, math.huge
        for _, child in ipairs(spots:GetChildren()) do
            local pp = findPromptIn(child)
            local p = getModelPos(child)
            if p and pp and pp.Enabled then
                local d = (p - hrp.Position).Magnitude
                if d < bestD then bestD = d; bestModel = child; bestPP = pp end
            end
        end

        if bestModel and bestPP then
            if not S.farm.enabled and type(EldforgeHub.clearCombatHold) == "function" then
                EldforgeHub.clearCombatHold()
            end
            local p = getModelPos(bestModel)
            moveToCFrame(CFrame.new(p + Vector3.new(0, 2, 3)), not S.ui.safeGlide)
            task.wait(0.15)
            triggerPrompt(bestPP, math.min(bestPP.HoldDuration or 0.5, 1.5))
            return true
        end
        return false
    end

    -- Talk & Accept/Begin offer from a SideQuest NPC
    local function talkAndAcceptSideQuest(npcName, specificQuestId)
        local sqFn = getAddonRemote("SideQuestsFn")
        if not sqFn or not sqFn:IsA("RemoteFunction") then return false, "No SideQuestsFn" end

        travelToNPC(npcName)
        task.wait(0.2)
        local ok, dlg = pcall(function() return sqFn:InvokeServer("Talk", npcName) end)
        if not ok or type(dlg) ~= "table" then
            return false, "Talk failed"
        end
        if dlg.Kind == "Offer" and S.quests.autoAcceptQuests then
            local qid = dlg.QuestId or specificQuestId
            if qid then
                local okA, resA = pcall(function() return sqFn:InvokeServer("Accept", qid) end)
                if okA and type(resA) == "table" and resA.Ok then
                    notify("Auto Story Quest", "Accepted: " .. tostring(dlg.Title or qid), 3)
                    return true, "Accepted " .. tostring(qid)
                end
            end
        elseif dlg.Kind == "Begin" and S.quests.autoMiniEvents then
            local qid = dlg.QuestId or specificQuestId
            if qid then
                local okB, resB = pcall(function() return sqFn:InvokeServer("Begin", qid) end)
                if okB and type(resB) == "table" and resB.Ok then
                    notify("Auto Story Quest", "Started: " .. tostring(dlg.Title or qid), 3)
                    return true, "Started " .. tostring(qid)
                end
            end
        end
        return false, tostring(dlg.Kind or "None")
    end

    function EldforgeHub.acceptSpecificStoryQuest(optionLabel)
        local qid = tostring(optionLabel or ""):match("%(([^%)]+)%)$") or tostring(optionLabel or "")
        local sqd = getSideQuestData()
        local q = sqd and sqd.Quests and sqd.Quests[qid]
        if not q then
            notify("Story Quest", "Select a valid Story Quest first", 3)
            return
        end
        local prevAccept, prevBegin = S.quests.autoAcceptQuests, S.quests.autoMiniEvents
        S.quests.autoAcceptQuests = true
        S.quests.autoMiniEvents = true
        local ok, msg = talkAndAcceptSideQuest(q.Giver, q.Id or qid)
        S.quests.autoAcceptQuests, S.quests.autoMiniEvents = prevAccept, prevBegin
        if not ok then
            notify("Story Quest", ("%s (%s): %s"):format(tostring(q.Name), tostring(q.Giver), tostring(msg)), 4)
        end
    end

    function EldforgeHub.completeTutorialStepNow()
        local adv = getAddonRemote("AdventurerFn")
        if not adv then
            notify("Tutorial", "AdventurerFn remote not found", 3)
            return
        end
        local okS, st = pcall(function() return adv:InvokeServer("State") end)
        if okS and type(st) == "table" then
            QS.tutorialStep = tostring(st.tutorial or "?")
            QS.registered   = st.registered == true
            if not st.registered or st.tutorial == "toBram" then
                travelToNPC("Bram the Guildmaster")
                pcall(function() adv:InvokeServer("Register") end)
                notify("Tutorial", "Registered with Bram the Guildmaster!", 3)
            elseif st.tutorial == "toBoard" then
                pollGuildBoard(true)
            else
                pcall(function() adv:InvokeServer("Done") end)
                notify("Tutorial", "Triggered AdventurerFn Done!", 3)
            end
        end
    end

    -- Legacy alias kept cleanly
    EldforgeHub.registerTutorialGuildNow = EldforgeHub.completeTutorialStepNow

    -- Main Auto Story Quest & Guild / Bounty Coordination Loop
    local lastStoryNpcCheck = 0
    local storyCursorIdx = 1

    spawnLoop("StoryAndGuildLoop", function()
        local now = os.clock()

        -- 1. Independent Guild Board / Boss Bounty toggles (if enabled directly)
        if S.quests.autoGuildBoard and not S.quests.autoStoryQuest then
            if (now - lastGuildPoll) >= 4.0 then
                lastGuildPoll = now
                pollGuildBoard(false)
            end
        elseif not S.quests.autoGuildBoard and not S.quests.autoStoryQuest then
            EldforgeHub.Combat.activeHuntMob = nil
        end

        if S.quests.autoBossBounty then
            if (now - lastBountyPoll) >= 5.0 then
                lastBountyPoll = now
                pollBossBounty()
            end
        else
            EldforgeHub.Combat.activeBountyMob = nil
        end

        -- 2. Master Auto Story / Main Quest Loop
        if not S.quests.autoStoryQuest or EldforgeHub.Combat.playerGuardPaused then
            if not S.quests.autoStoryQuest then
                QS.storyQuestName = "Idle"
                QS.storyObjText = "Off"
            end
            if not S.farm.enabled and type(EldforgeHub.clearCombatHold) == "function" then
                EldforgeHub.clearCombatHold()
            end
            task.wait(0.4)
            return
        end
        if not isLocalAlive() then
            if not S.farm.enabled and type(EldforgeHub.clearCombatHold) == "function" then
                EldforgeHub.clearCombatHold()
            end
            task.wait(0.3)
            return
        end

        local mode = S.quests.storyMode
        local allowTutorial = (mode == "Auto All (Tutorial + Story + Guild)" or mode == "Tutorial Only")
        local allowStory    = (mode == "Auto All (Tutorial + Story + Guild)" or mode == "Story / Side Quests Only")
        local allowGuild    = (mode == "Auto All (Tutorial + Story + Guild)" or mode == "Guild Hunts Only")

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
                            if not S.farm.enabled and type(EldforgeHub.clearCombatHold) == "function" then
                                EldforgeHub.clearCombatHold()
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

        -- Phase B: Active Interact Spots (_SideQuestSpots)
        if S.quests.autoInteractSpots and handleSideQuestSpots() then
            QS.storyQuestName = "Side Quest Spot"
            QS.storyObjText = "Interacting with quest spot"
            task.wait(0.25)
            return
        end

        -- Phase C: Active Quests from PlayerData.Quests
        local activeObjs = getActiveQuestObjectives()
        if #activeObjs > 0 then
            local obj = activeObjs[1]
            QS.storyQuestName = obj.questName
            QS.storyObjText   = ("%s: %s (%d/%d)"):format(obj.kind, obj.text, obj.prog, obj.goal)

            if obj.kind == "KillEnemy" or obj.kind == "KillMob" or obj.kind == "Kill" then
                fightMobType(obj.target)
                task.wait(0.18)
                return
            elseif obj.kind == "Talk" and S.quests.autoTurnIn then
                talkAndAcceptSideQuest(obj.target)
                task.wait(0.45)
                return
            elseif obj.kind == "HaveItem" or obj.kind == "Collect" then
                local src = ITEM_SOURCE_MAP[obj.target]
                if src then
                    if src.kind == "Mob" then
                        fightMobType(src.target)
                        task.wait(0.18)
                        return
                    elseif src.kind == "Herb" or src.kind == "Tree" then
                        local hrpNow = getHRP()
                        local myPos = hrpNow and hrpNow.Position
                        local folder = (src.kind == "Herb") and Workspace:FindFirstChild("HerbNodes")
                            or (Workspace:FindFirstChild("Spawners") and Workspace.Spawners:FindFirstChild("Resources") and Workspace.Spawners.Resources:FindFirstChild("Trees"))
                        if folder and myPos then
                            local bestNode, bestPP, bestD = nil, nil, math.huge
                            local tLow = src.target:lower()
                            for _, node in ipairs(folder:GetChildren()) do
                                local hp = tonumber(node:GetAttribute("Health"))
                                if not hp or hp > 0 then
                                    local pp = findPromptIn(node)
                                    local p = getModelPos(node)
                                    if pp and pp.Enabled and p and (src.kind == "Tree" or node.Name:lower():find(tLow, 1, true)) then
                                        local d = (p - myPos).Magnitude
                                        if d < bestD then bestD = d; bestNode = node; bestPP = pp end
                                    end
                                end
                            end
                            if bestNode and bestPP then
                                if not S.farm.enabled and type(EldforgeHub.clearCombatHold) == "function" then
                                    EldforgeHub.clearCombatHold()
                                end
                                local nPos = getModelPos(bestNode)
                                moveToCFrame(CFrame.new(nPos + Vector3.new(0, 2.5, 3)), not S.ui.safeGlide)
                                if src.kind == "Tree" then
                                    pcall(function() bestPP:InputHoldBegin() end)
                                    local t0 = os.clock()
                                    while isAliveEpoch() and S.quests.autoStoryQuest and bestNode.Parent do
                                        local hp = tonumber(bestNode:GetAttribute("Health"))
                                        if (hp and hp <= 0) or not bestPP.Enabled or (os.clock() - t0) > 10 then break end
                                        task.wait(0.25)
                                    end
                                    pcall(function() bestPP:InputHoldEnd() end)
                                else
                                    triggerPrompt(bestPP, math.min(bestPP.HoldDuration or 0.1, 1.0))
                                end
                                task.wait(0.2)
                                return
                            end
                        end
                    end
                end
            end
        end

        -- Phase D: Eligible Next Story / Side Quest in SideQuestData.Order (1..27)
        if allowStory then
            local doneMap = getCompletedSideQuestSet()
            local sqd = getSideQuestData()
            local myLv = tonumber(getStatVal("Level")) or 0
            if type(sqd) == "table" and type(sqd.Order) == "table" and (now - lastStoryNpcCheck) >= 3.0 then
                lastStoryNpcCheck = now
                local nOrder = #sqd.Order
                for offset = 0, nOrder - 1 do
                    local idx = ((storyCursorIdx - 1 + offset) % nOrder) + 1
                    local qid = sqd.Order[idx]
                    local q = sqd.Quests and sqd.Quests[qid]
                    if q and not doneMap[qid] and myLv >= (tonumber(q.MinLevel) or 1) then
                        QS.storyQuestName = tostring(q.Name or qid)
                        QS.storyObjText   = "Talking to " .. tostring(q.Giver)
                        local accepted = talkAndAcceptSideQuest(q.Giver, qid)
                        storyCursorIdx = (idx % nOrder) + 1
                        if accepted then
                            task.wait(0.35)
                            return
                        end
                        break -- Check one NPC per 3s cycle to avoid teleport ping-pong
                    end
                end
            end
        end

        -- Phase E: Guild Board Hunt (when mode includes Guild OR fallback leveling when side quests locked by level)
        if allowGuild or (S.quests.fallbackGuildLvl and mode == "Story / Side Quests Only") then
            if (now - lastGuildPoll) >= 4.0 or not EldforgeHub.Combat.activeHuntMob then
                lastGuildPoll = now
                pollGuildBoard(true)
            end
            if EldforgeHub.Combat.activeHuntMob and EldforgeHub.Combat.activeHuntMob ~= "" then
                QS.storyQuestName = "Guild Hunt"
                QS.storyObjText   = QS.activeHuntText
                fightMobType(EldforgeHub.Combat.activeHuntMob)
                task.wait(0.12)
                return
            end
        end

        if not S.farm.enabled and type(EldforgeHub.clearCombatHold) == "function" then
            EldforgeHub.clearCombatHold()
        end
        task.wait(0.35)
    end)

    -- ========================================================================
    -- AUTO GATHER (TREES, ORES, HERBS, COIN CHESTS, RELICS & SATCHELS)
    -- ========================================================================
    local function collectGatherTargets()
        local myPos = getHRP() and getHRP().Position
        if not myPos then return {} end
        local maxD = tonumber(S.gather.scanRange) or 1500
        local list = {}

        local function pushNode(inst, kind, pos, pp, isHoldResource)
            if not pos then return end
            local d = (pos - myPos).Magnitude
            if d <= maxD then
                table.insert(list, { inst = inst, kind = kind, pos = pos, dist = d, prompt = pp, isHold = isHoldResource })
            end
        end

        if S.gather.coinChests then
            local decor = Workspace:FindFirstChild("EldforgeAddonsDecor")
            local chests = decor and decor:FindFirstChild("GoblinCoinChests")
            if chests then
                local srvNow = Workspace:GetServerTimeNow()
                for _, ch in ipairs(chests:GetChildren()) do
                    local readyAt = tonumber(ch:GetAttribute("ChestReadyAt")) or 0
                    if readyAt <= srvNow then
                        local pp = findPromptIn(ch)
                        if pp and pp.Enabled then
                            pushNode(ch, "CoinChest", getModelPos(ch), pp, false)
                        end
                    end
                end
            end
        end

        if S.gather.relicsDrops then
            for _, folderName in ipairs({ "RelicSpawns", "RaidSatchelDrops" }) do
                local f = Workspace:FindFirstChild(folderName)
                if f then
                    for _, item in ipairs(f:GetChildren()) do
                        local pp = findPromptIn(item)
                        local p = getModelPos(item)
                        if p then pushNode(item, folderName, p, pp, false) end
                    end
                end
            end
        end

        if S.gather.herbs then
            local hf = Workspace:FindFirstChild("HerbNodes")
            if hf then
                for _, node in ipairs(hf:GetChildren()) do
                    local pp = findPromptIn(node)
                    if pp and pp.Enabled then pushNode(node, "Herb", getModelPos(node), pp, false) end
                end
            end
        end

        local spawners = Workspace:FindFirstChild("Spawners")
        local res = spawners and spawners:FindFirstChild("Resources")
        if res then
            if S.gather.ores then
                local ores = res:FindFirstChild("Ores")
                if ores then
                    for _, ore in ipairs(ores:GetChildren()) do
                        local hp = tonumber(ore:GetAttribute("Health"))
                        if not hp or hp > 0 then
                            local pp = findPromptIn(ore)
                            if pp and pp.Enabled then pushNode(ore, "Ore", getModelPos(ore), pp, true) end
                        end
                    end
                end
            end
            if S.gather.trees then
                local trees = res:FindFirstChild("Trees")
                if trees then
                    for _, tr in ipairs(trees:GetChildren()) do
                        local hp = tonumber(tr:GetAttribute("Health"))
                        if not hp or hp > 0 then
                            local pp = findPromptIn(tr)
                            if pp and pp.Enabled then pushNode(tr, "Tree", getModelPos(tr), pp, true) end
                        end
                    end
                end
            end
        end

        table.sort(list, function(a, b) return a.dist < b.dist end)
        return list
    end

    spawnLoop("AutoGather", function()
        if not S.gather.enabled or EldforgeHub.Combat.playerGuardPaused then
            task.wait(0.35)
            return
        end
        if not isLocalAlive() then task.wait(0.3); return end

        local nodes = collectGatherTargets()
        local target = nodes[1]
        if not target then
            task.wait(0.6)
            return
        end

        local yOff = (S.gather.stealthUnder and not target.isHold) and -5.5 or 2.5
        local destCF = CFrame.new(target.pos + Vector3.new(0, yOff, 3))
        local okMove = moveToCFrame(destCF, not S.gather.glideNodes)
        if not okMove or not S.gather.enabled or not target.inst.Parent then
            task.wait(0.15)
            return
        end

        if target.prompt and target.prompt.Parent then
            if target.isHold then
                local startHp = tonumber(target.inst:GetAttribute("Health")) or 20
                local t0 = os.clock()
                pcall(function() target.prompt:InputHoldBegin() end)
                while isAliveEpoch() and S.gather.enabled and target.inst.Parent do
                    local hpNow = tonumber(target.inst:GetAttribute("Health"))
                    if hpNow and hpNow <= 0 then break end
                    if not target.prompt.Enabled then break end
                    if (os.clock() - t0) > 12 then break end
                    local hrp = getHRP()
                    if hrp and (hrp.Position - target.pos).Magnitude > 14 then
                        hrp.CFrame = CFrame.new(target.pos + Vector3.new(0, 2.5, 3))
                    end
                    task.wait(0.25)
                end
                pcall(function() target.prompt:InputHoldEnd() end)
                local endHp = tonumber(target.inst:GetAttribute("Health"))
                if not target.inst.Parent or (endHp and endHp < startHp) then
                    QS.nodesGathered = QS.nodesGathered + 1
                end
            else
                triggerPrompt(target.prompt, math.min(target.prompt.HoldDuration or 0.1, 1.2))
                if target.kind == "CoinChest" then
                    QS.chestsLooted = QS.chestsLooted + 1
                else
                    QS.nodesGathered = QS.nodesGathered + 1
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
        end

        task.wait(0.2)
    end)

    function EldforgeHub.collectAllReadyCoinChestsNow()
        local hrp = getHRP()
        if not hrp then return end
        local origCF = hrp.CFrame
        local decor = Workspace:FindFirstChild("EldforgeAddonsDecor")
        local chests = decor and decor:FindFirstChild("GoblinCoinChests")
        if not chests then
            notify("Coin Chests", "GoblinCoinChests folder not found", 3)
            return
        end
        local srvNow = Workspace:GetServerTimeNow()
        local count = 0
        for _, ch in ipairs(chests:GetChildren()) do
            if not isAliveEpoch() then break end
            local readyAt = tonumber(ch:GetAttribute("ChestReadyAt")) or 0
            local pp = findPromptIn(ch)
            if readyAt <= srvNow and pp and pp.Enabled then
                local pos = getModelPos(ch)
                if pos then
                    moveToCFrame(CFrame.new(pos + Vector3.new(0, 2, 2)), not S.ui.safeGlide)
                    task.wait(0.12)
                    triggerPrompt(pp, math.min(pp.HoldDuration or 0.1, 0.8))
                    count = count + 1
                    QS.chestsLooted = QS.chestsLooted + 1
                    task.wait(0.12)
                end
            end
        end
        moveToCFrame(origCF, not S.ui.safeGlide)
        notify("Coin Chests", ("Sweep finished: looted %d ready chests!"):format(count), 4)
    end
end
