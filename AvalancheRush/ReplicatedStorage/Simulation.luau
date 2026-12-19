--!strict
-- ReplicatedStorage/Simulation (ModuleScript)
-- The ONE entry point for all Server Authority gameplay. Started by its Client and Server child Scripts.
-- Mechanics do NOT go here: they go in the group modules listed in GROUPS.
-- Avalanche Rush change vs the template: input contexts are cloned from ServerStorage templates
-- (ServerStorage.AvalancheRush.InputTemplates) so bindings (composite A/D, gamepad, priority) stay editable.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local CONTEXT_NAMES = { "GameplayContext", "GameplayGlobalContext" }
local CONTEXT_NAME = "GameplayContext"

local GROUPS: { any } = {
	require(script.Sliding),
}

local module = {}

local function ensureInputContext(player: Player)
	local templates = game:GetService("ServerStorage"):WaitForChild("AvalancheRush"):WaitForChild("InputTemplates")
	for _, name in CONTEXT_NAMES do
		if player:FindFirstChild(name) == nil then
			local template = templates:FindFirstChild(name)
			if template then
				template:Clone().Parent = player
			end
		end
	end
end

local function checkActionNames()
	local seen = {}
	for _, group in GROUPS do
		for _, spec in group.Actions or {} do
			assert(not seen[spec.Name], "Two groups declare the action " .. spec.Name .. ": names must be unique")
			assert(spec.Name ~= "JumpAction", "JumpAction is a built-in action name: pick another")
			seen[spec.Name] = true
		end
	end
end

function module.Simulate(deltaTime: number)
	for _, player in Players:GetPlayers() do
		local character = player.Character
		if character == nil then continue end
		local root = character:FindFirstChild("HumanoidRootPart") :: BasePart?
		local humanoid = character:FindFirstChildOfClass("Humanoid")
		local context = player:FindFirstChild(CONTEXT_NAME)
		if root == nil or humanoid == nil or context == nil then continue end
		if RunService:GetPredictionStatus(root) == Enum.PredictionStatus.None then continue end
		for _, group in GROUPS do
			if group.SimulatePlayer then
				group.SimulatePlayer(player, humanoid, root, context, deltaTime)
			end
		end
	end
	for _, group in GROUPS do
		if group.Simulate then
			group.Simulate(deltaTime)
		end
	end
end

function module.Start()
	checkActionNames()
	for _, group in GROUPS do
		if group.Start then
			group.Start()
		end
	end
	if RunService:IsServer() then
		Players.PlayerAdded:Connect(ensureInputContext)
		for _, player in Players:GetPlayers() do
			ensureInputContext(player)
		end
	end
	-- sliding at 80 studs/s needs 60 Hz
	RunService:BindToSimulation(module.Simulate, Enum.StepFrequency.Hz60)
end

return module
