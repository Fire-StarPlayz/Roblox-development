--[[
	MountainBuilder (edit-time tool) - The Great Mountain: terrain mountain + continuous spiral route.

	Usage: require(game.ServerStorage.PushyPenguins.Tools.MountainBuilder:Clone()).build()

	How it works:
	  * The route spirals counter-clockwise up around centre M. Its design radius shrinks as it climbs:
	    R(y) = R0 - SHRINK * (y - ground). The terrain mountain surface is S(y) = R(y) - WALL_GAP, so
	    the route is always a LEDGE cut into the mountain side (switchback trail), never floating.
	  * Between obstacle segments (from ObstacleTemplates) a curved TRAIL climbs and steers the
	    heading back onto the spiral. Trails are terrain: snow path + rock ledge back to the wall +
	    a snowbank on the outer edge. Obstacle segments cross notches in the ledge.
	  * Pass 1 is a dry run (pure maths) to find each region's height band; then the mountain is
	    filled with region-coloured shells; pass 2 builds the route for real.
	  * Checkpoints: Course "Mountain", one at each region start and after every segment.
	    Attributes: Region, RegionIndex, RegionOrder, RegionCount, FallMargin (fall-off detection),
	    RegionStart / RegionComplete / Summit flags.
--]]

local CollectionService = game:GetService("CollectionService")
local ServerStorage = game:GetService("ServerStorage")

local W = require(game.ServerStorage.PushyPenguins.Tools.WorldBuilder:Clone()) -- clone: edit-time tools are re-required fresh
local L = W.Layout
local part = W.part

local M = {}

local CENTER = Vector3.new(L.MOUNTAIN.X, 0, L.MOUNTAIN.Z)
local GROUND = L.GROUND_Y
local R0 = (Vector3.new(L.MOUNTAIN_GATE.X, 0, L.MOUNTAIN_GATE.Z) - CENTER).Magnitude
local SHRINK = 0.6
local WALL_GAP = 32 -- design radius minus mountain surface radius
local LEDGE_IN = 34 -- ledge extends this far inward from the trail centre
local HALF_W = 9 -- trail half width
local FALL_MARGIN = 30
local SUMMIT_RADIUS = 72

M.Regions = {
	{ name = "Snowy Foothills", difficulty = "Beginner", shell = Enum.Material.Snow, decor = "pine", color = Color3.fromRGB(90, 170, 120),
	  segments = { "SnowySteppingStones", "BalanceBeams", "MovingIcePlatforms", "SlideSprint", "FloatingGlacierBlocks", "TimedGates", "SnowySteppingStones", "RotatingIceDisks" } },
	{ name = "Glacier Falls", difficulty = "Easy", shell = Enum.Material.Glacier, decor = "icespike", color = Color3.fromRGB(90, 180, 235),
	  segments = { "SlideSprint", "FloatingGlacierBlocks", "RotatingIceDisks", "IcicleCorridor", "MovingIcePlatforms", "TiltingIce", "SlideSprint", "IcicleCorridor" } },
	{ name = "Crystal Caverns", difficulty = "Intermediate", shell = Enum.Material.Slate, decor = "crystal", cave = true, color = Color3.fromRGB(160, 120, 240),
	  segments = { "AlternatingPlatforms", "TiltingIce", "DisappearingPath", "RotatingIceDisks", "AlternatingPlatforms", "IcicleCorridor", "DisappearingPath", "RotatingBeams" } },
	{ name = "Blizzard Ridge", difficulty = "Intermediate", shell = Enum.Material.Snow, decor = "shelter", weather = "Blizzard", color = Color3.fromRGB(200, 215, 235),
	  segments = { "WindBridge", "SnowballSlalom", "TimedGates", "SwingingSnowballs", "BalanceBeams", "SnowballSlalom", "WindBridge", "RotatingBeams" } },
	{ name = "Frozen Peak", difficulty = "Advanced", shell = Enum.Material.Ice, decor = "arch", color = Color3.fromRGB(150, 210, 250),
	  segments = { "RotatingLogs", "MovingIcePlatforms", "CrumbleRun", "SwingingSnowballs", "TiltingIce", "GaleSteps", "AlternatingPlatforms", "UpdraftLeap" } },
	{ name = "The Summit", difficulty = "Advanced", shell = Enum.Material.Snow, decor = "banner", color = Color3.fromRGB(255, 200, 90),
	  segments = { "WindBridge", "WeathervaneSpin", "CrumbleRun", "GaleSteps" } },
}

