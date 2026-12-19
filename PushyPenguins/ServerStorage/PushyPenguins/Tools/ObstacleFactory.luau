--[[
	ObstacleFactory (edit-time tool) - builds the prefab obstacle segment library.

	Usage (Studio command bar / MCP execute_luau, edit mode):
	  local F = require(game.ServerStorage.PushyPenguins.Tools.ObstacleFactory:Clone())
	  F.buildLibrary()                     -- (re)builds ServerStorage.PushyPenguins.ObstacleTemplates
	  F.buildCourse(names, originCFrame, parent, courseName, checkpointEvery)

	Segment conventions (local space, travel direction = -Z, entry floor top at y = 0):
	  * Model "Segment_<Id>", WorldPivot = Entry connector
	  * Attachments "Entry" (on EntryPad) and "Exit" (on ExitPad), oriented along travel
	  * Route surfaces carry attribute Step = 0 (entry pad), 1..n, n+1 (exit pad)
	  * Attributes from ObstacleDefinitions.Segments + Length, Rise, Bounds
	  * Moving parts are child Models tagged "Obstacle" (see Obstacles/Types)
--]]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

local ObstacleDefinitions = require(ReplicatedStorage.PushyPenguins.Config.ObstacleDefinitions)

local SNOW = Color3.fromRGB(236, 244, 252)
local ICE = Color3.fromRGB(165, 215, 250)
local GLACIER = Color3.fromRGB(140, 200, 240)
local WOOD = Color3.fromRGB(170, 120, 75)
local DARKWOOD = Color3.fromRGB(110, 75, 45)
local ROCK = Color3.fromRGB(125, 130, 145)
local CRYSTAL = Color3.fromRGB(170, 140, 255)
local HAZARD_WHITE = Color3.fromRGB(250, 252, 255)
local PAD_WIDTH = 16

local Factory = {}

---------------------------------------------------------------- helpers
local Builder = {}
Builder.__index = Builder

local function newBuilder(id: string)
	local model = Instance.new("Model")
	model.Name = "Segment_" .. id
	local self = setmetatable({ id = id, model = model, step = 0 }, Builder)
	local entry = self:part("EntryPad", Vector3.new(PAD_WIDTH, 2, 10), CFrame.new(0, -1, -5), SNOW, Enum.Material.Snow, "PackedSnow")
	entry:SetAttribute("Step", 0)
	local a = Instance.new("Attachment")
	a.Name = "Entry"
	a.Parent = entry
	a.WorldCFrame = CFrame.new(0, 0, 0)
	return self
end

function Builder:part(name, size, cf, color, material, surface, parent): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.CFrame = cf
	p.Anchored = true
	p.Color = color
	p.Material = material or Enum.Material.SmoothPlastic
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	if surface then
		p:SetAttribute("Surface", surface)
	end
	p.Parent = parent or self.model
	return p
end

-- Mark a part as the next surface on the intended route
function Builder:route(p: BasePart): BasePart
	self.step += 1
	p:SetAttribute("Step", self.step)
	return p
end

-- Wrap a mover part in an Obstacle model
function Builder:obstacle(name: string, typeName: string, mover: BasePart, params: { [string]: any }): Model
	local m = Instance.new("Model")
	m.Name = name
	m:SetAttribute("ObstacleType", typeName)
	for k, v in params do
		m:SetAttribute(k, v)
	end
	mover.Parent = m
	m.PrimaryPart = mover
	m.ModelStreamingMode = Enum.ModelStreamingMode.Atomic
	CollectionService:AddTag(m, "Obstacle")
	m.Parent = self.model
	return m
end

-- Attach a decoration that follows a mover
function Builder:weld(mover: BasePart, p: BasePart)
	p.Anchored = false
	p.Massless = true
	p.Parent = mover.Parent
	local w = Instance.new("WeldConstraint")
	w.Part0 = mover
	w.Part1 = p
	w.Parent = p
end

function Builder:hazard(p: BasePart, knockback: number?)
	CollectionService:AddTag(p, "Hazard")
	if knockback then
		p:SetAttribute("KnockbackSpeed", knockback)
	end
end

