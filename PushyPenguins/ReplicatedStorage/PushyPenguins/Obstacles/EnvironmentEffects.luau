--[[
	EnvironmentEffects - hazards and wind acting on YOUR penguin (client, used by Controller).

	Hazards: any part tagged "Hazard" overlapping the penguin knocks it back with the Stun action
	(playful bonk, never lethal). Attributes: KnockbackSpeed (default 38), KnockbackHeight (default 4).
	A short grace period follows each hit so hazards can't chain-stun you.

	Wind: obstacles with ObstacleType "Wind" push you along the zone's LookVector while you are
	inside the zone box, scaled by the gust timeline (Types.Wind.factor). Rotating zones are spun by
	ObstacleClient, so the zone's current LookVector is always the live wind direction.
	Shelters: a part tagged "WindShelter" between you and the wind (within SHELTER_RANGE upwind)
	blocks that zone's sideways push - duck behind ice walls to wait out a gust.
--]]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Obstacles = ReplicatedStorage.PushyPenguins.Obstacles
local Kinematics = require(Obstacles.Kinematics)
local Wind = require(Obstacles.Types.Wind)

local HIT_GRACE = 1.2
local HITBOX = Vector3.new(2.4, 3.4, 2.4)
local SHELTER_RANGE = 7
local shelterParams = RaycastParams.new()
shelterParams.FilterType = Enum.RaycastFilterType.Include
local function refreshShelters()
	shelterParams.FilterDescendantsInstances = CollectionService:GetTagged("WindShelter")
end
refreshShelters()
CollectionService:GetInstanceAddedSignal("WindShelter"):Connect(refreshShelters)
CollectionService:GetInstanceRemovedSignal("WindShelter"):Connect(refreshShelters)

local EnvironmentEffects = {}
EnvironmentEffects.__index = EnvironmentEffects

function EnvironmentEffects.new(character: Model, root: BasePart)
	local overlap = OverlapParams.new()
	overlap.FilterType = Enum.RaycastFilterType.Exclude
	overlap.FilterDescendantsInstances = { character }

	local attachment = Instance.new("Attachment")
	attachment.Name = "EnvironmentAttachment"
	attachment.Parent = root
	local force = Instance.new("VectorForce")
	force.Name = "WindForce"
	force.Attachment0 = attachment
	force.RelativeTo = Enum.ActuatorRelativeTo.World
	force.ApplyAtCenterOfMass = true
	force.Force = Vector3.zero
	force.Parent = root

	local self = setmetatable({
		root = root,
		overlap = overlap,
		force = force,
		lastHit = -math.huge,
		windParams = {} :: { [Model]: any },
		pendingBump = nil :: { any }?,
		bumpConnection = nil :: RBXScriptConnection?,
	}, EnvironmentEffects)
	-- Server-validated flipper bumps arrive here (BumpService) and play as a Stun knockback
	local bumpEvent = ReplicatedStorage.PushyPenguins.Remotes:FindFirstChild("BumpEvent")
	if bumpEvent then
		self.bumpConnection = bumpEvent.OnClientEvent:Connect(function(kind, dir, speed, height)
			if kind == "Bumped" and typeof(dir) == "Vector3" then
				self.pendingBump = { dir, speed, height }
			end
		end)
	end
	return self
end

function EnvironmentEffects:getWindZones(): { Model }
	local zones = {}
	for _, model in CollectionService:GetTagged("Obstacle") do
		if model:IsA("Model") and model:GetAttribute("ObstacleType") == "Wind" and Kinematics.getMover(model) then
			table.insert(zones, model)
			if not self.windParams[model] then
				self.windParams[model] = Kinematics.readParams(model, Wind.defaults)
			end
		end
	end
	return zones
end

function EnvironmentEffects:update(controller, _deltaTime: number)
	local root = self.root
	local now = Kinematics.now()

	-- Hazards
	local action = controller:getAction()
	if self.pendingBump then
		local b = self.pendingBump
		self.pendingBump = nil
		if action ~= "Stun" then
			self.lastHit = os.clock()
			controller:performAction("Stun", b[1], b[2], b[3])
			return
		end
	end
	if os.clock() - self.lastHit > HIT_GRACE and action ~= "Stun" and action ~= "Recover" then
		local parts = Workspace:GetPartBoundsInBox(root.CFrame, HITBOX, self.overlap)
		for _, part in parts do
			if part:HasTag("Hazard") then
				local away = root.Position - part.Position
				away = Vector3.new(away.X, 0, away.Z)
				local push = part.AssemblyLinearVelocity
				push = Vector3.new(push.X, 0, push.Z)
				local direction = if away.Magnitude > 0.1 then away.Unit else -root.CFrame.LookVector
				if push.Magnitude > 2 then
					direction = (direction + push.Unit * 1.5).Unit
				end
				local speed = part:GetAttribute("KnockbackSpeed")
				local height = part:GetAttribute("KnockbackHeight")
				self.lastHit = os.clock()
				controller:performAction(
					"Stun",
					direction,
					if type(speed) == "number" then speed else 38,
					if type(height) == "number" then height else 4
				)
				break
			end
		end
	end

	-- Wind
	local push = Vector3.zero
	for _, model in self:getWindZones() do
		local zone = Kinematics.getMover(model) :: BasePart
		local p = zone.CFrame:PointToObjectSpace(root.Position)
		local half = zone.Size / 2
		if math.abs(p.X) <= half.X and math.abs(p.Y) <= half.Y and math.abs(p.Z) <= half.Z then
			local params = self.windParams[model]
			local f = Wind.factor(params, now)
			if f > 0 then
				local dir = zone.CFrame.LookVector
				local flatDir = Vector3.new(dir.X, 0, dir.Z)
				local sheltered = false
				if flatDir.Magnitude > 0.5 and #shelterParams.FilterDescendantsInstances > 0 then
					sheltered = Workspace:Raycast(root.Position, -flatDir.Unit * SHELTER_RANGE, shelterParams) ~= nil
				end
				if not sheltered then
					push += dir * params.Strength * f
				end
			end
		end
	end
	self.force.Force = push * root.AssemblyMass
	controller.character:SetAttribute("inWind", push.Magnitude > 0.1)
end

function EnvironmentEffects:destroy()
	self.force:Destroy()
	if self.bumpConnection then self.bumpConnection:Disconnect() end
end

return EnvironmentEffects
