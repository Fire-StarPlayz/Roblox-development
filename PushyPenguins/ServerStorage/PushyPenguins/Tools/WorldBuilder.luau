--[[
	WorldBuilder (edit-time tool) - terrain ground, winter lighting and Penguin Village.
	Usage: local W = require(game.ServerStorage.PushyPenguins.Tools.WorldBuilder:Clone())
	       W.buildLighting(); W.buildTerrain(); W.buildVillage()
	Layout (studs): ground top y = 38. Village centre V. Mountain centre M (see Layout).
	Everything built goes to Workspace.World.<Village|...>; rebuilding replaces it.
--]]

local CollectionService = game:GetService("CollectionService")
local Lighting = game:GetService("Lighting")

local W = {}

W.Layout = {
	GROUND_Y = 40, -- terrain surface (4-stud voxel grid)
	VILLAGE = Vector3.new(-120, 40, 120),
	MOUNTAIN = Vector3.new(350, 40, -560),
	MOUNTAIN_GATE = Vector3.new(99, 40, -199),
	RACE_GATE = Vector3.new(70, 40, 170),
	SHOP = Vector3.new(-250, 40, 190),
	POND = Vector3.new(-240, 40, 330),
	SLIDE_HILL = Vector3.new(-20, 40, 330),
	BUMPER_RINK = Vector3.new(60, 40, 300),
	CAMPFIRE = Vector3.new(-170, 40, 40),
	LAB_ENTRY = Vector3.new(-262, 40, 18),
	EXTENT_MIN = Vector3.new(-800, 0, -1400),
	EXTENT_MAX = Vector3.new(1200, 0, 650),
	-- areas left as canyons (practice course and lab slide keep their drops)
	CANYONS = {
		{ min = Vector3.new(-392, 0, -1235), max = Vector3.new(-298, 0, 8) },
		{ min = Vector3.new(-362, 0, -365), max = Vector3.new(-228, 0, -92) },
	},
}
local L = W.Layout

local C = {
	snow = Color3.fromRGB(240, 246, 252), packed = Color3.fromRGB(176, 196, 222), wood = Color3.fromRGB(150, 100, 62),
	darkwood = Color3.fromRGB(96, 64, 42), pine = Color3.fromRGB(46, 110, 86), pine2 = Color3.fromRGB(36, 92, 74),
	navy = Color3.fromRGB(28, 44, 84), orange = Color3.fromRGB(255, 152, 60), ice = Color3.fromRGB(170, 220, 250),
	purple = Color3.fromRGB(150, 120, 230), red = Color3.fromRGB(220, 70, 70), yellow = Color3.fromRGB(255, 210, 80),
	warm = Color3.fromRGB(255, 200, 120),
}
W.Colors = C

---------------------------------------------------------------- generic helpers
function W.part(parent, name, size, cf, color, material, props)
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.CFrame = cf
	p.Anchored = true
	p.Color = color
	p.Material = material or Enum.Material.SmoothPlastic
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	if props then
		for k, v in props do
			if k == "Surface" then p:SetAttribute("Surface", v) else (p :: any)[k] = v end
		end
	end
	p.Parent = parent
	return p
end
local part = W.part

function W.folder(parent, name)
	local f = parent:FindFirstChild(name)
	if f then f:Destroy() end
	f = Instance.new("Model")
	f.Name = name
	f.Parent = parent
	return f
end

-- Ground height at x,z (flat village plateau)
function W.groundCF(x, z, yOffset)
	return CFrame.new(x, L.GROUND_Y + (yOffset or 0), z)
end

function W.sign(parent, text, cf, size, bg, fg)
	local board = part(parent, "Sign", size or Vector3.new(12, 4, 0.6), cf, bg or C.navy, Enum.Material.SmoothPlastic)
	for _, face in { Enum.NormalId.Front, Enum.NormalId.Back } do
		local gui = Instance.new("SurfaceGui")
		gui.Face = face
		gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
		gui.PixelsPerStud = 40
		gui.LightInfluence = 0.2
		gui.MaxDistance = 250
		local label = Instance.new("TextLabel")
		label.Size = UDim2.fromScale(1, 1)
		label.BackgroundTransparency = 1
		label.Text = text
		label.TextScaled = true
		label.RichText = true
		label.Font = Enum.Font.FredokaOne
		label.TextColor3 = fg or Color3.new(1, 1, 1)
		local pad = Instance.new("UIPadding")
		pad.PaddingLeft = UDim.new(0.04, 0); pad.PaddingRight = UDim.new(0.04, 0)
		pad.PaddingTop = UDim.new(0.08, 0); pad.PaddingBottom = UDim.new(0.08, 0)
		pad.Parent = label
		label.Parent = gui
		gui.Parent = board
	end
	return board
