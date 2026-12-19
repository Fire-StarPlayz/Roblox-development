--!strict
--[[
	SlideBridge (client renderer, OUTSIDE the simulation) - Server Authority conversion.
	The Simulation.Sliding group keeps all state in HumanoidRootPart attributes (Sl*). This script
	copies them every frame to the names the cosmetic/UI scripts already read, so those scripts did
	not need to change:
	  own character:  character SlideState / Steer / Braking / emote; player SlideFeedback, RunActive,
	                  RunTime, LastRunTime (local only)
	  other players:  character Steer / Braking / emote (ReplicatedSlideState comes from the server)
	(The slide InputContext stays enabled with Sink off: the server must see it enabled too, and the
	simulation ignores steering outside a slide, so WASD still walks in the lobby.)
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local SlideStates = require(ReplicatedStorage:WaitForChild("AvalancheRush").Shared.SlideStates)
local player = Players.LocalPlayer
local lastFeedback = ""

local function copy(inst: Instance, name: string, value: any)
	if inst:GetAttribute(name) ~= value then
		inst:SetAttribute(name, value)
	end
end

local function bridgeCosmetics(character: Model, root: BasePart, now: number)
	copy(character, "Steer", root:GetAttribute("Steer") or 0)
	copy(character, "Braking", root:GetAttribute("Brake") == true)
	local emoteUntil = root:GetAttribute("Emote")
	if typeof(emoteUntil) == "number" and now < emoteUntil then
		copy(character, "emote", "Celebrate")
	elseif character:GetAttribute("emote") == "Celebrate" then
		character:SetAttribute("emote", nil)
	end
end

RunService.RenderStepped:Connect(function()
	local now = time()
	for _, other in Players:GetPlayers() do
		local character = other.Character
		local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		if not (character and root) then
			continue
		end
		-- (M4) nothing is written to characters any more: Server Authority resets client-written
		-- character attributes on every correction. Cosmetic scripts read the root via SlideView.
		if other ~= player then
			continue
		end
		local fb = root:GetAttribute("Fb")
		if typeof(fb) == "string" and fb ~= "" and fb ~= lastFeedback then
			lastFeedback = fb
			player:SetAttribute("SlideFeedback", fb)
		end
		local run = root:GetAttribute("Run") == true
		copy(player, "RunActive", run)
		if run then
			local start = root:GetAttribute("RunT0")
			copy(player, "RunTime", if typeof(start) == "number" then math.max(0, now - start) else 0)
		end
		local last = root:GetAttribute("LastRun")
		copy(player, "LastRunTime", if typeof(last) == "number" and last >= 0 then last else nil)
	end
end)
