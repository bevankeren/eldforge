-- ELDFORGE: Fourblues pending-threat queue + Eldforge-specific transports/cues.
-- enqueueThreat is ported from fourblues/src/04_parry_runtime.lua.
do
	local S, PE = EldforgeHub.S, EldforgeHub.PE
	local isAliveEpoch, regConn, regCleanup, spawnLoop =
		EldforgeHub.isAliveEpoch, EldforgeHub.regConn, EldforgeHub.regCleanup, EldforgeHub.spawnLoop
	local getChar, getHRP, getHum, getModelPos =
		EldforgeHub.getChar, EldforgeHub.getHRP, EldforgeHub.getHum, EldforgeHub.getModelPos
	local getEvents, getAddonRemote = EldforgeHub.getEvents, EldforgeHub.getAddonRemote
	local notify = EldforgeHub.notify
	local tracks, models, folders = {}, {}, {}
	local lastPress, nextDefense, blockUID, blockChar = 0, 0, nil, nil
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
	local function releaseBlock()
		if blockUID then
			if blockChar == getChar() and not manualF then
				pcall(fireBlock, false, blockUID)
			end
			blockUID, blockChar = nil, nil
		end
		releaseFace()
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
		local action = item.actionType
		if S.parry.mode == "Dodge Only" then
			action = "Dodge"
		end
		if action == "Dodge" then
			local ev = getEvents()
			if not ev or not ev.Server then
				return false
			end
			releaseBlock()
			local sent = pcall(function()
				ev.Server:Fire("CombatServer", "Dash", {})
			end)
			if not sent then
				return false
			end
			nextDefense = now + 0.38
			PE.recordOutcome(item.animId, "DODGE")
			PE.pushLog(
				"DEF_DDG",
				item.attacker,
				item.source,
				{ animId = item.animId, hb = item.geometrySource, note = "Eldforge Dash packet" }
			)
		else
			local info, uid
			local ok, tool = pcall(function()
				return require(ReplicatedStorage.Modules.Shared.Managers.ToolManager).getEquippedTool(LocalPlayer)
			end)
			if ok and type(tool) == "table" then
				info = tool
				uid = tool.uid
			end
			if not uid then
				return false
			end
			if char:GetAttribute("Block") == true and not blockUID then
				return false
			end
			if blockUID then
				-- Fresh guard covers only impacts inside this existing hold; don't spam block.
				return item.hitAt <= releaseAt
			end
			local sent, result = pcall(fireBlock, true, uid)
			if not sent or not result then
				return false
			end
			blockUID, blockChar = uid, char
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
		S.parry.parryingUntil = releaseAt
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
							dt <= 1.25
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
	local function inside(g, fwd, side, height, padding)
		if not g or math.abs(height) > (S.parry.verticalTolerance or 8) then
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
			return d <= g.range + padding
				and (d <= padding or fwd / math.max(d, 0.001) >= math.cos(math.rad(g.angle / 2)))
		end
		return false
	end
	PE.insideCue = inside
	local function parseStrikeValue(hit, scale)
		local raw = type(hit and hit.value) == "string" and hit.value or ""
		local marker = tostring(hit and hit.marker or "")
		local p = string.split(raw, "|")
		local n2 = tonumber(p[2])
		local n3 = tonumber(p[3])
		local s = scale or 1

		if n2 and n2 > 0 then
			if n3 and n3 > 0 and n3 <= 360 then
				return { shape = "cone", range = n2 * s + 1.5, angle = n3, offset = 0 }
			end
			if p[3] == "arrow" or marker == "Throw" or marker == "Shoot" or marker == "Fire" then
				return { shape = "lane", range = n2 * s, width = 4.5 * s, offset = 0 }
			end
			if marker == "Slam" or marker == "Roar" or marker == "Stomp" or marker == "Shatter" or marker == "Spin" then
				return { shape = "circle", range = math.max(n2 * s, 5.5), offset = 0 }
			end
			return { shape = "cone", range = math.max(n2 * s + 3.0, 8.5), angle = 145, offset = 0 }
		end
		return { shape = "cone", range = 9.0 * s, angle = 140, offset = 0 }
	end

	local function threatInside(item, eta)
		if not allowed(item.attacker) then
			return false
		end
		local a, m, f = root(item.attacker), getHRP(), facing(item.attacker)
		if not a or not m or not f then
			return false
		end
		local horizon = S.parry.predictVel and math.clamp(eta, 0, 0.16) or 0
		local origin = item.origin or a.Position
		local forward = item.direction or f
		local right = Vector3.new(-forward.Z, 0, forward.X)
		local delta = m.Position + m.AssemblyLinearVelocity * horizon - origin
		if not item.origin then
			delta = delta - a.AssemblyLinearVelocity * horizon
		end
		if delta.Magnitude > (S.parry.range or 26) + ((item.geometry and item.geometry.range) or 0) then
			return false
		end
		if S.parry.hitboxCheck == false then
			return math.abs(delta.Y) <= (S.parry.verticalTolerance or 8)
		end
		return inside(item.geometry, delta:Dot(forward), delta:Dot(right), delta.Y, S.parry.hitboxPadding or 1)
	end
	local function enqueue(state, hit, index)
		if not S.parry.enabled or state.done[index] then
			return
		end
		local scale = tonumber(state.actor:GetAttribute("SizeScale")) or 1
		local g = hit.geo
		local geoSrc = "BOSS_TIMING_TABLE"
		if not g then
			g = parseCue(hit.telegraph, scale)
			geoSrc = "CLIENT_TELEGRAPH_CUE"
		end
		if not g then
			g = parseStrikeValue(hit, scale)
			geoSrc = "MARKER_VALUE_GEO"
		end
		local speed = state.track.Speed
		if speed <= 0 then
			return
		end
		local eta = (hit.at - state.track.TimePosition) / speed
		if eta < -0.025 then
			return
		end
		local key = tostring(state.serial) .. "|" .. index
		local item = enqueueThreat({
			attacker = state.actor,
			track = state.track,
			animId = state.id,
			animName = state.name,
			attackId = key,
			laneKey = key,
			hitAt = os.clock() + eta,
			priority = (geoSrc == "CLIENT_TELEGRAPH_CUE" or geoSrc == "BOSS_TIMING_TABLE") and 3 or 2,
			hasGroundGeo = true,
			range = g.range,
			source = state.name .. ":" .. hit.marker,
			actionType = hit.actionType or "Block",
			forceDodge = hit.forceDodge == true,
		})
		if item then
			item.state, item.strike, item.markerAt = state, index, hit.at
			item.geometry, item.geometrySource = g, geoSrc
		end
	end
	local function enqueueFallback(state)
		if not S.parry.enabled or state.done["fb"] then
			return
		end
		local speed = state.track.Speed
		if speed <= 0 then
			return
		end
		local scale = tonumber(state.actor:GetAttribute("SizeScale")) or 1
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
		if item then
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
		if not id or id == "0" or (PE.passiveIds and PE.passiveIds[id]) then
			return
		end
		local entry = PE.animDb[id]
		if not entry then
			local trackName = tostring(track.Name or "")
			local animName = tostring(track.Animation.Name or "")
			if PE.isPassiveAnimName and (PE.isPassiveAnimName(trackName) or PE.isPassiveAnimName(animName)) then
				PE.passiveIds[id] = true
				return
			end
			local resolvedName = (trackName ~= "" and trackName ~= "Animation") and trackName or (animName ~= "" and animName or "Attack")
			local isPlr = Players:GetPlayerFromCharacter(model) ~= nil
			if not isPlr and model.Parent ~= Workspace:FindFirstChild("Mobs") and model:GetAttribute("NPC") ~= true then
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
		for _, attribute in ipairs({ "MobCastAt", "MobTeleFol", "MobTeleOv", "MobTeleAt" }) do
			local key = attribute
			bucket.conns[#bucket.conns + 1] = model:GetAttributeChangedSignal(key):Connect(function()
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
	end
	local function hookFolder(folder)
		if folders[folder] then
			return
		end
		folders[folder] = true
		for _, m in ipairs(folder:GetChildren()) do
			hookModel(m)
		end
		regConn(folder.ChildAdded:Connect(hookModel))
		regConn(folder.ChildRemoved:Connect(unhookModel))
	end
	for _, name in ipairs({ "Mobs", "Characters", "EldforgeAddonsTrials" }) do
		local f = Workspace:FindFirstChild(name)
		if f then
			hookFolder(f)
		end
	end
	regConn(Workspace.ChildAdded:Connect(function(f)
		if f.Name == "Mobs" or f.Name == "Characters" or f.Name == "EldforgeAddonsTrials" then
			hookFolder(f)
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
			-- No caster inference, default radii, warning fraction or fabricated projectile ETA.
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
			local toggle = EldforgeHub.Library.Toggles and EldforgeHub.Library.Toggles.ParryEnabled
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
	-- 3D LIVE PARRY HITBOX VISUALIZER (View Hitbox)
	local vizFolder, vizParts, vizLabels = nil, {}, {}
	local function clearHitboxViz()
		PE.vizCount = 0
		if vizFolder then
			pcall(function() vizFolder:Destroy() end)
			vizFolder = nil
		end
		table.clear(vizParts)
		table.clear(vizLabels)
	end
	PE.clearHitboxViz = clearHitboxViz

	local function ensureVizFolder()
		local cam = Workspace.CurrentCamera
		if not cam then return nil end
		if vizFolder and vizFolder.Parent == cam then return vizFolder end
		local ex = cam:FindFirstChild("FluffyHitboxViz")
		if ex then pcall(function() ex:Destroy() end) end
		vizFolder = Instance.new("Folder")
		vizFolder.Name = "FluffyHitboxViz"
		vizFolder.Parent = cam
		table.clear(vizParts)
		table.clear(vizLabels)
		return vizFolder
	end

	local function acquireVizPart(idx, shapeEnum, cf, size, color, trans)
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
			p.Material = Enum.Material.ForceField
			p.TopSurface = Enum.SurfaceType.Smooth
			p.BottomSurface = Enum.SurfaceType.Smooth
			local sb = Instance.new("SelectionBox")
			sb.Name = "Outline"
			sb.LineThickness = 0.04
			sb.SurfaceTransparency = 1
			sb.Adornee = p
			sb.Parent = p
			p.Parent = folder
			vizParts[idx] = p
		end
		if p.Shape ~= shapeEnum then p.Shape = shapeEnum end
		p.Size = size
		p.CFrame = cf
		p.Color = color
		p.Transparency = trans
		local sb = p:FindFirstChild("Outline")
		if sb then
			sb.Color3 = color
			sb.Transparency = 0.15
		end
		return p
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
			if not item.cancelled and item.geometry and allowed(item.attacker) then
				if item.track then seenTracks[item.track] = true end
				table.insert(entries, {
					attacker = item.attacker,
					origin = item.origin,
					direction = item.direction,
					geometry = item.geometry,
					eta = item.hitAt - now,
					label = tostring(item.source or item.animName or "Attack"),
				})
			end
		end
		for track, state in pairs(tracks) do
			if not seenTracks[track] and track.IsPlaying and track.Speed > 0 and allowed(state.actor) then
				local overrideHits = PE.getBossOverrideHits and PE.getBossOverrideHits(state.id, state.actor)
				local clip = PE.clips[state.id]
				local hit = (overrideHits and overrideHits[1]) or (clip and clip.hits and clip.hits[1])
				local scale = tonumber(state.actor:GetAttribute("SizeScale")) or 1
				local g, eta, lbl
				if hit then
					g = hit.geo or parseCue(hit.telegraph, scale) or parseStrikeValue(hit, scale)
					eta = (hit.at - track.TimePosition) / track.Speed
					lbl = state.name .. ":" .. hit.marker
				else
					local med = PE.getLearnedMedian(owner(state.actor), state.actor:GetAttribute("MobCastKey"), state.id)
					if med then
						g = { shape = "cone", range = 10 * scale, angle = 140, offset = 0 }
						eta = (med - track.TimePosition) / track.Speed
						lbl = state.name .. ":cal"
					end
				end
				if g and eta and eta >= -0.1 and eta <= 3.0 then
					table.insert(entries, {
						attacker = state.actor,
						geometry = g,
						eta = eta,
						label = lbl,
					})
				end
			end
		end

		local pIdx, lIdx = 0, 0
		local pad = tonumber(S.parry.hitboxPadding) or 1
		local maxVisRange = (S.parry.range or 26) + 25
		local drawCap = math.min(#entries, 12)
		for i = 1, drawCap do
			local e = entries[i]
			local a, f = root(e.attacker), facing(e.attacker)
			if a and f then
				local origin = e.origin or a.Position
				local forward = e.direction or f
				local dist = (myHrp.Position - origin).Magnitude
				local g = e.geometry
				if dist <= maxVisRange + g.range then
					local right = Vector3.new(-forward.Z, 0, forward.X)
					local delta = myHrp.Position - origin
					local inHitbox = S.parry.hitboxCheck == false and (math.abs(delta.Y) <= (S.parry.verticalTolerance or 8) and dist <= g.range + pad)
						or inside(g, delta:Dot(forward), delta:Dot(right), delta.Y, pad)
					local color = inHitbox and Color3.fromRGB(255, 65, 65)
						or (e.eta <= 0.55 and Color3.fromRGB(255, 175, 45) or Color3.fromRGB(60, 235, 130))
					local r = math.max(1, g.range + pad)
					if g.shape == "circle" then
						local center = origin + forward * (g.offset or 0) - Vector3.new(0, 1.8, 0)
						pIdx = pIdx + 1
						acquireVizPart(pIdx, Enum.PartType.Cylinder, CFrame.new(center) * CFrame.Angles(0, 0, math.rad(90)), Vector3.new(0.45, r * 2, r * 2), color, 0.72)
					elseif g.shape == "lane" then
						local w = (g.width or 6) + pad * 2
						local center = origin + forward * (r * 0.5) - Vector3.new(0, 1.4, 0)
						pIdx = pIdx + 1
						acquireVizPart(pIdx, Enum.PartType.Block, CFrame.lookAt(center, center + forward), Vector3.new(w, 1.0, r), color, 0.72)
					else
						local halfAng = math.rad(math.clamp(g.angle or 135, 25, 300) * 0.5)
						local stepAng = halfAng * 0.62
						local stripW = math.max(1.8, r * 0.36)
						for _, ang in ipairs({ -stepAng, 0, stepAng }) do
							local dir = (CFrame.Angles(0, ang, 0) * forward)
							local center = origin + dir * (r * 0.5) - Vector3.new(0, 1.6, 0)
							pIdx = pIdx + 1
							acquireVizPart(pIdx, Enum.PartType.Block, CFrame.lookAt(center, center + dir), Vector3.new(stripW, 0.45, r), color, 0.75)
						end
					end
					lIdx = lIdx + 1
					local msLeft = math.max(0, math.floor((e.eta or 0) * 1000))
					local tag = ("%s | %s r%.0f | %dms | %s"):format(e.label, g.shape, r, msLeft, inHitbox and "IN" or "OUT")
					acquireVizLabel(lIdx, origin + Vector3.new(0, 3.5, 0), tag, color)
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
		for k = lIdx + 1, #vizLabels do
			local h = vizLabels[k]
			local bb = h and h:FindFirstChild("Tag")
			if bb then bb.Enabled = false end
		end
	end

	regConn(RunService.RenderStepped:Connect(function()
		local now = os.clock()
		renderHitboxVisualizer(now)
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
		local now = os.clock()
		if blockUID and (not S.parry.enabled or now >= releaseAt or blockChar ~= getChar()) then
			releaseBlock()
		end
		local observedPing = ping()
		local net = S.parry.pingComp and observedPing or 0
		for track, state in pairs(tracks) do
			if track.IsPlaying and allowed(state.actor) then
				if track.TimePosition + 0.05 < state.lastPos then
					table.clear(state.done)
				end
				state.lastPos = track.TimePosition
				local overrideHits = PE.getBossOverrideHits and PE.getBossOverrideHits(state.id, state.actor)
				local clip = PE.clips[state.id]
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
				if S.parry.recording and now >= nextSample then
					local c = context(state)
					if c.dist and c.dist <= S.parry.range then
						PE.capture("TRACK_SAMPLE", c)
					end
				end
			end
		end
		if now >= nextSample then
			nextSample = now + 0.05
		end
		local chosen
		for i = #PE.pending, 1, -1 do
			local item = PE.pending[i]
			if item.track and item.markerAt and item.track.Speed > 0 then
				item.hitAt = now + (item.markerAt - item.track.TimePosition) / item.track.Speed
			end
			if
				not S.parry.enabled
				or item.cancelled
				or not item.attacker
				or not allowed(item.attacker)
				or not item.track
				or not item.track.IsPlaying
				or item.track.Speed <= 0
				or now > item.hitAt + 0.025
			then
				if item.state then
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
			chosen.state.done[chosen.strike] = true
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
		if isClashing then
			local rem = ReplicatedStorage:FindFirstChild("PowerClashRemote")
			if rem then
				pcall(function()
					rem:FireServer("Mash")
				end)
				PE.hudDirty = true
			end
			local rate = math.clamp(tonumber(S.parry.clashRate) or 24, 5, 45)
			task.wait(1 / rate)
		else
			task.wait(0.15)
		end
	end)

	-- Wrap RojoClient.QteKit.Run cleanly + restore on Unload
	do
		local rc = LocalPlayer.PlayerScripts:FindFirstChild("RojoClient")
		local qteMod = rc and rc:FindFirstChild("QteKit")
		if qteMod then
			local ok, QteKit = pcall(require, qteMod)
			if ok and type(QteKit) == "table" and type(QteKit.Run) == "function" then
				local origRun = QteKit.Run
				QteKit.Run = function(opts)
					if not isAliveEpoch() or not S.parry.autoQte then
						return origRun(opts)
					end
					local cnt = (type(opts) == "table" and tonumber(opts.Count)) or 3
					PE.pushLog(
						"QTE",
						"QteKit",
						type(opts) == "table" and tostring(opts.Title or "Prompt") or "Prompt",
						("Auto x%d"):format(cnt)
					)
					if S.parry.qteInstant then
						if type(opts) == "table" and type(opts.OnStep) == "function" then
							for i = 1, cnt do
								pcall(opts.OnStep, i, true)
								task.wait(0.06)
							end
						else
							task.wait(0.15)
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

	-- ========================================================================
	-- FLOATING DRAGGABLE MILLISECOND COMBAT LOG HUD (BeverlyParryHud)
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
		sg.Name = "BeverlyParryHud"
		sg.ResetOnSpawn = false
		sg.IgnoreGuiInset = true
		sg.DisplayOrder = 45
		sg.Enabled = (S.parry.logHud == true)
		sg:SetAttribute("FluffyHubOwner", "Eldforge")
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
			table.clear(PE.logs)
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
						if entry.kind == "PERF-B" or entry.kind == "PERF-D" then
							lbl.TextColor3 = Color3.fromRGB(163, 230, 53)
						elseif entry.kind == "BREAK" then
							lbl.TextColor3 = Color3.fromRGB(248, 113, 113)
						elseif entry.kind == "TELE" or entry.kind == "CAST" then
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
