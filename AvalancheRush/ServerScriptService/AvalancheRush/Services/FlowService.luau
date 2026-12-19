--!strict
--[[
	FlowService (server) - Milestone 6. Server-validated Flow Score, combos, near-misses,
	Snowflake pickups, ring passes, clean landings and downhill challenges.

	Everything is computed from server state only: the server copy of the slide simulation (root
	attributes Run, RunT0, Fb) and positions swept between 20 Hz samples against the course data
	(Courses.<id>.flakes / rings / challenges). Clients only display results.
	  Player attrs: Flow, Combo, RunFlakes, RunChallenges, Snowflakes (session total)
	  Remotes.FlowEvent (to one player): kind, payload table - popups, flake confirmations, challenge UI.
	Anti-farming: each flake/ring/obstacle counts once per run; near misses need NearMissConfirm
	seconds without a bump; nothing is awarded outside an active run or while Finishing.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local CollectionService = game:GetService("CollectionService")

local AR = ReplicatedStorage.AvalancheRush
local FlowConfig = require(AR.Config.FlowConfig)
local CourseRoute = require(AR.Shared.CourseRoute)
local ObstacleTypes = require(AR.Shared.ObstacleTypes)
local CourseVariation = require(AR.Shared.CourseVariation)
local Profile = require(script.Parent.ProfileService) -- M8: Snowflakes + run stats go to the shared profile
local GameModes = require(AR.Shared.GameModes) -- M11: Crystal Rush multiplies flake/ring points

local ROOT_RADIUS = 1.3
local FlowService = {}

type Challenge = { def: any, count: number, laneT: number, legT: number, failed: boolean }
type Run = {
	id: number, flow: number, combo: number, flakes: number, challenges: number, snowflakes: number,
	gotFlake: { [number]: boolean }, gotRing: { [number]: boolean }, nearDone: { [Instance]: boolean },
	pending: { [Instance]: number }, lastBump: number, lastLanding: number, prevPos: Vector3?, hint: number?,
	challenge: Challenge?, doneChallenge: { [number]: boolean }, finished: boolean,
	airStart: number?, landPending: number?, gotHop: { [number]: boolean }, doneNames: { string }, recorded: boolean,
}

local route: any = nil
local remote: RemoteEvent = nil :: any
local runs: { [Player]: Run } = {}
local summaries: { [Player]: { flow: number, flakes: number, challenges: number } } = {}
local obstacles: { [Instance]: { def: any, params: any, base: CFrame, size: Vector3, ball: boolean } } = {}

local function send(player: Player, kind: string, payload: { [string]: any })
	remote:FireClient(player, kind, payload)
end

local function addSnowflakes(player: Player, run: Run?, n: number)
	if n <= 0 then
		return
	end
	Profile.addSnowflakes(player, n)
	if run then
		run.snowflakes += n
	end
end

local function multiplier(combo: number): number
	return 1 + FlowConfig.ComboStep * math.min(combo, FlowConfig.ComboCap)
end

local function award(player: Player, run: Run, key: string, label: string, extra: { [string]: any }?)
	local base = FlowConfig.Points[key] or 0
	if key == "Flake" or key == "Ring" then
		base *= GameModes.forPlayer(player).flakeMul -- Flow points only; Snowflake currency is unchanged
	end
	local pts = math.floor(base * multiplier(run.combo) + 0.5)
	run.flow += pts
	run.combo += 1
	player:SetAttribute("Flow", run.flow)
	player:SetAttribute("Combo", run.combo)
	local payload = { label = label, points = pts, combo = run.combo, mult = multiplier(run.combo) }
	for k, v in extra or {} do
		payload[k] = v
	end
	send(player, key, payload)
end

local function endCombo(player: Player, run: Run)
	if run.combo >= 3 then
		send(player, "ComboEnd", { combo = run.combo })
	end
	run.combo = 0
	player:SetAttribute("Combo", 0)
end

-- distance from point p to segment a-b
local function segDist(p: Vector3, a: Vector3, b: Vector3): number
	local ab = b - a
	local len2 = ab:Dot(ab)
	local t = if len2 > 0 then math.clamp((p - a):Dot(ab) / len2, 0, 1) else 0
	return (p - (a + ab * t)).Magnitude
end

-- first index in a dist-sorted row list with row[4] >= d
local function lowerBound(rows: { any }, d: number): number
	local lo, hi = 1, #rows + 1
	while lo < hi do
		local mid = (lo + hi) // 2
		if rows[mid][4] < d then
			lo = mid + 1
		else
			hi = mid
		end
	end
	return lo
end

local function clearance(o, cf: CFrame, p: Vector3): number
	if o.ball then
		return (p - cf.Position).Magnitude - o.size.X / 2 - ROOT_RADIUS
	end
	local rel = cf:PointToObjectSpace(p)
	local half = o.size / 2
	local ex = Vector3.new(math.max(math.abs(rel.X) - half.X, 0), math.max(math.abs(rel.Y) - half.Y, 0), math.max(math.abs(rel.Z) - half.Z, 0))
	return ex.Magnitude - ROOT_RADIUS
end

local function finishChallenge(player: Player, run: Run, completedLeg: boolean)
	local ch = run.challenge
	if not ch then
		return
	end
	run.challenge = nil
	local def = ch.def
	local ok = false
	if def.kind == "Clean" then
		ok = completedLeg and not ch.failed
	elseif def.kind == "Rings" or def.kind == "Flakes" then
		ok = ch.count >= def.target
	elseif def.kind == "Lane" then
		ok = ch.legT > 0 and ch.laneT / ch.legT >= FlowConfig.LaneFraction
	end
	run.doneChallenge[def.leg] = true
	if ok then
		run.challenges += 1
		table.insert(run.doneNames, def.name)
		player:SetAttribute("RunChallenges", run.challenges)
		addSnowflakes(player, run, FlowConfig.Snowflakes.Challenge)
		award(player, run, "Challenge", def.name .. " complete!", { name = def.name, snowflakes = FlowConfig.Snowflakes.Challenge })
	else
		send(player, "ChallengeFailed", { name = def.name })
	end
end

local function newRun(id: number, pos: Vector3): Run
	return {
		id = id, flow = 0, combo = 0, flakes = 0, challenges = 0, snowflakes = 0,
		gotFlake = {}, gotRing = {}, nearDone = {}, pending = {}, lastBump = -math.huge, lastLanding = -math.huge,
		prevPos = pos, hint = nil, challenge = nil, doneChallenge = {}, finished = false,
		airStart = nil, landPending = nil, gotHop = {}, doneNames = {}, recorded = false,
	}
end

local function stepPlayer(player: Player, now: number, dt: number)
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root then
		return
	end
	local r = root :: BasePart
	local runOn = r:GetAttribute("Run") == true
	local runId = r:GetAttribute("RunT0")
	local run = runs[player]
	if runOn and typeof(runId) == "number" and (run == nil or run.id ~= runId) then
		run = newRun(runId, r.Position)
		runs[player] = run
		for _, k in { "Flow", "Combo", "RunFlakes", "RunChallenges" } do
			player:SetAttribute(k, 0)
		end
		send(player, "RunStart", {})
	end
	if not run then
		return
	end
	local state = r:GetAttribute("State")
	if not runOn then
		if not run.finished and state == "Finishing" or (not run.finished and state == "Waddling" and typeof(r:GetAttribute("LastRun")) == "number" and (r:GetAttribute("LastRun") :: number) > 0) then
			-- finished: settle the challenge in progress, finish reward, summary
			run.finished = true
			finishChallenge(player, run, true)
			addSnowflakes(player, run, FlowConfig.Snowflakes.Finish)
			summaries[player] = { flow = run.flow, flakes = run.flakes, challenges = run.challenges }
			send(player, "Summary", { flow = run.flow, flakes = run.flakes, challenges = run.challenges, snowflakes = run.snowflakes, total = FlowService.activeChallenges() })
			if not run.recorded then
				run.recorded = true
				local t = r:GetAttribute("LastRun")
				Profile.recordRun(player, { finished = true, time = if typeof(t) == "number" and t > 0 then t else nil, flow = run.flow, flakes = run.flakes,
					challenges = run.challenges, done = run.doneNames, course = route.id or "GreatAvalanche" })
			end
		elseif not run.finished then
			run.challenge = nil -- left the run (restart / race cleanup): nothing settles
			if not run.recorded then
				-- unfinished run: earned flakes/challenges still count toward totals (never taken away)
				run.recorded = true
				Profile.recordRun(player, { finished = false, flow = run.flow, flakes = run.flakes, challenges = run.challenges, done = run.doneNames, course = route.id or "GreatAvalanche" })
			end
		end
		return
	end
	local pos = r.Position
	local prev = run.prevPos or pos
	run.prevPos = pos
	if (pos - prev).Magnitude > 60 then
		prev = pos -- relocation / respawn: never sweep across a teleport
	end
	local d, lat, idx = route:project(pos, run.hint)
	if run.hint and math.abs(idx - run.hint) >= 10 then
		d, lat, idx = route:project(pos)
	end
	run.hint = idx

	-- snowflakes
	local flakes = route.flakes
	local i = lowerBound(flakes, d - 40)
	while i <= #flakes and flakes[i][4] <= d + 40 do
		if not run.gotFlake[i] and CourseVariation.flakeOn(flakes[i]) then
			local f = flakes[i]
			if segDist(Vector3.new(f[1], f[2], f[3]), prev, pos) <= FlowConfig.FlakeRadius then
				run.gotFlake[i] = true
				run.flakes += 1
				player:SetAttribute("RunFlakes", run.flakes)
				addSnowflakes(player, run, FlowConfig.Snowflakes.PerFlake)
				if run.challenge and run.challenge.def.kind == "Flakes" and f[5] == run.challenge.def.leg then
					run.challenge.count += 1
					send(player, "ChallengeProgress", { count = run.challenge.count, target = run.challenge.def.target })
				end
				award(player, run, "Flake", "Snowflake", { id = i })
			end
		end
		i += 1
	end
	-- rings
	for ri, ring in route.rings do
		if not run.gotRing[ri] and math.abs(ring[4] - d) < 40 and segDist(Vector3.new(ring[1], ring[2], ring[3]), prev, pos) <= FlowConfig.RingRadius then
			run.gotRing[ri] = true
			if run.challenge and run.challenge.def.kind == "Rings" and ring[5] == run.challenge.def.leg then
				run.challenge.count += 1
				send(player, "ChallengeProgress", { count = run.challenge.count, target = run.challenge.def.target })
			end
			award(player, run, "Ring", "Ring!")
		end
	end
	-- near misses (only while actually sliding, never while Finishing)
	if state ~= "Finishing" then
		for model, o in obstacles do
			if run.nearDone[model] then
				continue
			end
			local isRoller = o.def == ObstacleTypes.Roller
			if not isRoller and (o.base.Position - pos).Magnitude > 45 then
				continue
			end
			local pendingAt = run.pending[model]
			if pendingAt then
				if run.lastBump >= pendingAt - 0.3 then
					run.pending[model] = nil
					run.nearDone[model] = true -- hit it: no reward for this one this run
				elseif now - pendingAt >= FlowConfig.NearMissConfirm then
					run.pending[model] = nil
					run.nearDone[model] = true
					award(player, run, "NearMiss", if run.combo % 2 == 0 then "Close Call!" else "Nice Dodge!")
				end
				continue
			end
			local params, present = CourseVariation.obstacle(model, o.params)
			local cf, active = o.def.pose(params, time(), o.base, route)
			if present and active then
				local gap = clearance(o, cf, pos)
				if gap > 0 and gap < FlowConfig.NearMissBand and now - run.lastBump > 0.8 then
					run.pending[model] = now
				end
			end
		end
	end
	-- clean landings: a kicker jump (once per kicker per run) landed with no bump right after.
	-- Kicker-only so jumping on the flat can't be farmed.
	if state == "Airborne" then
		run.airStart = run.airStart or now
	elseif run.airStart then
		local air = now - run.airStart
		run.airStart = nil
		if air >= 0.2 and (state == "Landing" or state == "Sliding") then
			for hi, hd in route.hops or {} do
				if not run.gotHop[hi] and d > hd - 10 and d < hd + 90 then
					run.gotHop[hi] = true
					run.landPending = now
					break
				end
			end
		end
	end
	if run.landPending and now - run.landPending >= 0.6 then
		if run.lastBump < run.landPending - 0.3 then
			award(player, run, "CleanLanding", "Clean landing!")
		end
		run.landPending = nil
	end
	-- challenges: the one whose leg contains the player
	local current = nil
	for _, def in route.challenges do
		if d >= def.from and d < def.to and CourseVariation.challengeOn(def, route.challenges) then
			current = def
			break
		end
	end
	if run.challenge and run.challenge.def ~= current then
		finishChallenge(player, run, d >= run.challenge.def.to)
	end
	if current and not run.challenge and not run.doneChallenge[current.leg] then
		run.challenge = { def = current, count = 0, laneT = 0, legT = 0, failed = false }
		send(player, "ChallengeStart", { name = current.name, hint = current.hint, kind = current.kind, target = current.target })
	end
	local ch = run.challenge
	if ch and ch.def.kind == "Lane" then
		ch.legT += dt
		local laneLat = ch.def.lat
		if laneLat ~= 0 and math.sign(lat) == math.sign(laneLat) and math.abs(lat) > math.abs(laneLat) then
			ch.laneT += dt
		end
	end
end

local function onFeedback(player: Player, root: BasePart)
	local fb = root:GetAttribute("Fb")
	if typeof(fb) ~= "string" then
		return
	end
	local kind = string.match(fb, "^[^|]*|([^|]*)|")
	local run = runs[player]
	if not run or root:GetAttribute("Run") ~= true then
		return
	end
	local now = os.clock()
	if kind == "bump" or kind == "recover" then
		run.lastBump = now
		if run.challenge and run.challenge.def.kind == "Clean" and not run.challenge.failed then
			run.challenge.failed = true
			send(player, "ChallengeProgress", { failed = true })
		end
		endCombo(player, run)
	end
end

local function registerObstacle(model: Instance)
	if not model:IsA("Model") or not model:IsDescendantOf(workspace) then
		return
	end
	local def = ObstacleTypes[model:GetAttribute("Kind") :: any]
	local base = model:GetAttribute("BaseCFrame")
	local mover = model.PrimaryPart
	if def and typeof(base) == "CFrame" and mover then
		local params = {}
		for k, dflt in def.defaults do
			local v = model:GetAttribute(k)
			params[k] = if v ~= nil and typeof(v) == typeof(dflt) then v else dflt
		end
		obstacles[model] = { def = def, params = params, base = base, size = mover.Size, ball = mover:IsA("Part") and mover.Shape == Enum.PartType.Ball }
	end
end

-- M7: challenges running this round (selection + open branches)
function FlowService.activeChallenges(): number
	local n = 0
	for _, def in route.challenges do
		if CourseVariation.challengeOn(def, route.challenges) then
			n += 1
		end
	end
	return n
end

-- for RaceService results
function FlowService.getSummary(player: Player): { flow: number, flakes: number, challenges: number }?
	local run = runs[player]
	if run then
		return { flow = run.flow, flakes = run.flakes, challenges = run.challenges }
	end
	return summaries[player]
end

function FlowService.awardPlacement(player: Player, place: number, racers: number)
	local n = FlowConfig.Snowflakes.Placement[place]
	if racers >= 2 and n then
		addSnowflakes(player, runs[player], n)
		send(player, "Placement", { place = place, snowflakes = n })
	end
end

function FlowService.start()
	route = CourseRoute.load(workspace:GetAttribute("CourseId") or "GreatAvalanche")
	remote = AR.Remotes.FlowEvent :: RemoteEvent
	for _, m in CollectionService:GetTagged("AR_Obstacle") do
		registerObstacle(m)
	end
	CollectionService:GetInstanceAddedSignal("AR_Obstacle"):Connect(registerObstacle)
	local function onPlayer(player: Player)
		player.CharacterAdded:Connect(function(character)
			local root = character:WaitForChild("HumanoidRootPart", 10) :: BasePart?
			if root then
				root:GetAttributeChangedSignal("Fb"):Connect(function()
					onFeedback(player, root)
				end)
			end
		end)
		if player.Character then
			local root = player.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
			if root then
				root:GetAttributeChangedSignal("Fb"):Connect(function()
					onFeedback(player, root)
				end)
			end
		end
	end
	Players.PlayerAdded:Connect(onPlayer)
	for _, p in Players:GetPlayers() do
		onPlayer(p)
	end
	Players.PlayerRemoving:Connect(function(p)
		runs[p] = nil
		summaries[p] = nil
	end)
	local acc = 0
	RunService.Heartbeat:Connect(function(dt)
		acc += dt
		if acc < FlowConfig.Tick then
			return
		end
		local step = acc
		acc = 0
		local now = os.clock()
		for _, player in Players:GetPlayers() do
			local ok, err = pcall(stepPlayer, player, now, step)
			if not ok then
				warn("[AvalancheRush] flow step failed", player.Name, err)
			end
		end
	end)
end

return FlowService
