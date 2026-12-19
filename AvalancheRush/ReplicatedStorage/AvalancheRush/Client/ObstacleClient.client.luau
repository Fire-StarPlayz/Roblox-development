--!strict
--[[
	ObstacleClient (client) - Milestone 3.
	Animates every "AR_Obstacle" model locally from synced server time (no motion replication),
	drives telegraph glows, detects hits on YOUR penguin (math overlap, not Touched) and fires the
	slide controller's Knockback bindable. Publishes live hazard volumes to RaceRegistry.hazards so
	NPC sliders can dodge / get bonked too. Only obstacles within ANIMATE_RANGE are updated.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local AR = ReplicatedStorage:WaitForChild("AvalancheRush")
local Kinematics = require(AR.Shared.Kinematics)
local ObstacleTypes = require(AR.Shared.ObstacleTypes)
local CourseVariation = require(AR.Shared.CourseVariation)
local HIDDEN = CFrame.new(0, -60, 0) -- obstacles left out this round sink out of sight
local CourseRoute = require(AR.Shared.CourseRoute)
local RaceRegistry = require(AR.Client.RaceRegistry) :: any

local player = Players.LocalPlayer
local route = CourseRoute.load(workspace:GetAttribute("CourseId") or "TestCourse")
local ANIMATE_RANGE = 450
local ROOT_RADIUS = 1.3
local WARN_ON = Color3.fromRGB(255, 70, 70)
local WARN_OFF = Color3.fromRGB(120, 200, 255)

type Hatch = { model: Model, doorL: BasePart, doorR: BasePart, frame: CFrame, half: number, open: number, key: string }
type Entry = {
	model: Model, def: any, params: { [string]: any }, base: CFrame, mover: BasePart,
	followers: { { part: BasePart, offset: CFrame } }, warning: BasePart?, ball: boolean,
	hazard: { cf: CFrame, size: Vector3, ball: boolean, active: boolean, def: any },
	hatches: { Hatch }?,
}

---------------------------------------------------------------- snowball hatches (visual only)
-- Each roller gets a metal hatch where it pops out of the snow (From) and one where it drops back in (To).
-- The doors swing open just before the ball appears / arrives and close after. Purely cosmetic and
-- client-local: CanCollide/CanQuery/CanTouch off, so the simulation and hit tests are unchanged.
local hatchFolder = Instance.new("Folder")
hatchFolder.Name = "SnowballHatches"
hatchFolder.Parent = workspace
local STEEL = Color3.fromRGB(120, 135, 155)
local RIM = Color3.fromRGB(255, 170, 60)

local function hatchPart(parent: Instance, name: string, size: Vector3, cf: CFrame, color: Color3, mat: Enum.Material, shape: Enum.PartType?): Part
	local p = Instance.new("Part")
	if shape then
		p.Shape = shape
	end
	p.Name, p.Size, p.CFrame, p.Color, p.Material = name, size, cf, color, mat
	p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch, p.CastShadow = true, false, false, false, false
	p.TopSurface, p.BottomSurface = Enum.SurfaceType.Smooth, Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

-- frame: on the snow, Y = surface normal, X = across the slide, Z = along it
local function buildHatch(frame: CFrame, radius: number): Hatch
	local m = Instance.new("Model")
	m.Name = "Hatch"
	local half = radius + 0.8
	-- dark hole (seen when the doors are open), orange rim so it reads as a launcher, not a pit
	hatchPart(m, "Hole", Vector3.new(0.3, half * 2, half * 2), frame * CFrame.new(0, 0.1, 0) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(25, 30, 40), Enum.Material.SmoothPlastic, Enum.PartType.Cylinder)
	hatchPart(m, "Rim", Vector3.new(0.24, half * 2 + 1.6, half * 2 + 1.6), frame * CFrame.new(0, 0.04, 0) * CFrame.Angles(0, 0, math.rad(90)), RIM, Enum.Material.SmoothPlastic, Enum.PartType.Cylinder)
	local doorL = hatchPart(m, "DoorL", Vector3.new(half, 0.35, half * 2), frame, STEEL, Enum.Material.DiamondPlate)
	local doorR = hatchPart(m, "DoorR", Vector3.new(half, 0.35, half * 2), frame, STEEL, Enum.Material.DiamondPlate)
	m.Parent = hatchFolder
	return { model = m, doorL = doorL, doorR = doorR, frame = frame, half = half, open = -1, key = "" }
end

-- open: 0 = shut flat, 1 = both doors swung up ~110 degrees (hinged at the outer edges)
local function poseHatch(h: Hatch, open: number)
	if math.abs(open - h.open) < 0.01 then
		return
	end
	h.open = open
	local a = math.rad(110) * open
	local y = 0.3
	h.doorL.CFrame = h.frame * CFrame.new(-h.half, y, 0) * CFrame.Angles(0, 0, a) * CFrame.new(h.half / 2, 0, 0)
	h.doorR.CFrame = h.frame * CFrame.new(h.half, y, 0) * CFrame.Angles(0, 0, -a) * CFrame.new(-h.half / 2, 0, 0)
end

local function hatchFrame(d: number, lat: number): CFrame
	local pos, _, up, right = route:sample(d)
	return CFrame.fromMatrix(pos + right * lat, right, up)
end

-- (re)place a roller's two hatches for this round's parameters (CourseVariation can mirror lanes)
local function placeHatches(e: Entry, params: { [string]: any })
	local key = string.format("%.1f|%.1f|%.1f|%.1f|%.2f", params.From, params.To, params.Lateral, params.Weave, params.Period)
	if e.hatches and e.hatches[1].key == key then
		return
	end
	if e.hatches then
		for _, h in e.hatches do
			h.model:Destroy()
		end
	end
	local r = params.Radius
	local latFrom = params.Lateral
	local latTo = params.Lateral + params.Weave * math.sin(params.Period * 1.3)
	local a = buildHatch(hatchFrame(params.From, latFrom), r)
	local b = buildHatch(hatchFrame(params.To, latTo), r)
	a.key, b.key = key, key
	e.hatches = { a, b }
end

-- door opening for the From hatch (ball appears at the start of the cycle) and To hatch (ball drops at the end)
local function hatchOpen(params: { [string]: any }, t: number): (number, number)
	local c = Kinematics.cycle(t, params.Period, params.Phase)
	local frac = c / params.Period
	local lead = 0.5 / params.Period -- doors start opening half a second early
	local function ramp(x: number) return math.clamp(x, 0, 1) end
	-- From: opens over the last `lead` of the previous cycle, stays open while the ball climbs out, then shuts
	local openFrom = if frac > 1 - lead then ramp((frac - (1 - lead)) / lead) else ramp(1 - (frac - 0.08) / 0.06)
	-- To: opens as the ball approaches the end, shuts just after it has dropped in (start of next cycle)
	local openTo = if frac > 0.5 then ramp((frac - (0.94 - lead)) / lead) else ramp(1 - frac / 0.05)
	return openFrom, openTo
end

---------------------------------------------------------------- canyon snowball bridges (visual only, 2026-12-18)
-- In canyons (tall walls on both sides) a hatch in the floor looks odd, so there the roller gets a
-- wooden bridge spanning the canyon with a snow tunnel in each wall: a snowball rolls out of a tunnel,
-- waits on the bridge, rolls off the open front edge, drops onto the slide (snow puff) and the real
-- roller takes over from there. At the end of its run the ball bursts into a puff instead of sinking.
-- The real roller's pose/hits are unchanged; only how its first and last moments LOOK is replaced
-- (it is hidden while it would be rising out of / sinking into the snow).
local BRIDGE_H = 18 -- deck surface above the slide (penguins pass well underneath)
local WOOD = Color3.fromRGB(150, 100, 60)
local SNOWCAP = Color3.fromRGB(245, 250, 255)
local FALL, ROLL_OFF, REST, ROLL_IN = 0.6, 0.35, 0.4, 1.2
local bridges: { [string]: any } = {}
local wallRay = RaycastParams.new()
wallRay.FilterType = Enum.RaycastFilterType.Exclude
wallRay.RespectCanCollide = true

-- canyon walls are course Decor parts named "CanyonWall" (CanQuery off, so rays can't see them):
-- find the nearest one on each side of this route point and return the distance to its inner face
local function wallSpan(pos: Vector3, fwd: Vector3, up: Vector3, right: Vector3, _exclude: { Instance }): (number?, number?)
	local decor = workspace:FindFirstChild("World")
	decor = decor and decor:FindFirstChild(workspace:GetAttribute("CourseId") or "GreatAvalanche")
	decor = decor and decor:FindFirstChild("Decor")
	if not decor then
		return nil, nil
	end
	local best: { [number]: number } = {}
	for _, p in decor:GetDescendants() do
		if p:IsA("BasePart") and p.Name == "CanyonWall" then
			local rel = p.Position - pos
			local along = rel:Dot(fwd)
			local lat = rel:Dot(right)
			local halfAlong = math.max(p.Size.Z, p.Size.X) / 2
			local top = rel:Dot(up) + p.Size.Y / 2
			if math.abs(along) < halfAlong + 4 and math.abs(lat) < 120 and top > BRIDGE_H + 6 then
				local side = if lat > 0 then 1 else -1
				local inner = math.abs(lat) - math.min(p.Size.X, p.Size.Z) / 2
				if not best[side] or inner < best[side] then
					best[side] = inner
				end
			end
		end
	end
	return best[1], best[-1]
end

local function buildBridge(pos: Vector3, fwd: Vector3, up: Vector3, right: Vector3, rd: number, ld: number): any
	local m = Instance.new("Model")
	m.Name = "SnowballBridge"
	local span = rd + ld
	local centre = pos + right * ((rd - ld) / 2) + up * BRIDGE_H
	local function at(v: Vector3): CFrame
		return CFrame.fromMatrix(v, right, up) -- X across the canyon, Y up
	end
	hatchPart(m, "Deck", Vector3.new(span + 6, 1.2, 14), at(centre - up * 1.1), WOOD, Enum.Material.WoodPlanks)
	hatchPart(m, "SnowCap", Vector3.new(span + 6, 0.5, 14.4), at(centre - up * 0.25), SNOWCAP, Enum.Material.Snow)
	for _, s in { -1, 1 } do
		hatchPart(m, "Beam", Vector3.new(span + 6, 1, 1), at(centre - up * 2.2 + fwd * s * 5.5), WOOD, Enum.Material.Wood)
	end
	-- railing on the uphill side only: the snowballs roll off the open downhill edge
	hatchPart(m, "Rail", Vector3.new(span + 6, 0.5, 0.5), at(centre + up * 2.4 - fwd * 6.7), WOOD, Enum.Material.Wood)
	local n = math.max(1, math.floor(span / 8))
	for i = 0, n do
		hatchPart(m, "Post", Vector3.new(0.5, 2.6, 0.5), at(centre + right * (-span / 2 + i * span / n) + up * 1.2 - fwd * 6.7), WOOD, Enum.Material.Wood)
	end
	hatchPart(m, "FlagPole", Vector3.new(0.3, 6, 0.3), at(centre + up * 3 - fwd * 6.7), WOOD, Enum.Material.Wood)
	hatchPart(m, "Flag", Vector3.new(3, 1.8, 0.15), at(centre + up * 5.1 - fwd * 6.7 + right * 1.6), RIM, Enum.Material.SmoothPlastic)
	-- snow tunnels in both canyon walls (where the snowballs come from)
	for _, s in { -1, 1 } do
		local d = if s == 1 then rd else ld
		local mouth = pos + right * s * (d - 0.2) + up * (BRIDGE_H + 6.5)
		hatchPart(m, "Tunnel", Vector3.new(0.6, 15, 15), at(mouth), Color3.fromRGB(35, 40, 55), Enum.Material.SmoothPlastic, Enum.PartType.Cylinder)
		hatchPart(m, "TunnelRim", Vector3.new(0.4, 17, 17), at(mouth + right * s * 0.25), SNOWCAP, Enum.Material.Snow, Enum.PartType.Cylinder)
	end
	m.Parent = hatchFolder
	return { model = m, pos = pos, fwd = fwd, up = up, right = right, rd = rd, ld = ld }
end

local function makePuff(): (Part, ParticleEmitter)
	local p = hatchPart(hatchFolder, "SnowPuff", Vector3.one, CFrame.new(), Color3.new(1, 1, 1), Enum.Material.SmoothPlastic)
	p.Transparency = 1
	local em = Instance.new("ParticleEmitter")
	em.Rate = 0
	em.Texture = "rbxasset://textures/particles/smoke_main.dds"
	em.Color = ColorSequence.new(Color3.new(1, 1, 1))
	em.LightEmission = 0.2
	em.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 2.5), NumberSequenceKeypoint.new(1, 6) })
	em.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.05), NumberSequenceKeypoint.new(1, 1) })
	em.Lifetime = NumberRange.new(0.5, 0.9)
	em.Speed = NumberRange.new(8, 20)
	em.SpreadAngle = Vector2.new(180, 180)
	em.Acceleration = Vector3.new(0, -25, 0)
	em.Drag = 3
	em.Parent = p
	return p, em
