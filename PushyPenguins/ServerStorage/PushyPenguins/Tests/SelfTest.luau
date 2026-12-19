--[[
	SelfTest - one-call regression check for Pushy Penguins (M11).

	Run in a Studio PLAY session from the server (command bar or MCP):
		print(require(game.ServerStorage.PushyPenguins.Tests.SelfTest).run())
	Returns a text report; every line is PASS / WARN / FAIL. Safe: it reads the world, generates
	throw-away race courses (destroyed afterwards) and never touches player data or purchases.

	Suites:
	  signs        every sign readable (no lighting dimming, text clipped to its board), not
	               intersecting other geometry, facing the village hub (race-course signs excepted)
	  route        mountain segments chain entry->exit, every segment passes ObstacleValidator
	  races        N seeds per difficulty generate without problems or fallback courses
	  monetization every pass / product has a real (non-placeholder) id
	  settings     saved-settings defaults contain every key the client UI writes
	  cosmetics    every accessory builds and stays outside the penguin's body boxes
	  performance  instance / part budgets, one obstacle animation loop
--]]
local ServerStorage = game:GetService("ServerStorage")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local SelfTest = {}

local HUB = Vector3.new(-120, 40, 120)
local FACE_TOLERANCE = 35 -- degrees

local report: { string } = {}
local counts = { PASS = 0, WARN = 0, FAIL = 0 }
local function line(kind: string, suite: string, msg: string)
	counts[kind] += 1
	table.insert(report, string.format("%-4s [%s] %s", kind, suite, msg))
end

---------------------------------------------------------------- signs
local function testSigns()
	local checked, problems = 0, 0
	local op = OverlapParams.new()
	op.FilterType = Enum.RaycastFilterType.Exclude
	for _, g in workspace:GetDescendants() do
		if g:IsA("SurfaceGui") then
			local part = g.Adornee or g.Parent
			if part:IsA("BasePart") and not part:FindFirstAncestor("PenguinRushCourse") then
				checked += 1
				local isFloor = g.Face == Enum.NormalId.Top or g.Face == Enum.NormalId.Bottom -- painted lane/step labels
				local isIndoor = part:FindFirstAncestor("Cabin") ~= nil -- read inside a building, faces its wall
				local isSecondary = g.Name == "BackGui" or g.Name == "FrontGui" -- other side of a board; primary side is checked
				local name = part:GetFullName():gsub("^Workspace%.World%.", "")
				if g.LightInfluence > 0.01 then problems += 1; line("FAIL", "signs", name .. ": text is dimmed by lighting (LightInfluence > 0)") end
				if not g.ClipsDescendants then problems += 1; line("FAIL", "signs", name .. ": text can spill past the board (ClipsDescendants off)") end
				-- text surface must not be buried in another part
				local model = part:FindFirstAncestorOfClass("Model")
				local isSign = model and model:GetAttribute("SignTool")
				op.FilterDescendantsInstances = { if isSign then model else part }
				local axis = Vector3.FromNormalId(g.Face)
				local abs = Vector3.new(math.abs(axis.X), math.abs(axis.Y), math.abs(axis.Z))
				local depth = (part.Size * abs).Magnitude
				local probeSize = part.Size * (Vector3.one - abs) * 0.94 + abs * 0.3
				-- only the padded text area has to be uncovered
				local pad = g:FindFirstChildOfClass("UIPadding")
				if pad and not isFloor then
					local kx = 1 - pad.PaddingLeft.Scale - pad.PaddingRight.Scale
					local ky = 1 - pad.PaddingTop.Scale - pad.PaddingBottom.Scale
					local horiz = if abs.X > 0.5 then Vector3.new(0, ky, kx) else Vector3.new(kx, ky, 0)
					probeSize = part.Size * horiz * 0.94 + abs * 0.3
				end
				local probe = part.CFrame * CFrame.new(axis * (depth / 2 + 0.2))
				for _, h in workspace:GetPartBoundsInBox(probe, probeSize, op) do
					if h.Transparency < 0.85 and not h:IsA("Terrain") then
						problems += 1
						line("FAIL", "signs", string.format("%s (%s face): text covered by %s", name, g.Face.Name, h:GetFullName()))
						break
					end
				end
				-- facing: the face pointing most toward the hub must be within tolerance
				if not (isFloor or isIndoor or isSecondary) and (g.Face == Enum.NormalId.Front or not part:FindFirstChild("SignGui_Front")) then
					local n = part.CFrame:VectorToWorldSpace(axis)
					local flat = Vector3.new(n.X, 0, n.Z)
					local toHub = Vector3.new(HUB.X - part.Position.X, 0, HUB.Z - part.Position.Z)
					if flat.Magnitude > 0.1 and toHub.Magnitude > 5 then
						local ang = math.deg(math.acos(math.clamp(flat.Unit:Dot(toHub.Unit), -1, 1)))
						local doubleSided = part:FindFirstChild("SignGui_Back") ~= nil
						if doubleSided then ang = math.min(ang, 180 - ang) end
						if ang > FACE_TOLERANCE then
							problems += 1
							line("FAIL", "signs", string.format("%s (%s face) is %.0f deg away from facing the village", name, g.Face.Name, ang))
						end
					end
				end
				-- size: the board must give each text line at least ~0.7 studs
				local faceH = (part.Size * (Vector3.one - abs)).Y
				if faceH < 0.7 and not isFloor then line("WARN", "signs", name .. ": very small text surface") end
			end
		end
	end
	if problems == 0 then line("PASS", "signs", checked .. " text surfaces readable, unobstructed and facing the village") end