local function designRadius(y: number): number
	return math.max(110, R0 - SHRINK * (y - GROUND))
end
M.designRadius = designRadius

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

local function rotY(v: Vector3, a: number): Vector3
	return CFrame.fromAxisAngle(Vector3.yAxis, a):VectorToWorldSpace(v)
end

-- signed angle from a to b around +Y
local function signedAngle(a: Vector3, b: Vector3): number
	local ang = math.acos(math.clamp(a:Dot(b), -1, 1))
	if (rotY(a, ang) - b).Magnitude > (rotY(a, -ang) - b).Magnitude then
		ang = -ang
	end
	return ang
end

---------------------------------------------------------------- builder state
local Builder = {}
Builder.__index = Builder

function Builder.new(build: boolean, parent: Instance?)
	local gate = Vector3.new(L.MOUNTAIN_GATE.X, GROUND, L.MOUNTAIN_GATE.Z)
	local radial = flat(gate - CENTER).Unit
	local tangent = Vector3.new(-radial.Z, 0, radial.X)
	return setmetatable({
		build = build, parent = parent, cf = CFrame.lookAt(gate, gate + tangent), order = 0,
		bands = {}, region = nil, regionIndex = 0, regionOrder = 0, regionCount = 0,
		terrain = workspace.Terrain, rng = Random.new(2026), decorCounter = 0, trailCount = 0,
	}, Builder)
end

function Builder:inwardSign(cf: CFrame): number
	local inward = -flat(cf.Position - CENTER).Unit
	return if cf.RightVector:Dot(inward) >= 0 then 1 else -1
end

function Builder:noteHeight(y: number)
	local band = self.bands[self.regionIndex]
	if band then
		band.min = math.min(band.min, y)
		band.max = math.max(band.max, y)
	end
end

-- Terrain ledge under a flat footprint (yaw-only cf at surface height), length along cf look
function Builder:ledge(cf: CFrame, length: number, withBank: boolean)
	if not self.build then return end
	local T = self.terrain
	local s = self:inwardSign(cf)
	-- reach all the way back to the mountain wall, wherever the route actually is
	local r = flat(cf.Position - CENTER).Magnitude
	local ledgeIn = math.max(LEDGE_IN, r - (designRadius(cf.Position.Y) - WALL_GAP) + 8)
	local width = HALF_W + ledgeIn
	local lateral = s * (ledgeIn - HALF_W) / 2
	T:FillBlock(cf * CFrame.new(lateral, -5, 0), Vector3.new(width, 4, length), Enum.Material.Snow)
	-- underside tapers back into the mountain (outer edge recedes 0.8 per stud of depth)
	for k = 0, 5 do
		local depth = 6 + k * 6
		local outer = HALF_W - 0.8 * (depth + 3)
		local w = outer + ledgeIn
		if w > 2 then
			T:FillBlock(cf * CFrame.new(s * (ledgeIn - outer) / 2, -depth - 3, 0), Vector3.new(w, 6, length), Enum.Material.Rock)
		end
	end
	T:FillBlock(cf * CFrame.new(s * (ledgeIn + 4) / 2, -60, 0), Vector3.new(ledgeIn - 4, 40, length), Enum.Material.Rock)
	if withBank then
		T:FillBlock(cf * CFrame.new(-s * (HALF_W + 0.5), 0.5, 0), Vector3.new(3, 3, length), Enum.Material.Snow)
	end

