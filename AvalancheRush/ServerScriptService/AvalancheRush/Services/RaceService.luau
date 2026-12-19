--!strict
--[[
	RaceService (server) - Milestone 5: the server-authoritative round loop.

	WaitingForPlayers -> Intermission -> LoadingPlayers -> StartingCountdown -> Racing -> Finishing
	  -> Results -> Cleanup -> (WaitingForPlayers | Intermission)

	Queue: every player is queued by default (Player attr RaceQueued); the HUD toggle sends
	Remotes.RaceRequest "Queue" / "Unqueue". Unqueued players and late joiners practise freely
	through the start gate. Members are placed on a fair grid, frozen by the slide simulation until
	the synced GO (Player attr RaceHoldUntil, sim time), and their official time runs from GO
	(ProgressTrackingService.setRace). Leaving (R / START), resetting or disconnecting = DNF and never
	blocks the round. Results go to every client via Remotes.RaceResults.

	Replicated state: Workspace attrs RaceState, RaceStateEnds (server time), RaceGoAt (server time),
	RaceRacers, RaceNumber. Player attrs RaceQueued, InRace, RaceHoldUntil, RaceReset, RaceResultPlace.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local CollectionService = game:GetService("CollectionService")

local AR = ReplicatedStorage.AvalancheRush
local RaceConfig = require(AR.Config.RaceConfig)
local Progress = require(script.Parent.ProgressTrackingService)
local Flow = require(script.Parent.FlowService)
local RoundVariation = require(script.Parent.RoundVariationService)
local Profile = require(script.Parent.ProfileService)
local Leaderboard = require(script.Parent.LeaderboardService)
local GameModes = require(AR.Shared.GameModes) -- M11
local PrivateServer = require(script.Parent.PrivateServerService) -- M12

local RaceService = {}

type Member = { player: Player, slot: CFrame, finishT: number?, dnf: string?, best: number }

local members: { [Player]: Member } = {}
local goServer = 0
local resetCounter = 0
local raceNumber = 0
local lastRequest: { [Player]: number } = {}
local rotationIndex = 0

-- M11: next mode in the rotation (Studio: Workspace attr TestRaceMode forces one, e.g. "Crystal")
local function pickMode(): string
	local forced = if RunService:IsStudio() then workspace:GetAttribute("TestRaceMode") else nil
	if type(forced) == "string" and GameModes.Modes[forced] and not GameModes.Modes[forced].future then
		return forced
	end
	-- M12: a private server owner can fix the mode
	local psMode = if PrivateServer.isPrivate() then PrivateServer.settings().mode else "Rotation"
	if psMode ~= "Rotation" and GameModes.Modes[psMode] and not GameModes.Modes[psMode].future then
		return psMode
	end
	rotationIndex = rotationIndex % #GameModes.ROTATION + 1
	return GameModes.ROTATION[rotationIndex]
end

local function serverNow(): number
	return workspace:GetServerTimeNow()
end

local function setState(name: string, duration: number?)
	workspace:SetAttribute("RaceState", name)
	workspace:SetAttribute("RaceStateEnds", if duration then serverNow() + duration else nil)
end

local function minPlayers(): number
	return if RunService:IsStudio() then RaceConfig.StudioMinPlayers else RaceConfig.MinPlayers
end

local function rootOf(player: Player): BasePart?
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not humanoid or humanoid.Health <= 0 then
		return nil
	end
	return character:FindFirstChild("HumanoidRootPart") :: BasePart?
end

local function queued(): { Player }
	local list = {}
	for _, player in Players:GetPlayers() do
		if player:GetAttribute("RaceQueued") ~= false and rootOf(player) then
			table.insert(list, player)
		end
	end
	return list
end

local function sendToLobby(player: Player)
	resetCounter += 1
	player:SetAttribute("RaceReset", resetCounter)
end

-- 2 rows of 12 behind the start gate, all facing down the mountain
local function gridSlots(count: number): { CFrame }
	local zone: BasePart? = nil
	for _, z in CollectionService:GetTagged("SlideStartZone") do
		if z:IsA("BasePart") and z:IsDescendantOf(workspace) then
			zone = z
			break
		end
	end
	assert(zone, "RaceService: no SlideStartZone")
	local look = Vector3.new(zone.CFrame.LookVector.X, 0, zone.CFrame.LookVector.Z).Unit
	local right = look:Cross(Vector3.yAxis)
	local perRow = math.max(1, math.floor(zone.Size.X / RaceConfig.GridSpacing))
	local floorPos = zone.Position - Vector3.new(0, zone.Size.Y / 2, 0)
	local slots = {}
	for i = 1, count do
		local row = (i - 1) // perRow
		local col = (i - 1) % perRow
		local inRow = math.min(perRow, count - row * perRow)
		local x = (col - (inRow - 1) / 2) * RaceConfig.GridSpacing
		local p = floorPos - look * (6 + row * RaceConfig.GridRowGap) + right * x + Vector3.new(0, 3, 0)
		table.insert(slots, CFrame.lookAt(p, p + look))
	end
	return slots
end

local function placeOnGrid(m: Member)
	local root = rootOf(m.player)
	if root then
		root.CFrame = m.slot
		root.AssemblyLinearVelocity = Vector3.zero
	end
end

local function memberSet(): { [Player]: boolean }
	local set = {}
	for p in members do
		set[p] = true
	end
	return set
end

local function dnf(m: Member, why: string)
	if m.finishT == nil and m.dnf == nil then
		m.dnf = why
		m.player:SetAttribute("InRace", false)
	end
end

local function stillRacing(): number
	local n = 0
	for _, m in members do
		if m.finishT == nil and m.dnf == nil then
			n += 1
		end
	end
	return n
end

-- poll progress records: finishes, leavers, resets
local function updateMembers(): boolean
	local anyFinished = false
	local now = serverNow()
	for player, m in members do
		if player.Parent ~= Players then
			dnf(m, "Left the game")
			continue
		end
		local active, best, finishT = Progress.getRecord(player)
		if m.dnf == nil and m.finishT == nil then
			m.best = math.max(m.best, if active then best else 0)
			if finishT and finishT > goServer then
				m.finishT = finishT
				player:SetAttribute("RaceFinished", true) -- client: spectate the others until results
			elseif not active and now > goServer + 4 then
				dnf(m, "Left the race")
			end
		end
		if m.finishT then
			anyFinished = true
		end
	end
	return anyFinished
end

local function results(): { any }
	local list = {}
	for player, m in members do
		table.insert(list, m)
	end
	local mode = GameModes.current()
	local ranked = PrivateServer.isRanked() -- M12: custom private-server rules never touch official records
	local flowOf: { [Player]: number } = {}
	for player in members do
		local s = Flow.getSummary(player)
		flowOf[player] = if s then s.flow else 0
	end
	table.sort(list, function(a: Member, b: Member)
		if a.finishT and b.finishT then
			if mode.rankBy == "flow" and flowOf[a.player] ~= flowOf[b.player] then
				return flowOf[a.player] > flowOf[b.player] -- Crystal Rush: finishers ranked by Flow Score
			end
			return a.finishT < b.finishT
		elseif a.finishT or b.finishT then
			return a.finishT ~= nil
		end
		return a.best > b.best
	end)
	local finish = Progress.getFinishDistance()
	local out = {}
	for i, m in list do
		local entry = {
			place = i,
			name = m.player.DisplayName,
			userId = m.player.UserId,
			time = if m.finishT then m.finishT - goServer else nil,
			progress = if m.finishT then 1 else math.clamp(m.best / finish, 0, 1),
			status = if m.finishT then "Finished" else (m.dnf or "Did not finish"),
		}
		-- M6: run summary (Flow Score, Snowflakes picked up, challenges) and placement Snowflakes
		local summary = Flow.getSummary(m.player)
		entry.flow = if summary then summary.flow else 0
		entry.flakes = if summary then summary.flakes else 0
		entry.challenges = if summary then summary.challenges else 0
		table.insert(out, entry)
		if m.player.Parent == Players then
			m.player:SetAttribute("RaceResultPlace", i)
			if m.finishT then
				Flow.awardPlacement(m.player, i, #list)
			end
			Profile.recordRace(m.player, i, #list, m.finishT ~= nil) -- M8: race stats + achievements
			-- M11: per-mode personal bests (+ the Time Trial global board) - ranked rounds only (M12)
			entry.unranked = not ranked
			if ranked then
				local beat = Profile.recordModeResult(m.player, mode.id, { finished = m.finishT ~= nil, place = i, racers = #list, time = entry.time, flow = entry.flow })
				entry.newBestTime = beat.time == true
				entry.newBestFlow = beat.flow == true
				if mode.id == "TimeTrial" and entry.time then
					entry.boardBest = Leaderboard.submitTimeTrial(m.player, entry.time)
				end
			end
			local rec = Profile.modeRecord(m.player, mode.id)
			if rec then
				entry.pbTime = if rec.bestTime > 0 then rec.bestTime else nil
				entry.pbFlow = rec.bestFlow
			end
		end
	end
	return out
end

local function waitWhile(seconds: number, keepGoing: () -> boolean): boolean
	local deadline = os.clock() + seconds
	while os.clock() < deadline do
		if not keepGoing() then
			return false
		end
		task.wait(0.25)
	end
	return true
end

local function runRound()
	-- WaitingForPlayers ---------------------------------------------------------
	if #queued() < minPlayers() then
		setState("WaitingForPlayers")
		while #queued() < minPlayers() do
			task.wait(1)
		end
	end
	-- Intermission (practice stays open) ---------------------------------------------
	-- Studio-only test hook: Workspace attr TestRaceIntermission shortens the wait (ignored live)
	local testWait = if RunService:IsStudio() then workspace:GetAttribute("TestRaceIntermission") else nil
	local intermission = if typeof(testWait) == "number" then testWait
		elseif PrivateServer.isPrivate() then PrivateServer.settings().intermission -- M12
		else RaceConfig.Intermission
	setState("Intermission", intermission)
	workspace:SetAttribute("RoundMode", pickMode()) -- M11: before prepare - the layout is validated for this mode
	task.spawn(RoundVariation.prepare) -- M7: pick + validate this round's seeded layout meanwhile
	if not waitWhile(intermission, function()
		return #queued() >= minPlayers()
	end) then
		return -- someone unqueued/left: back to waiting
	end
	RoundVariation.awaitReady(10) -- the layout is fixed before anyone is placed on the grid
	-- LoadingPlayers: grid, freeze ------------------------------------------------------
	raceNumber += 1
	workspace:SetAttribute("RaceNumber", raceNumber)
	local entrants = queued()
	while #entrants > RaceConfig.MaxPlayers do
		table.remove(entrants) -- extra players wait for the next round
	end
	local slots = gridSlots(#entrants)
	table.clear(members)
	local loadTime, countdown = RaceConfig.LoadTime, RaceConfig.Countdown
	local holdUntil = time() + loadTime + countdown -- sim clock
	goServer = serverNow() + loadTime + countdown
	for i, player in entrants do
		members[player] = { player = player, slot = slots[i], finishT = nil, dnf = nil, best = 0 }
		player:SetAttribute("InRace", true)
		player:SetAttribute("RaceResultPlace", nil)
		player:SetAttribute("RaceFinished", nil)
		player:SetAttribute("ServerRunTime", nil)
		sendToLobby(player) -- stops a practice slide; then the grid teleport below
		player:SetAttribute("RaceHoldUntil", holdUntil)
	end
	workspace:SetAttribute("RaceRacers", #entrants)
	workspace:SetAttribute("RaceGoAt", goServer)
	Progress.setRace(memberSet(), goServer)
	setState("LoadingPlayers", loadTime)
	task.wait(0.3)
	for _, m in members do
		placeOnGrid(m)
	end
	task.wait(loadTime - 0.3)
	-- StartingCountdown: nobody moves ahead -----------------------------------------------
	setState("StartingCountdown", countdown)
	while serverNow() < goServer - 0.1 do
		for player, m in members do
			local root = rootOf(player)
			if player.Parent ~= Players then
				dnf(m, "Left the game")
			elseif root and (root.Position - m.slot.Position).Magnitude > 4 then
				placeOnGrid(m)
			end
		end
		task.wait(0.1)
	end
	-- Racing ---------------------------------------------------------------------------
	setState("Racing")
	task.delay(1.5, function()
		-- the sim only needs the hold until it has started the slide; clearing it stops a
		-- respawned character from auto-starting later
		for player in members do
			if player.Parent == Players then
				player:SetAttribute("RaceHoldUntil", nil)
			end
		end
	end)
	local hardEnd = goServer + RaceConfig.MaxRaceTime
	while serverNow() < hardEnd and stillRacing() > 0 do
		if updateMembers() then
			break
		end
		task.wait(0.25)
	end
	-- Finishing (grace after the first finisher) ---------------------------------------------
	if stillRacing() > 0 and serverNow() < hardEnd then
		local graceEnd = math.min(serverNow() + RaceConfig.FinishGrace, hardEnd)
		setState("Finishing", graceEnd - serverNow())
		while serverNow() < graceEnd and stillRacing() > 0 do
			updateMembers()
			task.wait(0.25)
		end
	end
	updateMembers()
	for _, m in members do
		dnf(m, "Did not finish")
	end
	-- Results ---------------------------------------------------------------------------
	local list = results()
	setState("Results", RaceConfig.Results)
	local resultsRemote = AR.Remotes.RaceResults :: RemoteEvent
	-- 2026-12-18: only the racers see this round's board (lobby / practice players don't)
	for player in members do
		if player.Parent == Players then
			resultsRemote:FireClient(player, raceNumber, list, GameModes.currentId())
		end
	end
	task.wait(RaceConfig.Results)
	-- Cleanup: everyone back to the lobby ---------------------------------------------------
	setState("Cleanup")
	Progress.setRace(nil, nil)
	for player in members do
		if player.Parent == Players then
			player:SetAttribute("InRace", false)
			player:SetAttribute("RaceFinished", nil)
			player:SetAttribute("RaceHoldUntil", nil)
			sendToLobby(player)
		end
	end
	table.clear(members)
	workspace:SetAttribute("RaceRacers", 0)
	workspace:SetAttribute("RaceGoAt", nil)
	task.wait(1)
end

function RaceService.start()
	local remote = AR.Remotes.RaceRequest :: RemoteEvent
	remote.OnServerEvent:Connect(function(player: Player, action: any)
		local now = os.clock()
		if now - (lastRequest[player] or 0) < RaceConfig.RequestCooldown then
			return
		end
		lastRequest[player] = now
		if action == "Queue" then
			player:SetAttribute("RaceQueued", true)
		elseif action == "Unqueue" then
			player:SetAttribute("RaceQueued", false)
		end
	end)
	local function onPlayer(player: Player)
		player:SetAttribute("RaceQueued", true)
		player.CharacterAdded:Connect(function()
			local m = members[player]
			if not m then
				return
			end
			local state = workspace:GetAttribute("RaceState")
			if state == "LoadingPlayers" or state == "StartingCountdown" then
				task.wait(0.5)
				placeOnGrid(m) -- respawned before GO: back to the grid
			else
				dnf(m, "Reset") -- character reset mid-race
			end
		end)
	end
	Players.PlayerAdded:Connect(onPlayer)
	for _, p in Players:GetPlayers() do
		onPlayer(p)
	end
	Players.PlayerRemoving:Connect(function(player)
		lastRequest[player] = nil
		local m = members[player]
		if m then
			dnf(m, "Left the game")
		end
	end)
	setState("WaitingForPlayers")
	task.spawn(function()
		while true do
			local ok, err = pcall(runRound)
			if not ok then
				warn("[AvalancheRush] race round failed:", err)
				Progress.setRace(nil, nil)
				for player in members do
					if player.Parent == Players then
						player:SetAttribute("InRace", false)
						player:SetAttribute("RaceHoldUntil", nil)
					end
				end
				table.clear(members)
				task.wait(3)
			end
		end
	end)
end

return RaceService