end

-- decide once (when near enough that the canyon walls have streamed in): bridge in canyons, hatches elsewhere
local function decideStyle(e: any, params: { [string]: any })
	local dB = params.From + (params.To - params.From) * 0.06
	local dBr = dB - 12
	local pos, fwd, up, right = route:sample(dBr)
	local ex: { Instance } = { e.model.Parent, hatchFolder }
	local npc = workspace:FindFirstChild("NpcSliders")
	if npc then
		table.insert(ex, npc)
	end
	for _, pl in Players:GetPlayers() do
		if pl.Character then
			table.insert(ex, pl.Character)
		end
	end
	local rd, ld = wallSpan(pos, fwd, up, right, ex)
	if not rd or not ld or rd + ld < 24 then
		e.style = "hatch"
		return
	end
	local bkey = tostring(math.floor(dBr / 6 + 0.5))
	local b = bridges[bkey] or buildBridge(pos, fwd, up, right, rd, ld)
	bridges[bkey] = b
	e.style = "bridge"
	if e.hatches then
		for _, h in e.hatches do
			h.model:Destroy()
		end
		e.hatches = nil
	end
	local decoy = hatchPart(hatchFolder, "BridgeBall", e.mover.Size, CFrame.new(), e.mover.Color, e.mover.Material, Enum.PartType.Ball)
	decoy.CastShadow = true
	local puff, emitter = makePuff()
	e.bridge = { b = b, key = "", decoy = decoy, puff = puff, emitter = emitter, lastC = -1 }