end

function Builder:carve(cf: CFrame, size: Vector3)
	if self.build then
		self.terrain:FillBlock(cf, size, Enum.Material.Air)
	end
end

---------------------------------------------------------------- checkpoints & pads
function Builder:checkpoint(cf: CFrame, flags: { [string]: any }?)
	self.order += 1
	self.regionOrder += 1
	if not self.build then return end
	local pad = part(self.parent, "Checkpoint" .. self.order, Vector3.new(8, 0.6, 8), cf * CFrame.new(0, 0.3, 0), Color3.fromRGB(90, 170, 255), Enum.Material.Neon, { Surface = "PackedSnow" })
	pad:SetAttribute("CheckpointId", "Mountain_" .. self.order)
	pad:SetAttribute("Course", "Mountain")
	pad:SetAttribute("Order", self.order)
	pad:SetAttribute("Region", self.region.name)
	pad:SetAttribute("RegionIndex", self.regionIndex)
	pad:SetAttribute("RegionOrder", self.regionOrder)
	pad:SetAttribute("RegionCount", self.regionCount)
	pad:SetAttribute("FallMargin", FALL_MARGIN)
	if flags then
		for k, v in flags do pad:SetAttribute(k, v) end
	end
	CollectionService:AddTag(pad, "Checkpoint")
	return pad
end

-- Flat packed-snow pad continuing the route (for checkpoints, gates)
function Builder:flatPad(length: number, name: string?): CFrame
	local start = self.cf
	local center = start * CFrame.new(0, 0, -length / 2)
	if self.build then
		self:carve(center * CFrame.new(0, 6, 0), Vector3.new(HALF_W * 2 + 6, 26, length + 2))
		part(self.parent, name or "RoutePad", Vector3.new(HALF_W * 2, 2, length), center * CFrame.new(0, -1, 0), W.Colors.packed, Enum.Material.Snow, { Surface = "PackedSnow" })
		self:ledge(center, length, true)
	end
	self.cf = start * CFrame.new(0, 0, -length)
	self:noteHeight(self.cf.Position.Y)
	return center
end

---------------------------------------------------------------- trail
function Builder:trail(rise: number)
	local pos = self.cf.Position
	local heading = flat(self.cf.LookVector).Unit
	local radialV = flat(pos - CENTER)
	local r = radialV.Magnitude
	local inward = -radialV.Unit
	local tangent = Vector3.new(-radialV.Unit.Z, 0, radialV.Unit.X)
	local targetR = designRadius(pos.Y + rise)
	local corr = math.clamp((r - targetR) / 40, -0.85, 0.85)
	local desired = (tangent + inward * corr).Unit
	local turn = math.clamp(signedAngle(heading, desired), -1.75, 1.75)
	local len = math.max(32, math.abs(turn) * 42, rise / 0.24)
	local n = math.ceil(len / 6)
	local stepLen = len / n
	local steps = {}
	for i = 1, n do
		local h = rotY(heading, turn * (i - 0.5) / n)
		local mid = pos + h * stepLen / 2 + Vector3.new(0, rise / n / 2, 0)
		local cf = CFrame.lookAt(mid, mid + h)
		if self.build then
			self:carve(cf * CFrame.new(0, 6, 0), Vector3.new(HALF_W * 2 + 6, 25, stepLen + 4)) -- deep: terrain renders ~2 studs above its last solid voxel
			self:ledge(cf, stepLen + 3, true)
			-- walking surface: exact, seam-free collision on top of the terrain ledge
			local p0 = pos
			local p1 = pos + h * stepLen + Vector3.new(0, rise / n, 0)
			local slabCF = CFrame.lookAt((p0 + p1) / 2, p1) * CFrame.new(0, -0.6, 0)
			part(self.parent, "Trail", Vector3.new(HALF_W * 2, 1.2, (p1 - p0).Magnitude + 1.2), slabCF, if self.region.cave then Color3.fromRGB(120, 125, 150) else W.Colors.snow, if self.region.cave then Enum.Material.Slate else Enum.Material.Snow, { Surface = if self.region.cave then "Rock" else "PackedSnow" })
		end
		table.insert(steps, cf)
		pos += h * stepLen + Vector3.new(0, rise / n, 0)
	end
	heading = rotY(heading, turn)
	self.cf = CFrame.lookAt(pos, pos + heading)
	self:noteHeight(pos.Y)
	self.trailCount += 1
	if self.build then
		self:decorate(steps)
	end
	return steps
