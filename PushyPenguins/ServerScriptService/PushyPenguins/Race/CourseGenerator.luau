--!strict
--[[
	CourseGenerator (server) - seeded, rule-based Penguin Rush courses from validated segments.

	generate(seed, modeKey, difficultyKey, raceId) builds one course in the sky and returns info.
	Same seed + mode + difficulty => the same course (reproducible for debugging). The course is
	built ONCE on the server and replicated, so every racer gets the identical layout.

	Steps: seed -> mode/difficulty -> start box -> pick compatible segments (weighted, no repeats
	in a row, max consecutive hardest-tier segments) -> join with turn pads (connectors align by
	construction) -> overlap check (AABB vs all earlier pieces, retry other turns) -> per-segment
	reachability check (ObstacleValidator) -> checkpoints every 2 segments -> finish -> whole
	course check -> FALLBACK fixed beginner course if anything failed.
--]]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

local RaceConfig = require(ReplicatedStorage.PushyPenguins.Config.RaceConfig)
local ObstacleDefinitions = require(ReplicatedStorage.PushyPenguins.Config.ObstacleDefinitions)
local ObstacleValidator = require(ServerStorage.PushyPenguins.Tools.ObstacleValidator)

local SNOW = Color3.fromRGB(236, 244, 252)
local ICE = Color3.fromRGB(165, 215, 250)
local FALLBACK = { "SnowySteppingStones", "BalanceBeams", "TimedGates", "MovingIcePlatforms", "SnowySteppingStones", "RotatingIceDisks" }

local CourseGenerator = {}

local function part(parent, name, size, cf, color, material, props)
	local p = Instance.new("Part")
	p.Name = name; p.Size = size; p.CFrame = cf; p.Anchored = true
	p.Color = color; p.Material = material
	p.TopSurface = Enum.SurfaceType.Smooth; p.BottomSurface = Enum.SurfaceType.Smooth
	if props then for k, v in props do if k == "Surface" then p:SetAttribute("Surface", v) else (p :: any)[k] = v end end end
	p.Parent = parent
	return p
end

local function solidAABB(model: Instance): (Vector3, Vector3)
	local mn, mx = Vector3.one * math.huge, -Vector3.one * math.huge
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") and d.CanCollide and d.Transparency < 1 then
			local cf, half = d.CFrame, d.Size / 2
			local r = cf.Rotation
			local ex = Vector3.new(
				math.abs(r.XVector.X) * half.X + math.abs(r.YVector.X) * half.Y + math.abs(r.ZVector.X) * half.Z,
				math.abs(r.XVector.Y) * half.X + math.abs(r.YVector.Y) * half.Y + math.abs(r.ZVector.Y) * half.Z,
				math.abs(r.XVector.Z) * half.X + math.abs(r.YVector.Z) * half.Y + math.abs(r.ZVector.Z) * half.Z)
			mn = mn:Min(cf.Position - ex)
			mx = mx:Max(cf.Position + ex)
		end
	end
	return mn, mx
end

-- Segment signs turn to face the village hub, but stay within 45 degrees of the segment's heading so
-- racers can always read them. If a sign would clip into course geometry it tries the pad's other
-- side, then no turn; if every spot clips it is removed (a clipped sign is worse than none).
local HUB_POS = Vector3.new(-120, 40, 120)
local MAX_SIGN_TURN = math.rad(45)
local function signClear(sign: Model): boolean
	local op = OverlapParams.new()
	op.FilterType = Enum.RaycastFilterType.Exclude
	op.FilterDescendantsInstances = { sign }
	for _, p in sign:GetChildren() do
		if p:IsA("BasePart") then
			local size, cf = p.Size + Vector3.new(0.2, 0, 0.8), p.CFrame
			if p.Name == "Post" then size = Vector3.new(p.Size.X + 0.2, 6, p.Size.Z + 0.2); cf = cf * CFrame.new(0, p.Size.Y / 2 - 3, 0) end
			for _, h in workspace:GetPartBoundsInBox(cf, size, op) do
				if h.Transparency < 0.85 then return false end
			end
		end
	end
	return true
