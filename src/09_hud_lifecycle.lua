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
    -- 1. DISCORD WEBHOOK HELPER & INVENTORY DROP WATCHER
    -- ========================================================================
    local httpRequest = request or http_request or (syn and syn.request) or (fluxus and fluxus.request)

    local function resolveWebhookMention(allowPing)
        if not allowPing then return nil, nil end
        local mode = tostring((S.guard and S.guard.webhookPing) or "None")
        if mode == "@everyone" then
            return "@everyone", { parse = { "everyone" } }
        elseif mode == "@here" then
            return "@here", { parse = { "everyone" } }
        elseif mode == "Custom" then
            local custom = tostring((S.guard and S.guard.webhookPingCustom) or ""):gsub("^%s+", ""):gsub("%s+$", "")
            if custom ~= "" then
                return custom, { parse = { "users", "roles" } }
            end
        end
        return nil, nil
    end

    function ClientCtx.sendWebhook(title, desc, colorDec, opts)
        if not S.guard.webhookEnabled then return false end
        local url = tostring(S.guard.webhookUrl or ""):gsub("^%s+", ""):gsub("%s+$", "")
        if url == "" or not url:find("^https://discord") then return false end
        if type(httpRequest) ~= "function" then return false end

        opts = (type(opts) == "table") and opts or {}
        local embed = {
            author = { name = "Fluffy · Eldforge" },
            title  = tostring(title or "Notification"),
            color  = tonumber(colorDec) or 0x7C83FD,
            footer = {
                text = ("%s · Place %s"):format(
                    S.ui.hideName and "Hidden" or LocalPlayer.Name,
                    tostring(game.PlaceId)
                ),
            },
            timestamp = os.date("!%Y-%m-%dT%H:%M:%SZ"),
        }
        if type(desc) == "string" and desc ~= "" then
            embed.description = desc
        end
        if type(opts.fields) == "table" and #opts.fields > 0 then
            embed.fields = opts.fields
        end

        local bodyTbl = {
            username = "Fluffy",
            embeds   = { embed },
        }
        local contentStr, allowedMentions = resolveWebhookMention(opts.ping == true)
        if contentStr then
            bodyTbl.content = contentStr
            if allowedMentions then bodyTbl.allowed_mentions = allowedMentions end
        end

        local okEnc, payload = pcall(HttpService.JSONEncode, HttpService, bodyTbl)
        if not okEnc or type(payload) ~= "string" then return false end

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

    -- Rarity-aware inventory drop watcher (WeaponStats, RingData, RuneData, CraftMaterials, XmasData)
    do
        local RARITY_RANK = {
            Common    = 1,
            Uncommon  = 2,
            Rare      = 3,
            Epic      = 4,
            Legendary = 5,
            Limited   = 5,
        }
        local RARITY_COLOR = {
            Rare      = 0x4DA3FF,
            Epic      = 0x9B6BFF,
            Legendary = 0xF5B942,
            Limited   = 0x5CE1E6,
        }
        local IGNORE_DROP_UIDS = {
            xmas_candy = true,
            copper = true,
            silver = true,
            gold = true,
        }

        local metaCache = nil
        local function getItemMeta(uid)
            if type(uid) ~= "string" or uid == "" then return nil end
            if not metaCache then
                metaCache = {}
                local rojo = ReplicatedStorage and ReplicatedStorage:FindFirstChild("RojoShared")
                if rojo then
                    local function tryReq(modName)
                        local m = rojo:FindFirstChild(modName)
                        if not m or not m:IsA("ModuleScript") then return nil end
                        local ok, res = pcall(require, m)
                        return (ok and type(res) == "table") and res or nil
                    end
                    local ws = tryReq("WeaponStats")
                    if ws and type(ws.Defs) == "table" then
                        for id, def in pairs(ws.Defs) do
                            if type(def) == "table" then
                                metaCache[tostring(id)] = {
                                    name     = tostring(def.Name or id),
                                    rarity   = tostring(def.Rarity or "Common"),
                                    category = "Weapon",
                                }
                            end
                        end
                    end
                    local rd = tryReq("RingData")
                    if rd and type(rd.Rings) == "table" then
                        for id, def in pairs(rd.Rings) do
                            if type(def) == "table" then
                                metaCache[tostring(id)] = {
                                    name     = tostring(def.Name or id),
                                    rarity   = tostring(def.Rarity or "Rare"),
                                    category = "Ring",
                                }
                            end
                        end
                    end
                    local rnd = tryReq("RuneData")
                    local runeMap = rnd and (rnd.Runes or rnd.Defs or rnd.ById or rnd)
                    if type(runeMap) == "table" then
                        for id, def in pairs(runeMap) do
                            if type(def) == "table" and def.Name and def.Rarity then
                                metaCache[tostring(id)] = {
                                    name     = tostring(def.Name),
                                    rarity   = tostring(def.Rarity),
                                    category = "Rune",
                                }
                            end
                        end
                    end
                    local cm = tryReq("CraftMaterials")
                    local matMap = cm and (cm.Materials or cm.Items or cm)
                    if type(matMap) == "table" then
                        for id, def in pairs(matMap) do
                            if type(def) == "table" and def.Name and def.Rarity then
                                metaCache[tostring(id)] = {
                                    name     = tostring(def.Name),
                                    rarity   = tostring(def.Rarity),
                                    category = "Material",
                                }
                            end
                        end
                    end
                    local xd = tryReq("XmasData")
                    if xd and type(xd.WEAPONS) == "table" then
                        for _, w in ipairs(xd.WEAPONS) do
                            if type(w) == "table" and w.uid then
                                metaCache[tostring(w.uid)] = {
                                    name     = tostring(w.name or w.uid),
                                    rarity   = "Limited",
                                    category = "Weapon",
                                }
                            end
                        end
                    end
                end
                metaCache["xmas_rift_key"] = metaCache["xmas_rift_key"] or {
                    name = "Snow Rift Key", rarity = "Epic", category = "Event",
                }
            end
            return metaCache[uid]
        end

        local function readItemUidAndQty(item)
            if not item then return nil, 1 end
            local uidVal = item:FindFirstChild("uid") or item:FindFirstChild("UID") or item:FindFirstChild("ItemId")
            local uid = (uidVal and uidVal:IsA("ValueBase") and tostring(uidVal.Value))
                or (item.GetAttribute and tostring(item:GetAttribute("UID") or item:GetAttribute("ItemId") or ""))
                or item.Name
            local qtyVal = item:FindFirstChild("amount") or item:FindFirstChild("Amount") or item:FindFirstChild("quantity")
            local qty = (qtyVal and qtyVal:IsA("ValueBase") and tonumber(qtyVal.Value))
                or (item.GetAttribute and tonumber(item:GetAttribute("Amount")))
                or 1
            return uid, qty
        end

        local function dispatchDropWebhook(uid, delta)
            if not isAliveEpoch() then return end
            if not (S.guard and S.guard.webhookEnabled and S.guard.webhookEvents and S.guard.webhookEvents.Drop) then return end
            if not uid or uid == "" or IGNORE_DROP_UIDS[uid] then return end
            local meta = getItemMeta(uid)
            if not meta then return end
            local rank = RARITY_RANK[meta.rarity] or 0
            local minRank = RARITY_RANK[tostring(S.guard.webhookDropRarity or "Epic")] or 4
            if rank < minRank then return end

            local zone = tostring(LocalPlayer:GetAttribute("CurrentZone") or "Overworld")
            local hrp = getHRP()
            if hrp and hrp.Position.Z > 15000 then zone = "Snow Rift" end

            local fields = {
                { name = "Rarity",   value = meta.rarity,   inline = true },
                { name = "Type",     value = meta.category, inline = true },
                { name = "Zone",     value = zone,          inline = true },
            }
            if delta and delta > 1 then
                table.insert(fields, { name = "Amount", value = "+" .. tostring(delta), inline = true })
            end
            ClientCtx.sendWebhook(
                meta.name,
                nil,
                RARITY_COLOR[meta.rarity] or 0x9B6BFF,
                { fields = fields, ping = true }
            )
        end

        local watchedInv = nil
        local seenItems = setmetatable({}, { __mode = "k" })
        local function watchStackItem(item)
            if seenItems[item] then return end
            seenItems[item] = true
            local uid, prevQty = readItemUidAndQty(item)
            local qtyVal = item:FindFirstChild("amount") or item:FindFirstChild("Amount") or item:FindFirstChild("quantity")
            if qtyVal and qtyVal:IsA("ValueBase") then
                regConn(qtyVal.Changed:Connect(function(newVal)
                    local n = tonumber(newVal) or 0
                    local diff = n - (prevQty or 0)
                    prevQty = n
                    if diff > 0 then
                        dispatchDropWebhook(uid, diff)
                    end
                end))
            end
        end

        local function bindInventoryWatcher()
            local gd = ReplicatedStorage and ReplicatedStorage:FindFirstChild("GameData")
            local pds = gd and gd:FindFirstChild("PlayerData")
            local pd = pds and pds:FindFirstChild(tostring(LocalPlayer.UserId))
            local inv = pd and pd:FindFirstChild("Inventory")
            if not inv or inv == watchedInv then return end
            watchedInv = inv
            for _, existing in ipairs(inv:GetChildren()) do
                watchStackItem(existing)
            end
            regConn(inv.ChildAdded:Connect(function(child)
                task.delay(0.2, function()
                    if not isAliveEpoch() or not child or not child.Parent then return end
                    local uid, qty = readItemUidAndQty(child)
                    watchStackItem(child)
                    dispatchDropWebhook(uid, qty)
                end)
            end))
        end

        task.spawn(function()
            for _ = 1, 20 do
                if not isAliveEpoch() then return end
                bindInventoryWatcher()
                if watchedInv then return end
                task.wait(1.0)
            end
        end)
    end

    -- ========================================================================
    -- 2. SERVER HOP, REJOIN, AUTO RECONNECT & AUTO PICK SLOT
    -- ========================================================================
    local GuiService = game:GetService("GuiService")
    local queueOnTeleportFn = queue_on_teleport
        or queueonteleport
        or (syn and syn.queue_on_teleport)
        or (fluxus and fluxus.queue_on_teleport)
    local reconnectQueued = false
    local reconnectInProgress = false
    local reconnectAttempt = 0
    local autoSlotRunning = false
    local autoSlotDoneThisBoot = false

    local function buildReexecPayload()
        local file = (ClientCtx.Edition == "Free") and "main_free.lua" or "main.lua"
        return ([[
if not game:IsLoaded() then game.Loaded:Wait() end
task.wait(1.5)
local nonce = tostring(os.time()) .. "-" .. tostring(math.random(100000, 999999))
local url = "https://raw.githubusercontent.com/bevankeren/eldforge/refs/heads/main/%s?cache=" .. nonce
local ok, src = pcall(function() return game:HttpGet(url) end)
if ok and type(src) == "string" and #src > 0 then
    local fn = loadstring(src, "@Fluffy/%s")
    if fn then fn() end
end
]]):format(file, file)
    end

    function ClientCtx.queueReexecOnTeleport(forceQueue)
        if not forceQueue and not (S.session and S.session.autoReexec) then return false end
        if type(queueOnTeleportFn) ~= "function" then return false end
        if reconnectQueued then return true end
        local ok = pcall(queueOnTeleportFn, buildReexecPayload())
        if ok then reconnectQueued = true end
        return ok
    end

    local VISITED_JOBS_FILE = "FluffyHub/visited_jobs.json"
    local VISITED_JOB_TTL = 720 -- 12 minutes
    local function loadVisitedJobs()
        local map = {}
        if type(isfile) == "function" and type(readfile) == "function" and isfile(VISITED_JOBS_FILE) then
            local okR, raw = pcall(readfile, VISITED_JOBS_FILE)
            if okR and type(raw) == "string" and #raw > 0 then
                local okJ, tbl = pcall(HttpService.JSONDecode, HttpService, raw)
                if okJ and type(tbl) == "table" then
                    local nowT = os.time()
                    for jid, ts in pairs(tbl) do
                        if type(jid) == "string" and type(ts) == "number" and (nowT - ts) < VISITED_JOB_TTL then
                            map[jid] = ts
                        end
                    end
                end
            end
        end
        return map
    end
    local function recordVisitedJob(jobId)
        if type(jobId) ~= "string" or jobId == "" then return end
        if type(writefile) ~= "function" then return end
        if type(makefolder) == "function" and type(isfolder) == "function" and not isfolder("FluffyHub") then
            pcall(makefolder, "FluffyHub")
        end
        local map = loadVisitedJobs()
        map[jobId] = os.time()
        local okE, encoded = pcall(HttpService.JSONEncode, HttpService, map)
        if okE and type(encoded) == "string" then
            pcall(writefile, VISITED_JOBS_FILE, encoded)
        end
    end

    function ClientCtx.rejoinServer()
        ClientCtx.queueReexecOnTeleport()
        notify("Server", "Rejoining current server...", 3)
        pcall(function()
            TeleportService:TeleportToPlaceInstance(game.PlaceId, game.JobId, LocalPlayer)
        end)
    end

    function ClientCtx.hopServer(forceQueue)
        ClientCtx.queueReexecOnTeleport(forceQueue == true)
        recordVisitedJob(game.JobId)
        notify("Server Hop", "Searching for a fresh public server...", 3.5)
        local th = task.spawn(function()
            if not isAliveEpoch() then return end
            local visited = loadVisitedJobs()
            visited[game.JobId] = os.time()
            local ok, raw = pcall(function()
                return game:HttpGet(("https://games.roblox.com/v1/games/%d/servers/Public?sortOrder=Asc&limit=100"):format(game.PlaceId))
            end)
            if not isAliveEpoch() then return end
            if ok and type(raw) == "string" then
                local okJ, data = pcall(HttpService.JSONDecode, HttpService, raw)
                if okJ and type(data) == "table" and type(data.data) == "table" then
                    local fresh, fallback = {}, {}
                    for _, srv in ipairs(data.data) do
                        if type(srv) == "table" and srv.id and srv.id ~= game.JobId then
                            if (tonumber(srv.playing) or 0) < (tonumber(srv.maxPlayers) or 999) then
                                if not visited[srv.id] then
                                    table.insert(fresh, srv.id)
                                else
                                    table.insert(fallback, srv.id)
                                end
                            end
                        end
                    end
                    local pool = (#fresh > 0) and fresh or fallback
                    if #pool > 0 then
                        local pick = pool[math.random(1, #pool)]
                        recordVisitedJob(pick)
                        notify("Server Hop", ("Joining a %s server (%d available)..."):format((#fresh > 0) and "fresh" or "public", #pool), 3)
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

    local function triggerAutoReconnect(reason)
        if not isAliveEpoch() then return end
        if not (S.session and S.session.autoReconnect) then return end
        if reconnectInProgress then return end
        reconnectInProgress = true
        reconnectAttempt = 0

        local msg = tostring(reason or "Disconnected")
        ClientCtx.sendWebhook("Auto Reconnect", ("Triggered (%s). Reconnecting in %ds..."):format(msg, math.max(1, tonumber(S.session.reconnectDelay) or 3)), 16753920)

        local th = task.spawn(function()
            while isAliveEpoch() and S.session and S.session.autoReconnect do
                reconnectAttempt = reconnectAttempt + 1
                ClientCtx.queueReexecOnTeleport()
                local delaySec = math.max(1, tonumber(S.session.reconnectDelay) or 3)
                if reconnectAttempt == 1 then
                    task.wait(delaySec)
                else
                    task.wait(math.max(4, delaySec))
                end
                if not isAliveEpoch() or not (S.session and S.session.autoReconnect) then break end

                local mode = tostring(S.session.reconnectMode or "Same Server")
                local okTp = false
                if mode == "Same Server" and reconnectAttempt == 1 and type(game.JobId) == "string" and game.JobId ~= "" then
                    okTp = pcall(function()
                        TeleportService:TeleportToPlaceInstance(game.PlaceId, game.JobId, LocalPlayer)
                    end)
                end
                if not okTp then
                    pcall(function()
                        TeleportService:Teleport(game.PlaceId, LocalPlayer)
                    end)
                end
            end
            reconnectInProgress = false
        end)
        if type(ClientCtx.regTask) == "function" then ClientCtx.regTask(th) end
    end

    -- Hook Roblox disconnect/kick error prompt & TeleportInitFailed
    pcall(function()
        regConn(GuiService.ErrorMessageChanged:Connect(function(errMsg)
            if not isAliveEpoch() then return end
            if type(errMsg) == "string" and errMsg ~= "" then
                triggerAutoReconnect(errMsg)
            end
        end))
    end)

    pcall(function()
        regConn(TeleportService.TeleportInitFailed:Connect(function(plr, tpResult, errMsg)
            if not isAliveEpoch() or plr ~= LocalPlayer then return end
            if not (S.session and S.session.autoReconnect) then return end
            if reconnectInProgress then
                -- Let the retry loop fall back to public Teleport(PlaceId)
                return
            end
            triggerAutoReconnect("TeleportInitFailed: " .. tostring(tpResult or errMsg or "unknown"))
        end))
    end)

    pcall(function()
        local promptGui = CoreGui:FindFirstChild("RobloxPromptGui")
        local overlay = promptGui and promptGui:FindFirstChild("promptOverlay")
        if overlay then
            if overlay:FindFirstChild("ErrorPrompt") then
                triggerAutoReconnect("ErrorPrompt")
            end
            regConn(overlay.ChildAdded:Connect(function(ch)
                if not isAliveEpoch() then return end
                if ch and ch.Name == "ErrorPrompt" then
                    triggerAutoReconnect("ErrorPrompt")
                end
            end))
        end
    end)

    -- Auto Pick Slot & Auto Deploy (verified against DataSlotSelectionController & MainMenuController)
    local function getEldforgeMenuModules()
        local mods = ReplicatedStorage:FindFirstChild("Modules")
        local sharedMods = mods and mods:FindFirstChild("Shared")
        if not sharedMods then return nil, nil, nil end
        local okP, ProfileUtil = pcall(require, sharedMods.Common.ProfileUtil)
        local okE, Events = pcall(require, sharedMods.Network.Events)
        local okC, CombatUtils = pcall(require, sharedMods.Frameworks.CombatFramework.CombatUtils)
        return (okP and ProfileUtil or nil), (okE and Events or nil), (okC and CombatUtils or nil)
    end

    local function isCharDeployedSafe(CombatUtils)
        local ch = LocalPlayer and LocalPlayer.Character
        if not ch then return false end
        if ch:GetAttribute("Deployed") == true then return true end
        if CombatUtils and type(CombatUtils.IsDeployed) == "function" then
            local ok, res = pcall(function() return CombatUtils:IsDeployed(ch) end)
            if ok and res == true then return true end
        end
        return false
    end

    local function findSlotIdObj(ProfileUtil)
        local gd = ReplicatedStorage and ReplicatedStorage:FindFirstChild("GameData")
        local pds = gd and gd:FindFirstChild("PlayerData")
        local pd = pds and pds:FindFirstChild(tostring(LocalPlayer.UserId))
        local direct = pd and pd:FindFirstChild("SlotID")
        if direct then return direct end
        if ProfileUtil and type(ProfileUtil.GetObj) == "function" then
            local okObj, obj = pcall(function() return ProfileUtil:GetObj(LocalPlayer, { "SlotID" }) end)
            if okObj and obj then return obj end
        end
        return nil
    end

    function ClientCtx.isCharacterDeployed()
        local ch = LocalPlayer and LocalPlayer.Character
        if ch and ch:GetAttribute("Deployed") == true then return true end
        if ch and ch:GetAttribute("Deployed") == false then return false end
        local _, _, CombatUtils = getEldforgeMenuModules()
        if CombatUtils and type(CombatUtils.IsDeployed) == "function" then
            local ok, res = pcall(function() return CombatUtils:IsDeployed(ch) end)
            if ok then return res == true end
        end
        local pg = LocalPlayer and LocalPlayer:FindFirstChild("PlayerGui")
        local hud = pg and pg:FindFirstChild("HUD")
        local root = hud and hud:FindFirstChild("Root")
        local menuHud = root and root:FindFirstChild("MenuHUD")
        local mainMenu = menuHud and menuHud:FindFirstChild("MainMenu")
        if mainMenu and mainMenu.Visible then return false end
        return ch ~= nil and ch:FindFirstChild("HumanoidRootPart") ~= nil
    end

    local function findEldforgeLoadingGui()
        local pg = LocalPlayer and LocalPlayer:FindFirstChild("PlayerGui")
        if not pg then return nil end
        local g = pg:FindFirstChild("gui")
        if g and g:FindFirstChild("Details") then
            local det = g.Details
            if det:FindFirstChild("container") and det.container:FindFirstChild("loadBar") then
                local bg = g:FindFirstChild("Background")
                local detOn = (det:IsA("ScreenGui") and det.Enabled) or (g:IsA("ScreenGui") and g.Enabled)
                local bgOn = (bg and bg:IsA("ScreenGui") and bg.Enabled) or false
                if detOn or bgOn then
                    return g
                end
            end
        end
        return nil
    end

    local function dismissStuckLoadingScreen(forceHide)
        local lg = findEldforgeLoadingGui()
        if not lg then return false end
        local det = lg:FindFirstChild("Details")
        local bg = lg:FindFirstChild("Background")
        local skip = det and det:FindFirstChild("container") and det.container:FindFirstChild("skip")
        local skipBtn = skip and skip:FindFirstChild("Button")
        if skipBtn and skip.Visible and type(firesignal) == "function" then
            pcall(firesignal, skipBtn.MouseButton1Click)
            return true
        end
        if forceHide then
            if det and det:IsA("ScreenGui") then pcall(function() det.Enabled = false end) end
            if bg and bg:IsA("ScreenGui") then pcall(function() bg.Enabled = false end) end
            if lg:IsA("ScreenGui") then pcall(function() lg.Enabled = false end) end
            return true
        end
        return false
    end

    function ClientCtx.tryAutoPickSlot(forceRun)
        if not isAliveEpoch() then return false, "unloaded" end
        if not forceRun and not (S.session and S.session.autoPickSlot) then return false, "disabled" end
        if autoSlotRunning then return false, "busy" end
        if ClientCtx.isCharacterDeployed() then
            dismissStuckLoadingScreen(true)
            autoSlotDoneThisBoot = true
            return true, "already_deployed"
        end

        autoSlotRunning = true
        local okRun, resA, resB = pcall(function()
            -- Wait briefly for Eldforge's preloader LoadingScreen to finish (or click its Skip button)
            local tLoad = os.clock()
            while isAliveEpoch() and findEldforgeLoadingGui() and (os.clock() - tLoad) < 10 do
                if dismissStuckLoadingScreen(false) then
                    task.wait(0.6)
                    break
                end
                task.wait(0.25)
            end
            if findEldforgeLoadingGui() then
                dismissStuckLoadingScreen(true)
            end

            local ProfileUtil, Events, CombatUtils
            local tWait = os.clock()
            while isAliveEpoch() and (os.clock() - tWait) < 15 do
                ProfileUtil, Events, CombatUtils = getEldforgeMenuModules()
                if not Events and type(ClientCtx.getEvents) == "function" then
                    Events = ClientCtx.getEvents()
                end
                if Events then break end
                task.wait(0.25)
            end
            if not Events then
                return false, "events_missing"
            end
            if isCharDeployedSafe(CombatUtils) then
                return true, "already_deployed"
            end

            -- Wait for SlotID value object to replicate (directly via GameData.PlayerData; does not require ProfileUtil)
            local slotIdObj = nil
            local tSlotWait = os.clock()
            while isAliveEpoch() and (os.clock() - tSlotWait) < 10 do
                slotIdObj = findSlotIdObj(ProfileUtil)
                if slotIdObj then break end
                task.wait(0.25)
            end

            local desired = tostring((S.session and S.session.slotChoice) or "slot_1")
            if desired ~= "Last Used" and desired ~= "" then
                local curSlot = slotIdObj and tostring(slotIdObj.Value or "") or ""
                if curSlot ~= desired then
                    notify("Auto Slot", ("Selecting %s..."):format(desired), 2.5)
                    pcall(function() Events.Server:Fire("DataRepositoryServer", desired) end)
                    local tSel = os.clock()
                    local refired = false
                    while isAliveEpoch() and (os.clock() - tSel) < 6 do
                        if slotIdObj and tostring(slotIdObj.Value or "") == desired then break end
                        if not refired and (os.clock() - tSel) >= 2.5 then
                            refired = true
                            pcall(function() Events.Server:Fire("DataRepositoryServer", desired) end)
                        end
                        task.wait(0.15)
                    end
                end
            end

            if not (S.session and S.session.autoDeploy) then
                return true, "slot_selected"
            end

            task.wait(0.35)
            if not isAliveEpoch() then return false, "unloaded" end
            if isCharDeployedSafe(CombatUtils) then
                return true, "already_deployed"
            end

            notify("Auto Slot", "Deploying character...", 2.5)
            -- Run MainMenuController.Deploy() asynchronously so a rejected DeployServer never deadlocks autoSlotRunning
            local deployedViaCtrl = false
            local pg = LocalPlayer and LocalPlayer:FindFirstChild("PlayerGui")
            local hud = pg and pg:FindFirstChild("HUD")
            local ui = hud and hud:FindFirstChild("UI")
            local menuCtrls = ui and ui:FindFirstChild("MenuControllers")
            local mmMod = menuCtrls and menuCtrls:FindFirstChild("MainMenuController")
            if mmMod and mmMod:IsA("ModuleScript") then
                local okReq, mmCtrl = pcall(require, mmMod)
                if okReq and type(mmCtrl) == "table" and type(mmCtrl.Deploy) == "function" then
                    deployedViaCtrl = true
                    task.spawn(pcall, mmCtrl.Deploy)
                end
            end

            local tDep = os.clock()
            local fallbackCount = 0
            while isAliveEpoch() and (os.clock() - tDep) < 12 do
                if isCharDeployedSafe(CombatUtils) then
                    dismissStuckLoadingScreen(true)
                    if mmMod and mmMod:IsA("ModuleScript") then
                        local okReq, mmCtrl = pcall(require, mmMod)
                        if okReq and type(mmCtrl) == "table" then
                            if type(mmCtrl.Toggle) == "function" then pcall(mmCtrl.Toggle, false) end
                            if type(mmCtrl.ToggleCameraTracking) == "function" then pcall(mmCtrl.ToggleCameraTracking, false) end
                        end
                    end
                    return true, "deployed"
                end
                local elapsed = os.clock() - tDep
                if (not deployedViaCtrl and fallbackCount == 0)
                    or (fallbackCount == 0 and elapsed >= 2.5)
                    or (fallbackCount == 1 and elapsed >= 6.5) then
                    fallbackCount = fallbackCount + 1
                    dismissStuckLoadingScreen(true)
                    pcall(function() Events.Server:Fire("DeployServer") end)
                end
                task.wait(0.2)
            end

            return isCharDeployedSafe(CombatUtils) == true, "timeout"
        end)
        autoSlotRunning = false
        if okRun and resA then
            autoSlotDoneThisBoot = true
            return true, resB
        end
        return false, okRun and resB or tostring(resA)
    end

    local lastFactionPickAt = 0
    function ClientCtx.tryAutoPickFaction(forceRun)
        if not isAliveEpoch() then return false, "unloaded" end
        if not forceRun and not (S.session and S.session.autoPickFaction) then return false, "disabled" end
        local now = os.clock()
        if not forceRun and (now - lastFactionPickAt) < 1.5 then return false, "cooldown" end
        local choice = tostring((S.session and S.session.factionChoice) or "Oath")
        local sideKey = (choice:lower() == "outlaw") and "outlaw" or "oath"
        local curSide = tostring(LocalPlayer:GetAttribute("FactionK1312bt") or ""):lower()
        local pickAttr = LocalPlayer:GetAttribute("FactionPickK1312bt") == true
        local pg = LocalPlayer and LocalPlayer:FindFirstChild("PlayerGui")
        local pickGui = pg and pg:FindFirstChild("FactionPickK1312bt")
        local pickGuiOpen = pickGui and pickGui:IsA("ScreenGui") and pickGui.Enabled == true
        if not forceRun and not pickAttr and not pickGuiOpen then
            if curSide ~= "" then return true, "already_picked" end
            return false, "picker_not_open"
        end
        local rem = getAddonRemote("FactionK1312bt")
        if not rem or not rem:IsA("RemoteEvent") then
            return false, "remote_missing"
        end
        lastFactionPickAt = now
        local ok = pcall(function() rem:FireServer("Pick", sideKey) end)
        if ok then
            notify("Auto Faction", ("Selected faction: %s."):format(sideKey == "outlaw" and "Outlaw" or "Oath"), 2.5)
            return true, sideKey
        end
        return false, "fire_failed"
    end

    local lastFreshOnboardAt = 0
    local function fireGuiBtn(btn)
        if not btn then return false end
        local fired = false
        if type(firesignal) == "function" then
            pcall(function() firesignal(btn.Activated); fired = true end)
            if not fired then
                pcall(function() firesignal(btn.MouseButton1Click); fired = true end)
            end
        end
        return fired
    end

    function ClientCtx.tryAutoFinishFreshOnboarding()
        if not isAliveEpoch() then return false, "unloaded" end
        if not (S.kaitun and S.kaitun.enabled) then return false, "disabled" end
        local now = os.clock()
        if (now - lastFreshOnboardAt) < 1.8 then return false, "cooldown" end
        local pg = LocalPlayer and LocalPlayer:FindFirstChild("PlayerGui")
        if not pg then return false, "no_playergui" end

        -- 1. Race Gacha / Character Customizer (KRaceCustomizer)
        local raceGui = pg:FindFirstChild("KRaceCustomizer")
        if raceGui and raceGui:IsA("ScreenGui") and raceGui.Enabled then
            lastFreshOnboardAt = now
            if ClientCtx.QuestsState then
                ClientCtx.QuestsState.kaitunStatus = "Onboarding: Confirming Race..."
            end
            local addonIn = getAddonRemote("AddonInput")
            if addonIn and addonIn:IsA("RemoteEvent") then
                pcall(function() addonIn:FireServer("Race", "ensure") end)
                task.wait(0.4)
            end
            local savedViaMod = false
            pcall(function()
                local ps = LocalPlayer:FindFirstChild("PlayerScripts")
                local eac = ps and ps:FindFirstChild("EldforgeAddonsClient")
                local rcMod = eac and eac:FindFirstChild("RaceCustomizer")
                if rcMod and rcMod:IsA("ModuleScript") then
                    local rc = require(rcMod)
                    if type(rc) == "table" and type(rc.Save) == "function" then
                        rc.Save(true)
                        savedViaMod = true
                    end
                end
            end)
            if not savedViaMod then
                for _, d in ipairs(raceGui:GetDescendants()) do
                    if d:IsA("TextButton") and d.Visible then
                        local t = tostring(d.Text or ""):lower()
                        if t:find("save", 1, true) or t:find("continue", 1, true) or t:find("confirm", 1, true) then
                            if fireGuiBtn(d) then break end
                        end
                    end
                end
            end
            notify("Kaitun Mining", "Confirmed race & appearance.", 2.5)
            return true, "race_saved"
        end

        -- 2. Starter Class Picker (Warrior / Sword) if visible before Deploy
        if not ClientCtx.isCharacterDeployed() then
            local wantedClass = tostring((S.kaitun and S.kaitun.starterClass) or "Warrior"):lower()
            for _, gui in ipairs(pg:GetChildren()) do
                if gui:IsA("ScreenGui") and gui.Enabled then
                    local gName = gui.Name:lower()
                    if gName:find("class", 1, true) or gName:find("weapon", 1, true) or gName:find("starter", 1, true) then
                        local pickedBtn, confirmBtn = nil, nil
                        for _, d in ipairs(gui:GetDescendants()) do
                            if (d:IsA("TextButton") or d:IsA("ImageButton")) and d.Visible then
                                local txt = (d:IsA("TextButton") and tostring(d.Text or "") or tostring(d.Name or "")):lower()
                                if not pickedBtn and (txt:find(wantedClass, 1, true) or txt:find("sword", 1, true)) then
                                    pickedBtn = d
                                elseif not confirmBtn and (txt:find("confirm", 1, true) or txt:find("select", 1, true) or txt:find("choose", 1, true) or txt:find("continue", 1, true)) then
                                    confirmBtn = d
                                end
                            end
                        end
                        if pickedBtn then
                            lastFreshOnboardAt = now
                            if ClientCtx.QuestsState then
                                ClientCtx.QuestsState.kaitunStatus = "Onboarding: Picking " .. tostring(S.kaitun.starterClass or "Warrior")
                            end
                            fireGuiBtn(pickedBtn)
                            task.wait(0.25)
                            if confirmBtn then fireGuiBtn(confirmBtn) end
                            notify("Kaitun Mining", "Selected starter class: " .. tostring(S.kaitun.starterClass or "Warrior"), 2.5)
                            return true, "class_picked"
                        end
                    end
                end
            end
        end

        return false, "none"
    end

    local joinWebhookSent = false
    spawnLoop("AutoSlotWatcher", function()
        local kaitunOn = (S.kaitun and S.kaitun.enabled == true)
        if kaitunOn then
            local acted = ClientCtx.tryAutoFinishFreshOnboarding()
            if acted then
                task.wait(0.8)
                return
            end
        end
        if (S.session and S.session.autoPickFaction) or kaitunOn then
            local pickAttr = LocalPlayer:GetAttribute("FactionPickK1312bt") == true
            local pg = LocalPlayer and LocalPlayer:FindFirstChild("PlayerGui")
            local pickGui = pg and pg:FindFirstChild("FactionPickK1312bt")
            if pickAttr or (pickGui and pickGui:IsA("ScreenGui") and pickGui.Enabled == true) then
                if kaitunOn and S.session then
                    S.session.factionChoice = tostring(S.kaitun.defaultFaction or "Oath")
                end
                ClientCtx.tryAutoPickFaction(kaitunOn)
            end
        end
        if not joinWebhookSent and ClientCtx.isCharacterDeployed() then
            if S.guard and S.guard.webhookEnabled and S.guard.webhookEvents and S.guard.webhookEvents.Join then
                joinWebhookSent = true
                local hrpJ = getHRP()
                local zoneJ = (hrpJ and hrpJ.Position.Z > 15000) and "Snow Rift"
                    or tostring(LocalPlayer:GetAttribute("CurrentZone") or "Overworld")
                local shortJob = tostring(game.JobId or ""):sub(1, 8)
                if shortJob == "" then shortJob = "Private" end
                ClientCtx.sendWebhook("Joined World", nil, 0x38BDF8, {
                    fields = {
                        { name = "Server",  value = shortJob, inline = true },
                        { name = "Players", value = ("%d/%d"):format(#Players:GetPlayers(), Players.MaxPlayers or 0), inline = true },
                        { name = "Zone",    value = zoneJ, inline = true },
                    },
                    ping = false,
                })
            end
        end
        if autoSlotDoneThisBoot then
            task.wait(1.0)
            return
        end
        if ((S.session and S.session.autoPickSlot) or kaitunOn) and not ClientCtx.isCharacterDeployed() then
            if kaitunOn and S.session then
                S.session.autoDeploy = true
                if tostring(S.session.slotChoice or "") == "" then
                    S.session.slotChoice = "slot_1"
                end
            end
            ClientCtx.tryAutoPickSlot(kaitunOn)
            task.wait(1.5)
            return
        end
        if ClientCtx.isCharacterDeployed() then
            autoSlotDoneThisBoot = true
        end
        task.wait(0.75)
    end)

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
    -- 3B. REMOTE CRAFT & SMELT HUD VIEWERS
    -- ========================================================================
    function ClientCtx.openCraftHud()
        local pg = LocalPlayer and LocalPlayer:FindFirstChild("PlayerGui")
        local hud = pg and pg:FindFirstChild("HUD")
        local uiRoot = hud and hud:FindFirstChild("UI")
        local controllers = uiRoot and uiRoot:FindFirstChild("IngameControllers")
        local mod = controllers and controllers:FindFirstChild("CraftingController")
        if not mod or not mod:IsA("ModuleScript") then
            notify("Craft HUD", "CraftingController not found.", 3)
            return false
        end
        local okReq, ctrl = pcall(require, mod)
        if not okReq or type(ctrl) ~= "table" or type(ctrl.Open) ~= "function" then
            notify("Craft HUD", "Failed to load CraftingController.", 3)
            return false
        end
        local root = hud:FindFirstChild("Root")
        local gp = root and root:FindFirstChild("GameplayHUD")
        local frame = gp and gp:FindFirstChild("Crafting")
        if frame and frame.Visible and type(ctrl.Close) == "function" then
            pcall(ctrl.Close)
            return true, "closed"
        end
        local okOpen = pcall(ctrl.Open)
        if not okOpen then
            notify("Craft HUD", "Failed to open Craft HUD.", 3)
            return false
        end
        return true, "opened"
    end

    function ClientCtx.openSmeltHud()
        local pg = LocalPlayer and LocalPlayer:FindFirstChild("PlayerGui")
        local existing = pg and pg:FindFirstChild("SmeltingWindow")
        if existing then
            pcall(function() existing:Destroy() end)
            return true, "closed"
        end
        local ev = getAddonRemote("SmeltingEvent")
        if not ev or not ev:IsA("RemoteEvent") then
            notify("Smelt HUD", "SmeltingEvent remote not found.", 3)
            return false
        end
        if type(firesignal) ~= "function" then
            notify("Smelt HUD", "Executor missing firesignal().", 3)
            return false
        end
        local okFire = pcall(firesignal, ev.OnClientEvent, "Open", { Anywhere = true })
        if not okFire then
            notify("Smelt HUD", "Failed to open Smelt HUD.", 3)
            return false
        end
        return true, "opened"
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
                        local kindLbl = (dropFolderName == "RelicSpawns") and "Relic" or "Raid Satchel"
                        ClientCtx.sendWebhook(ch.Name, nil, 0x5CE1E6, {
                            fields = {
                                { name = "Rarity", value = "World Drop", inline = true },
                                { name = "Type",   value = kindLbl,      inline = true },
                            },
                            ping = true,
                        })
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
        ClientCtx.bindThemeProperties(frame, { BackgroundColor3 = "MainColor" })
        frame.BackgroundTransparency = 0.08
        frame.BorderSizePixel = 0
        frame.Parent = sg
        Instance.new("UICorner", frame).CornerRadius = UDim.new(0, 8)
        ClientCtx.bindThemeProperties(Instance.new("UIStroke", frame), { Color = "OutlineColor" })

        local header = Instance.new("Frame")
        header.Size = UDim2.new(1, 0, 0, 24)
        ClientCtx.bindThemeProperties(header, { BackgroundColor3 = "SurfaceColor" })
        header.BorderSizePixel = 0
        header.Parent = frame
        Instance.new("UICorner", header).CornerRadius = UDim.new(0, 8)

        local title = Instance.new("TextLabel")
        title.Position = UDim2.fromOffset(8, 0)
        title.Size = UDim2.new(1, -16, 1, 0)
        title.BackgroundTransparency = 1
        title.Font = Enum.Font.GothamBold
        title.TextSize = 10
        ClientCtx.bindThemeProperties(title, { TextColor3 = "FontColor" })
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
        ClientCtx.bindThemeProperties(radarCanvas, { BackgroundColor3 = "BackgroundColor" })
        radarCanvas.BorderSizePixel = 0
        radarCanvas.ClipsDescendants = true
        radarCanvas.Parent = frame
        Instance.new("UICorner", radarCanvas).CornerRadius = UDim.new(0, 6)
        local ring = Instance.new("UIStroke", radarCanvas)
        ClientCtx.bindThemeProperties(ring, { Color = "OutlineColor" })

        local centerDot = Instance.new("Frame")
        centerDot.AnchorPoint = Vector2.new(0.5, 0.5)
        centerDot.Position = UDim2.fromScale(0.5, 0.5)
        centerDot.Size = UDim2.fromOffset(7, 7)
        ClientCtx.bindThemeProperties(centerDot, { BackgroundColor3 = "AccentColor" })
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
        ClientCtx.bindThemeProperties(radarCoordsLbl, { TextColor3 = "MutedFontColor" })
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
    -- 5B. LIVE BOSS TRACKER ENGINE & FLOATING HUD (ClientBossTrackerGui)
    -- Tracks server BossEvents ("Event" + "Timer" backAt/leaveAt), bootstraps
    -- PlayerGui.EldforgeBossEvents, and merges live Workspace boss HP & deaths.
    -- ========================================================================
    do
        local BT = {
            events        = {}, -- [key] = { key, boss, kind, text, model, pos, st, updatedAt, serverUpdatedAt, fallbackTimerText }
            liveModels    = {}, -- [model] = { name, id, hp, maxHp, hpPct, pos, dist, level }
            observedSlain = {}, -- [normName] = { name, slainAt }
            activeCount   = 0,
            cooldownCount = 0,
        }
        ClientCtx.BossTracker = BT

        local function normBossKey(str)
            local s = tostring(str or ""):lower()
            s = s:gsub("%s*%[.-%]%s*", " ")
            s = s:gsub("%s*%(wb%)%s*", " ")
            s = s:gsub("[^a-z0-9]+", "")
            return s
        end

        local function fmtClock(sec)
            sec = math.max(0, math.floor((tonumber(sec) or 0) + 0.5))
            if sec >= 3600 then
                return ("%d:%02d:%02d"):format(math.floor(sec / 3600), math.floor((sec % 3600) / 60), sec % 60)
            end
            return ("%d:%02d"):format(math.floor(sec / 60), sec % 60)
        end

        local function fmtAgo(sec)
            sec = math.max(0, math.floor(tonumber(sec) or 0))
            if sec < 60 then return tostring(sec) .. "s ago" end
            if sec < 3600 then return tostring(math.floor(sec / 60)) .. "m ago" end
            return ("%dh %dm ago"):format(math.floor(sec / 3600), math.floor((sec % 3600) / 60))
        end

        local function formatBossEventSubtext(st, srvNow, fallbackText)
            if type(st) ~= "table" then
                if type(fallbackText) == "string" and fallbackText ~= "" then
                    return fallbackText, false
                end
                return nil, false
            end
            if st.phase == "alive" then
                if st.hold == "near" then
                    local sl = tonumber(st.sleep) or 45
                    return ("Stays while near · leaves %ds after"):format(sl), true
                end
                if st.rule == "patrol" then
                    return (st.hold == "fight") and "In fight · leaves after patrol" or "Patrolling", true
                end
                local rem = type(st.leaveAt) == "number" and (st.leaveAt - srvNow) or nil
                if st.hold == "fight" then
                    if rem and rem > 0 then
                        return ("Leaves in %s · paused in fight"):format(fmtClock(rem)), true
                    end
                    return (st.rule == "idle") and "In fight" or "Leaves after fight", true
                end
                if rem then
                    return (rem > 0) and ("Leaves in %s"):format(fmtClock(rem)) or "Leaving...", true
                end
                return "Active", true
            end
            local rem = type(st.backAt) == "number" and (st.backAt - srvNow) or nil
            if st.rule == "hourly" then
                if rem and rem > 0 then return ("Rises in %s"):format(fmtClock(rem)), false end
                if rem then return "Rising soon...", false end
            elseif st.rule == "idle" then
                if rem and rem > 0 then return ("Back in %s (when near)"):format(fmtClock(rem)), false end
                return "Ready · appears when near", false
            elseif rem then
                if rem > 0 then return ("Back in %s"):format(fmtClock(rem)), false end
                return "Respawning...", false
            end
            if type(fallbackText) == "string" and fallbackText ~= "" then
                return fallbackText, false
            end
            return (st.phase == "left") and "Left" or "Slain", false
        end
        ClientCtx.formatBossEventSubtext = formatBossEventSubtext

        local function ingestBossEvent(ev)
            if type(ev) ~= "table" then return end
            local key = tostring(ev.key or ev.boss or "")
            if key == "" then return end
            local rec = BT.events[key]
            if not rec then
                rec = { key = key }
                BT.events[key] = rec
            end
            rec.boss = tostring(ev.boss or rec.boss or key)
            rec.kind = tostring(ev.kind or rec.kind or "alive")
            rec.text = tostring(ev.text or rec.text or rec.boss)
            if typeof(ev.model) == "Instance" and ev.model:IsA("Model") then
                rec.model = ev.model
            elseif rec.kind == "slain" or rec.kind == "left" then
                rec.model = nil
            end
            if typeof(ev.pos) == "Vector3" then
                rec.pos = ev.pos
            elseif rec.model and rec.model.Parent then
                rec.pos = getModelPos(rec.model) or rec.pos
            end
            if rec.kind == "spawn" or rec.kind == "alive" then
                if type(rec.st) == "table" and rec.st.phase ~= "alive" then
                    rec.st = nil
                end
                BT.observedSlain[normBossKey(rec.boss)] = nil
            elseif rec.kind == "slain" or rec.kind == "left" then
                rec.st = {
                    phase = rec.kind,
                    rule  = type(rec.st) == "table" and rec.st.rule or nil,
                }
                BT.observedSlain[normBossKey(rec.boss)] = {
                    name    = rec.boss,
                    slainAt = Workspace:GetServerTimeNow(),
                }
            end
            rec.updatedAt = os.clock()
            rec.serverUpdatedAt = Workspace:GetServerTimeNow()
        end

        local function ingestBossTimer(key, st)
            if type(key) ~= "string" or key == "" or type(st) ~= "table" then return end
            local rec = BT.events[key]
            if not rec then
                rec = {
                    key  = key,
                    boss = key,
                    kind = (st.phase == "alive") and "alive" or tostring(st.phase or "slain"),
                    text = key,
                }
                BT.events[key] = rec
            end
            rec.st = st
            if st.phase == "alive" and (rec.kind == "slain" or rec.kind == "left") then
                rec.kind = "alive"
            elseif (st.phase == "slain" or st.phase == "left") and (rec.kind == "spawn" or rec.kind == "alive") then
                rec.kind = st.phase
            end
            rec.updatedAt = os.clock()
            rec.serverUpdatedAt = Workspace:GetServerTimeNow()
        end

        -- Seed from already-rendered PlayerGui.EldforgeBossEvents (covers late script injection after join)
        local function syncFromNativeBossEventsGui()
            local pg = LocalPlayer and LocalPlayer:FindFirstChild("PlayerGui")
            local gui = pg and pg:FindFirstChild("EldforgeBossEvents")
            local lines = gui and gui:FindFirstChild("Lines", true)
            if not lines then return end
            for _, ch in ipairs(lines:GetChildren()) do
                if ch:IsA("Frame") and ch.Name:sub(1, 5) == "Boss_" then
                    local key = ch.Name:sub(6)
                    local lblText = ch:FindFirstChild("Text")
                    local lblTimer = ch:FindFirstChild("Timer")
                    local mainTxt = (lblText and lblText:IsA("TextButton") or (lblText and lblText:IsA("TextLabel"))) and tostring(lblText.Text or "") or ""
                    local timerTxt = (lblTimer and lblTimer:IsA("TextLabel") and lblTimer.Visible) and tostring(lblTimer.Text or "") or ""
                    if key ~= "" and mainTxt ~= "" then
                        local rec = BT.events[key]
                        if not rec then
                            local lowM = mainTxt:lower()
                            local lowT = timerTxt:lower()
                            local isDead = lowM:find("slain", 1, true) or lowM:find("defeated", 1, true) or lowM:find("left", 1, true)
                                or lowT:find("rises", 1, true) or lowT:find("back in", 1, true) or lowT:find("ready", 1, true)
                            rec = {
                                key       = key,
                                boss      = key,
                                kind      = isDead and "slain" or "alive",
                                text      = mainTxt,
                                updatedAt = os.clock(),
                                serverUpdatedAt = Workspace:GetServerTimeNow(),
                            }
                            BT.events[key] = rec
                        end
                        if timerTxt ~= "" then
                            rec.fallbackTimerText = timerTxt
                        end
                    end
                end
            end
        end

        -- Hook live server BossEvents remote right on load
        task.spawn(function()
            local beRem = getAddonRemote("BossEvents")
            if not beRem and ReplicatedStorage then
                local ea = ReplicatedStorage:FindFirstChild("EldforgeAddons")
                local rems = ea and ea:FindFirstChild("Remotes")
                beRem = rems and rems:WaitForChild("BossEvents", 15)
            end
            if beRem and beRem:IsA("RemoteEvent") then
                regConn(beRem.OnClientEvent:Connect(function(kind, a, b)
                    if not isAliveEpoch() then return end
                    if kind == "Event" and type(a) == "table" then
                        pcall(ingestBossEvent, a)
                    elseif kind == "Timer" and type(a) == "string" and type(b) == "table" then
                        pcall(ingestBossTimer, a, b)
                    end
                end))
            end
            pcall(syncFromNativeBossEventsGui)
        end)

        -- Expose helpers for MobFarm Wait-For-Spawn mode
        function ClientCtx.findLiveTrackedBossForList(bossEntries)
            if type(bossEntries) ~= "table" or #bossEntries == 0 then return nil, nil end
            local want = {}
            for _, b in ipairs(bossEntries) do
                if type(b) == "table" then
                    if b.name then want[normBossKey(b.name)] = b end
                    if b.id then want[normBossKey(b.id)] = b end
                end
            end
            for _, rec in pairs(BT.events) do
                local isAliveEv = (rec.kind == "spawn" or rec.kind == "alive")
                    and (not rec.st or rec.st.phase == "alive")
                if isAliveEv then
                    local nk = normBossKey(rec.boss)
                    local nText = normBossKey(rec.text)
                    local matched = want[nk]
                    if not matched then
                        for wk, b in pairs(want) do
                            if wk ~= "" and (nk:find(wk, 1, true) or wk:find(nk, 1, true) or nText:find(wk, 1, true)) then
                                matched = b; break
                            end
                        end
                    end
                    if matched then
                        local pos = nil
                        if rec.model and rec.model.Parent and isMobAlive(rec.model) then
                            pos = getModelPos(rec.model)
                        elseif typeof(rec.pos) == "Vector3" then
                            pos = rec.pos
                        elseif type(ClientCtx.getBossWorldPos) == "function" then
                            pos = ClientCtx.getBossWorldPos(matched)
                        end
                        if pos then
                            return pos, matched.name or rec.boss
                        end
                    end
                end
            end
            return nil, nil
        end

        function ClientCtx.getBossTrackerCooldownText(bossName, bossId)
            local srvNow = Workspace:GetServerTimeNow()
            local k1 = normBossKey(bossName)
            local k2 = normBossKey(bossId)
            for _, rec in pairs(BT.events) do
                local rk = normBossKey(rec.boss)
                local rt = normBossKey(rec.text)
                local hit = (k1 ~= "" and (rk == k1 or rk:find(k1, 1, true) or k1:find(rk, 1, true) or rt:find(k1, 1, true)))
                    or (k2 ~= "" and (rk == k2 or rk:find(k2, 1, true) or rt:find(k2, 1, true)))
                if hit then
                    local sub = formatBossEventSubtext(rec.st, srvNow, rec.fallbackTimerText)
                    if type(sub) == "string" and sub ~= "" then return sub end
                end
            end
            local sl = BT.observedSlain[k1] or BT.observedSlain[k2]
            if sl and sl.slainAt then
                return "Slain " .. fmtAgo(srvNow - sl.slainAt)
            end
            return nil
        end

        -- Clean display name + level + zone resolver from ELD.BOSSES
        local function parseBossDisplay(rawName, model)
            local raw = tostring(rawName or "Boss")
            local lvl = raw:match("%[LVL%s*(%d+)%]") or raw:match("%[Lv%.?%s*(%d+)%]")
            if not lvl and model and type(model.GetAttribute) == "function" then
                local al = model:GetAttribute("MobLevel") or model:GetAttribute("Level")
                if tonumber(al) then lvl = tostring(math.floor(tonumber(al))) end
            end
            local clean = raw:gsub("%s*%[LVL%s*%d+%]%s*", ""):gsub("%s*%[Lv%.?%s*%d+%]%s*", ""):gsub("%s*%(WB%)%s*", "")
            clean = clean:gsub("^%s+", ""):gsub("%s+$", "")
            local zone = nil
            local nk = normBossKey(clean)
            if type(ELD) == "table" and type(ELD.BOSSES) == "table" then
                for _, b in ipairs(ELD.BOSSES) do
                    if normBossKey(b.name) == nk or normBossKey(b.id) == nk then
                        clean = tostring(b.name or clean):gsub("%s*%(WB%)%s*", "")
                        if not lvl and b.level then lvl = tostring(b.level) end
                        zone = b.zone
                        break
                    end
                end
            end
            if zone == "GoblinWarrens" then zone = "Goblin Warrens"
            elseif zone == "HydraLair" then zone = "Hydra's Lair"
            elseif zone == "XmasRift" then zone = "Snow Rift"
            end
            return clean, lvl, zone
        end

        local function applyLucideIcon(img, iconName)
            local lib = ClientCtx.Library
            if not img or not lib or type(lib.GetIcon) ~= "function" then return false end
            local ok, ico = pcall(lib.GetIcon, lib, iconName)
            if ok and type(ico) == "table" and type(ico.Url) == "string" and ico.Url ~= "" then
                img.Image = ico.Url
                if ico.ImageRectOffset then img.ImageRectOffset = ico.ImageRectOffset end
                if ico.ImageRectSize then img.ImageRectSize = ico.ImageRectSize end
                return true
            end
            return false
        end

        -- Floating Obsidian-Platinum Draggable & Collapsible Live Boss Tracker HUD
        local btGui, btFrame, btList, btEmptyFrame = nil, nil, nil, nil
        local btLiveBadge, btLiveBadgeTxt, btCdBadge, btCdBadgeTxt = nil, nil, nil, nil
        local btCollapseIcon, btTabBar = nil, nil
        local btFilterButtons = {}
        local btActiveFilter = "All" -- "All" | "Live" | "Timers"
        local btCollapsed = false
        local btRowPool = {}

        local FONT_MEDIUM   = Font.new("rbxasset://fonts/families/GothamSSm.json", Enum.FontWeight.Medium)
        local FONT_SEMIBOLD = Font.new("rbxasset://fonts/families/GothamSSm.json", Enum.FontWeight.SemiBold)
        local FONT_BOLD     = Font.new("rbxasset://fonts/families/GothamSSm.json", Enum.FontWeight.Bold)

        local COL_EMERALD      = Color3.fromRGB(52, 211, 153)
        local COL_EMERALD_BG   = Color3.fromRGB(16, 62, 48)
        local COL_AMBER        = Color3.fromRGB(251, 191, 36)
        local COL_AMBER_BG     = Color3.fromRGB(66, 48, 16)
        local COL_CRIMSON      = Color3.fromRGB(248, 113, 113)
        local COL_SLATE        = Color3.fromRGB(148, 163, 184)
        local COL_CARD_DARK    = Color3.fromRGB(18, 20, 25)
        local COL_CARD_HOVER   = Color3.fromRGB(24, 27, 34)
        local COL_TRACK_BG     = Color3.fromRGB(28, 31, 38)
        local COL_PILL_BG      = Color3.fromRGB(26, 29, 36)
        local COL_DIM_TEXT     = Color3.fromRGB(134, 141, 156)

        local btDirtyRender = true
        local function paintFilterTabs()
            for _, item in ipairs(btFilterButtons) do
                local selected = (item.key == btActiveFilter)
                if selected then
                    item.btn.BackgroundTransparency = 0.08
                    item.btn.TextColor3 = Color3.fromRGB(242, 244, 248)
                    item.stroke.Transparency = 0.55
                else
                    item.btn.BackgroundTransparency = 1
                    item.btn.TextColor3 = COL_DIM_TEXT
                    item.stroke.Transparency = 1
                end
            end
        end

        local function ensureBossTrackerHud()
            if btGui and btGui.Parent then return btGui end
            local parent = pcall(function() return CoreGui.Name end) and CoreGui or LocalPlayer:WaitForChild("PlayerGui")
            local sg = Instance.new("ScreenGui")
            sg.Name = "ClientBossTrackerGui"
            sg.ResetOnSpawn = false
            sg.IgnoreGuiInset = true
            sg.DisplayOrder = 41
            sg.Enabled = (S.esp.bossTrackerHud == true)
            sg:SetAttribute("FluffyOwner", "Eldforge")
            sg.Parent = parent

            -- Outer card (Obsidian-Platinum shell matching BeverlyLIB)
            local frame = Instance.new("Frame")
            frame.Name = "BossTrackerCard"
            frame.Size = UDim2.fromOffset(276, 136)
            -- Positioned cleanly beneath Eldforge's top-left HP/Mana/PC HUD so it never clips on smaller/DPI-scaled windows
            frame.Position = UDim2.new(0, 16, 0, 208)
            ClientCtx.bindThemeProperties(frame, { BackgroundColor3 = "BackgroundColor" })
            frame.BackgroundTransparency = 0.05
            frame.BorderSizePixel = 0
            frame.ClipsDescendants = true
            frame.Parent = sg
            Instance.new("UICorner", frame).CornerRadius = UDim.new(0, 12)

            local outerStroke = Instance.new("UIStroke", frame)
            outerStroke.Thickness = 1
            outerStroke.Transparency = 0.12
            ClientCtx.bindThemeProperties(outerStroke, { Color = "OutlineColor" })

            -- Subtle top rim highlight (Obsidian-Platinum glass sheen)
            local sheen = Instance.new("Frame")
            sheen.Name = "TopSheen"
            sheen.Position = UDim2.fromOffset(12, 0)
            sheen.Size = UDim2.new(1, -24, 0, 1)
            sheen.BackgroundColor3 = Color3.new(1, 1, 1)
            sheen.BackgroundTransparency = 0.88
            sheen.BorderSizePixel = 0
            sheen.ZIndex = 4
            sheen.Parent = frame

            -- Header bar (38px)
            local header = Instance.new("Frame")
            header.Name = "Header"
            header.Size = UDim2.new(1, 0, 0, 38)
            ClientCtx.bindThemeProperties(header, { BackgroundColor3 = "MainColor" })
            header.BackgroundTransparency = 0.1
            header.BorderSizePixel = 0
            header.Parent = frame
            Instance.new("UICorner", header).CornerRadius = UDim.new(0, 12)

            -- Square off bottom corners of header
            local headerMask = Instance.new("Frame")
            headerMask.Position = UDim2.new(0, 0, 1, -10)
            headerMask.Size = UDim2.new(1, 0, 0, 10)
            ClientCtx.bindThemeProperties(headerMask, { BackgroundColor3 = "MainColor" })
            headerMask.BackgroundTransparency = 0.1
            headerMask.BorderSizePixel = 0
            headerMask.Parent = header

            local headerDiv = Instance.new("Frame")
            headerDiv.Position = UDim2.new(0, 0, 1, -1)
            headerDiv.Size = UDim2.new(1, 0, 0, 1)
            ClientCtx.bindThemeProperties(headerDiv, { BackgroundColor3 = "OutlineColor" })
            headerDiv.BackgroundTransparency = 0.35
            headerDiv.BorderSizePixel = 0
            headerDiv.ZIndex = 3
            headerDiv.Parent = header

            -- Header icon badge
            local iconPill = Instance.new("Frame")
            iconPill.Position = UDim2.fromOffset(10, 8)
            iconPill.Size = UDim2.fromOffset(22, 22)
            iconPill.BackgroundColor3 = COL_PILL_BG
            iconPill.BorderSizePixel = 0
            iconPill.ZIndex = 3
            iconPill.Parent = header
            Instance.new("UICorner", iconPill).CornerRadius = UDim.new(0, 6)
            local iconStroke = Instance.new("UIStroke", iconPill)
            iconStroke.Thickness = 1
            iconStroke.Transparency = 0.55
            ClientCtx.bindThemeProperties(iconStroke, { Color = "OutlineColor" })

            local hdrIcon = Instance.new("ImageLabel")
            hdrIcon.AnchorPoint = Vector2.new(0.5, 0.5)
            hdrIcon.Position = UDim2.fromScale(0.5, 0.5)
            hdrIcon.Size = UDim2.fromOffset(13, 13)
            hdrIcon.BackgroundTransparency = 1
            hdrIcon.ZIndex = 4
            ClientCtx.bindThemeProperties(hdrIcon, { ImageColor3 = "AccentColor" })
            applyLucideIcon(hdrIcon, "crown")
            hdrIcon.Parent = iconPill

            local title = Instance.new("TextLabel")
            title.Position = UDim2.fromOffset(38, 0)
            title.Size = UDim2.new(0, 96, 1, 0)
            title.BackgroundTransparency = 1
            title.FontFace = FONT_SEMIBOLD
            title.TextSize = 13
            ClientCtx.bindThemeProperties(title, { TextColor3 = "FontColor" })
            title.TextXAlignment = Enum.TextXAlignment.Left
            title.Text = "Boss Tracker"
            title.ZIndex = 3
            title.Parent = header

            -- Right-side compact status badges + collapse button container
            local rightTray = Instance.new("Frame")
            rightTray.AnchorPoint = Vector2.new(1, 0.5)
            rightTray.Position = UDim2.new(1, -8, 0.5, 0)
            rightTray.Size = UDim2.fromOffset(132, 24)
            rightTray.BackgroundTransparency = 1
            rightTray.ZIndex = 3
            rightTray.Parent = header
            local rLayout = Instance.new("UIListLayout", rightTray)
            rLayout.FillDirection = Enum.FillDirection.Horizontal
            rLayout.HorizontalAlignment = Enum.HorizontalAlignment.Right
            rLayout.VerticalAlignment = Enum.VerticalAlignment.Center
            rLayout.SortOrder = Enum.SortOrder.LayoutOrder
            rLayout.Padding = UDim.new(0, 5)

            local function makeCountPill(order, dotCol, bgCol, txtCol)
                local pill = Instance.new("Frame")
                pill.LayoutOrder = order
                pill.Size = UDim2.fromOffset(48, 20)
                pill.AutomaticSize = Enum.AutomaticSize.X
                pill.BackgroundColor3 = bgCol
                pill.BackgroundTransparency = 0.25
                pill.BorderSizePixel = 0
                pill.ZIndex = 4
                pill.Parent = rightTray
                Instance.new("UICorner", pill).CornerRadius = UDim.new(1, 0)
                local st = Instance.new("UIStroke", pill)
                st.Color = dotCol
                st.Thickness = 1
                st.Transparency = 0.62
                local pPad = Instance.new("UIPadding", pill)
                pPad.PaddingLeft = UDim.new(0, 6)
                pPad.PaddingRight = UDim.new(0, 7)
                local pLay = Instance.new("UIListLayout", pill)
                pLay.FillDirection = Enum.FillDirection.Horizontal
                pLay.VerticalAlignment = Enum.VerticalAlignment.Center
                pLay.Padding = UDim.new(0, 4)

                local dot = Instance.new("Frame")
                dot.Size = UDim2.fromOffset(5, 5)
                dot.BackgroundColor3 = dotCol
                dot.BorderSizePixel = 0
                dot.ZIndex = 5
                dot.Parent = pill
                Instance.new("UICorner", dot).CornerRadius = UDim.new(1, 0)

                local lbl = Instance.new("TextLabel")
                lbl.Size = UDim2.fromOffset(0, 20)
                lbl.AutomaticSize = Enum.AutomaticSize.X
                lbl.BackgroundTransparency = 1
                lbl.FontFace = FONT_SEMIBOLD
                lbl.TextSize = 10
                lbl.TextColor3 = txtCol
                lbl.Text = "0"
                lbl.ZIndex = 5
                lbl.Parent = pill
                return pill, lbl
            end

            btLiveBadge, btLiveBadgeTxt = makeCountPill(1, COL_EMERALD, COL_EMERALD_BG, Color3.fromRGB(167, 243, 208))
            btCdBadge, btCdBadgeTxt = makeCountPill(2, COL_AMBER, COL_AMBER_BG, Color3.fromRGB(253, 230, 138))
            btCdBadge.Visible = false

            local collapseBtn = Instance.new("TextButton")
            collapseBtn.LayoutOrder = 3
            collapseBtn.Size = UDim2.fromOffset(22, 22)
            collapseBtn.BackgroundColor3 = COL_PILL_BG
            collapseBtn.BackgroundTransparency = 0.35
            collapseBtn.BorderSizePixel = 0
            collapseBtn.Text = ""
            collapseBtn.AutoButtonColor = false
            collapseBtn.ZIndex = 4
            collapseBtn.Parent = rightTray
            Instance.new("UICorner", collapseBtn).CornerRadius = UDim.new(0, 6)

            btCollapseIcon = Instance.new("ImageLabel")
            btCollapseIcon.AnchorPoint = Vector2.new(0.5, 0.5)
            btCollapseIcon.Position = UDim2.fromScale(0.5, 0.5)
            btCollapseIcon.Size = UDim2.fromOffset(12, 12)
            btCollapseIcon.BackgroundTransparency = 1
            btCollapseIcon.ImageColor3 = COL_DIM_TEXT
            btCollapseIcon.ZIndex = 5
            applyLucideIcon(btCollapseIcon, "chevron-up")
            btCollapseIcon.Parent = collapseBtn

            regConn(collapseBtn.MouseEnter:Connect(function()
                collapseBtn.BackgroundTransparency = 0.05
                btCollapseIcon.ImageColor3 = Color3.new(1, 1, 1)
            end))
            regConn(collapseBtn.MouseLeave:Connect(function()
                collapseBtn.BackgroundTransparency = 0.35
                btCollapseIcon.ImageColor3 = COL_DIM_TEXT
            end))
            regConn(collapseBtn.Activated:Connect(function()
                btCollapsed = not btCollapsed
                applyLucideIcon(btCollapseIcon, btCollapsed and "chevron-down" or "chevron-up")
                if btTabBar then btTabBar.Visible = not btCollapsed end
                if btList then btList.Visible = not btCollapsed end
                if btCollapsed then
                    frame.Size = UDim2.fromOffset(276, 38)
                else
                    btDirtyRender = true
                end
            end))

            -- Viewport-clamped drag handle on header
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
                        local cam = Workspace.CurrentCamera
                        local vp = cam and cam.ViewportSize or Vector2.new(1280, 720)
                        local nx = math.clamp(sp.X.Offset + d.X, 4, math.max(4, vp.X - frame.AbsoluteSize.X - 4))
                        local ny = math.clamp(sp.Y.Offset + d.Y, 4, math.max(4, vp.Y - 42))
                        frame.Position = UDim2.new(0, nx, 0, ny)
                    end
                end))
                regConn(UserInputService.InputEnded:Connect(function(inp)
                    if inp.UserInputType == Enum.UserInputType.MouseButton1 then drag = false end
                end))
            end

            -- Segmented Filter Bar (All / Active / Timers)
            btTabBar = Instance.new("Frame")
            btTabBar.Name = "FilterBar"
            btTabBar.Position = UDim2.fromOffset(10, 44)
            btTabBar.Size = UDim2.new(1, -20, 0, 24)
            btTabBar.BackgroundColor3 = Color3.fromRGB(16, 17, 22)
            btTabBar.BorderSizePixel = 0
            btTabBar.Parent = frame
            Instance.new("UICorner", btTabBar).CornerRadius = UDim.new(0, 7)
            local tabStroke = Instance.new("UIStroke", btTabBar)
            tabStroke.Thickness = 1
            tabStroke.Transparency = 0.55
            ClientCtx.bindThemeProperties(tabStroke, { Color = "OutlineColor" })
            local tabPad = Instance.new("UIPadding", btTabBar)
            tabPad.PaddingTop = UDim.new(0, 2)
            tabPad.PaddingBottom = UDim.new(0, 2)
            tabPad.PaddingLeft = UDim.new(0, 2)
            tabPad.PaddingRight = UDim.new(0, 2)
            local tabLayout = Instance.new("UIListLayout", btTabBar)
            tabLayout.FillDirection = Enum.FillDirection.Horizontal
            tabLayout.SortOrder = Enum.SortOrder.LayoutOrder
            tabLayout.Padding = UDim.new(0, 2)

            table.clear(btFilterButtons)
            for idxTab, def in ipairs({
                { key = "All",    label = "All" },
                { key = "Live",   label = "Active" },
                { key = "Timers", label = "Timers" },
            }) do
                local btn = Instance.new("TextButton")
                btn.LayoutOrder = idxTab
                btn.Size = UDim2.new(1 / 3, -1, 1, 0)
                btn.BackgroundColor3 = COL_PILL_BG
                btn.BackgroundTransparency = 1
                btn.BorderSizePixel = 0
                btn.AutoButtonColor = false
                btn.FontFace = FONT_SEMIBOLD
                btn.TextSize = 11
                btn.TextColor3 = COL_DIM_TEXT
                btn.Text = def.label
                btn.Parent = btTabBar
                Instance.new("UICorner", btn).CornerRadius = UDim.new(0, 5)
                local bSt = Instance.new("UIStroke", btn)
                bSt.Thickness = 1
                bSt.Transparency = 1
                ClientCtx.bindThemeProperties(bSt, { Color = "OutlineColor" })
                table.insert(btFilterButtons, { key = def.key, btn = btn, stroke = bSt })
                regConn(btn.Activated:Connect(function()
                    if btActiveFilter ~= def.key then
                        btActiveFilter = def.key
                        btDirtyRender = true
                        paintFilterTabs()
                    end
                end))
            end
            paintFilterTabs()

            -- Scrollable content list (auto-sized container height fitted dynamically)
            btList = Instance.new("ScrollingFrame")
            btList.Name = "BossList"
            btList.Position = UDim2.fromOffset(10, 74)
            btList.Size = UDim2.new(1, -20, 1, -82)
            btList.BackgroundTransparency = 1
            btList.BorderSizePixel = 0
            btList.ScrollBarThickness = 3
            btList.ScrollBarImageColor3 = Color3.fromRGB(90, 96, 112)
            btList.ScrollBarImageTransparency = 0.35
            btList.CanvasSize = UDim2.new()
            btList.AutomaticCanvasSize = Enum.AutomaticSize.Y
            btList.ScrollingDirection = Enum.ScrollingDirection.Y
            btList.Parent = frame

            local layout = Instance.new("UIListLayout", btList)
            layout.SortOrder = Enum.SortOrder.LayoutOrder
            layout.Padding = UDim.new(0, 6)

            local listPad = Instance.new("UIPadding", btList)
            listPad.PaddingTop = UDim.new(0, 1)
            listPad.PaddingBottom = UDim.new(0, 2)
            listPad.PaddingLeft = UDim.new(0, 1)
            listPad.PaddingRight = UDim.new(0, 2)

            -- Clean minimal empty state card
            btEmptyFrame = Instance.new("Frame")
            btEmptyFrame.Name = "EmptyState"
            btEmptyFrame.Size = UDim2.new(1, 0, 0, 48)
            btEmptyFrame.BackgroundColor3 = COL_CARD_DARK
            btEmptyFrame.BackgroundTransparency = 0.25
            btEmptyFrame.BorderSizePixel = 0
            btEmptyFrame.LayoutOrder = 999
            btEmptyFrame.Parent = btList
            Instance.new("UICorner", btEmptyFrame).CornerRadius = UDim.new(0, 8)
            local eStroke = Instance.new("UIStroke", btEmptyFrame)
            eStroke.Thickness = 1
            eStroke.Transparency = 0.55
            ClientCtx.bindThemeProperties(eStroke, { Color = "OutlineColor" })

            local emptyIcon = Instance.new("ImageLabel")
            emptyIcon.Position = UDim2.fromOffset(12, 16)
            emptyIcon.Size = UDim2.fromOffset(15, 15)
            emptyIcon.BackgroundTransparency = 1
            emptyIcon.ImageColor3 = COL_DIM_TEXT
            applyLucideIcon(emptyIcon, "compass")
            emptyIcon.Parent = btEmptyFrame

            local emptyLbl = Instance.new("TextLabel")
            emptyLbl.Name = "EmptyText"
            emptyLbl.Position = UDim2.fromOffset(34, 6)
            emptyLbl.Size = UDim2.new(1, -44, 1, -12)
            emptyLbl.BackgroundTransparency = 1
            emptyLbl.FontFace = FONT_MEDIUM
            emptyLbl.TextSize = 11
            emptyLbl.TextWrapped = true
            emptyLbl.TextXAlignment = Enum.TextXAlignment.Left
            emptyLbl.TextColor3 = COL_DIM_TEXT
            emptyLbl.Text = "Scanning world bosses & server timers..."
            emptyLbl.Parent = btEmptyFrame

            btFrame = frame
            btGui = sg
            return sg
        end

        local function getTrackerRow(idx)
            local row = btRowPool[idx]
            if row and row.frame and row.frame.Parent then return row end

            local card = Instance.new("Frame")
            card.Name = "Row_" .. tostring(idx)
            card.Size = UDim2.new(1, 0, 0, 52)
            card.BackgroundColor3 = COL_CARD_DARK
            card.BackgroundTransparency = 0.08
            card.BorderSizePixel = 0
            card.LayoutOrder = idx
            card.ClipsDescendants = true
            card.Parent = btList
            Instance.new("UICorner", card).CornerRadius = UDim.new(0, 8)

            local cStroke = Instance.new("UIStroke", card)
            cStroke.Thickness = 1
            cStroke.Transparency = 0.45
            ClientCtx.bindThemeProperties(cStroke, { Color = "OutlineColor" })

            -- Left 3px vertical status accent bar
            local accentBar = Instance.new("Frame")
            accentBar.Position = UDim2.fromOffset(0, 7)
            accentBar.Size = UDim2.new(0, 3, 1, -14)
            accentBar.BackgroundColor3 = COL_EMERALD
            accentBar.BorderSizePixel = 0
            accentBar.Parent = card
            Instance.new("UICorner", accentBar).CornerRadius = UDim.new(1, 0)

            -- Top line: Boss Name + Level micro-tag (left) and Distance/Timer pill + Go button (right)
            local nameLbl = Instance.new("TextLabel")
            nameLbl.Position = UDim2.fromOffset(11, 7)
            nameLbl.Size = UDim2.new(1, -104, 0, 16)
            nameLbl.BackgroundTransparency = 1
            nameLbl.FontFace = FONT_SEMIBOLD
            nameLbl.TextSize = 12
            nameLbl.TextTruncate = Enum.TextTruncate.AtEnd
            ClientCtx.bindThemeProperties(nameLbl, { TextColor3 = "FontColor" })
            nameLbl.TextXAlignment = Enum.TextXAlignment.Left
            nameLbl.Parent = card

            local rightPill = Instance.new("Frame")
            rightPill.AnchorPoint = Vector2.new(1, 0)
            rightPill.Position = UDim2.new(1, -8, 0, 6)
            rightPill.Size = UDim2.fromOffset(0, 18)
            rightPill.AutomaticSize = Enum.AutomaticSize.X
            rightPill.BackgroundColor3 = COL_PILL_BG
            rightPill.BackgroundTransparency = 0.12
            rightPill.BorderSizePixel = 0
            rightPill.Parent = card
            Instance.new("UICorner", rightPill).CornerRadius = UDim.new(1, 0)
            local rpStroke = Instance.new("UIStroke", rightPill)
            rpStroke.Thickness = 1
            rpStroke.Transparency = 0.55
            rpStroke.Color = COL_SLATE
            local rpPad = Instance.new("UIPadding", rightPill)
            rpPad.PaddingLeft = UDim.new(0, 6)
            rpPad.PaddingRight = UDim.new(0, 7)
            local rpLay = Instance.new("UIListLayout", rightPill)
            rpLay.FillDirection = Enum.FillDirection.Horizontal
            rpLay.VerticalAlignment = Enum.VerticalAlignment.Center
            rpLay.Padding = UDim.new(0, 3)

            local rpIcon = Instance.new("ImageLabel")
            rpIcon.Size = UDim2.fromOffset(10, 10)
            rpIcon.BackgroundTransparency = 1
            rpIcon.ImageColor3 = COL_EMERALD
            applyLucideIcon(rpIcon, "navigation")
            rpIcon.Parent = rightPill

            local rpTxt = Instance.new("TextLabel")
            rpTxt.Size = UDim2.fromOffset(0, 18)
            rpTxt.AutomaticSize = Enum.AutomaticSize.X
            rpTxt.BackgroundTransparency = 1
            rpTxt.FontFace = FONT_SEMIBOLD
            rpTxt.TextSize = 10
            rpTxt.TextColor3 = Color3.fromRGB(226, 232, 240)
            rpTxt.Text = ""
            rpTxt.Parent = rightPill

            -- Subtle Go glide button (only visible on active bosses with a known world position)
            local goBtn = Instance.new("TextButton")
            goBtn.AnchorPoint = Vector2.new(1, 1)
            goBtn.Position = UDim2.new(1, -8, 1, -6)
            goBtn.Size = UDim2.fromOffset(34, 17)
            goBtn.BackgroundColor3 = COL_EMERALD_BG
            goBtn.BackgroundTransparency = 0.2
            goBtn.BorderSizePixel = 0
            goBtn.AutoButtonColor = false
            goBtn.FontFace = FONT_BOLD
            goBtn.TextSize = 9
            goBtn.TextColor3 = Color3.fromRGB(167, 243, 208)
            goBtn.Text = "GO"
            goBtn.Visible = false
            goBtn.Parent = card
            Instance.new("UICorner", goBtn).CornerRadius = UDim.new(0, 5)
            local goStroke = Instance.new("UIStroke", goBtn)
            goStroke.Color = COL_EMERALD
            goStroke.Thickness = 1
            goStroke.Transparency = 0.55

            -- Meta line (Zone · Level · Timer / Status)
            local metaLbl = Instance.new("TextLabel")
            metaLbl.Position = UDim2.fromOffset(11, 24)
            metaLbl.Size = UDim2.new(1, -56, 0, 14)
            metaLbl.BackgroundTransparency = 1
            metaLbl.FontFace = FONT_MEDIUM
            metaLbl.TextSize = 10
            metaLbl.TextTruncate = Enum.TextTruncate.AtEnd
            metaLbl.TextColor3 = COL_DIM_TEXT
            metaLbl.TextXAlignment = Enum.TextXAlignment.Left
            metaLbl.Parent = card

            -- Sleek 4px HP bar track (shown for Active bosses)
            local hpTrack = Instance.new("Frame")
            hpTrack.Position = UDim2.fromOffset(11, 42)
            hpTrack.Size = UDim2.new(1, -56, 0, 4)
            hpTrack.BackgroundColor3 = COL_TRACK_BG
            hpTrack.BorderSizePixel = 0
            hpTrack.Visible = false
            hpTrack.Parent = card
            Instance.new("UICorner", hpTrack).CornerRadius = UDim.new(1, 0)

            local hpFill = Instance.new("Frame")
            hpFill.Size = UDim2.fromScale(1, 1)
            hpFill.BackgroundColor3 = COL_EMERALD
            hpFill.BorderSizePixel = 0
            hpFill.Parent = hpTrack
            Instance.new("UICorner", hpFill).CornerRadius = UDim.new(1, 0)

            row = {
                frame     = card,
                stroke    = cStroke,
                accentBar = accentBar,
                name      = nameLbl,
                meta      = metaLbl,
                pill      = rightPill,
                pillStroke= rpStroke,
                pillIcon  = rpIcon,
                pillTxt   = rpTxt,
                hpTrack   = hpTrack,
                hpFill    = hpFill,
                goBtn     = goBtn,
                targetPos = nil,
                targetNm  = nil,
            }

            regConn(card.MouseEnter:Connect(function()
                card.BackgroundColor3 = COL_CARD_HOVER
                cStroke.Transparency = 0.18
            end))
            regConn(card.MouseLeave:Connect(function()
                card.BackgroundColor3 = COL_CARD_DARK
                cStroke.Transparency = 0.45
            end))
            regConn(goBtn.MouseEnter:Connect(function()
                goBtn.BackgroundTransparency = 0.0
            end))
            regConn(goBtn.MouseLeave:Connect(function()
                goBtn.BackgroundTransparency = 0.2
            end))
            regConn(goBtn.Activated:Connect(function()
                local tp = row.targetPos
                if typeof(tp) == "Vector3" and type(ClientCtx.moveToCFrame) == "function" then
                    notify("Boss Tracker", "Gliding to " .. tostring(row.targetNm or "Boss") .. "...", 2.5)
                    task.spawn(function()
                        pcall(ClientCtx.moveToCFrame, CFrame.new(tp.X, tp.Y + 4, tp.Z), false)
                    end)
                end
            end))

            btRowPool[idx] = row
            return row
        end

        regCleanup(function()
            if btGui then pcall(function() btGui:Destroy() end) end
            btGui = nil
        end)

        spawnLoop("BossTrackerLoop", function()
            if not isAliveEpoch() then return end
            local srvNow = Workspace:GetServerTimeNow()
            local hrp = getHRP()
            local myPos = hrp and hrp.Position or nil

            -- 1. Scan live bosses in Workspace + WorldBossBar tag (always lightweight, runs even when HUD off)
            local seenModels = {}
            local activeByNorm = {}
            local function recordLiveBoss(m)
                if not m or seenModels[m] or not m.Parent then return end
                if m:GetAttribute("AddonBossDead") == true or m:GetAttribute("Disguised") == true then return end
                if not isMobAlive(m) then return end
                seenModels[m] = true
                local rawName = tostring(m:GetAttribute("AddonBossName") or getMobDisplayName(m) or m.Name)
                local cleanName, lvl, zone = parseBossDisplay(rawName, m)
                local nk = normBossKey(cleanName)
                local hp, maxHp = 0, 0
                if type(ClientCtx.getMobHP) == "function" then
                    hp, maxHp = ClientCtx.getMobHP(m)
                end
                local hpPct = (maxHp and maxHp > 0) and math.clamp(math.floor((hp / maxHp) * 100 + 0.5), 0, 100) or 100
                local p = getModelPos(m)
                local dist = (p and myPos) and math.floor((p - myPos).Magnitude + 0.5) or nil
                BT.liveModels[m] = {
                    name  = cleanName,
                    level = lvl,
                    zone  = zone,
                    norm  = nk,
                    hpPct = hpPct,
                    pos   = p,
                    dist  = dist,
                }
                BT.observedSlain[nk] = nil
                activeByNorm[nk] = BT.liveModels[m]
            end

            if CollectionService and type(CollectionService.GetTagged) == "function" then
                for _, m in ipairs(CollectionService:GetTagged("WorldBossBar")) do
                    if m:IsA("Model") then recordLiveBoss(m) end
                end
            end
            for _, m in ipairs(getAllMobs(25000)) do
                if isBossModel(m) then recordLiveBoss(m) end
            end

            -- Detect newly slain / despawned bosses that were previously seen alive
            for m, info in pairs(BT.liveModels) do
                if not seenModels[m] then
                    BT.liveModels[m] = nil
                    if info and info.norm and not activeByNorm[info.norm] then
                        BT.observedSlain[info.norm] = {
                            name    = info.name,
                            level   = info.level,
                            zone    = info.zone,
                            slainAt = srvNow,
                        }
                    end
                end
            end

            if not S.esp.bossTrackerHud then
                if btGui then btGui.Enabled = false end
                task.wait(1.5)
                return
            end

            pcall(syncFromNativeBossEventsGui)
            local sg = ensureBossTrackerHud()
            sg.Enabled = true

            -- Build merged sorted list: Active first, then Server Cooldown/Upcoming, then Observed Slain
            local entries = {}
            local coveredNorm = {}
            local activeCnt, cdCnt = 0, 0

            for _, rec in pairs(BT.events) do
                local cleanEvName, evLvl, evZone = parseBossDisplay(rec.boss, rec.model)
                local nk = normBossKey(cleanEvName)
                local liveInfo = activeByNorm[nk]
                if not liveInfo and rec.model and rec.model.Parent and isMobAlive(rec.model) then
                    local p = getModelPos(rec.model)
                    local hp, maxHp = 0, 0
                    if type(ClientCtx.getMobHP) == "function" then
                        hp, maxHp = ClientCtx.getMobHP(rec.model)
                    end
                    local pct = (maxHp and maxHp > 0) and math.clamp(math.floor((hp / maxHp) * 100 + 0.5), 0, 100) or 100
                    liveInfo = {
                        name = cleanEvName, level = evLvl, zone = evZone, norm = nk,
                        hpPct = pct, pos = p,
                        dist = (p and myPos) and math.floor((p - myPos).Magnitude + 0.5) or nil,
                    }
                end
                local subTxt, isAliveByTimer = formatBossEventSubtext(rec.st, srvNow, rec.fallbackTimerText)
                local isAlive = (liveInfo ~= nil) or ((rec.kind == "spawn" or rec.kind == "alive") and (rec.st == nil or isAliveByTimer))
                if isAlive then
                    activeCnt = activeCnt + 1
                    local bossPos = (liveInfo and liveInfo.pos) or (typeof(rec.pos) == "Vector3" and rec.pos) or nil
                    local distVal = (liveInfo and liveInfo.dist) or (bossPos and myPos and math.floor((bossPos - myPos).Magnitude + 0.5)) or nil
                    local hpPct = (liveInfo and liveInfo.hpPct) or 100
                    local zTxt = (liveInfo and liveInfo.zone) or evZone
                    local lvTxt = (liveInfo and liveInfo.level) or evLvl
                    local metaParts = {}
                    if lvTxt then table.insert(metaParts, "Lv." .. lvTxt) end
                    if zTxt then table.insert(metaParts, zTxt) end
                    table.insert(metaParts, tostring(hpPct) .. "% HP")
                    if subTxt and subTxt ~= "Active" then table.insert(metaParts, subTxt) end
                    table.insert(entries, {
                        kind     = "live",
                        order    = 1,
                        title    = (liveInfo and liveInfo.name) or cleanEvName,
                        meta     = table.concat(metaParts, " · "),
                        pillText = distVal and (tostring(distVal) .. "m") or "LIVE",
                        pillIcon = distVal and "navigation" or "flame",
                        hpPct    = hpPct,
                        pos      = bossPos,
                    })
                else
                    cdCnt = cdCnt + 1
                    local rem = (type(rec.st) == "table" and type(rec.st.backAt) == "number") and (rec.st.backAt - srvNow) or nil
                    local pillTxt = (rem and rem > 0) and fmtClock(rem) or ((type(rec.st) == "table" and rec.st.rule == "idle") and "READY" or "CD")
                    local metaParts = {}
                    if evLvl then table.insert(metaParts, "Lv." .. evLvl) end
                    if evZone then table.insert(metaParts, evZone) end
                    table.insert(metaParts, subTxt or "On cooldown")
                    table.insert(entries, {
                        kind     = "timer",
                        order    = 2,
                        title    = cleanEvName,
                        meta     = table.concat(metaParts, " · "),
                        pillText = pillTxt,
                        pillIcon = "clock",
                        hpPct    = nil,
                        pos      = nil,
                    })
                end
                if nk ~= "" then coveredNorm[nk] = true end
            end

            for nk, info in pairs(activeByNorm) do
                if not coveredNorm[nk] then
                    coveredNorm[nk] = true
                    activeCnt = activeCnt + 1
                    local metaParts = {}
                    if info.level then table.insert(metaParts, "Lv." .. info.level) end
                    if info.zone then table.insert(metaParts, info.zone) end
                    table.insert(metaParts, tostring(info.hpPct) .. "% HP")
                    table.insert(entries, {
                        kind     = "live",
                        order    = 1,
                        title    = info.name,
                        meta     = table.concat(metaParts, " · "),
                        pillText = info.dist and (tostring(info.dist) .. "m") or "LIVE",
                        pillIcon = info.dist and "navigation" or "flame",
                        hpPct    = info.hpPct,
                        pos      = info.pos,
                    })
                end
            end

            for nk, sl in pairs(BT.observedSlain) do
                if not coveredNorm[nk] and sl.slainAt and (srvNow - sl.slainAt) <= 7200 then
                    cdCnt = cdCnt + 1
                    local metaParts = {}
                    if sl.level then table.insert(metaParts, "Lv." .. sl.level) end
                    if sl.zone then table.insert(metaParts, sl.zone) end
                    table.insert(metaParts, "Defeated " .. fmtAgo(srvNow - sl.slainAt))
                    table.insert(entries, {
                        kind     = "slain",
                        order    = 3,
                        title    = sl.name,
                        meta     = table.concat(metaParts, " · "),
                        pillText = fmtAgo(srvNow - sl.slainAt),
                        pillIcon = "skull",
                        hpPct    = nil,
                        pos      = nil,
                    })
                end
            end

            table.sort(entries, function(a, b)
                if a.order ~= b.order then return a.order < b.order end
                return tostring(a.title) < tostring(b.title)
            end)

            BT.activeCount = activeCnt
            BT.cooldownCount = cdCnt
            if btLiveBadgeTxt then
                btLiveBadgeTxt.Text = tostring(activeCnt) .. " Live"
            end
            if btCdBadge and btCdBadgeTxt then
                btCdBadge.Visible = (cdCnt > 0)
                btCdBadgeTxt.Text = tostring(cdCnt) .. " CD"
            end

            if btCollapsed then
                task.wait(0.8)
                return
            end

            -- Filter by selected tab
            local visibleEntries = {}
            for _, e in ipairs(entries) do
                if btActiveFilter == "All"
                    or (btActiveFilter == "Live" and e.kind == "live")
                    or (btActiveFilter == "Timers" and e.kind ~= "live") then
                    table.insert(visibleEntries, e)
                end
            end

            if btEmptyFrame then
                btEmptyFrame.Visible = (#visibleEntries == 0)
                local emptyTxt = btEmptyFrame:FindFirstChild("EmptyText")
                if emptyTxt and emptyTxt:IsA("TextLabel") then
                    if btActiveFilter == "Live" then
                        emptyTxt.Text = "No active bosses detected right now."
                    elseif btActiveFilter == "Timers" then
                        emptyTxt.Text = "No boss respawn timers recorded yet."
                    else
                        emptyTxt.Text = "No active bosses or timers yet. Spawns appear live."
                    end
                end
            end

            local maxRows = math.min(#visibleEntries, 24)
            local contentHeight = 0
            for i = 1, maxRows do
                local e = visibleEntries[i]
                local row = getTrackerRow(i)
                local isLive = (e.kind == "live")
                local isTimer = (e.kind == "timer")
                local rowH = isLive and 52 or 44

                row.frame.LayoutOrder = i
                row.frame.Size = UDim2.new(1, 0, 0, rowH)
                row.name.Text = tostring(e.title or "Boss")
                row.meta.Text = tostring(e.meta or "")
                row.pillTxt.Text = tostring(e.pillText or "")
                applyLucideIcon(row.pillIcon, e.pillIcon or "clock")

                if isLive then
                    local pct = tonumber(e.hpPct) or 100
                    local hpCol = (pct > 60) and COL_EMERALD or ((pct > 25) and COL_AMBER or COL_CRIMSON)
                    row.accentBar.BackgroundColor3 = COL_EMERALD
                    row.pill.BackgroundColor3 = COL_EMERALD_BG
                    row.pillStroke.Color = COL_EMERALD
                    row.pillIcon.ImageColor3 = COL_EMERALD
                    row.pillTxt.TextColor3 = Color3.fromRGB(167, 243, 208)
                    row.hpTrack.Visible = true
                    row.hpFill.Size = UDim2.fromScale(math.clamp(pct / 100, 0.02, 1), 1)
                    row.hpFill.BackgroundColor3 = hpCol
                    row.targetPos = e.pos
                    row.targetNm = e.title
                    row.goBtn.Visible = (typeof(e.pos) == "Vector3")
                    row.meta.Size = UDim2.new(1, row.goBtn.Visible and -56 or -20, 0, 14)
                    row.hpTrack.Size = UDim2.new(1, row.goBtn.Visible and -56 or -20, 0, 4)
                elseif isTimer then
                    row.accentBar.BackgroundColor3 = COL_AMBER
                    row.pill.BackgroundColor3 = COL_AMBER_BG
                    row.pillStroke.Color = COL_AMBER
                    row.pillIcon.ImageColor3 = COL_AMBER
                    row.pillTxt.TextColor3 = Color3.fromRGB(253, 230, 138)
                    row.hpTrack.Visible = false
                    row.goBtn.Visible = false
                    row.targetPos = nil
                    row.meta.Size = UDim2.new(1, -20, 0, 14)
                else
                    row.accentBar.BackgroundColor3 = COL_SLATE
                    row.pill.BackgroundColor3 = COL_PILL_BG
                    row.pillStroke.Color = COL_SLATE
                    row.pillIcon.ImageColor3 = COL_SLATE
                    row.pillTxt.TextColor3 = Color3.fromRGB(203, 213, 225)
                    row.hpTrack.Visible = false
                    row.goBtn.Visible = false
                    row.targetPos = nil
                    row.meta.Size = UDim2.new(1, -20, 0, 14)
                end

                row.frame.Visible = true
                contentHeight = contentHeight + rowH + (i > 1 and 6 or 0)
            end
            for i = maxRows + 1, #btRowPool do
                if btRowPool[i] and btRowPool[i].frame then
                    btRowPool[i].frame.Visible = false
                end
            end

            -- Smooth dynamic card height clamped cleanly inside current viewport height
            if btFrame then
                local cam = Workspace.CurrentCamera
                local vpY = (cam and cam.ViewportSize and cam.ViewportSize.Y > 200) and cam.ViewportSize.Y or 720
                local maxCardH = math.clamp(vpY - btFrame.AbsolutePosition.Y - 16, 136, 272)
                local maxBodyH = math.max(52, maxCardH - 84)
                local bodyH = (maxRows == 0) and 52 or math.clamp(contentHeight + 4, 52, maxBodyH)
                local targetH = 84 + bodyH
                btFrame.Size = UDim2.fromOffset(276, targetH)
            end

            btDirtyRender = false
            local waitUntil = os.clock() + 0.9
            while os.clock() < waitUntil and not btDirtyRender and isAliveEpoch() do
                task.wait(0.15)
            end
        end)
    end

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
            S.farm.autoRaceForm = false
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
        if S.guard then
            S.guard.autoHideUnderground = false
        end
        if S.esp then
            S.esp.enabled = false
            S.esp.radarHud = false
            S.esp.bossTrackerHud = false
        end
        -- Avoid calling UI toggle:SetValue(false) during teardown; their callbacks can spawn tasks or GC scans mid-unload.
        if type(ClientCtx.stopAutoHideUnderground) == "function" then pcall(ClientCtx.stopAutoHideUnderground, true) end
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
                -- Destroy both ScreenGuis first so UI/overlays are never left orphaned if Library:Unload() yields or errors
                if lib.ScreenGui and lib.Unloaded ~= true then
                    pcall(function() lib.ScreenGui:Destroy() end)
                end
                if lib.OverlayScreenGui and lib.Unloaded ~= true then
                    pcall(function() lib.OverlayScreenGui:Destroy() end)
                end
                if type(lib.Unload) == "function" and lib.Unloaded ~= true then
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

    -- The library can unload from its own controls; run the same hub cleanup once.
    -- Library.Unloaded is already true during this callback, preventing recursion.
    ClientCtx.Library:OnUnload(function()
        if not ClientCtx.Unloaded and not ClientCtx.Unloading then
            ClientCtx.Unload({ fromLibrary = true })
        end
    end)
end