end

---------------------------------------------------------------- segments
function Builder:segment(name: string)
	local template = ServerStorage.PushyPenguins.ObstacleTemplates:FindFirstChild("Segment_" .. name)
	assert(template, "missing segment " .. name)
	local length = template:GetAttribute("Length")
	local rise = template:GetAttribute("Rise")
	local start = self.cf
	if self.build then
		local seg = template:Clone()
		seg.Name = string.format("R%d_%02d_%s", self.regionIndex, self.regionOrder, name)
		for _, d in seg:GetDescendants() do
			if d.Name == "IcyWater" then d:Destroy() end
		end
		seg:SetAttribute("Region", self.region.name)
		self:carve(start * CFrame.new(0, 7, -length / 2), Vector3.new(30, 30, length + 2))
		if self.region.cave then
			self:carve(start * CFrame.new(0, -24, -length / 2), Vector3.new(30, 44, length - 4))
		end
		seg:PivotTo(start)
		seg.Parent = self.parent
		for _, padName in { "EntryPad", "ExitPad" } do
			local pad = seg:FindFirstChild(padName)
			if pad then
				local top = pad.CFrame * CFrame.new(0, pad.Size.Y / 2, 0)
				self:ledge(CFrame.lookAt(top.Position, top.Position + flat(start.LookVector)), pad.Size.Z, true)
			end
		end
		local exit = seg:FindFirstChild("Exit", true) :: Attachment
		local p = exit.WorldPosition
		self.cf = CFrame.lookAt(p, p + flat(start.LookVector))
	else
		local p = (start * CFrame.new(0, rise, -length)).Position
		self.cf = CFrame.lookAt(p, p + flat(start.LookVector))
	end
	self:noteHeight(self.cf.Position.Y)
	-- checkpoint on the exit pad
	return self:checkpoint(self.cf * CFrame.new(0, 0, 5))
end

