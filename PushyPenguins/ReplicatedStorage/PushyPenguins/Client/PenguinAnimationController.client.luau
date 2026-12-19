--[[
	PenguinAnimationController (RunContext = Client)

	Original procedural animation for every penguin character, driven from ONE loop
	(centralized scheduling, no per-character threads). Writes Motor6D.Transform on:
	  HumanoidRootPart.RootJoint, Torso.Neck, Torso.Left/Right Shoulder, Torso.Left/Right Hip

	Poses: idle (breathing + look-around), waddle (side-to-side roll, alternating feet,
	flapping flippers), airborne (flipper flaps), landing squash, belly slide (lying flat,
	head up, "airplane" flippers, snow spray), stun wobble, recover shake, and emotes
	(character attribute "emote" = Wave / Dance / Celebrate / Sit).

	Purely cosmetic: never affects collision or gameplay state.
	Reads the local "action" attribute for your own penguin and the server-set
	"replicatedAction" attribute for others.
--]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local player = Players.LocalPlayer
local camera = Workspace.CurrentCamera

local MAX_ANIMATE_DISTANCE = 220
local SMOOTHING = 14

type Rig = {
	character: Model,
	root: BasePart,
	humanoid: Humanoid,
	joints: { [string]: Motor6D },
	current: { [string]: CFrame },
	phase: number,
	idleTime: number,
	squash: number,
	wasGrounded: boolean,
	stateTime: number,
	lastAction: string,
	lean: number,
	lastYaw: number,
	snow: ParticleEmitter?,
	landPuff: ParticleEmitter?,
	raycastParams: RaycastParams,
}

local rigs: { [Model]: Rig } = {}

local JOINT_PATHS = {
	Root = { "HumanoidRootPart", "RootJoint" },
	Neck = { "Torso", "Neck" },
	LeftShoulder = { "Torso", "Left Shoulder" },
	RightShoulder = { "Torso", "Right Shoulder" },
	LeftHip = { "Torso", "Left Hip" },
	RightHip = { "Torso", "Right Hip" },
}

local function makeSnowEmitter(parent: Instance, rate: number): ParticleEmitter
	local emitter = Instance.new("ParticleEmitter")
	emitter.Name = "PenguinSnow"
	emitter.Texture = "rbxasset://textures/particles/smoke_main.dds"
	emitter.Color = ColorSequence.new(Color3.fromRGB(245, 250, 255))
	emitter.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.6), NumberSequenceKeypoint.new(1, 1.6) })
	emitter.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.25), NumberSequenceKeypoint.new(1, 1) })
	emitter.Lifetime = NumberRange.new(0.35, 0.6)
	emitter.Speed = NumberRange.new(4, 9)
	emitter.SpreadAngle = Vector2.new(35, 35)
	emitter.Acceleration = Vector3.new(0, -12, 0)
	emitter.Rate = rate
	emitter.LightEmission = 0.2
	emitter.Enabled = false
	emitter.Parent = parent
	return emitter
end

local function setupRig(character: Model)
	if rigs[character] then
		return
	end
	local root = character:WaitForChild("HumanoidRootPart", 10) :: BasePart?
	local humanoid = character:WaitForChild("Humanoid", 10) :: Humanoid?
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

	local attachment = Instance.new("Attachment")
	attachment.Name = "PenguinFeetFX"
	attachment.Position = Vector3.new(0, -root.Size.Y / 2 - humanoid.HipHeight + 0.2, 0)
	attachment.Parent = root
	local snow = makeSnowEmitter(attachment, 45)
	snow.EmissionDirection = Enum.NormalId.Top
	local landPuff = makeSnowEmitter(attachment, 0)
	landPuff.Name = "PenguinLandPuff"
	landPuff.Speed = NumberRange.new(6, 10)
	landPuff.SpreadAngle = Vector2.new(80, 80)

	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { character }
	params.RespectCanCollide = true

	local current = {}
	for key in joints do
		current[key] = CFrame.identity
	end

	rigs[character] = {
		character = character,
		root = root,
		humanoid = humanoid,
		joints = joints,
		current = current,
		phase = 0,
		idleTime = 0,
		squash = 0,
		wasGrounded = true,
		stateTime = 0,
		lastAction = "None",
		lean = 0,
		lastYaw = 0,
		snow = snow,
		landPuff = landPuff,
		raycastParams = params,
	}

	character.AncestryChanged:Connect(function()
		if not character:IsDescendantOf(game) then
			rigs[character] = nil
		end
	end)
end

