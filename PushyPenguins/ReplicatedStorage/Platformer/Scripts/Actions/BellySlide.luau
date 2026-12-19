--[[
	BellySlide - Pushy Penguins' signature move.

	The penguin flops onto its belly and keeps its own slide velocity, integrated each frame:
	  * entry speed = current speed + SLIDE_ENTRY_BONUS (at least SLIDE_MIN_ENTRY_SPEED)
	  * downhill slopes accelerate it, the surface's slideDecel slows it (ice barely slows it)
	  * steering is limited to SLIDE_TURN_RATE so walking still turns better
	  * ends when slow, airborne too long, special pressed again, or after hitting a wall
	  * jumping out of it (BaseJump) launches a momentum-keeping LongJump

	The velocity is applied with a plane-constrained LinearVelocity so gravity still works.
	Collision size never changes while sliding (fairness: same hitbox for everyone).
--]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local MovementConfig = require(ReplicatedStorage.PushyPenguins.Config.MovementConfig)
local getOrCreateAttachment = require(ReplicatedStorage.Utility.getOrCreateAttachment)

type SlideState = {
	velocity: Vector3,
	linearVelocity: LinearVelocity,
	startTime: number,
	airTime: number,
	bonkTime: number,
	connection: RBXScriptConnection?,
}

local Action = {
	effect = "Dash",
	sound = "Roll",
}

local states: { [any]: SlideState } = setmetatable({}, { __mode = "k" }) :: any
local lastEnded: { [any]: number } = setmetatable({}, { __mode = "k" }) :: any

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

local function cleanup(controller)
	local state = states[controller]
	if not state then
		return
	end
	states[controller] = nil
	lastEnded[controller] = os.clock()
	if state.connection then
		state.connection:Disconnect()
	end
	state.linearVelocity:Destroy()
end

function Action.perform(controller)
	if controller:getAction() ~= "None" then
		return
	end
	if os.clock() - (lastEnded[controller] or 0) < MovementConfig.SLIDE_COOLDOWN then
		return
	end

	local root: BasePart = controller.root
	local horizontal = flat(root.AssemblyLinearVelocity)
	local direction
	local input = flat(controller.inputDirection)
	if input.Magnitude > 0.2 then
		direction = input.Unit
	elseif horizontal.Magnitude > 2 then
		direction = horizontal.Unit
	else
		direction = flat(root.CFrame.LookVector).Unit
	end

	-- 2026-12-18 exploit fix: a dash just before the slide doesn't carry into it (dash -> land ->
	-- slide used to launch you at max slide speed). Within 0.5 s of a dash the entry speed starts
	-- from normal walking speed instead of the dash speed.
	local entryBase = horizontal.Magnitude
	local okDash, sinceDash = pcall(function()
		return controller:getTimeSinceAction("Dash")
	end)
	if okDash and type(sinceDash) == "number" and sinceDash < 0.5 then
		local humanoid = root.Parent and root.Parent:FindFirstChildOfClass("Humanoid")
		entryBase = math.min(entryBase, if humanoid then humanoid.WalkSpeed else 16)
	end
	local speed = math.max(entryBase + MovementConfig.SLIDE_ENTRY_BONUS, MovementConfig.SLIDE_MIN_ENTRY_SPEED)
	speed = math.min(speed, MovementConfig.SLIDE_MAX_SPEED)

	controller:setAction("BellySlide")

	local attachment = getOrCreateAttachment(root, "SlideAttachment")
	local linearVelocity = Instance.new("LinearVelocity")
	linearVelocity.Name = "SlideVelocity"
	linearVelocity.Attachment0 = attachment :: Attachment
	linearVelocity.RelativeTo = Enum.ActuatorRelativeTo.World
	linearVelocity.VelocityConstraintMode = Enum.VelocityConstraintMode.Plane
	linearVelocity.PrimaryTangentAxis = Vector3.xAxis
	linearVelocity.SecondaryTangentAxis = Vector3.zAxis
	linearVelocity.MaxForce = MovementConfig.SLIDE_FORCE_FACTOR * root.AssemblyMass
	linearVelocity.PlaneVelocity = Vector2.new(direction.X, direction.Z) * speed
	linearVelocity.Parent = root

	local state: SlideState = {
		velocity = direction * speed,
		linearVelocity = linearVelocity,
		startTime = os.clock(),
		airTime = 0,
		bonkTime = 0,
		connection = nil,
	}
	states[controller] = state

	-- Any action change (jump, stand up, stun, reset) ends the slide
	state.connection = controller.actionChanged:Connect(function()
		if controller:getAction() ~= "BellySlide" then
			cleanup(controller)
		end
	end)