---------------------------------------------------------------- decoration
function Builder:decorate(steps: { CFrame })
	local kind = self.region.decor
	local rng = self.rng
	local model = self.parent
	for i, cf in steps do
		self.decorCounter += 1
		if self.decorCounter % 3 == 0 then
			local s = self:inwardSign(cf)
			local spot = (cf * CFrame.new(s * rng:NextNumber(15, 28), 0, 0)).Position - Vector3.new(0, 0.5, 0)
			if kind == "pine" then
				W.pine(model, spot, rng:NextNumber(14, 24), rng)
			elseif kind == "icespike" then
				local h = rng:NextNumber(8, 18)
				for k = 0, 1 do
					local w = Instance.new("WedgePart")
					w.Name = "IceSpike"; w.Anchored = true; w.CanCollide = false; w.Material = Enum.Material.Glacier
					w.Color = Color3.fromRGB(150, 210, 245); w.Transparency = 0.15
					w.Size = Vector3.new(3, h, 2)
					w.CFrame = CFrame.new(spot + Vector3.new(0, h / 2, 0)) * CFrame.Angles(0, k * math.pi + rng:NextNumber(0, 1), 0) * CFrame.new(0, 0, -1)
					w.Parent = model
				end
			elseif kind == "crystal" then
				local h = rng:NextNumber(4, 10)
				local c = part(model, "Crystal", Vector3.new(2, h, 2), CFrame.new(spot + Vector3.new(0, h / 2 - 0.5, 0)) * CFrame.Angles(rng:NextNumber(-0.3, 0.3), rng:NextNumber(0, 3), rng:NextNumber(-0.3, 0.3)),
					if i % 2 == 0 then Color3.fromRGB(170, 120, 255) else Color3.fromRGB(110, 200, 255), Enum.Material.Neon, { CanCollide = false, CastShadow = false })
				if self.decorCounter % 6 == 0 then
					local light = Instance.new("PointLight")
					light.Color = c.Color; light.Range = 24; light.Brightness = 1.6; light.Shadows = false
					light.Parent = c
				end
			elseif kind == "shelter" then
				if self.decorCounter % 9 == 0 then
					local base = CFrame.lookAt(spot, spot + flat(cf.LookVector))
					for _, x in { -3, 3 } do
						part(model, "ShelterPost", Vector3.new(0.8, 7, 0.8), base * CFrame.new(x, 3.5, 0), W.Colors.darkwood, Enum.Material.Wood)
					end
					part(model, "ShelterRoof", Vector3.new(8, 0.8, 5), base * CFrame.new(0, 7.2, 0) * CFrame.Angles(0.25, 0, 0), W.Colors.wood, Enum.Material.WoodPlanks)
				else
					part(model, "MarkerPole", Vector3.new(0.5, 9, 0.5), CFrame.new(spot + Vector3.new(0, 4.5, 0)), Color3.fromRGB(230, 90, 60), Enum.Material.SmoothPlastic, { CanCollide = false })
				end
			elseif kind == "arch" then
				if self.decorCounter % 12 == 0 then
					for _, x in { -HALF_W - 2, HALF_W + 2 } do
						part(model, "ArchPillar", Vector3.new(3, 16, 3), cf * CFrame.new(x, 8, 0), Color3.fromRGB(170, 220, 250), Enum.Material.Glacier, { Transparency = 0.1 })
					end
					part(model, "ArchTop", Vector3.new(HALF_W * 2 + 8, 3, 3), cf * CFrame.new(0, 17, 0), Color3.fromRGB(170, 220, 250), Enum.Material.Glacier, { Transparency = 0.1 })
				else
					local h = rng:NextNumber(6, 12)
					part(model, "IceShard", Vector3.new(2.5, h, 2.5), CFrame.new(spot + Vector3.new(0, h / 2 - 1, 0)) * CFrame.Angles(0.2, rng:NextNumber(0, 3), 0.15), Color3.fromRGB(200, 235, 255), Enum.Material.Ice, { CanCollide = false })
				end
			elseif kind == "banner" then
				part(model, "BannerPole", Vector3.new(0.5, 12, 0.5), CFrame.new(spot + Vector3.new(0, 6, 0)), Color3.fromRGB(240, 240, 240), Enum.Material.Metal, { CanCollide = false })
				part(model, "Banner", Vector3.new(0.2, 4, 3), CFrame.new(spot + Vector3.new(0, 9.5, 1.6)), self.region.color, Enum.Material.Fabric, { CanCollide = false })
			end
		end
	end
end

-- Arch with a sign announcing a region
function Builder:regionGate(center: CFrame)
	if not self.build then return end
	local model = self.parent
	for _, x in { -HALF_W - 1.5, HALF_W + 1.5 } do
		part(model, "GatePillar", Vector3.new(2.5, 18, 2.5), center * CFrame.new(x, 9, 0), W.Colors.darkwood, Enum.Material.Wood)
		part(model, "GateCap", Vector3.new(3.2, 1.5, 3.2), center * CFrame.new(x, 18.6, 0), W.Colors.snow, Enum.Material.Snow)
	end
	local sub = string.format("<font size='22'>Region %d · %s</font>", self.regionIndex, self.region.difficulty)
	W.sign(model, self.region.name .. "\n" .. sub, center * CFrame.new(0, 15.5, 0), Vector3.new(HALF_W * 2 + 3, 5, 0.6), W.Colors.navy, Color3.new(1, 1, 1))
	part(model, "GateStripe", Vector3.new(HALF_W * 2 + 3, 0.6, 0.7), center * CFrame.new(0, 12.7, 0), self.region.color, Enum.Material.Neon)
