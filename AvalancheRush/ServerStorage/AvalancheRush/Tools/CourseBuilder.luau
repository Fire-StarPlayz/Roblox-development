--[[
	CourseBuilder (edit-time tool, Milestone 4). Builds any course from a definition module:
	  local B = require(game.ServerStorage.AvalancheRush.Tools.CourseBuilder:Clone())
	  print(B.build(require(game.ServerStorage.AvalancheRush.CourseDefs.GreatAvalanche:Clone())))
	Builds Workspace.World.<def.id> (destroys the previous one) and writes the route data module
	ReplicatedStorage.AvalancheRush.Courses.<def.id>. Generalises TestCourseBuilder (kept for the test slope).

	Leg fields (lengths/positions in studs, multiplied by def.scale):
	  name, region, kind, length, yaw (turn over the leg), pitch, bank, width, surface, transition,
	  berms = true | "halfpipe" | false, wiggle, color (surface colour override), bridge, lanes (neon lane strips),
	  tunnel = "ice" | "crystal" | "rainbow", scenery = summit|valley|glacier|cavern|forest|rainbow|canyon|freefall,
	  kickers = { {at, size = "small"|"big", lateral} }, pads = { {at, lateral, boost} },
	  rings = { {at, lateral} } (boost rings you slide through), piles = { {at, lateral, solid, tree} },
	  islands = { {at, length, lateral, half} } (split lanes: soft divider, never on the centre line),
	  obstacles = { {at, kind, ...ObstacleTypes params, lateral, style} }.
	Everything on the centre line stays clear of solids, so the autopilot test and recovery spawns are safe.
]]

local CollectionService = game:GetService("CollectionService")

local THICK = 4

local SURFACE_LOOK = {
	PackedSnow = { Enum.Material.Snow, Color3.fromRGB(245, 250, 255) },
	Snow = { Enum.Material.Snow, Color3.fromRGB(235, 244, 252) },
	SlipperyIce = { Enum.Material.Ice, Color3.fromRGB(150, 215, 255) },
	RoughIce = { Enum.Material.Glacier, Color3.fromRGB(170, 220, 250) },
}
local PINK, CYAN, ORANGE, LIME, PURPLE, NAVY = Color3.fromRGB(255, 120, 200), Color3.fromRGB(60, 220, 255), Color3.fromRGB(255, 160, 60), Color3.fromRGB(150, 255, 90), Color3.fromRGB(190, 140, 255), Color3.fromRGB(18, 32, 68)
local RAINBOW = { Color3.fromRGB(255, 90, 110), ORANGE, Color3.fromRGB(255, 230, 90), LIME, CYAN, PURPLE }

local function smoothstep(t: number): number
	t = math.clamp(t, 0, 1)
	return t * t * (3 - 2 * t)
end

local function newPart(props): Part
	local p = Instance.new("Part")
	p.Anchored = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	for k, v in props do
		(p :: any)[k] = v
	end
	return p
end

-- scenery: never collides, never hit by ground probes or the camera
local function decoPart(props): Part
	local p = newPart(props)
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	return p
end

local function zone(parent, name, tag, cf, size, attrs)
	local z = decoPart({ Name = name, CFrame = cf, Size = size, Transparency = 1, CastShadow = false })
	CollectionService:AddTag(z, tag)
	for k, v in attrs or {} do
		z:SetAttribute(k, v)
	end
	z.Parent = parent
	return z
end

local function frameFor(yaw, pitch, bank)
	local dir = Vector3.new(-math.sin(math.rad(yaw)), 0, -math.cos(math.rad(yaw)))
	local forward = (dir * math.cos(math.rad(pitch)) + Vector3.yAxis * math.sin(math.rad(pitch))).Unit
	local right0 = forward:Cross(Vector3.yAxis).Unit
	local up0 = right0:Cross(forward).Unit
	local up = (CFrame.fromAxisAngle(forward, math.rad(bank)) * up0).Unit
	local right = forward:Cross(up).Unit
	return forward, up, right, dir
end

-- deterministic pseudo-random (scenery placement is stable between rebuilds)
local function hash(a: number, b: number): number
	local x = math.sin(a * 12.9898 + b * 78.233) * 43758.5453
	return x - math.floor(x)
end

local Builder = {}

----------------------------------------------------------------------
-- scenery pieces
----------------------------------------------------------------------
local function pine(parent, base: Vector3, h: number)
	decoPart({ Name = "Trunk", Size = Vector3.new(1.6, h * 0.35, 1.6), CFrame = CFrame.new(base + Vector3.new(0, h * 0.175, 0)), Material = Enum.Material.Wood, Color = Color3.fromRGB(110, 75, 50) }).Parent = parent
	for tier = 0, 2 do
		local w = h * (0.55 - tier * 0.14)
		local y = h * (0.35 + tier * 0.2)
		decoPart({ Name = "Leaves", Size = Vector3.new(w, h * 0.22, w), CFrame = CFrame.new(base + Vector3.new(0, y, 0)) * CFrame.Angles(0, math.rad(45 * tier), 0), Material = Enum.Material.Grass, Color = Color3.fromRGB(40, 110 + tier * 12, 70) }).Parent = parent
		decoPart({ Name = "SnowCap", Size = Vector3.new(w * 0.8, h * 0.06, w * 0.8), CFrame = CFrame.new(base + Vector3.new(0, y + h * 0.12, 0)) * CFrame.Angles(0, math.rad(45 * tier), 0), Material = Enum.Material.Snow, Color = Color3.fromRGB(250, 252, 255) }).Parent = parent
	end
end

local function flag(parent, base: Vector3, color: Color3, facing: Vector3)
	decoPart({ Name = "Pole", Size = Vector3.new(0.5, 12, 0.5), CFrame = CFrame.new(base + Vector3.new(0, 6, 0)), Material = Enum.Material.SmoothPlastic, Color = NAVY }).Parent = parent
	decoPart({ Name = "Flag", Size = Vector3.new(0.2, 3, 5), CFrame = CFrame.lookAt(base + Vector3.new(0, 10.5, 0), base + Vector3.new(0, 10.5, 0) + facing) * CFrame.new(0, 0, 2.5), Material = Enum.Material.SmoothPlastic, Color = color }).Parent = parent
end

local function crystal(parent, base: Vector3, h: number, color: Color3, light: boolean)
	local c = decoPart({ Name = "Crystal", Size = Vector3.new(h * 0.28, h, h * 0.28), CFrame = CFrame.new(base + Vector3.new(0, h * 0.4, 0)) * CFrame.Angles(math.rad(12), math.rad(h * 17 % 90), math.rad(-10)), Material = Enum.Material.Neon, Color = color, Transparency = 0.25, CastShadow = false })
	if light then
		local l = Instance.new("PointLight")
		l.Color, l.Range, l.Brightness, l.Shadows = color, 26, 1.6, false
		l.Parent = c
	end
	c.Parent = parent
end

