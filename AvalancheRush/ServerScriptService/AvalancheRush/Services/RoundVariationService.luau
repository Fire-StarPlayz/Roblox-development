--!strict
--[[
	RoundVariationService (server) - Milestone 7. Picks, validates and applies each round's seed
	for CourseVariation (shared module; read that for what varies).

	  prepare()        - at Intermission start: try up to MaxTries random seeds; the first that passes
	                     validation becomes Workspace.RoundSeed. None pass -> seed 0 (fallback layout).
	  awaitReady(t)    - LoadingPlayers waits for prepare() (players are moved only after it is set)
	  validateSeed(s)  - reachability + reaction-time check, also used by Tools/CourseValidator:
	      every obstacle cluster is replayed at RaceSpeed with a penguin that can move LatRate studs/s
	      sideways, for entry times spread over 8 s; a cluster's score is the share of entry times
	      with at least one collision-free line. A seed passes when every cluster scores at least
	      min(fallback score, 0.9) - i.e. never harder than the handcrafted layout.
	      (Static dividers are ignored: the check is about the moving / varied obstacles.)
	  apply(seed)      - sets Workspace.RoundSeed + RoundTheme, opens/closes branch gates, Lighting.
	Studio: Workspace attribute TestRoundSeed (number) forces a seed (0 = fallback) for reproduction.
	Every chosen seed is printed: "[AvalancheRush] round seed N" - replay it with TestRoundSeed.
]]

local CollectionService = game:GetService("CollectionService")
local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local AR = ReplicatedStorage.AvalancheRush
local CourseRoute = require(AR.Shared.CourseRoute)
local CourseVariation = require(AR.Shared.CourseVariation)
local ObstacleTypes = require(AR.Shared.ObstacleTypes)

local Service = {}
Service.MaxTries = 6
Service.RaceSpeed = 60
Service.LatRate = 18
Service.EntryTimes = 32 -- spread over 8 s
Service.MinScore = 0.9

local route: any = nil
local clusters: { any }? = nil
local fallbackScores: { number }? = nil
local ready = false
local lastReport = ""
local prepToken = 0 -- a stale prepare() (superseded by a timeout or a newer one) never applies

local function overlaps(cf: CFrame, size: Vector3, ball: boolean, point: Vector3, radius: number): boolean
	if ball then
		return (point - cf.Position).Magnitude < size.X / 2 + radius
	end
	local rel = cf:PointToObjectSpace(point)
	local half = size / 2
	return math.abs(rel.X) < half.X + radius and math.abs(rel.Y) < half.Y + radius and math.abs(rel.Z) < half.Z + radius
end