end

---------------------------------------------------------------- full route
function Builder:run()
	for index, region in M.Regions do
		self.region = region
		self.regionIndex = index
		self.regionOrder = 0
		self.regionCount = #region.segments + 1
		self.bands[index] = { min = self.cf.Position.Y, max = self.cf.Position.Y }
		if index > 1 then
			self:trail(10)
		end
		local center = self:flatPad(14, "RegionStart")
		self:regionGate(center * CFrame.new(0, 0, 4))
		if index == 1 and self.build then
			-- the mountain gate (bigger arch over the first pad)
			W.sign(self.parent, "<b>THE GREAT MOUNTAIN</b>", center * CFrame.new(0, 21, 4), Vector3.new(26, 4, 0.6), Color3.fromRGB(200, 80, 40))
		end
		self:checkpoint(center * CFrame.new(0, 0, 2), { RegionStart = true })
		for i, name in region.segments do
			local rise = if index == 1 then 8 else 12
			self:trail(rise)
			local pad = self:segment(name)
			if pad and i == #region.segments then
				pad:SetAttribute("RegionComplete", true)
			end
		end
	end
	-- final approach: straight in to the summit plateau
	local pos = self.cf.Position
	local toCenter = flat(CENTER - pos)
	local approachLen = toCenter.Magnitude - SUMMIT_RADIUS + 6
	self:trail(8)
	pos = self.cf.Position
	local dir = flat(CENTER - pos).Unit
	self.cf = CFrame.lookAt(pos, pos + dir)
	local dist = flat(CENTER - pos).Magnitude - SUMMIT_RADIUS + 4
	local steps = math.ceil(dist / 6)
	for i = 1, steps do
		self:flatPad(dist / steps)
		self.cf += Vector3.new(0, 0.6, 0)
	end
	self.summitY = self.cf.Position.Y
	self.summitEntry = self.cf
	return self
end

