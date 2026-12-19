--!strict
--[[
	CourseRoute: the centre line of a course as a polyline with cumulative distance.
	Data comes from generated modules in ReplicatedStorage.AvalancheRush.Courses (StreamingEnabled-safe).
	Used by ProgressTrackingService (server), the progress HUD, NPC sliders and the course validator.

	local route = CourseRoute.load("TestCourse")
	route:project(position, hintIndex?) -> distance, lateral, index, segmentIndex, height
	route:sample(distance) -> position, forward, up, right, width, index
]]

export type Node = { pos: Vector3, up: Vector3, w: number, seg: number, dist: number }

local CourseRoute = {}
CourseRoute.__index = CourseRoute

local cache: { [string]: any } = {}

function CourseRoute.fromData(data): any
	local nodes: { Node } = {}
	local dist = 0
	for i, n in data.nodes do
		local pos = Vector3.new(n[1], n[2], n[3])
		if i > 1 then
			dist += (pos - nodes[i - 1].pos).Magnitude
		end
		nodes[i] = { pos = pos, up = Vector3.new(n[4], n[5], n[6]).Unit, w = n[7], seg = n[8], dist = dist }
	end
	-- finish: distance of the finish line along the route (nodes run a little past it)
	-- hops: route distances of kickers; islands: solids on the slide { from, to, lateral, half } (NPCs steer around)
	local islands = {}
	for _, isl in data.islands or {} do
		table.insert(islands, { from = isl[1], to = isl[2], lat = isl[3], half = isl[4] })
	end
	return setmetatable({ id = data.id, name = data.name, segments = data.segments, nodes = nodes, total = dist, finish = dist - (data.finishOffset or 0), hops = data.hops, islands = islands,
		-- M6 scoring data (raw rows { x, y, z, dist, leg }); see FlowService / FlowHUD
		flakes = data.flakes or {}, rings = data.rings or {}, challenges = data.challenges or {}, branches = data.branches or {} }, CourseRoute)
end

function CourseRoute.load(id: string): any
	if cache[id] then
		return cache[id]
	end
	local mod = script.Parent.Parent:WaitForChild("Courses"):WaitForChild(id, 10)
	assert(mod, "CourseRoute: no course data for " .. id)
	local route = CourseRoute.fromData(require(mod :: ModuleScript))
	cache[id] = route
	return route
end

-- Closest point on the polyline. hint limits the search to nearby nodes (cheap per-frame use).
function CourseRoute:project(p: Vector3, hint: number?): (number, number, number, number, number)
	local nodes = self.nodes
	local n = #nodes
	local lo, hi = 1, n - 1
	if hint then
		lo = math.max(1, hint - 10)
		hi = math.min(n - 1, hint + 14)
	end
	local bestD, bestDist, bestI, bestT = math.huge, 0, lo, 0
	for i = lo, hi do
		local a, b = nodes[i].pos, nodes[i + 1].pos
		local ab = b - a
		local len2 = ab:Dot(ab)
		local t = if len2 > 0 then math.clamp((p - a):Dot(ab) / len2, 0, 1) else 0
		local q = a + ab * t
		local d = (p - q).Magnitude
		if d < bestD then
			bestD, bestI, bestT = d, i, t
			bestDist = nodes[i].dist + (nodes[i + 1].dist - nodes[i].dist) * t
		end
	end
	local a, b = nodes[bestI], nodes[bestI + 1]
	local forward = (b.pos - a.pos).Unit
	local up = a.up:Lerp(b.up, bestT).Unit
	local right = forward:Cross(up).Unit
	local q = a.pos:Lerp(b.pos, bestT)
	local rel = p - q
	return bestDist, rel:Dot(right), bestI, a.seg, rel:Dot(up)
end

function CourseRoute:sample(distance: number): (Vector3, Vector3, Vector3, Vector3, number, number)
	local nodes = self.nodes
	distance = math.clamp(distance, 0, self.total)
	-- binary search for the node pair
	local lo, hi = 1, #nodes - 1
	while lo < hi do
		local mid = (lo + hi + 1) // 2
		if nodes[mid].dist <= distance then
			lo = mid
		else
			hi = mid - 1
		end
	end
	local a, b = nodes[lo], nodes[lo + 1]
	local span = b.dist - a.dist
	local t = if span > 0 then (distance - a.dist) / span else 0
	local forward = (b.pos - a.pos).Unit
	local up = a.up:Lerp(b.up, t).Unit
	local right = forward:Cross(up).Unit
	return a.pos:Lerp(b.pos, t), forward, up, right, a.w + (b.w - a.w) * t, lo
end

function CourseRoute:segmentName(index: number): string
	-- the region name when the course has regions (so banners show once per region, not per leg)
	local s = self.segments[index]
	return if s then (s.region or s.name) else ""
end

return CourseRoute