end

-- Low-poly pine: crossed triangular prisms (two wedges back to back), stacked tiers
function W.pine(parent, base: Vector3, height: number, rng: Random?)
	local m = Instance.new("Model")
	m.Name = "Pine"
	local r = rng or Random.new()
	local yaw = r:NextNumber(0, math.pi)
	local trunkH = height * 0.22
	part(m, "Trunk", Vector3.new(height * 0.08, trunkH + 2, height * 0.08), CFrame.new(base + Vector3.new(0, trunkH / 2 - 1, 0)) * CFrame.Angles(0, yaw, 0), C.darkwood, Enum.Material.Wood)
	local tiers = 3
	local y = trunkH
	for i = 1, tiers do
		local w = height * (0.62 - (i - 1) * 0.16)
		local h = height * (0.42 - (i - 1) * 0.06)
		local color = if i % 2 == 0 then C.pine2 else C.pine
		for k = 0, 1 do
			local c = CFrame.new(base + Vector3.new(0, y + h / 2, 0)) * CFrame.Angles(0, yaw + k * math.pi / 2, 0)
			local a = part(m, "Needles", Vector3.new(w * 0.5, h, w / 2), c * CFrame.new(0, 0, -w / 4), color, Enum.Material.SmoothPlastic)
			local b = part(m, "Needles", Vector3.new(w * 0.5, h, w / 2), c * CFrame.new(0, 0, w / 4) * CFrame.Angles(0, math.pi, 0), color, Enum.Material.SmoothPlastic)
			for _, p in { a, b } do
				local wedge = Instance.new("WedgePart")
				wedge.Name = p.Name; wedge.Size = p.Size; wedge.CFrame = p.CFrame; wedge.Color = p.Color
				wedge.Material = p.Material; wedge.Anchored = true; wedge.CanCollide = false; wedge.CastShadow = true
				wedge.Parent = m
				p:Destroy()
			end
		end
		-- snow cap tip on top tier
		y += h * 0.62
	end
	m.Parent = parent
	return m
end

function W.lantern(parent, pos: Vector3)
	local m = Instance.new("Model")
	m.Name = "Lantern"
	part(m, "Post", Vector3.new(0.6, 7, 0.6), CFrame.new(pos + Vector3.new(0, 3.5, 0)), C.darkwood, Enum.Material.Wood)
	local lamp = part(m, "Lamp", Vector3.new(1.4, 1.6, 1.4), CFrame.new(pos + Vector3.new(0, 7.6, 0)), C.warm, Enum.Material.Neon, { CanCollide = false })
	part(m, "Cap", Vector3.new(2, 0.4, 2), CFrame.new(pos + Vector3.new(0, 8.6, 0)), C.darkwood, Enum.Material.Wood, { CanCollide = false })
	local light = Instance.new("PointLight")
	light.Color = C.warm; light.Range = 16; light.Brightness = 1.2; light.Shadows = false
	light.Parent = lamp
	m.Parent = parent
	return m
end

function W.igloo(parent, pos: Vector3, radius: number, yaw: number)
	local m = Instance.new("Model")
	m.Name = "Igloo"
	local dome = part(m, "Dome", Vector3.one * radius * 2, CFrame.new(pos), Color3.fromRGB(245, 250, 255), Enum.Material.Snow)
	dome.Shape = Enum.PartType.Ball
	local dir = CFrame.Angles(0, yaw, 0)
	local tunnel = part(m, "Tunnel", Vector3.new(radius * 0.7, radius * 0.9, radius * 0.9), CFrame.new(pos) * dir * CFrame.new(0, 0, -radius * 0.95) * CFrame.Angles(0, math.pi / 2, 0), Color3.fromRGB(235, 244, 252), Enum.Material.Snow)
	tunnel.Shape = Enum.PartType.Cylinder
	part(m, "Door", Vector3.new(radius * 0.5, radius * 0.55, 0.3), CFrame.new(pos) * dir * CFrame.new(0, radius * 0.18, -radius * 1.31), C.navy, Enum.Material.SmoothPlastic, { CanCollide = false })
	m.Parent = parent
	return m
