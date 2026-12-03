-- Bounded Bear-route observation. Uses the actual hub, no fake remotes/positions.
local h = assert(_G.EldforgeHub, "Load main.lua first")
assert(type(h.getSurfaceTransitLeg) == "function", "Surface planner not loaded")
local previous = _G.__EldforgeSurfaceTrial
if previous and previous.conn then previous.conn:Disconnect() end
local bear
for _, value in ipairs(h.getGuildHuntOptions()) do
    if value:find("E_Bear", 1, true) then bear = value; break end
end
assert(bear, "Bear hunt unavailable")
local p = { started = os.clock(), done = false, samples = {}, initialQuest = h.S.quests.autoStoryQuest,
    start = h.getHRP().Position, epoch = h.Epoch, kind = "surface-45s" }
_G.__EldforgeSurfaceTrial = p
local params = OverlapParams.new()
params.FilterType = Enum.RaycastFilterType.Exclude
params.RespectCanCollide = true
params.MaxParts = 5
local sum = 0
local function finish(reason)
    if p.done then return end
    p.done, p.reason = true, reason
    p.conn:Disconnect()
    p.finalMovement = h.MovementStatus
    p.finalCombat = h.Combat.movement
    if h.isAliveEpoch() then
        h.Library.Toggles.AutoStoryQuest:SetValue(p.initialQuest)
        h.cancelMove()
        h.clearCombatHold()
    end
end
p.conn = game:GetService("RunService").Heartbeat:Connect(function(dt)
    if not h.isAliveEpoch() then finish("EPOCH_CHANGED"); return end
    sum = sum + dt
    if sum < 0.2 then return end
    sum = 0
    local r = h.getHRP()
    if not r then finish("NO_CHARACTER"); return end
    params.FilterDescendantsInstances = { h.getChar() }
    local m = h.MovementStatus or {}
    p.samples[#p.samples + 1] = {
        t = os.clock() - p.started, pos = r.Position,
        walls = #workspace:GetPartBoundsInBox(r.CFrame, Vector3.new(2, 3, 1.5), params),
        route = m.route, surfaceLegs = m.surfaceLegs or 0, groundedPauses = m.groundedPauses or 0,
        confirmedLandings = m.confirmedLandings or 0, effectiveSpeed = m.effectiveSpeed,
        largeCorrections = m.largeCorrections or 0, maxDisplacement = m.maxExternalDisplacement or 0,
        glide = m.active, glideCorrections = m.corrections or 0,
        combatCorrections = h.Combat.movement.corrections, hunt = h.Combat.activeHuntMob,
        quest = h.QuestsState.storyObjText,
    }
    if os.clock() - p.started >= 45 then finish("DURATION_COMPLETE") end
end)
h.Library.Options.PreferHuntTarget:SetValue(bear)
h.Library.Options.StoryMode:SetValue("Guild Hunts Only")
h.Library.Toggles.AutoStoryQuest:SetValue(true)
