-- 03 ANIMATION CATALOG & TELEMETRY
-- Structured event logging and JSON export helpers.
do
	local S = ClientCtx.S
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
		clipFailAt = {},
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
	ClientCtx.PE = PE
	S._parryEngine = PE
	local MAX_LOGS = 200
	local CAL_PATH = "Fluffy/eldforge/parry_cal_v2.json"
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
		if evType == "SKIP" and not (S.parry.logSkips or S.parry.verboseLog) then
			return
		end
		PE.logSeq = PE.logSeq + 1
		local st = PE.stats
		if evType == "PARRY" or evType == "PERFECT_BLOCK" then
			st.parry = st.parry + 1
		elseif evType == "EVADE" or evType == "PERFECT_DODGE" then
			st.evade = st.evade + 1
		elseif evType == "BLOCK" then
			st.block = st.block + 1
		elseif evType == "HIT" or evType == "GUARD_BREAK" then
			st.hit = st.hit + 1
		elseif evType == "DEF_BLK" then
			st.defBlock = st.defBlock + 1
		elseif evType == "DEF_DDG" then
			st.defDodge = st.defDodge + 1
		elseif evType == "SKIP" then
			st.skip = st.skip + 1
		end

		local dMs = info and info.deltaMs or nil
		if
			type(dMs) == "number"
			and (
				evType == "PARRY"
				or evType == "PERFECT_BLOCK"
				or evType == "PERFECT_DODGE"
				or evType == "BLOCK"
				or evType == "HIT"
				or evType == "GUARD_BREAK"
			)
		then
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
				predictVelocity = S.parry.predictVel,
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
		local fname = "Fluffy/eldforge/parry_log_latest.json"
		local ok, err = pcall(function()
			if type(makefolder) == "function" and type(isfolder) == "function" then
				if not isfolder("Fluffy") then
					makefolder("Fluffy")
				end
				if not isfolder("Fluffy/eldforge") then
					makefolder("Fluffy/eldforge")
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
	-- Verified Eldforge combat timing constants (Configs.BASECOMBAT, PlaceVersion 8233)
	PE.COMBAT_CONSTANTS = {
		PERFECT_BLOCK_INTERVAL = 0.15,
		PERFECT_DODGE_INTERVAL = 0.20,
		MOB_PARRY_INTERVAL = 0.30,
		MOB_PARRY_CHAIN_INTERVAL = 0.70,
		BLOCK_DURABILITY = 100,
		PLACE_VERSION = 8233,
	}

	local OFFENSIVE_KEYWORDS = {
		"attack",
		"slash",
		"strike",
		"smash",
		"crush",
		"bash",
		"stab",
		"thrust",
		"shot",
		"shoot",
		"toss",
		"sweep",
		"cleave",
		"slam",
		"bite",
		"claw",
		"punch",
		"kick",
		"stomp",
		"barrage",
		"burst",
		"beam",
		"rain",
		"spray",
		"breath",
		"gust",
		"lunge",
		"pounce",
		"charge",
		"combo",
		"skill",
		"critical",
		"aerial",
		"tornado",
		"counter",
		"fatal",
		"uppercut",
		"shatter",
		"volley",
		"blast",
		"purge",
		"reap",
		"clamp",
		"dive",
		"spit",
		"drain",
		"swarm",
		"melee",
		"backstab",
		"throw",
		"roar",
		"swing",
		"pierce",
		"whirl",
		"nova",
		"quake",
		"meteor",
		"void_rise",
		"fire_dash",
		"flurry",
		"grab",
		"execute",
		"headbutt",
		"stampede",
		"jab",
	}

	local STRICT_PASSIVE_WORDS = {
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
		"unequip",
		"reload",
		"stagger",
		"hitreact",
		"hit_react",
		"sleep",
		"dormant",
		"flinch",
		"emote",
		"dance",
		"craft",
		"ragdoll",
		"knockdown",
		"getup",
		"respawn",
		"guardbreak",
		"guard_break",
	}

	local CONTEXTUAL_PASSIVE_WORDS = {
		"block",
		"clash",
		"rise",
	}

	local function hasOffensiveKeyword(lowerName)
		for _, word in ipairs(OFFENSIVE_KEYWORDS) do
			if lowerName:find(word, 1, true) then
				return true
			end
		end
		return false
	end

	local function passive(name)
		local lower = tostring(name or ""):lower()
		if lower == "" then
			return false
		end
		for _, word in ipairs(STRICT_PASSIVE_WORDS) do
			if lower:find(word, 1, true) then
				return true
			end
		end
		if hasOffensiveKeyword(lower) then
			return false
		end
		for _, word in ipairs(CONTEXTUAL_PASSIVE_WORDS) do
			if lower:find(word, 1, true) then
				return true
			end
		end
		return false
	end
	PE.isPassiveAnimName = passive

	local function registerId(id, name, category, owner, sourcePath, extra)
		if not id or id == "0" then
			return nil
		end
		local cleanName = tostring(name or "Attack")
		if PE.NON_STRIKE_IDS and PE.NON_STRIKE_IDS[id] then
			return nil
		end
		local hasVerified = (PE.MOB_ANIM_DB and PE.MOB_ANIM_DB[id] ~= nil)
			or (PE.WEAPON_ANIM_DB and PE.WEAPON_ANIM_DB[id] ~= nil)
			or (PE.SKILL_ANIM_DB and PE.SKILL_ANIM_DB[id] ~= nil)
		if not hasVerified and passive(cleanName) then
			PE.passiveIds[id] = true
			return nil
		end
		local existing = PE.animDb[id]
		if existing then
			if owner and owner ~= "" then
				existing.owners[owner] = true
			end
			if (existing.name == "" or existing.name == "Attack" or existing.name == "Animation") and cleanName ~= "" then
				existing.name = cleanName
			end
			if extra and type(extra.length) == "number" and extra.length > 0.05 then
				existing.trackLength = extra.length
			end
			return existing
		end
		local entry = {
			id = id,
			name = cleanName,
			owner = owner or "Unknown",
			owners = { [owner or "Unknown"] = true },
			category = category or "Mobs",
			source = sourcePath or "Runtime",
			timingSource = hasVerified and "VERIFIED_DB" or "UNRESOLVED",
			hits = {},
			cueOnly = not hasVerified,
			dynamic = extra and extra.dynamic == true or false,
			trackLength = extra and extra.length or nil,
		}
		PE.animDb[id] = entry
		PE.catalogCount = PE.catalogCount + 1
		return entry
	end

	local function register(animation, category, owner)
		if not animation or not animation:IsA("Animation") then
			return nil
		end
		local id = PE.extractAnimDigits(animation.AnimationId)
		if not id or id == "0" then
			return nil
		end
		return registerId(id, animation.Name, category, owner, animation:GetFullName())
	end

	function PE.registerDynamicAnim(rawId, name, owner, category, track)
		local id = PE.extractAnimDigits(rawId)
		if not id or id == "0" then
			return nil
		end
		local len = nil
		if track then
			local ok, l = pcall(function()
				return track.Length
			end)
			if ok and type(l) == "number" and l > 0.05 then
				len = l
			end
		end
		local entry = registerId(id, name, category or "Mobs", owner or "Runtime", "RuntimeTrack", {
			dynamic = true,
			length = len,
		})
		if entry and not PE.clips[id] and not PE.loading[id] then
			PE.requestClip(id)
		end
		return entry
	end

	function PE.scanRuntimeAnims(root, defaultCategory, defaultOwner)
		if not root then
			return 0
		end
		local added = 0
		local before = PE.catalogCount
		local ok, desc = pcall(root.GetDescendants, root)
		if not ok or type(desc) ~= "table" then
			return 0
		end
		for _, inst in ipairs(desc) do
			if inst:IsA("Animation") then
				local ownerName = defaultOwner or (inst.Parent and inst.Parent.Name) or root.Name
				register(inst, defaultCategory or "Mobs", ownerName)
			end
		end
		added = PE.catalogCount - before
		return added
	end

	local function ingestSkillAnimsTable(tbl, prefix)
		if type(tbl) ~= "table" then
			return
		end
		for k, v in pairs(tbl) do
			local keyName = prefix and (prefix .. "." .. tostring(k)) or tostring(k)
			if type(v) == "string" or type(v) == "number" then
				local id = PE.extractAnimDigits(v)
				if id and id ~= "0" then
					registerId(id, keyName, "Skill", "SkillAnims", "ReplicatedStorage.EldforgeAddons.SkillAnims." .. keyName)
				end
			elseif type(v) == "table" then
				local raw = v.id or v.Id or v.animId or v.AnimId or v.AnimationId or v.animationId or v.anim
				if raw then
					local id = PE.extractAnimDigits(raw)
					if id and id ~= "0" then
						registerId(id, v.name or keyName, "Skill", "SkillAnims", "ReplicatedStorage.EldforgeAddons.SkillAnims." .. keyName)
					end
				else
					ingestSkillAnimsTable(v, keyName)
				end
			end
		end
	end

	function PE.buildAnimCatalog()
		local sliceStart = os.clock()
		local function maybeYield()
			if os.clock() - sliceStart >= 0.004 then
				task.wait()
				sliceStart = os.clock()
			end
		end
		local assets = ReplicatedStorage:FindFirstChild("Assets")
		local animations = assets and assets:FindFirstChild("Animations")
		local handledAnimFolders = {
			Actions = true,
			Running = true,
			Dash = true,
			CharacterAnimations = true,
			Combat = true,
			Mobs = true,
			Weapons = true,
			Skills = true,
		}
		if animations then
			for _, category in ipairs({ "Actions", "Running", "Dash", "CharacterAnimations" }) do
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
					maybeYield()
				end
			end
			-- Assets.Animations.Combat: filter by name rather than blindly marking all passive
			local combatRoot = animations:FindFirstChild("Combat")
			if combatRoot then
				for _, animation in ipairs(combatRoot:GetDescendants()) do
					if animation:IsA("Animation") then
						if passive(animation.Name) then
							local pid = PE.extractAnimDigits(animation.AnimationId)
							if pid then
								PE.passiveIds[pid] = true
							end
						else
							register(animation, "Weapons", animation.Parent and animation.Parent.Name or "Combat")
						end
					end
				end
				maybeYield()
			end
			for _, category in ipairs({ "Mobs", "Weapons" }) do
				local root = animations:FindFirstChild(category)
				if root then
					for _, owner in ipairs(root:GetChildren()) do
						if owner:IsA("Animation") then
							register(owner, category, category)
						else
							for _, animation in ipairs(owner:GetDescendants()) do
								register(animation, category, owner.Name)
							end
						end
						maybeYield()
					end
				end
			end
			local skillsRoot = animations:FindFirstChild("Skills")
			if skillsRoot then
				for _, animation in ipairs(skillsRoot:GetDescendants()) do
					register(animation, "Skill", animation.Parent and animation.Parent.Name or "Skills")
				end
				maybeYield()
			end
			-- Catch any newly added subfolders under Assets.Animations
			for _, child in ipairs(animations:GetChildren()) do
				if not handledAnimFolders[child.Name] then
					if child:IsA("Animation") then
						register(child, "Mobs", child.Name)
					else
						for _, animation in ipairs(child:GetDescendants()) do
							register(animation, child.Name, animation.Parent and animation.Parent.Name or child.Name)
						end
					end
					maybeYield()
				end
			end
		end
		local addons = ReplicatedStorage:FindFirstChild("EldforgeAddons")
		if addons then
			for _, name in ipairs({ "SkillAnimations", "SkillAnimationsUpper" }) do
				local root = addons:FindFirstChild(name)
				if root then
					for _, a in ipairs(root:GetDescendants()) do
						register(a, "Skill", a.Parent and a.Parent.Name or name)
					end
					maybeYield()
				end
			end
			local huntersLog = addons:FindFirstChild("HuntersLogModels")
			if huntersLog then
				for _, model in ipairs(huntersLog:GetChildren()) do
					for _, a in ipairs(model:GetDescendants()) do
						register(a, "Mobs", model.Name)
					end
					maybeYield()
				end
			end
			local skillAnimsMod = addons:FindFirstChild("SkillAnims")
			if skillAnimsMod and skillAnimsMod:IsA("ModuleScript") and type(require) == "function" then
				local ok, tbl = pcall(require, skillAnimsMod)
				if ok and type(tbl) == "table" then
					ingestSkillAnimsTable(tbl, nil)
				end
				maybeYield()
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
		Breath = true,
		Gust = true,
		Barrage = true,
		Rain = true,
		Smash = true,
		Swarm = true,
		Drain = true,
		SbFx = true,
		Swing = true,
		Thrust = true,
		Stab = true,
		Bash = true,
		Crush = true,
		Beam = true,
		Blast = true,
		Burst = true,
		Explosion = true,
		Explode = true,
		Wave = true,
		Shockwave = true,
		Projectile = true,
		Damage = true,
		Hitbox = true,
		HitBox = true,
		Attack = true,
		Grab = true,
		Toss = true,
		Detonate = true,
	}
	-- Secondary VFX/windup markers that accompany real strike markers (must not trigger early blocks)
	PE.SECONDARY_VFX_MARKERS = {
		Roar = true,
		Claw = true,
		Slash = true,
	}
	PE.SBFX_STRIKE_VALUES = {
		Beat1 = true,
		Beat2 = true,
		Beat3 = true,
		Island = true,
		Stomp = true,
		Clamp = true,
		CraneSlam = true,
		TossGrab = true,
		TossRelease = true,
		ReapStart = true,
		Roar = true,
	}
	-- Utility/locomotion/summon animations under Assets.Animations.Mobs that deal no direct clip hit
	PE.NON_STRIKE_IDS = {
		["87627014876711"] = true, -- Dragon Fly
		["134746320276788"] = true, -- Dragon Soar
		["135595181485511"] = true, -- Boss Goblin Whistle
		["106783090749666"] = true, -- Boss Goblin Leap
		["114032183976919"] = true, -- Greyhowl Drag
		["122363048987759"] = true, -- Greyhowl Skill3 (Summon)
		["125685245860390"] = true, -- Calf Skill2 (Buff Aura)
		["124125261066892"] = true, -- Centipede Skill1 (Burrow Start)
		["136441675346673"] = true, -- Centipede Skill1Loop (Underground)
		["120026948245267"] = true, -- Centipede Boss Skill2 (Underground Steps)
		["119411433586025"] = true, -- Golem Clash (PowerClash hold)
		["88107468533307"] = true, -- Shellbreaker SpinStart (Windup into SpinLoop)
		["72676892815046"] = true, -- Skeleton King Call of the Dead (Ground AoEs arrive via MobFxQ)
	}
	PE.TELEGRAPH_MARKERS = { Telegraph = true }
	-- Verified complete mob & boss animation timing and hitbox database (121 attack anim IDs across all 37 mob/boss species).
	-- Derived from live ReplicatedStorage KeyframeSequence markers, PowerClashData, MobFx, MobFxShellbreaker, and BossSkillCue.
	-- scaleMode: "tele" = scale by effectiveTeleScale (SizeScale * MutantBear 0.65); "melee" = max(range*scale + 3.5, 8.5); "world" = unscaled world studs.
	PE.MOB_ANIM_DB = {
		-- === BOSSES (13 bosses, 100% covered) ===
		-- Deer (Stag King) [markerless; verified live vs Deer_115]
		["90210047418922"] = { -- Deer Stomp (live RoyalStomp @1.09-1.10s, HerdCall @1.65s)
			{ at = 1.09, castKey = "RoyalStomp", marker = "RoyalStomp", actionType = "Dodge", forceDodge = true, scaleMode = "world", geo = { shape = "circle", range = 17, offset = 0 } },
			{ at = 1.65, castKey = "HerdCall", marker = "HerdCall", actionType = "Dodge", forceDodge = true, scaleMode = "world", geo = { shape = "circle", range = 17, offset = 0 } },
			{ at = 1.09, marker = "Stomp", actionType = "Dodge", forceDodge = true, scaleMode = "world", geo = { shape = "circle", range = 17, offset = 0 } },
		},
		["105560929899188"] = { -- Deer Stampede / AntlerCharge (len 3.52s; live 3-hit @0.71, 1.49, 2.31s)
			{ at = 0.71, marker = "Stampede1", actionType = "Dodge", forceDodge = true, multiHit = true, hitIndex = 1, hitTotal = 3, scaleMode = "world", geo = { shape = "lane", range = 34, width = 12, offset = -2 } },
			{ at = 1.49, marker = "Stampede2", actionType = "Dodge", forceDodge = true, multiHit = true, hitIndex = 2, hitTotal = 3, scaleMode = "world", geo = { shape = "lane", range = 34, width = 12, offset = -2 } },
			{ at = 2.31, marker = "Stampede3", actionType = "Dodge", forceDodge = true, multiHit = true, hitIndex = 3, hitTotal = 3, scaleMode = "world", geo = { shape = "lane", range = 34, width = 12, offset = -2 } },
		},
		["91319999919787"] = { -- Deer HeadButt (len 1.97s; live impact @0.83s)
			{ at = 0.83, marker = "HeadButt", scaleMode = "world", geo = { shape = "cone", range = 16, angle = 135, offset = 0 } },
		},
		-- Skeleton King [markerless]
		["110477559227153"] = { -- Skeleton King Hollow Cleave (PowerClashData T=0.35s)
			{ at = 0.35, marker = "HollowCleave", scaleMode = "world", geo = { shape = "cone", range = 18, angle = 150, offset = 0 } },
		},
		["82587152227552"] = { -- Skeleton King Skeleton Stomp (len 1.417s; live MobFxQ overrides when present)
			{ at = 0.70, marker = "SkeletonStomp", actionType = "Dodge", forceDodge = true, scaleMode = "world", geo = { shape = "circle", range = 18, offset = 0 } },
		},
		-- Golem (Wandering Colossus) [markerless + ClashMace]
		["100612050613050"] = { -- Golem Slam (len 2.117s; live MobFxQ overrides when present)
			{ at = 1.05, marker = "GolemSlam", actionType = "Dodge", forceDodge = true, scaleMode = "world", geo = { shape = "circle", range = 20, offset = 0 } },
		},
		["97454153625568"] = { -- Golem Stomp / QuakeStomp (len 1.633s; live MobFxQ overrides when present)
			{ at = 0.82, marker = "QuakeStomp", actionType = "Dodge", forceDodge = true, scaleMode = "world", geo = { shape = "circle", range = 22, offset = 0 } },
		},
		["77994452945148"] = { -- Golem ClashMace (Impact @0.433s, Smash @0.733s)
			{ at = 0.433, marker = "Impact", scaleMode = "world", geo = { shape = "cone", range = 18, angle = 140, offset = 0 } },
			{ at = 0.733, marker = "Smash", scaleMode = "world", geo = { shape = "circle", range = 18, offset = 0 } },
		},
		-- Mossback [markerless]
		["77246174981407"] = { -- Mossback Slam (PowerClashData T=0.60s)
			{ at = 0.60, marker = "Slam", scaleMode = "world", geo = { shape = "circle", range = 16, offset = 0 } },
		},
		["80025788295372"] = { -- Mossback Pounce (BossSkillCue; live MobFxQ overrides when present)
			{ at = 0.95, marker = "Pounce", actionType = "Dodge", forceDodge = true, scaleMode = "world", geo = { shape = "circle", range = 16, offset = 4 } },
		},
		["123198443413286"] = { -- Mossback Volley (len 3.125s)
			{ at = 1.15, marker = "Volley", scaleMode = "world", geo = { shape = "cone", range = 26, angle = 95, offset = 0 } },
		},
		-- Snake (Hydra) [markerless]
		["129042604908088"] = { -- Snake Venom Bite (PowerClashData T=2.72s)
			{ at = 2.72, marker = "VenomBite", scaleMode = "world", geo = { shape = "cone", range = 18, angle = 125, offset = 0 } },
		},
		["134275242962979"] = { -- Snake Poison Blast (len 2.458s)
			{ at = 1.15, marker = "PoisonBlast", scaleMode = "world", geo = { shape = "cone", range = 28, angle = 75, offset = 0 } },
		},
		-- Boss Goblin (Goblin Warlord)
		["113219423965400"] = { -- Boss Goblin Attack (Punch @0.167s, PunchB @0.433s)
			{ at = 0.167, marker = "Punch", scaleMode = "world", geo = { shape = "cone", range = 11, angle = 135, offset = 0 } },
			{ at = 0.433, marker = "PunchB", scaleMode = "world", geo = { shape = "cone", range = 11, angle = 135, offset = 0 } },
		},
		["101030945788877"] = { -- Boss Goblin Skill1 (Shatter @0.433s; MobFx shockwave travel 44st)
			{ at = 0.433, marker = "Shatter", scaleMode = "world", geo = { shape = "lane", range = 44, width = 10, offset = 0 } },
		},
		["95379492965760"] = { -- Boss Goblin Skill2 (Barrage @0.233s)
			{ at = 0.233, marker = "Barrage", scaleMode = "world", geo = { shape = "cone", range = 14, angle = 135, offset = 0 } },
		},
		["71623948186150"] = { -- Boss Goblin Skill3 (Uppercut @0.867s)
			{ at = 0.867, marker = "Uppercut", scaleMode = "world", geo = { shape = "cone", range = 14, angle = 135, offset = 0 } },
		},
		["134211970169768"] = { -- Boss Goblin Skill4 (Slam @0.767s)
			{ at = 0.767, marker = "Slam", scaleMode = "world", geo = { shape = "circle", range = 16, offset = 0 } },
		},
		["135551453452496"] = { -- Boss Goblin RideSlash (AxeSlash @0.50s)
			{ at = 0.50, marker = "AxeSlash", scaleMode = "world", geo = { shape = "cone", range = 14, angle = 150, offset = 0 } },
		},
		-- Bloodmother
		["105474738555503"] = { -- Bloodmother Attack (Hit @0.433s)
			{ at = 0.433, marker = "Hit", scaleMode = "melee", geo = { shape = "cone", range = 5, angle = 145, offset = 0 } },
		},
		["135679345335514"] = { -- Bloodmother Skill1 (Telegraph circle|7|1.6|14 + Throw @0.967s -> lands @1.60s)
			{ at = 1.60, marker = "LobImpact", scaleMode = "tele", geo = { shape = "circle", range = 7, offset = 14 } },
		},
		["108599132769211"] = { -- Bloodmother Skill2 (Leap circle|9|1.2|16, Charge 0.8..1.167, Slam @1.20s)
			{ at = 1.20, marker = "Slam", scaleMode = "tele", chargeStart = 0.80, chargeEnd = 1.167, geo = { shape = "circle", range = 9, offset = 16 } },
		},
		["71912847079562"] = { -- Bloodmother Skill3 (Telegraph circle|16|0.78|0, Sweep @0.767s)
			{ at = 0.767, marker = "Sweep", scaleMode = "tele", geo = { shape = "circle", range = 16, offset = 0 } },
		},
		["130658924480945"] = { -- Bloodmother Purge (AoE burst @2.633s)
			{ at = 2.633, marker = "Purge", actionType = "Dodge", forceDodge = true, scaleMode = "world", geo = { shape = "circle", range = 22, offset = 0 } },
		},
		-- Greyhowl
		["118421457140413"] = { -- Greyhowl Attack (Hit @0.467s)
			{ at = 0.467, marker = "Hit", scaleMode = "melee", geo = { shape = "cone", range = 8, angle = 145, offset = 0 } },
		},
		["70886140505155"] = { -- Greyhowl Skill1 (Lane 16x8, Charge 0.967..1.30, Hits @1.367/1.80/2.133s)
			{ at = 1.367, marker = "Hit", scaleMode = "tele", geo = { shape = "lane", range = 16, width = 8, offset = -3 } },
			{ at = 1.80, marker = "Hit", scaleMode = "melee", geo = { shape = "cone", range = 8, angle = 145, offset = 0 } },
			{ at = 2.133, marker = "Hit", scaleMode = "melee", geo = { shape = "cone", range = 8, angle = 145, offset = 0 } },
		},
		["89187701089272"] = { -- Greyhowl Skill2 (3-hit claw flurry @0.333/0.667/1.067s; skips Roar @0.867s)
			{ at = 0.333, marker = "Hit", scaleMode = "melee", geo = { shape = "cone", range = 7, angle = 145, offset = 0 } },
			{ at = 0.667, marker = "Hit", scaleMode = "melee", geo = { shape = "cone", range = 7, angle = 145, offset = 0 } },
			{ at = 1.067, marker = "Hit", scaleMode = "melee", geo = { shape = "cone", range = 9, angle = 145, offset = 0 } },
		},
		-- Centipede Boss (Great Centipede)
		["112153252887272"] = { -- Centipede Boss Attack (Hit @0.542s)
			{ at = 0.542, marker = "Hit", scaleMode = "melee", geo = { shape = "cone", range = 7, angle = 145, offset = 0 } },
		},
		["72266941540619"] = { -- Centipede Boss Skill1 (Telegraph circle|7|0.92|15, Hit @0.917s; skips Roar @0.417s)
			{ at = 0.917, marker = "Slam", scaleMode = "tele", geo = { shape = "circle", range = 7, offset = 15 } },
		},
		["103866035902223"] = { -- Centipede Boss Skill1Hit (Slam/Hit @1.375s; skips Roar @0.50s)
			{ at = 1.375, marker = "Slam", scaleMode = "tele", geo = { shape = "circle", range = 9, offset = 0 } },
		},
		-- Werebear (World Boss)
		["70969757307353"] = { -- Werebear Attack (Double swipe @0.367s, @0.733s)
			{ at = 0.367, marker = "Hit", scaleMode = "melee", geo = { shape = "cone", range = 6, angle = 145, offset = 0 } },
			{ at = 0.733, marker = "Hit", scaleMode = "melee", geo = { shape = "cone", range = 6, angle = 145, offset = 0 } },
		},
		["76259334540941"] = { -- Werebear Skill1 (Telegraph cone|18|60|0.8, Hit @0.80s; skips Roar/Slash)
			{ at = 0.80, marker = "Hit", scaleMode = "tele", geo = { shape = "cone", range = 18, angle = 60, offset = 0 } },
		},
		["131875046813361"] = { -- Werebear Skill2 (Lane 32x9, Charge 0.533..1.30, Hit @1.333s)
			{ at = 1.333, marker = "Hit", scaleMode = "tele", geo = { shape = "lane", range = 32, width = 9, offset = -3 } },
		},
		["113218780339917"] = { -- Werebear Skill3 (Telegraph circle|13|0.95|15, Slam @0.967s; skips Roar)
			{ at = 0.967, marker = "Slam", scaleMode = "tele", geo = { shape = "circle", range = 13, offset = 15 } },
		},
		["124024801934118"] = { -- Werebear Skill4 (Leap circle|8|0.97|30, Charge 0.633..0.967, Slam @0.967s)
			{ at = 0.967, marker = "Slam", scaleMode = "tele", chargeStart = 0.633, chargeEnd = 0.967, geo = { shape = "circle", range = 8, offset = 30 } },
		},
		-- Dragon (Magma Dragon WB)
		["117623676310001"] = { -- Dragon Attack (Hit @0.50s)
			{ at = 0.50, marker = "Hit", scaleMode = "melee", geo = { shape = "cone", range = 7, angle = 145, offset = 0 } },
		},
		["86796798350359"] = { -- Dragon Skill1 (Tail Sweep 22|6 @0.80s)
			{ at = 0.80, marker = "Sweep", scaleMode = "tele", geo = { shape = "circle", range = 22, offset = 0 } },
		},
		["107835859804099"] = { -- Dragon Skill2 (Telegraph cone|26|80|0.8, Breath @0.80s)
			{ at = 0.80, marker = "Breath", scaleMode = "tele", geo = { shape = "cone", range = 26, angle = 80, offset = 0 } },
		},
		["124425250342365"] = { -- Dragon Skill3 (Slam @1.00s; skips Roar @0.40s)
			{ at = 1.00, marker = "Slam", scaleMode = "tele", geo = { shape = "circle", range = 14, offset = 0 } },
		},
		["117590633290604"] = { -- Dragon Skill4 (Wing Gust @0.367s; skips Roar @0.10s)
			{ at = 0.367, marker = "Gust", scaleMode = "tele", geo = { shape = "circle", range = 26, offset = 0 } },
		},
		["95108697542769"] = { -- Dragon Land (Slam @0.233s)
			{ at = 0.233, marker = "Slam", scaleMode = "tele", geo = { shape = "circle", range = 16, offset = 0 } },
		},
		["108719166311410"] = { -- Dragon FlyBreath [markerless]
			{ at = 0.85, marker = "FlyBreath", actionType = "Dodge", forceDodge = true, scaleMode = "world", geo = { shape = "cone", range = 34, angle = 85, offset = 0 } },
		},
		["92477200347676"] = { -- Dragon FlySpit [markerless]
			{ at = 0.65, marker = "FlySpit", scaleMode = "world", geo = { shape = "lane", range = 36, width = 9, offset = 0 } },
		},
		["99772788304967"] = { -- Dragon Dive [markerless]
			{ at = 0.45, marker = "Dive", actionType = "Dodge", forceDodge = true, scaleMode = "world", geo = { shape = "circle", range = 22, offset = 0 } },
		},
		-- Shellbreaker (SbFx boss)
		["108829827125512"] = { -- Shellbreaker Attack (ReapStart @0.533s)
			{ at = 0.533, marker = "ReapStart", scaleMode = "world", geo = { shape = "cone", range = 22, angle = 155, offset = 0 } },
		},
		["136588789593841"] = { -- Shellbreaker Skill1 (3-beat slam @0.967 / 2.00 / 3.367s)
			{ at = 0.967, marker = "Beat1", scaleMode = "world", geo = { shape = "circle", range = 22, offset = 6 } },
			{ at = 2.00, marker = "Beat2", scaleMode = "world", geo = { shape = "circle", range = 22, offset = 6 } },
			{ at = 3.367, marker = "Beat3", actionType = "Dodge", forceDodge = true, scaleMode = "world", geo = { shape = "circle", range = 26, offset = 6 } },
		},
		["95941715333466"] = { -- Shellbreaker Skill2 (TossGrab @0.80s, TossRelease @1.533s)
			{ at = 0.80, marker = "TossGrab", actionType = "Dodge", forceDodge = true, scaleMode = "world", geo = { shape = "cone", range = 20, angle = 120, offset = 0 } },
			{ at = 1.533, marker = "TossRelease", scaleMode = "world", geo = { shape = "lane", range = 30, width = 10, offset = 0 } },
		},
		["90216269578111"] = { -- Shellbreaker Skill3 (Clamp @0.867s, CraneSlam @3.733s)
			{ at = 0.867, marker = "Clamp", actionType = "Dodge", forceDodge = true, scaleMode = "world", geo = { shape = "cone", range = 20, angle = 120, offset = 0 } },
			{ at = 3.733, marker = "CraneSlam", actionType = "Dodge", forceDodge = true, scaleMode = "world", geo = { shape = "circle", range = 24, offset = 6 } },
		},
		["139406403881505"] = { -- Shellbreaker Skill4 (Island @1.733s)
			{ at = 1.733, marker = "Island", actionType = "Dodge", forceDodge = true, scaleMode = "world", geo = { shape = "circle", range = 30, offset = 6 } },
		},
		["132505605595982"] = { -- Shellbreaker Skill6 (Stomp @0.633s)
			{ at = 0.633, marker = "Stomp", actionType = "Dodge", forceDodge = true, scaleMode = "world", geo = { shape = "circle", range = 20, offset = 0 } },
		},
		["93943471407593"] = { -- Shellbreaker Roar (@0.60s)
			{ at = 0.60, marker = "Roar", actionType = "Dodge", forceDodge = true, scaleMode = "world", geo = { shape = "circle", range = 24, offset = 10 } },
		},
		["101678996601362"] = { -- Shellbreaker SpinLoop (0.6s loop)
			{ at = 0.30, marker = "SpinLoop", actionType = "Dodge", forceDodge = true, scaleMode = "world", geo = { shape = "circle", range = 24, offset = 0 } },
		},
		-- === NORMAL & ELITE MOBS (24 mob species, 100% covered) ===
		-- Bear & Mutant Bear (shared IDs; MutantBear uses teleScale 0.65 automatically)
		["113599047350415"] = { -- Bear / Mutant Bear Attack (Hit @0.50s; skips Claw @0.467s)
			{ at = 0.50, marker = "Hit", scaleMode = "melee", geo = { shape = "cone", range = 9, angle = 145, offset = 0 } },
		},
		["110037913485763"] = { -- Bear / Mutant Bear Skill1 (Telegraph circle|18|1.42|16, Slam @1.433s; skips Roar @0.967s)
			{ at = 1.433, marker = "Slam", scaleMode = "tele", geo = { shape = "circle", range = 18, offset = 16 } },
		},
		["123542839552303"] = { -- Bear / Mutant Bear Skill2 (3-hit combo @0.767 / 1.167 / 1.60s; skips Claw VFX)
			{ at = 0.767, marker = "Hit", scaleMode = "melee", geo = { shape = "cone", range = 8, angle = 145, offset = 0 } },
			{ at = 1.167, marker = "Hit", scaleMode = "melee", geo = { shape = "cone", range = 8, angle = 145, offset = 0 } },
			{ at = 1.60, marker = "Hit", scaleMode = "melee", geo = { shape = "cone", range = 9, angle = 145, offset = 0 } },
		},
		-- Bee
		["121034494375594"] = { -- Bee Attack (Hit @0.40s)
			{ at = 0.40, marker = "Hit", scaleMode = "melee", geo = { shape = "cone", range = 4, angle = 145, offset = 0 } },
		},
		-- Boar
		["70422275258565"] = { -- Boar Attack (Hit @0.433s)
			{ at = 0.433, marker = "Hit", scaleMode = "melee", geo = { shape = "cone", range = 6, angle = 145, offset = 0 } },
		},
		["102516653215241"] = { -- Boar Skill1 (Telegraph cone|16|50|1.15, Spray @1.167s)
			{ at = 1.167, marker = "Spray", scaleMode = "tele", geo = { shape = "cone", range = 16, angle = 50, offset = 0 } },
		},
		["137920219657864"] = { -- Boar Skill2 (Lane 30x7, Charge 1.0..2.1, Hits @1.433/1.733s; skips Roar @0.20s)
			{ at = 1.433, marker = "Hit", scaleMode = "tele", geo = { shape = "lane", range = 30, width = 7, offset = -3 } },
			{ at = 1.733, marker = "Hit", scaleMode = "tele", geo = { shape = "lane", range = 30, width = 7, offset = -3 } },
		},
		-- Bog Toad
		["101804672731334"] = { -- Bog Toad Attack (Hit @0.367s)
			{ at = 0.367, marker = "Hit", scaleMode = "melee", geo = { shape = "cone", range = 5, angle = 145, offset = 0 } },
		},
		["132809804273988"] = { -- Bog Toad Skill1 (Leap circle|9|1.0|12, Charge 0.633..1.0, Slam @1.00s)
			{ at = 1.00, marker = "Slam", scaleMode = "tele", chargeStart = 0.633, chargeEnd = 1.00, geo = { shape = "circle", range = 9, offset = 12 } },
		},
		["102445148850676"] = { -- Bog Toad Skill2 (Lob circle|6|1.25|20 -> lands @1.25s)
			{ at = 1.25, marker = "LobImpact", scaleMode = "tele", geo = { shape = "circle", range = 6, offset = 20 } },
		},
		-- Buffalo
		["74837382265228"] = { -- Buffalo Attack (Hit @0.567s)
			{ at = 0.567, marker = "Hit", scaleMode = "melee", geo = { shape = "cone", range = 7, angle = 145, offset = 0 } },
		},
		["100377642481918"] = { -- Buffalo Skill1 (Lane 34x9, Charge 1.333..2.633, Hit @2.733s)
			{ at = 2.733, marker = "Hit", scaleMode = "tele", geo = { shape = "lane", range = 34, width = 9, offset = -3 } },
		},
		["102904280844194"] = { -- Buffalo Skill2 (Telegraph circle|17|1.3, Slam @1.30s; skips Roar @0.80s)
			{ at = 1.30, marker = "Slam", scaleMode = "tele", geo = { shape = "circle", range = 17, offset = 0 } },
		},
		-- Calf
		["94625042775817"] = { -- Calf Attack (Hit @0.40s)
			{ at = 0.40, marker = "Hit", scaleMode = "melee", geo = { shape = "cone", range = 3, angle = 145, offset = 0 } },
		},
		["95835281157431"] = { -- Calf Skill1 (Back-kick circle|4|0.52|-4, Hit @0.533s)
			{ at = 0.533, marker = "Hit", scaleMode = "tele", geo = { shape = "circle", range = 4, offset = -4 } },
		},
		-- Centipede
		["78254248577637"] = { -- Centipede Attack (Hit @0.625s)
			{ at = 0.625, marker = "Hit", scaleMode = "melee", geo = { shape = "cone", range = 5, angle = 145, offset = 0 } },
		},
		["89546046943250"] = { -- Centipede Skill1End (Emerge Slam @0.042s)
			{ at = 0.042, marker = "Slam", scaleMode = "tele", geo = { shape = "circle", range = 6, offset = 0 } },
		},
		["136937153947537"] = { -- Centipede Skill2 (Cone 13/45°, 2x Spray @0.733s & @0.967s)
			{ at = 0.733, marker = "Spray", scaleMode = "tele", geo = { shape = "cone", range = 13, angle = 45, offset = 0 } },
			{ at = 0.967, marker = "Spray", scaleMode = "tele", geo = { shape = "cone", range = 13, angle = 45, offset = 0 } },
		},
		-- Elite Spider
		["138601623297343"] = { -- Elite Spider Attack (Hit @0.50s)
			{ at = 0.50, marker = "Hit", scaleMode = "melee", geo = { shape = "cone", range = 6, angle = 145, offset = 0 } },
		},
		["139839542791039"] = { -- Elite Spider Skill1 (Telegraph circle|9|1.22|9, Hit/Slam @1.20s; skips Roar @0.50s)
			{ at = 1.20, marker = "Slam", scaleMode = "tele", geo = { shape = "circle", range = 9, offset = 9 } },
		},
		["118389911808924"] = { -- Elite Spider Skill2 (Cone 15/60°, 2x Spray @0.733s & @1.10s)
			{ at = 0.733, marker = "Spray", scaleMode = "tele", geo = { shape = "cone", range = 15, angle = 60, offset = 0 } },
			{ at = 1.10, marker = "Spray", scaleMode = "tele", geo = { shape = "cone", range = 15, angle = 60, offset = 0 } },
		},
		-- Goblin Archer
		["108871865385818"] = { -- Goblin Archer Attack (Arrow Throw @0.633s)
			{ at = 0.633, marker = "Throw", scaleMode = "tele", projSpeed = 95, geo = { shape = "lane", range = 30, width = 5, offset = 0 } },
		},
		["133948493104785"] = { -- Goblin Archer Skill1 (Arrow Rain circle|9|1.75|20 -> lands @1.75s; skips sky arrowup)
			{ at = 1.75, marker = "Rain", scaleMode = "tele", geo = { shape = "circle", range = 9, offset = 20 } },
		},
		["124036390354572"] = { -- Goblin Archer Skill2 (Backstep Arrow Throw @0.867s)
			{ at = 0.867, marker = "Throw", scaleMode = "tele", projSpeed = 95, geo = { shape = "lane", range = 30, width = 5, offset = 0 } },
		},
		-- Goblin Brute
		["72325547397918"] = { -- Goblin Brute Attack (Hit @0.60s; skips Roar @0.433s)
			{ at = 0.60, marker = "Hit", scaleMode = "melee", geo = { shape = "cone", range = 7, angle = 145, offset = 0 } },
		},
		["112185223877306"] = { -- Goblin Brute Skill1 (Telegraph circle|13|0.95|19, Slam @0.967s; skips Roar @0.50s)
			{ at = 0.967, marker = "Slam", scaleMode = "tele", geo = { shape = "circle", range = 13, offset = 19 } },
		},
		["70983375256412"] = { -- Goblin Brute Skill2 (Lane 30x7, Charge 0.6..1.367, Hit @1.333s)
			{ at = 1.333, marker = "Hit", scaleMode = "tele", geo = { shape = "lane", range = 30, width = 7, offset = -3 } },
		},
		-- Goblin Mage
		["134235557204707"] = { -- Goblin Mage Attack (Bolt Throw @0.367s)
			{ at = 0.367, marker = "Throw", scaleMode = "tele", projSpeed = 90, geo = { shape = "lane", range = 22, width = 5, offset = 0 } },
		},
		["131156832382631"] = { -- Goblin Mage Skill1 (Telegraph @0.30s circle|7|1.35|24 -> lands @1.65s)
			{ at = 1.65, marker = "LobImpact", scaleMode = "tele", geo = { shape = "circle", range = 7, offset = 24 } },
		},
		["128533725245606"] = { -- Goblin Mage Skill2 (Telegraph @0.467s circle|12|1.0|0, Slam @1.467s)
			{ at = 1.467, marker = "Slam", scaleMode = "tele", geo = { shape = "circle", range = 12, offset = 0 } },
		},
		-- Goblin Warrior
		["84891202011428"] = { -- Goblin Warrior Attack (2-hit slash @0.367s & @0.667s; skips Slash VFX)
			{ at = 0.367, marker = "Hit", scaleMode = "melee", geo = { shape = "cone", range = 5, angle = 145, offset = 0 } },
			{ at = 0.667, marker = "Hit", scaleMode = "melee", geo = { shape = "cone", range = 5, angle = 145, offset = 0 } },
		},
		["111459481278415"] = { -- Goblin Warrior Skill1 (Shield Bash Lane 9x5, Hit @0.567s)
			{ at = 0.567, marker = "Hit", scaleMode = "tele", geo = { shape = "lane", range = 9, width = 5, offset = -2 } },
		},
		["113650670883823"] = { -- Goblin Warrior Skill2 (Leap circle|7|1.0|10, Charge 0.333..0.933, Slam @1.00s)
			{ at = 1.00, marker = "Slam", scaleMode = "tele", chargeStart = 0.333, chargeEnd = 0.933, geo = { shape = "circle", range = 7, offset = 10 } },
		},
		-- King Kong [markerless]
		["74754600515578"] = { -- King Kong Slam (PowerClashData T=0.912s)
			{ at = 0.912, marker = "Slam", scaleMode = "world", geo = { shape = "circle", range = 16, offset = 0 } },
		},
		["124096689492178"] = { -- King Kong Fist Barrage (len 3.683s, 4-hit barrage)
			{ at = 0.75, marker = "Barrage1", scaleMode = "world", geo = { shape = "cone", range = 14, angle = 135, offset = 0 } },
			{ at = 1.35, marker = "Barrage2", scaleMode = "world", geo = { shape = "cone", range = 14, angle = 135, offset = 0 } },
			{ at = 1.95, marker = "Barrage3", scaleMode = "world", geo = { shape = "cone", range = 14, angle = 135, offset = 0 } },
			{ at = 2.55, marker = "Barrage4", scaleMode = "world", geo = { shape = "cone", range = 14, angle = 135, offset = 0 } },
		},
		["107410709554950"] = { -- King Kong Beast Roar (len 2.867s)
			{ at = 0.95, marker = "BeastRoar", actionType = "Dodge", forceDodge = true, scaleMode = "world", geo = { shape = "circle", range = 20, offset = 0 } },
		},
		-- Lake Lurker
		["137794796261035"] = { -- Lake Lurker Attack (Hit @0.467s)
			{ at = 0.467, marker = "Hit", scaleMode = "melee", geo = { shape = "cone", range = 6, angle = 145, offset = 0 } },
		},
		["104486785206466"] = { -- Lake Lurker Skill1 (Double Tail Sweep circle|18 @0.533s & @1.10s)
			{ at = 0.533, marker = "Sweep", scaleMode = "tele", geo = { shape = "circle", range = 18, offset = 0 } },
			{ at = 1.10, marker = "Sweep", scaleMode = "tele", geo = { shape = "circle", range = 18, offset = 0 } },
		},
		["125300199095121"] = { -- Lake Lurker Skill2 (Cone 24/70°, Spray @0.933s; skips Roar @0.90s)
			{ at = 0.933, marker = "Spray", scaleMode = "tele", geo = { shape = "cone", range = 24, angle = 70, offset = 0 } },
		},
		-- Lizard
		["91372284417197"] = { -- Lizard Attack (Hit @0.667s; skips Claw)
			{ at = 0.667, marker = "Hit", scaleMode = "melee", geo = { shape = "cone", range = 8, angle = 145, offset = 0 } },
		},
		["72783850804882"] = { -- Lizard Skill1 (Tail Sweep circle|22 @0.733s)
			{ at = 0.733, marker = "Sweep", scaleMode = "tele", geo = { shape = "circle", range = 22, offset = 0 } },
		},
		["86740741409517"] = { -- Lizard Skill2 (Telegraph circle|12|1.42|11, Hit/Slam @1.367s; skips Roar @0.40s)
			{ at = 1.367, marker = "Slam", scaleMode = "tele", geo = { shape = "circle", range = 12, offset = 11 } },
		},
		-- Mantis [markerless]
		["117848331014621"] = { -- Mantis Cleave (PowerClashData T=0.70s)
			{ at = 0.70, marker = "Cleave", scaleMode = "world", geo = { shape = "cone", range = 11, angle = 140, offset = 0 } },
		},
		["113352632970419"] = { -- Mantis Slash (len 1.667s, 2-hit)
			{ at = 0.65, marker = "Slash1", scaleMode = "world", geo = { shape = "cone", range = 11, angle = 135, offset = 0 } },
			{ at = 1.10, marker = "Slash2", scaleMode = "world", geo = { shape = "cone", range = 11, angle = 135, offset = 0 } },
		},
		["127076648765416"] = { -- Mantis Dash (len 0.95s)
			{ at = 0.45, marker = "Dash", scaleMode = "world", geo = { shape = "lane", range = 16, width = 6, offset = -2 } },
		},
		-- Marsh Croc
		["83633351327571"] = { -- Marsh Croc Attack (Hit @0.467s)
			{ at = 0.467, marker = "Hit", scaleMode = "melee", geo = { shape = "cone", range = 5, angle = 145, offset = 0 } },
		},
		["80449570612083"] = { -- Marsh Croc Skill1 (Tail Sweep circle|20 @0.733s)
			{ at = 0.733, marker = "Sweep", scaleMode = "tele", geo = { shape = "circle", range = 20, offset = 0 } },
		},
		["96502555918403"] = { -- Marsh Croc Skill2 (Lane 26x6, Charge 0.6..1.067, Hit @1.033s)
			{ at = 1.033, marker = "Hit", scaleMode = "tele", geo = { shape = "lane", range = 26, width = 6, offset = -3 } },
		},
		-- Mosquito
		["85447568220618"] = { -- Mosquito Attack (Hit @0.433s)
			{ at = 0.433, marker = "Hit", scaleMode = "melee", geo = { shape = "cone", range = 5, angle = 145, offset = 0 } },
		},
		["129930549395098"] = { -- Mosquito Skill1 (Drain Hit @0.367s)
			{ at = 0.367, marker = "Hit", scaleMode = "melee", geo = { shape = "cone", range = 4, angle = 145, offset = 0 } },
		},
		["126235438545124"] = { -- Mosquito Skill2 (Swarm circle|9|1.22|6, Hit @1.233s)
			{ at = 1.233, marker = "Swarm", scaleMode = "tele", geo = { shape = "circle", range = 9, offset = 6 } },
		},
		-- Raccoon
		["117563391750667"] = { -- Raccoon Attack (3-hit flurry @0.233 / 0.333 / 0.50s; skips Claw VFX)
			{ at = 0.233, marker = "Hit", scaleMode = "melee", geo = { shape = "cone", range = 3, angle = 145, offset = 0 } },
			{ at = 0.333, marker = "Hit", scaleMode = "melee", geo = { shape = "cone", range = 3, angle = 145, offset = 0 } },
			{ at = 0.50, marker = "Hit", scaleMode = "melee", geo = { shape = "cone", range = 3, angle = 145, offset = 0 } },
		},
		["140547260507641"] = { -- Raccoon Skill1 (Snatch & Dash Hit @0.367s)
			{ at = 0.367, marker = "Hit", scaleMode = "melee", geo = { shape = "cone", range = 3, angle = 145, offset = 0 } },
		},
		["83148668482075"] = { -- Raccoon Skill2 (Trash Lob circle|5|1.25|18 -> lands @1.25s)
			{ at = 1.25, marker = "LobImpact", scaleMode = "tele", geo = { shape = "circle", range = 5, offset = 18 } },
		},
		-- Scorpion [markerless]
		["100205367322403"] = { -- Scorpion Focus Strike (PowerClashData T=0.80s)
			{ at = 0.80, marker = "FocusStrike", scaleMode = "world", geo = { shape = "cone", range = 11, angle = 120, offset = 0 } },
		},
		["95385483185868"] = { -- Scorpion Intense Jab Hit (len 1.75s, 2-hit)
			{ at = 0.65, marker = "Jab1", scaleMode = "world", geo = { shape = "cone", range = 11, angle = 110, offset = 0 } },
			{ at = 1.15, marker = "Jab2", scaleMode = "world", geo = { shape = "cone", range = 11, angle = 110, offset = 0 } },
		},
		["78184189250204"] = { -- Scorpion Intense Jab Miss (len 1.333s)
			{ at = 0.55, marker = "Jab", scaleMode = "world", geo = { shape = "cone", range = 10, angle = 100, offset = 0 } },
		},
		-- Slime
		["87098378973395"] = { -- Slime Attack (Hit @0.60s)
			{ at = 0.60, marker = "Hit", scaleMode = "melee", geo = { shape = "cone", range = 4, angle = 145, offset = 0 } },
		},
		["93230508419957"] = { -- Slime Skill1 (Acid Spray cone|14|40 @0.733s)
			{ at = 0.733, marker = "Spray", scaleMode = "tele", geo = { shape = "cone", range = 14, angle = 40, offset = 0 } },
		},
		["75318175228497"] = { -- Slime Skill2 (Acid Slam circle|10 @1.333s)
			{ at = 1.333, marker = "Slam", scaleMode = "tele", geo = { shape = "circle", range = 10, offset = 0 } },
		},
		-- Spider
		["132613305209133"] = { -- Spider Attack (Hit @0.467s)
			{ at = 0.467, marker = "Hit", scaleMode = "melee", geo = { shape = "cone", range = 5, angle = 145, offset = 0 } },
		},
		["95232390846600"] = { -- Spider Skill1 (Web Spit lane|16|4 @0.567s)
			{ at = 0.567, marker = "Throw", scaleMode = "tele", projSpeed = 85, geo = { shape = "lane", range = 16, width = 4, offset = 0 } },
		},
		["117071773092017"] = { -- Spider Skill2 (Leap circle|5|0.95|8, Charge 0.533..0.933, Hit @0.967s)
			{ at = 0.967, marker = "Hit", scaleMode = "tele", chargeStart = 0.533, chargeEnd = 0.933, geo = { shape = "circle", range = 5, offset = 8 } },
		},
		-- Tiger
		["74894141762070"] = { -- Tiger Attack (Hit @0.40s; skips Claw @0.367s)
			{ at = 0.40, marker = "Hit", scaleMode = "melee", geo = { shape = "cone", range = 7, angle = 145, offset = 0 } },
		},
		["131404942428631"] = { -- Tiger Skill1 (Pounce Lane 14x7, Charge 1.133..1.50, Hit @1.60s)
			{ at = 1.60, marker = "Hit", scaleMode = "tele", geo = { shape = "lane", range = 14, width = 7, offset = -3 } },
		},
		["137912617860799"] = { -- Tiger Skill2 (3-hit claw combo @0.867 / 1.167 / 1.467s; skips Roar/Claw)
			{ at = 0.867, marker = "Hit", scaleMode = "melee", geo = { shape = "cone", range = 7, angle = 145, offset = 0 } },
			{ at = 1.167, marker = "Hit", scaleMode = "melee", geo = { shape = "cone", range = 7, angle = 145, offset = 0 } },
			{ at = 1.467, marker = "Hit", scaleMode = "melee", geo = { shape = "cone", range = 7, angle = 145, offset = 0 } },
		},
		-- Wolf
		["109110812735246"] = { -- Wolf Attack (Hit @0.40s; skips Claw @0.367s)
			{ at = 0.40, marker = "Hit", scaleMode = "melee", geo = { shape = "cone", range = 6, angle = 145, offset = 0 } },
		},
		["126842089855428"] = { -- Wolf Skill1 (Lunge Lane 14x7, Charge 0.967..1.30, Hit @1.367s)
			{ at = 1.367, marker = "Hit", scaleMode = "tele", geo = { shape = "lane", range = 14, width = 7, offset = -3 } },
		},
		["104780478840604"] = { -- Wolf Skill2 (Double Lunge Lane 26x6, Charge 0.60..1.467, Hits @1.00 / 1.233s)
			{ at = 1.00, marker = "Hit", scaleMode = "tele", geo = { shape = "lane", range = 26, width = 6, offset = -3 } },
			{ at = 1.233, marker = "Hit", scaleMode = "tele", geo = { shape = "lane", range = 26, width = 6, offset = -3 } },
		},
	}
	-- Backwards-compatible alias referencing the unified mob & boss timing database
	PE.BOSS_TIMING_OVERRIDES = PE.MOB_ANIM_DB
	-- Static verified weapon & skill timing tables (populated by verified IDs or promoted from live catalog)
	PE.WEAPON_ANIM_DB = {}
	PE.SKILL_ANIM_DB = {}

	-- Verified weapon & skill name profiles (matched against Assets.Animations.Weapons, Assets.Animations.Skills,
	-- EldforgeAddons.SkillAnimations*, EldforgeAddons.SkillAnims, and runtime track names).
	PE.WEAPON_NAME_PROFILES = {
		["melee.1"] = { atFracs = { 0.36 }, marker = "Slash", geo = { shape = "cone", range = 8.5, angle = 135, offset = 0 } },
		["melee.2"] = { atFracs = { 0.38 }, marker = "Slash", geo = { shape = "cone", range = 8.5, angle = 135, offset = 0 } },
		["melee.3"] = { atFracs = { 0.40 }, marker = "Slash", geo = { shape = "cone", range = 9.0, angle = 140, offset = 0 } },
		["melee.4"] = { atFracs = { 0.44 }, marker = "Slash", geo = { shape = "cone", range = 9.5, angle = 145, offset = 0 } },
		["aerial_attack"] = { atFracs = { 0.46 }, marker = "Slam", geo = { shape = "circle", range = 10, offset = 2 } },
		["critical_attack"] = { atFracs = { 0.50 }, marker = "Critical", actionType = "Dodge", forceDodge = true, breakBlock = true, unblockable = true, geo = { shape = "cone", range = 11, angle = 145, offset = 0 } },
		["cleave.strike"] = { atFracs = { 0.45 }, marker = "Cleave", geo = { shape = "cone", range = 12, angle = 160, offset = 0 } },
		["threefold_slash"] = { atFracs = { 0.24, 0.50, 0.76 }, marker = "Slash", multiHit = true, geo = { shape = "cone", range = 10, angle = 145, offset = 0 } },
		["counter.strike"] = { atFracs = { 0.32 }, marker = "Counter", geo = { shape = "cone", range = 10, angle = 135, offset = 0 } },
		["leap_smash"] = { atFracs = { 0.54 }, marker = "Slam", actionType = "Dodge", forceDodge = true, unblockable = true, geo = { shape = "circle", range = 13, offset = 4 } },
		["tornado"] = { atFracs = { 0.25, 0.50, 0.75 }, marker = "Spin", multiHit = true, geo = { shape = "circle", range = 12, offset = 0 } },
		["fatal_slash"] = { atFracs = { 0.48 }, marker = "Slash", geo = { shape = "cone", range = 13, angle = 150, offset = 0 } },
		["fire"] = { atFracs = { 0.34 }, marker = "Fire", isProjectile = true, projSpeed = 120, geo = { shape = "lane", range = 38, width = 5, offset = 0 } },
		["strongshoot"] = { atFracs = { 0.40 }, marker = "Shoot", isProjectile = true, projSpeed = 130, geo = { shape = "lane", range = 42, width = 5.5, offset = 0 } },
		["rain_of_arrows"] = { atFracs = { 0.58 }, marker = "Rain", isProjectile = true, geo = { shape = "circle", range = 12, offset = 18 } },
		["arrow_barrage"] = { atFracs = { 0.28, 0.54, 0.78 }, marker = "Barrage", multiHit = true, isProjectile = true, projSpeed = 105, geo = { shape = "lane", range = 34, width = 6, offset = 0 } },
		["arrow_burst"] = { atFracs = { 0.32, 0.56 }, marker = "Burst", multiHit = true, isProjectile = true, projSpeed = 110, geo = { shape = "cone", range = 30, angle = 55, offset = 0 } },
		["plasma_beam"] = { atFracs = { 0.42 }, marker = "Beam", actionType = "Dodge", forceDodge = true, unblockable = true, isProjectile = true, geo = { shape = "lane", range = 38, width = 7, offset = 0 } },
	}

	-- Ordered keyword patterns for EldforgeAddons.SkillAnims, SkillAnimations, and unseen mob/boss moves
	PE.SKILL_NAME_PROFILES = {
		{ words = { "barrage", "flurry", "threefold", "rapid", "combo", "gatling", "multi" }, atFracs = { 0.26, 0.52, 0.76 }, marker = "Barrage", multiHit = true, geo = { shape = "cone", range = 11, angle = 140, offset = 0 } },
		{ words = { "tornado", "whirl", "cyclone", "vortex", "spin" }, atFracs = { 0.25, 0.50, 0.75 }, marker = "Spin", multiHit = true, geo = { shape = "circle", range = 13, offset = 0 } },
		{ words = { "grab", "clamp", "choke", "execute", "purge", "unblockable", "critical" }, atFracs = { 0.50 }, marker = "Grab", actionType = "Dodge", forceDodge = true, breakBlock = true, unblockable = true, geo = { shape = "cone", range = 12, angle = 120, offset = 0 } },
		{ words = { "beam", "laser", "plasma", "ray" }, atFracs = { 0.44 }, marker = "Beam", actionType = "Dodge", forceDodge = true, unblockable = true, isProjectile = true, geo = { shape = "lane", range = 36, width = 7, offset = 0 } },
		{ words = { "rain", "meteor", "volley", "lob", "bomb" }, atFracs = { 0.56 }, marker = "Rain", isProjectile = true, geo = { shape = "circle", range = 11, offset = 16 } },
		{ words = { "shot", "shoot", "gun", "arrow", "bolt", "throw", "toss", "spit", "orb", "shuriken", "dagger", "fireball", "projectile" }, atFracs = { 0.38 }, marker = "Throw", isProjectile = true, projSpeed = 100, geo = { shape = "lane", range = 32, width = 5.5, offset = 0 } },
		{ words = { "roar", "howl", "scream", "shout", "shockwave", "quake" }, atFracs = { 0.48 }, marker = "Roar", bossForceDodge = true, geo = { shape = "circle", range = 18, offset = 0 } },
		{ words = { "stomp", "slam", "smash", "crush", "impact", "eruption", "void_rise", "pillar", "nova" }, atFracs = { 0.52 }, marker = "Slam", bossForceDodge = true, geo = { shape = "circle", range = 14, offset = 2 } },
		{ words = { "sweep", "ring", "pulse", "wall_sweep" }, atFracs = { 0.46 }, marker = "Sweep", geo = { shape = "circle", range = 15, offset = 0 } },
		{ words = { "charge", "bash", "dash", "lunge", "rush", "thrust", "pierce", "lance", "stampede", "pounce", "dive" }, atFracs = { 0.44 }, marker = "Lunge", geo = { shape = "lane", range = 18, width = 7, offset = -2 } },
		{ words = { "breath", "spray", "flame", "frost", "gust", "blast" }, atFracs = { 0.48 }, marker = "Breath", geo = { shape = "cone", range = 20, angle = 75, offset = 0 } },
		{ words = { "cleave", "slash", "backstab", "stab", "strike", "cut", "slice", "punch", "kick", "claw", "bite", "swipe", "uppercut", "shatter", "jab", "headbutt" }, atFracs = { 0.40 }, marker = "Slash", geo = { shape = "cone", range = 10, angle = 140, offset = 0 } },
	}

	local PROJECTILE_MARKERS = {
		Throw = true,
		Shoot = true,
		Fire = true,
		LobImpact = true,
		Rain = true,
		FlySpit = true,
		Projectile = true,
		Beam = true,
		TossRelease = true,
	}

	local function prettifyLabel(raw)
		local s = tostring(raw or "Attack")
		s = s:gsub("[_%.]+", " ")
		s = s:gsub("(%l)(%u)", "%1 %2")
		s = s:gsub("%s+", " "):gsub("^%s+", ""):gsub("%s+$", "")
		return s ~= "" and s or "Attack"
	end

	local function cloneGeo(geo)
		if type(geo) ~= "table" then
			return { shape = "cone", range = 10, angle = 140, offset = 0 }
		end
		return {
			shape = geo.shape or "cone",
			range = geo.range or 10,
			angle = geo.angle,
			width = geo.width,
			offset = geo.offset or 0,
			height = geo.height,
		}
	end

	local function normalizeHitList(list, category)
		if type(list) ~= "table" then
			return
		end
		local total = #list
		local cc = PE.COMBAT_CONSTANTS
		for i, h in ipairs(list) do
			local unblockable = h.unblockable == true or h.forceDodge == true or h.breakBlock == true or h.actionType == "Dodge"
			if unblockable then
				h.unblockable = true
				h.forceDodge = true
				h.actionType = "Dodge"
				if h.parryable == nil then
					h.parryable = false
				end
			else
				h.unblockable = false
				h.forceDodge = false
				h.actionType = h.actionType or "Block"
				if h.parryable == nil then
					h.parryable = true
				end
			end
			if h.breakBlock == nil then
				h.breakBlock = false
			end
			if h.isProjectile == nil then
				h.isProjectile = (h.projSpeed ~= nil) or (PROJECTILE_MARKERS[h.marker] == true)
			end
			if h.multiHit == nil then
				h.multiHit = total > 1
			end
			h.hitIndex = i
			h.hitTotal = total
			if h.hitWindow == nil then
				if unblockable then
					h.hitWindow = cc.PERFECT_DODGE_INTERVAL
				elseif category == "Mobs" then
					h.hitWindow = cc.MOB_PARRY_INTERVAL
				else
					h.hitWindow = cc.PERFECT_BLOCK_INTERVAL
				end
			end
			if not h.label then
				h.label = prettifyLabel(h.castKey or h.marker or "Attack")
			end
		end
	end

	local function recountVerifiedDb()
		local dbN = 0
		for _, list in pairs(PE.MOB_ANIM_DB) do
			normalizeHitList(list, "Mobs")
			dbN = dbN + 1
		end
		for _, list in pairs(PE.WEAPON_ANIM_DB) do
			normalizeHitList(list, "Weapons")
			dbN = dbN + 1
		end
		for _, list in pairs(PE.SKILL_ANIM_DB) do
			normalizeHitList(list, "Skill")
			dbN = dbN + 1
		end
		PE.verifiedDbCount = dbN
	end
	recountVerifiedDb()

	local function safeAttr(inst, key)
		if not inst then
			return nil
		end
		if type(inst.GetAttribute) == "function" then
			local ok, val = pcall(inst.GetAttribute, inst, key)
			if ok then
				return val
			end
		end
		if type(inst) == "table" and type(inst.attributes) == "table" then
			return inst.attributes[key]
		end
		return nil
	end

	local function safeIsPlayer(actor)
		if not actor or not Players or type(Players.GetPlayerFromCharacter) ~= "function" then
			return false
		end
		local ok, plr = pcall(Players.GetPlayerFromCharacter, Players, actor)
		return ok and plr ~= nil
	end

	local function selectCastKeyHits(list, actor)
		if not list or #list == 0 then
			return nil
		end
		local ck = safeAttr(actor, "MobCastKey")
		if ck then
			local matched = {}
			for _, h in ipairs(list) do
				if h.castKey and h.castKey == ck then
					matched[#matched + 1] = h
				end
			end
			if #matched > 0 then
				return matched
			end
		end
		local fallback = {}
		for _, h in ipairs(list) do
			if not h.castKey then
				fallback[#fallback + 1] = h
			end
		end
		return #fallback > 0 and fallback or { list[1] }
	end

	function PE.getBossOverrideHits(animId, actor)
		local id = PE.extractAnimDigits(animId) or animId
		local list = PE.MOB_ANIM_DB[id] or PE.WEAPON_ANIM_DB[id] or PE.SKILL_ANIM_DB[id]
		return selectCastKeyHits(list, actor)
	end
	PE.getAnimTimingHits = PE.getBossOverrideHits

	local function isBossActor(actor, ownerName)
		if actor then
			if safeAttr(actor, "AddonBoss") == true or safeAttr(actor, "Boss") == true or safeAttr(actor, "IsBoss") == true then
				return true
			end
			local sz = safeAttr(actor, "SizeScale")
			if type(sz) == "number" and sz >= 1.55 then
				return true
			end
		end
		local lower = tostring(ownerName or (actor and actor.Name) or ""):lower()
		if
			lower:find("boss", 1, true)
			or lower:find("titan", 1, true)
			or lower:find("king", 1, true)
			or lower:find("dragon", 1, true)
			or lower:find("werebear", 1, true)
			or lower:find("bloodmother", 1, true)
			or lower:find("shellbreaker", 1, true)
			or lower:find("greyhowl", 1, true)
			or lower:find("colossus", 1, true)
			or lower:find("hydra", 1, true)
			or lower:find("golem", 1, true)
		then
			return true
		end
		return false
	end

	local function matchNameProfile(name, castKey)
		local lower = tostring(name or ""):lower()
		local ckLower = tostring(castKey or ""):lower()
		local direct = PE.WEAPON_NAME_PROFILES[lower] or (ckLower ~= "" and PE.WEAPON_NAME_PROFILES[ckLower])
		if direct then
			return direct, true
		end
		for key, prof in pairs(PE.WEAPON_NAME_PROFILES) do
			if lower:find(key, 1, true) or (ckLower ~= "" and ckLower:find(key, 1, true)) then
				return prof, true
			end
		end
		local combined = ckLower ~= "" and (lower .. " " .. ckLower) or lower
		for _, prof in ipairs(PE.SKILL_NAME_PROFILES) do
			for _, w in ipairs(prof.words) do
				if combined:find(w, 1, true) then
					return prof, true
				end
			end
		end
		return nil, false
	end

	function PE.classifyHeuristicAnim(id, name, ownerName, category, track, actor)
		local castKey = safeAttr(actor, "MobCastKey")
		local isBoss = isBossActor(actor, ownerName)
		local isPlr = safeIsPlayer(actor)
		local cat = category or (isPlr and "Weapons" or "Mobs")
		local len = nil
		if track then
			local ok, l = pcall(function()
				return track.Length
			end)
			if ok and type(l) == "number" and l > 0.08 then
				len = l
			end
		end
		if not len then
			local clip = PE.clips[id]
			if clip and type(clip.length) == "number" and clip.length > 0.08 then
				len = clip.length
			end
		end
		if not len then
			local entry = PE.animDb[id]
			if entry and type(entry.trackLength) == "number" and entry.trackLength > 0.08 then
				len = entry.trackLength
			end
		end
		if not len then
			len = isBoss and 1.15 or (cat == "Mobs" and 0.85 or 0.60)
		end

		local prof, matched = matchNameProfile(name, castKey)
		local fracs = (prof and prof.atFracs) or { isBoss and 0.48 or (cat == "Mobs" and 0.45 or 0.42) }
		local geo = cloneGeo(prof and prof.geo or nil)
		if not matched then
			if isBoss then
				geo = { shape = "cone", range = 16, angle = 145, offset = 0 }
			elseif cat == "Mobs" then
				geo = { shape = "cone", range = 8.5, angle = 145, offset = 0 }
			else
				geo = { shape = "cone", range = 10, angle = 140, offset = 0 }
			end
		elseif isBoss and geo.range and geo.range < 14 then
			geo.range = math.max(geo.range, 14)
		end

		local forceDodge = (prof and prof.forceDodge == true) or (isBoss and prof and prof.bossForceDodge == true) or false
		local breakBlock = (prof and prof.breakBlock == true) or false
		local unblockable = (prof and prof.unblockable == true) or forceDodge or breakBlock
		local scaleMode = isBoss and "world" or (cat == "Mobs" and (geo.shape == "cone" and "melee" or "tele") or "world")
		local label = prettifyLabel(castKey or name or (prof and prof.marker) or "Attack")
		local minAt = cat == "Mobs" and 0.20 or 0.14
		local maxAt = isBoss and 3.50 or 2.20

		local hits = {}
		for idx, frac in ipairs(fracs) do
			local at = math.clamp(len * frac, minAt, maxAt)
			hits[idx] = {
				at = at,
				marker = (prof and prof.marker) or "Hit",
				label = label,
				actionType = unblockable and "Dodge" or "Block",
				forceDodge = forceDodge,
				breakBlock = breakBlock,
				unblockable = unblockable,
				parryable = not unblockable,
				multiHit = #fracs > 1 or (prof and prof.multiHit == true) or false,
				isProjectile = prof and prof.isProjectile == true or false,
				projSpeed = prof and prof.projSpeed or nil,
				scaleMode = scaleMode,
				geo = cloneGeo(geo),
				isHeuristic = true,
			}
		end
		normalizeHitList(hits, cat)
		return hits, matched
	end

	function PE.resolveAnim(animId, track, actor)
		local rawId = animId
		if (not rawId or rawId == "") and track and track.Animation then
			rawId = track.Animation.AnimationId
		end
		local id = PE.extractAnimDigits(rawId)
		if not id or id == "0" then
			return {
				id = nil,
				name = "Unknown",
				owner = "Unknown",
				category = "Unknown",
				hits = {},
				timingSource = "INVALID",
				isPassive = false,
				isNonStrike = true,
				isHeuristic = false,
				confidence = 0,
			}
		end
		if PE.NON_STRIKE_IDS and PE.NON_STRIKE_IDS[id] then
			return {
				id = id,
				name = (PE.animDb[id] and PE.animDb[id].name) or "Utility",
				owner = (PE.animDb[id] and PE.animDb[id].owner) or "Mob",
				category = "Mobs",
				hits = {},
				timingSource = "NON_STRIKE",
				isPassive = false,
				isNonStrike = true,
				isHeuristic = false,
				confidence = 1.0,
			}
		end

		local entry = PE.animDb[id]
		local trackName = track and tostring(track.Name or "") or ""
		local animName = (track and track.Animation) and tostring(track.Animation.Name or "") or ""
		local castKey = safeAttr(actor, "MobCastKey")
		local actorOwner = safeAttr(actor, "MobType")
			or safeAttr(actor, "NPCType")
			or (actor and actor.Name)
			or (entry and entry.owner)
			or "Unknown"
		local isPlr = safeIsPlayer(actor)
		local resolvedName = (entry and entry.name)
			or ((trackName ~= "" and trackName ~= "Animation") and trackName)
			or ((animName ~= "" and animName ~= "Animation") and animName)
			or castKey
			or "Attack"
		local category = (entry and entry.category) or (isPlr and "Weapons" or "Mobs")

		-- 1. Verified static DB (MOB_ANIM_DB / WEAPON_ANIM_DB / SKILL_ANIM_DB)
		local verifiedHits = PE.getAnimTimingHits(id, actor)
		if verifiedHits and #verifiedHits > 0 then
			return {
				id = id,
				name = resolvedName,
				owner = actorOwner,
				category = category,
				hits = verifiedHits,
				timingSource = "VERIFIED_DB",
				isPassive = false,
				isNonStrike = false,
				isHeuristic = false,
				confidence = 1.0,
			}
		end

		-- 2. Passive check (ID or name)
		if PE.passiveIds[id] or (not entry and (passive(trackName) or passive(animName))) then
			PE.passiveIds[id] = true
			return {
				id = id,
				name = resolvedName,
				owner = actorOwner,
				category = category,
				hits = {},
				timingSource = "PASSIVE",
				isPassive = true,
				isNonStrike = false,
				isHeuristic = false,
				confidence = 0.95,
			}
		end

		-- 3. Auto-register unseen anim into runtime catalog & queue clip marker fetch
		if not entry then
			entry = PE.registerDynamicAnim(id, resolvedName, actorOwner, category, track)
		elseif not PE.clips[id] and not PE.loading[id] then
			PE.requestClip(id)
		end

		-- 4. Loaded KeyframeSequence clip markers
		local clip = PE.clips[id]
		if clip and type(clip.hits) == "table" and #clip.hits > 0 then
			local prof = matchNameProfile(resolvedName, castKey)
			local isBoss = isBossActor(actor, actorOwner)
			local enriched = {}
			for i, ch in ipairs(clip.hits) do
				local forceDodge = (ch.forceDodge == true) or (prof and prof.forceDodge == true) or (isBoss and prof and prof.bossForceDodge == true) or false
				local unblockable = (ch.unblockable == true) or forceDodge or (ch.breakBlock == true)
				enriched[i] = {
					at = ch.at,
					marker = ch.marker,
					value = ch.value,
					telegraph = ch.telegraph,
					chargeStart = ch.chargeStart,
					chargeEnd = ch.chargeEnd,
					label = prettifyLabel(castKey or ch.marker or resolvedName),
					actionType = unblockable and "Dodge" or (ch.actionType or "Block"),
					forceDodge = forceDodge,
					breakBlock = ch.breakBlock == true or (prof and prof.breakBlock == true) or false,
					unblockable = unblockable,
					parryable = not unblockable,
					isProjectile = ch.isProjectile or (PROJECTILE_MARKERS[ch.marker] == true) or (prof and prof.isProjectile == true) or false,
					projSpeed = ch.projSpeed or (prof and prof.projSpeed) or nil,
					scaleMode = ch.scaleMode or (isBoss and "world" or (category == "Mobs" and "tele" or "world")),
					geo = ch.geo and cloneGeo(ch.geo) or (prof and cloneGeo(prof.geo) or nil),
				}
			end
			normalizeHitList(enriched, category)
			return {
				id = id,
				name = resolvedName,
				owner = actorOwner,
				category = category,
				hits = enriched,
				timingSource = "CLIP_MARKERS",
				isPassive = false,
				isNonStrike = false,
				isHeuristic = false,
				confidence = 0.90,
			}
		end

		-- 5. Empirically learned timing median
		local learnedAt = PE.getLearnedMedian(actorOwner, castKey, id)
		if learnedAt then
			local heurHits = PE.classifyHeuristicAnim(id, resolvedName, actorOwner, category, track, actor)
			local base = heurHits[1] or {}
			base.at = learnedAt
			base.isHeuristic = false
			local list = { base }
			normalizeHitList(list, category)
			return {
				id = id,
				name = resolvedName,
				owner = actorOwner,
				category = category,
				hits = list,
				timingSource = "EMPIRICAL_LEARNED",
				isPassive = false,
				isNonStrike = false,
				isHeuristic = false,
				confidence = 0.85,
			}
		end

		-- 6. Smart heuristic fallback (never silently drops unseen mob/boss/weapon/skill attacks)
		local heurHits, matched = PE.classifyHeuristicAnim(id, resolvedName, actorOwner, category, track, actor)
		return {
			id = id,
			name = resolvedName,
			owner = actorOwner,
			category = category,
			hits = heurHits,
			timingSource = "HEURISTIC",
			isPassive = false,
			isNonStrike = false,
			isHeuristic = true,
			confidence = matched and 0.65 or 0.45,
		}
	end

	function PE.resolveAnimHits(animId, actor, track)
		local res = PE.resolveAnim(animId, track, actor)
		return res.hits, res
	end

	function PE.extractClipHits(markers)
		if type(markers) ~= "table" or #markers == 0 then
			return {}
		end
		local telegraph, hasPrimary, hasSlamOrHit, hasThrowOrRain, hasRain = nil, false, false, false, false
		local chargeStart, chargeEnd = nil, nil
		for _, m in ipairs(markers) do
			if m.name == "Telegraph" then
				telegraph = m
			elseif m.name == "ChargeStart" then
				chargeStart = chargeStart or m.at
			elseif m.name == "ChargeEnd" then
				chargeEnd = m.at
			elseif PE.STRIKE_MARKERS[m.name] and not PE.SECONDARY_VFX_MARKERS[m.name] then
				local val = tostring(m.value or "")
				if m.name == "Throw" or m.name == "Rain" then
					hasThrowOrRain = true
					if m.name == "Rain" then
						hasRain = true
					end
				end
				local okMarker = true
				if m.name == "SbFx" then
					okMarker = PE.SBFX_STRIKE_VALUES[val] == true
				elseif m.name == "Throw" and val:sub(-7) == "arrowup" then
					okMarker = false
				end
				if okMarker then
					hasPrimary = true
					if m.name == "Hit" or m.name == "Slam" or m.name == "Sweep" or m.name == "Spray" then
						hasSlamOrHit = true
					end
				end
			end
		end
		-- Lobbed circle projectiles (Telegraph circle + Throw/Rain without Hit/Slam): impact lands at telegraph.at + duration
		if telegraph and type(telegraph.value) == "string" and hasThrowOrRain and not hasSlamOrHit then
			local p = string.split(telegraph.value, "|")
			local dur = tonumber(p[3])
			if p[1] == "circle" and dur and dur > 0 then
				return {
					{
						at = (telegraph.at or 0) + dur,
						marker = hasRain and "Rain" or "LobImpact",
						value = telegraph.value,
						telegraph = telegraph.value,
						isProjectile = true,
					},
				}
			end
		end
		local hits = {}
		for _, m in ipairs(markers) do
			if PE.STRIKE_MARKERS[m.name] then
				local isSecondary = PE.SECONDARY_VFX_MARKERS[m.name] == true
				local val = tostring(m.value or "")
				local skip = (hasPrimary and isSecondary)
					or (m.name == "SbFx" and not PE.SBFX_STRIKE_VALUES[val])
					or (m.name == "Throw" and val:sub(-7) == "arrowup")
					or (m.name == "Drain" and hasSlamOrHit)
				if not skip then
					local previous = hits[#hits]
					if not previous or math.abs(previous.at - m.at) > 0.045 then
						hits[#hits + 1] = {
							at = m.at,
							marker = m.name,
							value = m.value,
							telegraph = telegraph and telegraph.value or nil,
							chargeStart = chargeStart,
							chargeEnd = chargeEnd,
							isProjectile = PROJECTILE_MARKERS[m.name] == true,
						}
					end
				end
			end
		end
		return hits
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
		if PE.clips[id] ~= nil or PE.loading[id] or PE.NON_STRIKE_IDS[id] then
			return
		end
		local lastFail = PE.clipFailAt[id]
		if lastFail and (os.clock() - lastFail) < 30 then
			return
		end
		PE.loading[id] = true
		task.spawn(function()
			local ok, result = pcall(function()
				local clip = game:GetService("AnimationClipProvider"):GetAnimationClipAsync("rbxassetid://" .. id)
				local markers = {}
				local maxTime = 0
				if clip:IsA("KeyframeSequence") then
					for _, key in ipairs(clip:GetKeyframes()) do
						if type(key.Time) == "number" and key.Time > maxTime then
							maxTime = key.Time
						end
						for _, marker in ipairs(key:GetMarkers()) do
							markers[#markers + 1] = { at = key.Time, name = marker.Name, value = marker.Value }
						end
					end
				end
				table.sort(markers, function(a, b)
					return a.at < b.at
				end)
				local hits = PE.extractClipHits(markers)
				return {
					markers = markers,
					hits = hits,
					length = maxTime > 0 and maxTime or nil,
					source = "CLIENT_CLIP_CUE_NOT_SERVER_DAMAGE",
				}
			end)
			PE.loading[id] = nil
			if not ClientCtx.isAliveEpoch() then
				return
			end
			if ok then
				PE.clipFailAt[id] = nil
				PE.clips[id] = result
				local entry = PE.animDb[id]
				if entry then
					entry.hits = result.hits
					entry.timingSource = #result.hits > 0 and "CLIP_MARKERS" or entry.timingSource
					if result.length and not entry.trackLength then
						entry.trackLength = result.length
					end
				end
			else
				PE.clipFailAt[id] = os.clock()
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
			if not isfolder("Fluffy") then
				makefolder("Fluffy")
			end
			if not isfolder("Fluffy/eldforge") then
				makefolder("Fluffy/eldforge")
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
	PE.loadCalibrations()
	task.spawn(function()
		if not ClientCtx.isAliveEpoch() then
			return
		end
		PE.buildAnimCatalog()
		PE.pushLog(
			"INIT",
			"Engine",
			"Eldforge Anim Catalog",
			{
				note = string.format(
					"%d catalog anims, %d verified DB entries; dynamic resolver ready",
					PE.catalogCount,
					PE.verifiedDbCount
				),
			}
		)
	end)
	ClientCtx.regCleanup(function()
		PE.flushCalibrations(true)
	end)
end
