--[[
	ObstacleClient (RunContext = Client) - animates every obstacle from ONE loop.

	Each frame (before physics): t = synced server time; every obstacle's type module computes
	its pose from t; all parts move with a single workspace:BulkMoveTo. Platform velocities are
	set from the frame-to-frame motion so penguins standing on them ride along.

	Obstacles farther than CULL_DISTANCE from the camera are skipped (their pose is a pure
	function of time, so they are correct again the moment they come back in range).
	Works with StreamingEnabled: models register/unregister as they stream in and out.
--]]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Obstacles = ReplicatedStorage:WaitForChild("PushyPenguins"):WaitForChild("Obstacles")
local Kinematics = require(Obstacles:WaitForChild("Kinematics"))
local ObstacleTypes = require(Obstacles:WaitForChild("ObstacleTypes"))

local CULL_DISTANCE = 350
local camera = Workspace.CurrentCamera

type Entry = { model: Model, typeModule: any, state: any, prev: { CFrame }?, prevT: number? }
local entries: { [Model]: Entry } = {}

local function register(instance: Instance)
	if not instance:IsA("Model") or entries[instance] then
		return
	end
	-- Wait briefly for parts to stream in (models should use Atomic streaming)
	local deadline = os.clock() + 5
	while not Kinematics.getMover(instance) and os.clock() < deadline do
		task.wait()
	end
	local typeModule, state = ObstacleTypes.create(instance, true)
	if not typeModule then
		warn("[ObstacleClient] Skipping", instance:GetFullName(), state)
		return
	end
	entries[instance] = { model = instance, typeModule = typeModule, state = state, prev = nil, prevT = nil }
end

local function unregister(instance: Instance)
	entries[instance :: Model] = nil
end

local partsBuffer: { BasePart } = {}
local cframeBuffer: { CFrame } = {}

local function step()
	local t = Kinematics.now()
	local cameraPosition = camera.CFrame.Position
	table.clear(partsBuffer)
	table.clear(cframeBuffer)

	for model, entry in entries do
		if not model.Parent then
			entries[model] = nil
			continue
		end
		local pivot = model:GetPivot().Position
		if (pivot - cameraPosition).Magnitude > CULL_DISTANCE then
			entry.prev = nil
			continue
		end

		local state = entry.state
		entry.typeModule.evaluate(state, t)
		if entry.typeModule.render then
			entry.typeModule.render(state, t)
		end

		local prev = entry.prev
		local dt = if entry.prevT then t - entry.prevT else 0
		for i, part in state.parts do
			local cf = state.cframes[i]
			table.insert(partsBuffer, part)
			table.insert(cframeBuffer, cf)
			-- Velocity from actual motion this frame, so standing penguins are carried
			if part.CanCollide and prev and prev[i] and dt > 1e-4 then
				local linear = (cf.Position - prev[i].Position) / dt
				local axis, angle = (cf.Rotation * prev[i].Rotation:Inverse()):ToAxisAngle()
				part.AssemblyLinearVelocity = linear
				part.AssemblyAngularVelocity = axis * (angle / dt)
			end
		end
		if not prev then
			prev = {}
			entry.prev = prev
		end
		for i, cf in state.cframes do
			(prev :: { CFrame })[i] = cf
		end
		entry.prevT = t
	end

	if #partsBuffer > 0 then
		Workspace:BulkMoveTo(partsBuffer, cframeBuffer, Enum.BulkMoveMode.FireCFrameChanged)
	end
end

CollectionService:GetInstanceAddedSignal("Obstacle"):Connect(function(instance)
	task.spawn(register, instance)
end)
CollectionService:GetInstanceRemovedSignal("Obstacle"):Connect(unregister)
for _, instance in CollectionService:GetTagged("Obstacle") do
	task.spawn(register, instance)
end

RunService.PreSimulation:Connect(step)
