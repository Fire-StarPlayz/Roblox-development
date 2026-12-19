--!strict
--[[
	SettingsHUD (client) - Milestone 9. SETTINGS button (lobby) and panel:
	  HUD size (Small / Normal / Large / Extra large), High-contrast HUD, Reduced motion,
	  Reduced weather haze, Control hints, Replay tutorial, and a controls reference for the
	  current input (keyboard / touch / gamepad). Saved in the profile via UISettings.
	Gamepad: Back/Select opens it, the D-pad / stick moves the selection (GuiService.SelectedObject),
	A toggles, B closes. Hidden during runs and races, like the Locker.
]]

local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local AR = ReplicatedStorage:WaitForChild("AvalancheRush")
local UISettings = require(AR.Client:WaitForChild("UISettings"))
UISettings.start()
local player = Players.LocalPlayer

local NAVY = Color3.fromRGB(18, 32, 68)
local ROW = Color3.fromRGB(32, 50, 95)
local ICE = Color3.fromRGB(225, 240, 255)
local CYAN = Color3.fromRGB(60, 220, 255)
local GOLD = Color3.fromRGB(255, 220, 90)
local PINK = Color3.fromRGB(255, 120, 200)
local LIME = Color3.fromRGB(150, 255, 90)

local gui = Instance.new("ScreenGui")
gui.Name = "SettingsHUD"
gui.ResetOnSpawn = false
gui.DisplayOrder = 7
gui.Parent = player:WaitForChild("PlayerGui")

local function corner(p: Instance, r: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, r)
	c.Parent = p
end
local function button(parent: Instance, text: string, pos: UDim2, size: UDim2, color: Color3): TextButton
	local b = Instance.new("TextButton")
	b.Position, b.Size, b.BackgroundColor3 = pos, size, color
	b.Font, b.TextScaled, b.TextColor3, b.Text = Enum.Font.FredokaOne, true, NAVY, text
	corner(b, 10)
	b.Parent = parent
	return b
end
local function label(parent: Instance, props): TextLabel
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Font = Enum.Font.FredokaOne
	l.TextColor3 = ICE
	l.TextScaled = true
	for k, v in props do
		(l :: any)[k] = v
	end
	l.Parent = parent
	return l
end

local openBtn = button(gui, "SETTINGS", UDim2.fromOffset(132, 100), UDim2.fromOffset(110, 34), ICE)
openBtn.Name = "SettingsButton"
local panel = Instance.new("Frame")
panel.Name = "Settings"
panel.AnchorPoint = Vector2.new(0.5, 0.5)
panel.Position = UDim2.fromScale(0.5, 0.5)
panel.Size = UDim2.fromOffset(460, 486)
panel.BackgroundColor3 = NAVY
panel.BackgroundTransparency = 0.05
panel.Visible = false
corner(panel, 14)
panel.Parent = gui
local panelFit = Instance.new("UISizeConstraint")
panelFit.Parent = panel
local function fitPanel()
	-- keep the panel inside the screen after UIScale (ARScale) is applied
	local cam = workspace.CurrentCamera
	local s = gui:FindFirstChild("ARScale") :: UIScale?
	local scale = if s then s.Scale else 1
	if cam then
		panelFit.MaxSize = Vector2.new(460, math.max(200, cam.ViewportSize.Y / scale - 40))
	end
end
task.defer(fitPanel)
label(panel, { Position = UDim2.fromOffset(16, 8), Size = UDim2.new(1, -80, 0, 30), TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = GOLD, Text = "SETTINGS" })
local closeBtn = button(panel, "X", UDim2.new(1, -44, 0, 8), UDim2.fromOffset(32, 30), PINK)

-- scrolls if the panel doesn't fit (phones with Extra large HUD)
local rows = Instance.new("ScrollingFrame")
rows.BackgroundTransparency = 1
rows.BorderSizePixel = 0
rows.ScrollBarThickness = 6
rows.AutomaticCanvasSize = Enum.AutomaticSize.Y
rows.CanvasSize = UDim2.new()
rows.Position, rows.Size = UDim2.fromOffset(14, 46), UDim2.new(1, -28, 1, -56)
rows.Parent = panel
local layout = Instance.new("UIListLayout")
layout.Padding = UDim.new(0, 5)
layout.SortOrder = Enum.SortOrder.LayoutOrder
layout.Parent = rows

local refreshers: { () -> () } = {}
local firstButton: TextButton? = nil
local function row(order: number, title: string, note: string?): Frame
	local f = Instance.new("Frame")
	f.LayoutOrder = order
	f.Size = UDim2.new(1, 0, 0, 38)
	f.BackgroundColor3 = ROW
	corner(f, 8)
	label(f, { Position = UDim2.fromOffset(10, 4), Size = UDim2.new(1, -150, 0, if note then 18 else 30), TextXAlignment = Enum.TextXAlignment.Left, Text = title })
	if note then
		label(f, { Position = UDim2.fromOffset(10, 21), Size = UDim2.new(1, -150, 0, 14), TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = Color3.fromRGB(150, 190, 230), Text = note })
	end
	f.Parent = rows
	return f
