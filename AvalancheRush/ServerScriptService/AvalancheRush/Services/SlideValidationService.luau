--!strict
--[[
	SlideValidationService (server) - Milestone 1 scope.
	* Receives movement-state changes (SlideState remote), validates name + rate limit, and
	  replicates them to other clients via character attribute "ReplicatedSlideState".
	* Receives run events (Start/Finish/Recovered/Restart) - logged only in M1. Official race
	  timing, checkpoint order and rewards become server-authoritative in Milestone 5; the
	  client-reported values are NEVER trusted for rewards.
	* Samples root speed per player and counts implausible readings (> MaxBoostSpeed * 1.6)
	  - logged, never punished on a single sample (network jitter tolerance).
--]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local AR = ReplicatedStorage.AvalancheRush
local SlideStates = require(AR.Shared.SlideStates)
local Config = require(AR.Config.SlidePhysicsConfig)

local SlideValidationService = {}

local RATE_WINDOW = 1
local RATE_MAX = 30 -- state changes per second (normal play is < 10)

local buckets: { [Player]: { t: number, n: number } } = {}
local suspicious: { [Player]: number } = {}

local function allow(player: Player): boolean
	local now = os.clock()
	local b = buckets[player]
	if not b or now - b.t > RATE_WINDOW then
		buckets[player] = { t = now, n = 1 }
		return true
	end
	b.n += 1
	return b.n <= RATE_MAX
end

function SlideValidationService.start()
	local stateRemote = AR.Remotes.SlideState :: RemoteEvent
	local runRemote = AR.Remotes.RunEvent :: RemoteEvent
	stateRemote.OnServerEvent:Connect(function(player, newState)
		if not allow(player) or not SlideStates.isValid(newState) then
			return
		end
		local character = player.Character
		if character then
			character:SetAttribute("ReplicatedSlideState", newState)
		end
		-- hide the default touch thumbstick while sliding (slide HUD shows its own buttons)
		local touchMode = if SlideStates.isSlideControlled(newState)
			then Enum.DevTouchMovementMode.Scriptable
			else Enum.DevTouchMovementMode.UserChoice
		if player.DevTouchMovementMode ~= touchMode then
			player.DevTouchMovementMode = touchMode
		end
	end)
	runRemote.OnServerEvent:Connect(function(player, kind, detail)
		if not allow(player) or type(kind) ~= "string" or #kind > 20 then
			return
		end
		if RunService:IsStudio() then
			print(string.format("[AvalancheRush] %s run event: %s %s", player.Name, kind, tostring(detail or "")))
		end
	end)
	Players.PlayerRemoving:Connect(function(player)
		buckets[player] = nil
		suspicious[player] = nil
	end)
	-- light plausibility sampling (2 Hz)
	task.spawn(function()
		while true do
			task.wait(0.5)
			for _, player in Players:GetPlayers() do
				local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
				if root then
					local v = root.AssemblyLinearVelocity
					local horizontal = Vector3.new(v.X, 0, v.Z).Magnitude
					if horizontal > Config.MaxBoostSpeed * 1.6 then
						suspicious[player] = (suspicious[player] or 0) + 1
						if suspicious[player] % 10 == 1 then
							warn("[AvalancheRush] implausible speed", player.Name, math.floor(horizontal))
						end
					end
				end
			end
		end
	end)
end

return SlideValidationService