-- Exit pad starting at z = exitStart (negative), top at y = rise
function Builder:finish(exitStart: number, rise: number): Model
	local exitPad = self:part("ExitPad", Vector3.new(PAD_WIDTH, 2, 10), CFrame.new(0, rise - 1, exitStart - 5), SNOW, Enum.Material.Snow, "PackedSnow")
	self:route(exitPad)
	local a = Instance.new("Attachment")
	a.Name = "Exit"
	a.Parent = exitPad
	a.WorldCFrame = CFrame.new(0, rise, exitStart - 10)

	local model = self.model
	model.WorldPivot = CFrame.identity
	local info = ObstacleDefinitions.Segments[self.id]
	model:SetAttribute("SegmentId", self.id)
	if info then
		model:SetAttribute("Difficulty", info.difficulty)
		model:SetAttribute("Mechanics", table.concat(info.mechanics, ","))
		model:SetAttribute("Hazards", table.concat(info.hazards, ","))
		model:SetAttribute("RaceCompatible", info.raceCompatible)
		model:SetAttribute("CheckpointCompatible", info.checkpointCompatible)
		model:SetAttribute("Theme", info.theme)
		model:SetAttribute("EstimatedTime", info.estimatedTime)
	end
	model:SetAttribute("Length", -(exitStart - 10))
	model:SetAttribute("Rise", rise)
	local _, size = model:GetBoundingBox()
	model:SetAttribute("Bounds", size)
	return model
end

-- A row of platforms: specs = { {gap, rise, sizeX, sizeZ}, ... } starting at z = -10, y = 0
function Builder:platformRow(specs, make)
	local z, y = -10, 0
	for i, s in specs do
		local gap, rise, sx, sz = s[1], s[2], s[3], s[4]
		z -= gap
		y += rise
		local center = Vector3.new(s[5] or 0, y, z - sz / 2)
		make(i, center, sx, sz)
		z -= sz
	end
	return z, y
end

---------------------------------------------------------------- segments
local Segments = {}

function Segments.SnowySteppingStones()
	local b = newBuilder("SnowySteppingStones")
	local z, y = b:platformRow({ { 5, 0, 8, 8 }, { 6, 1, 8, 8, 3 }, { 6, 1, 8, 8, -3 }, { 7, 0, 8, 8 }, { 6, -1, 8, 8, 2 } }, function(i, c, sx, sz)
		b:route(b:part("Stone" .. i, Vector3.new(sx, 3, sz), CFrame.new(c - Vector3.new(0, 1.5, 0)), SNOW, Enum.Material.Snow, "PackedSnow"))
	end)
	return b:finish(z - 6, y)
end

function Segments.BalanceBeams()
	local b = newBuilder("BalanceBeams")
	local points = { Vector3.new(0, 0, -10), Vector3.new(5, 0, -24), Vector3.new(-5, 0, -40), Vector3.new(5, 0, -56), Vector3.new(0, 0, -68) }
	for i = 1, #points - 1 do
		local a, c = points[i], points[i + 1]
		local mid = (a + c) / 2
		local beam = b:part("Beam" .. i, Vector3.new(2.5, 1, (c - a).Magnitude + 2.5), CFrame.lookAt(mid, c) * CFrame.new(0, -0.5, 0), WOOD, Enum.Material.WoodPlanks, "Wood")
		b:route(beam)
	end
	return b:finish(-68, 0)
end

function Segments.TimedGates()
	local b = newBuilder("TimedGates")
	b:route(b:part("Path", Vector3.new(PAD_WIDTH, 2, 44), CFrame.new(0, -1, -32), SNOW, Enum.Material.Snow, "PackedSnow"))
	for i, z in { -22, -40 } do
		for _, x in { -8.5, 8.5 } do
			b:part("GatePost", Vector3.new(1.5, 10, 2), CFrame.new(x, 5, z), DARKWOOD, Enum.Material.Wood, "Wood")
		end
		b:part("GateTop", Vector3.new(18.5, 1.5, 2), CFrame.new(0, 10.75, z), DARKWOOD, Enum.Material.Wood, "Wood")
		local gate = b:part("Gate", Vector3.new(15.5, 6.5, 1.2), CFrame.new(0, 3.25, z), WOOD, Enum.Material.WoodPlanks, "Wood")
		b:obstacle("Gate" .. i, "Slider", gate, { Offset = Vector3.new(0, 7, 0), HoldA = 1.4, MoveTime = 0.6, HoldB = 2.4, Phase = (i - 1) * 1.3 })
	end
	return b:finish(-54, 0)
end

function Segments.MovingIcePlatforms()
	local b = newBuilder("MovingIcePlatforms")
	local z, y = b:platformRow({ { 4, 0, 10, 10, -10 }, { 5, 0, 10, 10, 10 } }, function(i, c, sx, sz)
		local p = b:route(b:part("IceFloe" .. i, Vector3.new(sx, 1.5, sz), CFrame.new(c - Vector3.new(0, 0.75, 0)), GLACIER, Enum.Material.Glacier, "RoughIce"))
		b:obstacle("IceFloe" .. i, "Slider", p, { Offset = Vector3.new(if i == 1 then 20 else -20, 0, 0), HoldA = 1, MoveTime = 3, HoldB = 1, Phase = 0 })
	end)
	b:part("IcyWater", Vector3.new(60, 0.5, 40), CFrame.new(0, -10, -26), Color3.fromRGB(70, 140, 200), Enum.Material.Glass).CanCollide = false
	return b:finish(z - 4, y)