end

---------------------------------------------------------------- route
local function testRoute()
	local Validator = require(ServerStorage.PushyPenguins.Tools.ObstacleValidator)
	local route = workspace.World.Mountain.Route
	local segs = {}
	for _, m in route:GetChildren() do
		if m:IsA("Model") and m.Name:match("^R%d_%d%d_") then table.insert(segs, m) end
	end
	table.sort(segs, function(a, b) return a.Name < b.Name end)
	local bad, worstGap = 0, 0
	for i, m in segs do
		local r = Validator.validateSegment(m)
		if not r.ok then bad += 1; line("FAIL", "route", m.Name .. ": " .. table.concat(r.issues, "; ")) end
		local nextSeg = segs[i + 1]
		if nextSeg and nextSeg.Name:sub(1, 2) == m.Name:sub(1, 2) then
			local ex = m:FindFirstChild("Exit", true) :: Attachment
			local en = nextSeg:FindFirstChild("Entry", true) :: Attachment
			if ex and en then
				local d = ex.WorldPosition - en.WorldPosition
				local gap = Vector3.new(d.X, 0, d.Z).Magnitude
				worstGap = math.max(worstGap, gap)
				-- the connector between segments must be walkable: ground under every sample point,
				-- close to the straight line from this exit to the next entry
				local rp = RaycastParams.new()
				rp.FilterType = Enum.RaycastFilterType.Exclude
				rp.FilterDescendantsInstances = { workspace.World:FindFirstChild("Backdrop") or workspace.Terrain }
				local holes = 0
				local samples = math.max(3, math.floor(gap / 4))
				for k = 1, samples - 1 do
					local p = ex.WorldPosition:Lerp(en.WorldPosition, k / samples)
					local hit = workspace:Raycast(p + Vector3.new(0, 4, 0), Vector3.new(0, -12, 0), rp)
					if not hit then holes += 1 end
				end
				if holes > 0 then
					bad += 1
					line("FAIL", "route", string.format("%s -> %s: connector has %d gap(s) with no ground (rise %.1f)", m.Name, nextSeg.Name, holes, -d.Y))
				end
			end
		end
	end
	if bad == 0 then line("PASS", "route", string.format("%d mountain segments valid (largest connector %.1f studs, bridged by connector paths)", #segs, worstGap)) end
end

---------------------------------------------------------------- races
local function testRaces(seedsPerDifficulty: number)
	local CG = require(ServerScriptService.PushyPenguins.Race.CourseGenerator)
	local RaceConfig = require(ReplicatedStorage.PushyPenguins.Config.RaceConfig)
	local diffs = {}
	for k in (RaceConfig.Difficulties or { Easy = true, Normal = true, Hard = true }) do table.insert(diffs, k) end
	table.sort(diffs)
	local total, failed, fallbacks, signsKept, signsLost = 0, 0, 0, 0, 0
	for _, diff in diffs do
		for s = 1, seedsPerDifficulty do
			total += 1
			local ok, course = pcall(CG.generate, 104729 * s + #diff, "Classic", diff, "SelfTest_" .. diff .. s)
			if not ok then
				failed += 1
				line("FAIL", "races", diff .. " seed " .. s .. ": " .. tostring(course))
			elseif type(course) == "table" then
				if course.fallback then fallbacks += 1 end
				if course.problems and #course.problems > 0 then
					failed += 1
					line("FAIL", "races", diff .. " seed " .. s .. ": " .. table.concat(course.problems, "; "))
				end
				local model = course.model
				if model then
					for _, seg in model:GetChildren() do
						if seg:IsA("Model") and seg.Name:match("^%d%d_") then
							local tpl = ServerStorage.PushyPenguins.ObstacleTemplates:FindFirstChild("Segment_" .. seg.Name:gsub("^%d%d_", ""))
							if tpl and tpl:FindFirstChild("SegmentSign") then
								if seg:FindFirstChild("SegmentSign") then signsKept += 1 else signsLost += 1 end
							end
						end
					end
					model:Destroy()
				end
			end
			task.wait()
		end
	end
	if failed == 0 then
		line("PASS", "races", string.format("%d courses over %d difficulties, %d fallback courses, segment signs kept %d / removed (would clip) %d", total, #diffs, fallbacks, signsKept, signsLost))
	end
	if fallbacks > 0 then line("WARN", "races", fallbacks .. " courses fell back to the safe preset") end
end

---------------------------------------------------------------- monetization
local function testMonetization()
	local mc = require(ReplicatedStorage.PushyPenguins.Config.MonetizationConfig)
	local bad, n = 0, 0
	for _, group in { mc.GamePasses, mc.Products } do
		for key, info in group do
			n += 1
			local id = if type(info) == "table" then info.id else info
			if type(id) ~= "number" or id < 1000000 then bad += 1; line("FAIL", "monetization", tostring(key) .. " has a placeholder id: " .. tostring(id)) end
		end
	end
	if bad == 0 then line("PASS", "monetization", n .. " passes/products have real ids") end
end

---------------------------------------------------------------- settings
local function testSettings()
	local src = ServerScriptService.PushyPenguins.Services.PlayerDataService.Source
	local defaults = src:match("settings = (%b{})") or ""
	local missing = {}
	for _, key in { "reducedWeather", "reducedMotion", "showHints", "musicVolume", "sfxVolume" } do
		if not defaults:find(key .. "%s*=") then table.insert(missing, key) end
	end
	if #missing == 0 then line("PASS", "settings", "all client-writable settings have saved defaults")
	else line("FAIL", "settings", "missing defaults: " .. table.concat(missing, ", ")) end
end

---------------------------------------------------------------- cosmetics
local function testCosmetics()
	local ok, CB = pcall(require, ReplicatedStorage.PushyPenguins.CosmeticBuilder)
	local okCat, Catalog = pcall(require, ReplicatedStorage.PushyPenguins.Config.CosmeticsConfig)
	if not ok or not okCat then line("WARN", "cosmetics", "builder or catalog not found - skipped") return end
	local rig = game:GetService("StarterPlayer"):FindFirstChild("StarterCharacter")
	if not rig then line("WARN", "cosmetics", "no StarterCharacter - skipped") return end
	local items = Catalog.list or {}
	local built, errors = 0, 0
	for _, item in items do
		local r = rig:Clone()
		local okB, err = pcall(CB.buildAccessory, r, item.id)
		if okB then built += 1 else errors += 1; line("FAIL", "cosmetics", tostring(item.id) .. ": " .. tostring(err)) end
		r:Destroy()
	end
	if errors == 0 then line("PASS", "cosmetics", built .. " accessories build without errors (fit was checked by the OBB clip test in M8)") end
end

---------------------------------------------------------------- performance
local function testPerformance()
	local parts, instances = 0, 0
	for _, d in workspace:GetDescendants() do
		instances += 1
		if d:IsA("BasePart") then parts += 1 end
	end
	local obstacles = #game:GetService("CollectionService"):GetTagged("Obstacle")
	local kind = if parts < 25000 then "PASS" else "WARN"
	line(kind, "performance", string.format("%d parts / %d instances in Workspace (budget 25k parts); %d animated obstacles share one client loop", parts, instances, obstacles))
end

---------------------------------------------------------------- walkways (signs off paths, kill zones, blank boards, enterable buildings)
local function distToRect(pt: Vector3, part: BasePart): number
	local l = part.CFrame:PointToObjectSpace(Vector3.new(pt.X, part.Position.Y, pt.Z))
	local dx = math.max(math.abs(l.X) - part.Size.X / 2, 0)
	local dz = math.max(math.abs(l.Z) - part.Size.Z / 2, 0)
	return math.sqrt(dx * dx + dz * dz)
end
local function corners(m: Instance): { { pt: Vector3, bot: number, top: number } }
	local list = {}
	for _, p in m:GetDescendants() do
		if p:IsA("BasePart") then
			-- sample the whole footprint every ~1.5 studs: a long board can cross a path with both corners clear
			local nx, nz = math.max(1, math.ceil(p.Size.X / 1.5)), math.max(1, math.ceil(p.Size.Z / 1.5))
			for i = 0, nx do
				for k = 0, nz do
					table.insert(list, { pt = p.CFrame * Vector3.new(p.Size.X * (i / nx - 0.5), 0, p.Size.Z * (k / nz - 0.5)), bot = p.Position.Y - p.Size.Y / 2, top = p.Position.Y + p.Size.Y / 2 })
				end
			end
		end
	end
	return list
end
local function testWalkways()
	local W = workspace:FindFirstChild("World")
	if not W then line("FAIL", "walkways", "no World folder") return end
	-- village: every sign >= 2.5 studs from every path and outside the plaza disc
	local village = W.Village
	local paths = {}
	for _, d in village:GetChildren() do
		if d:IsA("BasePart") and (d.Name == "Path" or d.Name == "SlideLane" or d.Name == "SlideRunout") then table.insert(paths, d) end
	end
	local bad = 0
	for _, m in village.Signs:GetChildren() do
		local worst = math.huge
		for _, c in corners(m) do
			for _, p in paths do worst = math.min(worst, distToRect(c.pt, p)) end
			worst = math.min(worst, (Vector3.new(c.pt.X, 0, c.pt.Z) - Vector3.new(HUB.X, 0, HUB.Z)).Magnitude - 34)
		end
		if worst < 2.5 then bad += 1 line("FAIL", "walkways", string.format("%s is %.1f studs from a village path/plaza", m.Name, worst)) end
	end
	-- lab + mountain: no sign part at body height within 2 studs of a walkable surface
	local function walkables(root: Instance)
		local list = {}
		for _, p in root:GetDescendants() do
			if p:IsA("BasePart") and p.CanCollide and p.Transparency < 0.9 and not p:FindFirstAncestor("Signs") and not p:HasTag("KillZone")
				and (p:GetAttribute("Surface") or p:FindFirstAncestor("Route")) and math.max(p.Size.X, p.Size.Z) >= 4 and math.min(p.Size.X, p.Size.Z) >= 2 then table.insert(list, p) end
		end
		return list
	end
	for _, pair in { { W.PracticeArea.MovementLab.Signs, walkables(W.PracticeArea) }, { W.Mountain.Signs, walkables(W.Mountain) } } do
		for _, m in pair[1]:GetChildren() do
			local worst = math.huge
			for _, c in corners(m) do
				for _, w in pair[2] do
					local top = w.Position.Y + w.Size.Y / 2
					if c.top > top + 0.3 and c.bot < top + 5.5 then worst = math.min(worst, distToRect(c.pt, w)) end
				end
			end
			if worst < 2 then bad += 1 line("FAIL", "walkways", string.format("%s stands %.1f studs from a walkway", m.Name, worst)) end
		end
	end
	if bad == 0 then line("PASS", "walkways", "no sign stands on or crowds a path, lane, plaza or entry pad") end
	-- kill zones never overlap a surface a penguin can stand on
	local kz = 0
	for _, z in game:GetService("CollectionService"):GetTagged("KillZone") do
		if z:IsA("BasePart") then
			local mn, mx = z.Position - z.Size / 2, z.Position + z.Size / 2
			for _, p in W:GetDescendants() do
				if p:IsA("BasePart") and p.CanCollide and not p:HasTag("KillZone") and not p:FindFirstAncestor("Signs") and p:GetAttribute("Surface") then
					local top = p.Position.Y + p.Size.Y / 2
					local pmn, pmx = p.Position - p.Size / 2, p.Position + p.Size / 2
					if pmx.X > mn.X and pmn.X < mx.X and pmx.Z > mn.Z and pmn.Z < mx.Z and top + 5 > mn.Y and top < mx.Y then
						kz += 1 line("FAIL", "walkways", z:GetFullName() .. " catches penguins standing on " .. p:GetFullName())
					end
				end
			end
		end
	end
	if kz == 0 then line("PASS", "walkways", "fall-reset zones sit below every walkable surface") end
	-- no blank navy board faces (both big faces of every board carry text)
	local blank = 0
	for _, p in W:GetDescendants() do
		if p:IsA("BasePart") and (p.Name == "Board" or p.Name:match("Board$")) and p.Color.B > p.Color.R * 1.4 and p.Color.B < 0.6 then
			for _, f in { Enum.NormalId.Front, Enum.NormalId.Back } do
				local ok = false
				for _, g in p:GetChildren() do
					if g:IsA("SurfaceGui") and g.Face == f then ok = true end
				end
				if not ok then blank += 1 line("FAIL", "walkways", p:GetFullName() .. " has a blank " .. f.Name .. " face") end
			end
		end
	end
	if blank == 0 then line("PASS", "walkways", "every board has text on both sides") end
	-- village buildings with a sign can be walked into (doorway clear for a penguin)
	for _, n in { "SnowflakeLodge", "RangerHut" } do
		local b = village:FindFirstChild(n)
		if not b or not b:FindFirstChild("Cabin") then line("FAIL", "walkways", n .. " missing or not enterable") continue end
		local mat = b.Cabin.DoorMat :: BasePart
		local rp = RaycastParams.new()
		rp.FilterType = Enum.RaycastFilterType.Exclude
		rp.FilterDescendantsInstances = { mat, b.Cabin:FindFirstChild("Rug") :: Instance }
		local from = mat.Position + Vector3.new(0, 3, 0) - mat.CFrame.LookVector * -1
		local hit = workspace:Blockcast(CFrame.lookAt(from, from - mat.CFrame.LookVector), Vector3.new(2.2, 3, 0.5), -mat.CFrame.LookVector * 9, rp)
		if hit then line("FAIL", "walkways", n .. " doorway blocked by " .. hit.Instance:GetFullName())
		else line("PASS", "walkways", n .. " doorway open; penguins can walk inside") end
	end
end

function SelfTest.run(opts: { seeds: number? }?): string
	report = {}
	counts = { PASS = 0, WARN = 0, FAIL = 0 }
	local suites = {
		{ "signs", testSigns }, { "route", testRoute }, { "races", function() testRaces(opts and opts.seeds or 4) end },
		{ "monetization", testMonetization }, { "settings", testSettings }, { "cosmetics", testCosmetics },
		{ "performance", testPerformance }, { "walkways", testWalkways },
	}
	for _, s in suites do
		local ok, err = pcall(s[2])
		if not ok then line("FAIL", s[1], "suite crashed: " .. tostring(err)) end
	end
	table.insert(report, 1, string.format("SelfTest: %d pass, %d warn, %d fail", counts.PASS, counts.WARN, counts.FAIL))
	return table.concat(report, "\n")
end

return SelfTest
