-- Bounded A/B glide trial; keeps configured speed and restores feature switches.
local h = _G.EldforgeHub or shared.EldforgeHub
assert(h and h.S and h.getHRP(), "Load the hub before this trial")
local S, root = h.S, h.getHRP()
local saved = { farm=S.farm.enabled, quest=S.quests.autoStoryQuest, gather=S.gather.enabled,
    grounded=S.ui.groundedMovement, fly=S.player.flyEnabled }
S.farm.enabled, S.quests.autoStoryQuest, S.gather.enabled, S.player.flyEnabled = false, false, false, false
h.cancelMove(); h.clearCombatHold()
root = h.getHRP()
assert(root and h.getHum() and h.getHum().Health>0, "Living character required after settling")
S.ui.groundedMovement = false
-- Let already-running quest coroutines and released hover physics settle first.
task.wait(1.5)
h.cancelMove(); h.clearCombatHold()
local stage = S.ui.physicsMovement and "physics" or h.updateMovementCallbackGuard and "patched" or "baseline"
_G.__EldforgeFastMovementQA = _G.__EldforgeFastMovementQA or {}
_G.__EldforgeFastMovementQA.runs = _G.__EldforgeFastMovementQA.runs or {}
local report = {stage=stage, speed=S.ui.glideSpeed, startedAt=os.clock(), trips=0, samples=0,
    distance=0, largeObservedJumps=0, maxObservedJump=0, maxGlideCorrection=0, routeCorrections=0}
_G.__EldforgeFastMovementQA[stage] = report
table.insert(_G.__EldforgeFastMovementQA.runs, report)
local alive = true
local observer
local ok, err = pcall(function()
    assert(h.ensureNamecallHook(), "Movement guard is unavailable")
    local start = root.Position
    local rp = RaycastParams.new()
    rp.FilterType = Enum.RaycastFilterType.Exclude
    rp.FilterDescendantsInstances = {h.getChar()}
    rp.RespectCanCollide = true
    local finish
    for _, length in ipairs({60,40,20}) do
    for i=0,15 do
        local angle = i*math.pi/8
        local direction = Vector3.new(math.cos(angle),0,math.sin(angle))
        local delta = direction*length
        local clear = not workspace:Raycast(start,delta,rp)
        local landing
        for j=1,length/10 do
            local p = start+direction*(j*10)
            local ground = workspace:Raycast(p+Vector3.new(0,8,0),Vector3.new(0,-22,0),rp)
            if not ground or ground.Normal.Y<0.7 or math.abs(ground.Position.Y-(start.Y-3))>4 then clear=false;break end
            landing=ground.Position
        end
        if clear and landing then finish=Vector3.new(start.X+delta.X,start.Y,start.Z+delta.Z);report.corridor=length;break end
    end
    if finish then break end
    end
    assert(finish, "NO_CLEAR_20_TO_60_STUD_CORRIDOR")
    local last, lastAt = root.Position, os.clock()
    local budget = stage=="baseline" and 10 or 30
    observer = task.spawn(function()
        while alive and h.isAliveEpoch() do
            task.wait(0.05)
            local now, p = os.clock(), root.Position
            if h.getHRP()~=root or not h.getHum() or h.getHum().Health<=0 then
                report.interference="CHARACTER_DIED_OR_CHANGED"
                alive=false;h.cancelMove();break
            end
            if now-report.startedAt>budget+5 then
                report.interference="TRIAL_DEADLINE"
                alive=false;h.cancelMove();break
            end
            if S.farm.enabled or S.quests.autoStoryQuest or S.gather.enabled or S.player.flyEnabled then
                report.interference = "AUTOMATION_CHANGED_DURING_TRIAL"
                alive=false
                h.cancelMove()
                break
            end
            local d, dt = (p-last).Magnitude, now-lastAt
            report.samples=report.samples+1
            report.distance=report.distance+d
            report.maxObservedJump=math.max(report.maxObservedJump,d)
            if d>math.max(8,S.ui.glideSpeed*dt*1.8+2) then report.largeObservedJumps=report.largeObservedJumps+1 end
            last,lastAt=p,now
        end
    end)
    while alive and h.isAliveEpoch() and os.clock()-report.startedAt < budget do
        local target=report.trips%2==0 and finish or start
        local moved=h.moveToCFrame(CFrame.new(target),false)
        local status=h.MovementStatus or {}
        report.routeCorrections=report.routeCorrections+(status.largeCorrections or 0)
        report.maxGlideCorrection=math.max(report.maxGlideCorrection,status.maxExternalDisplacement or 0)
        if not moved then report.result="ROUTE_FAILED";break end
        report.trips=report.trips+1
        task.wait(0.1)
    end
    report.result=report.result or "COMPLETED"
end)
alive=false
if observer then pcall(task.cancel,observer) end
h.cancelMove();h.clearCombatHold()
report.duration=os.clock()-report.startedAt
report.error=not ok and tostring(err) or nil
report.result=not ok and "ERROR" or report.result
report.combatCorrections=h.Combat.movement.corrections
report.callbackGuard=h.MovementCallbackStats
S.ui.groundedMovement=saved.grounded
S.farm.enabled,S.quests.autoStoryQuest,S.gather.enabled,S.player.flyEnabled=saved.farm,saved.quest,saved.gather,saved.fly
if h.updateMovementCallbackGuard then h.updateMovementCallbackGuard() end