end

function Segments.FloatingGlacierBlocks()
	local b = newBuilder("FloatingGlacierBlocks")
	local z, y = b:platformRow({ { 5, 0, 8, 8 }, { 5, 1, 8, 8, 2 }, { 5, -1, 8, 8, -2 }, { 5, 1, 8, 8 } }, function(i, c, sx, sz)
		local p = b:route(b:part("GlacierBlock" .. i, Vector3.new(sx, 3, sz), CFrame.new(c - Vector3.new(0, 1.5, 0)), GLACIER, Enum.Material.Glacier, "RoughIce"))
		b:obstacle("GlacierBlock" .. i, "Floater", p, { Amplitude = 1.2, Period = 3, Phase = (i - 1) * 0.25, Tilt = 3 })
	end)
	b:part("IcyWater", Vector3.new(50, 0.5, 50), CFrame.new(0, -6, -35), Color3.fromRGB(70, 140, 200), Enum.Material.Glass).CanCollide = false
	return b:finish(z - 5, y)
end

function Segments.RotatingIceDisks()
	local b = newBuilder("RotatingIceDisks")
	local z, y = b:platformRow({ { 4, 0, 16, 16 }, { 4, 0, 16, 16 } }, function(i, c, sx, _sz)
		local disk = b:part("Disk" .. i, Vector3.new(1.5, sx, sx), CFrame.new(c - Vector3.new(0, 0.75, 0)) * CFrame.Angles(0, 0, math.pi / 2), SNOW, Enum.Material.Snow, "PackedSnow")
		disk.Shape = Enum.PartType.Cylinder
		b:route(disk)
		-- a stripe so the rotation is readable
		local stripe = b:part("Stripe", Vector3.new(sx - 1, 0.1, 1.5), CFrame.new(c + Vector3.new(0, 0.02, 0)), ICE, Enum.Material.SmoothPlastic)
		stripe.CanCollide = false
		local m = b:obstacle("Disk" .. i, "Rotator", disk, { Axis = Vector3.new(1, 0, 0), Speed = if i == 1 then 30 else -36 })
		b:weld(disk, stripe)
	end)
	return b:finish(z - 4, y)
end

function Segments.SlideSprint()
	local b = newBuilder("SlideSprint")
	local A, B = Vector3.new(0, 0, -10), Vector3.new(0, -10, -50)
	local ramp = b:part("IceRamp", Vector3.new(PAD_WIDTH, 2, (B - A).Magnitude), CFrame.lookAt((A + B) / 2, B) * CFrame.new(0, -1, 0), ICE, Enum.Material.Ice, "SlipperyIce")
	b:route(ramp)
	b:route(b:part("IceRunout", Vector3.new(PAD_WIDTH, 2, 12), CFrame.new(0, -11, -56), ICE, Enum.Material.Ice, "SlipperyIce"))
	return b:finish(-70, -10)
end

function Segments.TiltingIce()
	local b = newBuilder("TiltingIce")
	local z, y = b:platformRow({ { 5, 0, 10, 10 }, { 5, 0, 10, 10 }, { 5, 0, 10, 10 } }, function(i, c, sx, sz)
		local p = b:route(b:part("TiltIce" .. i, Vector3.new(sx, 1.5, sz), CFrame.new(c - Vector3.new(0, 0.75, 0)), GLACIER, Enum.Material.Glacier, "RoughIce"))
		local fulcrum = b:part("Fulcrum", Vector3.new(2, 6, 2), CFrame.new(c - Vector3.new(0, 4.5, 0)), ROCK, Enum.Material.Slate, "Rock")
		fulcrum.CanCollide = false
		b:obstacle("TiltIce" .. i, "Oscillator", p, { Axis = Vector3.new(1, 0, 0), Amplitude = 14, Period = 4, Phase = (i - 1) / 3 })
	end)
	return b:finish(z - 5, y)
end

function Segments.AlternatingPlatforms()
	local b = newBuilder("AlternatingPlatforms")
	local z, y = b:platformRow({ { 5, 0, 8, 8 }, { 5, 0, 8, 8, 3 }, { 5, 0, 8, 8, -3 }, { 5, 0, 8, 8, 3 }, { 5, 0, 8, 8 } }, function(i, c, sx, sz)
		local p = b:route(b:part("CrystalPad" .. i, Vector3.new(sx, 1.5, sz), CFrame.new(c - Vector3.new(0, 0.75, 0)), CRYSTAL, Enum.Material.Glass, "Rock"))
		b:obstacle("CrystalPad" .. i, "Cycler", p, { Period = 6, OnTime = 4.2, WarnTime = 1.2, Phase = if i % 2 == 1 then 0 else 3 })
	end)
	return b:finish(z - 5, y)
