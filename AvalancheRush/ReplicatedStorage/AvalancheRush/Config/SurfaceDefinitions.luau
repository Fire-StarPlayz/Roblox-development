--!strict
--[[
	SurfaceDefinitions - SHARED with Pushy Penguins (same names, same "Surface" attribute,
	same Material fallback map, same accel/speed/slideDecel/slideTurn/particles fields).
	Avalanche Rush adds downhill-only fields; Pushy Penguins ignores them:
	  downhill   - multiplier on slope acceleration
	  traction   - multiplier on how fast velocity follows the heading (ice drifts)
	  maxSpeed   - multiplier on the speed cap
	Keep the shared fields identical in both places (see DevDocs: Shared module interfaces).
--]]

export type Surface = {
	name: string,
	accel: number,
	speed: number,
	slideDecel: number,
	slideTurn: number,
	particles: Color3,
	downhill: number,
	traction: number,
	maxSpeed: number,
}

local SNOW_WHITE = Color3.fromRGB(240, 248, 255)
local ICE_BLUE = Color3.fromRGB(190, 230, 255)
local WOOD = Color3.fromRGB(200, 170, 130)
local ROCK = Color3.fromRGB(170, 170, 180)

local Surfaces: { [string]: Surface } = {
	PackedSnow = { name = "PackedSnow", accel = 1.0, speed = 1.0, slideDecel = 9, slideTurn = 1.0, particles = SNOW_WHITE, downhill = 1.0, traction = 1.0, maxSpeed = 1.0 },
	Snow = { name = "Snow", accel = 0.9, speed = 1.0, slideDecel = 13, slideTurn = 1.0, particles = SNOW_WHITE, downhill = 0.95, traction = 1.0, maxSpeed = 0.97 },
	SlipperyIce = { name = "SlipperyIce", accel = 0.1, speed = 1.05, slideDecel = 1.5, slideTurn = 0.6, particles = ICE_BLUE, downhill = 1.1, traction = 0.22, maxSpeed = 1.08 },
	RoughIce = { name = "RoughIce", accel = 0.35, speed = 1.0, slideDecel = 5, slideTurn = 0.8, particles = ICE_BLUE, downhill = 1.05, traction = 0.5, maxSpeed = 1.04 },
	DeepSnow = { name = "DeepSnow", accel = 0.6, speed = 0.65, slideDecel = 32, slideTurn = 1.2, particles = SNOW_WHITE, downhill = 0.8, traction = 1.2, maxSpeed = 0.75 },
	Wood = { name = "Wood", accel = 1.1, speed = 1.0, slideDecel = 18, slideTurn = 1.0, particles = WOOD, downhill = 0.9, traction = 1.0, maxSpeed = 0.95 },
	Rock = { name = "Rock", accel = 1.0, speed = 1.0, slideDecel = 24, slideTurn = 1.0, particles = ROCK, downhill = 0.85, traction = 1.1, maxSpeed = 0.9 },
	Default = { name = "Default", accel = 1.0, speed = 1.0, slideDecel = 16, slideTurn = 1.0, particles = SNOW_WHITE, downhill = 0.95, traction = 1.0, maxSpeed = 0.95 },
}

local MATERIAL_MAP: { [Enum.Material]: string } = {
	[Enum.Material.Snow] = "Snow",
	[Enum.Material.Ice] = "SlipperyIce",
	[Enum.Material.Glacier] = "RoughIce",
	[Enum.Material.Glass] = "SlipperyIce",
	[Enum.Material.Sand] = "DeepSnow",
	[Enum.Material.Wood] = "Wood",
	[Enum.Material.WoodPlanks] = "Wood",
	[Enum.Material.Rock] = "Rock",
	[Enum.Material.Slate] = "Rock",
	[Enum.Material.Basalt] = "Rock",
	[Enum.Material.Granite] = "Rock",
	[Enum.Material.Cobblestone] = "Rock",
	[Enum.Material.Concrete] = "PackedSnow",
	[Enum.Material.SmoothPlastic] = "PackedSnow",
}

local SurfaceDefinitions = {}
SurfaceDefinitions.Surfaces = Surfaces

function SurfaceDefinitions.get(name: string?): Surface
	return (name and Surfaces[name]) or Surfaces.Default
end

-- Resolve the surface for a floor hit. part may be nil (e.g. terrain hit gives Terrain).
function SurfaceDefinitions.resolve(part: Instance?, material: Enum.Material?): Surface
	if part then
		local attr = part:GetAttribute("Surface")
		if type(attr) == "string" and Surfaces[attr] then
			return Surfaces[attr]
		end
	end
	if material then
		local mapped = MATERIAL_MAP[material]
		if mapped then
			return Surfaces[mapped]
		end
	end
	return Surfaces.Default
end

return SurfaceDefinitions
