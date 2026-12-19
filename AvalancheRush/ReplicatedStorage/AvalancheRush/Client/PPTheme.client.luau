--!strict
--[[
	PPTheme (client) - makes every Avalanche Rush screen look like Pushy Penguins (2026-12-18).
	Pushy Penguins style (BoutiqueClient / HUDController): navy (22,36,72) panels, orange (255,160,70)
	outline on big panels, 18 px corners, FredokaOne, white text on orange / grey / green pill buttons,
	red round close buttons, and round 60 px emoji menu badges with an orange ring on the left.
	This script restyles the existing AR UI in place instead of rewriting each HUD:
	* colour mapping on buttons (also when a HUD recolours a button later, e.g. Locker tabs)
	* LOCKER / SETTINGS / SERVER become round badges in a left column ("Shop", "Settings", "Server")
	* big panels get the orange outline and rounder corners; small HUD chips get pill corners
	Layout, text and behaviour of each HUD are untouched (their scripts still own Visible/Text).
]]

local Players = game:GetService("Players")

local player = Players.LocalPlayer
local pg = player:WaitForChild("PlayerGui")

local PP_NAVY = Color3.fromRGB(22, 36, 72)
local PP_ORANGE = Color3.fromRGB(255, 160, 70)
local PP_GREEN = Color3.fromRGB(70, 180, 110)
local PP_RED = Color3.fromRGB(230, 90, 80)
local PP_GREY = Color3.fromRGB(95, 105, 135)
local WHITE = Color3.new(1, 1, 1)
local FONT = Enum.Font.FredokaOne

local AR_GUIS = { RaceHUD = true, FlowHUD = true, SlideHUD = true, SettingsHUD = true, LockerHUD = true, PrivateServerHUD = true, TutorialHUD = true, RaceFlowHUD = true }

local function near(a: Color3, b: Color3): boolean
	return math.abs(a.R - b.R) + math.abs(a.G - b.G) + math.abs(a.B - b.B) < 0.06
end
-- AR button colours -> PP button colours
local MAP = {
	{ from = Color3.fromRGB(60, 220, 255), to = PP_ORANGE }, -- AR cyan action
	{ from = Color3.fromRGB(255, 220, 90), to = PP_ORANGE }, -- AR gold action
	{ from = Color3.fromRGB(255, 120, 200), to = PP_RED }, -- AR pink close / cancel
	{ from = Color3.fromRGB(150, 255, 90), to = PP_GREEN }, -- AR lime confirm / owned
	{ from = Color3.fromRGB(18, 32, 68), to = PP_NAVY },
	{ from = Color3.fromRGB(225, 240, 255), to = PP_GREY }, -- AR pale idle tab / toggle
	{ from = Color3.fromRGB(170, 225, 255), to = PP_GREY },
}

local function corner(o: GuiObject, r: number)
	local c = o:FindFirstChildOfClass("UICorner") or Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, r)
	c.Parent = o
end
local function stroke(o: GuiObject, color: Color3, thickness: number)
	local s = o:FindFirstChild("PPStroke") :: UIStroke? or Instance.new("UIStroke")
	s.Name = "PPStroke"
	s.Color, s.Thickness = color, thickness
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Parent = o
end

local mapping = false
local function remap(b: GuiObject)
	if mapping then
		return
	end
	for _, m in MAP do
		if near(b.BackgroundColor3, m.from) then
			mapping = true
			b.BackgroundColor3 = m.to
			mapping = false
			if (b:IsA("TextButton") or b:IsA("TextLabel")) and m.to ~= PP_NAVY then
				(b :: any).TextColor3 = WHITE
			end
			return
		end
	end
end

