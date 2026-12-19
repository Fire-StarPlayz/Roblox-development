--[[
	WorldFXController (RunContext = Client) - ambient world effects, one loop:
	  * gentle snowfall around the camera everywhere; a readable blizzard inside Blizzard Ridge
	    (player attribute ReducedWeather = true keeps it light and skips the fog change)
	  * summit aurora fades in when you are high on the mountain and sways slowly
	  * parts tagged "Spinner" rotate (summit star etc.)
--]]

local CollectionService = game:GetService("CollectionService")
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local player = Players.LocalPlayer
local camera = workspace.CurrentCamera

-- snow emitter that follows the camera
local snowPart = Instance.new("Part")
snowPart.Name = "LocalSnowfall"
snowPart.Anchored = true
snowPart.CanCollide = false
snowPart.CanQuery = false
snowPart.CanTouch = false
snowPart.Transparency = 1
snowPart.Size = Vector3.new(90, 1, 90)
snowPart.Parent = workspace
local snow = Instance.new("ParticleEmitter")
snow.Texture = "rbxasset://textures/particles/sparkles_main.dds"
snow.Color = ColorSequence.new(Color3.new(1, 1, 1))
snow.LightEmission = 0.3
snow.Size = NumberSequence.new(0.25)
snow.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.15, 0.2), NumberSequenceKeypoint.new(1, 0.6) })
snow.Lifetime = NumberRange.new(5, 7)
snow.Speed = NumberRange.new(5, 8)
snow.EmissionDirection = Enum.NormalId.Bottom
snow.SpreadAngle = Vector2.new(15, 15)
snow.Rate = 25
snow.Shape = Enum.ParticleEmitterShape.Box
snow.Parent = snowPart

local atmosphere = Lighting:FindFirstChildOfClass("Atmosphere")
local baseDensity = atmosphere and atmosphere.Density or 0.3

local function getBand(name: string)
	local mountain = workspace:FindFirstChild("World") and workspace.World:FindFirstChild("Mountain")
	local bands = mountain and mountain:FindFirstChild("RegionBands")
	return bands and bands:FindFirstChild(name)
end

local blizzardAmount = 0
local spinAngle = 0

RunService.RenderStepped:Connect(function(dt)
	local camPos = camera.CFrame.Position
	local reduced = player:GetAttribute("ReducedWeather") == true

	-- weather: are we inside Blizzard Ridge's height band (and on the mountain)?
	local inBlizzard = false
	for _, band in (workspace.World:FindFirstChild("Mountain") and workspace.World.Mountain:FindFirstChild("RegionBands") or Instance.new("Folder")):GetChildren() do
		if band:GetAttribute("Weather") == "Blizzard" and camPos.Y > band.Value.X - 5 and camPos.Y < band.Value.Y + 15 then
			inBlizzard = true
		end
	end
	blizzardAmount += ((if inBlizzard then 1 else 0) - blizzardAmount) * math.min(1, dt * 0.8)
	local wind = Vector3.new(30, 0, 12) * blizzardAmount
	snowPart.CFrame = CFrame.new(camPos + Vector3.new(0, 25, 0) - wind * 0.6)
	snow.Rate = 25 + blizzardAmount * (if reduced then 30 else 220)
	snow.Speed = NumberRange.new(5 + blizzardAmount * 18, 8 + blizzardAmount * 26)
	snow.Acceleration = wind
	snow.Size = NumberSequence.new(0.25 + blizzardAmount * 0.2)
	if atmosphere then
		atmosphere.Density = baseDensity + (if reduced then 0 else blizzardAmount * 0.18)
	end

	-- aurora
	local now = os.clock()
	local mountain = workspace.World:FindFirstChild("Mountain")
	local summit = mountain and mountain:FindFirstChild("Summit")
	local aurora = summit and summit:FindFirstChild("Aurora")
	if aurora then
		local fade = math.clamp((camPos.Y - 420) / 120, 0, 1)
		for _, curtain in aurora:GetChildren() do
			if curtain:IsA("BasePart") then
				local phase = curtain:GetAttribute("Phase") or 0
				if not curtain:GetAttribute("BaseCF") then
					curtain:SetAttribute("BaseCF", curtain.CFrame)
				end
				local wave = math.sin(now * 0.4 + phase)
				curtain.Transparency = 1 - fade * (0.35 + 0.15 * wave)
				curtain.CFrame = (curtain:GetAttribute("BaseCF") :: CFrame) * CFrame.new(wave * 6, math.cos(now * 0.3 + phase) * 4, 0) * CFrame.Angles(0, wave * 0.05, 0)
			end
		end
	end

	-- spinners
	spinAngle = (spinAngle + dt * 1.2) % (math.pi * 2)
	for _, p in CollectionService:GetTagged("Spinner") do
		if p:IsA("BasePart") then
			if not p:GetAttribute("BaseCF") then p:SetAttribute("BaseCF", p.CFrame) end
			p.CFrame = (p:GetAttribute("BaseCF") :: CFrame) * CFrame.Angles(0, spinAngle, 0) + Vector3.new(0, math.sin(now * 1.5) * 0.8, 0)
		end
	end
end)