local function rock(parent, base: Vector3, s: number, seed: number, color: Color3?, material: Enum.Material?)
	decoPart({ Name = "Rock", Size = Vector3.new(s, s * (0.6 + hash(seed, 1) * 0.8), s * (0.7 + hash(seed, 2) * 0.5)), CFrame = CFrame.new(base) * CFrame.Angles(hash(seed, 3) * 0.5, hash(seed, 4) * 6.28, hash(seed, 5) * 0.4), Material = material or Enum.Material.Slate, Color = color or Color3.fromRGB(120, 130, 150) }).Parent = parent
end

local function house(parent, base: Vector3, facing: Vector3, color: Color3)
	local cf = CFrame.lookAt(base, base + facing)
	decoPart({ Name = "House", Size = Vector3.new(16, 10, 14), CFrame = cf * CFrame.new(0, 5, 0), Material = Enum.Material.WoodPlanks, Color = color }).Parent = parent
	for side = -1, 1, 2 do
		local w = Instance.new("WedgePart")
		w.Anchored, w.CanCollide, w.CanQuery, w.CanTouch = true, false, false, false
		w.Size = Vector3.new(17, 6, 7.5)
		w.CFrame = cf * CFrame.new(0, 13, side * 3.75) * CFrame.Angles(0, if side > 0 then math.pi else 0, 0)
		w.Material, w.Color = Enum.Material.Snow, Color3.fromRGB(250, 252, 255)
		w.Parent = parent
	end
	decoPart({ Name = "Window", Size = Vector3.new(4, 3, 0.3), CFrame = cf * CFrame.new(0, 5.5, -7.1), Material = Enum.Material.Neon, Color = Color3.fromRGB(255, 210, 120) }).Parent = parent
end