end

-- Called every frame by Controller:update while this is the current action.
-- Returns true when it handled movement this frame.
function Action.update(controller, deltaTime: number): boolean
	local state = states[controller]
	if not state then
		controller:setAction("None")
		return false
	end

	local root: BasePart = controller.root
	local surface = controller.surface
	local grounded = controller:isGrounded()

	local speed = state.velocity.Magnitude
	local direction = if speed > 1e-3 then state.velocity / speed else flat(root.CFrame.LookVector).Unit

	-- Steering (reduced in the air), holding backwards brakes
	local input = flat(controller.inputDirection)
	if input.Magnitude > 0.1 then
		local target = input.Unit
		local dot = math.clamp(direction:Dot(target), -1, 1)
		local angle = math.acos(dot)
		local maxTurn = MovementConfig.SLIDE_TURN_RATE * surface.slideTurn * deltaTime * (if grounded then 1 else 0.5)
		if angle > 1e-3 then
			local sign = if direction:Cross(target).Y >= 0 then 1 else -1
			direction = CFrame.Angles(0, math.min(angle, maxTurn) * sign, 0):VectorToWorldSpace(direction)
		end
		if dot < -0.5 then
			speed -= 30 * deltaTime
		end
	end

	if grounded then
		state.airTime = 0
		-- Slope acceleration: component of gravity along the floor plane
		local n: Vector3 = controller.floorNormal
		local gravity = Vector3.new(0, -workspace.Gravity, 0)
		local alongFloor = gravity - n * gravity:Dot(n)
		local slopeDirection = flat(alongFloor)
		local goingUphill = slopeDirection:Dot(direction) < 0
		local slopeAccel = slopeDirection
			* (if goingUphill then MovementConfig.SLIDE_UPHILL_GRAVITY else MovementConfig.SLIDE_SLOPE_GRAVITY)
		local newVelocity = direction * speed + slopeAccel * deltaTime
		speed = newVelocity.Magnitude
		if speed > 1e-3 then
			direction = newVelocity / speed
		end
		-- Surface friction
		speed -= surface.slideDecel * deltaTime
	else
		state.airTime += deltaTime
		if state.airTime > MovementConfig.SLIDE_MAX_AIR_TIME then
			controller:setAction("None")
			return false
		end
	end

	speed = math.min(speed, MovementConfig.SLIDE_MAX_SPEED)

	-- Wall bonk: we're commanding speed but not actually moving
	local actualSpeed = flat(root.AssemblyLinearVelocity).Magnitude
	if speed > 15 and actualSpeed < speed * 0.35 and os.clock() - state.startTime > 0.1 then
		state.bonkTime += deltaTime
	else
		state.bonkTime = 0
	end
	if state.bonkTime > 0.1 then
		if speed >= MovementConfig.SLIDE_BONK_SPEED then
			controller:performAction("Stun", -direction)
		else
			controller:setAction("None")
		end
		return false
	end

	if speed < MovementConfig.SLIDE_END_SPEED and os.clock() - state.startTime > MovementConfig.SLIDE_MIN_TIME then
		controller:setAction("None")
		-- Carry the remaining speed into walking so the exit isn't a hard stop
		controller.moveDirection = direction * math.clamp(speed / controller.humanoid.WalkSpeed, 0, 1)
		return false
	end

	speed = math.max(speed, 0)
	state.velocity = direction * speed
	state.linearVelocity.PlaneVelocity = Vector2.new(direction.X, direction.Z) * speed

	-- Keep the humanoid facing the slide direction
	controller.moveDirection = direction
	controller.humanoid:Move(direction)
	return true
end

return Action
