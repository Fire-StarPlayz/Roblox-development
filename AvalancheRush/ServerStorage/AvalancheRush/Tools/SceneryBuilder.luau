--!strict
--[[
	SceneryBuilder (Studio tool) - Milestone 10 "improve mountain scenery".
	The course is a ribbon in the sky, so it gets rocky, snow-capped cliff columns under both edges
	(tilted with the track) and stylised pines on some of them, so it reads as a mountain ridge.
	Safety rules: every piece is Anchored, CanCollide/CanQuery/CanTouch false, no shadows; it stays
	below the track surface (top 5 studs under it) and outside the track width; a column is skipped if
	another part of the route (other legs, branches) passes through or just above its space.
	Deterministic (fixed seed). Usage (Edit mode command line):
	  require(game.ServerStorage.AvalancheRush.Tools.SceneryBuilder).build("GreatAvalanche")
	Rebuilding replaces Workspace.World.<course>.Scenery.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CourseRoute = require(ReplicatedStorage.AvalancheRush.Shared.CourseRoute)

local SceneryBuilder = {}

local STEP = 14 -- nodes between columns (~110 studs)
local ROCK = { Color3.fromRGB(112, 126, 152), Color3.fromRGB(96, 110, 138), Color3.fromRGB(128, 140, 164) }
local SNOW = Color3.fromRGB(245, 249, 255)
local PINE = { Color3.fromRGB(46, 104, 84), Color3.fromRGB(38, 92, 78), Color3.fromRGB(56, 116, 92) }

local function part(parent: Instance, shape: Enum.PartType?, size: Vector3, cf: CFrame, color: Color3, mat: Enum.Material): Part
	local p = Instance.new("Part")
	if shape then
		p.Shape = shape
	end
	p.Size, p.CFrame, p.Color, p.Material = size, cf, color, mat
	p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch, p.CastShadow = true, false, false, false, false
	p.TopSurface, p.BottomSurface = Enum.SurfaceType.Smooth, Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

local function pine(parent: Instance, base: Vector3, h: number, rng: Random)
	local color = PINE[rng:NextInteger(1, #PINE)]
	part(parent, Enum.PartType.Cylinder, Vector3.new(h * 0.25, h * 0.09, h * 0.09), CFrame.new(base + Vector3.new(0, h * 0.125, 0)) * CFrame.Angles(0, 0, math.pi / 2), Color3.fromRGB(105, 75, 55), Enum.Material.Wood)
	for i = 0, 2 do
		local r = h * (0.42 - i * 0.11)
		local y = h * (0.3 + i * 0.22)
		part(parent, Enum.PartType.Cylinder, Vector3.new(h * 0.2, r * 2, r * 2), CFrame.new(base + Vector3.new(0, y, 0)) * CFrame.Angles(0, 0, math.pi / 2), color, Enum.Material.Grass)
		part(parent, Enum.PartType.Cylinder, Vector3.new(h * 0.05, r * 1.7, r * 1.7), CFrame.new(base + Vector3.new(0, y + h * 0.11, 0)) * CFrame.Angles(0, 0, math.pi / 2), SNOW, Enum.Material.Snow)
	end
end

function SceneryBuilder.build(courseId: string): (number, number)
	local route = CourseRoute.load(courseId)
	local world = workspace:WaitForChild("World"):WaitForChild(courseId)
	local old = world:FindFirstChild("Scenery")
	if old then
		old:Destroy()
	end
	local folder = Instance.new("Folder")
	folder.Name = "Scenery"
	local nodes = route.nodes
	local rng = Random.new(1217)
	local placed, skipped = 0, 0
	local chunk = Instance.new("Folder")
	chunk.Name = "Chunk"
	local function flush()
		chunk.Parent = folder
		chunk = Instance.new("Folder")
		chunk.Name = "Chunk"
		task.wait()
	end
	folder.Parent = world
	for i = 1 + STEP, #nodes - STEP, STEP do
		local n = nodes[i]
		local fwd = (nodes[i + 1].pos - nodes[i - 1].pos)
		if fwd.Magnitude < 0.1 then
			continue
		end
		fwd = fwd.Unit
		local up = n.up.Unit
		local right = fwd:Cross(up).Unit
		up = right:Cross(fwd).Unit
		for _, side in { -1, 1 } do
			local len = rng:NextNumber(110, 160)
			local wid = rng:NextNumber(60, 140)
			local height = rng:NextNumber(240, 480)
			local lateral = n.w / 2 + 8 + wid / 2
			local top = n.pos + right * side * lateral - up * 5
			local center = top - up * (height / 2)
			-- clearance: no other stretch of the route through / just above this column
			local blocked = false
			local reach = math.max(len, wid) / 2
			for j, m in nodes do
				if math.abs(m.dist - n.dist) > 300 then -- ignore this same stretch of track
					local d = m.pos - center
					local horiz = Vector2.new(d.X, d.Z).Magnitude
					if horiz < reach + m.w / 2 + 25 and m.pos.Y > center.Y - height / 2 - 20 and m.pos.Y < top.Y + 60 then
						blocked = true
						break
					end
				end
			end
			if blocked then
				skipped += 1
				continue
			end
			local cf = CFrame.fromMatrix(center, right, up)
			part(chunk, nil, Vector3.new(wid, height, len), cf, ROCK[rng:NextInteger(1, #ROCK)], Enum.Material.Slate)
			part(chunk, nil, Vector3.new(wid + 2, 4, len + 2), CFrame.fromMatrix(top - up * 1.5, right, up), SNOW, Enum.Material.Snow)
			placed += 1
			if rng:NextNumber() < 0.3 then
				-- a pine on the outer half of the column top (never near the track edge)
				local off = right * side * (wid * 0.25) + fwd * rng:NextNumber(-len * 0.3, len * 0.3)
				pine(chunk, top + off, rng:NextNumber(28, 44), rng)
			end
		end
		if #chunk:GetChildren() > 120 then
			flush()
		end
	end
	flush()
	return placed, skipped
end

return SceneryBuilder