end
local function toggleRow(order: number, title: string, key: string, note: string?)
	local f = row(order, title, note)
	local b = button(f, "", UDim2.new(1, -132, 0, 5), UDim2.fromOffset(126, 28), CYAN)
	b.Name = key
	firstButton = firstButton or b
	local function refresh()
		local on = UISettings.get(key) == true
		b.Text = if on then "ON" else "OFF"
		b.BackgroundColor3 = if on then LIME else ICE
	end
	b.Activated:Connect(function()
		UISettings.set(key, not (UISettings.get(key) == true))
	end)
	table.insert(refreshers, refresh)
	refresh()
end

do
	local f = row(1, "HUD size", "Bigger buttons and text")
	local b = button(f, "", UDim2.new(1, -132, 0, 4), UDim2.fromOffset(126, 26), CYAN)
	b.Name = "hudScale"
	firstButton = b
	local function refresh()
		b.Text = UISettings.HUD_SCALE_NAMES[UISettings.get("hudScale")] or "Normal"
	end
	b.Activated:Connect(function()
		local list = UISettings.HUD_SCALES
		local i = table.find(list, UISettings.get("hudScale")) or 2
		UISettings.set("hudScale", list[i % #list + 1])
	end)
	table.insert(refreshers, refresh)
	refresh()
end
local function volumeRow(order: number, title: string, key: string)
	local f = row(order, title, "Shared with Pushy Penguins")
	local b = button(f, "", UDim2.new(1, -132, 0, 5), UDim2.fromOffset(126, 28), CYAN)
	b.Name = key
	local function refresh()
		local v = UISettings.get(key) or 0
		b.Text = if v <= 0 then "MUTED" else string.format("%d%%", math.floor(v * 100 + 0.5))
	end
	b.Activated:Connect(function()
		local list = UISettings.VOLUMES
		local i = table.find(list, UISettings.get(key)) or 3
		UISettings.set(key, list[i % #list + 1])
	end)
	table.insert(refreshers, refresh)
	refresh()
end
volumeRow(8, "Music volume", "musicVolume")
volumeRow(9, "Sound effects volume", "sfxVolume")
toggleRow(2, "High-contrast HUD", "highContrast", "Solid panels, outlined text")
toggleRow(3, "Reduced motion", "reducedMotion", "Less camera sway and popping (shared with Pushy Penguins)")
toggleRow(4, "Reduced weather haze", "reducedWeather", "Clearer view in foggy rounds (shared)")
toggleRow(5, "Control hints", "showHints", "Show the controls card (shared)")
do
	local f = row(6, "Tutorial", "Learn the basics again")
	local b = button(f, "REPLAY", UDim2.new(1, -132, 0, 4), UDim2.fromOffset(126, 26), GOLD)
	b.Name = "replayTutorial"
	b.Activated:Connect(function()
		panel.Visible = false
		GuiService.SelectedObject = nil
		player:SetAttribute("TutorialReplay", (player:GetAttribute("TutorialReplay") or 0) + 1)
	end)
end
local controlsLine = label(rows, { LayoutOrder = 10, Size = UDim2.new(1, 0, 0, 40), TextWrapped = true, TextColor3 = Color3.fromRGB(170, 210, 240), Text = "" })
local function refreshControls()
	local input = UserInputService.PreferredInput
	controlsLine.Text = if input == Enum.PreferredInput.Gamepad
		then "Gamepad: left stick steer - A jump - LT brake - Y restart - X Locker - Back Settings - B close"
		elseif input == Enum.PreferredInput.Touch then "Touch: < > steer - JUMP - BRAKE - START restarts"
		else "Keyboard: A/D or arrows steer - Space jump - S brake - R restart - H hints"
end
table.insert(refreshers, refreshControls)
UISettings.onChanged(function()
	for _, fn in refreshers do
		fn()
	end
end)
UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(refreshControls)
refreshControls()

local function setOpen(open: boolean)
	panel.Visible = open
	if open then
		fitPanel()
		for _, fn in refreshers do
			fn()
		end
		if UserInputService.PreferredInput == Enum.PreferredInput.Gamepad then
			GuiService.SelectedObject = firstButton
		end
	elseif GuiService.SelectedObject and GuiService.SelectedObject:IsDescendantOf(panel) then
		GuiService.SelectedObject = nil
	end
end
openBtn.Activated:Connect(function()
	setOpen(not panel.Visible)
end)
closeBtn.Activated:Connect(function()
	setOpen(false)
end)

local function running(): boolean
	return player:GetAttribute("RunActive") == true or player:GetAttribute("InRace") == true
end
-- menu shortcuts (UI only, not gameplay actions)
UserInputService.InputBegan:Connect(function(input, processed)
	if input.KeyCode == Enum.KeyCode.ButtonSelect and not running() then
		setOpen(not panel.Visible)
	elseif input.KeyCode == Enum.KeyCode.ButtonB and panel.Visible then
		setOpen(false)
	end
end)

RunService.RenderStepped:Connect(function()
	local r = running()
	openBtn.Visible = not r
	if r and panel.Visible then
		setOpen(false)
	end
	local pad = UserInputService.PreferredInput == Enum.PreferredInput.Gamepad
	openBtn.Text = if pad then "SETTINGS (Back)" else "SETTINGS"
end)
