--!strict
--[[
	EmoteService (server) - 2026-12-18. Lobby emotes: Wave, Dance, Head tilt, Cheer (keys 1-4 or the
	little emote bar). The client asks (Remotes.EmoteRequest); the server checks the name, a short
	cooldown and that the penguin isn't racing, then sets the character attribute "emote" (which
	replicates, so everyone sees it) and clears it after EMOTE_TIME. Purely visual: PenguinAnimation-
	Controller poses the body; moving cancels the pose there.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local AR = ReplicatedStorage.AvalancheRush

local EmoteService = {}

local EMOTES = { Wave = true, Dance = true, HeadTilt = true, Cheer = true }
local EMOTE_TIME = 4
local COOLDOWN = 0.6

local lastAsk: { [Player]: number } = {}
local token: { [Player]: number } = {}

function EmoteService.start()
	local remote = AR.Remotes:WaitForChild("EmoteRequest") :: RemoteEvent
	remote.OnServerEvent:Connect(function(player, name)
		if type(name) ~= "string" or not EMOTES[name] then
			return
		end
		local now = os.clock()
		if now - (lastAsk[player] or 0) < COOLDOWN then
			return
		end
		lastAsk[player] = now
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		if not character or not root or root:GetAttribute("Run") == true then
			return -- lobby only
		end
		local t = (token[player] or 0) + 1
		token[player] = t
		-- same emote twice = stop it
		if character:GetAttribute("emote") == name then
			character:SetAttribute("emote", nil)
			return
		end
		character:SetAttribute("emote", name)
		task.delay(EMOTE_TIME, function()
			if token[player] == t and character.Parent and character:GetAttribute("emote") == name then
				character:SetAttribute("emote", nil)
			end
		end)
	end)
	Players.PlayerRemoving:Connect(function(p)
		lastAsk[p] = nil
		token[p] = nil
	end)
end

return EmoteService