local styled: { [Instance]: boolean } = {}
local function styleButton(b: TextButton)
	if styled[b] then
		return
	end
	styled[b] = true
	b.Font = FONT
	if b.Text == "X" then
		b.BackgroundColor3 = PP_RED
		b.TextColor3 = WHITE
		corner(b, math.floor(math.min(b.AbsoluteSize.X, b.AbsoluteSize.Y) / 2 + 0.5))
		return
	end
	remap(b)
	if b.BackgroundTransparency < 1 then
		corner(b, 15) -- PP pill buttons
	end
	b:GetPropertyChangedSignal("BackgroundColor3"):Connect(function()
		remap(b)
	end)
end

local function styleFrame(f: Frame, isTop: boolean)
	if styled[f] then
		return
	end
	styled[f] = true
	remap(f)
	if not isTop or f.BackgroundTransparency >= 0.95 then
		return
	end
	local big = f.Size.X.Offset >= 380 and f.Size.Y.Offset >= 250
	if big then
		-- PP panels: orange outline, 18 px corners
		corner(f, 18)
		stroke(f, PP_ORANGE, 2)
		f.BackgroundTransparency = math.min(f.BackgroundTransparency, 0.03)
	else
		corner(f, math.clamp(math.floor(f.Size.Y.Offset / 2), 10, 23))
	end
end

local function visit(d: Instance, gui: ScreenGui)
	if d:IsA("TextButton") then
		styleButton(d)
	elseif d:IsA("Frame") then
		styleFrame(d, d.Parent == gui)
	elseif d:IsA("TextLabel") then
		d.Font = if d.Font == Enum.Font.GothamMedium or d.Font == Enum.Font.Gotham then d.Font else FONT
	end
end

---------------------------------------------------------------- left menu badges (like PP's Shop / Goals / Settings)
local BADGES = {
	{ gui = "LockerHUD", text = "LOCKER", label = "SHOP", order = 1 },
	{ gui = "SettingsHUD", text = "SETTINGS", label = "SETUP", order = 2 },
	{ gui = "PrivateServerHUD", text = "SERVER", label = "SERVER", order = 3 },
}
local function makeBadge(b: TextButton, label: string, order: number)
	b.Text = label
	b.TextScaled = false
	b.TextSize = 14
	b.TextWrapped = true
	b.Font = FONT
	b.TextColor3 = WHITE
	b.BackgroundColor3 = PP_NAVY
	b.BackgroundTransparency = 0.15
	b.AnchorPoint = Vector2.new(0, 0.5)
	b.Size = UDim2.fromOffset(60, 60)
	b.Position = UDim2.new(0, 12, 0.5, -70 + (order - 1) * 70)
	corner(b, 30)
	stroke(b, PP_ORANGE, 2)
	local t = b:FindFirstChildOfClass("UITextSizeConstraint")
	if t then
		t:Destroy()
	end
	-- the owning HUD rewrites its button text (e.g. "LOCKER (X)" on gamepad): keep the badge label
	b:GetPropertyChangedSignal("Text"):Connect(function()
		if b.Text ~= label then
			b.Text = label
		end
	end)
	b:GetPropertyChangedSignal("BackgroundColor3"):Connect(function()
		if b.BackgroundColor3 ~= PP_NAVY then
			b.BackgroundColor3 = PP_NAVY
		end
	end)
end

local function themeGui(gui: ScreenGui)
	if not AR_GUIS[gui.Name] then
		return
	end
	task.wait(0.5) -- let the HUD build itself first
	for _, badge in BADGES do
		if badge.gui == gui.Name then
			for _, c in gui:GetChildren() do
				if c:IsA("TextButton") and c.Text == badge.text then
					styled[c] = true -- badge, not a pill
					makeBadge(c, badge.label, badge.order)
				end
			end
		end
	end
	for _, d in gui:GetDescendants() do
		visit(d, gui)
	end
	gui.DescendantAdded:Connect(function(d)
		task.defer(visit, d, gui)
	end)
end

for _, g in pg:GetChildren() do
	if g:IsA("ScreenGui") then
		task.spawn(themeGui, g)
	end
end
pg.ChildAdded:Connect(function(g)
	if g:IsA("ScreenGui") then
		task.spawn(themeGui, g)
	end
end)