end

function W.lodge(parent, pos: Vector3, yaw: number, size: Vector3, roofColor: Color3, title: string?)
	local m = Instance.new("Model")
	m.Name = "Lodge"
	local base = CFrame.new(pos) * CFrame.Angles(0, yaw, 0)
	part(m, "Body", size, base * CFrame.new(0, size.Y / 2, 0), C.wood, Enum.Material.WoodPlanks)
	local roofH = size.X * 0.38
	for s = -1, 1, 2 do
		local w = Instance.new("WedgePart")
		w.Name = "Roof"; w.Anchored = true; w.Material = Enum.Material.Snow; w.Color = roofColor
		w.Size = Vector3.new(size.Z + 3, roofH, size.X / 2 + 1.5)
		w.CFrame = base * CFrame.new(s * (size.X / 4 + 0.75), size.Y + roofH / 2, 0) * CFrame.Angles(0, s * math.pi / 2, 0)
		w.Parent = m
	end
	part(m, "Door", Vector3.new(4, 7, 0.4), base * CFrame.new(0, 3.5, -size.Z / 2 - 0.1), C.darkwood, Enum.Material.Wood)
	for s = -1, 1, 2 do
		part(m, "Window", Vector3.new(3, 3, 0.3), base * CFrame.new(s * size.X * 0.3, size.Y * 0.55, -size.Z / 2 - 0.1), C.warm, Enum.Material.Neon)
	end
	part(m, "Chimney", Vector3.new(2.5, roofH + 3, 2.5), base * CFrame.new(size.X * 0.25, size.Y + roofH / 2 + 1, size.Z * 0.25), Color3.fromRGB(120, 110, 110), Enum.Material.Brick)
	if title then
		W.sign(m, title, base * CFrame.new(0, size.Y + 1.5, -size.Z / 2 - 0.8), Vector3.new(math.min(size.X - 2, 18), 3.5, 0.5))
	end
	m.Parent = parent
	return m
end