end
local function fitSegmentSign(seg: Model)
	local sign = seg:FindFirstChild("SegmentSign") :: Model?
	if not sign then return end
	local pad = seg:FindFirstChild("EntryPad") :: BasePart?
	local start = sign:GetPivot()
	local heading = Vector3.new(start.LookVector.X, 0, start.LookVector.Z).Unit
	local toHub = Vector3.new(HUB_POS.X - start.X, 0, HUB_POS.Z - start.Z).Unit
	local ang = math.atan2(heading:Cross(toHub).Y, heading:Dot(toHub))
	ang = math.clamp(ang, -MAX_SIGN_TURN, MAX_SIGN_TURN)
	local spots = { start.Position }
	if pad then
		local rel = pad.CFrame:PointToObjectSpace(start.Position)
		table.insert(spots, pad.CFrame:PointToWorldSpace(Vector3.new(-rel.X, rel.Y, rel.Z)))
	end
	for _, turn in { ang, 0 } do
		for _, pos in spots do
			sign:PivotTo(CFrame.new(pos) * CFrame.lookAt(Vector3.zero, heading).Rotation * CFrame.Angles(0, turn, 0))
			if signClear(sign) then return end
		end
	end
	sign:Destroy()
end

local function overlaps(a, b, margin)
	return a[1].X < b[2].X - margin and a[2].X > b[1].X + margin and a[1].Y < b[2].Y - margin and a[2].Y > b[1].Y + margin
		and a[1].Z < b[2].Z - margin and a[2].Z > b[1].Z + margin
end

local function flatLook(cf: CFrame): CFrame
	local l = cf.LookVector
	local f = Vector3.new(l.X, 0, l.Z).Unit
	return CFrame.lookAt(cf.Position, cf.Position + f)
end