-- side scenery for one slide piece (called every few pieces)
local function sceneryAt(kind: string, parent: Instance, mid: Vector3, right: Vector3, up: Vector3, dir: Vector3, width: number, n: number)
	for side = -1, 1, 2 do
		local r = hash(n, side)
		local off = width / 2 + 12 + r * 26
		local base = mid + right * side * off - Vector3.new(0, 2, 0)
		if kind == "summit" then
			if n % 2 == 0 then
				flag(parent, mid + right * side * (width / 2 + 9), RAINBOW[(n // 2) % #RAINBOW + 1], dir)
			else
				rock(parent, base - Vector3.new(0, 4, 0), 8 + r * 10, n * 2 + side, Color3.fromRGB(240, 246, 252), Enum.Material.Snow)
			end
		elseif kind == "valley" then
			rock(parent, base + right * side * 14 - Vector3.new(0, 6, 0), 22 + r * 26, n * 2 + side, Color3.fromRGB(235, 242, 250), Enum.Material.Snow)
		elseif kind == "glacier" then
			decoPart({ Name = "IceFormation", Size = Vector3.new(6 + r * 6, 18 + r * 26, 6 + r * 4), CFrame = CFrame.new(base) * CFrame.Angles(0, r * 6, (r - 0.5) * 0.5), Material = Enum.Material.Glacier, Color = Color3.fromRGB(130, 200, 245), Transparency = 0.15 }).Parent = parent
		elseif kind == "cavern" then
			crystal(parent, mid + right * side * (width / 2 + 7) - up * 1, 6 + r * 8, ({ CYAN, PINK, PURPLE })[(n + (side > 0 and 1 or 0)) % 3 + 1], n % 2 == 0)
		elseif kind == "forest" then
			pine(parent, base - Vector3.new(0, 3, 0), 22 + r * 18)
			if r > 0.5 then
				pine(parent, base + right * side * 16 + dir * 6 - Vector3.new(0, 5, 0), 18 + r * 14)
			end
		elseif kind == "rainbow" then
			crystal(parent, mid + right * side * (width / 2 + 8) - up * 1, 5 + r * 6, RAINBOW[(n + (side > 0 and 3 or 0)) % #RAINBOW + 1], n % 3 == 0)
		elseif kind == "canyon" then
			decoPart({ Name = "CanyonWall", Size = Vector3.new(14, 46 + r * 30, 30), CFrame = CFrame.lookAt(mid + right * side * (width / 2 + 16) + Vector3.new(0, 12, 0), mid + right * side * (width / 2 + 16) + Vector3.new(0, 12, 0) + dir), Material = Enum.Material.Slate, Color = Color3.fromRGB(150, 160, 178) }).Parent = parent
			decoPart({ Name = "SnowLedge", Size = Vector3.new(16, 3, 31), CFrame = CFrame.lookAt(mid + right * side * (width / 2 + 16) + Vector3.new(0, 36 + r * 15, 0), mid + right * side * (width / 2 + 16) + Vector3.new(0, 36 + r * 15, 0) + dir), Material = Enum.Material.Snow, Color = Color3.fromRGB(250, 252, 255) }).Parent = parent
		elseif kind == "freefall" then
			if n % 2 == 0 then
				flag(parent, mid + right * side * (width / 2 + 9), RAINBOW[(n // 2 + (side > 0 and 2 or 0)) % #RAINBOW + 1], dir)
			end
		end
	end
end

----------------------------------------------------------------------
-- build
----------------------------------------------------------------------
function Builder.build(def)
	local STEP = def.step or 8
	local SCALE = def.scale or 1
	local function sc(v: number?): number?
		return if v then v * SCALE else nil
	end
	local world = workspace:FindFirstChild("World") or Instance.new("Folder")
	world.Name = "World"
	world.Parent = workspace
	local old = world:FindFirstChild(def.id)
	if old then
		old:Destroy()
	end
	local course = Instance.new("Model")
	course.Name = def.id
	course:SetAttribute("CourseId", def.id)
	local slide = Instance.new("Folder")
	slide.Name = "Slide"
	slide.Parent = course
	local deco = Instance.new("Folder")
	deco.Name = "Decor"
	deco.Parent = course
	local zones = Instance.new("Folder")
	zones.Name = "Zones"
	zones.Parent = course
	local obstacles = Instance.new("Folder")
	obstacles.Name = "Obstacles"
	obstacles.Parent = course

	local START_Y = def.startY or 400
	local startW = def.startWidth or 60
	-- Start platform (summit plaza) -------------------------------------------
	local startTop = Vector3.new(0, START_Y, 0)
	local plazaW = math.max(startW + 30, 90)
	local platform = newPart({ Name = "StartPlatform", Size = Vector3.new(plazaW, THICK, 70), CFrame = CFrame.new(startTop + Vector3.new(0, -THICK / 2, 35)), Material = Enum.Material.Snow, Color = Color3.fromRGB(245, 250, 255) })
	platform:SetAttribute("Surface", "PackedSnow")
	platform.Parent = course
	local spawnPad = newPart({ Name = "LobbySpawn", Size = Vector3.new(16, 1, 12), CFrame = CFrame.new(startTop + Vector3.new(0, 0.5, 52)), Material = Enum.Material.SmoothPlastic, Color = CYAN, CanCollide = true })
	CollectionService:AddTag(spawnPad, "LobbySpawn")
	spawnPad.Parent = course
	-- starting gates: a row of arches across the start line + flags around the plaza
	local gateW = startW - 8
	for _, x in { -gateW / 2, gateW / 2 } do
		newPart({ Name = "GatePost", Size = Vector3.new(2.5, 16, 2.5), CFrame = CFrame.new(x, START_Y + 8, 1), Material = Enum.Material.SmoothPlastic, Color = PINK }).Parent = deco
	end
	newPart({ Name = "GateTop", Size = Vector3.new(gateW + 4, 3, 3), CFrame = CFrame.new(0, START_Y + 17, 1), Material = Enum.Material.SmoothPlastic, Color = NAVY }).Parent = deco
	decoPart({ Name = "GateGlow", Size = Vector3.new(gateW, 0.3, 4), CFrame = CFrame.new(0, START_Y + 0.15, 2), Material = Enum.Material.Neon, Color = CYAN }).Parent = deco
	for i = 0, 9 do
		local a = i / 9 * math.pi
		flag(deco, startTop + Vector3.new(math.cos(a) * (plazaW / 2 - 3), 0, 35 + math.sin(a) * 32), RAINBOW[i % #RAINBOW + 1], Vector3.new(1, 0, 0))
	end
	zone(zones, "SlideStartZone", "SlideStartZone", CFrame.lookAt(Vector3.new(0, START_Y + 4, 2), Vector3.new(0, START_Y + 4, -10)), Vector3.new(gateW, 8, 4))

	-- Slide spline ------------------------------------------------------------
	local pos = startTop
	local yaw, pitch, bank, width = 0, 0, 0, startW
	local minY = START_Y
	local minX, maxX, minZ, maxZ = -80, 80, -10, 80
	local pieceCount, partCount = 0, 0
	local legStarts = {}
	local nodes = { { pos = startTop, up = Vector3.yAxis, w = startW, seg = 1 } }
	local segments, hops, islands = {}, {}, {}
	-- M6: ring centres (Ring Rush / Air Show scoring), leg spans (challenges + snowflake trails)
	local ringList, legSpans = {}, {}
	local function routeDistNow(): number
		return (#nodes - 1) * STEP
	end
	for legIndex, leg in def.legs do
		local length = sc(leg.length) :: number
		local transition = sc(leg.transition or 30) :: number
		local startPitch, startBank, startWidth, startYaw = pitch, bank, width, yaw
		local steps = math.floor(length / STEP)
		-- turns always bank INTO the curve (outside edge high), whatever sign the definition uses
		local legBank = if leg.yaw ~= 0 then math.abs(leg.bank) * -math.sign(leg.yaw) else leg.bank
		local legModel = Instance.new("Model")
		legModel.Name = string.format("%02d_%s", legIndex, leg.name)
		legModel:SetAttribute("Segment", leg.name)
		legModel:SetAttribute("Region", leg.region or leg.name)
		legModel:SetAttribute("SegmentIndex", legIndex)
		legModel:SetAttribute("SegmentType", leg.kind or "Slope")
		legModel:SetAttribute("Length", steps * STEP)
		legModel:SetAttribute("Surface", leg.surface)
		legModel.Parent = slide
		local legDeco = Instance.new("Folder")
		legDeco.Name = legModel.Name
		legDeco.Parent = deco
		local f0, _, _, dir0 = frameFor(yaw, pitch, bank)
		legModel:SetAttribute("EntryCFrame", CFrame.lookAt(pos, pos + f0))
		local legStartDist = routeDistNow()
		legSpans[legIndex] = { from = legStartDist, to = legStartDist + steps * STEP }
		table.insert(legStarts, { pos = pos, dir = dir0, width = width, name = leg.region or leg.name, index = legIndex })
		for _, isl in leg.islands or {} do
			table.insert(islands, { from = legStartDist + sc(isl.at), to = legStartDist + sc(isl.at) + sc(isl.length), lat = isl.lateral, half = isl.half or 5 })
		end
		local halfpipe = leg.berms == "halfpipe"
		for i = 1, steps do
			local s = i * STEP
			local sPrev = s - STEP
			local function hit(at: number?): boolean
				local a = sc(at)
				return a ~= nil and a >= sPrev and a < s
			end
			local k = smoothstep(s / transition)
			pitch = startPitch + (leg.pitch - startPitch) * k
			bank = startBank + (legBank - startBank) * k
			if leg.yaw ~= 0 then
				local outK = smoothstep((length - s) / transition)
				bank = startBank + (legBank - startBank) * math.min(k, outK)
			end
			width = startWidth + (leg.width - startWidth) * k
			local yawTarget = startYaw + leg.yaw * smoothstep(s / length)
			if leg.wiggle then
				yawTarget += math.sin(s / length * math.pi * 2) * leg.wiggle
			end
			yaw = yawTarget
			local forward, up, right, dir = frameFor(yaw, pitch, bank)
			local nextPos = pos + forward * STEP
			local mid = (pos + nextPos) / 2
			local overlap = 1.5 + width * 0.07
			local look = SURFACE_LOOK[leg.surface] or SURFACE_LOOK.PackedSnow
			local piece = newPart({
				Name = "Piece" .. i,
				Size = Vector3.new(width, THICK, STEP + overlap),
				CFrame = CFrame.fromMatrix(mid - up * THICK / 2, right, up),
				Material = if leg.bridge then Enum.Material.Ice else look[1],
				Color = leg.color or look[2],
				Transparency = if leg.bridge then 0.1 else 0,
			})
			piece:SetAttribute("Surface", leg.surface)
			piece:SetAttribute("Flow", dir)
			piece:SetAttribute("SoftEdges", leg.berms == true)
			piece.Parent = legModel
			pieceCount += 1
			if leg.berms then
				local angle, bw = (if halfpipe then 58 else 40), (if halfpipe then 13 else 7)
				for side = -1, 1, 2 do
					local tilt = CFrame.fromAxisAngle(forward, math.rad(angle) * -side)
					local bermUp = (tilt * up).Unit
					local bermRight = forward:Cross(bermUp).Unit
					local edge = mid + right * side * (width / 2)
					local bermCentre = edge + bermRight * side * (bw / 2 - 0.5) - bermUp * 1.5
					local berm = newPart({
						Name = "Berm",
						Size = Vector3.new(bw, 3, STEP + overlap),
						CFrame = CFrame.fromMatrix(bermCentre, bermRight, bermUp),
						Material = if leg.bridge then Enum.Material.Glass else Enum.Material.Snow,
						Color = if leg.bridge then Color3.fromRGB(190, 235, 255) elseif halfpipe and leg.color then leg.color else Color3.fromRGB(225, 236, 248),
						Transparency = if leg.bridge then 0.35 else 0,
					})
					berm:SetAttribute("Surface", "Snow")
					berm:SetAttribute("Flow", dir)
					berm:SetAttribute("Berm", true)
					berm.Parent = legModel
					partCount += 1
				end
			end
			-- neon lane strips (Rainbow Rapids) / bridge underside beams
			if leg.lanes then
				for li = 1, 3 do
					local x = (li - 2) * width / 4
					decoPart({ Name = "Lane", Size = Vector3.new(1, 0.15, STEP + 0.5), CFrame = CFrame.fromMatrix(mid + right * x + up * 0.08, right, up), Material = Enum.Material.Neon, Color = RAINBOW[(i // 2 + li) % #RAINBOW + 1], CastShadow = false }).Parent = legDeco
				end
			end
			if leg.bridge and i % 4 == 0 then
				decoPart({ Name = "BridgeBeam", Size = Vector3.new(width + 10, 3, 3), CFrame = CFrame.fromMatrix(mid - up * (THICK + 2), right, up), Material = Enum.Material.Wood, Color = Color3.fromRGB(120, 85, 60) }).Parent = legDeco
			end
			-- tunnel arches every 3 pieces (+ roof slabs for ice/crystal caves)
			if leg.tunnel and i % 3 == 0 then
				local span = width + 16
				local hgt = 24
				local col = if leg.tunnel == "rainbow" then RAINBOW[(i // 3) % #RAINBOW + 1] elseif leg.tunnel == "crystal" then ({ CYAN, PINK, PURPLE })[(i // 3) % 3 + 1] else Color3.fromRGB(140, 205, 245)
				-- Glass, not Neon: neon arches bloomed into a glaring bar across the view (M4 playtest)
				local mat = if leg.tunnel == "ice" then Enum.Material.Glacier else Enum.Material.Glass
				for side = -1, 1, 2 do
					decoPart({ Name = "ArchPost", Size = Vector3.new(2.5, hgt, 2.5), CFrame = CFrame.fromMatrix(mid + right * side * span / 2 + up * (hgt / 2 - 2), right, up), Material = mat, Color = col, CastShadow = false }).Parent = legDeco
				end
				local archTop = decoPart({ Name = "ArchTop", Size = Vector3.new(span + 2.5, 2.5, 2.5), CFrame = CFrame.fromMatrix(mid + up * (hgt - 2), right, up), Material = mat, Color = col, CastShadow = false })
				archTop.Parent = legDeco
				if leg.tunnel ~= "rainbow" then
					decoPart({ Name = "Roof", Size = Vector3.new(span + 6, 3, STEP * 3 + 2), CFrame = CFrame.fromMatrix(mid - forward * STEP + up * (hgt + 0.5), right, up), Material = Enum.Material.Glacier, Color = if leg.tunnel == "crystal" then Color3.fromRGB(70, 60, 120) else Color3.fromRGB(150, 210, 245), Transparency = if leg.tunnel == "crystal" then 0 else 0.35 }).Parent = legDeco
				end
				if leg.tunnel == "crystal" or leg.tunnel == "rainbow" then
					local l = Instance.new("PointLight")
					l.Color, l.Range, l.Brightness, l.Shadows = col, 30, 1.4, false
					l.Parent = archTop
				end
			end
			if leg.scenery and i % 3 == 1 then
				sceneryAt(leg.scenery, legDeco, mid, right, up, dir, width, pieceCount)
			end
			-- mountain body under the slide (visual only)
			if i % 6 == 3 then
				local depth = math.max(40, pos.Y - (def.floorY or 0))
				decoPart({ Name = "MountainBody", Size = Vector3.new(width + 70, depth, STEP * 6 + 10), CFrame = CFrame.lookAt(mid - Vector3.new(0, 14 + depth / 2, 0), mid - Vector3.new(0, 14 + depth / 2, 0) + dir), Material = Enum.Material.Snow, Color = Color3.fromRGB(226, 236, 248), CastShadow = false }).Parent = legDeco
			end
			-- kickers (a wedge ON the slope: optional, nobody can fall into a gap)
			for _, kick in leg.kickers or {} do
				if hit(kick.at) then
					local big = kick.size == "big"
					local kickLen, kickH, kickW = (if big then 22 else 12), (if big then 5 else 2.6), (if big then 28 else 16)
					local base = mid + right * (kick.lateral or 0) + forward * 2
					local wedge = Instance.new("WedgePart")
					wedge.Name = "Kicker"
					wedge.Anchored = true
					wedge.Size = Vector3.new(kickW, kickH, kickLen)
					wedge.CFrame = CFrame.fromMatrix(base + up * kickH / 2, -right, up)
					wedge.Material = Enum.Material.Snow
					wedge.Color = if big then PINK else Color3.fromRGB(255, 200, 120)
					wedge:SetAttribute("Surface", "PackedSnow")
					wedge:SetAttribute("Flow", dir)
					wedge.Parent = legModel
					for a = 1, 3 do
						decoPart({ Name = "KickerMark", Size = Vector3.new(kickW * 0.4, 0.2, 1.2), CFrame = CFrame.fromMatrix(base - forward * (kickLen / 2 + a * 4) + up * 0.1, right, up), Material = Enum.Material.Neon, Color = ORANGE, CastShadow = false }).Parent = legDeco
					end
					table.insert(hops, routeDistNow() + STEP / 2)
				end
			end
			for _, pad in leg.pads or {} do
				if hit(pad.at) then
					local p = decoPart({ Name = "BoostPad", Size = Vector3.new(10, 0.3, 8), CFrame = CFrame.fromMatrix(mid + right * (pad.lateral or 0) + up * 0.15, right, up), Material = Enum.Material.Neon, Color = ORANGE, CastShadow = false })
					CollectionService:AddTag(p, "BoostPad")
					p:SetAttribute("Boost", pad.boost or 18)
					p:SetAttribute("Duration", 1.4)
					p.Parent = legModel
				end
			end
			for ri, ring in leg.rings or {} do
				if hit(ring.at) then
					local c = mid + right * (ring.lateral or 0) + up * 5.5
					local col = RAINBOW[(legIndex + ri) % #RAINBOW + 1]
					local ringModel = Instance.new("Model")
					ringModel.Name = "BoostRing"
					for seg = 0, 11 do
						local a = seg / 12 * math.pi * 2
						local p = c + (right * math.cos(a) + up * math.sin(a)) * 6
						if (p - mid):Dot(up) > 0.5 then
							decoPart({ Name = "RingSeg", Size = Vector3.new(0.9, 3.4, 0.9), CFrame = CFrame.fromMatrix(p, right * -math.sin(a) + up * math.cos(a), forward) * CFrame.Angles(0, 0, 0), Material = Enum.Material.Neon, Color = col, CastShadow = false }).Parent = ringModel
						end
					end
					table.insert(ringList, { pos = c, dist = routeDistNow() + STEP / 2, leg = legIndex })
					local z = zone(ringModel, "BoostRingZone", "BoostPad", CFrame.fromMatrix(c, right, up), Vector3.new(11, 11, 4), { Boost = ring.boost or 16, Duration = 1.2 })
					z.Name = "BoostRingZone"
					ringModel.Parent = legModel
				end
			end
			for _, pile in leg.piles or {} do
				if hit(pile.at) then
					local lat = pile.lateral or 0
					if pile.tree then
						local trunk = newPart({ Name = "TreeTrunk", Shape = Enum.PartType.Cylinder, Size = Vector3.new(16, 3.4, 3.4), CFrame = CFrame.fromMatrix(mid + right * lat + up * 7, up, -right), Material = Enum.Material.Wood, Color = Color3.fromRGB(110, 75, 50) })
						trunk.Parent = legModel
						pine(legDeco, mid + right * lat + up * 3, 24)
						table.insert(islands, { from = routeDistNow() - 4, to = routeDistNow() + STEP + 4, lat = lat, half = 2.5 })
					elseif pile.solid then
						newPart({ Name = "Snowbank", Shape = Enum.PartType.Ball, Size = Vector3.new(11, 11, 11), CFrame = CFrame.new(mid + right * lat + up * 1), Material = Enum.Material.Snow, Color = Color3.fromRGB(220, 232, 248) }).Parent = legModel
						table.insert(islands, { from = routeDistNow() - 6, to = routeDistNow() + STEP + 6, lat = lat, half = 5.5 })
					else
						local p = decoPart({ Name = "SnowPile", Shape = Enum.PartType.Ball, Size = Vector3.new(9, 9, 9), CFrame = CFrame.new(mid + right * lat + up * 1.2), Material = Enum.Material.Snow, Color = Color3.fromRGB(250, 252, 255) })
						CollectionService:AddTag(p, "SnowPile")
						p:SetAttribute("Slow", 0.3)
						p.Parent = legModel
					end
				end
			end
			-- split-lane dividers: soft (Berm) walls the penguin glances off instead of bonking
			for _, isl in leg.islands or {} do
				local a0, a1 = sc(isl.at) :: number, (sc(isl.at) :: number) + (sc(isl.length) :: number)
				if s > a0 and sPrev < a1 then
					local taper = math.clamp(math.min(s - a0, a1 - sPrev) / 24, 0.25, 1)
					local w = (isl.half or 5) * 2 * taper
					local wall = newPart({ Name = "Divider", Size = Vector3.new(w, 5, STEP + overlap), CFrame = CFrame.fromMatrix(mid + right * isl.lateral + up * 2.5, right, up), Material = Enum.Material.Snow, Color = isl.color or Color3.fromRGB(205, 222, 242) })
					wall:SetAttribute("Surface", "Snow")
					wall:SetAttribute("Berm", true)
					wall:SetAttribute("Flow", dir)
					wall.Parent = legModel
					if i % 2 == 0 then
						if leg.scenery == "forest" then
							pine(legDeco, mid + right * isl.lateral + up * 5, 16)
						elseif leg.scenery == "cavern" or leg.scenery == "rainbow" then
							crystal(legDeco, mid + right * isl.lateral + up * 4, 7, ({ CYAN, PINK, PURPLE })[i % 3 + 1], false)
						end
					end
				end
			end
			for _, spec in leg.obstacles or {} do
				if hit(spec.at) then
					local scaled = table.clone(spec)
					if spec.length then
						scaled.length = sc(spec.length)
					end
					Builder.makeObstacle(scaled, obstacles, mid, right, up, width, routeDistNow() + STEP / 2)
				end
			end
			pos = nextPos
			-- extra recovery point halfway along long legs (keeps respawns <= ~180 studs apart)
			if steps * STEP > 200 and i == steps // 2 then
				table.insert(legStarts, { pos = pos, dir = dir, width = width, name = leg.region or leg.name, index = legIndex + 0.5 })
			end
			table.insert(nodes, { pos = pos, up = up, w = width, seg = legIndex })
			minY = math.min(minY, pos.Y)
			minX = math.min(minX, pos.X - width)
			maxX = math.max(maxX, pos.X + width)
			minZ = math.min(minZ, pos.Z - width)
			maxZ = math.max(maxZ, pos.Z + width)
		end
		local fEnd = frameFor(yaw, pitch, bank)
		legModel:SetAttribute("ExitCFrame", CFrame.lookAt(pos, pos + fEnd))
		table.insert(segments, { name = leg.name, kind = leg.kind or "Slope", region = leg.region or leg.name })
		task.wait()
	end

	-- Recovery points (one at every leg start, facing down the course)
	for _, info in legStarts do
		local p = info.pos + Vector3.new(0, 30, 0)
		local rp = zone(zones, "Recovery_" .. info.index, "RecoveryPoint", CFrame.lookAt(p, p + info.dir), Vector3.new(info.width + 10, 70, 10), { Order = info.index, Region = info.name })
		rp:SetAttribute("SpawnOffset", Vector3.new(0, -27, 0))
	end

	-- Finish plaza, arch, zone and village ------------------------------------------
	local _, _, _, endDir = frameFor(yaw, 0, 0)
	local endRight = endDir:Cross(Vector3.yAxis).Unit
	local plazaLen = def.finishPlaza or 64
	local finishCentre = pos + endDir * (plazaLen / 2 - 2)
	local finishPlatform = newPart({ Name = "FinishPlatform", Size = Vector3.new(math.max(80, width + 40), THICK, plazaLen), CFrame = CFrame.lookAt(finishCentre - Vector3.new(0, THICK / 2, 0), finishCentre - Vector3.new(0, THICK / 2, 0) + endDir), Material = Enum.Material.Snow, Color = Color3.fromRGB(245, 250, 255) })
	finishPlatform:SetAttribute("Surface", "Snow")
	finishPlatform.Parent = course
	local archCF = CFrame.lookAt(pos, pos + endDir)
	local archHalf = math.max(24, width / 2 + 4)
	for side = -1, 1, 2 do
		newPart({ Name = "FinishPost", Size = Vector3.new(3, 20, 3), CFrame = archCF + endRight * side * archHalf + Vector3.new(0, 10, 0), Material = Enum.Material.SmoothPlastic, Color = LIME }).Parent = deco
	end
	newPart({ Name = "FinishBanner", Size = Vector3.new(archHalf * 2 + 3, 4, 1.5), CFrame = archCF + Vector3.new(0, 20, 0), Material = Enum.Material.SmoothPlastic, Color = NAVY }).Parent = deco
	decoPart({ Name = "FinishLine", Size = Vector3.new(archHalf * 2 - 2, 0.3, 3), CFrame = archCF + Vector3.new(0, 0.2, 0), Material = Enum.Material.Neon, Color = LIME }).Parent = deco
	zone(zones, "FinishZone", "FinishZone", archCF + Vector3.new(0, 6, 0), Vector3.new(archHalf * 2 + 4, 14, 4))
	if def.village then
		for i = 0, 7 do
			local side = if i % 2 == 0 then -1 else 1
			local along = 12 + (i // 2) * 22
			local at = pos + endDir * along + endRight * side * (math.max(80, width + 40) / 2 + 14) - Vector3.new(0, THICK, 0)
			decoPart({ Name = "VillageGround", Size = Vector3.new(30, THICK, 24), CFrame = CFrame.lookAt(at - Vector3.new(0, THICK / 2 - THICK, 0), at - Vector3.new(0, THICK / 2 - THICK, 0) + endDir), Material = Enum.Material.Snow, Color = Color3.fromRGB(240, 246, 252) }).Parent = deco
			house(deco, at + Vector3.new(0, THICK, 0), -endRight * side, RAINBOW[i % #RAINBOW + 1]:Lerp(Color3.fromRGB(150, 110, 80), 0.55))
		end
	end
	minY = math.min(minY, finishCentre.Y)

	-- Out-of-bounds catch, valley floor and distant mountains -------------------------
	local cx, cz = (minX + maxX) / 2, (minZ + maxZ) / 2
	local sx, sz = (maxX - minX) + 600, (maxZ - minZ) + 600
	zone(zones, "OutOfBounds", "OutOfBounds", CFrame.new(cx, minY - 45, cz), Vector3.new(sx, 20, sz))
	local floorY = minY - 60
	local tile = 2048
	for tx = 0, math.ceil(sx / tile) - 1 do
		for tz = 0, math.ceil(sz / tile) - 1 do
			local x0, z0 = cx - sx / 2 + (tx + 0.5) * tile, cz - sz / 2 + (tz + 0.5) * tile
			decoPart({ Name = "ValleyFloor", Size = Vector3.new(tile, 4, tile), CFrame = CFrame.new(x0, floorY, z0), Material = Enum.Material.Snow, Color = Color3.fromRGB(230, 240, 250), CastShadow = false }).Parent = deco
		end
	end
	if def.mountains then
		local ring = Instance.new("Folder")
		ring.Name = "DistantMountains"
		ring.Parent = deco
		local radius = math.max(sx, sz) / 2 + 500
		for m = 0, 13 do
			local a = m / 14 * math.pi * 2
			local h = 900 + hash(m, 7) * 1500
			local base = Vector3.new(cx + math.cos(a) * radius, floorY, cz + math.sin(a) * radius)
			local look = CFrame.lookAt(base, Vector3.new(cx, floorY, cz))
			for half = -1, 1, 2 do
				local w = Instance.new("WedgePart")
				w.Anchored, w.CanCollide, w.CanQuery, w.CanTouch, w.CastShadow = true, false, false, false, false
				w.Size = Vector3.new(h * 1.2, h, h * 0.45)
				w.CFrame = look * CFrame.new(0, h / 2, half * h * 0.225) * CFrame.Angles(0, if half > 0 then math.pi else 0, 0)
				w.Material, w.Color = Enum.Material.Snow, Color3.fromRGB(205, 220, 240):Lerp(Color3.fromRGB(150, 170, 200), hash(m, 9) * 0.5)
				w.Parent = ring
			end
		end
	end

	-- M6: Snowflake trails (collectible paths). Positions come from the finished centre line so
	-- the server can validate pickups from the route data alone (StreamingEnabled-safe).
	local flakeList = {}
	local flakeFolder = Instance.new("Folder")
	flakeFolder.Name = "Flakes"
	flakeFolder.Parent = course
	local function sampleNodes(d: number): (Vector3, Vector3, Vector3, number)
		local f = math.clamp(d / STEP, 0, #nodes - 2)
		local i = math.floor(f) + 1
		local a, b = nodes[i], nodes[i + 1]
		local t = f - (i - 1)
		local fwd = (b.pos - a.pos).Unit
		local up = a.up:Lerp(b.up, t).Unit
		return a.pos:Lerp(b.pos, t), fwd, fwd:Cross(up).Unit, a.w + (b.w - a.w) * t
	end
	-- M7: every trail gets a mirrored twin (variant 2); CourseVariation picks A or B per leg per round.
	-- trail.fixed = true keeps a single trail (variant 0), e.g. crystals inside a specific tunnel.
	for legIndex, leg in def.legs do
		local span = legSpans[legIndex]
		local variants = {}
		for _, trail in leg.flakes or {} do
			if trail.fixed then
				table.insert(variants, { trail = trail, variant = 0, mirror = 1 })
			else
				table.insert(variants, { trail = trail, variant = 1, mirror = 1 })
				table.insert(variants, { trail = trail, variant = 2, mirror = -1 })
			end
		end
		for _, tv in variants do
			local trail, mirror = tv.trail, tv.mirror
			local count = trail.count or 10
			local col = trail.color or Color3.fromRGB(40, 150, 255)
			for k = 0, count - 1 do
				local u = if count > 1 then k / (count - 1) else 0
				local d = span.from + (sc(trail.at) :: number) + (sc(trail.length or 120) :: number) * u
				local p, fwd, right = sampleNodes(d)
				local lat = mirror * ((trail.lateral or 0) + (trail.weave or 0) * math.sin(u * math.pi * 2 * (trail.waves or 1)))
				local up = right:Cross(fwd).Unit
				local centre = p + right * lat + up * 3
				local id = #flakeList + 1
				table.insert(flakeList, { pos = centre, dist = d, leg = legIndex, variant = tv.variant })
				local m = Instance.new("Model")
				m.Name = "Flake_" .. id
				for bar = 0, 2 do
					local part = decoPart({ Name = "Bar", Size = Vector3.new(0.7, 4.6, 0.7), CFrame = CFrame.lookAt(centre, centre + fwd) * CFrame.Angles(0, 0, bar * math.pi / 3), Material = Enum.Material.Neon, Color = col, CastShadow = false })
					part.Parent = m
				end
				m.PrimaryPart = m:FindFirstChildWhichIsA("BasePart")
				m:SetAttribute("FlakeId", id)
				m:SetAttribute("Variant", tv.variant)
				m.Parent = flakeFolder
			end
		end
	end
	local challengeList = {}
	for legIndex, leg in def.legs do
		local ch = leg.challenge
		if ch then
			local span = legSpans[legIndex]
			local target = ch.target
			local laneLat = 0
			if ch.kind == "Rings" then
				target = target or #(leg.rings or {})
			elseif ch.kind == "Flakes" then
				local n = 0
				for _, f in flakeList do
					if f.leg == legIndex and f.variant ~= 2 then
						n += 1
					end
				end
				target = target or math.max(1, math.floor(n * 0.75))
			elseif ch.kind == "Lane" then
				local isl = (leg.islands or {})[1]
				laneLat = if isl then isl.lateral + math.sign(isl.lateral) * (isl.half or 5) else 0
				target = target or 0.6
			end
			table.insert(challengeList, { leg = legIndex, name = ch.name, kind = ch.kind, from = span.from, to = span.to, target = target or 0, lat = laneLat, hint = ch.hint or "", branch = ch.branch == true })
		end
	end
	-- M7: branch gates. Each split's SIDE lane (beyond the divider, away from the centre line) gets a
	-- soft angled gate at its mouth that funnels penguins back to the main lane when the round closes
	-- it. Built open (invisible, no collision); RoundVariationService toggles them before the race.
	local branchList = {}
	local gateFolder = Instance.new("Folder")
	gateFolder.Name = "BranchGates"
	gateFolder.Parent = course
	for legIndex, leg in def.legs do
		local isl = (leg.islands or {})[1]
		if isl then
			local span = legSpans[legIndex]
			local a0 = span.from + (sc(isl.at) :: number)
			local sg = if isl.lateral >= 0 then 1 else -1
			local p1, _, r1, w1 = sampleNodes(a0 - 30)
			local p2, _, r2 = sampleNodes(a0 + 2)
			local up1 = r1:Cross((p2 - p1).Unit).Unit
			local outer = p1 + r1 * sg * (w1 / 2 - 1) + up1 * 2.5
			local inner = p2 + r2 * (isl.lateral - sg * (isl.half or 5) * 0.5) + up1 * 2.5
			local along = inner - outer
			local gate = newPart({ Name = "BranchGate", Size = Vector3.new(3, 5, along.Magnitude + 2), CFrame = CFrame.lookAt(outer + along / 2, inner, up1), Material = Enum.Material.Snow, Color = Color3.fromRGB(255, 170, 70) })
			gate:SetAttribute("Surface", "Snow")
			gate:SetAttribute("Berm", true)
			gate:SetAttribute("Flow", along.Unit)
			gate:SetAttribute("GateLeg", legIndex)
			gate.CanCollide, gate.CanQuery, gate.CanTouch, gate.Transparency = false, false, false, 1
			gate.Parent = gateFolder
			for k = 0, 3 do -- striped barrier boards so it reads as CLOSED, not as terrain
				local at = outer + along * ((k + 0.5) / 4) + up1 * 3.2
				local stripe = decoPart({ Name = "GateStripe", Size = Vector3.new(3.4, 1.2, along.Magnitude / 8), CFrame = CFrame.lookAt(at, at + along, up1), Material = Enum.Material.Neon, Color = Color3.fromRGB(255, 255, 255), CastShadow = false })
				stripe:SetAttribute("GateLeg", legIndex)
				stripe.Transparency = 1
				stripe.Parent = gateFolder
			end
			table.insert(branchList, { leg = legIndex, from = a0, to = a0 + (sc(isl.length) :: number), lat = isl.lateral })
		end
	end

	course.Parent = world
	for k = 1, 4 do
		table.insert(nodes, { pos = pos + endDir * (5 * k), up = Vector3.yAxis, w = math.max(60, width), seg = #def.legs })
	end
	Builder.writeCourseData(def.id, def.name, nodes, segments, hops, islands, { flakes = flakeList, rings = ringList, challenges = challengeList, branches = branchList })

	-- clearance check: route passing too close above/below itself (switchbacks)
	local clashes = 0
	for a = 1, #nodes, 4 do
		for b = a + 40, #nodes, 4 do
			local d = nodes[a].pos - nodes[b].pos
			if Vector3.new(d.X, 0, d.Z).Magnitude < (nodes[a].w + nodes[b].w) / 2 + 30 and math.abs(d.Y) < 90 then
				clashes += 1
			end
		end
	end
	local parts = 0
	for _, d in course:GetDescendants() do
		if d:IsA("BasePart") then
			parts += 1
		end
	end
	return {
		pieces = pieceCount,
		parts = parts,
		length = (#nodes - 5) * STEP,
		drop = START_Y - pos.Y,
		legs = #legStarts,
		clashes = clashes,
		hops = #hops,
		islands = #islands,
	}
end

----------------------------------------------------------------------
-- obstacles (same Models/attributes as TestCourseBuilder; `style` changes the look and hit box)
----------------------------------------------------------------------
local function hazardPart(props): BasePart
	local p = newPart(props)
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	return p
end

local obstacleCount = 0
function Builder.makeObstacle(spec, folder: Instance, mid: Vector3, right: Vector3, up: Vector3, width: number, routeDist: number)
	obstacleCount += 1
	local model = Instance.new("Model")
	model.Name = string.format("%s_%d", spec.kind, obstacleCount)
	model.ModelStreamingMode = Enum.ModelStreamingMode.Atomic
	model:SetAttribute("Kind", spec.kind)
	for k, v in spec do
		if type(v) == "number" and k:match("^%u") then
			model:SetAttribute(k, v)
		end
	end
	local surf = mid + right * (spec.lateral or 0)
	local base: CFrame
	local mover: BasePart
	local ICE = Color3.fromRGB(165, 220, 255)
	local style = spec.style
	local tint = spec.color
	if spec.kind == "Popper" then
		local H, W = 6, spec.width or 16
		base = CFrame.fromMatrix(surf + up * H / 2, right, up)
		mover = hazardPart({ Name = "Mover", Size = Vector3.new(W, H, 3), CFrame = base, Transparency = 1 })
		model:SetAttribute("Height", H)
		for k = 1, 4 do
			local x = -W / 2 + W / 8 + (k - 1) * W / 4
			for side = -1, 1, 2 do
				local w = Instance.new("WedgePart")
				w.Name = "Spike"
				w.Anchored, w.CanCollide, w.CanQuery, w.CanTouch = true, false, false, false
				w.Size = Vector3.new(W / 4 - 0.4, H, 1.5)
				w.CFrame = base * CFrame.new(x, 0, side * 0.75) * (if side > 0 then CFrame.Angles(0, math.pi, 0) else CFrame.identity)
				w.Material = if style == "Crystal" then Enum.Material.Neon else Enum.Material.Glacier
				w.Color = tint or Color3.fromRGB(200, 240, 255)
				w:SetAttribute("Follow", true)
				w.Parent = model
			end
		end
		hazardPart({ Name = "Warning", Size = Vector3.new(W + 2, 0.2, 6), CFrame = CFrame.fromMatrix(surf + up * 0.12, right, up), Material = Enum.Material.Neon, Color = Color3.fromRGB(120, 200, 255), Transparency = 0.6 }).Parent = model
	elseif spec.kind == "Slider" then
		local amp = spec.Amplitude or (width / 2 - 8)
		if style == "Log" then
			base = CFrame.fromMatrix(surf + up * 2, right, up)
			mover = hazardPart({ Name = "Mover", Size = Vector3.new(4, 4, 14), CFrame = base, Material = Enum.Material.Wood, Color = Color3.fromRGB(120, 80, 50) })
		elseif style == "Gate" or style == "Crystal" then
			base = CFrame.fromMatrix(surf + up * 3.5, right, up)
			mover = hazardPart({ Name = "Mover", Size = Vector3.new(10, 7, 2.5), CFrame = base, Material = Enum.Material.Neon, Color = tint or PINK, Transparency = 0.2 })
		else
			base = CFrame.fromMatrix(surf + up * 2.5, right, up)
			mover = hazardPart({ Name = "Mover", Size = Vector3.new(9, 5, 3), CFrame = base, Material = Enum.Material.Ice, Color = tint or Color3.fromRGB(150, 215, 255), Transparency = 0.15 })
		end
		hazardPart({ Name = "Track", Size = Vector3.new(amp * 2 + mover.Size.X, 0.15, 3.6), CFrame = CFrame.fromMatrix(surf + up * 0.1, right, up), Material = Enum.Material.Neon, Color = tint or CYAN, Transparency = 0.55 }).Parent = model
	elseif spec.kind == "Pendulum" then
		local pivot = spec.Pivot or 18
		base = CFrame.fromMatrix(surf + up * 3.5, right, up)
		mover = hazardPart({ Name = "Mover", Shape = Enum.PartType.Ball, Size = Vector3.new(6.5, 6.5, 6.5), CFrame = base, Material = if style == "Crystal" then Enum.Material.Neon else Enum.Material.Glacier, Color = tint or ICE })
		local rope = hazardPart({ Name = "Rope", Size = Vector3.new(0.6, pivot - 3, 0.6), CFrame = base * CFrame.new(0, 3 + (pivot - 3) / 2, 0), Material = Enum.Material.SmoothPlastic, Color = NAVY })
		rope:SetAttribute("Follow", true)
		rope.Parent = model
		local top = 3.5 + pivot
		for side = -1, 1, 2 do
			hazardPart({ Name = "Post", Size = Vector3.new(1.6, top + 1, 1.6), CFrame = CFrame.fromMatrix(mid + right * side * (width / 2 + 2) + up * (top + 1) / 2, right, up), Material = Enum.Material.SmoothPlastic, Color = tint or PINK }).Parent = model
		end
		hazardPart({ Name = "Beam", Size = Vector3.new(width + 6, 1.6, 1.6), CFrame = CFrame.fromMatrix(mid + up * top, right, up), Material = Enum.Material.SmoothPlastic, Color = NAVY }).Parent = model
	elseif spec.kind == "Spinner" then
		base = CFrame.fromMatrix(surf + up * 1.6, right, up)
		mover = hazardPart({ Name = "Mover", Size = Vector3.new(22, 2, 2.4), CFrame = base, Material = if style == "Crystal" then Enum.Material.Neon else Enum.Material.Ice, Color = tint or Color3.fromRGB(120, 200, 255) })
		hazardPart({ Name = "Hub", Shape = Enum.PartType.Cylinder, Size = Vector3.new(4, 4, 4), CFrame = base * CFrame.Angles(0, 0, math.pi / 2), Material = Enum.Material.SmoothPlastic, Color = PINK }).Parent = model
	else -- Roller
		local r = spec.Radius or 4
		base = CFrame.new(surf + up * r)
		mover = hazardPart({ Name = "Mover", Shape = Enum.PartType.Ball, Size = Vector3.new(r * 2, r * 2, r * 2), CFrame = base, Material = Enum.Material.Snow, Color = Color3.fromRGB(250, 252, 255) })
		model:SetAttribute("From", routeDist)
		model:SetAttribute("To", routeDist + (spec.length or 120))
		model:SetAttribute("Lateral", spec.lateral or 0)
		model:SetAttribute("Radius", r)
	end
	mover.Parent = model
	model.PrimaryPart = mover
	model:SetAttribute("BaseCFrame", base)
	model:SetAttribute("RouteDist", routeDist)
	CollectionService:AddTag(model, "AR_Obstacle")
	model.Parent = folder
end

-- Writes ReplicatedStorage.AvalancheRush.Courses.<id> (edit-time only: sets Source)
function Builder.writeCourseData(id: string, displayName: string, nodes, segments, hops, islands, extra)
	local root = game:GetService("ReplicatedStorage").AvalancheRush
	local folder = root:FindFirstChild("Courses") or Instance.new("Folder")
	folder.Name = "Courses"
	folder.Parent = root
	local mod = folder:FindFirstChild(id) or Instance.new("ModuleScript")
	mod.Name = id
	local lines = { "-- GENERATED by CourseBuilder. Do not edit by hand; rebuild the course instead.", "return {" }
	table.insert(lines, string.format("\tid = %q, name = %q, finishOffset = 20,", id, displayName))
	table.insert(lines, "\tsegments = {")
	for _, s in segments do
		table.insert(lines, string.format("\t\t{ name = %q, kind = %q, region = %q },", s.name, s.kind, s.region))
	end
	table.insert(lines, "\t},")
	local h = {}
	for _, d in hops or {} do
		table.insert(h, string.format("%.0f", d))
	end
	table.insert(lines, "\thops = { " .. table.concat(h, ", ") .. " },")
	table.insert(lines, "\t-- solid things on the slide NPCs steer around: from, to, lateral, half-width")
	table.insert(lines, "\tislands = {")
	for _, isl in islands or {} do
		table.insert(lines, string.format("\t\t{ %.0f, %.0f, %.1f, %.1f },", isl.from, isl.to, isl.lat, isl.half))
	end
	table.insert(lines, "\t},")
	-- M6 scoring data: snowflakes / rings { x, y, z, routeDist, leg }, challenges per leg
	if extra then
		for _, key in { "flakes", "rings" } do
			table.insert(lines, "\t" .. key .. " = {")
			for _, f in extra[key] do
				table.insert(lines, string.format("\t\t{ %.2f, %.2f, %.2f, %.0f, %d, %d },", f.pos.X, f.pos.Y, f.pos.Z, f.dist, f.leg, f.variant or 0))
			end
			table.insert(lines, "\t},")
		end
		table.insert(lines, "\tchallenges = {")
		for _, c in extra.challenges do
			table.insert(lines, string.format("\t\t{ leg = %d, name = %q, kind = %q, from = %.0f, to = %.0f, target = %s, lat = %.1f, hint = %q, branch = %s },", c.leg, c.name, c.kind, c.from, c.to, tostring(c.target), c.lat, c.hint, tostring(c.branch)))
		end
		table.insert(lines, "\t},")
		table.insert(lines, "\tbranches = {")
		for _, b in extra.branches or {} do
			table.insert(lines, string.format("\t\t{ leg = %d, from = %.0f, to = %.0f, lat = %.1f },", b.leg, b.from, b.to, b.lat))
		end
		table.insert(lines, "\t},")
	end
	table.insert(lines, "\t-- x, y, z, upX, upY, upZ, width, segment")
	table.insert(lines, "\tnodes = {")
	for _, n in nodes do
		table.insert(lines, string.format("\t\t{ %.2f, %.2f, %.2f, %.3f, %.3f, %.3f, %.1f, %d },", n.pos.X, n.pos.Y, n.pos.Z, n.up.X, n.up.Y, n.up.Z, n.w, n.seg))
	end
	table.insert(lines, "\t},")
	table.insert(lines, "}")
	mod.Source = table.concat(lines, "\n")
	mod.Parent = folder
end

return Builder
