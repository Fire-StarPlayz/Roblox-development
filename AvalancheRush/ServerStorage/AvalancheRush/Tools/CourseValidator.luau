--!strict
--[[
	CourseValidator (edit-time tool) - Milestone 2.
	Checks a built course against the course geometry standards (see DevDocs):
	  route continuity, slope angle, width, required zones, recovery point order + spacing,
	  finish line on the route, solid obstacles on the centre line right after a recovery point,
	  surfaces with no Surface attribute.
	Usage (Studio command bar):
	  print(require(game.ServerStorage.AvalancheRush.Tools.CourseValidator).validate(workspace.World.TestCourse))
]]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local STANDARDS = {
	MaxNodeGap = 9,
	MaxSlopeDeg = 30,
	MinWidth = 30,
	MaxRecoverySpacing = 230,
	FirstRecoveryWithin = 40,
	FinishTolerance = 40,
	ObstacleClearAfterRecovery = 40,
	CentreLane = 6,
}

local Validator = {}
Validator.STANDARDS = STANDARDS

local function within(course: Instance, list: { Instance }): { BasePart }
	local out = {}
	for _, inst in list do
		if inst:IsA("BasePart") and inst:IsDescendantOf(course) then
			table.insert(out, inst)
		end
	end
	return out
end

function Validator.validate(course: Instance): (string, number, number)
	local errors, warnings = {}, {}
	local function err(msg: string)
		table.insert(errors, "ERROR  " .. msg)
	end
	local function warnf(msg: string)
		table.insert(warnings, "WARN   " .. msg)
	end

	local id = course:GetAttribute("CourseId")
	if typeof(id) ~= "string" then
		err("course has no CourseId attribute")
		return table.concat(errors, "\n"), #errors, 0
	end
	local data = ReplicatedStorage.AvalancheRush.Courses:FindFirstChild(id)
	if not data then
		err("no route data module for " .. id)
		return table.concat(errors, "\n"), #errors, 0
	end
	-- require a clone so edits/rebuilds are always seen in Studio
	local clone = data:Clone()
	local routeMod = ReplicatedStorage.AvalancheRush.Shared.CourseRoute:Clone()
	routeMod.Parent = ReplicatedStorage.AvalancheRush.Shared
	local route = (require(routeMod) :: any).fromData(require(clone :: ModuleScript))
	routeMod:Destroy()

	-- route geometry
	local nodes = route.nodes
	for i = 2, #nodes do
		local a, b = nodes[i - 1], nodes[i]
		local d = b.pos - a.pos
		if d.Magnitude > STANDARDS.MaxNodeGap then
			err(string.format("route gap %.1f studs at %.0f", d.Magnitude, a.dist))
		end
		local horiz = Vector3.new(d.X, 0, d.Z).Magnitude
		local slope = math.deg(math.atan2(-d.Y, math.max(horiz, 1e-3)))
		if slope > STANDARDS.MaxSlopeDeg then
			warnf(string.format("slope %.0f deg at %.0f", slope, a.dist))
		end
		if slope < -12 then
			warnf(string.format("uphill %.0f deg at %.0f (speed loss)", -slope, a.dist))
		end
		if b.w < STANDARDS.MinWidth then
			warnf(string.format("width %.0f at %.0f", b.w, b.dist))
		end
	end

	-- required zones
	for _, tag in { "SlideStartZone", "FinishZone", "LobbySpawn", "OutOfBounds" } do
		if #within(course, CollectionService:GetTagged(tag)) == 0 then
			err("missing " .. tag)
		end
	end
	for _, fz in within(course, CollectionService:GetTagged("FinishZone")) do
		local d = route:project(fz.Position)
		if math.abs(d - route.finish) > STANDARDS.FinishTolerance then
			err(string.format("finish zone at %.0f but route finish is %.0f", d, route.finish))
		end
	end

	-- recovery points: increasing Order along the route, spacing
	local points = {}
	for _, rp in within(course, CollectionService:GetTagged("RecoveryPoint")) do
		local offset = rp:GetAttribute("SpawnOffset")
		local spawnPos = rp.Position + (if typeof(offset) == "Vector3" then offset else Vector3.zero)
		local d, lat, _, _, h = route:project(spawnPos)
		table.insert(points, { part = rp, dist = d, order = rp:GetAttribute("Order") or 0 })
		if math.abs(lat) > 10 or h < -2 or h > 8 then
			err(string.format("%s spawn is off the slide (lateral %.0f, height %.0f)", rp.Name, lat, h))
		end
	end
	table.sort(points, function(a, b)
		return a.dist < b.dist
	end)
	if #points == 0 then
		err("no RecoveryPoint")
	else
		if points[1].dist > STANDARDS.FirstRecoveryWithin then
			warnf(string.format("first recovery point at %.0f", points[1].dist))
		end
		local prev = 0
		for i, pt in points do
			if i > 1 and pt.order <= points[i - 1].order then
				err(string.format("%s Order %s not greater than previous %s", pt.part.Name, tostring(pt.order), tostring(points[i - 1].order)))
			end
			if pt.dist - prev > STANDARDS.MaxRecoverySpacing then
				warnf(string.format("recovery gap %.0f studs before %s", pt.dist - prev, pt.part.Name))
			end
			prev = pt.dist
		end
		if route.finish - prev > STANDARDS.MaxRecoverySpacing then
			warnf(string.format("recovery gap %.0f studs before the finish", route.finish - prev))
		end
	end

	-- slide parts: surfaces + solid obstacles on the centre line right after a recovery point
	local slide = course:FindFirstChild("Slide")
	local solids, noSurface = 0, 0
	if slide then
		for _, part in slide:GetDescendants() do
			if part:IsA("BasePart") and part.CanCollide then
				local isSurface = part.Name:match("^Piece") or part:GetAttribute("Berm") or part.Name == "Kicker"
				if isSurface then
					if part:GetAttribute("Surface") == nil then
						noSurface += 1
					end
				else
					solids += 1
					local d, lat = route:project(part.Position)
					local reach = math.max(part.Size.X, part.Size.Z) / 2
					if math.abs(lat) - reach < STANDARDS.CentreLane then
						for _, pt in points do
							if d > pt.dist and d - pt.dist < STANDARDS.ObstacleClearAfterRecovery then
								warnf(string.format("solid %s on the centre lane %.0f studs after %s", part.Name, d - pt.dist, pt.part.Name))
							end
						end
					end
				end
			end
		end
	else
		err("course has no Slide folder")
	end
	-- obstacles (M3): known kind, rest pose, not right after a recovery point
	local obstacleCount = 0
	local typesMod = ReplicatedStorage.AvalancheRush.Shared.ObstacleTypes:Clone()
	typesMod.Parent = ReplicatedStorage.AvalancheRush.Shared
	local okTypes, types = pcall(require, typesMod)
	typesMod:Destroy()
	if not okTypes then
		err("ObstacleTypes failed to load: " .. tostring(types))
		types = {}
	end
	for _, model in CollectionService:GetTagged("AR_Obstacle") do
		if model:IsDescendantOf(course) then
			obstacleCount += 1
			local kind = model:GetAttribute("Kind")
			if not types[kind] then
				err(string.format("%s has unknown Kind %s", model.Name, tostring(kind)))
			end
			if typeof(model:GetAttribute("BaseCFrame")) ~= "CFrame" or not (model :: Model).PrimaryPart then
				err(model.Name .. " missing BaseCFrame or PrimaryPart")
			end
			local d = model:GetAttribute("RouteDist")
			if type(d) == "number" then
				for _, pt in points do
					if d > pt.dist and d - pt.dist < STANDARDS.ObstacleClearAfterRecovery then
						warnf(string.format("obstacle %s only %.0f studs after %s", model.Name, d - pt.dist, pt.part.Name))
					end
				end
			end
		end
	end
	if noSurface > 0 then
		warnf(noSurface .. " slide surfaces have no Surface attribute")
	end

	local summary = string.format("CourseValidator %s: %d errors, %d warnings | route %.0f studs, finish %.0f, %d nodes, %d recovery points, %d solid obstacles, %d moving obstacles",
		id, #errors, #warnings, route.total, route.finish, #nodes, #points, solids, obstacleCount)
	local lines = { summary }
	for _, l in errors do
		table.insert(lines, l)
	end
	for _, l in warnings do
		table.insert(lines, l)
	end
	return table.concat(lines, "\n"), #errors, #warnings
end

return Validator
