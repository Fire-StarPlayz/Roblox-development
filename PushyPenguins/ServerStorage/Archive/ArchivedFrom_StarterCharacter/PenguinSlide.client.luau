--[[
	PenguinSlide - Adds a subtle sliding/momentum effect to the penguin.
	When the player releases movement keys, the penguin gradually decelerates
	instead of stopping instantly, simulating sliding on ice/snow.
]]

local RunService = game:GetService("RunService")
local StarterPlayer = game:GetService("StarterPlayer")

if script.Parent == StarterPlayer.StarterCharacterScripts then
	return
end

local character = script.Parent
local humanoid = character:WaitForChild("Humanoid")
local root = character:WaitForChild("HumanoidRootPart")

-- Slide tuning
local SLIDE_DECAY = 0.95		-- multiplier per frame at 60fps (higher = more slide)
local MIN_SLIDE_SPEED = 0.5	-- below this speed, stop sliding
local MAX_SLIDE_SPEED = 50	-- clamp to prevent extreme velocity from external forces

local slideVel = Vector3.zero
local wasMoving = false

-- We use Heartbeat (fires after physics) to override the humanoid's
-- instant-stop behavior. Each frame after the physics step, we set the
-- horizontal velocity to our decaying slide value. We preserve the Y
-- component from the physics result so gravity and jumping work normally.
RunService.Heartbeat:Connect(function(dt)
	if not root or not humanoid or humanoid.Health <= 0 then return end

	local currentVel = root.AssemblyLinearVelocity
	local horizontalVel = Vector3.new(currentVel.X, 0, currentVel.Z)

	if humanoid.MoveDirection.Magnitude > 0.1 then
		-- Player is actively moving — record velocity for potential slide
		slideVel = horizontalVel
		wasMoving = true
	elseif wasMoving then
		-- Player released keys — apply decelerating slide
		slideVel = slideVel * (SLIDE_DECAY ^ (dt * 60))

		if slideVel.Magnitude > MIN_SLIDE_SPEED then
			-- Clamp max speed to prevent extreme slides from external forces
			if slideVel.Magnitude > MAX_SLIDE_SPEED then
				slideVel = slideVel.Unit * MAX_SLIDE_SPEED
			end
			-- Override the humanoid's instant stop with our sliding velocity.
			-- We keep currentVel.Y so gravity and jumping are unaffected.
			root.AssemblyLinearVelocity = Vector3.new(slideVel.X, currentVel.Y, slideVel.Z)
		else
			slideVel = Vector3.zero
			wasMoving = false
		end
	end
end)