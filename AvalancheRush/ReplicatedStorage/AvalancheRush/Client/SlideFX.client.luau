--!strict
--[[
	SlideFX (client, cosmetic only) - Milestone 10 visual feedback. No textures or assets needed:
	particles use the default sprite with squash/stretch.
	  * Snowfall   : gentle flakes in a box above the camera (tag AR_Weather -> off with Reduced weather)
	  * Speed lines: thin white streaks rushing past the camera above ~85% of max speed
	                 (off with Reduced motion)
	  * Boost      : cyan/orange spark burst + a short speed-line surge on "boost" feedback
	  * Bump       : snow puff + pink stars on "bump" feedback (obstacle hits)
	  * Landing    : small snow puff on "land"
	  * Finish     : confetti burst on "finish"
	Effect parts live in the Camera (client-only, never replicated, untouched by Server Authority
	corrections) and follow your penguin's root each frame.
	Snow spray / brake spray / landing puffs on the penguin itself are in PenguinAnimationController.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local AR = ReplicatedStorage:WaitForChild("AvalancheRush")
local Client = AR:WaitForChild("Client")
local SlideView = require(Client:WaitForChild("SlideView"))
local SlideStates = require(AR.Shared.SlideStates)
local Config = require(AR.Config.SlidePhysicsConfig)
local player = Players.LocalPlayer

local function holder(name: string, size: Vector3): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch, p.CastShadow = true, false, false, false, false
	p.Transparency = 1
	p.Size = size
	p.Parent = Workspace.CurrentCamera
	return p
end
local function seq(a: number, b: number): NumberSequence
	return NumberSequence.new(a, b)
end

-- snowfall --------------------------------------------------------------------------------
local snowBox = holder("ARSnowfall", Vector3.new(90, 1, 90))
local snow = Instance.new("ParticleEmitter")
snow.Name = "Snowfall"
snow.Rate = 70
snow.Lifetime = NumberRange.new(5, 7)
snow.Speed = NumberRange.new(6, 10)
snow.SpreadAngle = Vector2.new(25, 25)
snow.EmissionDirection = Enum.NormalId.Bottom
snow.Shape = Enum.ParticleEmitterShape.Box
snow.ShapeStyle = Enum.ParticleEmitterShapeStyle.Volume
snow.Size = seq(0.25, 0.18)
snow.Transparency = seq(0.15, 0.6)
snow.Color = ColorSequence.new(Color3.new(1, 1, 1))
snow.LightEmission = 0.3
snow.RotSpeed = NumberRange.new(-60, 60)
snow.Drag = 0.4
snow.Parent = snowBox
CollectionService:AddTag(snow, "AR_Weather")

-- speed lines -----------------------------------------------------------------------------
local linesBox = holder("ARSpeedLines", Vector3.new(26, 16, 2))
local lines = Instance.new("ParticleEmitter")
lines.Name = "SpeedLines"
lines.Rate = 0
lines.Lifetime = NumberRange.new(0.25, 0.4)
lines.Speed = NumberRange.new(70, 95)
lines.EmissionDirection = Enum.NormalId.Back -- toward the camera
lines.Shape = Enum.ParticleEmitterShape.Box
lines.ShapeStyle = Enum.ParticleEmitterShapeStyle.Volume
lines.Orientation = Enum.ParticleOrientation.VelocityParallel
lines.Size = seq(0.06, 0.03)
lines.Squash = NumberSequence.new(-3) -- stretched into streaks along the velocity
lines.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.3, 0.45), NumberSequenceKeypoint.new(1, 1) })
lines.Color = ColorSequence.new(Color3.fromRGB(235, 248, 255))
lines.LightEmission = 0.5
lines.Parent = linesBox

-- bursts at the penguin ------------------------------------------------------------------
local at = holder("ARSlideFX", Vector3.new(2, 2, 2))
local function burst(name: string, props: { [string]: any }): ParticleEmitter
	local e = Instance.new("ParticleEmitter")
	e.Name = name
	e.Rate = 0
	e.Shape = Enum.ParticleEmitterShape.Sphere
	for k, v in props do
		(e :: any)[k] = v
	end
	e.Parent = at
	return e
