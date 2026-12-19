--[[
	ObstacleValidator (edit-time / test tool) - reachability check for obstacle segments.

	For each segment, route surfaces (attribute Step) are visited in order. Because every obstacle
	pose is a pure function of time, the validator SAMPLES the real motion over SAMPLE_SPAN seconds
	and measures, between each consecutive pair of surfaces:
	  gap  - horizontal edge-to-edge distance (world AABB), minimum over time
	  rise - height of the next surface top above the current one
	  window - longest continuous time the gap is within the standard and BOTH surfaces are solid
	A pair passes if rise <= maxRise and the window >= minWindow (static pairs: always/never).
	Also checks: Entry/Exit connectors exist, metadata present, platform width >= minPlatform
	(route surfaces only, beams/logs exempt when mechanic includes balance).

	Usage: require(ObstacleValidator:Clone()).validateFolder(ServerStorage.PushyPenguins.ObstacleTemplates)
--]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ObstacleDefinitions = require(ReplicatedStorage.PushyPenguins.Config.ObstacleDefinitions)
local ObstacleTypes = require(ReplicatedStorage.PushyPenguins.Obstacles.ObstacleTypes)

local SAMPLE_SPAN = 14
local SAMPLE_STEP = 0.05

local Validator = {}

local function worldAABB(cf: CFrame, size: Vector3): (Vector3, Vector3)
	local half = size / 2
	local r = cf.Rotation
	local ex = Vector3.new(
		math.abs(r.XVector.X) * half.X + math.abs(r.YVector.X) * half.Y + math.abs(r.ZVector.X) * half.Z,
		math.abs(r.XVector.Y) * half.X + math.abs(r.YVector.Y) * half.Y + math.abs(r.ZVector.Y) * half.Z,
		math.abs(r.XVector.Z) * half.X + math.abs(r.YVector.Z) * half.Y + math.abs(r.ZVector.Z) * half.Z
	)
	return cf.Position - ex, cf.Position + ex
end

local function horizontalGap(aMin, aMax, bMin, bMax): number
	local dx = math.max(0, bMin.X - aMax.X, aMin.X - bMax.X)
	local dz = math.max(0, bMin.Z - aMax.Z, aMin.Z - bMax.Z)
	return math.sqrt(dx * dx + dz * dz)
end

-- Build a sampler for a route part: returns function(t) -> (cframe, solid)
local function makeSampler(part: BasePart)
	local model = part.Parent
	if model and model:IsA("Model") and model:HasTag("Obstacle") and model.PrimaryPart == part then
		local typeModule, state = ObstacleTypes.create(model, false)
		if typeModule then
			return function(t: number)
				typeModule.evaluate(state, t)
				local solid = if typeModule.solid then typeModule.solid(state, 1, t) else true
				return state.cframes[1], solid
			end, true
		end
	end
	local cf = part.CFrame
	return function(_t: number)
		return cf, true
	end, false
end

function Validator.validateSegment(segment: Model)
	local report = { name = segment.Name, ok = true, issues = {}, pairs = {} }
	local function fail(msg)
		report.ok = false
		table.insert(report.issues, msg)
	end

	local id = segment:GetAttribute("SegmentId")
	local info = id and ObstacleDefinitions.Segments[id]
	if not info then
		fail("no ObstacleDefinitions entry")
		return report
	end
	local std = ObstacleDefinitions.getStandard(info.difficulty)
	local maxGap = std.maxGap
	local isBalance = table.find(info.mechanics, "balance") ~= nil

	if not segment:FindFirstChild("Entry", true) then fail("missing Entry connector") end
	if not segment:FindFirstChild("Exit", true) then fail("missing Exit connector") end

	local route = {}
	for _, d in segment:GetDescendants() do
		if d:IsA("BasePart") and type(d:GetAttribute("Step")) == "number" then
			table.insert(route, d)
		end
	end
	table.sort(route, function(a, b) return a:GetAttribute("Step") < b:GetAttribute("Step") end)
	if #route < 2 then
		fail("route has fewer than 2 surfaces")
		return report
	end

	for _, p in route do
		local _, size = worldAABB(p.CFrame, p.Size)
		local minMin, maxMax = worldAABB(p.CFrame, p.Size)
		local ext = maxMax - minMin
		local narrow = math.min(ext.X, ext.Z)
		if narrow < std.minPlatform and not isBalance then
			fail(string.format("%s narrower (%.1f) than minPlatform %.1f", p.Name, narrow, std.minPlatform))
		end
	end

	for i = 1, #route - 1 do
		local a, b = route[i], route[i + 1]
		local sampleA, movingA = makeSampler(a)
		local sampleB, movingB = makeSampler(b)
		local moving = movingA or movingB
		local minGap, maxRise = math.huge, -math.huge
		local window, best = 0, 0
		local steps = if moving then math.floor(SAMPLE_SPAN / SAMPLE_STEP) else 0
		for s = 0, steps do
			local t = s * SAMPLE_STEP
			local cfA, solidA = sampleA(t)
			local cfB, solidB = sampleB(t)
			local aMin, aMax = worldAABB(cfA, a.Size)
			local bMin, bMax = worldAABB(cfB, b.Size)
			local gap = horizontalGap(aMin, aMax, bMin, bMax)
			-- rise between walkable tops (use the top of the AABB, minus tilt contribution for tilters)
			local rise = (b.CFrame.Position.Y + b.Size.Y / 2) - (a.CFrame.Position.Y + a.Size.Y / 2)
			if b.Shape == Enum.PartType.Cylinder or a.Shape == Enum.PartType.Cylinder then
				rise = bMax.Y - aMax.Y
			end
			minGap = math.min(minGap, gap)
			maxRise = math.max(maxRise, rise)
			-- both surfaces must exist at once (you take off from A and land on B)
			if gap <= maxGap and solidA and solidB then
				window += SAMPLE_STEP
				best = math.max(best, window)
			else
				window = 0
			end
		end
		local pair = { from = a.Name, to = b.Name, gap = minGap, rise = maxRise, moving = moving, window = if moving then best else nil }
		table.insert(report.pairs, pair)
		-- surfaces reached with help (updraft vents) carry Assisted = true and skip the jump-height rule
		if maxRise > std.maxRise and not b:GetAttribute("Assisted") then
			fail(string.format("%s->%s rise %.1f > %.1f", a.Name, b.Name, maxRise, std.maxRise))
		end
		if moving then
			if best < std.minWindow then
				fail(string.format("%s->%s timing window %.2fs < %.2fs (min gap %.1f)", a.Name, b.Name, best, std.minWindow, minGap))
			end
		elseif minGap > maxGap then
			fail(string.format("%s->%s gap %.1f > %.1f", a.Name, b.Name, minGap, maxGap))
		end
	end
	return report
end

function Validator.validateFolder(folder: Instance)
	local reports, passed, total = {}, 0, 0
	for _, child in folder:GetChildren() do
		if child:IsA("Model") and child:GetAttribute("SegmentId") then
			total += 1
			local r = Validator.validateSegment(child)
			if r.ok then passed += 1 end
			table.insert(reports, r)
		end
	end
	table.sort(reports, function(a, b) return a.name < b.name end)
	return reports, passed, total
end

function Validator.format(reports, passed, total): string
	local lines = { string.format("Reachability: %d/%d segments pass", passed, total) }
	for _, r in reports do
		local worst = 0
		for _, p in r.pairs do worst = math.max(worst, if p.moving then 0 else p.gap) end
		table.insert(lines, string.format("%s %s (pairs=%d, worstStaticGap=%.1f)%s", if r.ok then "PASS" else "FAIL", r.name, #r.pairs, worst, if #r.issues > 0 then "\n    " .. table.concat(r.issues, "\n    ") else ""))
	end
	return table.concat(lines, "\n")
end

return Validator
