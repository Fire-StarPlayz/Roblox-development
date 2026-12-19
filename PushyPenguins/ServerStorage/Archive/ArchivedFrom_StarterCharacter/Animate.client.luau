--[[
	Animate - Standard R6 animation controller for the penguin character.
	Plays walk, idle, jump, fall, climb, and sit animations based on humanoid state.
]]

local Character = script.Parent
print("[Animate] Script started for character:", Character.Name)
local Humanoid = Character:WaitForChild("Humanoid")
print("[Animate] Got Humanoid")

-- Ensure Animator exists
local Animator = Humanoid:FindFirstChildOfClass("Animator")
if not Animator then
	Animator = Instance.new("Animator")
	Animator.Parent = Humanoid
end
print("[Animate] Got Animator")

-- Default R6 animation IDs
local ANIM_IDS = {
	idle1 = "rbxassetid://180435571",
	idle2 = "rbxassetid://180435792",
	walk  = "rbxassetid://180426354",
	jump  = "rbxassetid://125750702",
	fall  = "rbxassetid://180436366",
	climb = "rbxassetid://180436334",
	sit   = "rbxassetid://178130996",
}

local function loadTrack(id)
	local anim = Instance.new("Animation")
	anim.AnimationId = id
	return Animator:LoadAnimation(anim)
end

local Tracks = {
	idle1 = loadTrack(ANIM_IDS.idle1),
	idle2 = loadTrack(ANIM_IDS.idle2),
	walk  = loadTrack(ANIM_IDS.walk),
	jump  = loadTrack(ANIM_IDS.jump),
	fall  = loadTrack(ANIM_IDS.fall),
	climb = loadTrack(ANIM_IDS.climb),
	sit   = loadTrack(ANIM_IDS.sit),
}

-- Set animation priorities
Tracks.idle1.Priority = Enum.AnimationPriority.Idle
Tracks.idle2.Priority = Enum.AnimationPriority.Idle
Tracks.walk.Priority  = Enum.AnimationPriority.Movement
Tracks.jump.Priority = Enum.AnimationPriority.Action
Tracks.fall.Priority = Enum.AnimationPriority.Movement
Tracks.climb.Priority = Enum.AnimationPriority.Movement
Tracks.sit.Priority  = Enum.AnimationPriority.Action

local currentTrack = nil
local currentPose = "Idle"

local function playAnimation(track, fadeTime, speed)
	if currentTrack == track then return end
	if currentTrack then
		currentTrack:Stop(fadeTime)
	end
	currentTrack = track
	if track then
		track:Play(fadeTime, speed or 1)
	end
end

-- Running / Walking
Humanoid.Running:Connect(function(speed)
	if speed > 0.5 then
		currentPose = "Running"
		playAnimation(Tracks.walk, 0.2, speed / 16)
	else
		currentPose = "Idle"
		playAnimation(Tracks.idle1, 0.3)
	end
end)

-- Jumping
Humanoid.Jumping:Connect(function()
	currentPose = "Jumping"
	playAnimation(Tracks.jump, 0.1)
end)

-- Free falling
Humanoid.FreeFalling:Connect(function()
	currentPose = "FreeFalling"
	playAnimation(Tracks.fall, 0.3)
end)

-- Climbing
Humanoid.Climbing:Connect(function(speed)
	if speed > 0.5 then
		currentPose = "Climbing"
		playAnimation(Tracks.climb, 0.2, speed / 5)
	elseif currentPose == "Climbing" then
		currentPose = "Idle"
		playAnimation(Tracks.idle1, 0.3)
	end
end)

-- Sitting
Humanoid.Seated:Connect(function(active)
	if active then
		currentPose = "Seated"
		playAnimation(Tracks.sit, 0.2)
	else
		currentPose = "Idle"
		playAnimation(Tracks.idle1, 0.3)
	end
end)

-- Died - stop all animations
Humanoid.Died:Connect(function()
	for _, track in pairs(Tracks) do
		track:Stop(0.1)
	end
end)

-- Idle alternation - switch between idle1 and idle2 every 5 seconds
task.spawn(function()
	while Humanoid.Health > 0 do
		task.wait(5)
		if currentPose == "Idle" then
			if currentTrack == Tracks.idle1 then
				playAnimation(Tracks.idle2, 0.3)
			elseif currentTrack == Tracks.idle2 then
				playAnimation(Tracks.idle1, 0.3)
			end
		end
	end
end)

-- Start with idle
print("[Animate] Loading complete, playing idle1. Track valid:", Tracks.idle1 ~= nil)
playAnimation(Tracks.idle1, 0.1)
print("[Animate] Idle1 played, currentTrack:", currentTrack ~= nil)