end

function Segments.DisappearingPath()
	local b = newBuilder("DisappearingPath")
	local specs = {}
	for i = 1, 7 do
		specs[i] = { 1, 0, 10, 8 }
	end
	local z, y = b:platformRow(specs, function(i, c, sx, sz)
		local p = b:route(b:part("CrystalTile" .. i, Vector3.new(sx, 1.5, sz), CFrame.new(c - Vector3.new(0, 0.75, 0)), CRYSTAL, Enum.Material.Glass, "Rock"))
		b:obstacle("CrystalTile" .. i, "Cycler", p, { Period = 7, OnTime = 5, WarnTime = 1.5, Phase = -(i - 1) * 0.6 })
	end)
	return b:finish(z - 1, y)
end

function Segments.SnowballSlalom()
	local b = newBuilder("SnowballSlalom")
	b:route(b:part("Path", Vector3.new(PAD_WIDTH, 2, 50), CFrame.new(0, -1, -35), SNOW, Enum.Material.Snow, "PackedSnow"))
	for i, z in { -24, -44 } do
		local dir = if i == 1 then 1 else -1
		local center = Vector3.new(0, 2.5, z)
		local lane = b:part("Lane", Vector3.new(1, 1, 34), CFrame.lookAt(center, center + Vector3.new(dir, 0, 0)), HAZARD_WHITE)
		lane.Transparency = 1
		lane.CanCollide = false
		lane.CanQuery = false
		lane.CanTouch = false
		b:obstacle("SnowballLane" .. i, "SnowballLane", lane, { Interval = if i == 1 then 2.6 else 2.2, Speed = 16, Radius = 2.5, Phase = i * 0.7 })
		-- lane markings (shape cue, not only color)
		for _, off in { -3, 3 } do
			local mark = b:part("LaneMark", Vector3.new(PAD_WIDTH, 0.1, 0.6), CFrame.new(0, 0.05, z + off), Color3.fromRGB(255, 150, 60), Enum.Material.SmoothPlastic)
			mark.CanCollide = false
		end
	end
	return b:finish(-60, 0)
end

function Segments.SwingingSnowballs()
	local b = newBuilder("SwingingSnowballs")
	b:route(b:part("Bridge", Vector3.new(6, 1.5, 48), CFrame.new(0, -0.75, -34), WOOD, Enum.Material.WoodPlanks, "Wood"))
	for i, z in { -22, -34, -46 } do
		for _, x in { -9, 9 } do
			b:part("Post", Vector3.new(1.2, 17, 1.2), CFrame.new(x, 6.5, z), DARKWOOD, Enum.Material.Wood).CanCollide = false
		end
		b:part("CrossBeam", Vector3.new(19.2, 1.2, 1.2), CFrame.new(0, 15.6, z), DARKWOOD, Enum.Material.Wood).CanCollide = false
		local pivot = b:part("Pivot", Vector3.new(1, 1, 1), CFrame.new(0, 15, z), DARKWOOD)
		pivot.Transparency = 1
		pivot.CanCollide = false
		pivot.CanQuery = false
		local model = b:obstacle("Pendulum" .. i, "Oscillator", pivot, { Axis = Vector3.new(0, 0, 1), Amplitude = 55, Period = 3.2, Phase = (i - 1) / 3 })
		local rope = b:part("Rope", Vector3.new(0.4, 10, 0.4), CFrame.new(0, 10, z), Color3.fromRGB(200, 180, 140), Enum.Material.Fabric, nil, model)
		rope.CanCollide = false
		rope.CanQuery = false
		b:weld(pivot, rope)
		local ball = b:part("Snowball", Vector3.one * 5.6, CFrame.new(0, 3, z), HAZARD_WHITE, Enum.Material.Snow, nil, model)
		ball.Shape = Enum.PartType.Ball
		ball.CanCollide = false
		b:weld(pivot, ball)
		b:hazard(ball, 45)
	end
	return b:finish(-58, 0)
end

function Segments.RotatingBeams()
	local b = newBuilder("RotatingBeams")
	for i, zc in { -23, -49 } do
		local floor = b:part("Arena" .. i, Vector3.new(2, 26, 26), CFrame.new(0, -1, zc) * CFrame.Angles(0, 0, math.pi / 2), SNOW, Enum.Material.Snow, "PackedSnow")
		floor.Shape = Enum.PartType.Cylinder
		b:route(floor)
		local hub = b:part("Hub", Vector3.new(2.5, 4, 2.5), CFrame.new(0, 2, zc), DARKWOOD, Enum.Material.Wood, "Wood")
		local model = b:obstacle("Sweeper" .. i, "Rotator", hub, { Axis = Vector3.new(0, 1, 0), Speed = if i == 1 then 80 else -100 })
		local arm = b:part("SweeperLog", Vector3.new(23, 1.4, 1.4), CFrame.new(0, 1.1, zc), WOOD, Enum.Material.Wood, nil, model)
		arm.CanCollide = false
		b:weld(hub, arm)
		b:hazard(arm, 36)
	end
	return b:finish(-62, 0)
