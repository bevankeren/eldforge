-- 04 TIMING RUNTIME & EVENT QUEUE
-- Priority-deduplicated event queue and timing runtime.
do
	local S, PE = ClientCtx.S, ClientCtx.PE
	local isAliveEpoch, regConn, regCleanup, spawnLoop =
		ClientCtx.isAliveEpoch, ClientCtx.regConn, ClientCtx.regCleanup, ClientCtx.spawnLoop
	local getChar, getHRP, getHum, getModelPos, isLocalAlive =
		ClientCtx.getChar, ClientCtx.getHRP, ClientCtx.getHum, ClientCtx.getModelPos, ClientCtx.isLocalAlive
	local getEvents, getAddonRemote = ClientCtx.getEvents, ClientCtx.getAddonRemote
	local notify = ClientCtx.notify
	local tracks, models, folders = {}, {}, {}
	local lastPress, nextDefense, blockUID, blockChar = 0, 0, nil, nil
	local lastDashAt, lastPerfectBlockAt, lastPerfectBlockAttacker, blockSpiritActive = -10, -10, nil, false
	local releaseAt, manualF = 0, UserInputService:IsKeyDown(Enum.KeyCode.F)
	local faceTarget, faceUntil, faceHum, oldAutoRotate = nil, 0, nil, nil
	local healthConn
	local function vec(v)
		return v and { x = v.X, y = v.Y, z = v.Z } or nil
	end
	local function root(model)
		return model
			and (
				model:FindFirstChild("HumanoidRootPart")
				or model:FindFirstChild("RootPart", true)
				or model.PrimaryPart
			)
	end
	local function owner(model)
		return model:GetAttribute("MobType") or model:GetAttribute("NPCType") or model.Name
	end
	local function allowed(model)
		if not model or not model.Parent or model == getChar() then
			return false
		end
		local hum = model:FindFirstChildOfClass("Humanoid")
		if hum and hum.Health <= 0 or model:GetAttribute("Died") == true then
			return false
		end
		local player = Players:GetPlayerFromCharacter(model)
		if player then
			return not S.parry.ignorePlayers
		end
		return not S.parry.ignoreMobs
			and (
				model:GetAttribute("NPC") == true
				or model.Parent == Workspace:FindFirstChild("Mobs")
				or model:GetAttribute("AddonBoss") == true
				or model.Name == "BeastforgeTitan"
			)
	end
	local function ping()
		local ok, v = pcall(LocalPlayer.GetNetworkPing, LocalPlayer)
		local n = ok and math.clamp(v, 0, 0.3) or 0
		PE.lastPingMs = math.floor(n * 1000 + 0.5)
		return n
	end
	local function facing(model)
		local r = root(model)
		if not r then
			return nil
		end
		local v = r.CFrame.LookVector
		local custom = model:GetAttribute("MobForward")
		if typeof(custom) == "Vector3" then
			v = r.CFrame:VectorToWorldSpace(custom)
		end
		v = Vector3.new(v.X, 0, v.Z)
		return v.Magnitude > 0.001 and v.Unit or nil
	end
	local function coordinates(model)
		local a, m, f = root(model), getHRP(), facing(model)
		if not a or not m or not f then
			return nil
		end
		local d = m.Position - a.Position
		local right = Vector3.new(-f.Z, 0, f.X)
		return {
			dist = d.Magnitude,
			fwd = d:Dot(f),
			side = d:Dot(right),
			height = d.Y,
			attackerPosition = vec(a.Position),
			localPosition = vec(m.Position),
			attackerVelocity = vec(a.AssemblyLinearVelocity),
			localVelocity = vec(m.AssemblyLinearVelocity),
		}
	end
	local function context(state)
		local c = state and coordinates(state.actor) or {}
		c = c or {}
		local char = getChar()
		c.animId = state and state.id or nil
		c.actor = state and state.actor.Name or nil
		c.owner = state and owner(state.actor) or nil
		c.castKey = state and state.actor:GetAttribute("MobCastKey") or nil
		c.tPos = state and state.track.TimePosition or nil
		c.tLen = state and state.track.Length or nil
		c.tSpd = state and state.track.Speed or nil
		c.pingMs = math.floor(ping() * 1000 + 0.5)
		c.block = char and char:GetAttribute("Block") or false
		c.manualF = manualF
		c.health = getHum() and getHum().Health or nil
		return c
	end
	local function releaseFace()
		if faceHum and faceHum.Parent and oldAutoRotate ~= nil then
			faceHum.AutoRotate = oldAutoRotate
		end
		faceTarget, faceHum, oldAutoRotate = nil, nil, nil
	end
	local function fireBlock(toggle, uid)
		local events = getEvents()
		if not events or not events.Combat then
			return false
		end
		events.Combat:Fire({ action = "block", content = uid, args = { toggle = toggle } })
		return true
	end
	local function fireSpiritBlock(toggle)
		local addonIn = getAddonRemote("AddonInput")
		if not addonIn then
			return false
		end
		addonIn:FireServer("Spirit", "block", toggle == true, nil)
		return true
	end
	local function releaseBlock()
		if blockSpiritActive then
			if blockChar == getChar() then
				pcall(fireSpiritBlock, false)
			end
			blockSpiritActive = false
		end
		if blockUID then
			if blockChar == getChar() and not manualF then
				pcall(fireBlock, false, blockUID)
			end
			blockUID, blockChar = nil, nil
		end
		releaseFace()
	end
	local function canDashNow(char, now)
		if char and char:GetAttribute("PerfectDodgeDash") == true then
			return true
		end
		local rs = ReplicatedStorage
		local mods = rs and rs:FindFirstChild("Modules")
		local shared = mods and mods:FindFirstChild("Shared")
		local mgrs = shared and shared:FindFirstChild("Managers")
		local cdMod = mgrs and mgrs:FindFirstChild("Cooldown")
		if cdMod and type(require) == "function" then
			local ok, Cooldown = pcall(require, cdMod)
			if ok and type(Cooldown) == "table" and type(Cooldown.Has) == "function" then
				local okHas, onCd = pcall(Cooldown.Has, char, "Dash")
				if okHas and onCd == true then
					return false
				end
				if okHas and onCd == false then
					return true
				end
			end
		end
		return (now - lastDashAt) >= 1.95
	end
	local function computeDashCFrame(char, attacker)
		local myHrp = getHRP(char)
		if not myHrp then
			return (CFrame and CFrame.new) and CFrame.new() or {}
		end
		local aHrp = attacker and root(attacker)
		if aHrp and myHrp.Position and aHrp.Position and type(CFrame) == "table" and type(CFrame.lookAt) == "function" then
			local away = Vector3.new(myHrp.Position.X - aHrp.Position.X, 0, myHrp.Position.Z - aHrp.Position.Z)
			if away.Magnitude < 0.05 then
				local f = myHrp.CFrame and myHrp.CFrame.LookVector
				away = f and Vector3.new(-f.Z, 0, f.X) or Vector3.new(0, 0, 1)
			end
			if away.Magnitude >= 0.05 then
				local ok, cf = pcall(CFrame.lookAt, myHrp.Position, myHrp.Position + away.Unit)
				if ok and cf then
					return cf
				end
			end
		end
		return myHrp.CFrame
	end
	local function resolveBlockUID(char)
		local ok, tool = pcall(function()
			return require(ReplicatedStorage.Modules.Shared.Managers.ToolManager).getEquippedTool(LocalPlayer)
		end)
		if ok and type(tool) == "table" and tool.uid then
			return tool.uid, tool
		end
		if char then
			local eqW = char:GetAttribute("EqWeapon")
			if type(eqW) == "string" and eqW ~= "" then
				return eqW, nil
			end
			local eqC = char:GetAttribute("EqClass")
			if eqC == "Brawler" or char:GetAttribute("Brawler") == true then
				return "linen_handwraps", nil
			end
		end
		return nil, nil
	end
	local function face(model, untilAt)
		if not S.parry.faceAttacker then
			return
		end
		local hum = getHum()
		if hum and not faceHum then
			faceHum, oldAutoRotate = hum, hum.AutoRotate
			hum.AutoRotate = false
		end
		faceTarget, faceUntil = model, untilAt
	end
	local function executeDefense(item, now)
		local char = getChar()
		local hum = getHum()
		if
			not char
			or not hum
			or hum.Health <= 0
			or char:GetAttribute("Ragdoll") == true
			or char:GetAttribute("Grab") == true
			or char:GetAttribute("PowerClash") == true
		then
			return false
		end
		if now < nextDefense or manualF then
			return false
		end
		local action = item.actionType or "Block"
		local isUnblockable = item.forceDodge == true or item.breakBlock == true or action == "Dodge"
		local blockDur = char:GetAttribute("BlockDurability")
		local lowDurability = type(blockDur) == "number" and blockDur <= 25
		local uid = nil
		local fsActive = char:GetAttribute("FS_Active") == true or char:GetAttribute("StandActive") == true
		if S.parry.mode == "Dodge Only" then
			action = "Dodge"
		elseif S.parry.mode == "Block Then Dodge" then
			uid = resolveBlockUID(char)
			local alreadyBlockingOther = (blockUID ~= nil and item.hitAt > releaseAt)
				or (char:GetAttribute("Block") == true and not blockUID)
			if isUnblockable or lowDurability or alreadyBlockingOther or (not uid and not fsActive) then
				if canDashNow(char, now) then
					action = "Dodge"
				end
			else
				action = "Block"
			end
		elseif S.parry.mode == "Smart (Cue+Evade)" then
			if isUnblockable or lowDurability then
				if canDashNow(char, now) then
					action = "Dodge"
				end
			else
				uid = resolveBlockUID(char)
				if not uid and not fsActive and canDashNow(char, now) then
					action = "Dodge"
				else
					action = "Block"
				end
			end
		end
		if action == "Dodge" then
			if S.parry.mode ~= "Block & Perfect" and not canDashNow(char, now) then
				if S.parry.mode == "Dodge Only" or isUnblockable then
					return false
				end
				action = "Block"
			end
		end
		if action == "Dodge" then
			local ev = getEvents()
			if not ev or not ev.Server then
				return false
			end
			releaseBlock()
			local dashCF = computeDashCFrame(char, item.attacker)
			local sent = pcall(function()
				ev.Server:Fire("CombatServer", "Dash", { dashCF })
			end)
			if not sent then
				return false
			end
			lastDashAt = now
			nextDefense = now + 0.38
			S.parry.parryingUntil = now + 0.35
			PE.recordOutcome(item.animId, "DODGE")
			PE.pushLog(
				"DEF_DDG",
				item.attacker,
				item.source,
				{ animId = item.animId, hb = item.geometrySource, note = "Eldforge Dash packet" }
			)
		else
			if not uid then
				uid = resolveBlockUID(char)
			end
			if blockUID then
				-- Extend guard automatically for consecutive strikes inside the server's 0.70s parry chain window.
				if
					item.attacker
					and lastPerfectBlockAttacker == item.attacker
					and (now - lastPerfectBlockAt) <= 0.70
					and item.hitAt <= (lastPress + 0.72)
				then
					releaseAt = math.max(releaseAt, math.min(item.hitAt + 0.08, lastPress + 0.72))
					S.parry.parryingUntil = releaseAt
					return true
				end
				-- Fresh guard covers only impacts inside this existing hold; don't spam block.
				return item.hitAt <= releaseAt
			end
			if char:GetAttribute("Block") == true then
				return false
			end
			local sent, result = false, false
			if uid then
				sent, result = pcall(fireBlock, true, uid)
			elseif fsActive then
				sent, result = pcall(fireSpiritBlock, true)
				if sent and result then
					blockSpiritActive = true
				end
			else
				return false
			end
			if not sent or not result then
				if (S.parry.mode == "Block Then Dodge" or S.parry.mode == "Smart (Cue+Evade)") and canDashNow(char, now) then
					local ev = getEvents()
					if ev and ev.Server then
						local dashCF = computeDashCFrame(char, item.attacker)
						if pcall(function() ev.Server:Fire("CombatServer", "Dash", { dashCF }) end) then
							lastDashAt = now
							nextDefense = now + 0.38
							S.parry.parryingUntil = now + 0.35
							PE.recordOutcome(item.animId, "DODGE")
							return true
						end
					end
				end
				return false
			end
			blockUID, blockChar = uid or "__spirit__", char
			lastPress = now
			releaseAt = now + math.clamp((S.parry.holdMs or 200) / 1000, 0.06, 0.38)
			nextDefense = now + 0.16
			PE.recordOutcome(item.animId, "BLOCK")
			local c = coordinates(item.attacker) or {}
			c.animId, c.hb, c.note = item.animId, item.geometrySource, "Eldforge Events.Combat block"
			PE.pushLog("DEF_BLK", item.attacker, item.source, c)
			face(item.attacker, releaseAt)
		end
		PE.lastDefendCtx =
			{ at = now, attacker = item.attacker, animId = item.animId, source = item.source, impactAt = item.hitAt }
		if action ~= "Dodge" then
			S.parry.parryingUntil = releaseAt
		end
		PE.capture("DEFENSE", {
			action = action,
			animId = item.animId,
			actor = item.attacker and item.attacker.Name,
			expectedImpact = item.hitAt,
			source = item.source,
			geometrySource = item.geometrySource,
		})
		return true
	end
	local function enqueueThreat(spec)
		if not isAliveEpoch() or not S.parry.enabled then
			return nil
		end
		local now = os.clock()
		local attacker = spec.attacker
		local prio = spec.priority or 1

		if attacker then
			for i = #PE.pending, 1, -1 do
				local ex = PE.pending[i]
				if not ex.cancelled and ex.attacker == attacker then
					if prio >= 2 and ((ex.priority or 1) <= 1 or ex.isFallback) then
						ex.cancelled = true
					else
						local dt = math.abs((ex.hitAt or now) - (spec.hitAt or now))
						if
							spec.attackId
							and ex.attackId == spec.attackId
							and (not spec.laneKey or ex.laneKey == spec.laneKey)
						then
							if prio >= (ex.priority or 1) then
								ex.hitAt = spec.hitAt
								if ex.forceDodge or spec.forceDodge then
									ex.forceDodge = true
									ex.actionType = "Dodge"
								else
									ex.actionType = spec.actionType
								end
								ex.source = spec.source
								ex.priority = prio
								ex.holdUntil = spec.holdUntil or ex.holdUntil
								if spec.gtSnapshot then
									ex.gtSnapshot = spec.gtSnapshot
								end
								if spec.hasGroundGeo then
									ex.range = spec.range or ex.range
									ex.aoe = spec.aoe == true
									ex.requireFacing = spec.requireFacing ~= false
								end
								ex.holdSec = spec.holdSec or ex.holdSec
							end
							return ex
						elseif spec.fromTelegraph and ex.isMultiFollowup and dt <= 0.35 then
							ex.hitAt = spec.hitAt
							if ex.forceDodge or spec.forceDodge then
								ex.forceDodge = true
								ex.actionType = "Dodge"
							else
								ex.actionType = spec.actionType
							end
							if spec.gtSnapshot then
								ex.gtSnapshot = spec.gtSnapshot
							end
							return ex
						elseif
							dt <= ((spec.fromTelegraph or ex.fromTelegraph) and 0.45 or 1.25)
							and not (spec.laneKey and ex.laneKey)
							and not (spec.fixedPos and ex.fixedPos)
						then
							if prio > (ex.priority or 1) then
								-- Preserve exact AnimID hitbox geometry, dash metadata & multi-hit chain when upgrading!
								if not spec.hasGroundGeo and ex.animId then
									ex.hitAt = spec.hitAt
									if ex.forceDodge or spec.forceDodge then
										ex.forceDodge = true
										ex.actionType = "Dodge"
									elseif spec.fromTelegraph then
										ex.actionType = spec.actionType
									elseif ex.actionType ~= "Dodge" then
										ex.actionType = spec.actionType
									end
									ex.source = spec.source .. "(" .. tostring(ex.animName or ex.animId) .. ")"
									ex.priority = prio
									ex.holdSec = spec.holdSec or ex.holdSec
									ex.holdUntil = spec.holdUntil or ex.holdUntil
									return ex
								end
								if ex.multiHitsLeft and ex.multiHitsLeft > 1 and not spec.multiHits then
									spec.multiHits = ex.multiHitsLeft
									spec.multiInterval = ex.multiInterval
									spec.multiIntervals = ex.multiIntervals
								end
								if ex.isDashMove and not spec.isDashMove then
									spec.isDashMove = true
								end
								if ex.forceDodge then
									spec.forceDodge = true
									spec.actionType = "Dodge"
								end
								spec.dashSpeed = spec.dashSpeed or ex.dashSpeed
								spec.dashMaxDur = spec.dashMaxDur or ex.dashMaxDur
								spec.contactRange = spec.contactRange or ex.contactRange
								spec.chargeReleaseDelay = spec.chargeReleaseDelay or ex.chargeReleaseDelay
								ex.cancelled = true
							elseif prio < (ex.priority or 1) then
								return ex
							elseif ex.animId and spec.animId and ex.animId == spec.animId and dt <= 0.22 then
								return ex
							end
						end
					end
				end
			end
		end

		PE.nextPendingId = PE.nextPendingId + 1
		local item = {
			id = PE.nextPendingId,
			attacker = attacker,
			attackId = spec.attackId,
			laneKey = spec.laneKey,
			lane = spec.lane,
			fixedPos = spec.fixedPos,
			animId = spec.animId,
			animName = spec.animName,
			track = spec.track,
			hitFrac = spec.hitFrac,
			animStartedAt = spec.animStartedAt or now,
			fallbackSec = spec.fallbackSec or 0.35,
			hitAt = spec.hitAt or (now + (spec.fallbackSec or 0.35)),
			createdAt = now,
			actionType = spec.actionType or "Block",
			forceDodge = spec.forceDodge == true,
			source = spec.source or "Unknown",
			priority = prio,
			isFallback = spec.isFallback == true,
			fromTelegraph = spec.fromTelegraph == true,
			gtSnapshot = spec.gtSnapshot,
			holdUntil = spec.holdUntil,
			range = spec.range,
			width = spec.width,
			lunge = spec.lunge or 1.6,
			isDashMove = spec.isDashMove == true,
			dashSpeed = spec.dashSpeed,
			dashMaxDur = spec.dashMaxDur,
			contactRange = spec.contactRange,
			dashTracking = false,
			dashStartAt = nil,
			dashExpireAt = nil,
			isChargeSkill = spec.isChargeSkill == true,
			chargeReleaseDelay = spec.chargeReleaseDelay,
			isProjCast = spec.isProjCast == true,
			deferToProjWhenCharged = spec.deferToProjWhenCharged == true,
			projVel = spec.projVel,
			wasCharging = false,
			wasCritCharging = false,
			aoe = spec.aoe == true,
			requireFacing = spec.requireFacing ~= false,
			holdSec = spec.holdSec,
			multiHitsLeft = math.max(1, spec.multiHits or 1),
			multiInterval = spec.multiInterval or 0,
			multiIntervals = spec.multiIntervals,
			multiHitStep = 1,
			isMultiFollowup = spec.isMultiFollowup == true,
			cancelled = false,
		}
		table.insert(PE.pending, item)
		return item
	end
	PE.enqueueThreat = enqueueThreat

	-- Eldforge cue grammar, mirrored from MobFx.Handlers.Telegraph.
	-- These dimensions are labeled VFX/telegraph evidence, never server-hitbox proof.
	local function parseCue(raw, scale)
		if type(raw) ~= "string" then
			return nil
		end
		local p = string.split(raw, "|")
		local shape = p[1]
		if shape ~= "circle" and shape ~= "lane" and shape ~= "cone" then
			return nil
		end
		local range = tonumber(p[2])
		local duration = tonumber(shape == "circle" and p[3] or p[4])
		if not range or range <= 0 or not duration or duration <= 0 then
			return nil
		end
		local g = { shape = shape, range = range * scale, offset = 0, duration = duration }
		if shape == "lane" then
			g.width = tonumber(p[3])
			if not g.width or g.width <= 0 then
				return nil
			end
			g.width = g.width * scale
		elseif shape == "cone" then
			g.angle = tonumber(p[3])
			if not g.angle or g.angle <= 0 or g.angle > 360 then
				return nil
			end
		else
			g.offset = (tonumber(p[4]) or 0) * scale
		end
		return g
	end
	PE.parseCue = parseCue
	local function resolveHitHalfHeight(g)
		local maxVert = tonumber(S.parry.verticalTolerance) or 8
		if type(g) == "table" and type(g.halfHeight) == "number" and g.halfHeight > 0 then
			return g.halfHeight
		end
		if type(g) == "table" and type(g.height) == "number" and g.height > 0 then
			return math.clamp(g.height * 0.5, 3.0, math.max(maxVert, 10))
		end
		local r = (type(g) == "table" and tonumber(g.range)) or 10
		return math.clamp(math.max(4.5, r * 0.28), 4.5, maxVert)
	end
	PE.resolveHitHalfHeight = resolveHitHalfHeight
	local function inside(g, fwd, side, height, padding)
		if not g or math.abs(height) > resolveHitHalfHeight(g) then
			return false
		end
		fwd = fwd - (g.offset or 0)
		local d = math.sqrt(fwd * fwd + side * side)
		if g.shape == "circle" then
			return d <= g.range + padding
		end
		if g.shape == "lane" then
			return fwd >= -padding and fwd <= g.range + padding and math.abs(side) <= g.width / 2 + padding
		end
		if g.shape == "cone" then
			local halfCos = math.cos(math.rad((g.angle or 120) / 2))
			if d > g.range + padding then
				return false
			end
			if (g.angle or 120) <= 180 and fwd < -0.35 then
				return false
			end
			return d <= 0.6 or (fwd / math.max(d, 0.001)) >= halfCos
		end
		return false
	end
	PE.insideCue = inside
	local function effectiveTeleScale(actor)
		local s = tonumber(actor and actor:GetAttribute("SizeScale")) or 1
		if s <= 0 then
			s = 1
		end
		local mk = actor and (actor:GetAttribute("MobKind") or actor:GetAttribute("MobType"))
		if mk == "MutantBear" or mk == "Mutant Bear" then
			s = s * 0.65
		end
		return s
	end
	PE.effectiveTeleScale = effectiveTeleScale
	local function parseStrikeValue(hit, scale)
		local raw = type(hit and hit.value) == "string" and hit.value or ""
		local marker = tostring(hit and hit.marker or "")
		local p = string.split(raw, "|")
		local n1 = tonumber(p[1])
		local n2 = tonumber(p[2])
		local n3 = tonumber(p[3])
		local s = scale or 1

		-- Sweep format is "range|height" (e.g. "22|6", "18|2")
		if marker == "Sweep" then
			local r = (n1 and n1 > 0) and n1 or 16
			local h = (n2 and n2 > 0) and math.max(n2 * s, 4.0) or nil
			return { shape = "circle", range = math.max(r * s, 6.5), height = h, offset = 0 }
		end
		-- Rain format is "offset|radius|dur" (e.g. "20|9|0.6")
		if marker == "Rain" then
			local off = n1 or 0
			local r = (n2 and n2 > 0) and n2 or 9
			return { shape = "circle", range = math.max(r * s, 5.5), offset = off * s }
		end
		-- Breath format is "dur|range" (e.g. "1.2|26")
		if marker == "Breath" then
			local r = (n2 and n2 > 0) and n2 or 24
			return { shape = "cone", range = math.max(r * s, 10), angle = 80, offset = 0 }
		end
		-- Secondary VFX markers (Claw/Slash) carry roll angles in p[2], never use as stud range
		if marker == "Claw" or marker == "Slash" then
			return { shape = "cone", range = math.max(6.5 * s + 3.5, 8.5), angle = 145, offset = 0 }
		end
		if n2 and n2 > 0 then
			if marker == "Spray" or (n3 and n3 > 0 and n3 <= 360) then
				return { shape = "cone", range = n2 * s + 1.5, angle = (n3 and n3 > 0 and n3 <= 360) and n3 or 55, offset = 0 }
			end
			if p[3] == "arrow" or marker == "Throw" or marker == "Shoot" or marker == "Fire" then
				return { shape = "lane", range = n2 * s, width = 5.0 * s, offset = 0 }
			end
			if
				marker == "Slam"
				or marker == "Roar"
				or marker == "Stomp"
				or marker == "Shatter"
				or marker == "Spin"
				or marker == "Gust"
				or marker == "Swarm"
			then
				return { shape = "circle", range = math.max(n2 * s, 6.0), offset = 0 }
			end
			return { shape = "cone", range = math.max(n2 * s + 3.5, 8.5), angle = 145, offset = 0 }
		end
		return { shape = "cone", range = math.max(9.0 * s, 8.5), angle = 140, offset = 0 }
	end
	PE.parseStrikeValue = parseStrikeValue
	local function applyLiveTeleOverrides(actor, g)
		if not actor or not g then
			return g, nil, nil
		end
		local srvNow = Workspace:GetServerTimeNow()
		local origin, direction = nil, nil
		local ov = actor:GetAttribute("MobTeleOv")
		if type(ov) == "string" and ov ~= "" then
			local p = string.split(ov, "|")
			local ts = tonumber(p[1])
			if ts and (srvNow - ts) < 4 and p[2] == g.shape then
				if g.shape == "circle" then
					local x, y, z, r = tonumber(p[3]), tonumber(p[4]), tonumber(p[5]), tonumber(p[6])
					if x and y and z then
						origin = Vector3.new(x, y, z)
						g = { shape = "circle", range = (r and r > 0) and r or g.range, offset = 0 }
					end
				elseif g.shape == "lane" then
					local x, y, z = tonumber(p[3]), tonumber(p[4]), tonumber(p[5])
					local dx, dz = tonumber(p[6]), tonumber(p[7])
					local len, wid = tonumber(p[8]), tonumber(p[9])
					if x and y and z and dx and dz then
						local dir = Vector3.new(dx, 0, dz)
						if dir.Magnitude > 0.01 then
							origin = Vector3.new(x, y, z)
							direction = dir.Unit
							g = {
								shape = "lane",
								range = (len and len > 0) and len or g.range,
								width = (wid and wid > 0) and wid or g.width,
								offset = 0,
							}
						end
					end
				end
			end
		end
		local fol = actor:GetAttribute("MobTeleFol")
		if not origin and type(fol) == "string" and fol ~= "" then
			local p = string.split(fol, "|")
			local ts = tonumber(p[1])
			if ts and (srvNow - ts) < 4 and p[2] == g.shape then
				local d1, d2 = tonumber(p[3]), tonumber(p[4])
				if g.shape == "circle" then
					g = { shape = "circle", range = (d1 and d1 > 0) and d1 or g.range, offset = d2 or g.offset or 0 }
				elseif g.shape == "lane" then
					g = {
						shape = "lane",
						range = (d1 and d1 > 0) and d1 or g.range,
						width = (d2 and d2 > 0) and d2 or g.width,
						offset = g.offset or 0,
					}
				elseif g.shape == "cone" then
					g = {
						shape = "cone",
						range = (d1 and d1 > 0) and d1 or g.range,
						angle = (d2 and d2 > 0 and d2 <= 360) and d2 or g.angle,
						offset = g.offset or 0,
					}
				end
			end
		end
		return g, origin, direction
	end
	local function resolveHitGeometry(actor, hit, trackPos)
		local s = effectiveTeleScale(actor)
		local g, geoSrc
		if hit.geo then
			local srcGeo = hit.geo
			local mode = hit.scaleMode or "world"
			if mode == "tele" then
				g = {
					shape = srcGeo.shape,
					range = (srcGeo.range or 10) * s,
					width = srcGeo.width and (srcGeo.width * s) or nil,
					angle = srcGeo.angle,
					offset = (srcGeo.offset or 0) * s,
				}
			elseif mode == "melee" then
				g = {
					shape = srcGeo.shape or "cone",
					range = math.max((srcGeo.range or 6) * s + 3.5, 8.5),
					angle = srcGeo.angle or 145,
					offset = (srcGeo.offset or 0) * s,
				}
			else
				g = {
					shape = srcGeo.shape,
					range = srcGeo.range,
					width = srcGeo.width,
					angle = srcGeo.angle,
					offset = srcGeo.offset or 0,
				}
			end
			geoSrc = "MOB_ANIM_DB"
		else
			g = parseCue(hit.telegraph, s)
			geoSrc = "CLIENT_TELEGRAPH_CUE"
			if not g then
				g = parseStrikeValue(hit, s)
				geoSrc = "MARKER_VALUE_GEO"
			end
		end
		local origin, direction
		g, origin, direction = applyLiveTeleOverrides(actor, g)
		-- Leap-to-circle skills: smoothly shift offset from landing telegraph to 0 as mob completes the leap
		if
			not origin
			and hit.chargeStart
			and hit.chargeEnd
			and g.shape == "circle"
			and g.offset
			and g.offset > 0
			and type(trackPos) == "number"
		then
			local prog = math.clamp((trackPos - hit.chargeStart) / math.max(hit.chargeEnd - hit.chargeStart, 0.05), 0, 1)
			g.offset = g.offset * (1 - prog)
		end
		return g, geoSrc, origin, direction
	end
	PE.resolveHitGeometry = resolveHitGeometry

	local function threatInside(item, eta)
		if item.attacker and not allowed(item.attacker) then
			return false
		end
		local m = getHRP()
		if not m then
			return false
		end
		local a = item.attacker and root(item.attacker) or nil
		local f = item.attacker and facing(item.attacker) or nil
		local origin = item.origin or (a and a.Position)
		local forward = item.direction or f or Vector3.new(0, 0, -1)
		if not origin then
			return false
		end
		local g = item.geometry
		if item.hitSpec and item.hitSpec.chargeStart and item.track and item.attacker and not item.origin then
			g = resolveHitGeometry(item.attacker, item.hitSpec, item.track.TimePosition)
		end
		local horizon = S.parry.predictVel and math.clamp(eta, 0, 0.16) or 0
		local right = Vector3.new(-forward.Z, 0, forward.X)
		local delta = m.Position + m.AssemblyLinearVelocity * horizon - origin
		if not item.origin and a then
			delta = delta - a.AssemblyLinearVelocity * horizon
		end
		if delta.Magnitude > (S.parry.range or 26) + ((g and g.range) or 0) then
			return false
		end
		if S.parry.hitboxCheck == false then
			return math.abs(delta.Y) <= (S.parry.verticalTolerance or 8)
		end
		return inside(g, delta:Dot(forward), delta:Dot(right), delta.Y, S.parry.hitboxPadding or 1)
	end
	local function enqueue(state, hit, index)
		local doneKey = hit.castKey and (hit.castKey .. ":" .. tostring(index)) or index
		if not S.parry.enabled or state.done[doneKey] then
			return
		end
		local g, geoSrc, origin, direction = resolveHitGeometry(state.actor, hit, state.track.TimePosition)
		local speed = state.track.Speed
		if speed <= 0 then
			return
		end
		local flight = 0
		if hit.projSpeed and hit.projSpeed > 0 then
			local a, m = root(state.actor), getHRP()
			if a and m then
				local d = (m.Position - a.Position).Magnitude
				if d > 8 then
					flight = math.clamp((d - 6) / hit.projSpeed, 0, 0.35)
				end
			end
		end
		local eta = (hit.at - state.track.TimePosition) / speed + flight
		if eta < -0.025 then
			return
		end
		-- Cancel any prior learned/fallback placeholder for this track now that verified hit data is active
		for i = #PE.pending, 1, -1 do
			local ex = PE.pending[i]
			if ex.track == state.track and ex.strike == "fb" then
				ex.cancelled = true
			end
		end
		local key = tostring(state.serial) .. "|" .. tostring(doneKey)
		local item = enqueueThreat({
			attacker = state.actor,
			track = state.track,
			animId = state.id,
			animName = state.name,
			attackId = key,
			laneKey = key,
			hitAt = os.clock() + eta,
			priority = (geoSrc == "CLIENT_TELEGRAPH_CUE" or geoSrc == "MOB_ANIM_DB") and 3 or 2,
			hasGroundGeo = true,
			range = g.range,
			source = state.name .. ":" .. hit.marker,
			actionType = hit.actionType or "Block",
			forceDodge = hit.forceDodge == true,
		})
		if item and item.attackId == key and not item.fromTelegraph then
			item.state, item.strike, item.markerAt = state, doneKey, hit.at
			item.geometry, item.geometrySource = g, geoSrc
			item.origin, item.direction = origin, direction
			item.hitSpec, item.projSpeed = hit, hit.projSpeed
		end
	end
	local function enqueueServerTelegraph(attacker, source, g, dur, origin, direction, actionType, forceDodge)
		if not S.parry.enabled or not g or not dur or dur <= 0 then
			return nil
		end
		local ts = tonumber(Workspace:GetAttribute("MobFxTimeScale"))
		if ts and ts > 0 then
			dur = dur * ts
		end
		local now = os.clock()
		local hitAt = now + dur
		local key = "tele|" .. tostring(attacker and attacker.Name or "world") .. "|" .. source .. "|" .. tostring(math.floor(hitAt * 10))
		local item = enqueueThreat({
			attacker = attacker,
			attackId = key,
			laneKey = origin and key or nil,
			fixedPos = origin ~= nil,
			hitAt = hitAt,
			priority = 4,
			fromTelegraph = true,
			hasGroundGeo = true,
			range = g.range,
			source = source,
			actionType = actionType or "Block",
			forceDodge = forceDodge == true,
		})
		if item then
			item.geometry = g
			item.geometrySource = "SERVER_TELEGRAPH"
			item.origin = origin
			item.direction = direction
		end
		return item
	end
	PE.enqueueServerTelegraph = enqueueServerTelegraph
	local function handleMobFxQ(model)
		local raw = model:GetAttribute("MobFxQ")
		if type(raw) ~= "string" or raw == "" then
			return
		end
		if not allowed(model) then
			return
		end
		local chunks = string.split(raw, ";")
		for i = 2, #chunks do
			local hName, payload = string.match(chunks[i], "^([^#]+)#(.*)$")
			if hName and payload then
				local p = string.split(payload, "|")
				if hName == "TelegraphAt" then
					local r, dur = tonumber(p[1]), tonumber(p[2])
					local x, y, z = tonumber(p[3]), tonumber(p[4]), tonumber(p[5])
					if r and r > 0 and dur and dur > 0 and x and y and z then
						enqueueServerTelegraph(
							model,
							owner(model) .. ":TelegraphAt",
							{ shape = "circle", range = r, offset = 0 },
							dur,
							Vector3.new(x, y, z),
							nil
						)
					end
				elseif hName == "TeleFollowAt" then
					local sh = p[1]
					local d1, d2, dur = tonumber(p[2]), tonumber(p[3]), tonumber(p[4])
					if dur and dur > 0 and d1 and d1 > 0 then
						local g
						if sh == "circle" then
							g = { shape = "circle", range = d1, offset = d2 or 0 }
						elseif sh == "lane" and d2 and d2 > 0 then
							g = { shape = "lane", range = d1, width = d2, offset = 0 }
						elseif sh == "cone" and d2 and d2 > 0 and d2 <= 360 then
							g = { shape = "cone", range = d1, angle = d2, offset = 0 }
						end
						if g then
							enqueueServerTelegraph(model, owner(model) .. ":TeleFollowAt", g, dur, nil, nil)
						end
					end
				elseif hName == "LaneAt" then
					local x1, y1, z1 = tonumber(p[1]), tonumber(p[2]), tonumber(p[3])
					local x2, y2, z2 = tonumber(p[4]), tonumber(p[5]), tonumber(p[6])
					local w, dur = tonumber(p[7]) or 10, tonumber(p[8]) or 0.7
					if x1 and y1 and z1 and x2 and y2 and z2 and dur > 0 then
						local flat = Vector3.new(x2 - x1, 0, z2 - z1)
						if flat.Magnitude >= 1 then
							enqueueServerTelegraph(
								model,
								owner(model) .. ":LaneAt",
								{ shape = "lane", range = flat.Magnitude, width = w, offset = 0 },
								dur,
								Vector3.new(x1, y1, z1),
								flat.Unit
							)
						end
					end
				elseif hName == "ConeAt" then
					local x, y, z = tonumber(p[1]), tonumber(p[2]), tonumber(p[3])
					local dx, dz = tonumber(p[4]), tonumber(p[5])
					local r, ang, dur = tonumber(p[6]) or 30, tonumber(p[7]) or 90, tonumber(p[8]) or 0.9
					if x and y and z and dx and dz and dur > 0 then
						local dir = Vector3.new(dx, 0, dz)
						if dir.Magnitude > 0.001 then
							enqueueServerTelegraph(
								model,
								owner(model) .. ":ConeAt",
								{ shape = "cone", range = r, angle = ang, offset = 0 },
								dur,
								Vector3.new(x, y, z),
								dir.Unit
							)
						end
					end
				elseif hName == "RingWaveAt" then
					local x, y, z = tonumber(p[1]), tonumber(p[2]), tonumber(p[3])
					local startR, endR, dur = tonumber(p[4]) or 2, tonumber(p[5]) or 20, tonumber(p[6]) or 0.8
					if x and y and z and dur > 0 and endR > startR then
						local origin = Vector3.new(x, y, z)
						local myHrp = getHRP()
						local hitDur = dur
						if myHrp and myHrp.Position then
							local flatD = Vector3.new(myHrp.Position.X - x, 0, myHrp.Position.Z - z).Magnitude
							hitDur = math.max(0.06, dur * math.clamp((flatD - startR) / math.max(endR - startR, 1), 0.05, 1))
						end
						enqueueServerTelegraph(
							model,
							owner(model) .. ":RingWaveAt",
							{ shape = "circle", range = endR, offset = 0 },
							hitDur,
							origin,
							nil,
							"Dodge",
							false
						)
					end
				elseif hName == "SlamAt" then
					local x, y, z = tonumber(p[1]), tonumber(p[2]), tonumber(p[3])
					local r = tonumber(p[4]) or 8
					if x and y and z and r > 0 then
						enqueueServerTelegraph(
							model,
							owner(model) .. ":SlamAt",
							{ shape = "circle", range = r, offset = 0 },
							0.08,
							Vector3.new(x, y, z),
							nil
						)
					end
				end
			end
		end
	end
	local function enqueueFallback(state)
		if not S.parry.enabled or state.done["fb"] or (PE.NON_STRIKE_IDS and PE.NON_STRIKE_IDS[state.id]) then
			return
		end
		local speed = state.track.Speed
		if speed <= 0 then
			return
		end
		local scale = effectiveTeleScale(state.actor)
		local ownerName = owner(state.actor)
		local castKey = state.actor:GetAttribute("MobCastKey")
		local learnedAt = PE.getLearnedMedian(ownerName, castKey, state.id)
		local targetAt, prio, geoSrc, isFb
		if learnedAt then
			targetAt = learnedAt
			prio = 2
			geoSrc = "EMPIRICAL_LEARNED"
			isFb = false
		else
			local isPlr = Players:GetPlayerFromCharacter(state.actor) ~= nil
			local entry = PE.animDb[state.id]
			if not isPlr and (not entry or (entry.category ~= "Weapons" and entry.category ~= "Skill")) then
				return
			end
			local len = state.track.Length
			if not len or len <= 0.1 then
				len = 0.55
			end
			targetAt = math.clamp(len * 0.42, 0.18, 0.55)
			prio = 1
			geoSrc = "PLAYER_FALLBACK"
			isFb = true
		end
		local eta = (targetAt - state.track.TimePosition) / speed
		if eta < -0.025 then
			return
		end
		local key = tostring(state.serial) .. "|fb"
		local g = { shape = "cone", range = 10.0 * scale, angle = 140, offset = 0 }
		local item = enqueueThreat({
			attacker = state.actor,
			track = state.track,
			animId = state.id,
			animName = state.name,
			attackId = key,
			laneKey = key,
			hitAt = os.clock() + eta,
			priority = prio,
			isFallback = isFb,
			hasGroundGeo = true,
			range = g.range,
			source = state.name .. ":" .. (isFb and "fb" or "cal"),
			actionType = "Block",
		})
		if item and item.attackId == key and not item.fromTelegraph then
			item.state, item.strike, item.markerAt = state, "fb", targetAt
			item.geometry, item.geometrySource = g, geoSrc
		end
	end
	local function hookTrack(model, track)
		if tracks[track] or not track.Animation then
			return
		end
		local prio = track.Priority
		if prio == Enum.AnimationPriority.Core or prio == Enum.AnimationPriority.Idle or prio == Enum.AnimationPriority.Movement then
			return
		end
		local id = PE.extractAnimDigits(track.Animation.AnimationId)
		if not id or id == "0" or (PE.NON_STRIKE_IDS and PE.NON_STRIKE_IDS[id]) then
			return
		end
		local hasKnownTiming = PE.MOB_ANIM_DB and PE.MOB_ANIM_DB[id] ~= nil
		if not hasKnownTiming and PE.passiveIds and PE.passiveIds[id] then
			return
		end
		local entry = PE.animDb[id]
		if not entry then
			local trackName = tostring(track.Name or "")
			local animName = tostring(track.Animation.Name or "")
			if not hasKnownTiming and PE.isPassiveAnimName and (PE.isPassiveAnimName(trackName) or PE.isPassiveAnimName(animName)) then
				PE.passiveIds[id] = true
				return
			end
			local resolvedName = (trackName ~= "" and trackName ~= "Animation") and trackName or (animName ~= "" and animName or "Attack")
			local isPlr = Players:GetPlayerFromCharacter(model) ~= nil
			if
				not isPlr
				and model.Parent ~= Workspace:FindFirstChild("Mobs")
				and model:GetAttribute("NPC") ~= true
				and model:GetAttribute("AddonBoss") ~= true
			then
				return
			end
			entry = { name = resolvedName, owner = owner(model), category = isPlr and "Weapons" or "Mobs" }
		end
		PE.nextTrackId = PE.nextTrackId + 1
		local state = {
			serial = PE.nextTrackId,
			actor = model,
			track = track,
			id = id,
			name = entry.name,
			startedAt = os.clock(),
			done = {},
			conns = {},
			lastPos = track.TimePosition,
		}
		tracks[track] = state
		PE.activeAnims[model] = state
		PE.requestClip(id)
		if S.parry.recording then
			PE.capture("ANIM_START", context(state))
			local markerNames = { Telegraph = true, ChargeStart = true, ChargeEnd = true }
			for marker in pairs(PE.STRIKE_MARKERS) do
				markerNames[marker] = true
			end
			for marker in pairs(markerNames) do
				local markerName = marker
				state.conns[#state.conns + 1] = track:GetMarkerReachedSignal(markerName):Connect(function(value)
					local c = context(state)
					c.marker, c.value = markerName, value
					PE.capture("MARKER", c)
				end)
			end
		end
		state.conns[#state.conns + 1] = track.Stopped:Connect(function()
			PE.capture("ANIM_STOP", context(state))
			for _, c in ipairs(state.conns) do
				c:Disconnect()
			end
			tracks[track] = nil
			if PE.activeAnims[model] == state then
				PE.activeAnims[model] = nil
			end
		end)
	end
	local function unhookModel(model)
		local bucket = models[model]
		if bucket then
			for _, c in ipairs(bucket.conns) do
				c:Disconnect()
			end
			models[model] = nil
		end
		for track, state in pairs(tracks) do
			if state.actor == model then
				for _, c in ipairs(state.conns) do
					c:Disconnect()
				end
				tracks[track] = nil
			end
		end
		PE.activeAnims[model] = nil
	end
	local function hookModel(model)
		if not model:IsA("Model") or model == getChar() or models[model] then
			return
		end
		local bucket = { conns = {}, animators = {} }
		models[model] = bucket
		local function bind(a)
			if not a:IsA("Animator") or bucket.animators[a] then
				return
			end
			bucket.animators[a] = true
			bucket.conns[#bucket.conns + 1] = a.AnimationPlayed:Connect(function(t)
				hookTrack(model, t)
			end)
			for _, t in ipairs(a:GetPlayingAnimationTracks()) do
				hookTrack(model, t)
			end
		end
		for _, a in ipairs(model:GetDescendants()) do
			bind(a)
		end
		bucket.conns[#bucket.conns + 1] = model.DescendantAdded:Connect(bind)
		for _, attribute in ipairs({ "MobCastAt", "MobTeleFol", "MobTeleOv", "MobTeleAt", "MobFxQ" }) do
			local key = attribute
			bucket.conns[#bucket.conns + 1] = model:GetAttributeChangedSignal(key):Connect(function()
				if key == "MobFxQ" then
					handleMobFxQ(model)
				end
				PE.capture("CAST_OR_TELEGRAPH", {
					actor = model.Name,
					owner = owner(model),
					castKey = model:GetAttribute("MobCastKey"),
					field = key,
					value = model:GetAttribute(key),
					position = vec(getModelPos(model)),
				})
			end)
		end
		if model.Name == "BeastforgeTitan" or model:GetAttribute("BT_Move") ~= nil or model:GetAttribute("BT_MoveN") ~= nil then
			local lastMoveStamp = nil
			local function handleTitanMove()
				if not S.parry.enabled or not allowed(model) then
					return
				end
				local mv = model:GetAttribute("BT_Move")
				if type(mv) ~= "string" or mv == "" then
					return
				end
				local mvN = model:GetAttribute("BT_MoveN")
				local mvT = tonumber(model:GetAttribute("BT_MoveT"))
				local stamp = tostring(mv) .. "|" .. tostring(mvN or mvT or "")
				if lastMoveStamp == stamp then
					return
				end
				lastMoveStamp = stamp
				local spd = math.max(tonumber(model:GetAttribute("BT_Speed")) or 1, 0.25)
				local elapsed = 0
				if mvT and Workspace and type(Workspace.GetServerTimeNow) == "function" then
					elapsed = math.max(0, Workspace:GetServerTimeNow() - mvT)
				end
				local function rem(baseSec)
					return math.max(0.05, (baseSec / spd) - elapsed)
				end
				local yaw = tonumber(model:GetAttribute("BT_Yaw"))
				local dir = yaw and Vector3.new(math.sin(yaw), 0, -math.cos(yaw)) or facing(model)
				if mv == "sweep" then
					enqueueServerTelegraph(
						model,
						"BeastforgeTitan:sweep",
						{ shape = "cone", range = 64, angle = 220, offset = 0 },
						rem(1.55),
						nil,
						dir,
						"Block",
						false
					)
				elseif mv == "crush" then
					enqueueServerTelegraph(
						model,
						"BeastforgeTitan:crush",
						{ shape = "circle", range = 46, offset = 0 },
						rem(1.35),
						nil,
						dir,
						"Dodge",
						true
					)
					enqueueServerTelegraph(
						model,
						"BeastforgeTitan:crush_wave",
						{ shape = "circle", range = 62, offset = 0 },
						rem(1.35) + 0.65,
						getModelPos(model),
						nil,
						"Dodge",
						true
					)
				elseif mv == "snag" then
					enqueueServerTelegraph(
						model,
						"BeastforgeTitan:snag",
						{ shape = "cone", range = 115, angle = 110, offset = 0 },
						rem(0.6),
						nil,
						dir,
						"Block",
						false
					)
					enqueueServerTelegraph(
						model,
						"BeastforgeTitan:snag_punch",
						{ shape = "circle", range = 16, offset = 0 },
						rem(1.45),
						nil,
						dir,
						"Block",
						false
					)
				elseif mv == "roar" then
					enqueueServerTelegraph(
						model,
						"BeastforgeTitan:roar",
						{ shape = "circle", range = 46, offset = 0 },
						rem(0.8),
						nil,
						nil,
						"Block",
						false
					)
				elseif mv == "quake" then
					enqueueServerTelegraph(
						model,
						"BeastforgeTitan:quake",
						{ shape = "circle", range = 72, offset = 0 },
						rem(1.1),
						getModelPos(model),
						nil,
						"Dodge",
						true
					)
				elseif mv == "crash" then
					enqueueServerTelegraph(
						model,
						"BeastforgeTitan:crash",
						{ shape = "circle", range = 70, offset = 0 },
						rem(3.8),
						getModelPos(model),
						nil,
						"Dodge",
						true
					)
				elseif mv == "barrage" then
					enqueueServerTelegraph(
						model,
						"BeastforgeTitan:barrage",
						{ shape = "circle", range = 14, offset = 0 },
						rem(1.6),
						getHRP() and getHRP().Position or getModelPos(model),
						nil,
						"Dodge",
						true
					)
				end
			end
			bucket.conns[#bucket.conns + 1] = model:GetAttributeChangedSignal("BT_MoveN"):Connect(handleTitanMove)
			if model:GetAttribute("BT_MoveN") == nil then
				bucket.conns[#bucket.conns + 1] = model:GetAttributeChangedSignal("BT_Move"):Connect(handleTitanMove)
			end
		end
	end
	local function hookFolder(folder, recursive)
		if folders[folder] then
			return
		end
		folders[folder] = true
		if recursive then
			for _, d in ipairs(folder:GetDescendants()) do
				if d:IsA("Model") and (d:GetAttribute("AddonBoss") == true or d:GetAttribute("NPC") == true or d:FindFirstChildOfClass("Humanoid")) then
					hookModel(d)
				end
			end
			regConn(folder.DescendantAdded:Connect(function(d)
				if d:IsA("Model") and (d:GetAttribute("AddonBoss") == true or d:GetAttribute("NPC") == true or d:FindFirstChildOfClass("Humanoid")) then
					hookModel(d)
				end
			end))
			regConn(folder.DescendantRemoving:Connect(function(d)
				if models[d] then
					unhookModel(d)
				end
			end))
		else
			for _, m in ipairs(folder:GetChildren()) do
				hookModel(m)
			end
			regConn(folder.ChildAdded:Connect(hookModel))
			regConn(folder.ChildRemoved:Connect(unhookModel))
		end
	end
	for _, name in ipairs({ "Mobs", "Characters", "EldforgeAddonsTrials" }) do
		local f = Workspace:FindFirstChild(name)
		if f then
			hookFolder(f, name == "EldforgeAddonsTrials")
		end
	end
	local titanModel = Workspace:FindFirstChild("BeastforgeTitan")
	if titanModel then
		hookModel(titanModel)
	end
	regConn(Workspace.ChildAdded:Connect(function(f)
		if f.Name == "Mobs" or f.Name == "Characters" or f.Name == "EldforgeAddonsTrials" then
			hookFolder(f, f.Name == "EldforgeAddonsTrials")
		elseif f.Name == "BeastforgeTitan" then
			hookModel(f)
		end
	end))
	local function recordImpact(kind, amount)
		local candidates = {}
		for _, state in pairs(tracks) do
			if state.track.IsPlaying and allowed(state.actor) then
				local c = context(state)
				if c.dist and c.dist <= (S.parry.range or 26) then
					candidates[#candidates + 1] = c
				end
			end
		end
		PE.capture(kind, {
			amount = amount,
			candidates = candidates,
			ambiguous = #candidates ~= 1,
			health = getHum() and getHum().Health,
			localPosition = vec(getHRP() and getHRP().Position),
			pingMs = PE.lastPingMs,
		})
		-- Data remain empirical, never treated as exact server hitbox boundaries.
		if #candidates == 1 and (kind == "PERFECT_BLOCK" or S.parry.learnFromHits and kind == "DAMAGE") then
			local c = candidates[1]
			if c.tPos and c.tPos > 0.05 then
				local key = c.owner .. "|" .. tostring(c.castKey or "") .. "|" .. c.animId
				local sample = PE.learned[key]
				if not sample then
					sample = { values = {}, source = "EMPIRICAL_OBSERVATION", serverVerified = false }
					PE.learned[key] = sample
					PE.learnedCount = PE.learnedCount + 1
				end
				if #sample.values < 20 then
					table.insert(sample.values, c.tPos)
					PE.calDirty = true
				end
			end
		end
		local cand = candidates[1]
		local dMs = nil
		if PE.lastDefendCtx and (os.clock() - PE.lastDefendCtx.at) < 1.2 and type(PE.lastDefendCtx.impactAt) == "number" then
			dMs = (os.clock() - PE.lastDefendCtx.impactAt) * 1000
		end
		PE.pushLog(
			kind == "DAMAGE" and "HIT" or kind,
			cand and cand.owner or "LocalPlayer",
			cand and cand.castKey or kind,
			{
				animId = cand and cand.animId or "-",
				tPos = cand and cand.tPos or nil,
				tLen = cand and cand.tLen or nil,
				dist = cand and cand.dist or nil,
				deltaMs = dMs,
				note = tostring(amount or "") .. " cand=" .. #candidates,
			}
		)
	end
	local function watchHealth(char)
		releaseBlock()
		table.clear(PE.pending)
		if healthConn then
			healthConn:Disconnect()
			healthConn = nil
		end
		task.spawn(function()
			local h = char:WaitForChild("Humanoid", 5)
			if not h or not isAliveEpoch() or getChar() ~= char then
				return
			end
			local previous = h.Health
			healthConn = h.HealthChanged:Connect(function(hp)
				if hp < previous then
					recordImpact("DAMAGE", previous - hp)
				end
				previous = hp
			end)
		end)
	end
	if getChar() then
		watchHealth(getChar())
	end
	regConn(LocalPlayer.CharacterAdded:Connect(watchHealth))
	local events = getEvents()
	if events and events.Client then
		regConn(events.Client:Connect(function(kind, path, target)
			if kind ~= "Effects" or type(path) ~= "string" or target ~= getChar() then
				return
			end
			if path:find("PerfectBlock", 1, true) then
				lastPerfectBlockAt = os.clock()
				lastPerfectBlockAttacker = PE.lastDefendCtx and PE.lastDefendCtx.attacker or nil
				PE.recordOutcome(nil, "PERFECT_BLOCK")
				recordImpact("PERFECT_BLOCK")
			elseif path:find("PerfectDodge", 1, true) then
				PE.recordOutcome(nil, "PERFECT_DODGE")
				recordImpact("PERFECT_DODGE")
			elseif path:find("BreakBlock", 1, true) then
				PE.recordOutcome(nil, "MISS")
				recordImpact("GUARD_BREAK")
			end
		end))
	end
	local addon = getAddonRemote("AddonFx")
	if addon then
		local function findNearestAddonBoss(pos)
			if typeof(pos) ~= "Vector3" then
				return nil
			end
			local best, bestD = nil, 250
			for _, m in ipairs(CollectionService:GetTagged("AddonBoss")) do
				if m:IsA("Model") and m:GetAttribute("AddonBossDead") ~= true and allowed(m) then
					local p = getModelPos(m)
					if p then
						local d = (p - pos).Magnitude
						if d < bestD then
							best, bestD = m, d
						end
					end
				end
			end
			return best
		end
		regConn(addon.OnClientEvent:Connect(function(kind, actor, sub, data)
			if kind ~= "Skill" or actor ~= "Boss" or type(data) ~= "table" then
				return
			end
			local fields = {
				sub = sub,
				castId = data.castId,
				position = vec(data.position or data.from),
				duration = data.duration,
				radius = data.radius,
				length = data.length or data.len,
				width = data.width,
			}
			PE.capture("ADDON_BOSS_CUE", fields)
			if not S.parry.enabled then
				return
			end
			local dur = math.max(0.3, tonumber(data.duration) or 1)
			if sub == "warn" and typeof(data.position) == "Vector3" then
				local r = tonumber(data.radius) or 6
				enqueueServerTelegraph(
					findNearestAddonBoss(data.position),
					"AddonBoss:warn",
					{ shape = "circle", range = r, offset = 0 },
					dur,
					data.position,
					nil
				)
			elseif sub == "warn_cone" and typeof(data.position) == "Vector3" and typeof(data.dir) == "Vector3" then
				local dir = Vector3.new(data.dir.X, 0, data.dir.Z)
				if dir.Magnitude > 0.01 then
					enqueueServerTelegraph(
						findNearestAddonBoss(data.position),
						"AddonBoss:warn_cone",
						{
							shape = "cone",
							range = tonumber(data.range) or 8,
							angle = math.clamp(tonumber(data.angle) or 90, 10, 340),
							offset = 0,
						},
						dur,
						data.position,
						dir.Unit
					)
				end
			elseif sub == "warn_line" and typeof(data.from) == "Vector3" and typeof(data.to) == "Vector3" then
				local flat = Vector3.new(data.to.X - data.from.X, 0, data.to.Z - data.from.Z)
				if flat.Magnitude >= 0.5 then
					enqueueServerTelegraph(
						findNearestAddonBoss(data.from),
						"AddonBoss:warn_line",
						{ shape = "lane", range = flat.Magnitude, width = tonumber(data.width) or 3, offset = 0 },
						dur,
						data.from,
						flat.Unit
					)
				end
			end
		end))
	end
	regConn(UserInputService.InputBegan:Connect(function(input, processed)
		if input.KeyCode == Enum.KeyCode.F then
			manualF = true
			releaseFace()
			PE.capture("MANUAL_GUARD", { pressed = true })
		end
		if input.KeyCode == Enum.KeyCode.F6 and not processed and not UserInputService:GetFocusedTextBox() then
			S.parry.enabled = not S.parry.enabled
			local toggle = ClientCtx.Library.Toggles and ClientCtx.Library.Toggles.ParryEnabled
			if toggle and type(toggle.SetValue) == "function" then
				toggle:SetValue(S.parry.enabled)
			end
		end
	end))
	regConn(UserInputService.InputEnded:Connect(function(input)
		if input.KeyCode == Enum.KeyCode.F then
			manualF = false
			PE.capture("MANUAL_GUARD", { pressed = false })
		end
	end))
	-- 3D LIVE TIMING BOUNDS VISUALIZER (True 3D Cylinder, Box, and Multi-Slice Wedge Sector Prism)
	local vizFolder, vizParts, vizWedges, vizLabels = nil, {}, {}, {}
	local function clearHitboxViz()
		PE.vizCount = 0
		if vizFolder then
			pcall(function() vizFolder:Destroy() end)
			vizFolder = nil
		end
		table.clear(vizParts)
		table.clear(vizWedges)
		table.clear(vizLabels)
	end
	PE.clearHitboxViz = clearHitboxViz

	local function ensureVizFolder()
		local cam = Workspace.CurrentCamera
		if not cam then return nil end
		if vizFolder and vizFolder.Parent == cam then return vizFolder end
		local ex = cam:FindFirstChild("ClientBoundsViz")
		if ex then pcall(function() ex:Destroy() end) end
		vizFolder = Instance.new("Folder")
		vizFolder.Name = "ClientBoundsViz"
		vizFolder.Parent = cam
		table.clear(vizParts)
		table.clear(vizWedges)
		table.clear(vizLabels)
		return vizFolder
	end

	local function acquireVizPart(idx, shapeEnum, cf, size, color, trans, materialEnum, showBoxOutline)
		local folder = ensureVizFolder()
		if not folder then return nil end
		local p = vizParts[idx]
		if not p or not p.Parent then
			p = Instance.new("Part")
			p.Name = "HB_" .. tostring(idx)
			p.Anchored = true
			p.CanCollide = false
			p.CanTouch = false
			p.CanQuery = false
			p.CastShadow = false
			p.TopSurface = Enum.SurfaceType.Smooth
			p.BottomSurface = Enum.SurfaceType.Smooth
			local sb = Instance.new("SelectionBox")
			sb.Name = "Outline"
			sb.LineThickness = 0.035
			sb.SurfaceTransparency = 1
			sb.Adornee = p
			sb.Parent = p
			p.Parent = folder
			vizParts[idx] = p
		end
		if p.Shape ~= shapeEnum then p.Shape = shapeEnum end
		local mat = materialEnum or Enum.Material.SmoothPlastic
		if p.Material ~= mat then p.Material = mat end
		p.Size = size
		p.CFrame = cf
		p.Color = color
		p.Transparency = trans
		local sb = p:FindFirstChild("Outline")
		if sb then
			if showBoxOutline then
				sb.Color3 = color
				sb.Transparency = 0.15
			else
				sb.Transparency = 1
			end
		end
		return p
	end

	local function acquireVizWedge(idx, cf, size, color, trans)
		local folder = ensureVizFolder()
		if not folder then return nil end
		local w = vizWedges[idx]
		if not w or not w.Parent then
			w = Instance.new("WedgePart")
			w.Name = "HBW_" .. tostring(idx)
			w.Anchored = true
			w.CanCollide = false
			w.CanTouch = false
			w.CanQuery = false
			w.CastShadow = false
			w.Material = Enum.Material.SmoothPlastic
			w.TopSurface = Enum.SurfaceType.Smooth
			w.BottomSurface = Enum.SurfaceType.Smooth
			w.Parent = folder
			vizWedges[idx] = w
		end
		w.Size = size
		w.CFrame = cf
		w.Color = color
		w.Transparency = trans
		return w
	end

	local function rotateFlatY(v, ang)
		local c, s = math.cos(ang), math.sin(ang)
		return Vector3.new(v.X * c + v.Z * s, 0, -v.X * s + v.Z * c)
	end

	local function acquireVizLabel(idx, worldPos, text, color)
		local folder = ensureVizFolder()
		if not folder then return nil end
		local h = vizLabels[idx]
		if not h or not h.Parent then
			h = Instance.new("Part")
			h.Name = "HBL_" .. tostring(idx)
			h.Anchored = true
			h.CanCollide = false
			h.CanTouch = false
			h.CanQuery = false
			h.CastShadow = false
			h.Transparency = 1
			h.Size = Vector3.new(0.2, 0.2, 0.2)
			local bb = Instance.new("BillboardGui")
			bb.Name = "Tag"
			bb.Size = UDim2.fromOffset(240, 24)
			bb.StudsOffset = Vector3.new(0, 2.4, 0)
			bb.AlwaysOnTop = true
			bb.MaxDistance = 140
			local lbl = Instance.new("TextLabel")
			lbl.Name = "Txt"
			lbl.BackgroundColor3 = Color3.fromRGB(12, 14, 20)
			lbl.BackgroundTransparency = 0.35
			lbl.Size = UDim2.fromScale(1, 1)
			lbl.Font = Enum.Font.GothamBold
			lbl.TextSize = 11
			lbl.TextStrokeTransparency = 0.4
			lbl.Parent = bb
			local cor = Instance.new("UICorner")
			cor.CornerRadius = UDim.new(0, 4)
			cor.Parent = lbl
			bb.Parent = h
			h.Parent = folder
			vizLabels[idx] = h
		end
		h.Position = worldPos
		local bb = h:FindFirstChild("Tag")
		local lbl = bb and bb:FindFirstChild("Txt")
		if bb and lbl then
			bb.Enabled = true
			lbl.Text = text
			lbl.TextColor3 = color
		end
		return h
	end

	local function renderHitboxVisualizer(now)
		if not S.parry.visualizer then
			if vizFolder then clearHitboxViz() end
			return
		end
		local myHrp = getHRP()
		if not myHrp then
			if vizFolder then clearHitboxViz() end
			return
		end
		local entries = {}
		local seenTracks = {}
		for _, item in ipairs(PE.pending) do
			if not item.cancelled and item.geometry and (not item.attacker or allowed(item.attacker)) then
				local eta = item.hitAt - now
				if eta >= -0.05 and eta <= 2.4 then
					if item.track then seenTracks[item.track] = true end
					local g = item.geometry
					if item.hitSpec and item.hitSpec.chargeStart and item.track and item.attacker and not item.origin then
						g = resolveHitGeometry(item.attacker, item.hitSpec, item.track.TimePosition)
					end
					table.insert(entries, {
						attacker = item.attacker,
						origin = item.origin,
						direction = item.direction,
						geometry = g,
						eta = eta,
						label = tostring(item.source or item.animName or "Attack"),
					})
				end
			end
		end
		for track, state in pairs(tracks) do
			if not seenTracks[track] and track.IsPlaying and track.Speed > 0 and allowed(state.actor) then
				local overrideHits = PE.getBossOverrideHits and PE.getBossOverrideHits(state.id, state.actor)
				local clip = PE.clips[state.id]
				local hitList = (overrideHits and #overrideHits > 0 and overrideHits) or (clip and clip.hits and #clip.hits > 0 and clip.hits)
				if hitList then
					for _, hit in ipairs(hitList) do
						local eta = (hit.at - track.TimePosition) / track.Speed
						if eta >= -0.05 and eta <= 2.4 then
							local g, _, origin, direction = resolveHitGeometry(state.actor, hit, track.TimePosition)
							if g then
								table.insert(entries, {
									attacker = state.actor,
									origin = origin,
									direction = direction,
									geometry = g,
									eta = eta,
									label = state.name .. ":" .. hit.marker,
								})
							end
						end
					end
				end
			end
		end

		local pIdx, wIdx, lIdx = 0, 0, 0
		local pad = tonumber(S.parry.hitboxPadding) or 0.5
		local maxVisRange = (S.parry.range or 32) + 25
		local drawCap = math.min(#entries, 10)
		local neonMat = Enum.Material.Neon
		local solidMat = Enum.Material.SmoothPlastic
		for i = 1, drawCap do
			local e = entries[i]
			local a = e.attacker and root(e.attacker) or nil
			local f = e.attacker and facing(e.attacker) or nil
			local origin = e.origin or (a and a.Position)
			local forward = e.direction or f or Vector3.new(0, 0, -1)
			if origin and forward then
				local dist = (myHrp.Position - origin).Magnitude
				local g = e.geometry
				if dist <= maxVisRange + (g.range or 0) then
					local right = Vector3.new(-forward.Z, 0, forward.X)
					local delta = myHrp.Position - origin
					local halfH = resolveHitHalfHeight(g)
					local fullH = halfH * 2
					local inHitbox = S.parry.hitboxCheck == false and (math.abs(delta.Y) <= halfH and dist <= (g.range or 0) + pad)
						or inside(g, delta:Dot(forward), delta:Dot(right), delta.Y, pad)
					local color = inHitbox and Color3.fromRGB(255, 65, 65)
						or (e.eta <= 0.45 and Color3.fromRGB(255, 175, 45) or Color3.fromRGB(60, 235, 130))
					local r = math.max(1, (g.range or 6) + pad)
					local off = g.offset or 0
					local botY = origin.Y - halfH + 0.08
					local topY = origin.Y + halfH - 0.08

					if g.shape == "circle" then
						-- True 3D Cylinder volume + crisp Neon bottom/top footprint rings (no square SelectionBox)
						local center = origin + forward * off
						local cylRot = CFrame.Angles(0, 0, math.rad(90))
						pIdx = pIdx + 1
						acquireVizPart(pIdx, Enum.PartType.Cylinder, CFrame.new(center) * cylRot, Vector3.new(fullH, r * 2, r * 2), color, 0.80, solidMat, false)
						pIdx = pIdx + 1
						acquireVizPart(pIdx, Enum.PartType.Cylinder, CFrame.new(center.X, botY, center.Z) * cylRot, Vector3.new(0.14, r * 2, r * 2), color, 0.45, neonMat, false)
						pIdx = pIdx + 1
						acquireVizPart(pIdx, Enum.PartType.Cylinder, CFrame.new(center.X, topY, center.Z) * cylRot, Vector3.new(0.10, r * 2, r * 2), color, 0.65, neonMat, false)
					elseif g.shape == "lane" then
						-- True 3D Box prism matching exact width, length, and 3D height + ground strip
						local w = (g.width or 6) + pad * 2
						local laneLen = math.max(1, (g.range or 10) + pad * 2)
						local center = origin + forward * (off + ((g.range or 10) * 0.5))
						local boxCF = CFrame.lookAt(center, center + forward)
						pIdx = pIdx + 1
						acquireVizPart(pIdx, Enum.PartType.Block, boxCF, Vector3.new(w, fullH, laneLen), color, 0.80, solidMat, true)
						local botCenter = Vector3.new(center.X, botY, center.Z)
						pIdx = pIdx + 1
						acquireVizPart(pIdx, Enum.PartType.Block, CFrame.lookAt(botCenter, botCenter + forward), Vector3.new(w, 0.14, laneLen), color, 0.45, neonMat, false)
					else
						-- True 3D Multi-Slice Sector Prism using paired right-angle WedgeParts + Neon boundary edges
						local coneOrigin = origin + forward * off
						local angDeg = math.clamp(g.angle or 135, 15, 350)
						local halfAng = math.rad(angDeg * 0.5)
						local slices = math.clamp(math.ceil(angDeg / 32), 2, 8)
						local sliceAng = (halfAng * 2) / slices
						local halfSlice = sliceAng * 0.5
						local segLen = r * math.cos(halfSlice)
						local segHalfW = r * math.sin(halfSlice)
						local botOrigin = Vector3.new(coneOrigin.X, botY, coneOrigin.Z)

						for sIdx = 1, slices do
							local a0 = -halfAng + (sIdx - 1) * sliceAng
							local a1 = a0 + sliceAng
							local am = (a0 + a1) * 0.5
							local sDir = rotateFlatY(forward, am)
							local sRight = Vector3.new(-sDir.Z, 0, sDir.X)

							-- Right wedge half (O -> M -> B)
							local posR = coneOrigin + sDir * (segLen * 0.5) + sRight * (segHalfW * 0.5)
							wIdx = wIdx + 1
							acquireVizWedge(wIdx, CFrame.fromMatrix(posR, Vector3.yAxis, sRight, sDir), Vector3.new(fullH, segHalfW, segLen), color, 0.80)

							-- Left wedge half (O -> M -> A)
							local posL = coneOrigin + sDir * (segLen * 0.5) - sRight * (segHalfW * 0.5)
							wIdx = wIdx + 1
							acquireVizWedge(wIdx, CFrame.fromMatrix(posL, -Vector3.yAxis, -sRight, sDir), Vector3.new(fullH, segHalfW, segLen), color, 0.80)

							-- Outer arc Neon edge at base
							local ptA = botOrigin + rotateFlatY(forward, a0) * r
							local ptB = botOrigin + rotateFlatY(forward, a1) * r
							local chord = ptB - ptA
							if chord.Magnitude > 0.05 then
								local mid = (ptA + ptB) * 0.5
								pIdx = pIdx + 1
								acquireVizPart(pIdx, Enum.PartType.Block, CFrame.lookAt(mid, ptB), Vector3.new(0.16, 0.16, chord.Magnitude), color, 0.25, neonMat, false)
							end
						end

						-- Left & right radial Neon edge rails at base
						if angDeg < 350 then
							for _, edgeAng in ipairs({ -halfAng, halfAng }) do
								local eDir = rotateFlatY(forward, edgeAng)
								local railMid = botOrigin + eDir * (r * 0.5)
								pIdx = pIdx + 1
								acquireVizPart(pIdx, Enum.PartType.Block, CFrame.lookAt(railMid, railMid + eDir), Vector3.new(0.16, 0.16, r), color, 0.25, neonMat, false)
							end
						end
					end

					lIdx = lIdx + 1
					local msLeft = math.max(0, math.floor((e.eta or 0) * 1000))
					local tag = ("%s | %s r%.0f h%.0f | %dms | %s"):format(e.label, g.shape, r, fullH, msLeft, inHitbox and "IN" or "OUT")
					acquireVizLabel(lIdx, Vector3.new(origin.X, origin.Y + halfH + 1.2, origin.Z), tag, color)
				end
			end
		end
		PE.vizCount = lIdx
		for k = pIdx + 1, #vizParts do
			local p = vizParts[k]
			if p and p.Parent then
				p.Transparency = 1
				local sb = p:FindFirstChild("Outline")
				if sb then sb.Transparency = 1 end
			end
		end
		for k = wIdx + 1, #vizWedges do
			local w = vizWedges[k]
			if w and w.Parent then
				w.Transparency = 1
			end
		end
		for k = lIdx + 1, #vizLabels do
			local h = vizLabels[k]
			local bb = h and h:FindFirstChild("Tag")
			if bb then bb.Enabled = false end
		end
	end

	local vizWasActive = false
	regConn(RunService.RenderStepped:Connect(function()
		local wantViz = S.parry.visualizer == true
		if not wantViz and not vizWasActive and not faceTarget then
			return
		end
		local now = os.clock()
		if wantViz or vizWasActive then
			renderHitboxVisualizer(now)
			vizWasActive = wantViz
		end
		if not faceTarget then
			return
		end
		if manualF or not S.parry.enabled or now >= faceUntil then
			releaseFace()
			return
		end
		local r, a = getHRP(), root(faceTarget)
		if not r or not a then
			releaseFace()
			return
		end
		local look = Vector3.new(a.Position.X, r.Position.Y, a.Position.Z)
		if (look - r.Position).Magnitude > 0.1 then
			r.CFrame = CFrame.lookAt(r.Position, look)
		end
	end))
	local nextSample = 0
	regConn(RunService.Heartbeat:Connect(function()
		if not isAliveEpoch() then
			return
		end
		local parryOn = S.parry.enabled == true
		local recordOn = S.parry.recording == true
		if not parryOn and not recordOn and not blockUID and #PE.pending == 0 then
			return
		end
		local now = os.clock()
		if blockUID and (not parryOn or now >= releaseAt or blockChar ~= getChar()) then
			releaseBlock()
		end
		local doSample = recordOn and now >= nextSample
		if not parryOn and not doSample and #PE.pending == 0 then
			return
		end
		local observedPing = parryOn and ping() or 0
		local net = (parryOn and S.parry.pingComp) and observedPing or 0
		for track, state in pairs(tracks) do
			if track.IsPlaying and allowed(state.actor) then
				if parryOn then
					if track.TimePosition + 0.05 < state.lastPos then
						table.clear(state.done)
					end
					state.lastPos = track.TimePosition
					local castKey = state.actor:GetAttribute("MobCastKey")
					if state.resolvedHits == nil or state.resolvedCastKey ~= castKey then
						state.resolvedCastKey = castKey
						state.resolvedHits = (PE.getBossOverrideHits and PE.getBossOverrideHits(state.id, state.actor)) or false
					end
					local overrideHits = state.resolvedHits or nil
					local clip = (not overrideHits) and PE.clips[state.id] or nil
					if overrideHits and #overrideHits > 0 then
						for i, hit in ipairs(overrideHits) do
							enqueue(state, hit, i)
						end
					elseif clip and clip.hits and #clip.hits > 0 then
						for i, hit in ipairs(clip.hits) do
							enqueue(state, hit, i)
						end
					else
						enqueueFallback(state)
					end
				end
				if doSample then
					local c = context(state)
					if c.dist and c.dist <= S.parry.range then
						PE.capture("TRACK_SAMPLE", c)
					end
				end
			end
		end
		if doSample then
			nextSample = now + 0.05
		end
		if #PE.pending == 0 then
			return
		end
		local chosen
		for i = #PE.pending, 1, -1 do
			local item = PE.pending[i]
			if item.track and item.markerAt and item.track.Speed > 0 then
				local flight = 0
				if item.projSpeed and item.projSpeed > 0 and item.attacker then
					local a, m = root(item.attacker), getHRP()
					if a and m then
						local d = (m.Position - a.Position).Magnitude
						if d > 8 then
							flight = math.clamp((d - 6) / item.projSpeed, 0, 0.35)
						end
					end
				end
				item.hitAt = now + (item.markerAt - item.track.TimePosition) / item.track.Speed + flight
			end
			local trackDead = (not item.fromTelegraph)
				and (not item.track or not item.track.IsPlaying or item.track.Speed <= 0)
			local attackerDead = item.attacker ~= nil and not allowed(item.attacker)
			local missingOrigin = (not item.attacker) and (not item.origin)
			if
				not S.parry.enabled
				or item.cancelled
				or attackerDead
				or missingOrigin
				or trackDead
				or now > item.hitAt + 0.025
			then
				if item.state and (item.cancelled or now > item.hitAt + 0.025) then
					item.state.done[item.strike] = true
				end
				table.remove(PE.pending, i)
			else
				local eta = item.hitAt - now
				local lead = (S.parry.leadMs or 55) / 1000
					+ net
					- (S.parry.timingOffset or 0)
					- (S.parry.reactionDelay or 0)
				if
					eta <= lead
					and threatInside(item, math.max(eta, 0))
					and (not chosen or item.hitAt < chosen.hitAt)
				then
					chosen = item
				end
			end
		end
		if chosen and executeDefense(chosen, now) then
			chosen.cancelled = true
			if chosen.state then
				chosen.state.done[chosen.strike] = true
			end
		end
	end))
	function PE.status()
		local count, active = 0, 0
		for _ in pairs(models) do
			count = count + 1
		end
		for _ in pairs(tracks) do
			active = active + 1
		end
		return {
			version = S.version,
			enabled = S.parry.enabled,
			recording = S.parry.recording,
			catalog = PE.catalogCount,
			watched = count,
			activeTracks = active,
			pending = #PE.pending,
			recorderEvents = #PE.records,
			blocking = blockUID ~= nil,
			attempts = PE.totalBlocks,
			perfect = PE.perfectBlocks,
		}
	end
	function PE.selfTest()
		local cases = {}
		local function check(name, pass)
			cases[#cases + 1] = { name = name, passed = pass == true }
		end
		local lane = parseCue("lane|20|6|0.8", 1)
		check("per-cue dimensions", lane and lane.range == 20 and lane.width == 6)
		check("invalid cue rejected", parseCue("lane|x|6|0.8", 1) == nil)
		check("missing width rejected", parseCue("lane|20|x|0.8", 1) == nil)
		check("unknown geometry rejected", parseCue("unknown|20|6|0.8", 1) == nil)
		check("lane inside", inside(lane, 10, 2, 0, 0))
		check("lane outside", not inside(lane, 10, 8, 0, 0))
		check("lane behind", not inside(lane, -3, 0, 0, 0))
		local circle = parseCue("circle|7|0.8|3", 1)
		check("circle offset", inside(circle, 9, 0, 0, 0) and not inside(circle, -9, 0, 0, 0))
		local q, enabled = PE.pending, S.parry.enabled
		PE.pending = {}
		S.parry.enabled = true
		local actor = {}
		enqueueThreat({ attacker = actor, attackId = "a", laneKey = "a", priority = 2, hitAt = 10, source = "A" })
		enqueueThreat({ attacker = actor, attackId = "a", laneKey = "a", priority = 3, hitAt = 11, source = "B" })
		check("Fourblues priority upgrade", #PE.pending == 1 and PE.pending[1].hitAt == 11)
		enqueueThreat({
			attacker = actor,
			attackId = "b",
			laneKey = "b",
			priority = 2,
			hitAt = 11.1,
			source = "Second strike",
		})
		check("multi-hit lane preserved", #PE.pending == 2)
		PE.pending = q
		S.parry.enabled = enabled
		local passed = 0
		for _, c in ipairs(cases) do
			if c.passed then
				passed = passed + 1
			end
		end
		return { passed = passed, total = #cases, cases = cases }
	end
	regCleanup(function()
		releaseBlock()
		clearHitboxViz()
		if healthConn then
			healthConn:Disconnect()
		end
		for model in pairs(models) do
			unhookModel(model)
		end
		table.clear(PE.pending)
	end)
	-- Existing Eldforge-native PowerClash, QteKit and telemetry HUD adapters:
	-- AUTO POWERCLASH & AUTO QTEKIT SOLVER
	-- ========================================================================
	spawnLoop("AutoClash", function()
		if not S.parry.autoClash or not isLocalAlive() then
			task.wait(0.25)
			return
		end
		local pg = LocalPlayer:FindFirstChild("PlayerGui")
		local pcGui = pg and pg:FindFirstChild("PowerClashUI")
		local char = getChar()
		local isClashing = (pcGui and pcGui.Enabled == true) or (char and char:GetAttribute("PowerClash") == true)
		local isSpiritClashing = char and char:GetAttribute("FS_Clash") == true
		if isClashing or isSpiritClashing then
			if isClashing then
				local rem = ReplicatedStorage:FindFirstChild("PowerClashRemote")
				if rem then
					pcall(function()
						rem:FireServer("Mash")
					end)
					PE.hudDirty = true
				end
			end
			if isSpiritClashing then
				local addonIn = getAddonRemote("AddonInput")
				if addonIn then
					pcall(function()
						addonIn:FireServer("Spirit", "mash", 1, nil)
					end)
					PE.hudDirty = true
				end
			end
			local rate = math.clamp(tonumber(S.parry.clashRate) or 24, 5, 45)
			task.wait(1 / rate)
		else
			task.wait(0.15)
		end
	end)

	-- Wrap RojoClient.QteKit.Run cleanly + restore on Unload
	do
		local ps = LocalPlayer:FindFirstChild("PlayerScripts")
		local rc = ps and ps:FindFirstChild("RojoClient")
		local qteMod = rc and rc:FindFirstChild("QteKit")
		if qteMod then
			local ok, QteKit = pcall(require, qteMod)
			if ok and type(QteKit) == "table" and type(QteKit.Run) == "function" then
				local origRun = QteKit.Run
				QteKit.Run = function(opts)
					local title = type(opts) == "table" and tostring(opts.Title or "") or ""
					local isSpiderQte = (title == "BREAK FREE!")
					local isFishQte = (title == "REEL IT IN!" or title == "IT'S A BIG ONE!")
					local shouldSolve = isAliveEpoch() and (
						S.parry.autoQte
						or (isSpiderQte and S.farm.autoSpiderUnleash)
						or (isFishQte and S.fish.enabled and S.fish.autoReel)
					)
					if not shouldSolve then
						return origRun(opts)
					end
					local cnt = (type(opts) == "table" and tonumber(opts.Count)) or 3
					PE.pushLog(
						"QTE",
						isSpiderQte and "SpiderAmbush" or (isFishQte and "Fishing" or "QteKit"),
						title ~= "" and title or "Prompt",
						("Auto x%d"):format(cnt)
					)
					if S.parry.qteInstant or isSpiderQte or isFishQte then
						if type(opts) == "table" and type(opts.OnStep) == "function" then
							for i = 1, cnt do
								pcall(opts.OnStep, i, true)
								task.wait(0.06)
							end
						else
							task.wait(0.15)
						end
						if isFishQte and ClientCtx.FishState then
							ClientCtx.FishState._qteHandledAt = os.clock()
						end
						return true
					end
					-- Realistic fallback: let QteKit show briefly then solve step callbacks
					return origRun(opts)
				end
				regCleanup(function()
					pcall(function()
						QteKit.Run = origRun
					end)
				end)
			end
		end
	end

	-- Direct SpiderAmbush unleash handler (ReplicatedStorage.EldforgeAddons.Remotes.SpiderAmbush)
	do
		local spiderRem = getAddonRemote("SpiderAmbush")
		if spiderRem and spiderRem:IsA("RemoteEvent") then
			local spiderGrabbed = false
			local spiderSeq = 0
			local ps = LocalPlayer:FindFirstChild("PlayerScripts")
			local rc = ps and ps:FindFirstChild("RojoClient")
			local qteMod = rc and rc:FindFirstChild("QteKit")
			local okQ, qteRef = pcall(function() return qteMod and require(qteMod) or nil end)
			if not okQ then qteRef = nil end

			regConn(spiderRem.OnClientEvent:Connect(function(action)
				if not isAliveEpoch() then return end
				if action == "Grabbed" then
					spiderGrabbed = true
					spiderSeq += 1
					local mySeq = spiderSeq
					if not S.farm.autoSpiderUnleash then return end
					PE.pushLog("QTE", "SpiderAmbush", "Grabbed", "Auto Struggle")
					task.spawn(function()
						for _ = 1, 28 do
							if not isAliveEpoch() or not spiderGrabbed or spiderSeq ~= mySeq or not S.farm.autoSpiderUnleash or not isLocalAlive() then
								break
							end
							pcall(function() spiderRem:FireServer("Struggle", true) end)
							if type(qteRef) == "table" and qteRef.Active and type(qteRef.Cancel) == "function" then
								pcall(qteRef.Cancel)
							end
							task.wait(0.09)
						end
					end)
				elseif action == "Released" then
					spiderGrabbed = false
					spiderSeq += 1
				end
			end))
			regCleanup(function()
				spiderGrabbed = false
				spiderSeq += 1
			end)
		end
	end

	-- ========================================================================
	-- FLOATING DRAGGABLE MILLISECOND EVENT LOG HUD (ClientTimingHud)
	-- ========================================================================
	local parryHudGui, statsLbl, logLinesFrame, rowLabels = nil, nil, nil, {}
	local function ensureParryHud()
		if parryHudGui and parryHudGui.Parent then
			return parryHudGui
		end
		local parent = pcall(function()
			return CoreGui.Name
		end) and CoreGui or LocalPlayer:WaitForChild("PlayerGui")
		local sg = Instance.new("ScreenGui")
		sg.Name = "ClientTimingHud"
		sg.ResetOnSpawn = false
		sg.IgnoreGuiInset = true
		sg.DisplayOrder = 45
		sg.Enabled = (S.parry.logHud == true)
		sg:SetAttribute("FluffyOwner", "Eldforge")
		sg.Parent = parent

		local frame = Instance.new("Frame")
		frame.Name = "Main"
		frame.Size = UDim2.fromOffset(390, 225)
		frame.Position = UDim2.new(0, 18, 0.5, -110)
		frame.BackgroundColor3 = Color3.fromRGB(16, 17, 21)
		frame.BackgroundTransparency = 0.08
		frame.BorderSizePixel = 0
		frame.Parent = sg
		Instance.new("UICorner", frame).CornerRadius = UDim.new(0, 8)
		local stroke = Instance.new("UIStroke", frame)
		stroke.Color = Color3.fromRGB(52, 56, 68)
		stroke.Thickness = 1

		local topBar = Instance.new("Frame")
		topBar.Size = UDim2.new(1, 0, 0, 28)
		topBar.BackgroundColor3 = Color3.fromRGB(24, 26, 33)
		topBar.BorderSizePixel = 0
		topBar.Parent = frame
		Instance.new("UICorner", topBar).CornerRadius = UDim.new(0, 8)

		local title = Instance.new("TextLabel")
		title.BackgroundTransparency = 1
		title.Position = UDim2.fromOffset(10, 0)
		title.Size = UDim2.new(0.6, 0, 1, 0)
		title.Font = Enum.Font.GothamBold
		title.Text = "PARRY TELEMETRY · ELDFORGE"
		title.TextSize = 11
		title.TextColor3 = Color3.fromRGB(230, 234, 244)
		title.TextXAlignment = Enum.TextXAlignment.Left
		title.Parent = topBar

		local function mkBtn(txt, xOff, w, cb)
			local b = Instance.new("TextButton")
			b.Size = UDim2.fromOffset(w, 20)
			b.Position = UDim2.new(1, xOff, 0, 4)
			b.BackgroundColor3 = Color3.fromRGB(38, 42, 52)
			b.BorderSizePixel = 0
			b.Font = Enum.Font.GothamMedium
			b.Text = txt
			b.TextSize = 10
			b.TextColor3 = Color3.fromRGB(215, 220, 232)
			b.Parent = topBar
			Instance.new("UICorner", b).CornerRadius = UDim.new(0, 4)
			b.Activated:Connect(cb)
		end

		mkBtn("Export", -136, 44, function()
			local ok = PE.saveLogsToFile()
			if type(setclipboard) == "function" then
				pcall(setclipboard, PE.exportLogsJSON())
			end
			notify("Parry Telemetry", ok and "Exported JSON to workspace + clipboard" or "Copied JSON to clipboard", 3)
		end)
		mkBtn("Reset", -88, 42, function()
			PE.resetCalibrations()
		end)
		mkBtn("Clear", -42, 36, function()
			PE.clearLogs()
			PE.hudDirty = true
		end)

		-- Draggable header
		do
			local dragging, dragStart, startPos = false, nil, nil
			regConn(topBar.InputBegan:Connect(function(inp)
				if inp.UserInputType == Enum.UserInputType.MouseButton1 then
					dragging = true
					dragStart = inp.Position
					startPos = frame.Position
				end
			end))
			regConn(UserInputService.InputChanged:Connect(function(inp)
				if dragging and inp.UserInputType == Enum.UserInputType.MouseMovement then
					local d = inp.Position - dragStart
					frame.Position =
						UDim2.new(startPos.X.Scale, startPos.X.Offset + d.X, startPos.Y.Scale, startPos.Y.Offset + d.Y)
				end
			end))
			regConn(UserInputService.InputEnded:Connect(function(inp)
				if inp.UserInputType == Enum.UserInputType.MouseButton1 then
					dragging = false
				end
			end))
		end

		statsLbl = Instance.new("TextLabel")
		statsLbl.Position = UDim2.fromOffset(10, 31)
		statsLbl.Size = UDim2.new(1, -20, 0, 18)
		statsLbl.BackgroundTransparency = 1
		statsLbl.Font = Enum.Font.Code
		statsLbl.TextSize = 11
		statsLbl.TextColor3 = Color3.fromRGB(163, 230, 53)
		statsLbl.TextXAlignment = Enum.TextXAlignment.Left
		statsLbl.Text = "Blk:0  PerfB:0  Dodg:0  PerfD:0  Cal:0"
		statsLbl.Parent = frame

		logLinesFrame = Instance.new("ScrollingFrame")
		logLinesFrame.Position = UDim2.fromOffset(8, 52)
		logLinesFrame.Size = UDim2.new(1, -16, 1, -60)
		logLinesFrame.BackgroundColor3 = Color3.fromRGB(12, 13, 16)
		logLinesFrame.BorderSizePixel = 0
		logLinesFrame.ScrollBarThickness = 3
		logLinesFrame.CanvasSize = UDim2.fromOffset(0, 0)
		logLinesFrame.AutomaticCanvasSize = Enum.AutomaticSize.Y
		logLinesFrame.Parent = frame
		Instance.new("UICorner", logLinesFrame).CornerRadius = UDim.new(0, 5)
		local lay = Instance.new("UIListLayout", logLinesFrame)
		lay.Padding = UDim.new(0, 2)

		for i = 1, 14 do
			local r = Instance.new("TextLabel")
			r.Size = UDim2.new(1, -6, 0, 15)
			r.BackgroundTransparency = 1
			r.Font = Enum.Font.Code
			r.TextSize = 10
			r.TextColor3 = Color3.fromRGB(205, 210, 224)
			r.TextXAlignment = Enum.TextXAlignment.Left
			r.TextTruncate = Enum.TextTruncate.AtEnd
			r.Text = ""
			r.Parent = logLinesFrame
			rowLabels[i] = r
		end

		parryHudGui = sg
		return sg
	end

	regCleanup(function()
		if parryHudGui then
			pcall(function()
				parryHudGui:Destroy()
			end)
		end
	end)

	spawnLoop("ParryHudSync", function()
		if S.parry.logHud then
			local hud = ensureParryHud()
			hud.Enabled = true
			if PE.hudDirty then
				PE.hudDirty = false
				if statsLbl then
					statsLbl.Text = ("Blk:%d  PerfB:%d  Dodg:%d  PerfD:%d  Cal:%d  Anims:%d"):format(
						PE.totalBlocks,
						PE.perfectBlocks,
						PE.totalDodges,
						PE.perfectDodges,
						PE.learnedCount,
						PE.catalogCount
					)
				end
				for i, lbl in ipairs(rowLabels) do
					local entry = PE.logs[#PE.logs - i + 1]
					lbl.Text = entry and PE.formatLogLine(entry) or ""
					if entry then
						if entry.kind == "PERF-B" or entry.kind == "PERF-D" or entry.kind == "PERFECT_BLOCK" or entry.kind == "PERFECT_DODGE" or entry.kind == "PARRY" or entry.kind == "EVADE" then
							lbl.TextColor3 = Color3.fromRGB(163, 230, 53)
						elseif entry.kind == "BREAK" or entry.kind == "GUARD_BREAK" or entry.kind == "HIT" then
							lbl.TextColor3 = Color3.fromRGB(248, 113, 113)
						elseif entry.kind == "TELE" or entry.kind == "CAST" or entry.kind == "DEF_BLK" or entry.kind == "DEF_DDG" then
							lbl.TextColor3 = Color3.fromRGB(251, 191, 36)
						else
							lbl.TextColor3 = Color3.fromRGB(205, 210, 224)
						end
					end
				end
			end
		elseif parryHudGui and parryHudGui.Parent then
			parryHudGui.Enabled = false
		end
		PE.flushCalibrations(false)
		task.wait(0.12)
	end)
end