local function weightedPick(rng: Random, items: { { name: string, w: number } }): string?
	local total = 0
	for _, it in items do total += it.w end
	if total <= 0 then return nil end
	local r = rng:NextNumber(0, total)
	for _, it in items do
		r -= it.w
		if r <= 0 then return it.name end
	end
	return items[#items].name
end

function CourseGenerator.generate(seed: number, modeKey: string, difficultyKey: string, raceId: string, forceFallback: boolean?)
	local rng = Random.new(seed)
	local diff = RaceConfig.Difficulties[difficultyKey]
	local slide = modeKey == "Slide"
	local templates = ServerStorage.PushyPenguins.ObstacleTemplates
	local model = Instance.new("Model")
	model.Name = "RaceCourse_" .. raceId
	local pieces: { { Vector3 } } = {}
	local checkpointCount = 0
	local problems: { string } = {}
	local function checkpoint(cf: CFrame)
		checkpointCount += 1
		local pad = part(model, "RaceCheckpoint" .. checkpointCount, Vector3.new(10, 0.6, 8), cf * CFrame.new(0, 0.3, 0), Color3.fromRGB(255, 170, 70), Enum.Material.Neon, { Surface = "PackedSnow" })
		pad:SetAttribute("CheckpointId", raceId .. "_" .. checkpointCount)
		pad:SetAttribute("Course", raceId)
		pad:SetAttribute("Order", checkpointCount)
		pad:SetAttribute("Region", "Penguin Rush")
		pad:SetAttribute("FallMargin", 45)
		CollectionService:AddTag(pad, "Checkpoint")
		return pad
	end

	-- Start box: two rows of six grid spots, glass walls, a barrier that drops at GO
	local origin = CFrame.new(RaceConfig.ORIGIN)
	local startFloor = part(model, "StartGrid", Vector3.new(36, 2, 22), origin * CFrame.new(0, -1, 11), Color3.fromRGB(176, 196, 222), Enum.Material.Snow, { Surface = "PackedSnow" })
	for _, spec in { { Vector3.new(1, 14, 22), Vector3.new(-18.5, 7, 11) }, { Vector3.new(1, 14, 22), Vector3.new(18.5, 7, 11) }, { Vector3.new(38, 14, 1), Vector3.new(0, 7, 22.5) } } do
		part(model, "StartWall", spec[1], origin * CFrame.new(spec[2]), Color3.fromRGB(200, 230, 255), Enum.Material.Glass, { Transparency = 0.6 })
	end
	local barrier = part(model, "StartBarrier", Vector3.new(36, 14, 1), origin * CFrame.new(0, 7, -0.5), Color3.fromRGB(255, 120, 80), Enum.Material.ForceField, { Transparency = 0.3 })
	local spawns = {}
	for row = 0, 1 do
		for col = 0, 5 do
			table.insert(spawns, origin * CFrame.new(-15 + col * 6, 3.5, 5 + row * 7))
		end
	end
	local startCP = checkpoint(origin * CFrame.new(0, 0, 12))
	startCP.Transparency = 1
	startCP.Size = Vector3.new(34, 0.6, 20)
	table.insert(pieces, { solidAABB(startFloor) })
	-- runway
	part(model, "Runway", Vector3.new(16, 2, 12), origin * CFrame.new(0, -1, -6), SNOW, Enum.Material.Snow, { Surface = "PackedSnow" })
	local cursor = origin * CFrame.new(0, 0, -12)

	-- Segment pool
	local pool = {}
	for name, info in ObstacleDefinitions.Segments do
		if info.raceCompatible and diff.allowed[info.difficulty] and templates:FindFirstChild("Segment_" .. name) then
			local w = 1
			if slide then w = RaceConfig.SlidePool[name] or 0 end
			if w > 0 then table.insert(pool, { name = name, w = w, difficulty = info.difficulty, est = info.estimatedTime }) end
		end
	end
	table.sort(pool, function(a, b) return a.name < b.name end) -- deterministic order for the seed

	local chosen = {}
	local estTotal = 0
	local hardRun = 0
	local last = nil
	local turnSign = if rng:NextNumber() < 0.5 then -1 else 1
	local count = if forceFallback then #FALLBACK else diff.segments
	for i = 1, count do
		local name: string?
		if forceFallback then
			name = FALLBACK[i]
		else
			local candidates = {}
			for _, it in pool do
				local isHard = it.difficulty == diff.hardTier
				if it.name ~= last and not (isHard and hardRun >= diff.maxHardInRow) then
					table.insert(candidates, it)
				end
			end
			name = weightedPick(rng, candidates)
		end
		if not name then table.insert(problems, "no candidate at " .. i) break end
		local info = ObstacleDefinitions.Segments[name]
		hardRun = if info.difficulty == diff.hardTier then hardRun + 1 else 0
		last = name

		-- connector: (slide) ice ramp down, then a turn pad
		if slide then
			local a, b = cursor.Position, (cursor * CFrame.new(0, -7, -28)).Position
			part(model, "IceRamp", Vector3.new(16, 1.5, (b - a).Magnitude + 1), CFrame.lookAt((a + b) / 2, b) * CFrame.new(0, -0.75, 0), ICE, Enum.Material.Ice, { Surface = "SlipperyIce" })
			cursor = flatLook(CFrame.lookAt(b, b + cursor.LookVector))
		end
		local placed = false
		for attempt = 1, 4 do
			local turn = math.rad(rng:NextNumber(12, 34)) * turnSign * (if attempt % 2 == 0 then -1 else 1) * (if attempt > 2 then 0.3 else 1)
			local padCenter = cursor * CFrame.new(0, -0.75, -9)
			local heading = (cursor * CFrame.Angles(0, turn, 0)).LookVector
			local startCF = CFrame.lookAt(padCenter.Position + Vector3.new(0, 0.75, 0) + heading * 9, padCenter.Position + Vector3.new(0, 0.75, 0) + heading * 10)
			local template = templates:FindFirstChild("Segment_" .. name) :: Model
			local seg = template:Clone()
			for _, d in seg:GetDescendants() do if d.Name == "IcyWater" then d:Destroy() end end
			seg:PivotTo(startCF)
			local box = { solidAABB(seg) }
			local clash = false
			for k = 1, #pieces - 1 do
				if overlaps(box, pieces[k], 1) then clash = true break end
			end
			if not clash then
				local disk = part(model, "TurnPad", Vector3.new(1.5, 20, 20), padCenter * CFrame.Angles(0, 0, math.pi / 2), if slide then ICE else SNOW, if slide then Enum.Material.Ice else Enum.Material.Snow, { Surface = if slide then "SlipperyIce" else "PackedSnow" })
				disk.Shape = Enum.PartType.Cylinder
				seg.Name = string.format("%02d_%s", i, name)
				seg.Parent = model
				fitSegmentSign(seg)
				local report = ObstacleValidator.validateSegment(seg)
				if not report.ok then table.insert(problems, seg.Name .. ": " .. table.concat(report.issues, "; ")) end
				table.insert(pieces, box)
				local exit = seg:FindFirstChild("Exit", true) :: Attachment
				cursor = flatLook(CFrame.lookAt(exit.WorldPosition, exit.WorldPosition + startCF.LookVector))
				turnSign = -turnSign
				placed = true
				table.insert(chosen, name)
				estTotal += info.estimatedTime
				break
			end
			seg:Destroy()
		end
		if not placed then table.insert(problems, "could not place " .. name .. " without overlap") break end
		if i % 2 == 0 and i < count then
			checkpoint(cursor * CFrame.new(0, 0, 5))
		end
	end

	-- Finish plaza + arch
	local finishCenter = cursor * CFrame.new(0, 0, -12)
	part(model, "FinishPlaza", Vector3.new(30, 2, 24), finishCenter * CFrame.new(0, -1, 0), Color3.fromRGB(176, 196, 222), Enum.Material.Snow, { Surface = "PackedSnow" })
	for _, x in { -13, 13 } do
		part(model, "FinishPost", Vector3.new(2, 14, 2), finishCenter * CFrame.new(x, 7, 6), Color3.fromRGB(240, 240, 240), Enum.Material.SmoothPlastic)
	end
	part(model, "FinishBanner", Vector3.new(28, 3, 1), finishCenter * CFrame.new(0, 13, 6), Color3.fromRGB(30, 30, 30), Enum.Material.SmoothPlastic)
	local line = part(model, "FinishLine", Vector3.new(26, 12, 2), finishCenter * CFrame.new(0, 6, 6), Color3.fromRGB(255, 255, 255), Enum.Material.Neon, { Transparency = 0.85, CanCollide = false })
	CollectionService:AddTag(line, "RaceFinish")
	local stripe = part(model, "FinishStripe", Vector3.new(26, 0.2, 2), finishCenter * CFrame.new(0, 0.1, 6), Color3.fromRGB(20, 20, 20), Enum.Material.SmoothPlastic, { CanCollide = false })
	_ = stripe

	-- Fall catcher far below
	local minY = math.huge
	for _, d in model:GetDescendants() do if d:IsA("BasePart") then minY = math.min(minY, d.Position.Y) end end
	local catcher = part(model, "FallCatcher", Vector3.new(2048, 4, 2048), CFrame.new(RaceConfig.ORIGIN.X, minY - 40, RaceConfig.ORIGIN.Z - 300), Color3.new(1, 1, 1), Enum.Material.SmoothPlastic, { Transparency = 1, CanCollide = false, CanQuery = false })
	CollectionService:AddTag(catcher, "KillZone")

	-- Whole-course checks
	if #chosen < count then table.insert(problems, string.format("only %d/%d segments", #chosen, count)) end
	local ok = #problems == 0
	if not ok and not forceFallback then
		model:Destroy()
		warn("[CourseGenerator] seed", seed, "failed validation -> fallback:", table.concat(problems, " | "))
		local fb = CourseGenerator.generate(seed, "Classic", "Easy", raceId, true)
		fb.fallback = true
		fb.problems = problems
		return fb
	end
	model.Parent = workspace
	return {
		model = model, ok = ok, fallback = forceFallback == true, seed = seed, mode = modeKey, difficulty = difficultyKey,
		segments = chosen, spawns = spawns, barrier = barrier, startCheckpointId = raceId .. "_1", checkpointCount = checkpointCount,
		minTime = estTotal * 0.4, estimatedTime = estTotal, finishLine = line, problems = problems,
	}
end

return CourseGenerator
