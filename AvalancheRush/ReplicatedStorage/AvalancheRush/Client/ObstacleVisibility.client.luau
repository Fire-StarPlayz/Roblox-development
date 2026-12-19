--!strict
--[[
	ObstacleVisibility (client, cosmetic) - day/night looks so hazards always stand out (2026-12-18).
	Reads Workspace attribute NightAmount (DayNightService: 0 = day, 1 = night; switch at 0.5).
	* DAY: glowing (Neon) obstacle parts become solid, opaque SmoothPlastic in a deep navy-tinted shade
	  of their colour; ice spikes turn dark steel; box-shaped obstacles get orange-red warning bands
	  along their top and bottom edges (like road barriers). The Rainbow Rapids stripes, rings and decor
	  stop glowing (same colours), so walls no longer blend into the track.
	* NIGHT: everything goes back to its original glowing look, and the warning bands glow white -
	  the rainbow section becomes a light show while hazards keep clear edges.
	Pickups (flakes, boost rings/pads), branch gates and spike warning glows are never changed.
	Visual only: bands are welded, massless, non-colliding, non-queryable; hit volumes and timing are
	unchanged. Handles StreamingEnabled (parts that stream in get the current look at once).
]]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local AR = ReplicatedStorage:WaitForChild("AvalancheRush")
local Kinematics = require(AR.Shared.Kinematics)

local course = workspace:WaitForChild("World"):WaitForChild("GreatAvalanche", 30)
if not course then
	return
end

local DARK = Color3.fromRGB(22, 28, 52)
local STEEL = Color3.fromRGB(70, 85, 115)
local BAND_DAY = Color3.fromRGB(255, 85, 50) -- warm warning colour: stands out on white snow and pastel stripes
local BAND_NIGHT = Color3.fromRGB(235, 250, 255)

type Swap = {
	color: Color3, material: Enum.Material, transparency: number,
	dayColor: Color3, dayMaterial: Enum.Material, dayTransparency: number,
}
local swaps: { [BasePart]: Swap } = {}
local bands: { [BasePart]: boolean } = {}
local isNight = false
local started = false

local function applyPart(p: BasePart, s: Swap)
	if isNight then
		p.Material, p.Color, p.Transparency = s.material, s.color, s.transparency
	else
		p.Material, p.Color, p.Transparency = s.dayMaterial, s.dayColor, s.dayTransparency
	end
end

local function applyBand(b: BasePart)
	b.Material = if isNight then Enum.Material.Neon else Enum.Material.SmoothPlastic
	b.Color = if isNight then BAND_NIGHT else BAND_DAY
end

---------------------------------------------------------------- which parts switch
-- Rainbow Rapids legs: decor folders share the slide segment's name (folders always replicate)
local rainbowLegs: { [string]: boolean } = {}
local slide = course:FindFirstChild("Slide")
if slide then
	for _, seg in slide:GetChildren() do
		if seg:GetAttribute("Region") == "Rainbow Rapids" then
			rainbowLegs[seg.Name] = true
		end
	end
end
local SKIP = { Flakes = true, BoostRing = true, BranchGates = true, Obstacles = true }

local function obstacleOf(p: Instance): Model?
	local a = p.Parent
	while a and a ~= course do
		if a:IsA("Model") and CollectionService:HasTag(a, "AR_Obstacle") then
			return a
		end
		a = a.Parent
	end
	return nil
end

local function inRainbow(p: Instance): boolean
	local a = p.Parent
	while a and a ~= course do
		if SKIP[a.Name] then
			return false
		end
		if rainbowLegs[a.Name] then
			return true
		end
		a = a.Parent
	end
	return false
end

