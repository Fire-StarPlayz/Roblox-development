--!strict
--[[
	PrivateServerService (server) - Milestone 12: supported private server settings.
	In a private server (game.PrivateServerId ~= "" and PrivateServerOwnerId ~= 0) the OWNER can change:
	  mode         - "Rotation" (standard) or one fixed mode (Rush / Mayhem / Speed / Crystal / TimeTrial)
	  interaction  - "Normal" | "Gentle" (bumps x0.6) | "Bouncy" (bumps x1.3)
	  obstacles    - "Normal" | "Light" (optional obstacles x0.5) | "Full" (every obstacle)
	  npcs         - true | false (NPC pack in races)
	  intermission - 15 | 30 | 45 seconds
	  time         - "Cycle" (day/night cycle) | "Day" | "Night"   (cosmetic: never affects records)
	  items        - "On" | "Off" (Mystery box power-ups; Off is not standard, so no records)
	Nothing here touches speed caps, jumps, shortcuts or recovery: no paid/exclusive advantage.
	Records: a round counts for official records (mode personal bests, Time Trial board) only when
	every setting is standard (mode = Rotation, Normal, Normal, npcs on, any intermission).
	Published as Workspace attrs: PrivateServer (bool), PrivateOwnerId, PS_Mode, PS_Interaction,
	PS_Obstacles, PS_Npcs, PS_Intermission, PS_Ranked. Remotes.PrivateServerRequest (RF):
	  ("Set", key, value) -> ok, message   (owner only, whitelisted values, rate limited)
	Studio test hook: Workspace attr TestPrivateServerOwner = userId pretends this is a private server.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local AR = ReplicatedStorage.AvalancheRush
local PrivateServerService = {}

local ALLOWED: { [string]: { any } } = {
	mode = { "Rotation", "Rush", "Mayhem", "Speed", "Crystal", "TimeTrial" },
	interaction = { "Normal", "Gentle", "Bouncy" },
	obstacles = { "Normal", "Light", "Full" },
	npcs = { true, false },
	intermission = { 15, 30, 45 },
	time = { "Cycle", "Day", "Night" },
	items = { "On", "Off" },
}
local STANDARD = { mode = "Rotation", interaction = "Normal", obstacles = "Normal", npcs = true, items = "On" }
local ATTR = { mode = "PS_Mode", interaction = "PS_Interaction", obstacles = "PS_Obstacles", npcs = "PS_Npcs", intermission = "PS_Intermission", time = "PS_Time", items = "PS_Items" }
PrivateServerService.ALLOWED = ALLOWED

local settings = { mode = "Rotation", interaction = "Normal", obstacles = "Normal", npcs = true, intermission = 15, time = "Cycle", items = "On" }
local ownerId = 0
local lastRequest: { [Player]: number } = {}

function PrivateServerService.isPrivate(): boolean
	return ownerId ~= 0
end
function PrivateServerService.settings(): any
	return settings
end
function PrivateServerService.isRanked(): boolean
	if ownerId == 0 then
		return true
	end
	for k, v in STANDARD do
		if (settings :: any)[k] ~= v then
			return false
		end
	end
	return true
end

local function publish()
	workspace:SetAttribute("PrivateServer", ownerId ~= 0)
	workspace:SetAttribute("PrivateOwnerId", if ownerId ~= 0 then ownerId else nil)
	for k, attr in ATTR do
		workspace:SetAttribute(attr, if ownerId ~= 0 then (settings :: any)[k] else nil)
	end
	workspace:SetAttribute("PS_Ranked", PrivateServerService.isRanked())
end

local function handle(player: Player, action: any, key: any, value: any): (boolean, string)
	local now = os.clock()
	if now - (lastRequest[player] or 0) < 0.3 then
		return false, "Slow down"
	end
	lastRequest[player] = now
	if ownerId == 0 or player.UserId ~= ownerId then
		return false, "Only the server owner can change settings"
	end
	if action ~= "Set" or type(key) ~= "string" or not ALLOWED[key] then
		return false, "Bad request"
	end
	if not table.find(ALLOWED[key], value) then
		return false, "Not allowed"
	end
	(settings :: any)[key] = value
	publish()
	return true, if PrivateServerService.isRanked() then "Saved - standard rules (records count)" else "Saved - custom rules: races here are unranked"
end

function PrivateServerService.start()
	if game.PrivateServerId ~= "" and game.PrivateServerOwnerId ~= 0 then
		ownerId = game.PrivateServerOwnerId
	elseif RunService:IsStudio() then
		local t = workspace:GetAttribute("TestPrivateServerOwner")
		if type(t) == "number" then
			ownerId = t
		end
	end
	local remote = AR.Remotes:FindFirstChild("PrivateServerRequest") :: RemoteFunction?
	if not remote then
		local rf = Instance.new("RemoteFunction")
		rf.Name = "PrivateServerRequest"
		rf.Parent = AR.Remotes
		remote = rf
	end
	(remote :: RemoteFunction).OnServerInvoke = handle
	publish()
	Players.PlayerRemoving:Connect(function(p)
		lastRequest[p] = nil
	end)
end

return PrivateServerService