end

function Segments.IcicleCorridor()
	local b = newBuilder("IcicleCorridor")
	b:route(b:part("Floor", Vector3.new(12, 2, 50), CFrame.new(0, -1, -35), SNOW, Enum.Material.Snow, "PackedSnow"))
	for _, x in { -6.5, 6.5 } do
		b:part("CaveWall", Vector3.new(1, 19, 50), CFrame.new(x, 8.5, -35), ROCK, Enum.Material.Slate, "Rock")
	end
	local roof = b:part("CaveRoof", Vector3.new(14, 1.5, 50), CFrame.new(0, 18.75, -35), ROCK, Enum.Material.Slate, "Rock")
	roof.CastShadow = false
	for i, z in { -18, -26, -34, -42, -50 } do
		local x = if i % 2 == 1 then -2.5 else 2.5
		local icicle = b:part("Icicle", Vector3.new(1.8, 4, 1.8), CFrame.new(x, 16, z), ICE, Enum.Material.Glacier)
		icicle.CanCollide = false
		local model = b:obstacle("Icicle" .. i, "Icicle", icicle, { Period = 3.5, HangTime = 1.8, WarnTime = 0.9, Drop = 14, Phase = (i - 1) * 0.7 })
		b:hazard(icicle, 30)
		local marker = b:part("Marker", Vector3.new(0.2, 5, 5), CFrame.new(x, 0.1, z) * CFrame.Angles(0, 0, math.pi / 2), Color3.fromRGB(255, 120, 60), Enum.Material.Neon, nil, model)
		marker.Shape = Enum.PartType.Cylinder
		marker.CanCollide = false
		marker.CanQuery = false
		marker.Transparency = 1
	end
	return b:finish(-60, 0)
end

function Segments.WindBridge()
	local b = newBuilder("WindBridge")
	b:route(b:part("NarrowBridge", Vector3.new(4, 1.5, 50), CFrame.new(0, -0.75, -35), WOOD, Enum.Material.WoodPlanks, "Wood"))
	for z = -14, -56, -14 do
		local pole = b:part("FlagPole", Vector3.new(0.4, 7, 0.4), CFrame.new(-2.3, 3.5, z), Color3.fromRGB(240, 240, 240), Enum.Material.Metal)
		pole.CanCollide = false
	end
	local center = Vector3.new(0, 6, -35)
	local zone = b:part("WindZone", Vector3.new(50, 14, 30), CFrame.lookAt(center, center + Vector3.xAxis), Color3.fromRGB(200, 230, 255))
	zone.Transparency = 1
	zone.CanCollide = false
	zone.CanQuery = false
	zone.CanTouch = false
	b:obstacle("Crosswind", "Wind", zone, { Strength = 160, GustPeriod = 5, GustOn = 2, WarnTime = 1.2, Phase = 0 })
	return b:finish(-60, 0)
end

function Segments.RotatingLogs()
	local b = newBuilder("RotatingLogs")
	local function log(i, zc, speed)
		local l = b:part("Log" .. i, Vector3.new(20, 4, 4), CFrame.new(0, -2, zc) * CFrame.Angles(0, math.pi / 2, 0), WOOD, Enum.Material.Wood, "Wood")
		l.Shape = Enum.PartType.Cylinder
		b:route(l)
		b:obstacle("Log" .. i, "Rotator", l, { Axis = Vector3.new(1, 0, 0), Speed = speed })
	end
	log(1, -20, 120)
	b:route(b:part("RestStone", Vector3.new(6, 2, 6), CFrame.new(0, -1, -33), ROCK, Enum.Material.Slate, "Rock"))
	log(2, -46, -140)
	return b:finish(-56, 0)
end

---------------------------------------------------------------- high-altitude segments (wind & ice)
-- These take (length, hard) so they can be built to fit an exact gap on the mountain route.
local WINDCOL = Color3.fromRGB(200, 230, 255)
local FLAG_RED = Color3.fromRGB(235, 90, 80)
local NEON_BLUE = Color3.fromRGB(120, 220, 255)