local function getAction(rig: Rig): string
	local isLocal = player.Character == rig.character
	local attr = if isLocal then rig.character:GetAttribute("action") else rig.character:GetAttribute("replicatedAction")
	return (type(attr) == "string" and attr) or "None"
end

local function rad(d: number): number
	return math.rad(d)
end

-- Flipper pose helpers. flap > 0 = flipper raised outward, swing > 0 = forward
local function leftFlipper(flap: number, swing: number): CFrame
	return CFrame.Angles(swing, 0, -flap)
end
local function rightFlipper(flap: number, swing: number): CFrame
	return CFrame.Angles(swing, 0, flap)
end

local function computePose(rig: Rig, dt: number, t: number): { [string]: CFrame }
	local root = rig.root
	local velocity = root.AssemblyLinearVelocity
	local horizontal = Vector3.new(velocity.X, 0, velocity.Z)
	local speed = horizontal.Magnitude
	local action = getAction(rig)

	if action ~= rig.lastAction then
		rig.lastAction = action
		rig.stateTime = 0
	end
	rig.stateTime += dt

	-- Grounded check that works for remote characters too
	local reach = root.Size.Y / 2 + rig.humanoid.HipHeight + 0.6
	local grounded = Workspace:Raycast(root.Position, Vector3.new(0, -reach, 0), rig.raycastParams) ~= nil

	if grounded and not rig.wasGrounded and velocity.Y < 5 then
		rig.squash = 1
		if rig.landPuff then
			rig.landPuff:Emit(8)
		end
	end
	rig.wasGrounded = grounded
	rig.squash = math.max(0, rig.squash - dt * 5)

	-- Lean into turns using yaw rate
	local look = root.CFrame.LookVector
	local yaw = math.atan2(-look.X, -look.Z)
	local yawDelta = (yaw - rig.lastYaw + math.pi) % (2 * math.pi) - math.pi
	rig.lastYaw = yaw
	local yawRate = if dt > 0 then yawDelta / dt else 0
	local targetLean = math.clamp(-yawRate * 0.04 * math.min(speed / 20, 1.5), -0.35, 0.35)
	rig.lean += (targetLean - rig.lean) * math.min(dt * 8, 1)

	local pose = {
		Root = CFrame.identity,
		Neck = CFrame.identity,
		LeftShoulder = CFrame.identity,
		RightShoulder = CFrame.identity,
		LeftHip = CFrame.identity,
		RightHip = CFrame.identity,
	}

	local emote = rig.character:GetAttribute("emote")
	local sliding = action == "BellySlide"

	if rig.snow then
		rig.snow.Enabled = sliding and grounded and speed > 8
	end

	if sliding then
		-- Flat on the belly, head up, flippers out like little wings, feet kicking slightly
		local wobble = math.sin(t * 9) * 0.04
		pose.Root = CFrame.new(0, -0.4, -0.2) * CFrame.Angles(rad(-84), 0, rig.lean * 1.4 + wobble)
		pose.Neck = CFrame.Angles(rad(62), 0, 0)
		local wing = rad(55) + math.sin(t * 6) * 0.05
		pose.LeftShoulder = leftFlipper(wing, rad(-10))
		pose.RightShoulder = rightFlipper(wing, rad(-10))
		local kick = math.sin(t * 14) * rad(12)
		pose.LeftHip = CFrame.Angles(rad(-20) + kick, 0, 0)
		pose.RightHip = CFrame.Angles(rad(-20) - kick, 0, 0)
	elseif action == "Stun" or action == "Recover" then
		-- Playful wobble after a bonk
		local decay = math.max(0, 1 - rig.stateTime / 0.9)
		local w = math.sin(t * 22) * 0.45 * decay
		pose.Root = CFrame.Angles(rad(10) * decay, 0, w)
		pose.Neck = CFrame.Angles(0, math.sin(t * 17) * 0.5 * decay, 0)
		pose.LeftShoulder = leftFlipper(rad(70) + math.sin(t * 30) * 0.5, 0)
		pose.RightShoulder = rightFlipper(rad(70) - math.sin(t * 30) * 0.5, 0)
	elseif not grounded then
		-- Airborne: flap hard when rising (double jump), hold flippers up when falling
		local rising = velocity.Y > 2
		local flapSpeed = if action == "DoubleJump" then 32 else 18
		local flap = if rising then rad(75) + math.sin(t * flapSpeed) * rad(35) else rad(95) + math.sin(t * 8) * rad(8)
		pose.LeftShoulder = leftFlipper(flap, 0)
		pose.RightShoulder = rightFlipper(flap, 0)
		local tuck = if action == "LongJump" then rad(-35) else rad(-8)
		pose.Root = CFrame.Angles(tuck, 0, rig.lean)
		pose.Neck = CFrame.Angles(if rising then rad(10) else rad(-8), 0, 0)
		pose.LeftHip = CFrame.Angles(rad(-15), 0, 0)
		pose.RightHip = CFrame.Angles(rad(10), 0, 0)
	elseif speed > 1.5 then
		-- Waddle: body rocks side to side, feet alternate, flippers bounce out
		rig.idleTime = 0
		local stride = math.clamp(speed / 22, 0.3, 1.6)
		rig.phase += dt * (7 + speed * 0.35)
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
		-- Idle: breathing, occasional head turn and flipper twitch
		rig.idleTime += dt
		local breathe = math.sin(t * 2.2)
		pose.Root = CFrame.new(0, breathe * 0.04, 0)
		local look = math.sin(rig.idleTime * 0.6) * math.sin(rig.idleTime * 0.23) * rad(35)
		pose.Neck = CFrame.Angles(breathe * rad(2), look, 0)
		local twitch = if (rig.idleTime % 4) < 0.35 then math.sin(rig.idleTime * 40) * rad(15) else 0
		pose.LeftShoulder = leftFlipper(rad(6) + twitch, 0)
		pose.RightShoulder = rightFlipper(rad(6) + twitch, 0)
	end

	-- Emotes (cosmetic only) override the upper body when standing still
	if type(emote) == "string" and grounded and not sliding and speed < 1.5 then
		if emote == "Wave" then
			pose.RightShoulder = rightFlipper(rad(150) + math.sin(t * 10) * rad(20), 0)
			pose.Neck = CFrame.Angles(rad(5), 0, rad(8))
		elseif emote == "Dance" then
			local d = math.sin(t * 8)
			pose.Root = CFrame.new(0, math.abs(d) * 0.3, 0) * CFrame.Angles(0, d * rad(25), d * rad(15))
			pose.LeftShoulder = leftFlipper(rad(90) + d * rad(40), 0)
			pose.RightShoulder = rightFlipper(rad(90) - d * rad(40), 0)
			pose.LeftHip = CFrame.Angles(d * rad(25), 0, 0)
			pose.RightHip = CFrame.Angles(-d * rad(25), 0, 0)
		elseif emote == "Celebrate" then
			local hop = math.abs(math.sin(t * 7))
			pose.Root = CFrame.new(0, hop * 0.6, 0) * CFrame.Angles(rad(8), 0, 0)
			pose.LeftShoulder = leftFlipper(rad(160) + math.sin(t * 25) * rad(15), 0)
			pose.RightShoulder = rightFlipper(rad(160) - math.sin(t * 25) * rad(15), 0)
			pose.Neck = CFrame.Angles(rad(20), 0, 0)
		elseif emote == "Sit" then
			pose.Root = CFrame.new(0, -0.9, 0.3) * CFrame.Angles(rad(18), 0, 0)
			pose.LeftHip = CFrame.Angles(rad(80), 0, 0)
			pose.RightHip = CFrame.Angles(rad(80), 0, 0)
		end
	end

	-- Landing squash: dip and lean forward briefly
	if rig.squash > 0 and not sliding then
		pose.Root = CFrame.new(0, -0.35 * rig.squash, 0) * pose.Root * CFrame.Angles(rad(-10) * rig.squash, 0, 0)
		pose.LeftShoulder = leftFlipper(rad(40) * rig.squash, 0) * pose.LeftShoulder
		pose.RightShoulder = rightFlipper(rad(40) * rig.squash, 0) * pose.RightShoulder
	end

	return pose
end

local clock = 0
local function onPreSimulation(dt: number)
	clock += dt
	local cameraPosition = camera.CFrame.Position
	local alpha = 1 - math.exp(-dt * SMOOTHING)
	for character, rig in rigs do
		if rig.humanoid.Health <= 0 then
			continue
		end
		if (rig.root.Position - cameraPosition).Magnitude > MAX_ANIMATE_DISTANCE then
			continue
		end
		local pose = computePose(rig, dt, clock)
		for key, joint in rig.joints do
			local target = pose[key] or CFrame.identity
			local current = rig.current[key]:Lerp(target, alpha)
			rig.current[key] = current
			joint.Transform = current
		end
	end
end

local function onPlayerAdded(p: Player)
	p.CharacterAdded:Connect(function(character)
		task.spawn(setupRig, character)
	end)
	if p.Character then
		task.spawn(setupRig, p.Character)
	end
end

Players.PlayerAdded:Connect(onPlayerAdded)
for _, p in Players:GetPlayers() do
	onPlayerAdded(p)
end

RunService.PreSimulation:Connect(onPreSimulation)