end

-- per round (CourseVariation may mirror the lane): where this ball rests, leaves the deck and lands
local function layoutBall(st: any, params: { [string]: any })
	local key = string.format("%.1f|%.1f|%.1f|%.1f|%.2f", params.From, params.To, params.Lateral, params.Weave, params.Period)
	if st.key == key then
		return
	end
	st.key = key
	local P, r, b = params.Period, params.Radius, st.b
	local dB = params.From + (params.To - params.From) * 0.06
	local pB, _, upB, rightB = route:sample(dB)
	local latB = params.Lateral + params.Weave * math.sin(0.06 * P * 1.3)
	st.Bc = pB + rightB * latB + upB * r -- the real roller's centre at hand-off
	local lat = math.clamp(latB, -(b.ld - r - 1), b.rd - r - 1)
	st.rest = b.pos + b.right * lat + b.up * (BRIDGE_H + r)
	st.E = st.rest + b.fwd * 8 -- just past the open front edge
	local side = if lat >= (b.rd - b.ld) / 2 then 1 else -1
	st.wallEnd = b.pos + b.right * side * ((if side == 1 then b.rd else b.ld) - 0.5) + b.up * (BRIDGE_H + r)
	st.r = r
	st.rollIn = P > FALL + ROLL_OFF + REST + ROLL_IN + 1
