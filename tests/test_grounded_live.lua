-- Bounded native-walking smoke test. Run only with other automatic movement idle.
local h = _G.EldforgeHub or shared.EldforgeHub
assert(h and h.isGroundedMovement(), "Grounded bundle must be loaded")
assert(not h.S.farm.enabled and not h.S.quests.autoStoryQuest and not h.S.gather.enabled,
    "Pause automatic movement before this test")
local root, hum, char = h.getHRP(), h.getHum(), h.getChar()
assert(root and hum and hum.Health > 0, "Living character required")
local workspace = game:GetService("Workspace")
local rp = RaycastParams.new()
rp.FilterType = Enum.RaycastFilterType.Exclude
rp.FilterDescendantsInstances = {char}
rp.RespectCanCollide = true
local start = root.Position
local goal
for i = 0, 7 do
    local angle = i*math.pi/4
    local delta = Vector3.new(math.cos(angle)*10, 0, math.sin(angle)*10)
    local ground = workspace:Raycast(start+delta+Vector3.new(0, 4, 0), Vector3.new(0, -14, 0), rp)
    if ground and ground.Normal.Y >= 0.7 and not workspace:Raycast(start, delta, rp) then
        local y = ground.Position.Y+hum.HipHeight+root.Size.Y*0.5
        if math.abs(y-start.Y) <= 3 then goal = Vector3.new(start.X+delta.X, y, start.Z+delta.Z); break end
    end
end
local report = { epoch = h.Epoch, startedAt = os.clock(), grounded = true, samples = 0,
    platformStandSeen = false, maxObservedSpeed = 0, walkSpeedBefore = hum.WalkSpeed }
h.GroundedLiveQA = report
if not goal then report.result = "NO_CLEAR_NEARBY_ROUTE"; return end
local observing = true
local observer = task.spawn(function()
    while observing and os.clock()-report.startedAt < 15 do
        if hum ~= h.getHum() or root ~= h.getHRP() then report.characterChanged = true; break end
        report.samples = report.samples+1
        report.platformStandSeen = report.platformStandSeen or hum.PlatformStand
        report.maxObservedSpeed = math.max(report.maxObservedSpeed, root.AssemblyLinearVelocity.Magnitude)
        task.wait(0.05)
    end
end)
local ok, result = pcall(function()
    return h.moveToCFrame(CFrame.new(goal), false, function() return os.clock()-report.startedAt < 12 end)
end)
observing = false
pcall(task.cancel, observer)
report.duration = os.clock()-report.startedAt
report.result = not ok and "ERROR" or result and "ARRIVED" or "NOT_ARRIVED"
report.error = not ok and tostring(result) or nil
report.travelled = (root.Position-start).Magnitude
report.remaining = (root.Position-goal).Magnitude
report.walkSpeedAfter = hum.WalkSpeed
report.platformStandAfter = hum.PlatformStand
report.status = h.MovementStatus
report.gate = h.GroundedMovementSafety
if not ok then h.cancelMove() end
