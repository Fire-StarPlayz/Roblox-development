--!strict
--[[
	PrivateServerHUD (client, RunContext Client) - Milestone 12. Only the private server owner sees a
	SERVER button (lobby). Each row cycles a setting through the server's whitelist via
	Remotes.PrivateServerRequest; the server checks ownership and values. Everyone sees a small
	"Private server - custom rules (unranked)" note when settings are not standard.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local AR = ReplicatedStorage:WaitForChild("AvalancheRush")
local GameModes = require(AR.Shared.GameModes)
local player = Players.LocalPlayer

local NAVY = Color3.fromRGB(18, 32, 68)
local ICE = Color3.fromRGB(225, 240, 255)
local CYAN = Color3.fromRGB(60, 220, 255)
local GOLD = Color3.fromRGB(255, 220, 90)
local PINK = Color3.fromRGB(255, 120, 200)

local OPTIONS: { { key: string, attr: string, label: string, values: { any } } } = {
	{ key = "mode", attr = "PS_Mode", label = "Race mode", values = { "Rotation", "Rush", "Mayhem", "Speed", "Crystal", "TimeTrial" } },
	{ key = "interaction", attr = "PS_Interaction", label = "Bumps", values = { "Normal", "Gentle", "Bouncy" } },
	{ key = "obstacles", attr = "PS_Obstacles", label = "Obstacles", values = { "Normal", "Light", "Full" } },
	{ key = "npcs", attr = "PS_Npcs", label = "NPC racers", values = { true, false } },
	{ key = "intermission", attr = "PS_Intermission", label = "Time between races", values = { 15, 30, 45 } },
	{ key = "time", attr = "PS_Time", label = "Time of day", values = { "Cycle", "Day", "Night" } },
	{ key = "items", attr = "PS_Items", label = "Power-ups", values = { "On", "Off" } },
}
local TIME_NAMES = { Cycle = "Day & night", Day = "Always day", Night = "Always night" }

local gui = Instance.new("ScreenGui")
gui.Name = "PrivateServerHUD"
gui.ResetOnSpawn = false
gui.DisplayOrder = 6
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

local openBtn = button(gui, "SERVER", UDim2.fromOffset(248, 100), UDim2.fromOffset(100, 34), GOLD)
openBtn.Visible = false
local panel = Instance.new("Frame")
panel.Name = "ServerSettings"
panel.AnchorPoint = Vector2.new(0.5, 0.5)
panel.Position = UDim2.fromScale(0.5, 0.5)
panel.Size = UDim2.fromOffset(420, 430)
panel.BackgroundColor3 = NAVY
panel.BackgroundTransparency = 0.05
panel.Visible = false
corner(panel, 14)
panel.Parent = gui
label(panel, { Position = UDim2.fromOffset(16, 8), Size = UDim2.new(1, -70, 0, 30), TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = GOLD, Text = "PRIVATE SERVER" })
local closeBtn = button(panel, "X", UDim2.new(1, -44, 0, 8), UDim2.fromOffset(32, 30), PINK)
local rankedLbl = label(panel, { Position = UDim2.new(0, 16, 1, -40), Size = UDim2.new(1, -32, 0, 26), Text = "" })
local msgLbl = label(panel, { Position = UDim2.new(0, 16, 1, -66), Size = UDim2.new(1, -32, 0, 22), TextColor3 = CYAN, Text = "" })

local function display(v: any): string
	if v == true then
		return "On"
	elseif v == false then
		return "Off"
	elseif type(v) == "number" then
		return tostring(v) .. " s"
	elseif type(v) == "string" and TIME_NAMES[v] then
		return TIME_NAMES[v]
	elseif type(v) == "string" and GameModes.Modes[v] then
		return GameModes.Modes[v].name
	end
	return tostring(v)
end

local valueButtons: { [string]: TextButton } = {}
for i, opt in OPTIONS do
	local y = 46 + (i - 1) * 38
	label(panel, { Position = UDim2.fromOffset(16, y + 4), Size = UDim2.fromOffset(190, 26), TextXAlignment = Enum.TextXAlignment.Left, Text = opt.label })
	local b = button(panel, "", UDim2.fromOffset(210, y), UDim2.fromOffset(190, 32), CYAN)
	valueButtons[opt.key] = b
	b.Activated:Connect(function()
		local cur = workspace:GetAttribute(opt.attr)
		local idx = table.find(opt.values, cur) or 0
		local nextV = opt.values[idx % #opt.values + 1]
		local rf = AR.Remotes:FindFirstChild("PrivateServerRequest") :: RemoteFunction?
		if not rf then
			return
		end
		task.spawn(function()
			local ok, _okServer, msg = pcall(function()
				return (rf :: RemoteFunction):InvokeServer("Set", opt.key, nextV)
			end)
			msgLbl.Text = if ok and type(msg) == "string" then msg else "Couldn't change that - try again"
		end)
	end)
end
label(panel, { Position = UDim2.new(0, 16, 1, -92), Size = UDim2.new(1, -32, 0, 20), TextColor3 = Color3.fromRGB(160, 175, 200),
	Text = "Changes apply from the next race. Speed and jumps are always standard." })

local note = label(gui, { AnchorPoint = Vector2.new(0, 0), Position = UDim2.fromOffset(16, 140), Size = UDim2.fromOffset(330, 20), TextXAlignment = Enum.TextXAlignment.Left,
	TextColor3 = GOLD, TextStrokeColor3 = NAVY, TextStrokeTransparency = 0.3, Visible = false, Text = "" })

openBtn.Activated:Connect(function()
	panel.Visible = not panel.Visible
end)
closeBtn.Activated:Connect(function()
	panel.Visible = false
end)

RunService.RenderStepped:Connect(function()
	local isPrivate = workspace:GetAttribute("PrivateServer") == true
	local running = player:GetAttribute("RunActive") == true or player:GetAttribute("InRace") == true
	local owner = isPrivate and workspace:GetAttribute("PrivateOwnerId") == player.UserId
	openBtn.Visible = owner and not running
	if (running or not owner) and panel.Visible then
		panel.Visible = false
	end
	local ranked = workspace:GetAttribute("PS_Ranked") ~= false
	note.Visible = isPrivate and not running
	note.Text = if ranked then "Private server - standard rules" else "Private server - custom rules (unranked)"
	if panel.Visible then
		for _, opt in OPTIONS do
			valueButtons[opt.key].Text = display(workspace:GetAttribute(opt.attr))
		end
		rankedLbl.Text = if ranked then "Standard rules: records and the Time Trial board count" else "Custom rules: races here don't change records"
		rankedLbl.TextColor3 = if ranked then Color3.fromRGB(150, 255, 90) else PINK
	end
end)