end

-- returns whether the real roller should be visible this frame
local function updateBridge(e: any, params: { [string]: any }, t: number, present: boolean, cf: CFrame): boolean
	local st = e.bridge
	layoutBall(st, params)
	local P = params.Period
	local c = Kinematics.cycle(t, P, params.Phase)
	local H = 0.06 * P -- hand-off: the real ball is fully out of the snow from here
	if not present then
		st.decoy.Parent = nil
		st.lastC = c
		return false
	end
	st.decoy.Parent = hatchFolder
	local untilH = P - (c - H) % P
	local restStart = FALL + ROLL_OFF + REST
	local rollInStart = restStart + ROLL_IN
	local b = st.b
	local p: Vector3?, dir: Vector3, dist = nil, b.fwd, 0
	if untilH <= FALL then
		-- falling: steady forward drift, accelerating drop (a cartoon-gravity arc)
		local a = (FALL - untilH) / FALL
		local d = st.Bc - st.E
		local upv = b.up * d:Dot(b.up)
		p = st.E + (d - upv) * a + upv * a * a
		dist = 8 + (d - upv).Magnitude * a
	elseif untilH <= FALL + ROLL_OFF then
		local a = (FALL + ROLL_OFF - untilH) / ROLL_OFF
		p = st.rest:Lerp(st.E, a * a)
		dist = 8 * a * a
	elseif untilH <= restStart or not st.rollIn then
		p = st.rest
	elseif untilH <= rollInStart then
		local a = (rollInStart - untilH) / ROLL_IN
		local k = 1 - (1 - a) * (1 - a)
		p = st.wallEnd:Lerp(st.rest, k)
		dir = (st.rest - st.wallEnd).Unit
		dist = (st.rest - st.wallEnd).Magnitude * k
	end
	if p then
		st.decoy.LocalTransparencyModifier = 0
		local axis = b.up:Cross(dir)
		if axis.Magnitude < 1e-3 then
			axis = b.right
		end
		st.decoy.CFrame = CFrame.new(p) * CFrame.fromAxisAngle(axis.Unit, dist / st.r)
	else
		st.decoy.LocalTransparencyModifier = 1
	end
	if st.lastC >= 0 then
		local last = st.lastC
		local function crossed(x: number): boolean
			if last <= c then
				return last < x and x <= c
			end
			return x > last or x <= c
		end
		if crossed(H) then -- landed on the slide
			st.puff.CFrame = CFrame.new(st.Bc - b.up * st.r * 0.7)
			st.emitter:Emit(16)
		end
		if crossed(0.94 * P) then -- end of the run: SPLOOF
			st.puff.CFrame = CFrame.new(cf.Position)
			st.emitter:Emit(28)
		end
	end
	st.lastC = c
	return c >= H and c < 0.94 * P
