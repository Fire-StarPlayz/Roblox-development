--[[
	PenguinAnimationController (RunContext = Client) - Avalanche Rush edition.

	REUSED from Pushy Penguins (ReplicatedStorage.PushyPenguins.Client.PenguinAnimationController):
	same joints (Motor6D.Transform on RootJoint, Neck, Shoulders, Hips), same single PreSimulation
	loop for every penguin, same idle / waddle / emote poses and snow emitter. Changes:
	  * driven by the "SlideState" attribute (own penguin) / "ReplicatedSlideState" (others)
	  * new downhill poses: StartingSlide dive, Sliding with steer lean, Braking (flippers dig in,
	    big spray), Boosting (flippers swept back), Airborne (flippers spread), Landing squash,
	    Bumped wobble, Recovering shake, Finishing.
	  * slide pose root offset adjusted: in slide mode the body hovers RideHeight above the ground
	    instead of standing on HipHeight.
	Purely cosmetic: never affects collision or gameplay.

	SERVER AUTHORITY NOTE (2026-12-17): the local character's Animator is predicted and resets
	Motor6D.Transform inside every simulation step, after PreSimulation, so Transform writes never
	showed and the player penguin stood upright while sliding. Poses are now applied through
	joint.C0 = baseC0 * pose (client-only, never replicated, untouched by the Animator). Joints are
	the custom penguin rig's Motor6Ds, not R15 AnimationConstraints, so writing C0 is allowed.
--]]

local SlideView = require(script.Parent:WaitForChild("SlideView"))
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local player = Players.LocalPlayer
local camera = Workspace.CurrentCamera

local MAX_ANIMATE_DISTANCE = 260
local SMOOTHING = 14

local rigs = {}

-- Tricks + penguin voice (2026-12-18) ---------------------------------------------------------
-- Root attrs Trick (1 spin / 2 backflip / 3 barrel roll / 4 flipper wave / 5 star jump; picked at
-- random by the sim, never the same twice in a row) and TrickT (changes when a trick starts) come
-- from the simulation; TrickN counts landed tricks. Each penguin squawks from its own body
-- (AudioEmitter on the root -> AudioListener on the camera -> the SFX fader, so the SFX volume
-- setting applies). Voices: Pro Sound Effects penguin calls (Roblox-licensed library), sped up
-- into happy chirps. Bubble Shield (root attr Shield changes) shows a shimmering bubble.
local TRICK_TIME = 0.42 -- keep in step with Simulation.Sliding
local VOICES = {
	"rbxassetid://9117282528", -- Penguin Gentoo 1
	"rbxassetid://9117282685", -- Penguin Gentoo 2
	"rbxassetid://9117282381", -- Penguin Gentoo 1 (alt take)
	"rbxassetid://9117282431", -- Penguin Gentoo 2 (alt take)
	"rbxassetid://9117282199", -- Penguin Fidgety Growling Gurgling (chitter)
}
local voiceRng = Random.new()
local listener = Instance.new("AudioListener")
listener.Name = "PenguinVoiceListener"
listener.Parent = camera
task.spawn(function()
	local audio = game:GetService("SoundService"):WaitForChild("AvalancheRushAudio", 30)
	local fader = audio and audio:WaitForChild("SfxFader", 10)
	if fader then
		local w = Instance.new("Wire")
		w.SourceInstance = listener
		w.TargetInstance = fader
		w.Parent = listener
	end
end)
local function squawk(rig, happy)
	if not rig.voice then
		local emitter = Instance.new("AudioEmitter")
		emitter.Name = "PenguinVoice"
		emitter.Parent = rig.root
		local p = Instance.new("AudioPlayer")
		p.Name = "PenguinVoicePlayer"
		p.Parent = rig.root
		local w = Instance.new("Wire")
		w.SourceInstance = p
		w.TargetInstance = emitter
		w.Parent = p
		rig.voice = p
		rig.voiceToken = 0
	end
	local p = rig.voice
	p:Stop()
	p.Asset = VOICES[voiceRng:NextInteger(1, #VOICES)]
	p.PlaybackSpeed = (if happy then 1.95 else 1.7) + voiceRng:NextNumber() * 0.35
	p.Volume = if player.Character == rig.character then 1.1 else 1.4
	p.TimePosition = 0
	p:Play()
	rig.voiceToken += 1
	local token = rig.voiceToken
	task.delay(0.75, function()
		-- keep it a short chirp: fade the long calls out
		for i = 1, 6 do
			if rig.voiceToken ~= token then
				return
			end
			p.Volume *= 0.6
			task.wait(0.04)
		end
		if rig.voiceToken == token then
			p:Stop()
		end
	end)
end

local JOINT_PATHS = {
	Root = { "HumanoidRootPart", "RootJoint" },
	Neck = { "Torso", "Neck" },
	LeftShoulder = { "Torso", "Left Shoulder" },
	RightShoulder = { "Torso", "Right Shoulder" },
	LeftHip = { "Torso", "Left Hip" },
	RightHip = { "Torso", "Right Hip" },
}

local SLIDE_POSES = {
	StartingSlide = true, Sliding = true, Boosting = true, Landing = true, Recovering = true, Finishing = true,
}

local function makeSnowEmitter(parent, rate)
	local emitter = Instance.new("ParticleEmitter")
	emitter.Name = "PenguinSnow"
	emitter.Texture = "rbxasset://textures/particles/smoke_main.dds"
	emitter.Color = ColorSequence.new(Color3.fromRGB(245, 250, 255))
	emitter.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.6), NumberSequenceKeypoint.new(1, 1.8) })
	emitter.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.25), NumberSequenceKeypoint.new(1, 1) })
	emitter.Lifetime = NumberRange.new(0.35, 0.65)
	emitter.Speed = NumberRange.new(4, 9)
	emitter.SpreadAngle = Vector2.new(35, 35)
	emitter.Acceleration = Vector3.new(0, -12, 0)
	emitter.Rate = rate
	emitter.LightEmission = 0.2
	emitter.Enabled = false
	emitter.Parent = parent
	return emitter
