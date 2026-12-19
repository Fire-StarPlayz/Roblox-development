--!strict
--[[
	SurfaceDefinitions - Traction categories for penguin movement.

	A part opts into a category with the string attribute "Surface" (e.g. "SlipperyIce").
	Without the attribute, the floor Material is mapped to a category.

	Fields:
	  accel     - multiplier on ground acceleration (lower = more drift / momentum)
	  speed     - multiplier on walk speed
	  slideDecel- studs/s^2 lost while belly sliding on flat ground
	  slideTurn - multiplier on slide steering rate
	  particles - slide particle color
--]]

export type Surface = {
	name: string,
	accel: number,
	speed: number,
	slideDecel: number,
	slideTurn: number,
	particles: Color3,
}

local SNOW_WHITE = Color3.fromRGB(240, 248, 255)
local ICE_BLUE = Color3.fromRGB(190, 230, 255)
local WOOD = Color3.fromRGB(200, 170, 130)
local ROCK = Color3.fromRGB(170, 170, 180)

local Surfaces: { [string]: Surface } = {
	PackedSnow = { name = "PackedSnow", accel = 1.0, speed = 1.0, slideDecel = 9, slideTurn = 1.0, particles = SNOW_WHITE },
	Snow = { name = "Snow", accel = 0.9, speed = 1.0, slideDecel = 13, slideTurn = 1.0, particles = SNOW_WHITE },
	SlipperyIce = { name = "SlipperyIce", accel = 0.1, speed = 1.05, slideDecel = 1.5, slideTurn = 0.6, particles = ICE_BLUE },
	RoughIce = { name = "RoughIce", accel = 0.35, speed = 1.0, slideDecel = 5, slideTurn = 0.8, particles = ICE_BLUE },
	DeepSnow = { name = "DeepSnow", accel = 0.6, speed = 0.65, slideDecel = 32, slideTurn = 1.2, particles = SNOW_WHITE },
	Wood = { name = "Wood", accel = 1.1, speed = 1.0, slideDecel = 18, slideTurn = 1.0, particles = WOOD },
	Rock = { name = "Rock", accel = 1.0, speed = 1.0, slideDecel = 24, slideTurn = 1.0, particles = ROCK },
	Default = { name = "Default", accel = 1.0, speed = 1.0, slideDecel = 16, slideTurn = 1.0, particles = SNOW_WHITE },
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