-- warning bands on box-shaped hazards (sliding walls, pendulum blocks, spinner bars); not snowballs
local function addBands(model: Model, mover: BasePart)
	if model:GetAttribute("Kind") == "Roller" or model:FindFirstChild("WarningBand", true) then
		return
	end
	if not mover:IsA("Part") or mover.Shape ~= Enum.PartType.Block then
		return
	end
	local s = mover.Size
	local h = math.clamp(s.Y * 0.16, 0.5, 1.4)
	for _, sign in { 1, -1 } do
		local b = Instance.new("Part")
		b.Name = "WarningBand"
		b.Size = Vector3.new(s.X + 0.25, h, s.Z + 0.25)
		b.CFrame = mover.CFrame * CFrame.new(0, sign * (s.Y / 2 - h / 2 - 0.05), 0)
		b.Anchored, b.CanCollide, b.CanQuery, b.CanTouch, b.Massless, b.CastShadow = false, false, false, false, true, false
		b.TopSurface, b.BottomSurface = Enum.SurfaceType.Smooth, Enum.SurfaceType.Smooth
		local w = Instance.new("WeldConstraint")
		w.Part0, w.Part1 = mover, b
		w.Parent = b
		b.Parent = model
		bands[b] = true
		applyBand(b)
	end
end

local function consider(p: Instance)
	if not p:IsA("BasePart") or swaps[p] or bands[p] or p.Name == "WarningBand" then
		return
	end
	local s: Swap? = nil
	local model = obstacleOf(p)
	if model then
		if p.Name == "Warning" then
			return
		end
		if p.Material == Enum.Material.Neon then
			s = {
				color = p.Color, material = p.Material, transparency = p.Transparency,
				dayColor = p.Color:Lerp(DARK, 0.72), dayMaterial = Enum.Material.SmoothPlastic,
				dayTransparency = math.min(p.Transparency, 0.05),
			}
		elseif p.Name == "Spike" then
			s = {
				color = p.Color, material = p.Material, transparency = p.Transparency,
				dayColor = STEEL, dayMaterial = Enum.Material.SmoothPlastic, dayTransparency = 0,
			}
		elseif p.Name == "Mover" and p.Transparency > 0.05 then
			-- see-through ice walls: solid by day so they read against the snow
			s = {
				color = p.Color, material = p.Material, transparency = p.Transparency,
				dayColor = p.Color:Lerp(DARK, 0.35), dayMaterial = p.Material, dayTransparency = 0,
			}
		end
		local mover = Kinematics.getMover(model)
		if mover == p then
			addBands(model, p)
		end
	elseif p.Material == Enum.Material.Neon and p.Name ~= "BoostPad" and inRainbow(p) then
		s = {
			color = p.Color, material = p.Material, transparency = p.Transparency,
			dayColor = p.Color, dayMaterial = Enum.Material.SmoothPlastic, dayTransparency = p.Transparency,
		}
	end
	if s then
		swaps[p] = s
		if started then
			applyPart(p, s)
		end
	end
end

local n0 = 0
for _, p in course:GetDescendants() do
	consider(p)
	n0 += 1
	if n0 % 4000 == 0 then
		task.wait()
	end
end
course.DescendantAdded:Connect(consider)
course.DescendantRemoving:Connect(function(p)
	if p:IsA("BasePart") then
		swaps[p] = nil
		bands[p] = nil
	end
end)

---------------------------------------------------------------- switching
local function applyLook(n: number)
	local wantNight = n >= 0.5
	if wantNight == isNight and started then
		return
	end
	isNight = wantNight
	started = true
	for b in bands do
		applyBand(b)
	end
	local list = {}
	for p in swaps do
		table.insert(list, p)
	end
	for i, p in list do
		local s = swaps[p]
		if s then
			applyPart(p, s)
		end
		if i % 400 == 0 then
			task.wait() -- spread the switch over a few frames
		end
	end
end

-- moonlight: a soft blue tint fades in with the night so snow reads cool, not tan
local Lighting = game:GetService("Lighting")
local moon = Instance.new("ColorCorrectionEffect")
moon.Name = "NightTint"
moon.Parent = Lighting
local MOON = Color3.fromRGB(185, 205, 255)

local function onNight()
	local n = workspace:GetAttribute("NightAmount")
	n = if typeof(n) == "number" then n else 0
	moon.TintColor = Color3.new(1, 1, 1):Lerp(MOON, n)
	moon.Saturation = -0.1 * n
	applyLook(n)
end
workspace:GetAttributeChangedSignal("NightAmount"):Connect(onNight)
task.spawn(onNight)