end

local function setupRig(character)
	if rigs[character] then
		return
	end
	local root = character:WaitForChild("HumanoidRootPart", 10)
	local humanoid = character:WaitForChild("Humanoid", 10)
	local torso = character:WaitForChild("Torso", 10)
	if not (root and humanoid and torso) then
		return
	end
	if not character:GetAttribute("PenguinRig") then
		return
	end
	local joints = {}
	for key, path in JOINT_PATHS do
		local parent = character:WaitForChild(path[1], 5)
		local joint = parent and parent:WaitForChild(path[2], 5)
		if joint and joint:IsA("Motor6D") then
			joints[key] = joint
		end
	end

	-- belly spray sits under the belly, a little behind the centre
	local attachment = Instance.new("Attachment")
	attachment.Name = "PenguinBellyFX"
	attachment.Position = Vector3.new(0, -root.Size.Y / 2, 0.8)
	attachment.Parent = root
	local snow = makeSnowEmitter(attachment, 45)
	snow.EmissionDirection = Enum.NormalId.Top
	local brakeSpray = makeSnowEmitter(attachment, 120)
	brakeSpray.Name = "PenguinBrakeSpray"
	brakeSpray.Speed = NumberRange.new(10, 16)
	brakeSpray.SpreadAngle = Vector2.new(70, 25)
	brakeSpray.EmissionDirection = Enum.NormalId.Top
	local landPuff = makeSnowEmitter(attachment, 0)
	landPuff.Name = "PenguinLandPuff"
	landPuff.Speed = NumberRange.new(6, 12)
	landPuff.SpreadAngle = Vector2.new(80, 80)

	-- boost speed lines (2026-12-18): three thin streaks (flipper tips + belly) while Boosting
	local boostTrails = {}
	for _, spot in { Vector3.new(-1.5, 0.2, 0.6), Vector3.new(1.5, 0.2, 0.6), Vector3.new(0, -0.7, 0.9) } do
		local a0 = Instance.new("Attachment")
		a0.Name = "BoostLineA"
		a0.Position = spot + Vector3.new(0, 0.13, 0)
		a0.Parent = root
		local a1 = Instance.new("Attachment")
		a1.Name = "BoostLineB"
		a1.Position = spot - Vector3.new(0, 0.13, 0)
		a1.Parent = root
		local tr = Instance.new("Trail")
		tr.Name = "BoostLine"
		tr.Attachment0 = a0
		tr.Attachment1 = a1
		tr.Lifetime = 0.35
		tr.MinLength = 0.05
		tr.FaceCamera = true
		tr.LightEmission = 0.25
		-- sky blue fading to white: reads against white snow without shouting
		tr.Color = ColorSequence.new(Color3.fromRGB(80, 185, 255), Color3.fromRGB(220, 240, 255))
		tr.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.1), NumberSequenceKeypoint.new(1, 1) })
		tr.WidthScale = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(1, 0.2) })
		tr.Enabled = false
		tr.Parent = root
		table.insert(boostTrails, tr)
	end

	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { character }
	params.RespectCanCollide = true

	local current, baseC0 = {}, {}
	for key, joint in joints do
		current[key] = CFrame.identity
		baseC0[key] = joint.C0
	end
	rigs[character] = {
		character = character, root = root, humanoid = humanoid, joints = joints, current = current, baseC0 = baseC0,
		phase = 0, idleTime = 0, squash = 0, wasGrounded = true, stateTime = 0, lastState = "",
		lean = 0, lastYaw = 0, snow = snow, brakeSpray = brakeSpray, landPuff = landPuff, raycastParams = params, boostTrails = boostTrails,
	}
	character.AncestryChanged:Connect(function()
		if not character:IsDescendantOf(game) then
			local rig = rigs[character]
			if rig and rig.bubble then
				rig.bubble:Destroy()
			end
			rigs[character] = nil
		end
	end)