local function buildClusters(): { any }
	local items = {}
	local courseId = workspace:GetAttribute("CourseId") or "GreatAvalanche"
	local course = workspace:FindFirstChild("World") and (workspace :: any).World:FindFirstChild(courseId)
	for _, model in CollectionService:GetTagged("AR_Obstacle") do
		if not model:IsA("Model") or (course and not model:IsDescendantOf(course)) then
			continue
		end
		local def = ObstacleTypes[model:GetAttribute("Kind") :: any]
		local base = model:GetAttribute("BaseCFrame")
		local mover = model.PrimaryPart
		if not (def and typeof(base) == "CFrame" and mover) then
			continue
		end
		local params = {}
		for k, dflt in def.defaults do
			local v = model:GetAttribute(k)
			params[k] = if v ~= nil and typeof(v) == typeof(dflt) then v else dflt
		end
		local d = route:project((base :: CFrame).Position)
		local from, to = d - 12, d + 12
		if def == ObstacleTypes.Roller then
			from, to = math.min(params.From, params.To) - 6, math.max(params.From, params.To) + 6
		end
		table.insert(items, { model = model, def = def, params = params, base = base, size = mover.Size, ball = mover:IsA("Part") and mover.Shape == Enum.PartType.Ball, from = from, to = to })
	end
	table.sort(items, function(a, b)
		return a.from < b.from
	end)
	local out = {}
	for _, it in items do
		local last = out[#out]
		if last and it.from <= last.to + 20 then
			table.insert(last.members, it)
			last.to = math.max(last.to, it.to)
		else
			table.insert(out, { from = it.from, to = it.to, members = { it } })
		end
	end
	return out
end

local GRID = 1.2
local function clusterScore(seed: number, cl): number
	local dStep = 4
	local dt = dStep / Service.RaceSpeed
	local k = math.max(1, math.floor(Service.LatRate * dt / GRID + 0.5))
	local cells = math.floor(45 / GRID)
	local dStart, dEnd = cl.from - 16, cl.to + 16
	-- per member: this seed's params (pure; no shared cache touched)
	local live = {}
	for _, m in cl.members do
		local params, on = CourseVariation.obstacleFor(seed, m.model, m.params)
		if on then
			table.insert(live, { m = m, params = params })
		end
	end
	local okCount = 0
	local tSpan = 8
	for e = 0, Service.EntryTimes - 1 do
		local t0 = e * tSpan / Service.EntryTimes
		local reach: { [number]: boolean } = {}
		local _, _, _, _, w0 = route:sample(dStart)
		for i = -cells, cells do
			reach[i] = math.abs(i * GRID) <= w0 / 2 - 2
		end
		local alive = true
		local d = dStart
		while d <= dEnd do
			local t = t0 + (d - dStart) / Service.RaceSpeed
			local pos, _, up, right, w = route:sample(d)
			local hazards = {}
			for _, l in live do
				local cf, active = l.m.def.pose(l.params, t, l.m.base, route)
				if active and (cf.Position - pos).Magnitude < w / 2 + l.m.size.Magnitude then
					table.insert(hazards, { cf, l.m.size, l.m.ball })
				end
			end
			local nextReach = {}
			local any = false
			for i = -cells, cells do
				local lat = i * GRID
				local ok = false
				if math.abs(lat) <= w / 2 - 2 then
					for j = i - k, i + k do
						if reach[j] then
							ok = true
							break
						end
					end
					if ok and #hazards > 0 then
						local p = pos + right * lat + up * 1.5
						for _, h in hazards do
							if overlaps(h[1], h[2], h[3], p, 1.6) then
								ok = false
								break
							end
						end
					end
				end
				nextReach[i] = ok
				any = any or ok
			end
			reach = nextReach
			if not any then
				alive = false
				break
			end
			d += dStep
		end
		if alive then
			okCount += 1
		end
	end
	return okCount / Service.EntryTimes
end

local function ensure()
	if not route then
		route = CourseRoute.load(workspace:GetAttribute("CourseId") or "GreatAvalanche")
	end
	if not clusters then
		clusters = buildClusters()
	end
	if not fallbackScores then
		local scores = {}
		for i, cl in clusters :: { any } do
			scores[i] = clusterScore(0, cl)
			task.wait()
		end
		fallbackScores = scores
	end
end

-- returns pass, worst margin, report text
function Service.validateSeed(seed: number): (boolean, number, string)
	ensure()
	local worst = math.huge
	local lines = {}
	local pass = true
	for i, cl in clusters :: { any } do
		local fb = (fallbackScores :: { number })[i]
		local s = if seed == 0 then fb else clusterScore(seed, cl)
		local need = math.min(fb, Service.MinScore) - 1e-6
		worst = math.min(worst, s - need)
		if s < need then
			pass = false
		end
		table.insert(lines, string.format("%s@%d:%.2f/%.2f", if s < need then "FAIL" else "ok", cl.from, s, fb))
		task.wait()
	end
	return pass, worst, table.concat(lines, " ")
end

-- Lighting themes --------------------------------------------------------------------------------
local original: { [string]: any }? = nil
local function applyTheme(name: string)
	local atmo = Lighting:FindFirstChildOfClass("Atmosphere")
	if not original then
		original = {
			ClockTime = Lighting.ClockTime, Brightness = Lighting.Brightness, OutdoorAmbient = Lighting.OutdoorAmbient,
			ColorShift_Top = Lighting.ColorShift_Top,
			Density = atmo and atmo.Density, Haze = atmo and atmo.Haze, AtmoColor = atmo and atmo.Color,
		}
	end
	local o = original :: { [string]: any }
	-- DayNightService owns ClockTime while the day/night cycle runs; themes only tint
	local cycle = workspace:GetAttribute("DayNightCycle") == true
	if not cycle then
		Lighting.ClockTime = o.ClockTime
	end
	Lighting.Brightness, Lighting.OutdoorAmbient, Lighting.ColorShift_Top = o.Brightness, o.OutdoorAmbient, o.ColorShift_Top
	if atmo then
		atmo.Density, atmo.Haze, atmo.Color = o.Density, o.Haze, o.AtmoColor
	end
	if name == "Bright Morning" then
		if not cycle then
			Lighting.ClockTime = 9.5
		end
		Lighting.Brightness = o.Brightness + 0.3
	elseif name == "Golden Hour" then
		if not cycle then
			Lighting.ClockTime = 16.8
		end
		Lighting.ColorShift_Top = Color3.fromRGB(255, 200, 140)
		Lighting.OutdoorAmbient = Color3.fromRGB(190, 160, 140)
	elseif name == "Snow Haze" and atmo then
		atmo.Density = math.max(o.Density or 0, 0.38)
		atmo.Haze = math.max(o.Haze or 0, 2)
		atmo.Color = Color3.fromRGB(225, 235, 248)
	end
end

function Service.apply(seed: number)
	workspace:SetAttribute("RoundSeed", seed)
	local theme = CourseVariation.themeFor(seed)
	workspace:SetAttribute("RoundTheme", theme)
	applyTheme(theme)
	local closed = {}
	for _, part in CollectionService:GetTagged("AR_BranchGate") do
		local leg = part:GetAttribute("GateLeg")
		local shut = typeof(leg) == "number" and CourseVariation.branchClosedFor(seed, leg)
		if part:IsA("BasePart") then
			if part.Name == "BranchGate" then
				part.CanCollide, part.CanQuery = shut, shut
				part.Transparency = if shut then 0 else 1
				if shut then
					closed[leg] = true
				end
			else
				part.Transparency = if shut then 0.1 else 1
			end
		end
	end
	local legs = {}
	for leg in closed do
		table.insert(legs, tostring(leg))
	end
	print(string.format("[AvalancheRush] round seed %d | theme %s | closed branches: %s | %s", seed, theme, if #legs > 0 then table.concat(legs, ",") else "none", lastReport))
end

function Service.prepare()
	prepToken += 1
	local token = prepToken
	ready = false
	-- M11 Time Trial: always the fixed layout, so every run is comparable
	local GameModes = require(ReplicatedStorage.AvalancheRush.Shared.GameModes)
	if GameModes.current().fixedSeed then
		lastReport = "fixed layout (" .. GameModes.current().name .. ")"
		Service.apply(CourseVariation.FALLBACK)
		ready = true
		return
	end
	local forced = workspace:GetAttribute("TestRoundSeed")
	if RunService:IsStudio() and type(forced) == "number" then
		lastReport = "forced (TestRoundSeed)"
		Service.apply(forced)
		ready = true
		return
	end
	local rng = Random.new()
	for try = 1, Service.MaxTries do
		local seed = rng:NextInteger(1, 999999)
		local ok, pass, worst = pcall(Service.validateSeed, seed)
		if token ~= prepToken then
			return
		end
		if ok and pass then
			lastReport = string.format("validated (try %d, margin %.2f)", try, worst)
			Service.apply(seed)
			ready = true
			return
		elseif not ok then
			warn("[AvalancheRush] seed validation error", pass)
			break
		end
	end
	lastReport = "FALLBACK layout (no seed passed)"
	Service.apply(CourseVariation.FALLBACK)
	ready = true
end

function Service.awaitReady(timeout: number)
	local t = os.clock()
	while not ready and os.clock() - t < timeout do
		task.wait(0.1)
	end
	if not ready then
		prepToken += 1
		warn("[AvalancheRush] round variation not ready in time - using fallback")
		lastReport = "FALLBACK (timeout)"
		Service.apply(CourseVariation.FALLBACK)
		ready = true
	end
end

function Service.start()
	for _, part in workspace:GetDescendants() do
		if part:IsA("BasePart") and part:GetAttribute("GateLeg") ~= nil then
			CollectionService:AddTag(part, "AR_BranchGate")
		end
	end
	Service.apply(CourseVariation.FALLBACK) -- until the first round is prepared
	task.spawn(Service.prepare)
end

return Service