end

local entries: { [Model]: Entry } = {}
RaceRegistry.hazards = {}

local function register(model: Instance)
	if not model:IsA("Model") or entries[model] then
		return
	end
	local def = ObstacleTypes[model:GetAttribute("Kind") :: any]
	local base = model:GetAttribute("BaseCFrame")
	local mover = Kinematics.getMover(model)
	if not def or typeof(base) ~= "CFrame" or not mover then
		warn("[AvalancheRush] bad obstacle", model:GetFullName())
		return
	end
	local followers = {}
	local warning: BasePart? = nil
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") and d ~= mover then
			if d:GetAttribute("Follow") == true then
				-- offsets are authored relative to the rest pose
				table.insert(followers, { part = d, offset = base:ToObjectSpace(d.CFrame) })
			elseif d.Name == "Warning" then
				warning = d
			end
		end
	end
	local ball = mover:IsA("Part") and mover.Shape == Enum.PartType.Ball
	local entry: Entry = {
		model = model, def = def, params = Kinematics.readParams(model, def.defaults), base = base, mover = mover,
		followers = followers, warning = warning, ball = ball,
		hazard = { cf = base, size = mover.Size, ball = ball, active = false, def = def },
	}
	entries[model] = entry
	table.insert(RaceRegistry.hazards, entry.hazard)
end

local function unregister(model: Instance)
	local entry = entries[model :: Model]
	if entry then
		entries[model :: Model] = nil
		-- 2026-12-18: destroy this obstacle's client-built visuals too. Before, hatches, bridge balls
		-- and spray stayed behind when an obstacle streamed out or a round rebuilt it, so old hatches
		-- piled up and glitched against the new ones.
		local ea = entry :: any
		if ea.hatches then
			for _, h in ea.hatches do
				h.model:Destroy()
			end
			ea.hatches = nil
		end
		if ea.bridge then
			ea.bridge.decoy:Destroy()
			ea.bridge.puff:Destroy()
			ea.bridge = nil
		end
		if ea.spray then
			ea.spray.part:Destroy()
			ea.spray = nil
		end
		local i = table.find(RaceRegistry.hazards, entry.hazard)
		if i then
			table.remove(RaceRegistry.hazards, i)
		end
	end
end

CollectionService:GetInstanceAddedSignal("AR_Obstacle"):Connect(register)
CollectionService:GetInstanceRemovedSignal("AR_Obstacle"):Connect(unregister)
for _, m in CollectionService:GetTagged("AR_Obstacle") do
	register(m)
end

