--!strict
--[[
	EmoteBar (client, 2026-12-18). Lobby emotes: Wave / Dance / Head tilt / Cheer, from a small bar
	(click or tap) or keys 1-4. Hidden while racing. Asks the server (Remotes.EmoteRequest), which
	sets the replicated character attribute "emote"; PenguinAnimationController poses the penguin.
	Press the same emote again to stop; walking also cancels the pose.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local player = Players.LocalPlayer
local AR = ReplicatedStorage:WaitForChild("AvalancheRush")
local remote = AR:WaitForChild("Remotes"):WaitForChild("EmoteRequest") :: RemoteEvent

local NAVY = Color3.fromRGB(20, 35, 75)
local ICE = Color3.fromRGB(150, 215, 255)
local WHITE = Color3.new(1, 1, 1)
local EMOTES = {
	{ id = "Wave", label = "Wave", key = Enum.KeyCode.One, color = Color3.fromRGB(70, 170, 255) },
	{ id = "Dance", label = "Dance", key = Enum.KeyCode.Two, color = Color3.fromRGB(255, 120, 190) },
	{ id = "HeadTilt", label = "Tilt", key = Enum.KeyCode.Three, color = Color3.fromRGB(80, 190, 140) },
	{ id = "Cheer", label = "Cheer", key = Enum.KeyCode.Four, color = Color3.fromRGB(255, 170, 60) },
}

local gui = Instance.new("ScreenGui")
gui.Name = "EmoteBar"
gui.ResetOnSpawn = false
gui.DisplayOrder = 4
gui.Parent = player:WaitForChild("PlayerGui")

local bar = Instance.new("Frame")
bar.Name = "Bar"
bar.AnchorPoint = Vector2.new(0, 1)
bar.Position = UDim2.new(0, 12, 1, -12)
bar.Size = UDim2.fromOffset(8 + 50 + 6 + 50 + 8, 8 + 50 + 6 + 50 + 8) -- 2x2, clear of the centre status text
bar.BackgroundColor3 = NAVY
bar.BackgroundTransparency = 0.25
bar.Parent = gui
local c = Instance.new("UICorner")
c.CornerRadius = UDim.new(0, 14)
c.Parent = bar
local s = Instance.new("UIStroke")
s.Color = ICE
s.Thickness = 2
s.Parent = bar
local title = Instance.new("TextLabel")
title.BackgroundTransparency = 1
title.Position = UDim2.fromOffset(0, -20)
title.Size = UDim2.new(1, 0, 0, 18)
title.Font = Enum.Font.FredokaOne
title.TextSize = 15
title.TextColor3 = WHITE
title.TextStrokeTransparency = 0.3
title.TextXAlignment = Enum.TextXAlignment.Left
title.Text = "EMOTES"
title.Parent = bar

local keyBadges = {}
for i, e in EMOTES do
	local b = Instance.new("TextButton")
	b.Name = e.id
	b.Position = UDim2.fromOffset(8 + ((i - 1) % 2) * 56, 8 + math.floor((i - 1) / 2) * 56)
	b.Size = UDim2.fromOffset(50, 50)
	b.BackgroundColor3 = e.color
	b.Font = Enum.Font.FredokaOne
	b.TextSize = 15
	b.TextColor3 = WHITE
	b.TextStrokeColor3 = NAVY
	b.TextStrokeTransparency = 0.2
	b.Text = e.label
	b.Parent = bar
	local bc = Instance.new("UICorner")
	bc.CornerRadius = UDim.new(0, 12)
	bc.Parent = b
	local k = Instance.new("TextLabel")
	k.Size = UDim2.fromOffset(18, 18)
	k.Position = UDim2.fromOffset(-4, -4)
	k.BackgroundColor3 = WHITE
	k.TextColor3 = NAVY
	k.Font = Enum.Font.FredokaOne
	k.TextSize = 13
	k.Text = tostring(i)
	k.Parent = b
	local kc = Instance.new("UICorner")
	kc.CornerRadius = UDim.new(1, 0)
	kc.Parent = k
	table.insert(keyBadges, k)
	b.Activated:Connect(function()
		remote:FireServer(e.id)
	end)
end

local function racing(): boolean
	local ch = player.Character
	local r = ch and ch:FindFirstChild("HumanoidRootPart")
	return r ~= nil and r:GetAttribute("Run") == true
end

UserInputService.InputBegan:Connect(function(input, processed)
	-- UI-only shortcut (cosmetic emote request, not gameplay input)
	if processed or racing() then
		return
	end
	for _, e in EMOTES do
		if input.KeyCode == e.key then
			remote:FireServer(e.id)
		end
	end
end)

RunService.RenderStepped:Connect(function()
	bar.Visible = not racing()
	local keys = UserInputService.PreferredInput == Enum.PreferredInput.KeyboardAndMouse
	for _, k in keyBadges do
		k.Visible = keys
	end
	local current = player.Character and player.Character:GetAttribute("emote")
	for _, b in bar:GetChildren() do
		if b:IsA("TextButton") then
			b.BackgroundTransparency = if current == b.Name then 0 else 0.25
		end
	end
end)
