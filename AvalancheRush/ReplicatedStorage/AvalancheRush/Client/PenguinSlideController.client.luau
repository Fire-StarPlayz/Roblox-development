--!strict
--[[
	PenguinSlideController (RunContext = Client)

	Continuous downhill belly-slide controller for YOUR penguin. One PreSimulation loop.

	How it moves the penguin (read-modify-write, no fighting the physics engine):
	  * While sliding the Humanoid is PlatformStand (it applies no forces) and the root has zero
	    friction. Each physics step we READ the root velocity (so wall contacts are respected),
	    split it into a part along the ground and a part along the ground normal, apply slope
	    acceleration / friction / drag / steering / anti-stall to the ground part, replace the
	    normal part with a hover spring that keeps the root RideHeight above the surface, and
	    WRITE the velocity back. Airborne = plain physics gravity + light air steering.
	  * AlignOrientation keeps the body aligned to the smoothed surface normal and the heading.
	  * Ground = 3 rays (centre, front, back) averaged -> smooth over seams and crests; ramps
	    launch you naturally because the surface falls away faster than SnapDistance.

	State machine (SlideStates): LobbyIdle/Waddling (normal Humanoid) -> StartingSlide ->
	Sliding <-> Airborne -> Landing -> Sliding; Bumped -> Recovering -> Sliding; Boosting;
	Finishing -> Waddling. State is written to character attribute "SlideState" and sent to
	the server (SlideState remote) which replicates it to everyone else.

	World tags it reacts to (all box tests against the root position, no Touched events):
	  SlideStartZone  - enter while waddling: dive into a slide (LookVector = direction)
	  FinishZone      - finish the run
	  RecoveryPoint   - attr Order; passing one saves it as your recovery location
	  BoostPad        - attrs Boost (speed), Duration
	  SnowPile        - soft pass-through obstacle: attr Slow (fraction), wobble
	  OutOfBounds     - entering it relocates you to your recovery point
	  LobbySpawn      - where Restart sends you
	Course flow: surface part attribute "Flow" (Vector3) or the slope's downhill direction.
--]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local AR = ReplicatedStorage:WaitForChild("AvalancheRush")
local Config = require(AR.Config.SlidePhysicsConfig)
local SurfaceDefinitions = require(AR.Config.SurfaceDefinitions)
local SlideStatesModule = require(AR.Shared.SlideStates)
local SlideMath = require(AR.Shared.SlideMath)
local CourseRoute = require(AR.Shared.CourseRoute)
local route = CourseRoute.load(Workspace:GetAttribute("CourseId") or "TestCourse")
local routeHint: number? = nil
local S = SlideStatesModule.States

local remotes = AR:WaitForChild("Remotes")
local stateRemote = remotes:WaitForChild("SlideState") :: RemoteEvent
local runRemote = remotes:WaitForChild("RunEvent") :: RemoteEvent

local context = ReplicatedStorage:WaitForChild("Inputs"):WaitForChild("AvalancheSlideContext") :: InputContext
local steerAction = context:WaitForChild("Steer") :: InputAction
local jumpAction = context:WaitForChild("Jump") :: InputAction
local brakeAction = context:WaitForChild("Brake") :: InputAction
local globalContext = ReplicatedStorage.Inputs:WaitForChild("AvalancheGlobalContext") :: InputContext
local restartAction = globalContext:WaitForChild("Restart") :: InputAction
local touchLeft = context:WaitForChild("TouchSteerLeft") :: InputAction
local touchRight = context:WaitForChild("TouchSteerRight") :: InputAction

local player = Players.LocalPlayer
local rad = math.rad

-- Character references
local character: Model? = nil
local humanoid: Humanoid? = nil
local root: BasePart? = nil
local align: AlignOrientation? = nil
local savedPhysics: PhysicalProperties? = nil
local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Exclude
rayParams.RespectCanCollide = true

-- Controller state
local state: string = S.LobbyIdle
local stateTime = 0
local clock = 0
local heading = Vector3.new(0, 0, -1)
local steer = 0
local groundNormal = Vector3.yAxis
local grounded = false
local groundPart: BasePart? = nil
local groundDistance = 0
local surface = SurfaceDefinitions.get("Default")
local lastGroundTime = -math.huge
local lastSpeed = 0
local lastNudge = -math.huge
local airStart = 0
local lastLandingFeedback = -math.huge
local prevVelocity = Vector3.zero
local progressPos = Vector3.zero
local progressTime = 0
local jumpPressedAt = -math.huge
local lastJumpAt = -math.huge
local protectionUntil = 0
local boostUntil = 0
local lastRecovery: BasePart? = nil
local lastRecoveryOrder = -math.huge
local runActive = false
local runStart = 0
local insideZones: { [BasePart]: boolean } = {}

local Controller = {}

---------------------------------------------------------------- helpers
local function setState(newState: string)
	if newState == state then
		return
	end
	state = newState
	stateTime = 0
	if character then
		character:SetAttribute("SlideState", newState)
	end
	stateRemote:FireServer(newState)
end

local function feedback(text: string, kind: string?)
	-- picked up by SlideHUD (attribute change = one-shot message)
	player:SetAttribute("SlideFeedback", text .. "|" .. (kind or "info") .. "|" .. tostring(clock))
end

local function flatHeading(v: Vector3): Vector3
	return SlideMath.safeUnit(Vector3.new(v.X, 0, v.Z), Vector3.new(0, 0, -1))
end

local function getFlow(part: BasePart?, n: Vector3): Vector3?
	if part then
		local attr = part:GetAttribute("Flow")
		if typeof(attr) == "Vector3" and attr.Magnitude > 0 then
			return SlideMath.safeUnit(SlideMath.projectOnPlane(attr, n), attr.Unit)
		end
	end
	local down = SlideMath.downhill(n, 1)
	if down.Magnitude > math.sin(rad(3)) then
		return down.Unit
	end
	return nil
end

local function controlled(): boolean
	return SlideStatesModule.isSlideControlled(state)
end

---------------------------------------------------------------- enter / exit slide mode
local function enterSlideMode()
	if not (humanoid and root and align) then
		return
	end
	humanoid.PlatformStand = true
	savedPhysics = root.CustomPhysicalProperties
	root.CustomPhysicalProperties = PhysicalProperties.new(0.7, 0, 0, 100, 100)
	align.CFrame = root.CFrame.Rotation
	align.Enabled = true
	context.Enabled = true
	-- (the server hides the default touch thumbstick while sliding: DevTouchMovementMode is server-only)
end

local function exitSlideMode()
	if humanoid then
		humanoid.PlatformStand = false
		humanoid:ChangeState(Enum.HumanoidStateType.GettingUp)
	end
	if root then
		root.CustomPhysicalProperties = savedPhysics
		-- stand upright, facing the way we were going
		local look = flatHeading(heading)
		root.CFrame = CFrame.lookAt(root.Position, root.Position + look)
		root.AssemblyAngularVelocity = Vector3.zero
	end
	if align then
		align.Enabled = false
	end
	context.Enabled = false
end

---------------------------------------------------------------- run control
local function startSlide(direction: Vector3)
	if not root then
		return
	end
	heading = flatHeading(direction)
	enterSlideMode()
	setState(S.StartingSlide)
	runActive = true
	runStart = clock
	progressPos = root.Position
	progressTime = clock
	lastRecovery = nil
	lastRecoveryOrder = -math.huge
	player:SetAttribute("RunActive", true)
	player:SetAttribute("RunTime", 0)
	player:SetAttribute("LastRunTime", nil)
	runRemote:FireServer("Start")
	-- little hop forward into the dive
	root.AssemblyLinearVelocity = heading * Config.StartSpeed + Vector3.new(0, 18, 0)
end

local function finishRun()
	if not runActive then
		return
	end
	runActive = false
	local t = clock - runStart
	player:SetAttribute("RunActive", false)
	player:SetAttribute("LastRunTime", t)
	setState(S.Finishing)
	feedback(string.format("Finished! %.2fs", t), "finish")
	runRemote:FireServer("Finish")
end

local function relocate(reason: string)
	if not root then
		return
	end
	local target: BasePart? = lastRecovery
	if not target then
		-- no recovery point yet: back to the start of the run
		for _, zone in CollectionService:GetTagged("SlideStartZone") do
			if zone:IsA("BasePart") then
				target = zone
				break
			end
		end
	end
	if not target then
		return
	end
	local look = flatHeading(target.CFrame.LookVector)
	local spawnOffset = target:GetAttribute("SpawnOffset")
	local position = target.Position + (if typeof(spawnOffset) == "Vector3" then spawnOffset else Vector3.new(0, 3, 0))
	root.CFrame = CFrame.lookAt(position, position + look)
	root.AssemblyLinearVelocity = look * Config.MinCourseSpeed
	root.AssemblyAngularVelocity = Vector3.zero
	heading = look
	if align then
		align.CFrame = CFrame.lookAt(Vector3.zero, look)
	end
	progressPos = position
	progressTime = clock
	protectionUntil = clock + Config.RecoveryProtection
	if not controlled() then
		enterSlideMode()
	end
	setState(S.Recovering)
	feedback(if reason == "fall" then "Back on track!" else "Unstuck!", "recover")
	runRemote:FireServer("Recovered", reason)
end

local function restartToLobby()
	if not root then
		return
	end
	if controlled() then
		exitSlideMode()
	end
	runActive = false
	player:SetAttribute("RunActive", false)
	local spawn: BasePart? = nil
	for _, p in CollectionService:GetTagged("LobbySpawn") do
		if p:IsA("BasePart") then
			spawn = p
			break
		end
	end
	if spawn then
		local pos = spawn.Position + Vector3.new(0, 4, 0)
		root.CFrame = CFrame.lookAt(pos, pos + flatHeading(spawn.CFrame.LookVector))
		root.AssemblyLinearVelocity = Vector3.zero
	end
	setState(S.LobbyIdle)
	runRemote:FireServer("Restart")
end

---------------------------------------------------------------- ground probe
-- true for things that should bonk you; false for anything you slide on (pieces, berms, kickers,
-- platforms: everything with a Surface attribute) and soft/non-colliding stuff.
local function isHardObstacle(part: BasePart): boolean
	if not part.CanCollide or part:GetAttribute("Surface") ~= nil or part:GetAttribute("Berm") then
		return false
	end
	return true
end

local function probeGround(up: Vector3): (boolean, Vector3, number, BasePart?, Enum.Material?)
	assert(root)
	local reach = Config.RideHeight + Config.SnapDistance + 0.6
	local origin = root.Position
	local fwd = SlideMath.safeUnit(SlideMath.projectOnPlane(heading, up), heading) * 1.2
	local normalSum = Vector3.zero
	local hits = 0
	local centreDistance: number? = nil
	local part: BasePart? = nil
	local material: Enum.Material? = nil
	for i, offset in { Vector3.zero, fwd, -fwd } do
		local result = Workspace:Raycast(origin + offset, -up * reach, rayParams)
		if result then
			local angle = math.deg(math.acos(math.clamp(result.Normal.Y, -1, 1)))
			if angle <= Config.MaxGroundAngle then
				normalSum += result.Normal
				hits += 1
				local d = (origin + offset - result.Position):Dot(up)
				if i == 1 or centreDistance == nil then
					centreDistance = if i == 1 then d else math.min(centreDistance or d, d)
					if i == 1 or part == nil then
						part = if result.Instance:IsA("BasePart") then result.Instance else nil
						material = result.Material
					end
				end
			end
		end
	end
	if hits == 0 or centreDistance == nil then
		return false, Vector3.yAxis, math.huge, nil, nil
	end
	local d = centreDistance :: number
	return d <= Config.RideHeight + Config.SnapDistance, normalSum.Unit, d, part, material
end

---------------------------------------------------------------- zones
local function zoneEntered(tag: string, part: BasePart)
	if not root then
		return
	end
	if tag == "SlideStartZone" then
		if not controlled() then
			startSlide(part.CFrame.LookVector)
		end
	elseif tag == "FinishZone" then
		if runActive then
			finishRun()
		end
	elseif tag == "RecoveryPoint" then
		local order = part:GetAttribute("Order")
		local n = if type(order) == "number" then order else 0
		if runActive and n > lastRecoveryOrder then
			lastRecoveryOrder = n
			lastRecovery = part
		end
	elseif tag == "BoostPad" then
		if controlled() and state ~= S.Finishing then
			local boost = part:GetAttribute("Boost")
			local duration = part:GetAttribute("Duration")
			local add = if type(boost) == "number" then boost else Config.BoostPadSpeed
			local v = root.AssemblyLinearVelocity
			local dir = SlideMath.safeUnit(SlideMath.projectOnPlane(part.CFrame.LookVector, groundNormal), heading)
			root.AssemblyLinearVelocity = v + dir * add
			boostUntil = clock + (if type(duration) == "number" then duration else Config.BoostDuration)
			feedback("Boost!", "boost")
		end
	elseif tag == "SnowPile" then
		if controlled() and clock >= protectionUntil and state ~= S.Finishing then
			local slow = part:GetAttribute("Slow")
			local f = if type(slow) == "number" then slow else Config.SnowPileSlow
			root.AssemblyLinearVelocity *= (1 - f)
			lastSpeed = root.AssemblyLinearVelocity.Magnitude -- not a "bump" from the speed check
			protectionUntil = clock + 0.8
			setState(S.Bumped)
			feedback("Poof!", "bump")
		end
	elseif tag == "OutOfBounds" then
		if controlled() then
			relocate("fall")
		end
	end
end

local ZONE_TAGS = { "SlideStartZone", "FinishZone", "RecoveryPoint", "BoostPad", "SnowPile", "OutOfBounds" }

local function updateZones()
	assert(root)
	local pos = root.Position
	for _, tag in ZONE_TAGS do
		for _, inst in CollectionService:GetTagged(tag) do
			if not inst:IsA("BasePart") then
				continue
			end
			local part = inst :: BasePart
			local inside = SlideMath.insideBox(part.CFrame, part.Size, pos, 1)
			if inside and not insideZones[part] then
				insideZones[part] = true
				zoneEntered(tag, part)
			elseif not inside and insideZones[part] then
				insideZones[part] = nil
			end
		end
	end
end

---------------------------------------------------------------- per-step update
local function doJump(vtangent: Vector3, n: Vector3)
	assert(root)
	local up = (n + Vector3.yAxis).Unit
	root.AssemblyLinearVelocity = vtangent + up * Config.JumpVelocity
	lastJumpAt = clock
	jumpPressedAt = -math.huge
	grounded = false
	setState(S.Airborne)
end

local function readSteer(): number
	local s = steerAction:GetState()
	local x = if typeof(s) == "Vector2" then s.X else 0
	if touchLeft:GetState() == true then
		x -= 1
	end
	if touchRight:GetState() == true then
		x += 1
	end
	if math.abs(x) < 0.12 then
		x = 0
	end
	-- Studio-only test hooks: fixed steer value, or an autopilot that aims at the centre line
	if RunService:IsStudio() then
		local fixed = player:GetAttribute("TestSteer")
		if type(fixed) == "number" then
			return math.clamp(fixed, -1, 1)
		end
		if player:GetAttribute("TestAutopilot") == true and groundPart and root then
			local flow = getFlow(groundPart, groundNormal) or heading
			local right = flow:Cross(groundNormal).Unit
			local lateral = (root.Position - groundPart.Position):Dot(right)
			local aim = SlideMath.safeUnit(flow * 18 - right * lateral, flow)
			local off = SlideMath.signedAngle(heading, aim, groundNormal)
			return math.clamp(-off * 3, -1, 1)
		end
	end
	return math.clamp(x, -1, 1)
end

local function stepSlide(dt: number)
	assert(root and humanoid and align)
	local g = Workspace.Gravity
	local braking = brakeAction:GetState() == true
	steer += (readSteer() - steer) * SlideMath.alpha(Config.SteerSmoothing, dt)
	local model = character :: Model
	model:SetAttribute("Steer", steer)
	model:SetAttribute("Braking", braking)

	-- timed state transitions
	if state == S.StartingSlide and stateTime >= Config.StartDiveTime then
		setState(S.Sliding)
	elseif state == S.Landing and stateTime >= Config.LandingDuration then
		setState(S.Sliding)
	elseif state == S.Bumped and stateTime >= Config.BumpDuration then
		setState(S.Recovering)
	elseif state == S.Recovering and stateTime >= Config.RecoverDuration then
		setState(S.Sliding)
	end
	if state == S.Sliding and clock < boostUntil then
		setState(S.Boosting)
	elseif state == S.Boosting and clock >= boostUntil then
		setState(S.Sliding)
	end

	local jumpGrace = clock - lastJumpAt < 0.25
	local probeUp = if grounded then groundNormal else Vector3.yAxis
	local hit, n, distance, part, material = probeGround(probeUp)
	if jumpGrace or state == S.StartingSlide and stateTime < 0.15 then
		hit = false
	end

	local velocity = root.AssemblyLinearVelocity
	if hit then
		-- landing
		if not grounded and state == S.Airborne then
			setState(S.Landing)
			if clock - airStart >= Config.LandingFeedbackAirtime and clock - lastLandingFeedback > 1.5 then
				lastLandingFeedback = clock
				feedback("Nice landing!", "land")
			end
		end
		grounded = true
		lastGroundTime = clock
		groundPart = part
		groundDistance = distance
		surface = SurfaceDefinitions.resolve(part, material)
		groundNormal = SlideMath.safeUnit(groundNormal:Lerp(n, SlideMath.alpha(Config.NormalSmoothing, dt)), n)
		local normal = groundNormal

		local vt = SlideMath.projectOnPlane(velocity, normal)
		local speed = vt.Magnitude

		-- Unexpected speed loss this step = a contact. Only real obstacles (snowbanks, walls...) bonk you.
		-- Slide surfaces (piece seams, small elevation changes, landings, borders/berms) never cost
		-- momentum: speed is restored and you are redirected along the border instead.
		local lost = lastSpeed - speed
		local hardHit = false
		if lost > Config.SeamLossTolerance and (state == S.Sliding or state == S.Boosting or state == S.Landing) then
			local before = SlideMath.projectOnPlane(prevVelocity, normal)
			local probe = if before.Magnitude > 1 then Workspace:Spherecast(root.Position, 1.2, before.Unit * 4, rayParams) else nil
			hardHit = probe ~= nil and isHardObstacle(probe.Instance) and lost > Config.BumpSpeedLoss
			if not hardHit then
				local dir = SlideMath.safeUnit(before, SlideMath.safeUnit(vt, heading))
				if probe then
					-- grazing a border: slide along it, never into or back from it
					local wallN = SlideMath.safeUnit(SlideMath.projectOnPlane(probe.Normal, normal), -dir)
					if dir:Dot(wallN) < 0 then
						dir = SlideMath.safeUnit(SlideMath.projectOnPlane(dir, wallN) + wallN * 0.08, dir)
					end
				end
				vt = dir * lastSpeed
				speed = lastSpeed
			end
		end
		if hardHit and clock >= protectionUntil then
			setState(S.Bumped)
			protectionUntil = clock + 0.6
			feedback("Bonk!", "bump")
			-- deflect: find what we hit and slide along it instead of stopping dead
			local before = SlideMath.projectOnPlane(prevVelocity, normal)
			if before.Magnitude > 1 then
				local probe = Workspace:Spherecast(root.Position, 1.2, before.Unit * 4, rayParams)
				local flowDir = getFlow(part, normal) or SlideMath.safeUnit(before, heading)
				local along = flowDir
				if probe then
					local wallN = SlideMath.safeUnit(SlideMath.projectOnPlane(probe.Normal, normal), -before.Unit)
					along = SlideMath.safeUnit(SlideMath.projectOnPlane(flowDir, wallN) + wallN * 0.35, flowDir)
				end
				heading = along
				vt = along * math.max(speed, Config.DeflectSpeed)
				speed = vt.Magnitude
			end
		end

		-- steering: rotate heading around the surface normal
		heading = SlideMath.safeUnit(SlideMath.projectOnPlane(heading, normal), SlideMath.safeUnit(vt, heading))
		local turn = SlideMath.turnRate(speed, Config.TurnRateLow, Config.TurnRateHigh, Config.TurnSpeedRef) * surface.slideTurn
		if state == S.Bumped then
			turn *= 0.35
		end
		heading = SlideMath.rotate(heading, normal, -steer * rad(turn) * dt)

		-- course assist + never facing back up the course for long
		local flow = getFlow(part, normal)
		if flow and runActive then
			local off = SlideMath.signedAngle(heading, flow, normal)
			local offDeg = math.abs(math.deg(off))
			local rate = 0
			if offDeg > Config.AutoAlignAngle and math.abs(steer) < 0.5 then
				rate = Config.AutoAlignRate + Config.AssistRate
			elseif offDeg > Config.AssistAngle then
				rate = Config.AssistRate * math.clamp(1 - math.abs(steer) * 1.5, 0, 1)
			end
			if rate > 0 then
				local step = math.min(math.abs(off) - rad(Config.AssistAngle) * 0.5, rad(rate) * dt)
				if step > 0 then
					heading = SlideMath.rotate(heading, normal, math.sign(off) * step)
				end
			end
		end

		-- velocity direction follows heading with surface traction (ice drifts)
		if speed > 0.5 then
			local dir = vt / speed
			local k = SlideMath.alpha(Config.Traction * surface.traction, dt)
			vt = SlideMath.safeUnit(dir:Lerp(heading, k), heading) * speed
		else
			vt = heading * speed
		end

		-- soft course edges: near the edge of a SoftEdges piece, outward speed is cancelled and
		-- the heading eased inward, so players are guided back instead of slamming a wall
		if part and part:GetAttribute("SoftEdges") == true then
			local right = part.CFrame.RightVector
			local lateral = (root.Position - part.Position):Dot(right)
			local limit = part.Size.X / 2 - Config.SoftEdgeMargin
			if math.abs(lateral) > limit then
				local outward = right * math.sign(lateral)
				local outSpeed = vt:Dot(outward)
				if outSpeed > 0 then
					local depth = math.clamp((math.abs(lateral) - limit) / Config.SoftEdgeMargin, 0, 1)
					vt -= outward * outSpeed * math.clamp(depth * 0.6 + 0.4, 0, 1)
					local inward = SlideMath.safeUnit(SlideMath.projectOnPlane(heading - outward * 0.5, normal), heading)
					heading = SlideMath.safeUnit(heading:Lerp(inward, SlideMath.alpha(6, dt)), heading)
					lastSpeed = math.min(lastSpeed, vt.Magnitude) -- edge guidance is not a bump
				end
			end
		end

		-- slope acceleration
		vt += SlideMath.downhill(normal, g) * Config.SlopeGravityScale * surface.downhill * dt
		speed = vt.Magnitude

		-- deceleration
		local decel = surface.slideDecel * Config.SurfaceFrictionScale
			+ Config.Drag * speed * speed
			+ Config.CarveSpeedLoss * math.abs(steer) * speed
		if braking then
			decel += Config.BrakeDecel
		end
		if state == S.Finishing then
			decel += Config.FinishDecel
		end
		local floor = if runActive and state ~= S.Finishing
			then (if braking then Config.BrakeMinSpeed else Config.MinCourseSpeed * 0.5)
			else 0
		local newSpeed = math.max(speed - decel * dt, math.min(speed, floor))

		-- anti-stall: gently push along the course
		local pushDir = flow or heading
		if runActive and state ~= S.Finishing and not braking and newSpeed < Config.MinCourseSpeed then
			vt = SlideMath.safeUnit(vt, pushDir) * newSpeed + pushDir * Config.AutoPushAccel * dt
			newSpeed = vt.Magnitude
		end

		-- soft speed cap
		local cap = (if state == S.Boosting then Config.MaxBoostSpeed else Config.MaxSpeed) * surface.maxSpeed
		if newSpeed > cap then
			newSpeed = math.max(cap, newSpeed - Config.OverCapDecel * dt)
		end
		vt = SlideMath.safeUnit(vt, heading) * newSpeed

		-- hover spring along the normal (replaces the normal velocity component)
		local err = Config.RideHeight - distance
		local vn = math.clamp(err * Config.HoverStiffness, -Config.MaxStickVelocity, Config.MaxStickVelocity)
		root.AssemblyLinearVelocity = vt + normal * vn
		lastSpeed = newSpeed

		-- jump (buffered)
		if clock - jumpPressedAt <= Config.JumpBuffer and clock - lastJumpAt >= Config.JumpCooldown
			and state ~= S.Bumped and state ~= S.Finishing then
			doJump(vt, normal)
		end
	else
		-- airborne
		grounded = false
		groundPart = nil
		if state == S.Sliding or state == S.Boosting or state == S.Landing or state == S.Recovering then
			setState(S.Airborne)
			airStart = clock
		end
		local horizontal = Vector3.new(velocity.X, 0, velocity.Z)
		local hSpeed = horizontal.Magnitude
		if hSpeed > Config.MaxBoostSpeed then
			horizontal = horizontal.Unit * Config.MaxBoostSpeed
			hSpeed = Config.MaxBoostSpeed
		end
		if hSpeed > 2 then
			local turn = rad(Config.AirMaxTurn) * Config.AirSteerScale * -steer * dt
			horizontal = SlideMath.rotate(horizontal, Vector3.yAxis, turn)
			heading = horizontal.Unit
		end
		local newVelocity = Vector3.new(horizontal.X, velocity.Y, horizontal.Z)
		root.AssemblyLinearVelocity = newVelocity
		groundNormal = SlideMath.safeUnit(groundNormal:Lerp(Vector3.yAxis, SlideMath.alpha(3, dt)), Vector3.yAxis)
		lastSpeed = hSpeed
		-- coyote jump
		if clock - lastGroundTime <= Config.CoyoteTime and clock - jumpPressedAt <= Config.JumpBuffer
			and clock - lastJumpAt >= Config.JumpCooldown then
			doJump(horizontal, groundNormal)
		end
	end

	-- orientation: belly along the surface, facing the heading
	local up = groundNormal
	local look = SlideMath.safeUnit(SlideMath.projectOnPlane(heading, up), flatHeading(heading))
	align.CFrame = CFrame.lookAt(Vector3.zero, look, up)

	-- stuck detection by PROGRESS (not instantaneous speed, which nudges would reset):
	-- no 8-stud progress for StuckNudgeTime -> nudge; for StuckRelocateTime -> relocate
	if not runActive or state == S.Finishing or (root.Position - progressPos).Magnitude > 8 then
		progressPos = root.Position
		progressTime = clock
	end
	local stuckFor = clock - progressTime
	if stuckFor >= Config.StuckRelocateTime then
		relocate("stuck")
	elseif stuckFor >= Config.StuckNudgeTime and clock - lastNudge > 0.8 then
		lastNudge = clock
		local flow = getFlow(groundPart, groundNormal) or heading
		-- sidestep toward the course centre line (alternating if already centred)
		local right = flow:Cross(groundNormal).Unit
		local lateral = if groundPart then (root.Position - groundPart.Position):Dot(right) else 0
		local side = if math.abs(lateral) > 1 then -math.sign(lateral) else (if math.floor(clock) % 2 == 0 then 1 else -1)
		heading = SlideMath.safeUnit(flow + right * side * 0.6, flow)
		root.AssemblyLinearVelocity = heading * 16 + Vector3.new(0, 12, 0)
	end
	prevVelocity = root.AssemblyLinearVelocity

	-- fell off / far below the course: measured against the course route centre line
	local _, lateral, idx, _, height = route:project(root.Position, routeHint)
	if routeHint and math.abs(idx - routeHint) >= 10 then
		_, lateral, idx, _, height = route:project(root.Position)
	end
	routeHint = idx
	local halfWidth = route.nodes[idx].w / 2
	if height < -Config.FallBelowRecovery * 0.5 or (height < -12 and math.abs(lateral) > halfWidth + 6) then
		routeHint = nil
		relocate("fall")
	end

	-- finishing: once slow, stand up and celebrate
	if state == S.Finishing and (lastSpeed < 5 or stateTime > 3) and grounded then
		exitSlideMode()
		setState(S.Waddling)
		if character then
			character:SetAttribute("emote", "Celebrate")
			local c = character
			task.delay(3, function()
				if c:GetAttribute("emote") == "Celebrate" then
					c:SetAttribute("emote", nil)
				end
			end)
		end
	end
end

local function onPreSimulation(dt: number)
	dt = math.min(dt, 1 / 20)
	clock += dt
	stateTime += dt
	if not (character and humanoid and root) or humanoid.Health <= 0 then
		return
	end
	updateZones()
	if controlled() then
		stepSlide(dt)
		if runActive then
			player:SetAttribute("RunTime", clock - runStart)
		end
	else
		local moving = humanoid.MoveDirection.Magnitude > 0.1
		setState(if moving then S.Waddling else S.LobbyIdle)
	end
end

---------------------------------------------------------------- character lifecycle
local function onCharacter(newCharacter: Model)
	character = newCharacter
	humanoid = newCharacter:WaitForChild("Humanoid", 10) :: Humanoid?
	root = newCharacter:WaitForChild("HumanoidRootPart", 10) :: BasePart?
	if not (humanoid and root) then
		return
	end
	rayParams.FilterDescendantsInstances = { newCharacter }
	local attachment = root:FindFirstChild("SlideAttachment") :: Attachment?
	if not attachment then
		local a = Instance.new("Attachment")
		a.Name = "SlideAttachment"
		a.Parent = root
		attachment = a
	end
	local ao = Instance.new("AlignOrientation")
	ao.Name = "SlideAlign"
	ao.Mode = Enum.OrientationAlignmentMode.OneAttachment
	ao.Attachment0 = attachment
	ao.RigidityEnabled = false
	ao.Responsiveness = 28
	ao.MaxTorque = 1e7
	ao.MaxAngularVelocity = 30
	ao.Enabled = false
	ao.Parent = root
	align = ao
	humanoid:SetStateEnabled(Enum.HumanoidStateType.FallingDown, false)
	humanoid:SetStateEnabled(Enum.HumanoidStateType.Ragdoll, false)
	state = ""
	setState(S.LobbyIdle)
	runActive = false
	insideZones = {}
	context.Enabled = false
	player:SetAttribute("RunActive", false)
	humanoid.Died:Connect(function()
		context.Enabled = false
		runActive = false
	end)
end

jumpAction.Pressed:Connect(function()
	jumpPressedAt = clock
end)
restartAction.Pressed:Connect(function()
	restartToLobby()
end)

player.CharacterAdded:Connect(onCharacter)
if player.Character then
	task.spawn(onCharacter, player.Character)
end
RunService.PreSimulation:Connect(onPreSimulation)

-- Public hooks for HUD buttons (lobby restart etc.)
local restartBindable = Instance.new("BindableEvent")
restartBindable.Name = "RestartRun"
restartBindable.Event:Connect(restartToLobby)
restartBindable.Parent = player

-- Obstacle hits (ObstacleClient): Knockback:Fire(direction: Vector3, strength: number, label: string?)
-- Keeps most forward momentum, pushes you sideways, short Bumped wobble, then protection.
local knockBindable = Instance.new("BindableEvent")
knockBindable.Name = "Knockback"
knockBindable.Event:Connect(function(direction: Vector3, strength: number, label: string?)
	if not root or not controlled() or state == S.Finishing or clock < protectionUntil then
		return
	end
	local n = if grounded then groundNormal else Vector3.yAxis
	local push = SlideMath.safeUnit(SlideMath.projectOnPlane(direction, n), -heading)
	local v = root.AssemblyLinearVelocity
	local vt = SlideMath.projectOnPlane(v, n)
	local keep = math.max(vt.Magnitude * 0.6, Config.DeflectSpeed)
	local newV = SlideMath.safeUnit(vt, heading) * keep + push * math.clamp(strength, 0, 60) + n * 14
	root.AssemblyLinearVelocity = newV
	prevVelocity = newV
	lastSpeed = SlideMath.projectOnPlane(newV, n).Magnitude
	protectionUntil = clock + 1.2
	setState(S.Bumped)
	feedback(label or "Bonk!", "bump")
	runRemote:FireServer("Hit", label or "obstacle")
end)
knockBindable.Parent = player
