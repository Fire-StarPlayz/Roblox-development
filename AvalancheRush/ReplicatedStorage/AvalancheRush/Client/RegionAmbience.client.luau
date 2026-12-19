--!strict
--[[
	RegionAmbience (client, cosmetic) - Milestone 4.
	Gently tints the view per course region of The Great Avalanche (server-reported player
	attribute "Segment" = region name). Slow 2.5 s tweens, no flashing; ReducedMotion keeps the
	same colours but snaps less (tweens are still smooth, just shorter).
]]

local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")

local player = Players.LocalPlayer

local tint = Lighting:FindFirstChild("RegionTint") :: ColorCorrectionEffect?
if not tint then
	local t = Instance.new("ColorCorrectionEffect")
	t.Name = "RegionTint"
	t.Parent = Lighting
	tint = t
end
local cc = tint :: ColorCorrectionEffect

-- TintColor, Brightness, Contrast, Saturation
local LOOKS: { [string]: { any } } = {
	["Summit Launch"] = { Color3.fromRGB(255, 255, 255), 0.03, 0.02, 0.05 },
	["Snowball Valley"] = { Color3.fromRGB(250, 252, 255), 0.02, 0.03, 0.05 },
	["Glacier Gauntlet"] = { Color3.fromRGB(225, 240, 255), 0.0, 0.06, 0.1 },
	["Crystal Cavern"] = { Color3.fromRGB(215, 200, 255), -0.08, 0.1, 0.25 },
	["Frostbite Forest"] = { Color3.fromRGB(240, 255, 245), -0.02, 0.04, 0.1 },
	["Rainbow Rapids"] = { Color3.fromRGB(255, 240, 255), 0.04, 0.08, 0.35 },
	["Avalanche Alley"] = { Color3.fromRGB(235, 238, 250), -0.03, 0.1, -0.05 },
	["Final Freefall"] = { Color3.fromRGB(255, 250, 240), 0.05, 0.06, 0.15 },
}
local NEUTRAL = { Color3.new(1, 1, 1), 0, 0, 0 }

local function apply()
	local racing = player:GetAttribute("RaceActive") == true
	local look = (racing and LOOKS[player:GetAttribute("Segment") :: any]) or NEUTRAL
	local duration = if player:GetAttribute("ReducedMotion") == true then 1.2 else 2.5
	TweenService:Create(cc, TweenInfo.new(duration, Enum.EasingStyle.Sine), {
		TintColor = look[1], Brightness = look[2], Contrast = look[3], Saturation = look[4],
	}):Play()
end

player:GetAttributeChangedSignal("Segment"):Connect(apply)
player:GetAttributeChangedSignal("RaceActive"):Connect(apply)
apply()
