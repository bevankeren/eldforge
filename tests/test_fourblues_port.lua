-- Runs only in a safe zone. Synthetic local rig; never attacks or teleports a live NPC.
local hub = assert(_G.EldforgeHub)
local PE, S = hub.PE, hub.S
hub.PortTestHistory = hub.PortTestHistory or {}
if hub.PortTest then
	table.insert(hub.PortTestHistory, hub.PortTest)
end
hub.PortTest = nil
local player = game.Players.LocalPlayer
local char = assert(player.Character)
local hum = assert(char:FindFirstChildOfClass("Humanoid"))
local root = assert(char:FindFirstChild("HumanoidRootPart"))
local packetsAllowed = player:GetAttribute("InSafeZone") ~= nil
	and not game:GetService("UserInputService"):IsKeyDown(Enum.KeyCode.F)
	and char:GetAttribute("Block") ~= true
local enabled, recording = S.parry.enabled, S.parry.recording
local oldTool = char:FindFirstChildOfClass("Tool")
local oldAutoRotate = hum.AutoRotate
local fixture, equip
local report = { cases = {}, skipped = {}, logic = PE.selfTest(), synthetic = true, packetsAllowed = packetsAllowed }
local function check(name, pass, observed)
	if
		not packetsAllowed
		and (
			name == "movement alone does not parry"
			or name == "stopped windup cancels"
			or name == "cue outside geometry does not parry"
			or name == "animation cue sends actual block"
			or name == "single strike does not spam"
			or name == "automatic block release"
			or name == "face rotation restored"
		)
	then
		report.skipped[#report.skipped + 1] =
			{ name = name, reason = "No packet/rotation tests outside safe zone or during manual guard" }
		return
	end
	report.cases[#report.cases + 1] = { name = name, passed = pass == true, observed = observed }
end
local ok, err = xpcall(function()
	S.parry.enabled, S.parry.recording = packetsAllowed, true
	if packetsAllowed and not oldTool then
		for _, tool in ipairs(player.Backpack:GetChildren()) do
			if tool:IsA("Tool") and tool:GetAttribute("uid") == player:GetAttribute("EqWeapon") then
				equip = tool
				hum:EquipTool(tool)
				break
			end
		end
	end
	task.wait(0.2)
	if packetsAllowed then
		assert(hub.getEquippedToolInfo(), "Equip a weapon to test the real block transport")
	end
	local animation
	for _, a in ipairs(game.ReplicatedStorage.Assets.Animations.Mobs.Bear:GetDescendants()) do
		if a:IsA("Animation") and a.Name == "Skill1" then
			animation = a
			break
		end
	end
	assert(animation, "Bear Skill1 fixture asset unavailable")
	fixture = game.ReplicatedStorage.EldforgeAddons.HuntersLogModels.Bear:Clone()
	fixture.Name = "BeverlyEldforge_PORT_TEST_LOCAL"
	fixture:SetAttribute("NPC", true)
	fixture:SetAttribute("MobType", "Bear")
	fixture:SetAttribute("SizeScale", 1)
	local part = assert(fixture.PrimaryPart)
	for _, v in ipairs(fixture:GetDescendants()) do
		if v:IsA("Script") or v:IsA("LocalScript") then
			v:Destroy()
		elseif v:IsA("BasePart") then
			v.Anchored = true
			v.CanCollide = false
			v.CanTouch = false
			v.CanQuery = false
			v.Transparency = 1
		end
	end
	for _, tag in ipairs(game:GetService("CollectionService"):GetTags(fixture)) do
		game:GetService("CollectionService"):RemoveTag(fixture, tag)
	end
	local animator = assert(fixture:FindFirstChildWhichIsA("Animator", true))
	local function move(distance)
		local target = CFrame.lookAt(root.Position + Vector3.new(0, 0, distance), root.Position)
		fixture:PivotTo(target * part.CFrame:Inverse() * fixture:GetPivot())
	end
	move(6)
	fixture.Parent = workspace.Mobs
	task.wait(0.05)
	local initial = PE.totalBlocks
	move(7)
	task.wait(0.12)
	check("movement alone does not parry", PE.totalBlocks == initial, PE.totalBlocks - initial)
	local function play()
		local track = animator:LoadAnimation(animation)
		track.Priority = Enum.AnimationPriority.Action
		track:Play(0, 1, 1)
		return track
	end
	local feint = play()
	task.wait(0.2)
	feint:Stop(0)
	task.wait(0.15)
	check("stopped windup cancels", PE.totalBlocks == initial, PE.totalBlocks - initial)
	move(90)
	local distant = play()
	task.wait(1.65)
	distant:Stop(0)
	task.wait(0.1)
	check("cue outside geometry does not parry", PE.totalBlocks == initial, PE.totalBlocks - initial)
	move(6)
	local near = play()
	local sawBlock = false
	local deadline = os.clock() + 2.4
	repeat
		task.wait(0.01)
		if char:GetAttribute("Block") == true then
			sawBlock = true
		end
	until sawBlock or os.clock() > deadline
	near:Stop(0)
	task.wait(0.35)
	check("animation cue sends actual block", sawBlock, PE.totalBlocks - initial)
	check("single strike does not spam", PE.totalBlocks == initial + 1, PE.totalBlocks - initial)
	check(
		"automatic block release",
		char:GetAttribute("Block") == false and not PE.status().blocking,
		char:GetAttribute("Block")
	)
	check("face rotation restored", hum.AutoRotate == oldAutoRotate, hum.AutoRotate)
	local foundStart, foundSample, foundMarker = false, false, false
	for _, e in ipairs(PE.records) do
		if e.actor == fixture.Name then
			foundStart = foundStart or e.kind == "ANIM_START"
			foundSample = foundSample
				or e.kind == "TRACK_SAMPLE" and e.localPosition ~= nil and e.pingMs ~= nil and e.tPos ~= nil
			foundMarker = foundMarker or e.kind == "MARKER"
		end
	end
	check("recorder captures animation start", foundStart, foundStart)
	check("recorder captures position ping and animation time", foundSample, foundSample)
	check("recorder captures actual marker signals", foundMarker, foundMarker)
	PE.capture("TEST_SERIALIZATION", { vector = Vector3.new(1, 2, 3), frame = CFrame.new(), nan = 0 / 0 })
	local text = PE.exportLogsJSON()
	local decoded = game:GetService("HttpService"):JSONDecode(text)
	check("recording export is valid JSON", decoded.game == "Eldforge" and type(decoded.recorder) == "table", #text)
end, debug.traceback)
S.parry.enabled = false
if fixture then
	fixture:Destroy()
end
task.wait(0.2)
if equip and equip.Parent == char then
	hum:UnequipTools()
end
S.parry.enabled, S.parry.recording = enabled, recording
report.error = not ok and tostring(err) or nil
report.passed, report.total = 0, #report.cases
for _, c in ipairs(report.cases) do
	if c.passed then
		report.passed = report.passed + 1
	end
end
report.cleanup = {
	fixtureRemoved = workspace.Mobs:FindFirstChild("BeverlyEldforge_PORT_TEST_LOCAL") == nil,
	equipmentRestored = oldTool ~= nil or char:FindFirstChildOfClass("Tool") == nil,
	enabledRestored = S.parry.enabled == enabled,
}
report.after = PE.status()
hub.PortTest = report
print(string.format("[Eldforge Fourblues port] %d/%d integration checks", report.passed, report.total))