---------------------------------------------------------------- mountain terrain
local function buildMountainTerrain(bands, topY: number)
	local T = workspace.Terrain
	local function shellAt(y)
		for i, b in bands do
			if y <= b.max + 6 then return M.Regions[i].shell end
		end
		return Enum.Material.Snow
	end
	local function offset(y)
		for i, b in bands do
			if M.Regions[i].cave and y >= b.min and y <= b.max + 4 then
				return -WALL_GAP + 54 * math.clamp((y - b.min) / 40, 0, 1)
			end
		end
		return -WALL_GAP
	end
	for y = GROUND - 8, topY - 4, 4 do
		local r = designRadius(y) + offset(y)
		local cf = CFrame.new(CENTER.X, y + 2, CENTER.Z)
		T:FillCylinder(cf, 4, r, shellAt(y))
		T:FillCylinder(cf, 4, math.max(1, r - 8), Enum.Material.Rock)
		if (y // 4) % 10 == 0 then task.wait() end
	end
	-- rock outcrops for a less perfect cone
	local rng = Random.new(99)
	for i = 1, 160 do
		local y = rng:NextNumber(GROUND + 10, topY - 20)
		local a = rng:NextNumber(0, math.pi * 2)
		local r = designRadius(y) - WALL_GAP - 6
		local p = Vector3.new(CENTER.X + math.cos(a) * r, y, CENTER.Z + math.sin(a) * r)
		T:FillBall(p, rng:NextNumber(8, 15), if rng:NextNumber() < 0.5 then Enum.Material.Rock else shellAt(y))
	end
	-- summit plateau
	T:FillCylinder(CFrame.new(CENTER.X, topY - 6, CENTER.Z), 8, SUMMIT_RADIUS + 6, Enum.Material.Snow)
	T:FillCylinder(CFrame.new(CENTER.X, topY - 30, CENTER.Z), 40, SUMMIT_RADIUS + 12, Enum.Material.Rock)
	T:FillBlock(CFrame.new(CENTER.X, topY + 30, CENTER.Z), Vector3.new(SUMMIT_RADIUS * 2 + 12, 60, SUMMIT_RADIUS * 2 + 12), Enum.Material.Air)
end

---------------------------------------------------------------- summit
local function buildSummit(parent: Instance, b)
	local y = b.summitY
	local c = Vector3.new(CENTER.X, y, CENTER.Z)
	local summit = Instance.new("Model")
	summit.Name = "Summit"
	local floor = part(summit, "SummitPlaza", Vector3.new(1, SUMMIT_RADIUS * 2 - 6, SUMMIT_RADIUS * 2 - 6), CFrame.new(c + Vector3.new(0, -0.5, 0)) * CFrame.Angles(0, 0, math.pi / 2), W.Colors.packed, Enum.Material.Snow, { Surface = "PackedSnow" })
	floor.Shape = Enum.PartType.Cylinder
	-- monument: stepped plinth + tall ice obelisk + golden snowflake
	for i = 0, 2 do
		part(summit, "Plinth", Vector3.new(18 - i * 5, 2, 18 - i * 5), CFrame.new(c + Vector3.new(0, 1 + i * 2, 0)), Color3.fromRGB(200, 210, 225), Enum.Material.Slate)
	end
	part(summit, "Obelisk", Vector3.new(4, 26, 4), CFrame.new(c + Vector3.new(0, 19, 0)), Color3.fromRGB(170, 220, 255), Enum.Material.Glacier, { Transparency = 0.1 })
	local star = part(summit, "SummitStar", Vector3.new(6, 6, 1), CFrame.new(c + Vector3.new(0, 35, 0)), Color3.fromRGB(255, 210, 90), Enum.Material.Neon, { CanCollide = false })
	local light = Instance.new("PointLight"); light.Color = star.Color; light.Range = 40; light.Brightness = 2; light.Parent = star
	star:AddTag("Spinner")
	-- summit checkpoint where the approach arrives
	local entry = b.summitEntry
	-- viewing benches around the rim
	for i = 0, 7 do
		local a = i / 8 * math.pi * 2
		local p = c + Vector3.new(math.cos(a) * (SUMMIT_RADIUS - 12), 1, math.sin(a) * (SUMMIT_RADIUS - 12))
		part(summit, "Bench", Vector3.new(6, 1, 2), CFrame.lookAt(p, p + (p - c)), W.Colors.wood, Enum.Material.WoodPlanks)
		W.lantern(summit, p + (p - c).Unit * 5 - Vector3.new(0, 1, 0))
	end
	-- return-to-village portal
	local portalPos = c + (flat(entry.Position - c).Unit * -1) * 30 + Vector3.new(0, 0, 0)
	local portal = part(summit, "ReturnPortal", Vector3.new(1, 10, 10), CFrame.lookAt(portalPos + Vector3.new(0, 0.5, 0), c + Vector3.new(0, 0.5, 0)) * CFrame.Angles(0, math.pi / 2, math.pi / 2), Color3.fromRGB(120, 220, 255), Enum.Material.Neon, { Transparency = 0.3 })
	portal.Shape = Enum.PartType.Cylinder
	portal:AddTag("ReturnPortal")
	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = "Return to Village"
	prompt.ObjectText = "Snow Portal"
	prompt.HoldDuration = 0.3
	prompt.MaxActivationDistance = 12
	prompt.RequiresLineOfSight = false
	prompt.Parent = portal
	W.sign(summit, "Return to Village", CFrame.lookAt(portalPos + Vector3.new(0, 8, 0), c + Vector3.new(0, 8, 0)), Vector3.new(10, 2, 0.4), W.Colors.navy)
	-- aurora curtains high above (animated client-side by AuroraController)
	local aurora = Instance.new("Model")
	aurora.Name = "Aurora"
	local colors = { Color3.fromRGB(80, 255, 170), Color3.fromRGB(120, 200, 255), Color3.fromRGB(190, 120, 255) }
	for i = 1, 9 do
		local a = i / 9 * math.pi * 1.6 - 0.8
		local p = c + Vector3.new(math.cos(a) * 260, 160 + (i % 3) * 18, math.sin(a) * 260)
		local curtain = part(aurora, "Curtain", Vector3.new(140, 55, 1), CFrame.lookAt(p, c + Vector3.new(0, 160, 0)), colors[(i - 1) % 3 + 1], Enum.Material.Neon, { Transparency = 1, CanCollide = false, CanQuery = false, CanTouch = false, CastShadow = false })
		curtain:SetAttribute("Phase", i * 0.7)
	end
	aurora.Parent = summit
	summit.Parent = parent
	return summit
end

---------------------------------------------------------------- entry point
function M.build()
	-- Pass 1: dry run for region height bands
	local dry = Builder.new(false, nil):run()
	local topY = dry.summitY
	-- Clear old
	local world = workspace.World
	local old = world:FindFirstChild("Mountain")
	if old then old:Destroy() end
	local mountain = Instance.new("Model")
	mountain.Name = "Mountain"
	mountain.Parent = world
	buildMountainTerrain(dry.bands, topY)
	task.wait()
	-- Pass 2: real route
	local route = Instance.new("Model")
	route.Name = "Route"
	route.Parent = mountain
	local b = Builder.new(true, route):run()
	-- summit checkpoint (last), on the plaza edge
	b.region = M.Regions[#M.Regions]
	b.regionIndex = #M.Regions
	b:checkpoint(b.summitEntry * CFrame.new(0, 0, -8), { Summit = true, RegionComplete = true })
	buildSummit(mountain, b)
	-- Final pass: terrain renders ~2 studs above its last solid voxel, so clear every voxel whose
	-- centre is within 4 studs below (or anywhere above) each walking surface. Guarantees no
	-- terrain lumps poke through trails, pads or checkpoints.
	local T = workspace.Terrain
	for _, p in mountain:GetDescendants() do
		if p:IsA("BasePart") and p.CanCollide and (p.Name == "Trail" or p.Name == "RoutePad" or p.Name == "RegionStart"
			or p.Name == "EntryPad" or p.Name == "ExitPad" or p:HasTag("Checkpoint") or p.Name == "SummitPlaza") then
			local top = p.CFrame * CFrame.new(0, p.Size.Y / 2, 0)
			local footprint = if p.Name == "SummitPlaza" then Vector3.new(p.Size.Z, 0, p.Size.Z) else Vector3.new(p.Size.X, 0, p.Size.Z)
			if p.Name == "SummitPlaza" then
				T:FillBlock(CFrame.new(top.Position.X, p.Position.Y + 4, top.Position.Z), Vector3.new(footprint.X * 0.72, 12, footprint.Z * 0.72), Enum.Material.Air)
			else
				T:FillBlock(top * CFrame.new(0, 4, 0), Vector3.new(footprint.X, 16, footprint.Z), Enum.Material.Air)
			end
		end
	end
	-- region bands for weather/audio zones (client reads these)
	local zones = Instance.new("Folder")
	zones.Name = "RegionBands"
	for i, band in b.bands do
		local v = Instance.new("Vector3Value")
		v.Name = M.Regions[i].name
		v.Value = Vector3.new(band.min, band.max, i)
		v:SetAttribute("Weather", M.Regions[i].weather or "Clear")
		v.Parent = zones
	end
	zones.Parent = mountain
	return {
		checkpoints = b.order, summitY = b.summitY, dryTop = topY, trails = b.trailCount,
		bands = b.bands,
	}
end

return M
