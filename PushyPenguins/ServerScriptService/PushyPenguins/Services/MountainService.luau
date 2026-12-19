--!strict
--[[
	MountainService (server) - Great Mountain run logic on top of CheckpointService.

	* Run timer: starts when a player activates the gate checkpoint (Mountain_1), stops at the
	  Summit checkpoint. Times are only valid if every checkpoint was reached in order during
	  this run (CheckpointService enforces order; we also require the run to have started at 1
	  in this session and reject impossibly fast runs).
	* Region completion + summit events go to the client (MountainEvent) and to listeners
	  (ProgressionService awards Snowflakes / achievements).
	* Summit return portal: teleports to the village and clears the active course.
--]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local CheckpointService = require(ServerScriptService.PushyPenguins.Services.CheckpointService)

local remotes = ReplicatedStorage.PushyPenguins.Remotes
local mountainEvent = remotes:FindFirstChild("MountainEvent") :: RemoteEvent

local MIN_SUMMIT_TIME = 240 -- seconds; faster than this is not a legitimate full ascent

local MountainService = {}

type Run = { startedAt: number, lastOrder: number, valid: boolean }
local runs: { [Player]: Run } = {}
local listeners: { [string]: { (...any) -> () } } = { RegionComplete = {}, Summit = {}, RunStarted = {} }

function MountainService.on(eventName: string, fn: (...any) -> ())
	table.insert(listeners[eventName], fn)
end

local function emit(eventName: string, ...)
	for _, fn in listeners[eventName] do
		task.spawn(fn, ...)
	end
end

local function getVillageSpawn(): BasePart?
	local village = workspace:FindFirstChild("World") and workspace.World:FindFirstChild("Village")
	return village and village:FindFirstChild("VillageSpawn") :: BasePart?
end

function MountainService.returnToVillage(player: Player)
	local character = player.Character
	local spawn = getVillageSpawn()
	if not (character and spawn) then
		return
	end
	CheckpointService.clearActive(player)
	cancelRun(player, "Back in the village")
	character:PivotTo(spawn.CFrame * CFrame.new(0, 4, 0))
	character:SetAttribute("respawnCount", (character:GetAttribute("respawnCount") or 0) + 1)
	mountainEvent:FireClient(player, "ReturnedToVillage")
end

-- 2026-12-18 exploit fix: a run is cancelled (not just marked invalid) the moment it stops being a
-- clean climb: skipped checkpoint, region lift, return portal, or another course's checkpoint.
-- The client stops its timer and shows UNTIMED until the player walks back through the gate.
local function cancelRun(player: Player, reason: string)
	if runs[player] then
		runs[player] = nil
		mountainEvent:FireClient(player, "RunCancelled", reason)
	end
end

local function onReached(player: Player, part: BasePart, isNew: boolean)
	if part:GetAttribute("Course") ~= "Mountain" then
		cancelRun(player, "Left the mountain")
		return
	end
	local order = part:GetAttribute("Order") :: number
	local now = os.clock()
	if order == 1 then
		-- (re)start the timed run from the gate
		runs[player] = { startedAt = now, lastOrder = 1, valid = true }
		mountainEvent:FireClient(player, "RunStarted", workspace:GetServerTimeNow())
		emit("RunStarted", player)
		return
	end
	local run = runs[player]
	if run then
		if order == run.lastOrder + 1 then
			run.lastOrder = order
		elseif order > run.lastOrder + 1 then
			cancelRun(player, "Checkpoint skipped")
			run = nil
		end
	end
	if part:GetAttribute("RegionComplete") and isNew then
		local regionName = part:GetAttribute("Region")
		local index = part:GetAttribute("RegionIndex")
		mountainEvent:FireClient(player, "RegionComplete", regionName, index)
		emit("RegionComplete", player, regionName, index)
	end
	if part:GetAttribute("Summit") then
		local time: number? = nil
		if run and run.valid and run.lastOrder == order then
			local t = now - run.startedAt
			if t >= MIN_SUMMIT_TIME then
				time = t
			end
		end
		runs[player] = nil
		mountainEvent:FireClient(player, "Summit", time, isNew)
		emit("Summit", player, time, isNew)
	end
end

local function bindPortal(portal: Instance)
	local prompt = portal:FindFirstChildOfClass("ProximityPrompt")
	if prompt then
		prompt.Triggered:Connect(MountainService.returnToVillage)
	end
end

function MountainService.start()
	CheckpointService.onReached(onReached)
	CheckpointService.onMoved(function(player)
		cancelRun(player, "Teleported")
	end)
	for _, portal in CollectionService:GetTagged("ReturnPortal") do
		bindPortal(portal)
	end
	CollectionService:GetInstanceAddedSignal("ReturnPortal"):Connect(bindPortal)
	Players.PlayerRemoving:Connect(function(player)
		runs[player] = nil
	end)
end

return MountainService