function W.flags(parent, a: Vector3, b: Vector3, count: number)
	local palette = { C.red, C.yellow, C.ice, C.purple, C.orange, Color3.fromRGB(90, 200, 120) }
	local rope = part(parent, "Bunting", Vector3.new(0.15, 0.15, (b - a).Magnitude), CFrame.lookAt((a + b) / 2, b), Color3.fromRGB(230, 230, 230), Enum.Material.Fabric, { CanCollide = false, CanQuery = false })
	for i = 1, count do
		local t = i / (count + 1)
		local p = a:Lerp(b, t) - Vector3.new(0, math.sin(t * math.pi) * 1.5 + 0.8, 0)
		local f = Instance.new("WedgePart")
		f.Name = "Flag"; f.Anchored = true; f.CanCollide = false; f.CanQuery = false
		f.Size = Vector3.new(0.1, 1.6, 1.2)
		f.CFrame = CFrame.lookAt(p, p + (b - a)) * CFrame.Angles(math.pi, 0, 0)
		f.Color = palette[(i - 1) % #palette + 1]
		f.Material = Enum.Material.Fabric
		f.Parent = parent
	end
	return rope
end

-- Flat packed-snow path between two points (parts flush with the ground)
function W.path(parent, a: Vector3, b: Vector3, width: number, lanternEvery: number?)
	a = Vector3.new(a.X, L.GROUND_Y, a.Z)
	b = Vector3.new(b.X, L.GROUND_Y, b.Z)
	local len = (b - a).Magnitude
	local cf = CFrame.lookAt((a + b) / 2, b)
	part(parent, "Path", Vector3.new(width, 1, len + width), cf * CFrame.new(0, 0.05, 0), C.packed, Enum.Material.Snow, { Surface = "PackedSnow" })
	if lanternEvery then
		local n = math.floor(len / lanternEvery)
		for i = 1, n do
			local side = if i % 2 == 0 then 1 else -1
			W.lantern(parent, (cf * CFrame.new(side * (width / 2 + 2), 0.5, len / 2 - i * lanternEvery)).Position)
		end
	end
end

---------------------------------------------------------------- lighting
function W.buildLighting()
	Lighting.ClockTime = 14.2
	Lighting.GeographicLatitude = 35
	Lighting.Brightness = 3
	Lighting.ExposureCompensation = -0.35
	Lighting.Ambient = Color3.fromRGB(70, 80, 100)
	Lighting.OutdoorAmbient = Color3.fromRGB(150, 165, 190)
	Lighting.EnvironmentDiffuseScale = 1
	Lighting.EnvironmentSpecularScale = 0.6
	Lighting.GlobalShadows = true
	Lighting.ShadowSoftness = 0.25
	local atm = Lighting:FindFirstChildOfClass("Atmosphere") or Instance.new("Atmosphere", Lighting)
	atm.Density = 0.3; atm.Offset = 0.15; atm.Color = Color3.fromRGB(205, 228, 255)
	atm.Decay = Color3.fromRGB(120, 150, 205); atm.Glare = 0.25; atm.Haze = 1.4
	local cc = Lighting:FindFirstChildOfClass("ColorCorrectionEffect")
	if cc then cc.Saturation = 0.12; cc.Contrast = 0.06; cc.Brightness = 0.02; cc.TintColor = Color3.fromRGB(246, 250, 255) end
	local bloom = Lighting:FindFirstChildOfClass("BloomEffect")
	if bloom then bloom.Intensity = 0.5; bloom.Size = 24; bloom.Threshold = 1.7 end
	local dof = Lighting:FindFirstChildOfClass("DepthOfFieldEffect")
	if dof then dof.Enabled = false end
	local rays = Lighting:FindFirstChildOfClass("SunRaysEffect")
	if rays then rays.Intensity = 0.04; rays.Spread = 0.6 end
end

---------------------------------------------------------------- terrain
function W.buildTerrain()
	local T = workspace.Terrain
	local step = 400
	for x = L.EXTENT_MIN.X, L.EXTENT_MAX.X - 1, step do
		for z = L.EXTENT_MIN.Z, L.EXTENT_MAX.Z - 1, step do
			local sx = math.min(step, L.EXTENT_MAX.X - x)
			local sz = math.min(step, L.EXTENT_MAX.Z - z)
			T:FillBlock(CFrame.new(x + sx / 2, (L.GROUND_Y - 6) / 2 - 10, z + sz / 2), Vector3.new(sx, L.GROUND_Y + 14, sz), Enum.Material.Rock)
			T:FillBlock(CFrame.new(x + sx / 2, L.GROUND_Y + 56, z + sz / 2), Vector3.new(sx, 120, sz), Enum.Material.Air)
			-- terrain surface renders ~2 studs above the filled block top
			T:FillBlock(CFrame.new(x + sx / 2, L.GROUND_Y - 5, z + sz / 2), Vector3.new(sx, 6, sz), Enum.Material.Snow)
			task.wait()
		end
	end
	-- canyons: carve down, frozen river floor
	for _, c in L.CANYONS do
		local size = c.max - c.min
		local center = (c.min + c.max) / 2
		T:FillBlock(CFrame.new(center.X, L.GROUND_Y / 2 + 4, center.Z), Vector3.new(size.X, L.GROUND_Y + 4, size.Z), Enum.Material.Air)
		T:FillBlock(CFrame.new(center.X, 2, center.Z), Vector3.new(size.X, 4, size.Z), Enum.Material.Glacier)
		task.wait()
	end
	-- gentle snow hills around the edges (not in the village or toward the mountain)
	local rng = Random.new(7)
	for i = 1, 70 do
		local x = rng:NextNumber(L.EXTENT_MIN.X + 40, L.EXTENT_MAX.X - 40)
		local z = rng:NextNumber(L.EXTENT_MIN.Z + 40, L.EXTENT_MAX.Z - 40)
		local p = Vector3.new(x, L.GROUND_Y, z)
		local flat = Vector3.new(x, 0, z)
		local nearVillage = (flat - Vector3.new(L.VILLAGE.X, 0, L.VILLAGE.Z)).Magnitude < 330
		local nearMountain = (flat - Vector3.new(L.MOUNTAIN.X, 0, L.MOUNTAIN.Z)).Magnitude < 520
		local inCanyon = false
		for _, c in L.CANYONS do
			if x > c.min.X - 60 and x < c.max.X + 60 and z > c.min.Z - 60 and z < c.max.Z + 60 then inCanyon = true end
		end
		if not (nearVillage or nearMountain or inCanyon) then
			local r = rng:NextNumber(30, 80)
			T:FillBall(p - Vector3.new(0, r * 0.55, 0), r, Enum.Material.Snow)
		end
	end
end

---------------------------------------------------------------- village
function W.buildVillage()
	local world = workspace:FindFirstChild("World")
	local village = W.folder(world, "Village")
	local V = L.VILLAGE
	local T = workspace.Terrain
	local rng = Random.new(42)

	-- Spawn plaza
	local plaza = part(village, "SpawnPlaza", Vector3.new(1, 64, 64), CFrame.new(V + Vector3.new(0, 0.4, 0)) * CFrame.Angles(0, 0, math.pi / 2), C.packed, Enum.Material.Snow, { Surface = "PackedSnow" })
	plaza.Shape = Enum.PartType.Cylinder
	local ring = part(village, "PlazaRing", Vector3.new(0.9, 68, 68), CFrame.new(V + Vector3.new(0, 0.3, 0)) * CFrame.Angles(0, 0, math.pi / 2), C.ice, Enum.Material.Ice, { Surface = "PackedSnow" })
	ring.Shape = Enum.PartType.Cylinder
	local spawn = Instance.new("SpawnLocation")
	spawn.Name = "VillageSpawn"
	spawn.Size = Vector3.new(14, 1, 14)
	spawn.CFrame = CFrame.new(V + Vector3.new(0, 0.9, 12)) * CFrame.Angles(0, math.pi, 0)
	spawn.Anchored = true
	spawn.Neutral = true
	spawn.Duration = 0
	spawn.Material = Enum.Material.Snow
	spawn.Color = C.snow
	spawn.Transparency = 0
	spawn:SetAttribute("Surface", "PackedSnow")
	local decal = spawn:FindFirstChildOfClass("Decal")
	if decal then decal:Destroy() end
	spawn.Parent = village
	-- Disable other spawns (lab keeps its spawn part but players start in the village)
	for _, s in workspace:GetDescendants() do
		if s:IsA("SpawnLocation") and s ~= spawn then s.Enabled = false end
	end

	-- Welcome sign + direction signpost
	W.sign(village, "<b>Welcome to Pushy Penguins!</b>\nClimb the Great Mountain or race in Penguin Rush", CFrame.new(V + Vector3.new(0, 8, -20)), Vector3.new(22, 7, 0.6))
	part(village, "SignPost", Vector3.new(0.8, 8, 0.8), CFrame.new(V + Vector3.new(0, 4, -20.6)), C.darkwood, Enum.Material.Wood)
	local post = V + Vector3.new(18, 0, -14)
	part(village, "Signpost", Vector3.new(0.8, 12, 0.8), CFrame.new(post + Vector3.new(0, 6, 0)), C.darkwood, Enum.Material.Wood)
	local arrows = {
		{ "Great Mountain ▲", L.MOUNTAIN_GATE, C.navy },
		{ "Penguin Rush ▶", L.RACE_GATE, Color3.fromRGB(200, 80, 40) },
		{ "Practice Lab", L.LAB_ENTRY, Color3.fromRGB(40, 110, 150) },
		{ "Boutique", L.SHOP, Color3.fromRGB(120, 70, 170) },
		{ "Slide Hill", L.SLIDE_HILL, Color3.fromRGB(40, 130, 90) },
	}
	for i, a in arrows do
		local target = Vector3.new(a[2].X, post.Y, a[2].Z)
		local dir = (target - post).Unit
		local cf = CFrame.lookAt(post, post + dir) * CFrame.Angles(0, math.pi / 2, 0)
		W.sign(village, a[1], cf * CFrame.new(-4, 11.5 - i * 1.7, 0) + Vector3.new(0, 0, 0), Vector3.new(8, 1.4, 0.3), a[3])
	end

	-- Paths (packed snow, lanterns)
	W.path(village, V, L.MOUNTAIN_GATE, 12, 34)
	W.path(village, V, L.RACE_GATE, 10, 34)
	W.path(village, V, L.SHOP, 8, nil)
	W.path(village, V, L.LAB_ENTRY, 8, 40)
	W.path(village, V, L.SLIDE_HILL, 8, nil)
	W.path(village, V, L.CAMPFIRE, 6, nil)

	-- Practice Lab entrance: steps up to the lab plaza (top y 41)
	local lab = L.LAB_ENTRY
	for i = 0, 2 do
		part(village, "LabStep", Vector3.new(4, 1 + i, 16), CFrame.new(lab.X + 6 - i * 4, L.GROUND_Y + (1 + i) / 2, lab.Z), C.packed, Enum.Material.Snow, { Surface = "PackedSnow" })
	end
	W.sign(village, "Practice Lab\n<font size='20'>movement + obstacle course</font>", CFrame.new(lab + Vector3.new(14, 7, -12)) * CFrame.Angles(0, math.pi / 2, 0), Vector3.new(12, 5, 0.5), Color3.fromRGB(40, 110, 150))

	-- Boutique (cosmetics) lodge
	local shop = W.lodge(village, L.SHOP, math.rad(-60), Vector3.new(26, 13, 20), Color3.fromRGB(235, 240, 255), "Penguin Boutique")
	shop.Name = "Boutique"
	local counter = part(shop, "ShopCounter", Vector3.new(8, 4, 3), CFrame.new(L.SHOP) * CFrame.Angles(0, math.rad(-60), 0) * CFrame.new(0, 2, -14), Color3.fromRGB(180, 120, 220), Enum.Material.SmoothPlastic)
	counter:SetAttribute("Station", "Boutique")
	CollectionService:AddTag(counter, "BoutiqueStation")

	-- Penguin Rush race entrance (queue pads come with the race system)
	local race = Instance.new("Model")
	race.Name = "RaceEntrance"
	local rg = L.RACE_GATE
	local rcf = CFrame.lookAt(rg, rg + (rg - V) * Vector3.new(1, 0, 1))
	for s = -1, 1, 2 do
		part(race, "Tower", Vector3.new(5, 22, 5), rcf * CFrame.new(s * 13, 11, 0), Color3.fromRGB(230, 90, 50), Enum.Material.SmoothPlastic)
		part(race, "TowerCap", Vector3.new(6.5, 2, 6.5), rcf * CFrame.new(s * 13, 23, 0), C.snow, Enum.Material.Snow)
	end
	part(race, "Banner", Vector3.new(30, 6, 2), rcf * CFrame.new(0, 19, 0), C.navy, Enum.Material.SmoothPlastic)
	W.sign(race, "<b>PENGUIN RUSH</b>", rcf * CFrame.new(0, 19, -1.2), Vector3.new(28, 5, 0.3), C.orange)
	race.Parent = village
	W.flags(village, (rcf * CFrame.new(-13, 21, 0)).Position, (rcf * CFrame.new(-13, 12, 30)).Position, 8)
	W.flags(village, (rcf * CFrame.new(13, 21, 0)).Position, (rcf * CFrame.new(13, 12, 30)).Position, 8)

	-- Campfire gathering circle
	local cf0 = L.CAMPFIRE
	local fireLogs = part(village, "Firepit", Vector3.new(1, 8, 8), CFrame.new(cf0 + Vector3.new(0, 0.5, 0)) * CFrame.Angles(0, 0, math.pi / 2), Color3.fromRGB(90, 90, 95), Enum.Material.Slate)
	fireLogs.Shape = Enum.PartType.Cylinder
	local ember = part(village, "Embers", Vector3.new(3, 1, 3), CFrame.new(cf0 + Vector3.new(0, 1.2, 0)), C.orange, Enum.Material.Neon, { CanCollide = false })
	local fire = Instance.new("Fire"); fire.Size = 5; fire.Heat = 7; fire.Parent = ember
	local fl = Instance.new("PointLight"); fl.Color = C.orange; fl.Range = 22; fl.Brightness = 2; fl.Parent = ember
	for i = 0, 5 do
		local a = i / 6 * math.pi * 2
		local p = cf0 + Vector3.new(math.cos(a) * 11, 1, math.sin(a) * 11)
		local log = part(village, "LogBench", Vector3.new(7, 2, 2), CFrame.lookAt(p, cf0 + Vector3.new(0, 1, 0)) * CFrame.Angles(0, math.pi / 2, 0) * CFrame.Angles(math.pi / 2, 0, 0), C.wood, Enum.Material.Wood)
		log.Shape = Enum.PartType.Cylinder
		log.Size = Vector3.new(7, 2, 2)
		log.CFrame = CFrame.lookAt(p, cf0 + Vector3.new(0, 1, 0)) * CFrame.Angles(0, math.pi / 2, 0)
	end

	-- Frozen pond (terrain ice, skateable)
	local pond = L.POND
	T:FillCylinder(CFrame.new(pond.X, L.GROUND_Y - 1, pond.Z), 2, 55, Enum.Material.Air)
	T:FillCylinder(CFrame.new(pond.X, L.GROUND_Y - 1.5, pond.Z), 3, 52, Enum.Material.Ice)
	for i = 0, 13 do
		local a = i / 14 * math.pi * 2
		T:FillBall(Vector3.new(pond.X + math.cos(a) * 57, L.GROUND_Y - 2, pond.Z + math.sin(a) * 57), rng:NextNumber(5, 8), Enum.Material.Snow)
	end
	W.sign(village, "Frozen Pond", CFrame.new(pond + Vector3.new(0, 4, -60)), Vector3.new(10, 2.5, 0.4), Color3.fromRGB(40, 110, 150))

	-- Slide Hill: a snow hill with an icy belly-slide lane down its front
	local hill = L.SLIDE_HILL
	T:FillBall(hill + Vector3.new(0, -40, 60), 80, Enum.Material.Snow)
	local top = hill + Vector3.new(0, 34, 60)
	local bottom = hill + Vector3.new(0, 1, -10)
	local len = (bottom - top).Magnitude
	part(village, "SlideLane", Vector3.new(10, 1, len), CFrame.lookAt((top + bottom) / 2, bottom), C.ice, Enum.Material.Ice, { Surface = "SlipperyIce" })
	part(village, "SlideRunout", Vector3.new(10, 1, 30), CFrame.new(hill + Vector3.new(0, 0.6, -24)), C.ice, Enum.Material.Ice, { Surface = "SlipperyIce" })
	for i = 0, 10 do
		part(village, "HillStep", Vector3.new(6, 1.2, 6), CFrame.new(hill + Vector3.new(14, 2 + i * 3.1, 2 + i * 5.4)), C.wood, Enum.Material.WoodPlanks, { Surface = "Wood" })
	end
	W.sign(village, "Slide Hill\n<font size='18'>run, then Shift to belly slide!</font>", CFrame.new(hill + Vector3.new(-9, 5, -36)), Vector3.new(10, 4, 0.4), Color3.fromRGB(40, 130, 90))

	-- Bumper Rink: the one place in the village where penguin bumping is on
	local rink = L.BUMPER_RINK
	local rinkFloor = part(village, "BumperRink", Vector3.new(1, 50, 50), CFrame.new(rink + Vector3.new(0, 0.5, 0)) * CFrame.Angles(0, 0, math.pi / 2), Color3.fromRGB(190, 225, 250), Enum.Material.Ice, { Surface = "RoughIce" })
	rinkFloor.Shape = Enum.PartType.Cylinder
	for i = 0, 23 do
		local a = i / 24 * math.pi * 2
		if i ~= 18 and i ~= 17 then
			local p = rink + Vector3.new(math.cos(a) * 25.5, 1.5, math.sin(a) * 25.5)
			part(village, "RinkWall", Vector3.new(1, 2.5, 7), CFrame.lookAt(p, rink + Vector3.new(0, 1.5, 0)) * CFrame.Angles(0, math.pi / 2, 0), if i % 2 == 0 then C.red else C.snow, Enum.Material.SmoothPlastic)
		end
	end
	local bumpZone = part(village, "BumpZone", Vector3.new(50, 14, 50), CFrame.new(rink + Vector3.new(0, 7, 0)), C.red, Enum.Material.SmoothPlastic, { Transparency = 1, CanCollide = false, CanQuery = false, CanTouch = false })
	CollectionService:AddTag(bumpZone, "BumpZone")
	W.sign(village, "Bumper Rink\n<font size='18'>bumping ON in here!</font>", CFrame.new(rink + Vector3.new(0, 6, -30)), Vector3.new(10, 4, 0.4), C.red)

	-- Leaderboard + achievement boards (filled in by services)
	local boards = Instance.new("Model")
	boards.Name = "Boards"
	local bcf = CFrame.lookAt(V + Vector3.new(40, 0, 40), V)
	for i, name in { "SummitBoard", "RaceBoard", "AchievementBoard" } do
		local c = bcf * CFrame.new((i - 2) * 16, 0, 0)
		part(boards, "Leg", Vector3.new(1, 14, 1), c * CFrame.new(-6.5, 7, 0.6), C.darkwood, Enum.Material.Wood)
		part(boards, "Leg", Vector3.new(1, 14, 1), c * CFrame.new(6.5, 7, 0.6), C.darkwood, Enum.Material.Wood)
		local b = part(boards, name, Vector3.new(14, 10, 0.6), c * CFrame.new(0, 9, 0), C.navy, Enum.Material.SmoothPlastic)
		CollectionService:AddTag(b, "LeaderboardDisplay")
		part(boards, "Roof", Vector3.new(15, 0.8, 3), c * CFrame.new(0, 14.4, 0), C.snow, Enum.Material.Snow)
	end
	boards.Parent = village

	-- Igloos, lodges
	for i, spec in {
		{ Vector3.new(-70, 0, 40), 8 }, { Vector3.new(-60, 0, 200), 9 }, { Vector3.new(-200, 0, 110), 8 },
		{ Vector3.new(-150, 0, 230), 10 }, { Vector3.new(10, 0, 220), 7 }, { Vector3.new(-30, 0, -20), 7 },
	} do
		local pos = V + spec[1]
		W.igloo(village, Vector3.new(pos.X, L.GROUND_Y, pos.Z), spec[2], math.atan2(-(V.X - pos.X), -(V.Z - pos.Z)) + math.pi)
	end
	W.lodge(village, V + Vector3.new(-80, 0, -60), math.rad(30), Vector3.new(22, 12, 18), C.snow, "Snowflake Lodge")
	W.lodge(village, V + Vector3.new(90, 0, -40), math.rad(-25), Vector3.new(20, 11, 16), C.snow, "Ranger Hut")

	-- Bunting across the plaza
	for i = 0, 3 do
		local a = i / 4 * math.pi * 2 + 0.4
		local p1 = V + Vector3.new(math.cos(a) * 34, 0, math.sin(a) * 34)
		local p2 = V + Vector3.new(math.cos(a + math.pi / 2) * 34, 0, math.sin(a + math.pi / 2) * 34)
		part(village, "FlagPole", Vector3.new(0.6, 14, 0.6), CFrame.new(p1 + Vector3.new(0, 7, 0)), Color3.fromRGB(240, 240, 240), Enum.Material.Metal)
		W.flags(village, p1 + Vector3.new(0, 13.5, 0), p2 + Vector3.new(0, 13.5, 0), 10)
	end

	-- Pine forest ring around the village (kept off paths and landmarks)
	local keepClear = { V, L.MOUNTAIN_GATE, L.RACE_GATE, L.SHOP, L.POND, L.SLIDE_HILL, L.BUMPER_RINK, L.CAMPFIRE, L.LAB_ENTRY }
	local function clear(p)
		for _, k in keepClear do
			if (Vector3.new(p.X - k.X, 0, p.Z - k.Z)).Magnitude < 70 then return false end
		end
		for _, c in L.CANYONS do
			if p.X > c.min.X - 12 and p.X < c.max.X + 12 and p.Z > c.min.Z - 12 and p.Z < c.max.Z + 12 then return false end
		end
		-- off the main path to the mountain
		local a, b = Vector3.new(V.X, 0, V.Z), Vector3.new(L.MOUNTAIN_GATE.X, 0, L.MOUNTAIN_GATE.Z)
		local ab = b - a
		local t = math.clamp((Vector3.new(p.X, 0, p.Z) - a):Dot(ab) / ab:Dot(ab), 0, 1)
		if (Vector3.new(p.X, 0, p.Z) - (a + ab * t)).Magnitude < 22 then return false end
		return true
	end
	local trees = Instance.new("Model")
	trees.Name = "Forest"
	local placed = 0
	for i = 1, 400 do
		if placed >= 120 then break end
		local a = rng:NextNumber(0, math.pi * 2)
		local r = rng:NextNumber(90, 420)
		local p = Vector3.new(V.X + math.cos(a) * r, L.GROUND_Y, V.Z + math.sin(a) * r)
		if clear(p) and (Vector3.new(p.X - L.MOUNTAIN.X, 0, p.Z - L.MOUNTAIN.Z)).Magnitude > 470 then
			W.pine(trees, p, rng:NextNumber(18, 34), rng)
			placed += 1
		end
	end
	trees.Parent = village
	return village
end

return W
