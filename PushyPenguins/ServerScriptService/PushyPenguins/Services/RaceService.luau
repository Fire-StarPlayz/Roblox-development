--!strict
--[[
	RaceService (server) - Penguin Rush state machine.

	WaitingForPlayers -> Intermission -> GeneratingCourse -> LoadingPlayers -> Countdown -> Racing
	-> Results -> Cleanup -> (back to WaitingForPlayers)

	* Queue = standing in the glowing queue ring at the village race entrance (tag RaceQueueZone).
	  2+ queued: ranked race. 1 queued for SOLO_WAIT seconds: unranked solo practice.
	* Only players loaded at LoadingPlayers race; late arrivals queue for the next round.
	* GO time is a server timestamp broadcast to everyone (same countdown for all).
	* Finish is validated: all race checkpoints in order (CheckpointService) + not faster than the
	  course's minimum plausible time. Rewards are granted once, server-side.
	* Leavers are removed; the race ends when nobody is left racing, everyone finished, the grace
	  period after the first finisher ran out, or MAX_RACE_TIME passed.
--]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local RaceConfig = require(ReplicatedStorage.PushyPenguins.Config.RaceConfig)
local Services = ServerScriptService.PushyPenguins.Services
local CheckpointService = require(Services.CheckpointService)
local CourseGenerator = require(ServerScriptService.PushyPenguins.Race.CourseGenerator)

local remotes = ReplicatedStorage.PushyPenguins.Remotes
local stateRemote = remotes:FindFirstChild("RaceState") :: RemoteEvent
local spectateRemote = remotes:FindFirstChild("RaceSpectate") :: RemoteEvent

local RaceService = {}

type Racer = { player: Player, finished: boolean, place: number?, time: number?, startRespawns: number, left: boolean }
local state = "WaitingForPlayers"
local round = 0
local racers: { [Player]: Racer } = {}
local course: any = nil
local goTime = 0
local resultListeners: { (any) -> () } = {}

function RaceService.onResults(fn: (any) -> ())
	table.insert(resultListeners, fn)
end

function RaceService.getState(): string
	return state
end

function RaceService.isRacing(player: Player): boolean
	local r = racers[player]
	return r ~= nil and not r.left and (state == "Countdown" or state == "Racing")
end

function RaceService.currentMode(): string?
	return course and course.mode
end

local function broadcast(info: { [string]: any })
	info.state = state
	info.round = round
	stateRemote:FireAllClients(info)
	workspace:SetAttribute("RaceState", state)
end

local function queuedPlayers(): { Player }
	local list = {}
	local zone = CollectionService:GetTagged("RaceQueueZone")[1] :: BasePart?
	if not zone then return list end
	for _, p in Players:GetPlayers() do
		local root = p.Character and p.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
		if root then
			local rel = zone.CFrame:PointToObjectSpace(root.Position)
			if math.abs(rel.X) < zone.Size.X / 2 and math.abs(rel.Z) < zone.Size.Z / 2 and rel.Y > -2 and rel.Y < 12 then
				table.insert(list, p)
			end
		end
	end
	return list
end

local function villageReturnCFrame(index: number): CFrame
	local zone = CollectionService:GetTagged("RaceQueueZone")[1] :: BasePart?
	local base = if zone then zone.CFrame else CFrame.new(70, 40, 170)
	return base * CFrame.new(((index - 1) % 6 - 2.5) * 5, 4, -16 - ((index - 1) // 6) * 5)
end

local function podiumCFrame(place: number): CFrame?
	local podium = workspace:FindFirstChild("RacePodium", true)
	local step = podium and podium:FindFirstChild("Place" .. place)
	if not (step and step:IsA("BasePart")) then return nil end
	-- winners stand on top, facing the village plaza (the same way the place numbers face)
	local pos = step.Position + Vector3.new(0, step.Size.Y / 2 + 3.5, 0)
	local hub = Vector3.new(-120, pos.Y, 120)
	return CFrame.lookAt(pos, hub)
end

local function activeRacerCount(): (number, number)
	local active, finished = 0, 0
	for _, r in racers do
		if not r.left then
			active += 1
			if r.finished then finished += 1 end
		end
	end
	return active, finished
end

local finishedOrder: { Racer } = {}
local function onFinishTouched(hit: BasePart)
	if state ~= "Racing" or not course then return end
	local character = hit.Parent
	local player = character and Players:GetPlayerFromCharacter(character)
	local r = player and racers[player]
	if not r or r.finished or r.left then return end
	local progress = CheckpointService.getProgress(player :: Player, course.raceId)
	if not progress or progress.highest < course.checkpointCount then return end -- skipped checkpoints
	local t = workspace:GetServerTimeNow() - goTime
	if t < course.minTime then
		warn("[RaceService] implausible finish rejected", (player :: Player).Name, t)
		return
	end
	r.finished = true
	r.time = t
	table.insert(finishedOrder, r)
	r.place = #finishedOrder
	broadcast({ event = "Finished", userId = (player :: Player).UserId, name = (player :: Player).DisplayName, place = r.place, time = t })
end

local function setState(s: string)
	state = s
end

local function runRound()
	-- WaitingForPlayers / Intermission
	setState("WaitingForPlayers")
	local soloSince: number? = nil
	while true do
		local q = queuedPlayers()
		broadcast({ queued = #q, needed = RaceConfig.MIN_PLAYERS, soloIn = if soloSince then math.max(0, RaceConfig.SOLO_WAIT - (os.clock() - soloSince)) else nil })
		if #q >= RaceConfig.MIN_PLAYERS then break end
		if #q == 1 then
			soloSince = soloSince or os.clock()
			if os.clock() - soloSince >= RaceConfig.SOLO_WAIT then break end
		else
			soloSince = nil
		end
		task.wait(1)
	end
	round += 1
	local modeKey = RaceConfig.ModeRotation[(round - 1) % #RaceConfig.ModeRotation + 1]
	local difficultyKey = RaceConfig.DifficultyRotation[(round - 1) % #RaceConfig.DifficultyRotation + 1]
	local daily = round % RaceConfig.DAILY_EVERY == 0
	local seed = if daily then (os.time() // 86400) else math.floor((os.clock() * 1000003) % 2147483647) + round * 7919
	if daily then modeKey = "Classic"; difficultyKey = "Medium" end

	setState("Intermission")
	local endsAt = workspace:GetServerTimeNow() + RaceConfig.INTERMISSION
	while workspace:GetServerTimeNow() < endsAt do
		local q = queuedPlayers()
		broadcast({ queued = #q, endsAt = endsAt, mode = modeKey, difficulty = difficultyKey, daily = daily })
		if #q == 0 then return end -- everyone left the queue: start over
		task.wait(1)
	end
	local entrants = queuedPlayers()
	if #entrants == 0 then return end
	while #entrants > RaceConfig.MAX_PLAYERS do table.remove(entrants) end
	local ranked = #entrants >= RaceConfig.MIN_PLAYERS

	-- GeneratingCourse
	setState("GeneratingCourse")
	broadcast({ mode = modeKey, difficulty = difficultyKey })
	local raceId = "Race" .. round
	course = CourseGenerator.generate(seed, modeKey, difficultyKey, raceId)
	course.raceId = raceId
	course.ranked = ranked
	course.daily = daily
	if course.fallback then modeKey = course.mode; difficultyKey = course.difficulty end
	for _, line in CollectionService:GetTagged("RaceFinish") do
		if line:IsDescendantOf(course.model) then
			(line :: BasePart).Touched:Connect(onFinishTouched)
		end
	end

	-- LoadingPlayers
	setState("LoadingPlayers")
	broadcast({ mode = modeKey, difficulty = difficultyKey })
	table.clear(racers)
	table.clear(finishedOrder)
	local loadDeadline = os.clock() + RaceConfig.LOAD_TIMEOUT
	for i, p in entrants do
		if p.Parent and p.Character then
			local spawnCF = course.spawns[i]
			pcall(function() p:RequestStreamAroundAsync(spawnCF.Position, math.max(1, loadDeadline - os.clock())) end)
			p.Character:PivotTo(spawnCF)
			CheckpointService.forceCheckpoint(p, course.startCheckpointId)
			p.Character:SetAttribute("respawnCount", (p.Character:GetAttribute("respawnCount") or 0) + 1)
			p.Character:SetAttribute("BumpEnabled", RaceConfig.Modes[modeKey].bumping)
			racers[p] = { player = p, finished = false, startRespawns = p.Character:GetAttribute("respawnCount") or 0, left = false }
		end
	end
	task.wait(1.5)

	-- Countdown (same server timestamp for everyone)
	setState("Countdown")
	goTime = workspace:GetServerTimeNow() + RaceConfig.COUNTDOWN
	local names = {}
	for p in racers do table.insert(names, p.DisplayName) end
	broadcast({ goTime = goTime, mode = modeKey, difficulty = difficultyKey, ranked = ranked, daily = daily, seed = seed, racers = names, fallback = course.fallback })
	task.wait(RaceConfig.COUNTDOWN)
	course.barrier.CanCollide = false
	course.barrier.Transparency = 1

	-- Racing
	setState("Racing")
	broadcast({ goTime = goTime, mode = modeKey, difficulty = difficultyKey, checkpoints = course.checkpointCount, raceId = raceId })
	local firstFinishAt: number? = nil
	while true do
		task.wait(0.25)
		local active, finished = activeRacerCount()
		if finished > 0 and not firstFinishAt then
			firstFinishAt = os.clock()
			broadcast({ event = "Grace", endsAt = workspace:GetServerTimeNow() + RaceConfig.FINISH_GRACE })
		end
		local elapsed = workspace:GetServerTimeNow() - goTime
		if active == 0 or finished >= active or elapsed > RaceConfig.MAX_RACE_TIME
			or (firstFinishAt and os.clock() - firstFinishAt > RaceConfig.FINISH_GRACE) then
			break
		end
	end

	-- Results
	setState("Results")
	local results = { mode = modeKey, difficulty = difficultyKey, ranked = ranked, daily = daily, seed = seed, entries = {}, finishers = #finishedOrder, raceId = raceId }
	local winnerMargin: number? = nil
	if #finishedOrder >= 2 then
		winnerMargin = (finishedOrder[2].time :: number) - (finishedOrder[1].time :: number)
	end
	for p, r in racers do
		local respawns = if p.Character then (p.Character:GetAttribute("respawnCount") or 0) - r.startRespawns else 99
		table.insert(results.entries, {
			player = p, userId = p.UserId, name = p.DisplayName, place = r.place, time = r.time, finished = r.finished,
			left = r.left, clean = respawns <= 0, photoFinish = r.place == 1 and winnerMargin ~= nil and winnerMargin < 0.5,
		})
	end
	table.sort(results.entries, function(a, b) return (a.place or 999) < (b.place or 999) end)
	for _, fn in resultListeners do
		local ok, err = pcall(fn, results)
		if not ok then warn("[RaceService] result listener:", err) end
	end
	-- client copy (no Player objects)
	local clientEntries = {}
	for _, e in results.entries do
		table.insert(clientEntries, { userId = e.userId, name = e.name, place = e.place, time = e.time, finished = e.finished, reward = e.reward, pb = e.pb, newPb = e.newPb, achievements = e.achievements })
	end
	broadcast({ results = clientEntries, mode = modeKey, difficulty = difficultyKey, ranked = ranked, daily = daily, finishers = #finishedOrder, endsAt = workspace:GetServerTimeNow() + RaceConfig.RESULTS_TIME })
	-- podium celebration in the village
	for i, p in entrants do
		local r = racers[p]
		if r and not r.left and p.Character then
			local target = (r.place and r.place <= 3 and podiumCFrame(r.place)) or villageReturnCFrame(i)
			p.Character:PivotTo(target)
			p.Character:SetAttribute("respawnCount", (p.Character:GetAttribute("respawnCount") or 0) + 1)
			p.Character:SetAttribute("BumpEnabled", nil)
			if r.place and r.place <= 3 then p.Character:SetAttribute("emote", "Celebrate") end
			CheckpointService.clearActive(p)
		end
	end
	task.wait(RaceConfig.RESULTS_TIME)

	-- Cleanup
	setState("Cleanup")
	broadcast({})
	for p in racers do
		if p.Character and p.Character:GetAttribute("emote") == "Celebrate" then p.Character:SetAttribute("emote", nil) end
		p.ReplicationFocus = nil
	end
	CheckpointService.forgetCourse(raceId)
	if course and course.model then course.model:Destroy() end
	course = nil
	table.clear(racers)
end

function RaceService.start()
	Players.PlayerRemoving:Connect(function(p)
		local r = racers[p]
		if r then r.left = true end
	end)
	-- resetting mid-race keeps you in (CheckpointService respawns you at your race checkpoint)
	spectateRemote.OnServerEvent:Connect(function(player, targetUserId)
		if type(targetUserId) ~= "number" then
			player.ReplicationFocus = nil
			return
		end
		local target = Players:GetPlayerByUserId(targetUserId)
		local root = target and target.Character and target.Character:FindFirstChild("HumanoidRootPart")
		if root and racers[target :: Player] and not racers[player] then
			player.ReplicationFocus = root :: BasePart
		end
	end)
	task.spawn(function()
		while true do
			local ok, err = pcall(runRound)
			if not ok then
				warn("[RaceService] round crashed, cleaning up:", err)
				if course and course.model then course.model:Destroy() end
				course = nil
				table.clear(racers)
			end
			task.wait(1)
		end
	end)
end

return RaceService
