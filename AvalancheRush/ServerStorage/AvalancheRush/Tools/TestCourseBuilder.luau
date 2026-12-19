--[[
	TestCourseBuilder (edit-time tool). Rebuild with:
	  require(game.ServerStorage.AvalancheRush.Tools.TestCourseBuilder:Clone()).build()
	Builds Workspace.World.TestCourse (destroys the previous one).

	The slide is a centre-line spline integrated in STEP-stud pieces from "legs" (length, yaw
	change, target pitch/bank/width, surface). Pitch/bank/width ease between legs with
	smoothstep over each leg's transition distance, so there are no abrupt slope changes.
	Each piece is one anchored part whose TOP face is the slide surface (+ overlap so turns have
	no gaps), carrying attributes Flow (course direction) and Surface. Optional side berms are
	tilted parts the penguin rides up and gets steered back from (not flat walls).

	Course (Milestone 1): Start platform + gate -> 1 Long Slope -> 2 Banked Turn -> 3 Ice Run ->
	4 Jump (kicker on top of the slope: optional, nobody can fall into a gap) -> 5 Snow Pile
	field (gentle obstacles + boost pad) -> 6 Recovery Flats (near-flat, tests anti-stall) ->
	7 Finish platform. RecoveryPoint at every leg start; OutOfBounds catch under everything.
--]]

local CollectionService = game:GetService("CollectionService")

local STEP = 6
local THICK = 4

local SURFACE_LOOK = {
	PackedSnow = { Enum.Material.Snow, Color3.fromRGB(245, 250, 255) },
	Snow = { Enum.Material.Snow, Color3.fromRGB(235, 244, 252) },
	SlipperyIce = { Enum.Material.Ice, Color3.fromRGB(150, 215, 255) },
	RoughIce = { Enum.Material.Glacier, Color3.fromRGB(170, 220, 250) },
}

local LEGS = {
	{ name = "Long Slope", length = 216, yaw = 0, pitch = -16, bank = 0, width = 40, surface = "PackedSnow", transition = 48, berms = true, kind = "Slope",
		obstacles = {
			{ at = 72, kind = "Roller", length = 130, lateral = -10, Period = 5.5, Weave = 3 },
			{ at = 96, kind = "Roller", length = 110, lateral = 11, Period = 5, Phase = 2.5 },
		} },
	{ name = "Banked Turn", length = 204, yaw = -90, pitch = -8, bank = 20, width = 36, surface = "PackedSnow", transition = 30, berms = true, kind = "Turn" },
	{ name = "Ice Run", length = 150, yaw = 0, pitch = -10, bank = 0, width = 36, surface = "SlipperyIce", transition = 30, berms = true, wiggle = 12, kind = "Ice" },
	{ name = "Jump", length = 120, yaw = 0, pitch = -14, bank = 0, width = 44, surface = "PackedSnow", transition = 24, berms = true, kickerAt = 42, kind = "Jump" },
	{ name = "Snow Piles", length = 168, yaw = 20, pitch = -9, bank = -4, width = 46, surface = "Snow", transition = 30, berms = true, piles = true, kind = "Obstacles" },
	{ name = "Glacier Gauntlet", length = 192, yaw = -15, pitch = -10, bank = 0, width = 46, surface = "RoughIce", transition = 30, berms = true, kind = "Hazards",
		obstacles = {
			{ at = 48, kind = "Popper", lateral = -11, width = 18, Phase = 0 },
			{ at = 48, kind = "Popper", lateral = 11, width = 18, Phase = 2 },
			{ at = 90, kind = "Slider", Amplitude = 14, Period = 3.6 },
			{ at = 126, kind = "Pendulum", Period = 3.2 },
			{ at = 162, kind = "Spinner", Period = 4.5 },
		} },
	{ name = "Recovery Flats", length = 96, yaw = 0, pitch = -2.5, bank = 0, width = 40, surface = "PackedSnow", transition = 36, berms = true, kind = "Recovery" },
	{ name = "Finish", length = 60, yaw = 0, pitch = 1.5, bank = 0, width = 44, surface = "PackedSnow", transition = 24, berms = true, kind = "Finish" },
}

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