end

local function getState(rig)
	local isLocal = player.Character == rig.character
	local attr = SlideView.state(rig.character)
	return (type(attr) == "string" and attr) or "LobbyIdle"
end

local rad = math.rad
local function leftFlipper(flap, swing)
	return CFrame.Angles(swing, 0, -flap)
end
local function rightFlipper(flap, swing)
	return CFrame.Angles(swing, 0, flap)
end

local function computePose(rig, dt, t)
	local root = rig.root
	local velocity = root.AssemblyLinearVelocity
	local speed = velocity.Magnitude
	local hSpeed = Vector3.new(velocity.X, 0, velocity.Z).Magnitude
	local state = getState(rig)
	local isLocal = player.Character == rig.character
	if state ~= rig.lastState then
		rig.lastState = state
		rig.stateTime = 0
		if state == "Landing" and rig.landPuff then
			rig.landPuff:Emit(14)
			rig.squash = 1
		end
	end
	rig.stateTime += dt

	local reach = root.Size.Y / 2 + rig.humanoid.HipHeight + 0.9
	local grounded = Workspace:Raycast(root.Position, -root.CFrame.UpVector * reach, rig.raycastParams) ~= nil
	if grounded and not rig.wasGrounded and velocity.Y < 5 and not SLIDE_POSES[state] then
		rig.squash = 1
		if rig.landPuff then
			rig.landPuff:Emit(8)
		end
	end
	rig.wasGrounded = grounded
	rig.squash = math.max(0, rig.squash - dt * 5)

	-- lean: own penguin uses steering input, others use yaw rate
	local look = root.CFrame.LookVector
	local yaw = math.atan2(-look.X, -look.Z)
	local yawDelta = (yaw - rig.lastYaw + math.pi) % (2 * math.pi) - math.pi
	rig.lastYaw = yaw
	local targetLean
	local steer = SlideView.steer(rig.character)
	if isLocal and type(steer) == "number" and SLIDE_POSES[state] then
		targetLean = -steer * 0.42
	else
		local yawRate = if dt > 0 then yawDelta / dt else 0
		targetLean = math.clamp(-yawRate * 0.04 * math.min(hSpeed / 20, 1.5), -0.42, 0.42)
	end
	rig.lean += (targetLean - rig.lean) * math.min(dt * 8, 1)

	local pose = {
		Root = CFrame.identity, Neck = CFrame.identity,
		LeftShoulder = CFrame.identity, RightShoulder = CFrame.identity,
		LeftHip = CFrame.identity, RightHip = CFrame.identity,
	}
	local emote = SlideView.emote(rig.character)
	local braking = SlideView.braking(rig.character)
	local sliding = SLIDE_POSES[state] == true
	local onSnow = grounded and speed > 8

	if rig.snow then
		rig.snow.Enabled = (sliding or state == "Bumped") and onSnow
		rig.snow.Rate = 30 + math.min(speed, 90) * 0.8
	end
	if rig.brakeSpray then
		rig.brakeSpray.Enabled = sliding and braking and onSnow
	end
	local boosting = state == "Boosting" and speed > 30
	if rig.boostTrails and rig.boostOn ~= boosting then
		rig.boostOn = boosting
		for _, tr in rig.boostTrails do
			tr.Enabled = boosting
		end
	end

	-- Belly slide base pose (Pushy Penguins slide pose, re-centred for the hover height)
	local function slidePose(extraPitch)
		local wobble = math.sin(t * 9) * 0.04
		pose.Root = CFrame.new(0, 0.4, 0) * CFrame.Angles(rad(-84 + (extraPitch or 0)), 0, rig.lean * 1.4 + wobble)
		pose.Neck = CFrame.Angles(rad(62), 0, rig.lean * -0.6)
		local wing = rad(55) + math.sin(t * 6) * 0.05
		-- flipper on the inside of the turn dips, outside rises
		pose.LeftShoulder = leftFlipper(wing + rig.lean * 0.9, rad(-10))
		pose.RightShoulder = rightFlipper(wing - rig.lean * 0.9, rad(-10))
		local kick = math.sin(t * 14) * rad(12)
		pose.LeftHip = CFrame.Angles(rad(-20) + kick, 0, 0)
		pose.RightHip = CFrame.Angles(rad(-20) - kick, 0, 0)
	end

	if state == "StartingSlide" then
		-- dive: arms swing forward, body tips over
		local k = math.clamp(rig.stateTime / 0.35, 0, 1)
		pose.Root = CFrame.new(0, 0.4 * k, 0) * CFrame.Angles(rad(-84) * k, 0, 0)
		pose.Neck = CFrame.Angles(rad(62) * k, 0, 0)
		pose.LeftShoulder = leftFlipper(rad(20), rad(150) * (1 - k) + rad(-10) * k)
		pose.RightShoulder = rightFlipper(rad(20), rad(150) * (1 - k) + rad(-10) * k)
	elseif state == "Finishing" then
		-- M10: past the line the penguin pops up off its belly as it slows, flippers already flapping
		-- (it used to stay in the dive pose until it stopped)
		slidePose(0)
		local k = math.clamp((30 - speed) / 22, 0, 1)
		if k > 0 then
			local flapK = rad(110) + math.sin(t * 20) * rad(40)
			pose.Root = CFrame.new(0, 0.4 * (1 - k), 0) * CFrame.Angles(rad(-84) * (1 - k) + rad(6) * k, 0, rig.lean * (1 - k))
			pose.Neck = CFrame.Angles(rad(62) * (1 - k) + rad(18) * k, 0, 0)
			pose.LeftShoulder = pose.LeftShoulder:Lerp(leftFlipper(flapK, 0), k)
			pose.RightShoulder = pose.RightShoulder:Lerp(rightFlipper(flapK, 0), k)
			pose.LeftHip = CFrame.identity:Lerp(pose.LeftHip, 1 - k)
			pose.RightHip = CFrame.identity:Lerp(pose.RightHip, 1 - k)
		end
	elseif state == "Sliding" or state == "Landing" or state == "Recovering" then
		slidePose(0)
		if braking then
			-- flippers dig into the snow, head pulls back
			pose.LeftShoulder = leftFlipper(rad(85), rad(25) + math.sin(t * 30) * rad(6))
			pose.RightShoulder = rightFlipper(rad(85), rad(25) - math.sin(t * 30) * rad(6))
			pose.Neck = CFrame.Angles(rad(72), 0, 0)
		end
		if state == "Recovering" then
			local decay = math.max(0, 1 - rig.stateTime / 0.35)
			pose.Neck = pose.Neck * CFrame.Angles(0, math.sin(t * 28) * 0.4 * decay, 0)
		end
	elseif state == "Boosting" then
		slidePose(4)
		pose.LeftShoulder = leftFlipper(rad(12), rad(-70))
		pose.RightShoulder = rightFlipper(rad(12), rad(-70))
		pose.Neck = CFrame.Angles(rad(55), 0, 0)
	elseif state == "Airborne" then
		-- flat superman glide, flippers spread wide and flapping a little
		local flap = rad(85) + math.sin(t * 10) * rad(14)
		pose.Root = CFrame.new(0, 0.15, 0) * CFrame.Angles(rad(-70), 0, rig.lean * 1.2)
		pose.Neck = CFrame.Angles(rad(55), 0, 0)
		pose.LeftShoulder = leftFlipper(flap, 0)
		pose.RightShoulder = rightFlipper(flap, 0)
		pose.LeftHip = CFrame.Angles(rad(-35), 0, 0)
		pose.RightHip = CFrame.Angles(rad(-35), 0, 0)
	elseif state == "Bumped" then
		-- playful wobble while still on the belly
		slidePose(0)
		local decay = math.max(0, 1 - rig.stateTime / 0.55)
		local w = math.sin(t * 24) * 0.5 * decay
		pose.Root = pose.Root * CFrame.Angles(0, 0, w)
		pose.Neck = CFrame.Angles(rad(62), math.sin(t * 19) * 0.6 * decay, 0)
		pose.LeftShoulder = leftFlipper(rad(100) + math.sin(t * 30) * 0.6, 0)
		pose.RightShoulder = rightFlipper(rad(100) - math.sin(t * 30) * 0.6, 0)
	elseif not grounded then
		local rising = velocity.Y > 2
		local flap = if rising then rad(75) + math.sin(t * 18) * rad(35) else rad(95) + math.sin(t * 8) * rad(8)
		pose.LeftShoulder = leftFlipper(flap, 0)
		pose.RightShoulder = rightFlipper(flap, 0)
		pose.Root = CFrame.Angles(rad(-8), 0, rig.lean)
		pose.Neck = CFrame.Angles(if rising then rad(10) else rad(-8), 0, 0)
		pose.LeftHip = CFrame.Angles(rad(-15), 0, 0)
		pose.RightHip = CFrame.Angles(rad(10), 0, 0)
	elseif hSpeed > 1.5 then
		rig.idleTime = 0
		local stride = math.clamp(hSpeed / 22, 0.3, 1.6)
		rig.phase += dt * (7 + hSpeed * 0.35)
		local s = math.sin(rig.phase)
		local bob = math.abs(math.cos(rig.phase)) * 0.18 * stride
		pose.Root = CFrame.new(0, bob, 0) * CFrame.Angles(rad(-6) * stride, 0, s * rad(11) * stride + rig.lean)
		pose.Neck = CFrame.Angles(rad(4), 0, -s * rad(6))
		local flap = rad(18) + math.abs(s) * rad(20) * stride
		pose.LeftShoulder = leftFlipper(flap, -s * rad(15))
		pose.RightShoulder = rightFlipper(flap, s * rad(15))
		pose.LeftHip = CFrame.Angles(s * rad(32) * stride, 0, 0)
		pose.RightHip = CFrame.Angles(-s * rad(32) * stride, 0, 0)
	else
		rig.idleTime += dt
		local breathe = math.sin(t * 2.2)
		pose.Root = CFrame.new(0, breathe * 0.04, 0)
		local lookAround = math.sin(rig.idleTime * 0.6) * math.sin(rig.idleTime * 0.23) * rad(35)
		pose.Neck = CFrame.Angles(breathe * rad(2), lookAround, 0)
		local twitch = if (rig.idleTime % 4) < 0.35 then math.sin(rig.idleTime * 40) * rad(15) else 0
		pose.LeftShoulder = leftFlipper(rad(6) + twitch, 0)
		pose.RightShoulder = rightFlipper(rad(6) + twitch, 0)
		-- now and then a curious head tilt (alternating sides)
		local cycle = rig.idleTime % 7
		if cycle > 5.2 then
			local k = math.sin((cycle - 5.2) / 1.8 * math.pi)
			local side = if math.floor(rig.idleTime / 7) % 2 == 0 then 1 else -1
			pose.Neck = pose.Neck * CFrame.Angles(rad(-6) * k, 0, side * rad(24) * k)
		end
	end

	-- Emotes (cosmetic) override the body when standing
	-- (Celebrate also plays while the penguin is still coasting after the finish)
	if emote ~= rig.lastEmote then
		rig.lastEmote = emote
		rig.emoteStart = t
		if emote == "Celebrate" then
			-- every finish: happy hops first, then one of: more hops / a dance / waving to the crowd
			rig.celebrateVariant = voiceRng:NextInteger(1, 3)
			squawk(rig, true)
		end
	end
	if emote == "Celebrate" and rig.emoteStart and t - rig.emoteStart > 1.3 then
		emote = if rig.celebrateVariant == 2 then "Dance" elseif rig.celebrateVariant == 3 then "Wave" else "Celebrate"
	end
	if type(emote) == "string" and grounded and not sliding and state ~= "Bumped" and (hSpeed < 3 or ((emote == "Celebrate" or rig.lastEmote == "Celebrate") and hSpeed < 16)) then
		if emote == "Wave" then
			pose.RightShoulder = rightFlipper(rad(150) + math.sin(t * 10) * rad(20), 0)
			pose.LeftShoulder = leftFlipper(rad(10), 0)
			pose.Neck = CFrame.Angles(rad(5), 0, rad(14) + math.sin(t * 5) * rad(4))
			pose.Root = pose.Root * CFrame.Angles(0, 0, math.sin(t * 5) * rad(4))
		elseif emote == "HeadTilt" then
			-- curious tilt one way, then the other, flippers clasped a little
			local side = if math.sin(t * 1.6) > 0 then 1 else -1
			local k = math.min(1, math.abs(math.sin(t * 1.6)) * 2.5)
			pose.Neck = CFrame.Angles(rad(-4), side * rad(10) * k, side * rad(32) * k)
			pose.Root = CFrame.Angles(0, 0, side * rad(5) * k)
			pose.LeftShoulder = leftFlipper(rad(22), rad(-25))
			pose.RightShoulder = rightFlipper(rad(22), rad(-25))
		elseif emote == "Cheer" then
			local hop = math.abs(math.sin(t * 7))
			local flap = math.sin(t * 26) * rad(35)
			pose.Root = CFrame.new(0, hop * 0.8, 0)
			pose.LeftShoulder = leftFlipper(rad(140) + flap, 0)
			pose.RightShoulder = rightFlipper(rad(140) - flap, 0)
			pose.Neck = CFrame.Angles(rad(25), 0, math.sin(t * 7) * rad(10))
		elseif emote == "Dance" then
			local d = math.sin(t * 8)
			pose.Root = CFrame.new(0, math.abs(d) * 0.3, 0) * CFrame.Angles(0, d * rad(25), d * rad(15))
			pose.LeftShoulder = leftFlipper(rad(90) + d * rad(40), 0)
			pose.RightShoulder = rightFlipper(rad(90) - d * rad(40), 0)
			pose.LeftHip = CFrame.Angles(d * rad(25), 0, 0)
			pose.RightHip = CFrame.Angles(-d * rad(25), 0, 0)
		elseif emote == "Celebrate" then
			-- M10: happy jumps with big wing flaps (visual only: the root doesn't move)
			local hop = math.abs(math.sin(t * 6))
			local flap = math.sin(t * 24) * rad(45)
			pose.Root = CFrame.new(0, hop * 1.2, 0) * CFrame.Angles(rad(6) - hop * rad(6), math.sin(t * 3) * rad(10), 0)
			pose.LeftShoulder = leftFlipper(rad(125) + flap, 0)
			pose.RightShoulder = rightFlipper(rad(125) + flap, 0)
			pose.Neck = CFrame.Angles(rad(22), 0, 0)
			pose.LeftHip = CFrame.Angles(rad(-28) * hop, 0, 0)
			pose.RightHip = CFrame.Angles(rad(-28) * hop, 0, 0)
		end
	end

	-- tricks: a full spin / flip / barrel roll on the root (applied after smoothing) + a cheer pose
	local trick = root:GetAttribute("Trick")
	local trickT = root:GetAttribute("TrickT")
	if type(trickT) == "number" and trickT ~= rig.lastTrickT then
		rig.lastTrickT = trickT
		-- start each trick once (a prediction correction can flicker the attrs and re-send the same TrickT)
		if type(trick) == "number" and trick > 0 and trickT > (rig.startedTrickT or 0) + 0.02 then
			rig.startedTrickT = trickT
			rig.trickKind = trick
			rig.trickStart = t
			rig.trickK = 0
			squawk(rig, true) -- the cheer starts with the trick
			-- a little sparkle burst the moment the trick starts
			if not rig.trickSparkle then
				local e = Instance.new("ParticleEmitter")
				e.Name = "TrickSparkle"
				e.Texture = "rbxasset://textures/particles/sparkles_main.dds"
				-- warm gold (pale colours vanish against snow); travels with the penguin at race speed
				e.Color = ColorSequence.new(Color3.fromRGB(255, 200, 40), Color3.fromRGB(255, 120, 200))
				e.LightEmission = 0.4
				e.LockedToPart = true
				e.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1.2), NumberSequenceKeypoint.new(0.6, 0.8), NumberSequenceKeypoint.new(1, 0) })
				e.Lifetime = NumberRange.new(0.5, 0.8)
				e.Speed = NumberRange.new(5, 9)
				e.SpreadAngle = Vector2.new(180, 180)
				e.Drag = 5
				e.Rate = 0
				e.Parent = root
				rig.trickSparkle = e
			end
			rig.trickSparkle:Emit(22)
		end
	end
	local landed = root:GetAttribute("TrickN")
	if landed ~= rig.lastLanded then
		if rig.lastLanded ~= nil and type(landed) == "number" then
			squawk(rig, true) -- hooray!
		end
		rig.lastLanded = landed
	end
	rig.trickCF = CFrame.identity
	if rig.trickStart then
		-- on touchdown the spin whips round to finish instead of snapping
		rig.trickK += dt / TRICK_TIME * (if state == "Airborne" then 1 else 6)
		local k = rig.trickK
		if k >= 1 then
			rig.trickStart = nil
		else
			local e = 1 - (1 - k) ^ 2
			local spin = e * math.pi * 2
			local bell = math.sin(k * math.pi) -- 0 -> 1 -> 0 over the trick
			local kind = rig.trickKind
			local flap = rad(150) + math.sin(t * 26) * rad(25)
			pose.LeftShoulder = leftFlipper(flap, 0)
			pose.RightShoulder = rightFlipper(flap, 0)
			pose.Neck = CFrame.Angles(rad(30), 0, 0)
			pose.LeftHip = CFrame.Angles(rad(-45), 0, 0)
			pose.RightHip = CFrame.Angles(rad(-45), 0, 0)
			if kind == 1 then -- spin
				rig.trickCF = CFrame.Angles(0, spin, 0)
			elseif kind == 2 then -- backflip
				rig.trickCF = CFrame.Angles(-spin, 0, 0)
				pose.Neck = CFrame.Angles(rad(-20), 0, 0)
			elseif kind == 3 then -- barrel roll
				rig.trickCF = CFrame.Angles(0, 0, spin)
			elseif kind == 4 then -- flipper wave: sit up, twist toward the crowd, wave, head tilt
				rig.trickCF = CFrame.Angles(rad(50) * bell, rad(35) * bell, 0)
				pose.RightShoulder = rightFlipper(rad(155) + math.sin(t * 22) * rad(25), 0)
				pose.LeftShoulder = leftFlipper(rad(20), 0)
				pose.Neck = CFrame.Angles(rad(10), rad(20) * bell, rad(28) * bell)
			else -- star jump: sit up and spread out like a star, little wobble
				rig.trickCF = CFrame.Angles(rad(55) * bell, 0, math.sin(k * math.pi * 3) * rad(10) * bell)
				pose.LeftShoulder = leftFlipper(rad(120), 0)
				pose.RightShoulder = rightFlipper(rad(120), 0)
				pose.LeftHip = CFrame.Angles(0, 0, rad(-35) * bell)
				pose.RightHip = CFrame.Angles(0, 0, rad(35) * bell)
				pose.Neck = CFrame.Angles(rad(35), 0, 0)
			end
		end
	end

	-- Bubble Shield
	local shield = root:GetAttribute("Shield")
	if shield ~= rig.lastShield then
		if rig.lastShield ~= nil and type(shield) == "number" and shield > 0 then
			rig.bubbleUntil = t + 6
		end
		rig.lastShield = shield
	end
	if rig.bubbleUntil and t < rig.bubbleUntil then
		if not rig.bubble then
			local b = Instance.new("Part")
			b.Name = "BubbleShield"
			b.Shape = Enum.PartType.Ball
			b.Size = Vector3.new(7.5, 7.5, 7.5)
			b.Material = Enum.Material.ForceField
			b.Color = Color3.fromRGB(120, 210, 255)
			b.Anchored = true
			b.CanCollide = false
			b.CanQuery = false
			b.CanTouch = false
			b.CastShadow = false
			rig.bubble = b
		end
		local left = rig.bubbleUntil - t
		rig.bubble.Transparency = if left < 1.2 and math.floor(t * 8) % 2 == 0 then 0.7 else 0
		rig.bubble.CFrame = root.CFrame * CFrame.Angles(0, t * 2, 0)
		rig.bubble.Parent = Workspace
	elseif rig.bubble and rig.bubble.Parent then
		rig.bubble.Parent = nil
	end

	if rig.squash > 0 then
		if sliding then
			pose.Root = CFrame.new(0, -0.25 * rig.squash, 0) * pose.Root
		else
			pose.Root = CFrame.new(0, -0.35 * rig.squash, 0) * pose.Root * CFrame.Angles(rad(-10) * rig.squash, 0, 0)
		end
	end
	return pose
