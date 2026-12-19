--!strict
--[[
	CharacterService (server)
	* Every penguin part goes in collision group "Penguins" (penguins pass through each other in
	  Milestone 1; controlled bumping arrives with the multiplayer milestone).
	* Visual parts never collide/query/touch; the HumanoidRootPart is the only collider
	  (2 x 2.6 x 2, identical for every player and every cosmetic).
	* Spawns players on the LobbySpawn part, waits for Player.Presence == Connected first
	  (pre-roll ads / loading) as per current Roblox guidance.
--]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")

local CharacterService = {}

local function lobbySpawnCFrame(): CFrame?
	for _, p in CollectionService:GetTagged("LobbySpawn") do
		if p:IsA("BasePart") then
			local pos = p.Position + Vector3.new((math.random() - 0.5) * 8, 4, (math.random() - 0.5) * 4)
			return CFrame.lookAt(pos, pos + Vector3.new(p.CFrame.LookVector.X, 0, p.CFrame.LookVector.Z))
		end
	end
	return nil
end

local function setupCharacter(character: Model)
	local slideRoot = character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if slideRoot then
		-- Server Authority: the slide sim can't write CustomPhysicalProperties, so the root is always frictionless
		slideRoot.CustomPhysicalProperties = PhysicalProperties.new(0.7, 0, 0, 100, 100)
	end
	character:SetAttribute("PenguinRig", true)
	for _, d in character:GetDescendants() do
		if d:IsA("BasePart") then
			-- R6 Humanoids force Torso/Head CanCollide on, so visual parts go in a group that
			-- collides with nothing (measured: the flat sliding Torso dragged on the slope).
			d.CollisionGroup = if d.Name == "HumanoidRootPart" then "Penguins" else "PenguinVisual"
			if d.Name ~= "HumanoidRootPart" then
				d.CanCollide = false
				d.CanQuery = false
				d.CanTouch = false
				d.Massless = true
			end
		end
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid then
		humanoid.BreakJointsOnDeath = false
		humanoid.RequiresNeck = false
	end
	local root = character:FindFirstChild("HumanoidRootPart") :: BasePart?
	local cf = lobbySpawnCFrame()
	if root and cf then
		character:PivotTo(cf)
	end
	character:SetAttribute("ReplicatedSlideState", "LobbyIdle")
end

local function loadWhenConnected(player: Player)
	if player.Presence ~= Enum.PlayerPresence.Connected then
		player:GetPropertyChangedSignal("Presence"):Wait()
	end
	if player.Parent and not player.Character then
		player:LoadCharacterAsync()
	end
end

function CharacterService.start()
	Players.CharacterAutoLoads = false
	local function onPlayer(player: Player)
		player.CharacterAdded:Connect(setupCharacter)
		player.CharacterAdded:Connect(function(character)
			local humanoid = character:WaitForChild("Humanoid") :: Humanoid
			humanoid.Died:Connect(function()
				task.wait(2)
				if player.Parent then
					player:LoadCharacterAsync()
				end
			end)
		end)
		task.spawn(loadWhenConnected, player)
	end
	Players.PlayerAdded:Connect(onPlayer)
	for _, p in Players:GetPlayers() do
		onPlayer(p)
	end
end

return CharacterService