local function zone(parent, name, tag, cf, size, attrs)
	local z = newPart({ Name = name, CFrame = cf, Size = size, Transparency = 1, CanCollide = false, CanQuery = false, CanTouch = false })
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

local Builder = {}

function Builder.build()
	local world = workspace:FindFirstChild("World") or Instance.new("Folder")
	world.Name = "World"
	world.Parent = workspace
	local old = world:FindFirstChild("TestCourse")
	if old then
		old:Destroy()
	end
	local course = Instance.new("Model")
	course.Name = "TestCourse"
	course:SetAttribute("CourseId", "TestCourse")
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

	local START_Y = 400
	-- Start platform ------------------------------------------------------
	local startTop = Vector3.new(0, START_Y, 0)
	local platform = newPart({ Name = "StartPlatform", Size = Vector3.new(60, THICK, 44), CFrame = CFrame.new(startTop + Vector3.new(0, -THICK / 2, 22)), Material = Enum.Material.Snow, Color = Color3.fromRGB(245, 250, 255) })
	platform:SetAttribute("Surface", "PackedSnow")
	platform.Parent = course
	local spawnPad = newPart({ Name = "LobbySpawn", Size = Vector3.new(14, 1, 10), CFrame = CFrame.new(startTop + Vector3.new(0, 0.5, 34)), Material = Enum.Material.SmoothPlastic, Color = Color3.fromRGB(60, 220, 255), CanCollide = true })
	CollectionService:AddTag(spawnPad, "LobbySpawn")
	spawnPad.Parent = course
	-- start gate arch + zone at the platform front edge (z = 0)
	for _, x in { -13, 13 } do
		newPart({ Name = "GatePost", Size = Vector3.new(2, 14, 2), CFrame = CFrame.new(x, START_Y + 7, 1), Material = Enum.Material.SmoothPlastic, Color = Color3.fromRGB(255, 120, 200) }).Parent = deco
	end
	newPart({ Name = "GateTop", Size = Vector3.new(28, 2.5, 2.5), CFrame = CFrame.new(0, START_Y + 15, 1), Material = Enum.Material.SmoothPlastic, Color = Color3.fromRGB(18, 32, 68) }).Parent = deco
	local glow = newPart({ Name = "GateGlow", Size = Vector3.new(24, 0.3, 4), CFrame = CFrame.new(0, START_Y + 0.15, 2), Material = Enum.Material.Neon, Color = Color3.fromRGB(60, 220, 255), CanCollide = false, CanQuery = false })
	glow.Parent = deco
	zone(zones, "SlideStartZone", "SlideStartZone", CFrame.lookAt(Vector3.new(0, START_Y + 4, 2), Vector3.new(0, START_Y + 4, -10)), Vector3.new(24, 8, 4))

	-- Slide spline ----------------------------------------------------------
	local pos = startTop
	local yaw, pitch, bank, width = 0, 0, 0, 40
	local minY, maxY = START_Y, START_Y
	local minX, maxX, minZ, maxZ = -40, 40, -10, 50
	local pieceCount = 0
	local legStarts = {}
	-- route nodes (centre line, top surface) written to a shared CourseData module for
	-- progress tracking, NPC sliders and validation (StreamingEnabled: clients can't scan pieces)
	local nodes = { { pos = startTop, up = Vector3.yAxis, w = 40, seg = 1 } }
	local segments = {}
	for legIndex, leg in LEGS do
		local startPitch, startBank, startWidth, startYaw = pitch, bank, width, yaw
		local steps = math.floor(leg.length / STEP)
		-- Segment model: a reusable unit with Entry/Exit connector frames (M2 framework)
		local legFolder = Instance.new("Model")
		legFolder.Name = string.format("%d_%s", legIndex, leg.name)
		legFolder:SetAttribute("Segment", leg.name)
		legFolder:SetAttribute("SegmentIndex", legIndex)
		legFolder:SetAttribute("SegmentType", leg.kind or "Slope")
		legFolder:SetAttribute("Length", steps * STEP)
		legFolder:SetAttribute("Surface", leg.surface)
		legFolder.Parent = slide
		local f0, _, _, dir0 = frameFor(yaw, pitch, bank)
		legFolder:SetAttribute("EntryCFrame", CFrame.lookAt(pos, pos + f0))
		table.insert(legStarts, { pos = pos, dir = dir0, width = width, name = leg.name, index = legIndex })
		for i = 1, steps do
			local s = i * STEP
			local k = smoothstep(s / leg.transition)
			pitch = startPitch + (leg.pitch - startPitch) * k
			bank = startBank + (leg.bank - startBank) * k
			if leg.yaw ~= 0 then
				-- banked turns: bank eases in, holds, and eases out over the last transition
				local outK = smoothstep((leg.length - s) / leg.transition)
				bank = startBank + (leg.bank - startBank) * math.min(k, outK)
			end
			width = startWidth + (leg.width - startWidth) * k
			local yawTarget = startYaw + leg.yaw * smoothstep(s / leg.length)
			if leg.wiggle then
				yawTarget += math.sin(s / leg.length * math.pi * 2) * leg.wiggle
			end
			yaw = yawTarget
			local forward, up, right, dir = frameFor(yaw, pitch, bank)
			local nextPos = pos + forward * STEP
			local mid = (pos + nextPos) / 2
			-- overlap so pieces meet on the outside of turns
			local overlap = 1.5 + width * 0.06
			local look = SURFACE_LOOK[leg.surface] or SURFACE_LOOK.PackedSnow
			local piece = newPart({
				Name = "Piece" .. i,
				Size = Vector3.new(width, THICK, STEP + overlap),
				CFrame = CFrame.fromMatrix(mid - up * THICK / 2, right, up),
				Material = look[1],
				Color = look[2],
			})
			piece:SetAttribute("Surface", leg.surface)
			piece:SetAttribute("Flow", dir)
			-- soft edges: controller gently cancels outward speed near the edge (legs with berms)
			piece:SetAttribute("SoftEdges", leg.berms == true)
			piece.Parent = legFolder
			pieceCount += 1
			if leg.berms then
				for side = -1, 1, 2 do
					-- tilted berm: rises 40 deg outward from the slide edge
					local tilt = CFrame.fromAxisAngle(forward, math.rad(40) * -side)
					local bermUp = (tilt * up).Unit
					local bermRight = forward:Cross(bermUp).Unit
					local edge = mid + right * side * (width / 2)
					local bermCentre = edge + bermRight * side * 3 - bermUp * 1.5
					local berm = newPart({
						Name = "Berm",
						Size = Vector3.new(7, 3, STEP + overlap),
						CFrame = CFrame.fromMatrix(bermCentre, bermRight, bermUp),
						Material = Enum.Material.Snow,
						Color = Color3.fromRGB(225, 236, 248),
					})
					berm:SetAttribute("Surface", "Snow")
					berm:SetAttribute("Flow", dir)
					berm:SetAttribute("Berm", true)
					berm.Parent = legFolder
				end
			end
			-- kicker ramp: a wedge ON the slope, centre lane only
			if leg.kickerAt and s >= leg.kickerAt and s < leg.kickerAt + STEP then
				local kickLen, kickH, kickW = 12, 2.6, 16
				local base = mid + forward * 2
				local wedge = Instance.new("WedgePart")
				wedge.Name = "Kicker"
				wedge.Anchored = true
				wedge.Size = Vector3.new(kickW, kickH, kickLen)
				-- WedgePart slopes up toward -Z; face it so it rises along forward
				wedge.CFrame = CFrame.fromMatrix(base + up * kickH / 2, -right, up)
				wedge.Material = Enum.Material.Snow
				wedge.Color = Color3.fromRGB(255, 200, 120)
				wedge:SetAttribute("Surface", "PackedSnow")
				wedge:SetAttribute("Flow", dir)
				wedge.Parent = legFolder
				-- arrows painted before the kicker
				for a = 1, 3 do
					newPart({ Name = "KickerMark", Size = Vector3.new(6, 0.2, 1.2), CFrame = CFrame.fromMatrix(base - forward * (10 + a * 4) + up * 0.1, right, up), Material = Enum.Material.Neon, Color = Color3.fromRGB(255, 170, 60), CanCollide = false, CanQuery = false }).Parent = deco
				end
			end
			for _, spec in leg.obstacles or {} do
				if s >= spec.at and s < spec.at + STEP then
					Builder.makeObstacle(spec, obstacles, mid, right, up, width, (#nodes - 1) * STEP + STEP / 2)
				end
			end
			-- snow piles (soft, pass-through) in a slalom + two solid snowbanks + boost pad
			if leg.piles then
				local pileSlots = { [24] = -10, [48] = 9, [72] = -6, [96] = 12, [120] = -12 }
				local x = pileSlots[s]
				if x then
					local pile = newPart({ Name = "SnowPile", Shape = Enum.PartType.Ball, Size = Vector3.new(9, 9, 9), CFrame = CFrame.new(mid + right * x + up * 1.2), Material = Enum.Material.Snow, Color = Color3.fromRGB(250, 252, 255), CanCollide = false, CanQuery = false, CanTouch = false })
					CollectionService:AddTag(pile, "SnowPile")
					pile:SetAttribute("Slow", 0.3)
					pile.Parent = legFolder
				end
				if s == 60 or s == 108 then
					local bank2 = newPart({ Name = "Snowbank", Shape = Enum.PartType.Ball, Size = Vector3.new(11, 11, 11), CFrame = CFrame.new(mid + right * (if s == 60 then 9 else -10) + up * 1), Material = Enum.Material.Snow, Color = Color3.fromRGB(220, 232, 248) })
					bank2.Parent = legFolder
				end
				if s == 138 then
					local pad = newPart({ Name = "BoostPad", Size = Vector3.new(10, 0.3, 8), CFrame = CFrame.fromMatrix(mid + up * 0.15, right, up), Material = Enum.Material.Neon, Color = Color3.fromRGB(255, 160, 60), CanCollide = false, CanQuery = false })
					CollectionService:AddTag(pad, "BoostPad")
					pad:SetAttribute("Boost", 18)
					pad:SetAttribute("Duration", 1.4)
					pad.Parent = legFolder
				end
			end
			pos = nextPos
			table.insert(nodes, { pos = pos, up = up, w = width, seg = legIndex })
			minY = math.min(minY, pos.Y)
			minX = math.min(minX, pos.X - width)
			maxX = math.max(maxX, pos.X + width)
			minZ = math.min(minZ, pos.Z - width)
			maxZ = math.max(maxZ, pos.Z + width)
		end
		local fEnd = frameFor(yaw, pitch, bank)
		legFolder:SetAttribute("ExitCFrame", CFrame.lookAt(pos, pos + fEnd))
		table.insert(segments, { name = leg.name, kind = leg.kind or "Slope" })
	end

	-- Recovery points (one at every leg start, facing down the course)
	for _, info in legStarts do
		-- tall (70) so it registers even when you fly over it; relocation uses its bottom area
		local p = info.pos + Vector3.new(0, 30, 0)
		local rp = zone(zones, "Recovery_" .. info.index, "RecoveryPoint", CFrame.lookAt(p, p + info.dir), Vector3.new(info.width + 10, 70, 10), { Order = info.index, Region = info.name })
		rp:SetAttribute("SpawnOffset", Vector3.new(0, -27, 0))
	end

	-- Finish platform, arch and zone at the end of the spline
	local _, _, _, endDir = frameFor(yaw, 0, 0)
	local finishCentre = pos + endDir * 30
	local finishPlatform = newPart({ Name = "FinishPlatform", Size = Vector3.new(80, THICK, 64), CFrame = CFrame.lookAt(finishCentre - Vector3.new(0, THICK / 2, 0), finishCentre - Vector3.new(0, THICK / 2, 0) + endDir), Material = Enum.Material.Snow, Color = Color3.fromRGB(245, 250, 255) })
	finishPlatform:SetAttribute("Surface", "Snow")
	finishPlatform.Parent = course
	local archCF = CFrame.lookAt(pos, pos + endDir)
	local archRight = archCF.RightVector
	for side = -1, 1, 2 do
		newPart({ Name = "FinishPost", Size = Vector3.new(3, 18, 3), CFrame = archCF + archRight * side * 24 + Vector3.new(0, 9, 0), Material = Enum.Material.SmoothPlastic, Color = Color3.fromRGB(150, 255, 90) }).Parent = deco
	end
	newPart({ Name = "FinishBanner", Size = Vector3.new(51, 4, 1.5), CFrame = archCF + Vector3.new(0, 18, 0), Material = Enum.Material.SmoothPlastic, Color = Color3.fromRGB(18, 32, 68) }).Parent = deco
	local check = newPart({ Name = "FinishLine", Size = Vector3.new(46, 0.3, 3), CFrame = archCF + Vector3.new(0, 0.2, 0), Material = Enum.Material.Neon, Color = Color3.fromRGB(150, 255, 90), CanCollide = false, CanQuery = false })
	check.Parent = deco
	zone(zones, "FinishZone", "FinishZone", archCF + Vector3.new(0, 6, 0), Vector3.new(52, 14, 4))
	minY = math.min(minY, finishCentre.Y)

	-- Out-of-bounds catch and valley floor far below
	local cx, cz = (minX + maxX) / 2, (minZ + maxZ) / 2
	local sx, sz = (maxX - minX) + 400, (maxZ - minZ) + 400
	zone(zones, "OutOfBounds", "OutOfBounds", CFrame.new(cx, minY - 45, cz), Vector3.new(sx, 20, sz))
	newPart({ Name = "ValleyFloor", Size = Vector3.new(math.min(sx, 2048), 4, math.min(sz, 2048)), CFrame = CFrame.new(cx, minY - 60, cz), Material = Enum.Material.Snow, Color = Color3.fromRGB(230, 240, 250) }).Parent = deco

	course.Parent = world
	for k = 1, 4 do
		table.insert(nodes, { pos = pos + endDir * (5 * k), up = Vector3.yAxis, w = 60, seg = #LEGS })
	end
	Builder.writeCourseData("TestCourse", "Test Slope", nodes, segments)
	return {
		pieces = pieceCount,
		drop = START_Y - pos.Y,
		finish = tostring(finishCentre),
		minY = minY,
		legs = #legStarts,
	}
end

-- Obstacles (M3): Models tagged AR_Obstacle, animated client-side from synced time by ObstacleClient.
-- Hazard parts never collide/query/touch; hits are detected by math overlap (ObstacleTypes).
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
				w.Material = Enum.Material.Glacier
				w.Color = Color3.fromRGB(200, 240, 255)
				w:SetAttribute("Follow", true)
				w.Parent = model
			end
		end
		hazardPart({ Name = "Warning", Size = Vector3.new(W + 2, 0.2, 6), CFrame = CFrame.fromMatrix(surf + up * 0.12, right, up), Material = Enum.Material.Neon, Color = Color3.fromRGB(120, 200, 255), Transparency = 0.6 }).Parent = model
	elseif spec.kind == "Slider" then
		local amp = spec.Amplitude or (width / 2 - 8)
		base = CFrame.fromMatrix(surf + up * 2.5, right, up)
		mover = hazardPart({ Name = "Mover", Size = Vector3.new(9, 5, 3), CFrame = base, Material = Enum.Material.Ice, Color = Color3.fromRGB(150, 215, 255), Transparency = 0.15 })
		hazardPart({ Name = "Track", Size = Vector3.new(amp * 2 + 9, 0.15, 3.6), CFrame = CFrame.fromMatrix(surf + up * 0.1, right, up), Material = Enum.Material.Neon, Color = Color3.fromRGB(60, 220, 255), Transparency = 0.55 }).Parent = model
	elseif spec.kind == "Pendulum" then
		local pivot = spec.Pivot or 18
		base = CFrame.fromMatrix(surf + up * 3.5, right, up)
		mover = hazardPart({ Name = "Mover", Shape = Enum.PartType.Ball, Size = Vector3.new(6.5, 6.5, 6.5), CFrame = base, Material = Enum.Material.Glacier, Color = ICE })
		local rope = hazardPart({ Name = "Rope", Size = Vector3.new(0.6, pivot - 3, 0.6), CFrame = base * CFrame.new(0, 3 + (pivot - 3) / 2, 0), Material = Enum.Material.SmoothPlastic, Color = Color3.fromRGB(18, 32, 68) })
		rope:SetAttribute("Follow", true)
		rope.Parent = model
		local top = 3.5 + pivot
		for side = -1, 1, 2 do
			hazardPart({ Name = "Post", Size = Vector3.new(1.6, top + 1, 1.6), CFrame = CFrame.fromMatrix(mid + right * side * (width / 2 + 2) + up * (top + 1) / 2, right, up), Material = Enum.Material.SmoothPlastic, Color = Color3.fromRGB(255, 120, 200) }).Parent = model
		end
		hazardPart({ Name = "Beam", Size = Vector3.new(width + 6, 1.6, 1.6), CFrame = CFrame.fromMatrix(mid + up * top, right, up), Material = Enum.Material.SmoothPlastic, Color = Color3.fromRGB(18, 32, 68) }).Parent = model
	elseif spec.kind == "Spinner" then
		base = CFrame.fromMatrix(surf + up * 1.6, right, up)
		mover = hazardPart({ Name = "Mover", Size = Vector3.new(22, 2, 2.4), CFrame = base, Material = Enum.Material.Ice, Color = Color3.fromRGB(120, 200, 255) })
		hazardPart({ Name = "Hub", Shape = Enum.PartType.Cylinder, Size = Vector3.new(4, 4, 4), CFrame = base * CFrame.Angles(0, 0, math.pi / 2), Material = Enum.Material.SmoothPlastic, Color = Color3.fromRGB(255, 120, 200) }).Parent = model
	else -- Roller
		base = CFrame.new(surf + up * 4)
		mover = hazardPart({ Name = "Mover", Shape = Enum.PartType.Ball, Size = Vector3.new(8, 8, 8), CFrame = base, Material = Enum.Material.Snow, Color = Color3.fromRGB(250, 252, 255) })
		model:SetAttribute("From", routeDist)
		model:SetAttribute("To", routeDist + (spec.length or 120))
		model:SetAttribute("Lateral", spec.lateral or 0)
		model:SetAttribute("Radius", 4)
	end
	mover.Parent = model
	model.PrimaryPart = mover
	model:SetAttribute("BaseCFrame", base)
	model:SetAttribute("RouteDist", routeDist)
	CollectionService:AddTag(model, "AR_Obstacle")
	model.Parent = folder
end

-- Writes ReplicatedStorage.AvalancheRush.Courses.<id> (edit-time only: sets Source)
function Builder.writeCourseData(id: string, displayName: string, nodes, segments)
	local root = game:GetService("ReplicatedStorage").AvalancheRush
	local folder = root:FindFirstChild("Courses") or Instance.new("Folder")
	folder.Name = "Courses"
	folder.Parent = root
	local mod = folder:FindFirstChild(id) or Instance.new("ModuleScript")
	mod.Name = id
	local lines = { "-- GENERATED by TestCourseBuilder. Do not edit by hand; rebuild the course instead.", "return {" }
	table.insert(lines, string.format("\tid = %q, name = %q, finishOffset = 20,", id, displayName))
	table.insert(lines, "\tsegments = {")
	for _, s in segments do
		table.insert(lines, string.format("\t\t{ name = %q, kind = %q },", s.name, s.kind))
	end
	table.insert(lines, "\t},")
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