end

-- MULTIPLAYER FIX (2026-12-18): other players' penguins stood upright. Poses are now written in
-- PreRender (after replication and the physics step, right before drawing), so nothing that runs
-- earlier in the frame can reset another player's joints. Characters whose parts arrive late
-- (streaming) are retried every second instead of being skipped for good.
local clock = 0
RunService.PreRender:Connect(function(dt)
	clock += dt
	local cameraPosition = camera.CFrame.Position
	local alpha = 1 - math.exp(-dt * SMOOTHING)
	for _, rig in rigs do
		if rig.humanoid.Health <= 0 then
			continue
		end
		if (rig.root.Position - cameraPosition).Magnitude > MAX_ANIMATE_DISTANCE then
			continue
		end
		local pose = computePose(rig, dt, clock)
		for key, joint in rig.joints do
			local target = pose[key] or CFrame.identity
			local c = rig.current[key]:Lerp(target, alpha)
			rig.current[key] = c
			if key == "Root" and rig.trickCF then
				joint.C0 = rig.baseC0[key] * rig.trickCF * c
			else
				joint.C0 = rig.baseC0[key] * c
			end
		end
	end
end)

local pending = {}
local function trySetup(character)
	if rigs[character] or pending[character] then
		return
	end
	pending[character] = true
	setupRig(character)
	pending[character] = nil
end
local function onPlayerAdded(p)
	p.CharacterAdded:Connect(function(character)
		task.spawn(trySetup, character)
	end)
	if p.Character then
		task.spawn(trySetup, p.Character)
	end
end
Players.PlayerAdded:Connect(onPlayerAdded)
for _, p in Players:GetPlayers() do
	onPlayerAdded(p)
end
task.spawn(function()
	while true do
		task.wait(1)
		for _, p in Players:GetPlayers() do
			local character = p.Character
			if character and character.Parent and not rigs[character] then
				task.spawn(trySetup, character)
			end
		end
	end
end)