function Builder:windZone(name: string, center: Vector3, size: Vector3, lookDir: Vector3, params): Model
	local up = if math.abs(lookDir.Unit:Dot(Vector3.yAxis)) > 0.99 then Vector3.zAxis else Vector3.yAxis
	local zone = self:part(name .. "Zone", size, CFrame.lookAt(center, center + lookDir, up), WINDCOL)
	zone.Transparency = 1; zone.CanCollide = false; zone.CanQuery = false; zone.CanTouch = false
	return self:obstacle(name, "Wind", zone, params)
end

-- Segment sign: a SignTool board on two posts standing just OUTSIDE the entry pad (never over the
-- path), facing along the segment (-Z, the way the course heads), readable from both sides.
-- `cf` is kept for compatibility; only its Z is used when there is no EntryPad.
function Builder:sign(text: string, cf: CFrame)
	local SignTool = require(script.Parent.SignTool)
	local title, sub = text:match("^(.-):%s*(.+)$")
	local m = SignTool.build({ title = title or text, subtitle = sub and (sub:sub(1, 1):upper() .. sub:sub(2)) })
	m.Name = "SegmentSign"
	local pad = self.model:FindFirstChild("EntryPad")
	local board = m:FindFirstChild("Board") :: BasePart
	local x, y, z
	if pad then
		x = pad.Position.X + pad.Size.X / 2 + board.Size.X / 2 + 1.5
		y = pad.Position.Y + pad.Size.Y / 2
		z = pad.Position.Z
	else
		x, y, z = 10, 0, cf.Position.Z
	end
	m:PivotTo(CFrame.new(x, y, z)) -- Front face looks down -Z, the way the course (and the village) lies
	-- posts reach 8 studs below the pad so the sign never looks like it floats
	for _, p in m:GetChildren() do
		if p.Name == "Post" then p.Size += Vector3.new(0, 6, 0); p.CFrame *= CFrame.new(0, -3, 0) end
		if p:IsA("BasePart") then p.CanCollide = false end
	end
	m.Parent = self.model
	return board
end

-- evenly spaced pads across the middle of a segment: returns centres (z) and the actual gap
local function spread(length: number, size: number, targetGap: number): ({ number }, number)
	local middle = length - 20
	local n = math.max(1, math.floor((middle - targetGap) / (size + targetGap)))
	local gap = (middle - n * size) / (n + 1)
	local zs = {}
	for k = 1, n do zs[k] = -10 - gap * k - size * (k - 0.5) end
	return zs, gap
end

