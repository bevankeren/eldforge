-- ELDFORGE: Fourblues telemetry/queue architecture, Eldforge catalog & protocol.
-- Logging functions below are ported from fourblues/src/03_parry_anim_db.lua.
do
	local S = EldforgeHub.S
	local PE = {
		animDb = {},
		passiveIds = {},
		catalogCount = 0,
		catalogReady = false,
		learned = {},
		learnedLocked = {},
		learnedCount = 0,
		calDirty = false,
		lastCalSaveAt = 0,
		clips = {},
		loading = {},
		pending = {},
		activeAnims = setmetatable({}, { __mode = "k" }),
		nextPendingId = 0,
		nextTrackId = 0,
		logs = {},
		logSeq = 0,
		logDirty = true,
		hudDirty = true,
		records = {},
		recordSeq = 0,
		lastPingMs = 0,
		lastActionText = "Idle",
		lastHitboxInfo = "",
		lastDefendCtx = nil,
		totalBlocks = 0,
		perfectBlocks = 0,
		totalDodges = 0,
		perfectDodges = 0,
		totalMisses = 0,
		stats = {
			parry = 0,
			evade = 0,
			block = 0,
			hit = 0,
			defBlock = 0,
			defDodge = 0,
			skip = 0,
			deltaSumMs = 0,
			deltaCount = 0,
		},
	}
	EldforgeHub.PE = PE
	S._parryEngine = PE
	local MAX_LOGS = 200
	local CAL_PATH = "BeverlyHub/Eldforge/parry_cal_v2.json"
	local function shortName(model)
		if type(model) == "string" then
			return model
		end
		return model and model.Name or "Global"
	end
	local function pushLog(evType, attacker, source, info)
		if type(info) == "string" then
			info = { note = info }
		end
		if evType == "SKIP" and not S.parry.logSkips then
			return
		end
		PE.logSeq = PE.logSeq + 1
		local st = PE.stats
		if evType == "PARRY" then
			st.parry = st.parry + 1
		elseif evType == "EVADE" then
			st.evade = st.evade + 1
		elseif evType == "BLOCK" then
			st.block = st.block + 1
		elseif evType == "HIT" then
			st.hit = st.hit + 1
		elseif evType == "DEF_BLK" then
			st.defBlock = st.defBlock + 1
		elseif evType == "DEF_DDG" then
			st.defDodge = st.defDodge + 1
		elseif evType == "SKIP" then
			st.skip = st.skip + 1
		end

		local dMs = info and info.deltaMs or nil
		if type(dMs) == "number" and (evType == "PARRY" or evType == "BLOCK" or evType == "HIT") then
			st.deltaSumMs = st.deltaSumMs + dMs
			st.deltaCount = st.deltaCount + 1
		end

		local rec = {
			seq = PE.logSeq,
			ts = os.date("%H:%M:%S"),
			clk = math.floor(os.clock() * 1000) / 1000,
			ev = evType,
			att = shortName(attacker),
			src = tostring(source or "-"),
			animId = info and info.animId or "-",
			tPos = info and info.tPos or nil,
			tLen = info and info.tLen or nil,
			tSpd = info and info.tSpd or nil,
			frac = info and info.frac or nil,
			deltaMs = dMs,
			dist = info and info.dist or nil,
			fwd = info and info.fwd or nil,
			side = info and info.side or nil,
			hb = info and info.hb or "-",
			ping = PE.lastPingMs,
			mySt = info and info.mySt or "-",
			note = info and info.note or nil,
		}
		table.insert(PE.logs, rec)
		if #PE.logs > MAX_LOGS then
			table.remove(PE.logs, 1)
		end
		PE.logDirty = true
		PE.hudDirty = true
		rec.kind = evType
	end
	PE.pushLog = pushLog

	function PE.formatLogLine(rec)
		local dStr = rec.deltaMs and string.format(" d:%+dms", math.floor(rec.deltaMs + 0.5)) or ""
		local posStr = (rec.tPos and rec.tLen) and string.format(" @%.2f/%.2f", rec.tPos, rec.tLen) or ""
		local geoStr = rec.dist and string.format(" r:%.1f(f:%.1f,s:%.1f)", rec.dist, rec.fwd or 0, rec.side or 0) or ""
		local noteStr = rec.note and (" [" .. tostring(rec.note) .. "]") or ""
		return string.format(
			"[%s] %-7s | %s | %s%s%s%s | %dms%s",
			rec.ts,
			rec.ev,
			rec.att,
			rec.src,
			dStr,
			posStr,
			geoStr,
			rec.ping or 0,
			noteStr
		)
	end

	function PE.getLogSummaryText()
		local st = PE.stats
		local totalImpacts = st.parry + st.block + st.hit
		local perfRate = (totalImpacts > 0) and math.floor((st.parry / totalImpacts) * 100 + 0.5) or 0
		local avgDelta = (st.deltaCount > 0) and math.floor((st.deltaSumMs / st.deltaCount) + 0.5) or 0
		return string.format(
			"Perf:%d (%d%%) | Blk:%d | Hit:%d | Ev:%d | AvgΔ:%+dms | Logs:%d",
			st.parry,
			perfRate,
			st.block,
			st.hit,
			st.evade,
			avgDelta,
			#PE.logs
		)
	end

	function PE.getRecentLogsText(maxRows)
		local n = #PE.logs
		if n == 0 then
			return "No combat events logged yet."
		end
		local count = math.min(n, maxRows or 10)
		local lines = {}
		for i = n, n - count + 1, -1 do
			table.insert(lines, PE.formatLogLine(PE.logs[i]))
		end
		return table.concat(lines, "\n")
	end

	function PE.clearLogs()
		table.clear(PE.logs)
		PE.logSeq = 0
		PE.stats.parry = 0
		PE.stats.evade = 0
		PE.stats.block = 0
		PE.stats.hit = 0
		PE.stats.defBlock = 0
		PE.stats.defDodge = 0
		PE.stats.skip = 0
		PE.stats.deltaSumMs = 0
		PE.stats.deltaCount = 0
		PE.logDirty = true
	end

	function PE.exportLogsJSON()
		local payload = {
			game = "Eldforge",
			schema = 2,
			recorder = PE.records,
			exportedAt = os.date("%Y-%m-%d %H:%M:%S"),
			pingMs = PE.lastPingMs,
			settings = {
				leadMs = S.parry.leadMs,
				holdMs = S.parry.holdMs,
				range = S.parry.range,
				hitboxCheck = S.parry.hitboxCheck,
				predictVelocity = S.parry.predictVelocity,
				pingComp = S.parry.pingComp,
			},
			stats = PE.stats,
			learnedCount = PE.learnedCount,
			learned = PE.learned,
			logs = PE.logs,
		}
		local ok, encoded = pcall(HttpService.JSONEncode, HttpService, payload)
		return ok and encoded or "{}"
	end

	function PE.saveLogsToFile()
		if type(writefile) ~= "function" then
			return false, "writefile unavailable"
		end
		local json = PE.exportLogsJSON()
		local fname = "BeverlyHub/Eldforge/parry_log_latest.json"
		local ok, err = pcall(function()
			if type(makefolder) == "function" and type(isfolder) == "function" then
				if not isfolder("BeverlyHub") then
					makefolder("BeverlyHub")
				end
				if not isfolder("BeverlyHub/Eldforge") then
					makefolder("BeverlyHub/Eldforge")
				end
			end
			writefile(fname, json)
		end)
		return ok, ok and fname or tostring(err)
	end

	local function jsonSafe(value, seen, depth)
		local kind = typeof(value)
		if kind == "Vector3" then
			return { x = value.X, y = value.Y, z = value.Z }
		end
		if kind == "CFrame" then
			return { value:GetComponents() }
		end
		if kind == "Color3" then
			return { r = value.R, g = value.G, b = value.B }
		end
		if kind == "Instance" then
			return value:GetFullName()
		end
		if type(value) == "number" then
			return value == value and math.abs(value) < math.huge and value or tostring(value)
		end
		if type(value) == "table" then
			if seen[value] or depth > 8 then
				return "RECURSIVE_OR_DEPTH_LIMIT"
			end
			seen[value] = true
			local out = {}
			for k, v in pairs(value) do
				out[k] = jsonSafe(v, seen, depth + 1)
			end
			seen[value] = nil
			return out
		end
		if type(value) == "string" or type(value) == "boolean" or value == nil then
			return value
		end
		return tostring(value)
	end
	function PE.capture(kind, fields)
		if type(fields) == "table" and type(fields.dist) == "number" and fields.dist > (S.parry.recordRange or 100) then
			return
		end
		if not S.parry.recording then
			return
		end
		PE.recordSeq = PE.recordSeq + 1
		fields = jsonSafe(fields or {}, {}, 0)
		fields.seq, fields.kind, fields.clock = PE.recordSeq, kind, os.clock()
		fields.serverTime = Workspace:GetServerTimeNow()
		fields.placeVersion = game.PlaceVersion
		table.insert(PE.records, fields)
		if #PE.records > 1200 then
			table.remove(PE.records, 1)
		end
	end
	function PE.extractAnimDigits(raw)
		return tostring(raw or ""):match("%d+")
	end
	local function passive(name)
		name = tostring(name or ""):lower()
		for _, word in ipairs({
			"idle",
			"walk",
			"run",
			"sprint",
			"jump",
			"fall",
			"climb",
			"swim",
			"sit",
			"stance",
			"death",
			"fidget",
			"equip",
			"reload",
			"clash",
			"stagger",
			"block",
			"hitreact",
			"sleep",
			"dormant",
			"flinch",
			"rise",
		}) do
			if name:find(word, 1, true) then
				return true
			end
		end
		return false
	end
	PE.isPassiveAnimName = passive
	local function register(animation, category, owner)
		if not animation:IsA("Animation") then
			return
		end
		local id = PE.extractAnimDigits(animation.AnimationId)
		if not id or id == "0" then
			return
		end
		if passive(animation.Name) then
			PE.passiveIds[id] = true
			return
		end
		if PE.animDb[id] then
			PE.animDb[id].owners[owner] = true
			return
		end
		PE.animDb[id] = {
			id = id,
			name = animation.Name,
			owner = owner,
			owners = { [owner] = true },
			category = category,
			source = animation:GetFullName(),
			timingSource = "UNRESOLVED",
			hits = {},
			cueOnly = true,
		}
		PE.catalogCount = PE.catalogCount + 1
	end
	function PE.buildAnimCatalog()
		local assets = ReplicatedStorage:FindFirstChild("Assets")
		local animations = assets and assets:FindFirstChild("Animations")
		if animations then
			for _, category in ipairs({ "Actions", "Running", "Combat", "Dash", "CharacterAnimations" }) do
				local root = animations:FindFirstChild(category)
				if root then
					for _, animation in ipairs(root:GetDescendants()) do
						if animation:IsA("Animation") then
							local pid = PE.extractAnimDigits(animation.AnimationId)
							if pid then
								PE.passiveIds[pid] = true
							end
						end
					end
				end
			end
			for _, category in ipairs({ "Mobs", "Weapons" }) do
				local root = animations:FindFirstChild(category)
				if root then
					for _, owner in ipairs(root:GetChildren()) do
						for _, animation in ipairs(owner:GetDescendants()) do
							register(animation, category, owner.Name)
						end
					end
				end
			end
		end
		local addons = ReplicatedStorage:FindFirstChild("EldforgeAddons")
		if addons then
			for _, name in ipairs({ "SkillAnimations", "SkillAnimationsUpper" }) do
				local root = addons:FindFirstChild(name)
				if root then
					for _, a in ipairs(root:GetDescendants()) do
						register(a, "Skill", a.Parent.Name)
					end
				end
			end
		end
		PE.catalogReady = true
	end
	PE.STRIKE_MARKERS = {
		Hit = true,
		Slam = true,
		Claw = true,
		Slash = true,
		Cleave = true,
		Punch = true,
		PunchB = true,
		Impact = true,
		impact = true,
		AxeSlash = true,
		Uppercut = true,
		Sweep = true,
		Shatter = true,
		Spray = true,
		Throw = true,
		Roar = true,
		Shoot = true,
		Fire = true,
		Lunge = true,
		Bite = true,
		Stomp = true,
		Spin = true,
		Kick = true,
		Strike = true,
		Blow = true,
		Release = true,
	}
	PE.TELEGRAPH_MARKERS = { Telegraph = true }
	-- Verified hit timings & unscaled hitboxes for markerless boss animations (e.g. Stag King / Deer)
	PE.BOSS_TIMING_OVERRIDES = {
		["90210047418922"] = { -- Deer (Stag King) Stomp: HerdCall hits @1.65s, RoyalStomp @1.13s (AoE unblockable -> Dodge)
			{ at = 1.13, castKey = "RoyalStomp", marker = "RoyalStomp", actionType = "Dodge", forceDodge = true, geo = { shape = "circle", range = 17, offset = 0 } },
			{ at = 1.65, castKey = "HerdCall", marker = "HerdCall", actionType = "Dodge", forceDodge = true, geo = { shape = "circle", range = 17, offset = 0 } },
			{ at = 1.13, marker = "Stomp", actionType = "Dodge", forceDodge = true, geo = { shape = "circle", range = 17, offset = 0 } },
		},
		["105560929899188"] = { -- Deer (Stag King) Stampede / AntlerCharge (lane -> Dodge)
			{ at = 2.30, marker = "Stampede", actionType = "Dodge", forceDodge = true, geo = { shape = "lane", range = 34, width = 12, offset = 0 } },
		},
		["91319999919787"] = { -- Deer (Stag King) HeadButt (PowerClashData T=0.60s)
			{ at = 0.60, marker = "HeadButt", geo = { shape = "cone", range = 16, angle = 135, offset = 0 } },
		},
		["110477559227153"] = { -- Skeleton King Hollow Cleave (PowerClashData T=0.35s)
			{ at = 0.35, marker = "HollowCleave", geo = { shape = "cone", range = 18, angle = 150, offset = 0 } },
		},
		["100612050613050"] = { -- Golem Slam (PowerClashData T=0.91s)
			{ at = 0.91, marker = "GolemSlam", actionType = "Dodge", forceDodge = true, geo = { shape = "circle", range = 18, offset = 0 } },
		},
	}
	function PE.getBossOverrideHits(animId, actor)
		local list = PE.BOSS_TIMING_OVERRIDES[animId]
		if not list or #list == 0 then
			return nil
		end
		local ck = actor and actor:GetAttribute("MobCastKey")
		local matched = {}
		for _, h in ipairs(list) do
			if h.castKey and h.castKey == ck then
				matched[#matched + 1] = h
			end
		end
		if #matched > 0 then
			return matched
		end
		local fallback = {}
		for _, h in ipairs(list) do
			if not h.castKey then
				fallback[#fallback + 1] = h
			end
		end
		return #fallback > 0 and fallback or { list[1] }
	end
	function PE.getLearnedMedian(ownerName, castKey, animId)
		if not animId then
			return nil, 0
		end
		local k1 = tostring(ownerName or "") .. "|" .. tostring(castKey or "") .. "|" .. tostring(animId)
		local k2 = tostring(ownerName or "") .. "||" .. tostring(animId)
		local sample = PE.learned[k1] or PE.learned[k2]
		if not sample then
			local suffix = "|" .. tostring(animId)
			for k, s in pairs(PE.learned) do
				if type(k) == "string" and k:sub(-#suffix) == suffix and type(s) == "table" and s.values and #s.values > 0 then
					sample = s
					break
				end
			end
		end
		local vals = sample and sample.values
		if type(vals) ~= "table" or #vals == 0 then
			return nil, 0
		end
		local copy = {}
		for i, v in ipairs(vals) do
			if type(v) == "number" and v > 0.05 then
				copy[#copy + 1] = v
			end
		end
		if #copy == 0 then
			return nil, 0
		end
		table.sort(copy)
		local mid = math.floor((#copy + 1) / 2)
		return copy[mid], #copy
	end
	function PE.requestClip(id)
		if PE.clips[id] ~= nil or PE.loading[id] then
			return
		end
		PE.loading[id] = true
		task.spawn(function()
			local ok, result = pcall(function()
				local clip = game:GetService("AnimationClipProvider"):GetAnimationClipAsync("rbxassetid://" .. id)
				local markers = {}
				if clip:IsA("KeyframeSequence") then
					for _, key in ipairs(clip:GetKeyframes()) do
						for _, marker in ipairs(key:GetMarkers()) do
							markers[#markers + 1] = { at = key.Time, name = marker.Name, value = marker.Value }
						end
					end
				end
				table.sort(markers, function(a, b)
					return a.at < b.at
				end)
				local hits, telegraph = {}, nil
				for _, m in ipairs(markers) do
					if m.name == "Telegraph" then
						telegraph = m
					end
					if PE.STRIKE_MARKERS[m.name] then
						local previous = hits[#hits]
						if not previous or math.abs(previous.at - m.at) > 0.025 then
							hits[#hits + 1] = {
								at = m.at,
								marker = m.name,
								value = m.value,
								telegraph = telegraph and telegraph.value or nil,
							}
						end
					end
				end
				return { markers = markers, hits = hits, source = "CLIENT_CLIP_CUE_NOT_SERVER_DAMAGE" }
			end)
			PE.loading[id] = nil
			if not EldforgeHub.isAliveEpoch() then
				return
			end
			if ok then
				PE.clips[id] = result
				local entry = PE.animDb[id]
				if entry then
					entry.hits = result.hits
					entry.timingSource = result.source
				end
			else
				PE.pushLog("CLIP", "Asset", id, { note = tostring(result) })
			end
		end)
	end
	function PE.recordOutcome(id, kind)
		if kind == "BLOCK" then
			PE.totalBlocks = PE.totalBlocks + 1
		elseif kind == "DODGE" then
			PE.totalDodges = PE.totalDodges + 1
		elseif kind == "PERFECT_BLOCK" then
			PE.perfectBlocks = PE.perfectBlocks + 1
		elseif kind == "PERFECT_DODGE" then
			PE.perfectDodges = PE.perfectDodges + 1
		elseif kind == "MISS" then
			PE.totalMisses = PE.totalMisses + 1
		end
		PE.hudDirty = true
	end
	local function folder()
		if type(makefolder) == "function" and type(isfolder) == "function" then
			if not isfolder("BeverlyHub") then
				makefolder("BeverlyHub")
			end
			if not isfolder("BeverlyHub/Eldforge") then
				makefolder("BeverlyHub/Eldforge")
			end
		end
	end
	function PE.flushCalibrations(force)
		if not S.parry.persistCal or not PE.calDirty or type(writefile) ~= "function" then
			return
		end
		if not force and os.clock() - PE.lastCalSaveAt < 5 then
			return
		end
		local ok = pcall(function()
			folder()
			writefile(
				CAL_PATH,
				HttpService:JSONEncode({ schema = 2, placeVersion = game.PlaceVersion, samples = PE.learned })
			)
		end)
		if ok then
			PE.calDirty = false
			PE.lastCalSaveAt = os.clock()
		end
	end
	function PE.resetCalibrations()
		table.clear(PE.learned)
		table.clear(PE.learnedLocked)
		PE.learnedCount = 0
		PE.calDirty = true
		PE.flushCalibrations(true)
		PE.pushLog("CAL", "System", "Reset", { note = "Cleared empirical samples" })
	end
	function PE.loadCalibrations()
		if type(isfile) ~= "function" or type(readfile) ~= "function" or not isfile(CAL_PATH) then
			return
		end
		local ok, data = pcall(function()
			return HttpService:JSONDecode(readfile(CAL_PATH))
		end)
		if
			ok
			and type(data) == "table"
			and data.schema == 2
			and data.placeVersion == game.PlaceVersion
			and type(data.samples) == "table"
		then
			for key, sample in pairs(data.samples) do
				if
					type(key) == "string"
					and type(sample) == "table"
					and type(sample.values) == "table"
					and #sample.values <= 20
				then
					local valid = true
					for _, v in ipairs(sample.values) do
						if type(v) ~= "number" or v ~= v or v < 0 or v > 30 then
							valid = false
						end
					end
					if valid then
						PE.learned[key] = sample
						PE.learnedCount = PE.learnedCount + 1
					end
				end
			end
		end
	end
	PE.buildAnimCatalog()
	PE.loadCalibrations()
	PE.pushLog(
		"INIT",
		"Engine",
		"Fourblues -> Eldforge",
		{ note = tostring(PE.catalogCount) .. " animation candidates; recorder active" }
	)
	EldforgeHub.regCleanup(function()
		PE.flushCalibrations(true)
	end)
end
