--!strict
--[[
	ProgressTrackingService (server) - Milestone 2.
	Projects every sliding player onto the course route (CourseRoute) at 5 Hz and publishes
	server-computed progress as player attributes:
	  RaceActive (bool), Progress (0..1 of the finish line), Placement, Racers, Segment (name),
	  ServerRunTime / BestRunTime (seconds, set on a valid finish).
	Anti-cheat foundation: progress may only grow at a plausible rate (teleport-forward is ignored
	and counted), and a finish only counts if the server saw the player near the finish line.
	Run timing here is the authority; the client timer is cosmetic.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local AR = ReplicatedStorage.AvalancheRush
local CourseRoute = require(AR.Shared.CourseRoute)
local Config = require(AR.Config.SlidePhysicsConfig)

local TICK = 0.2
local START_WINDOW = 80 -- a run may only begin this close to the route start
local FINISH_TOLERANCE = 40

type Record = { active: boolean, hint: number?, best: number, startT: number, finishT: number?, flags: number, seg: number }

local ProgressTrackingService = {}
local records: { [Player]: Record } = {}
local route: any = nil
-- M5: during an official race RaceService sets the members and the GO instant (server time):
-- members' run clocks start exactly at GO, and placement is computed among members only.
local raceMembers: { [Player]: boolean }? = nil
local raceGo: number? = nil

local function flag(player: Player, rec: Record, why: string)
	rec.flags += 1
	player:SetAttribute("ProgressFlags", rec.flags)
	if RunService:IsStudio() or rec.flags % 10 == 1 then
		warn("[AvalancheRush] progress flag", player.Name, why)
	end
end

local function recordFor(player: Player): Record
	local rec = records[player]
	if not rec then
		rec = { active = false, best = 0, startT = 0, flags = 0, seg = 0 }
		records[player] = rec
	end
	return rec
end

local function onFinish(player: Player, rec: Record)
	if not rec.active or rec.finishT then
		return
	end
	if rec.best < route.finish - FINISH_TOLERANCE then
		flag(player, rec, string.format("finish claimed at %.0f/%.0f", rec.best, route.finish))
		return
	end
	local now = workspace:GetServerTimeNow()
	rec.finishT = now
	rec.best = route.finish
	local t = now - rec.startT
	player:SetAttribute("Progress", 1)
	player:SetAttribute("ServerRunTime", t)
	local best = player:GetAttribute("BestRunTime")
	if typeof(best) ~= "number" or t < best then
		player:SetAttribute("BestRunTime", t)
	end
	(AR.Remotes.RunEvent :: RemoteEvent):FireClient(player, "Finished", t, player:GetAttribute("Placement"))
end

local function step()
	local now = workspace:GetServerTimeNow()
	local racers = {}
	for _, player in Players:GetPlayers() do
		local rec = recordFor(player)
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		local state = character and character:GetAttribute("ReplicatedSlideState")
		if not root or state == nil or state == "LobbyIdle" or state == "Waddling" then
			if rec.active then
				rec.active = false
				player:SetAttribute("RaceActive", false)
			end
			continue
		end
		local r = root :: BasePart
		local dist, _, index, seg = route:project(r.Position, rec.hint)
		-- hint window lost (relocation, respawn): fall back to a full search
		if rec.hint and math.abs(index - rec.hint) >= 10 then
			dist, _, index, seg = route:project(r.Position)
		end
		rec.hint = index
		local restarting = state == "StartingSlide" and dist < START_WINDOW and (rec.finishT ~= nil or rec.best > START_WINDOW * 2)
		if not rec.active or restarting then
			if state == "StartingSlide" or (state == "Sliding" and dist < START_WINDOW) then
				rec.active, rec.best, rec.startT, rec.finishT, rec.seg = true, dist, now, nil, 0
				if raceMembers and raceMembers[player] and raceGo then
					rec.startT = raceGo
				end
				player:SetAttribute("RaceActive", true)
				player:SetAttribute("ServerRunTime", nil)
			else
				continue
			end
		end
		if not rec.finishT then
			local maxDelta = Config.MaxBoostSpeed * 1.6 * TICK + 30
			if dist - rec.best > maxDelta then
				flag(player, rec, string.format("progress jump %.0f -> %.0f", rec.best, dist))
				rec.best += maxDelta * 0.5
			elseif dist > rec.best then
				rec.best = dist
			end
			player:SetAttribute("Progress", math.clamp(rec.best / route.finish, 0, 1))
			if seg ~= rec.seg then
				rec.seg = seg
				player:SetAttribute("Segment", route:segmentName(seg))
			end
			if state == "Finishing" then
				onFinish(player, rec)
			end
		end
		if raceMembers == nil or raceMembers[player] then
			table.insert(racers, { player = player, rec = rec })
		end
	end
	-- placement: finished racers by finish time, then by distance
	table.sort(racers, function(a, b)
		local fa, fb = a.rec.finishT, b.rec.finishT
		if fa and fb then
			return fa < fb
		elseif fa or fb then
			return fa ~= nil
		end
		return a.rec.best > b.rec.best
	end)
	for i, entry in racers do
		entry.player:SetAttribute("Placement", i)
		entry.player:SetAttribute("Racers", #racers)
	end
end

function ProgressTrackingService.setRace(members: { [Player]: boolean }?, goServerTime: number?)
	raceMembers, raceGo = members, goServerTime
end

-- read-only view for RaceService: active, best distance, finish server time, start server time
function ProgressTrackingService.getRecord(player: Player): (boolean, number, number?, number)
	local rec = records[player]
	if not rec then
		return false, 0, nil, 0
	end
	return rec.active, rec.best, rec.finishT, rec.startT
end

function ProgressTrackingService.getFinishDistance(): number
	return route.finish
end

function ProgressTrackingService.getProgress(player: Player): number
	local rec = records[player]
	return if rec and rec.active then rec.best / route.finish else 0
end

function ProgressTrackingService.start()
	-- the active course is the Workspace attribute CourseId (set at edit time; M4: GreatAvalanche)
	route = CourseRoute.load(workspace:GetAttribute("CourseId") or "GreatAvalanche")
	workspace:SetAttribute("CourseId", route.id)
	Players.PlayerRemoving:Connect(function(player)
		records[player] = nil
	end)
	task.spawn(function()
		while true do
			task.wait(TICK)
			local ok, err = pcall(step)
			if not ok then
				warn("[AvalancheRush] progress step failed", err)
			end
		end
	end)
end

return ProgressTrackingService