-- GALE STEPS: small pads, crosswinds that alternate sides. Ice walls on some pads are shelters.
function Segments.GaleSteps(length: number?, hard: boolean?)
	local L = length or 70
	local b = newBuilder("GaleSteps")
	local size = 5
	local zs, _gap = spread(L, size, if hard then 7 else 6)
	for k, z in zs do
		local x = if k % 2 == 0 then 1.5 else -1.5
		local pad = b:route(b:part("GalePad" .. k, Vector3.new(size, 2, size), CFrame.new(x, -1, z), ICE, Enum.Material.Glacier, if hard then "RoughIce" else "Rock"))
		b:part("PadPillar" .. k, Vector3.new(size - 1.5, 30, size - 1.5), CFrame.new(x, -17, z), GLACIER, Enum.Material.Glacier)
		_ = pad
		-- every other pad gets a shelter wall, alternating which side it guards
		if k % 2 == 1 then
			local side = if (k // 2) % 2 == 0 then 1 else -1
			local wall = b:part("ShelterWall" .. k, Vector3.new(0.8, 3.6, size), CFrame.new(x + side * (size / 2 + 0.4), 1.8, z), Color3.fromRGB(215, 240, 255), Enum.Material.Ice)
			wall.Transparency = 0.25
			CollectionService:AddTag(wall, "WindShelter")
		end
		-- windsock poles both sides
		for _, s in { -1, 1 } do
			local pole = b:part("SockPole", Vector3.new(0.3, 6, 0.3), CFrame.new(s * 7, 2, z), Color3.fromRGB(240, 240, 240), Enum.Material.Metal)
			pole.CanCollide = false
			b:part("Sock", Vector3.new(0.6, 0.8, 1.6), CFrame.new(s * 7, 4.6, z - 0.9), FLAG_RED, Enum.Material.Fabric).CanCollide = false
		end
	end
	local midZ = -L / 2
	local period = if hard then 5 else 6
	local common = { GustPeriod = period, GustOn = if hard then 2.2 else 1.8, WarnTime = if hard then 1.0 else 1.2, Strength = if hard then 150 else 120 }
	local pA = table.clone(common); pA.Phase = 0
	local pB = table.clone(common); pB.Phase = period / 2
	b:windZone("GaleFromLeft", Vector3.new(0, 6, midZ), Vector3.new(44, 16, L - 18), Vector3.xAxis, pA)
	b:windZone("GaleFromRight", Vector3.new(0, 6, midZ), Vector3.new(44, 16, L - 18), -Vector3.xAxis, pB)
	b:sign(if hard then "SUMMIT GALES" else "GALE STEPS", CFrame.new(-6, 4, -8))
	return b:finish(-(L - 10), 0)
end

-- UPDRAFT LEAP: snow vents blast you up to floating ledges. Vent A is steady, vent B gusts.
function Segments.UpdraftLeap(length: number?, hard: boolean?)
	local L = length or 66
	local b = newBuilder("UpdraftLeap")
	local zEnd = -(L - 10)
	-- spread the 4 pieces (ventA, ledge1, ventB, ledge2) across the middle, leaving a last hop to the exit
	local unit = (L - 20 - 8) / 4
	local zA = -10 - unit * 0.5
	local z1 = -10 - unit * 1.5
	local zB = -10 - unit * 2.5
	local z2 = -10 - unit * 3.5
	local ledge = math.min(8, unit - 1)
	local function vent(name, z, top, params)
		local base = -14
		b:part(name .. "Spire", Vector3.new(7, 40, 7), CFrame.new(0, base - 20.5, z), ROCK, Enum.Material.Slate)
		local grate = b:part(name .. "Grate", Vector3.new(1, 8, 8), CFrame.new(0, base, z) * CFrame.Angles(0, 0, math.pi / 2), Color3.fromRGB(60, 70, 90), Enum.Material.DiamondPlate)
		grate.Shape = Enum.PartType.Cylinder
		local rim = b:part(name .. "Rim", Vector3.new(0.6, 8.8, 8.8), CFrame.new(0, base + 0.5, z) * CFrame.Angles(0, 0, math.pi / 2), NEON_BLUE, Enum.Material.Neon)
		rim.Shape = Enum.PartType.Cylinder; rim.CanCollide = false
		local h = top - base
		local center = Vector3.new(0, base + h / 2, z)
		b:windZone(name, center, Vector3.new(9, 9, h), Vector3.yAxis, params)
	end
	vent("VentA", zA, 22, { Mode = "Steady", Strength = 215, StreakRate = 45 })
	b:route(b:part("CloudLedge1", Vector3.new(9, 2, ledge), CFrame.new(0, 15, z1), Color3.fromRGB(245, 250, 255), Enum.Material.Snow, "PackedSnow")):SetAttribute("Assisted", true)
	vent("VentB", zB, 34, { Mode = "Gust", Strength = if hard then 230 else 240, GustPeriod = 4, GustOn = if hard then 2.0 else 2.6, WarnTime = 1.0, Phase = 0, StreakRate = 70 })
	b:route(b:part("CloudLedge2", Vector3.new(9, 2, ledge), CFrame.new(0, 27, z2), Color3.fromRGB(245, 250, 255), Enum.Material.Snow, "PackedSnow")):SetAttribute("Assisted", true)
	b:sign("UPDRAFT LEAP: jump into the vents!", CFrame.new(-6, 4, -8))
	return b:finish(zEnd, 0)
end

-- CRUMBLE RUN: cracked ice tiles break a moment after you land, into a pulsing headwind.
function Segments.CrumbleRun(length: number?, hard: boolean?)
	local L = length or 84
	local b = newBuilder("CrumbleRun")
	local size = if hard then 5 else 6
	local zs = spread(L, size, if hard then 4 else 3)
	for k, z in zs do
		local x = math.sin(k * 1.3) * 2.5
		local tile = b:route(b:part("CrackedIce" .. k, Vector3.new(size, 1.4, size), CFrame.new(x, -0.7, z), Color3.fromRGB(175, 225, 245), Enum.Material.Glacier, "RoughIce"))
		CollectionService:AddTag(tile, "Crumble")
		tile:SetAttribute("CrumbleDelay", if hard then 0.35 else 0.5)
		tile:SetAttribute("Respawn", if hard then 3 else 3.5)
	end
	b:windZone("Headwind", Vector3.new(0, 6, -L / 2), Vector3.new(30, 16, L - 18), Vector3.zAxis, { GustPeriod = 4, GustOn = 1.5, WarnTime = 1.0, Phase = 0, Strength = if hard then 90 else 60 })
	b:sign("CRACKED ICE: keep moving!", CFrame.new(-6, 4, -8))
	return b:finish(-(L - 10), 0)
end

-- WEATHERVANE SPIN: pillars under a wind that sweeps around like a clock hand. The floating
-- arrow always points where the wind is blowing - hop when it points the way you're going.
function Segments.WeathervaneSpin(length: number?, hard: boolean?)
	local L = length or 68
	local b = newBuilder("WeathervaneSpin")
	local size = if hard then 5 else 6
	local zs = spread(L, size, if hard then 8 else 7)
	for k, z in zs do
		local x = (if k % 2 == 0 then 1 else -1) * (if hard then 3 else 2)
		b:route(b:part("VanePillar" .. k, Vector3.new(size, 2, size), CFrame.new(x, -1, z), ROCK, Enum.Material.Slate, "Rock"))
		b:part("VanePillarBody" .. k, Vector3.new(size - 1, 34, size - 1), CFrame.new(x, -19, z), ROCK, Enum.Material.Slate)
	end
	local center = Vector3.new(0, 7, -L / 2)
	local m = b:windZone("SpinningGale", center, Vector3.new(L - 16, 18, L - 16), -Vector3.zAxis, { Mode = "Rotate", RotateSpeed = if hard then 45 else 36, Strength = if hard then 120 else 95, StreakRate = 50 })
	local zone = m.PrimaryPart
	-- weathervane arrow welded to the zone: shaft, diamond head toward the zone's LookVector, tail fin
	local arrowY = 9
	local shaft = b:part("VaneShaft", Vector3.new(0.8, 0.8, 8), zone.CFrame * CFrame.new(0, arrowY, 0), Color3.fromRGB(255, 160, 70), Enum.Material.Neon)
	local head = b:part("VaneHead", Vector3.new(2.6, 0.8, 2.6), zone.CFrame * CFrame.new(0, arrowY, -4.6) * CFrame.Angles(0, math.rad(45), 0), Color3.fromRGB(255, 160, 70), Enum.Material.Neon)
	local fin = b:part("VaneFin", Vector3.new(0.3, 2.4, 2.6), zone.CFrame * CFrame.new(0, arrowY, 4.2), Color3.fromRGB(255, 220, 140), Enum.Material.Neon)
	for _, p in { shaft, head, fin } do p.CanCollide = false; p.CanQuery = false; p.CanTouch = false; b:weld(zone, p) end
	b:sign("WEATHERVANE: follow the arrow", CFrame.new(-6, 4, -8))
	return b:finish(-(L - 10), 0)
end

Factory.Segments = Segments

---------------------------------------------------------------- library + course
function Factory.buildLibrary(): Folder
	local root = ServerStorage:FindFirstChild("PushyPenguins") or Instance.new("Folder")
	root.Name = "PushyPenguins"
	root.Parent = ServerStorage
	local old = root:FindFirstChild("ObstacleTemplates")
	if old then
		old:Destroy()
	end
	local folder = Instance.new("Folder")
	folder.Name = "ObstacleTemplates"
	for id, builder in Segments do
		local model = builder()
		model.Parent = folder
	end
	folder.Parent = root
	return folder
end

local function exitCFrame(segment: Model): CFrame
	local exit = segment:FindFirstChild("Exit", true) :: Attachment
	return exit.WorldCFrame
end

-- Chain templates by connectors. Adds a checkpoint pad on the exit pad of every Nth segment.
function Factory.buildCourse(names: { string }, origin: CFrame, parent: Instance, courseName: string, checkpointEvery: number?, region: string?): Model
	local templates = ServerStorage.PushyPenguins.ObstacleTemplates
	local course = Instance.new("Model")
	course.Name = courseName
	local cursor = origin
	local order = 1
	local function checkpointAt(cf: CFrame)
		local pad = Instance.new("Part")
		pad.Name = "Checkpoint" .. order
		pad.Size = Vector3.new(8, 0.6, 8)
		pad.CFrame = cf * CFrame.new(0, 0.3, 0)
		pad.Anchored = true
		pad.Material = Enum.Material.Neon
		pad.Color = Color3.fromRGB(90, 170, 255)
		pad:SetAttribute("Surface", "PackedSnow")
		pad:SetAttribute("CheckpointId", courseName .. "_" .. order)
		pad:SetAttribute("Course", courseName)
		pad:SetAttribute("Order", order)
		pad:SetAttribute("Region", region or courseName)
		CollectionService:AddTag(pad, "Checkpoint")
		pad.Parent = course
		order += 1
	end
	checkpointAt(origin * CFrame.new(0, 0, -5))
	for i, name in names do
		local template = templates:FindFirstChild("Segment_" .. name)
		assert(template, "Unknown segment " .. name)
		local segment = template:Clone()
		segment.Name = string.format("%02d_%s", i, name)
		segment:PivotTo(cursor)
		segment.Parent = course
		cursor = exitCFrame(segment)
		if checkpointEvery and i % checkpointEvery == 0 and i < #names then
			checkpointAt(cursor * CFrame.new(0, 0, 5))
		end
	end
	checkpointAt(cursor * CFrame.new(0, 0, 5))
	course.Parent = parent
	return course
end

return Factory