end
local boostFx = burst("Boost", {
	Lifetime = NumberRange.new(0.4, 0.7), Speed = NumberRange.new(14, 26), SpreadAngle = Vector2.new(180, 180),
	Size = seq(0.5, 0), Transparency = seq(0, 1), LightEmission = 1, Drag = 3,
	Color = ColorSequence.new(Color3.fromRGB(60, 220, 255), Color3.fromRGB(255, 170, 60)),
})
local puffFx = burst("SnowPuff", {
	Lifetime = NumberRange.new(0.5, 0.9), Speed = NumberRange.new(6, 14), SpreadAngle = Vector2.new(180, 180),
	Size = seq(1.2, 2.4), Transparency = seq(0.1, 1), Drag = 4, Acceleration = Vector3.new(0, -12, 0),
	Color = ColorSequence.new(Color3.fromRGB(245, 250, 255)),
})
local starFx = burst("Stars", {
	Lifetime = NumberRange.new(0.5, 0.8), Speed = NumberRange.new(8, 12), SpreadAngle = Vector2.new(60, 60),
	EmissionDirection = Enum.NormalId.Top, Size = seq(0.45, 0), Transparency = seq(0, 1), LightEmission = 0.8,
	Color = ColorSequence.new(Color3.fromRGB(255, 120, 200), Color3.fromRGB(255, 230, 120)), RotSpeed = NumberRange.new(-200, 200),
})
local confettiFx = burst("Confetti", {
	Lifetime = NumberRange.new(1.6, 2.4), Speed = NumberRange.new(18, 30), SpreadAngle = Vector2.new(35, 35),
	EmissionDirection = Enum.NormalId.Top, Size = seq(0.35, 0.3), Transparency = seq(0, 0.6), Drag = 1.5,
	Acceleration = Vector3.new(0, -20, 0), RotSpeed = NumberRange.new(-300, 300), Rotation = NumberRange.new(0, 360),
	Squash = NumberSequence.new(0.6),
	Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 90, 120)), ColorSequenceKeypoint.new(0.33, Color3.fromRGB(255, 220, 90)),
		ColorSequenceKeypoint.new(0.66, Color3.fromRGB(90, 230, 160)), ColorSequenceKeypoint.new(1, Color3.fromRGB(90, 170, 255)),
	}),
})

local surgeUntil = 0
player:GetAttributeChangedSignal("SlideFeedback"):Connect(function()
	local v = player:GetAttribute("SlideFeedback")
	if type(v) ~= "string" then
		return
	end
	local _, kind = string.match(v, "^(.-)|(.-)|")
	if kind == "boost" then
		boostFx:Emit(40)
		surgeUntil = os.clock() + 1.1
	elseif kind == "bump" then
		puffFx:Emit(16)
		starFx:Emit(10)
	elseif kind == "land" then
		puffFx:Emit(6)
	elseif kind == "finish" then
		confettiFx:Emit(if player:GetAttribute("ReducedMotion") == true then 40 else 90)
	end
end)

RunService.RenderStepped:Connect(function()
	local cam = Workspace.CurrentCamera
	if not cam then
		return
	end
	for _, p in { snowBox, linesBox, at } do
		if p.Parent ~= cam then
			p.Parent = cam
		end
	end
	local camCF = cam.CFrame
	snowBox.CFrame = CFrame.new(camCF.Position + Vector3.new(0, 28, 0) + camCF.LookVector * 20)
	snow.Enabled = player:GetAttribute("ReducedWeather") ~= true

	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	local speed = if root then root.AssemblyLinearVelocity.Magnitude else 0
	local sliding = SlideStates.isSlideControlled(SlideView.state(character))
	if root then
		at.CFrame = root.CFrame
	end
	linesBox.CFrame = camCF * CFrame.new(0, 0, -24)
	local reduced = player:GetAttribute("ReducedMotion") == true
	local fast = math.clamp((speed - Config.MaxSpeed * 0.85) / (Config.MaxSpeed * 0.4), 0, 1)
	local surge = if os.clock() < surgeUntil then 1 else 0
	lines.Rate = if sliding and not reduced then math.max(fast, surge) * 110 else 0
end)