-- overlap of a point with a hazard volume (expanded by radius)
local function overlaps(h, point: Vector3, radius: number): boolean
	if h.ball then
		return (point - h.cf.Position).Magnitude < h.size.X / 2 + radius
	end
	local rel = h.cf:PointToObjectSpace(point)
	local half = h.size / 2
	return math.abs(rel.X) < half.X + radius and math.abs(rel.Y) < half.Y + radius and math.abs(rel.Z) < half.Z + radius
end
RaceRegistry.hazardOverlaps = overlaps

RunService.PreSimulation:Connect(function()
	-- Server Authority: the simulation tests hits at time(), so the visuals use the same clock
	local t = time()
	local camera = workspace.CurrentCamera
	local focus = if camera then camera.CFrame.Position else Vector3.zero
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	for model, e in entries do
		if (e.base.Position - focus).Magnitude > ANIMATE_RANGE and e.def ~= ObstacleTypes.Roller then
			e.hazard.active = false
			continue
		end
		-- M7: this round's seeded configuration (CourseVariation, same as the simulation)
		local params, present = CourseVariation.obstacle(model, e.params)
		local cf, active, tele = e.def.pose(params, t, e.base, route)
		if not present then
			cf, active, tele = e.base * HIDDEN, false, 0
		end
		local moverVisible = true
		local ea = e :: any
		if e.def == ObstacleTypes.Roller and ea.style == nil and (e.base.Position - focus).Magnitude < 350 then
			decideStyle(ea, params)
		end
		if e.def == ObstacleTypes.Roller and ea.style == "bridge" then
			if (e.base.Position - focus).Magnitude < ANIMATE_RANGE + 200 then
				moverVisible = updateBridge(ea, params, t, present, cf)
			else
				ea.bridge.decoy.Parent = nil
			end
		elseif e.def == ObstacleTypes.Roller then
			placeHatches(e, params)
			local hs = e.hatches :: { Hatch }
			for _, h in hs do
				h.model.Parent = if present then hatchFolder else nil
			end
			if present and (e.base.Position - focus).Magnitude < ANIMATE_RANGE + 200 then
				local oFrom, oTo = hatchOpen(params, t)
				poseHatch(hs[1], oFrom)
				poseHatch(hs[2], oTo)
			end
		end
		e.mover.CFrame = cf
		if e.def == ObstacleTypes.Roller then
			e.mover.LocalTransparencyModifier = if moverVisible then 0 else 1
			-- snow kicked up where the ball touches the slide (polish 2026-12-18)
			local spray = ea.spray
			if not spray then
				local sp = hatchPart(hatchFolder, "RollerSpray", Vector3.one, cf, Color3.new(1, 1, 1), Enum.Material.SmoothPlastic)
				sp.Transparency = 1
				local em = Instance.new("ParticleEmitter")
				em.Texture = "rbxasset://textures/particles/smoke_main.dds"
				em.Rate = 28
				em.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1.2), NumberSequenceKeypoint.new(1, 3.2) })
				em.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.25), NumberSequenceKeypoint.new(1, 1) })
				em.Lifetime = NumberRange.new(0.35, 0.7)
				em.Speed = NumberRange.new(3, 7)
				em.SpreadAngle = Vector2.new(70, 70)
				em.EmissionDirection = Enum.NormalId.Top
				em.Acceleration = Vector3.new(0, -18, 0)
				em.Drag = 2
				em.Parent = sp
				spray = { part = sp, emitter = em }
				ea.spray = spray
			end
			local near = (cf.Position - focus).Magnitude < 220
			spray.emitter.Enabled = present and moverVisible and active and near
			if spray.emitter.Enabled then
				spray.part.CFrame = CFrame.new(cf.Position - Vector3.yAxis * e.mover.Size.Y * 0.45)
			end
		end
		for _, f in e.followers do
			f.part.CFrame = cf * f.offset
		end
		if e.warning then
			local w = e.warning :: BasePart
			w.Color = WARN_OFF:Lerp(WARN_ON, tele)
			w.Transparency = if not present then 1 elseif tele > 0 then 0.1 + 0.4 * (1 - tele) else 0.6
		end
		e.hazard.cf = cf
		e.hazard.active = active
		-- (hits on players are detected inside the simulation: Simulation.Sliding checkObstacles)
	end
end)
