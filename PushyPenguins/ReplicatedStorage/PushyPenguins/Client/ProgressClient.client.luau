--[[
	ProgressClient (RunContext = Client) - shows progression state and menus:
	  * Snowflake counter + level bar (top right), reward popups, level-up and achievement toasts
	  * hides Golden Fish you already own
	  * menu buttons: Achievements, Settings (reduced weather / motion, hints)
	  * Mountain Lift panel (region teleport) opened from the village lift booth
	All state comes from the server (DataSync / RewardEvent); the client never grants anything.
--]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local player = Players.LocalPlayer
local PP = ReplicatedStorage:WaitForChild("PushyPenguins")
local remotes = PP:WaitForChild("Remotes")
local Achievements = require(PP.Config.Achievements)
local hud = player:WaitForChild("PlayerGui"):WaitForChild("PenguinHUD")
local notify = PP.Client:WaitForChild("Notify", 10)

local NAVY = Color3.fromRGB(22, 36, 72)
local ORANGE = Color3.fromRGB(255, 160, 70)
local FONT = Enum.Font.FredokaOne
local state = nil

local function make(class, props, parent)
	local i = Instance.new(class)
	for k, v in props do (i :: any)[k] = v end
	i.Parent = parent
	return i
end
local function round(p, r) make("UICorner", { CornerRadius = UDim.new(0, r or 12) }, p) end

---------------------------------------------------------------- counter
local counter = make("Frame", { Name = "Snowflakes", AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -12, 0, 10), Size = UDim2.fromOffset(190, 56), BackgroundColor3 = NAVY, BackgroundTransparency = 0.2 }, hud)
round(counter, 16)
local flakes = make("TextLabel", { BackgroundTransparency = 1, Size = UDim2.new(1, -12, 0, 32), Position = UDim2.fromOffset(6, 2), Font = FONT, TextSize = 24, TextColor3 = Color3.new(1, 1, 1), TextXAlignment = Enum.TextXAlignment.Right, Text = "❄ 0" }, counter)
local levelText = make("TextLabel", { BackgroundTransparency = 1, Size = UDim2.new(0, 70, 0, 18), Position = UDim2.fromOffset(10, 32), Font = FONT, TextSize = 14, TextColor3 = Color3.fromRGB(200, 220, 255), TextXAlignment = Enum.TextXAlignment.Left, Text = "Lv 1" }, counter)
local barBack = make("Frame", { BackgroundColor3 = Color3.fromRGB(60, 80, 130), BorderSizePixel = 0, Position = UDim2.fromOffset(62, 38), Size = UDim2.new(1, -74, 0, 6) }, counter)
round(barBack, 3)
local barFill = make("Frame", { BackgroundColor3 = ORANGE, BorderSizePixel = 0, Size = UDim2.fromScale(0, 1) }, barBack)
round(barFill, 3)

local function refreshCounter()
	if not state then return end
	flakes.Text = "❄ " .. tostring(state.snowflakes)
	levelText.Text = "Lv " .. tostring(state.level)
	TweenService:Create(barFill, TweenInfo.new(0.4), { Size = UDim2.fromScale(math.clamp(state.levelXp / math.max(1, state.levelNeed), 0, 1), 1) }):Play()
end

-- floating "+N" popups
local popupY = 0
local function popup(text: string)
	local l = make("TextLabel", { BackgroundTransparency = 1, AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -16, 0, 70 + popupY), Size = UDim2.fromOffset(260, 24), Font = FONT, TextSize = 20, TextColor3 = Color3.fromRGB(255, 230, 140), TextStrokeTransparency = 0.5, TextXAlignment = Enum.TextXAlignment.Right, Text = text }, hud)
	popupY = (popupY + 26) % 130
	TweenService:Create(l, TweenInfo.new(2.2), { Position = l.Position - UDim2.fromOffset(0, 30), TextTransparency = 1, TextStrokeTransparency = 1 }):Play()
	task.delay(2.3, function() l:Destroy() end)
end

---------------------------------------------------------------- collectibles
local function refreshCollectibles()
	if not state then return end
	for _, fish in CollectionService:GetTagged("Collectible") do
		local owned = state.collectibles[fish:GetAttribute("CollectibleId")] == true
		for _, d in fish:GetDescendants() do
			if d:IsA("BasePart") then
				d.LocalTransparencyModifier = if owned then 0.85 else 0
				if owned then d.CanCollide = false end -- collected fish are ghosts you pass through
			end
			if d:IsA("Sparkles") or d:IsA("PointLight") then d.Enabled = not owned end
		end
		if fish:IsA("BasePart") then
			fish.LocalTransparencyModifier = if owned then 0.85 else 0
			if owned then fish.CanCollide = false end
		end
	end
end
CollectionService:GetInstanceAddedSignal("Collectible"):Connect(function() task.defer(refreshCollectibles) end)

---------------------------------------------------------------- panels
local function panel(name: string, title: string)
	local f = make("Frame", { Name = name, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(460, 420), BackgroundColor3 = NAVY, BackgroundTransparency = 0.05, Visible = false, ZIndex = 20 }, hud)
	round(f, 18)
	make("UIStroke", { Color = Color3.fromRGB(150, 200, 255), Thickness = 2 }, f)
	make("TextLabel", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 50), Font = FONT, TextSize = 28, TextColor3 = Color3.new(1, 1, 1), Text = title, ZIndex = 21 }, f)
	local close = make("TextButton", { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -10, 0, 10), Size = UDim2.fromOffset(34, 34), BackgroundColor3 = Color3.fromRGB(230, 90, 80), Font = FONT, TextSize = 20, TextColor3 = Color3.new(1, 1, 1), Text = "X", ZIndex = 22 }, f)
	round(close, 17)
	close.Activated:Connect(function() f.Visible = false end)
	local list = make("ScrollingFrame", { Name = "List", BackgroundTransparency = 1, Position = UDim2.fromOffset(16, 56), Size = UDim2.new(1, -32, 1, -72), CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y, ScrollBarThickness = 6, ZIndex = 21 }, f)
	make("UIListLayout", { Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder }, list)
	return f, list
end

local panels = {}
local function openOnly(target)
	for _, p in panels do p.Visible = (p == target) and not p.Visible end
end

local achPanel, achList = panel("AchievementsPanel", "Achievements")
local setPanel, setList = panel("SettingsPanel", "Settings")
local liftPanel, liftList = panel("LiftPanel", "Mountain Lift")
panels = { achPanel, setPanel, liftPanel }

local function row(list, height)
	local r = make("Frame", { BackgroundColor3 = Color3.fromRGB(40, 60, 110), Size = UDim2.new(1, -8, 0, height), ZIndex = 21 }, list)
	round(r, 10)
	return r
end

local function refreshAchievements()
	for _, c in achList:GetChildren() do if c:IsA("Frame") then c:Destroy() end end
	local got = 0
	for i, a in Achievements.list do
		local have = state and state.achievements[a.id] ~= nil
		if have then got += 1 end
		local r = row(achList, 56)
		r.LayoutOrder = (if have then 0 else 100) + i
		r.BackgroundColor3 = if have then Color3.fromRGB(50, 110, 80) else Color3.fromRGB(40, 60, 110)
		make("TextLabel", { BackgroundTransparency = 1, Position = UDim2.fromOffset(12, 4), Size = UDim2.new(1, -90, 0, 24), Font = FONT, TextSize = 19, TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = Color3.new(1, 1, 1), Text = (if have then "✔ " else "") .. a.name, ZIndex = 22 }, r)
		make("TextLabel", { BackgroundTransparency = 1, Position = UDim2.fromOffset(12, 28), Size = UDim2.new(1, -90, 0, 20), Font = Enum.Font.Gotham, TextSize = 13, TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = Color3.fromRGB(200, 215, 240), Text = a.description, ZIndex = 22 }, r)
		make("TextLabel", { BackgroundTransparency = 1, AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -10, 0, 0), Size = UDim2.new(0, 80, 1, 0), Font = FONT, TextSize = 16, TextColor3 = Color3.fromRGB(255, 220, 130), Text = "❄ " .. a.reward, ZIndex = 22 }, r)
	end
	achPanel:FindFirstChildOfClass("TextLabel").Text = string.format("Achievements  %d/%d", got, #Achievements.list)
end

local settingDefs = {
	{ key = "reducedWeather", label = "Reduced weather effects" },
	{ key = "reducedMotion", label = "Reduced camera shake / motion" },
	{ key = "showHints", label = "Show control hints" },
}
local function refreshSettings()
	for _, c in setList:GetChildren() do if c:IsA("Frame") then c:Destroy() end end
	for i, def in settingDefs do
		local on = state and state.settings[def.key] == true
		local r = row(setList, 50)
		r.LayoutOrder = i
		make("TextLabel", { BackgroundTransparency = 1, Position = UDim2.fromOffset(12, 0), Size = UDim2.new(1, -110, 1, 0), Font = FONT, TextSize = 18, TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = Color3.new(1, 1, 1), Text = def.label, ZIndex = 22 }, r)
		local b = make("TextButton", { AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -10, 0.5, 0), Size = UDim2.fromOffset(80, 32), BackgroundColor3 = if on then Color3.fromRGB(70, 180, 110) else Color3.fromRGB(110, 120, 150), Font = FONT, TextSize = 16, TextColor3 = Color3.new(1, 1, 1), Text = if on then "ON" else "OFF", ZIndex = 22 }, r)
		round(b, 16)
		b.Activated:Connect(function()
			remotes.UpdateSetting:FireServer(def.key, not on)
		end)
	end
	-- volume rows:  label   [-]  70%  [+]
	for i, def in { { key = "musicVolume", label = "Music volume", default = 0.5 }, { key = "sfxVolume", label = "Effects volume", default = 0.8 } } do
		local v = state and type(state.settings[def.key]) == "number" and state.settings[def.key] or def.default
		local r = row(setList, 50)
		r.LayoutOrder = 100 + i
		make("TextLabel", { BackgroundTransparency = 1, Position = UDim2.fromOffset(12, 0), Size = UDim2.new(1, -170, 1, 0), Font = FONT, TextSize = 18, TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = Color3.new(1, 1, 1), Text = def.label, ZIndex = 22 }, r)
		make("TextLabel", { BackgroundTransparency = 1, AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -52, 0.5, 0), Size = UDim2.fromOffset(56, 32), Font = FONT, TextSize = 17, TextColor3 = Color3.new(1, 1, 1), Text = if v <= 0.001 then "Off" else string.format("%d%%", math.floor(v * 100 + 0.5)), ZIndex = 22 }, r)
		for _, step in { { -0.1, "−", -112 }, { 0.1, "+", -10 } } do
			local b = make("TextButton", { Name = if step[1] > 0 then def.key .. "Up" else def.key .. "Down", AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, step[3], 0.5, 0), Size = UDim2.fromOffset(40, 32), BackgroundColor3 = ORANGE, Font = FONT, TextSize = 22, TextColor3 = Color3.new(1, 1, 1), Text = step[2], ZIndex = 22 }, r)
			round(b, 16)
			b.Activated:Connect(function()
				local nv = math.clamp(math.floor((v + step[1]) * 10 + 0.5) / 10, 0, 1)
				if nv ~= v then remotes.UpdateSetting:FireServer(def.key, nv) end
			end)
		end
	end
end

local REGION_NAMES = { "Snowy Foothills", "Glacier Falls", "Crystal Caverns", "Blizzard Ridge", "Frozen Peak", "The Summit" }
local REGION_START_ORDER = { 1, 10, 19, 28, 37, 46 }
local function refreshLift()
	for _, c in liftList:GetChildren() do if c:IsA("Frame") then c:Destroy() end end
	local highest = state and state.mountain.highest or 0
	for i, name in REGION_NAMES do
		local unlocked = highest >= REGION_START_ORDER[i] or i == 1
		local r = row(liftList, 50)
		r.LayoutOrder = i
		make("TextLabel", { BackgroundTransparency = 1, Position = UDim2.fromOffset(12, 0), Size = UDim2.new(1, -120, 1, 0), Font = FONT, TextSize = 19, TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = if unlocked then Color3.new(1, 1, 1) else Color3.fromRGB(140, 150, 175), Text = string.format("%d. %s", i, name), ZIndex = 22 }, r)
		local b = make("TextButton", { AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -10, 0.5, 0), Size = UDim2.fromOffset(96, 32), BackgroundColor3 = if unlocked then ORANGE else Color3.fromRGB(90, 100, 130), AutoButtonColor = unlocked, Font = FONT, TextSize = 16, TextColor3 = Color3.new(1, 1, 1), Text = if unlocked then "Go!" else "Locked", ZIndex = 22 }, r)
		round(b, 16)
		if unlocked then
			b.Activated:Connect(function()
				remotes.RegionTeleport:FireServer(i)
				liftPanel.Visible = false
			end)
		end
	end
end

-- menu buttons (left side)
local menu = make("Frame", { Name = "Menu", BackgroundTransparency = 1, Position = UDim2.new(0, 12, 0.35, 0), Size = UDim2.fromOffset(60, 200) }, hud)
make("UIListLayout", { Padding = UDim.new(0, 10), SortOrder = Enum.SortOrder.LayoutOrder }, menu)
local menuCount = 0
local function menuButton(text: string, target)
	menuCount += 1
	local b = make("TextButton", { LayoutOrder = menuCount, Size = UDim2.fromOffset(60, 60), BackgroundColor3 = NAVY, BackgroundTransparency = 0.15, Font = FONT, TextSize = 13, TextWrapped = true, TextColor3 = Color3.new(1, 1, 1), Text = text }, menu)
	round(b, 30)
	make("UIStroke", { Color = ORANGE, Thickness = 2 }, b)
	b.Activated:Connect(function() openOnly(target) end)
	return b
end
menuButton("🏆\nGoals", achPanel)
menuButton("⚙\nSettings", setPanel)

ProximityPromptService.PromptTriggered:Connect(function(prompt)
	if prompt.Name == "LiftPrompt" then
		refreshLift()
		openOnly(liftPanel)
	end
end)

---------------------------------------------------------------- server events
remotes:WaitForChild("DataSync").OnClientEvent:Connect(function(snapshot)
	state = snapshot
	refreshCounter()
	refreshCollectibles()
	refreshAchievements()
	refreshSettings()
	if liftPanel.Visible then refreshLift() end
end)
-- 2026-12-18: ask for the snapshot in case it was sent before this script listened
local rs = remotes:WaitForChild("RequestSync", 10)
if rs then (rs :: RemoteEvent):FireServer() end

remotes:WaitForChild("RewardEvent").OnClientEvent:Connect(function(kind, a, b)
	if kind == "Reward" then
		popup(string.format("+%d ❄  %s", a, b))
	elseif kind == "LevelUp" then
		if notify then notify:Fire("Level " .. a .. "!", "You're getting good at this.", Color3.fromRGB(255, 200, 90), 2.5) end
	elseif kind == "Achievement" then
		local def = Achievements.byId[a]
		if def and notify then notify:Fire("🏆 " .. def.name, def.description, Color3.fromRGB(140, 230, 160), 3.5) end
	elseif kind == "Collected" then
		popup("Golden Fish found!")
	elseif kind == "Travel" then -- Avalanche Rush portal
		if notify then notify:Fire("Avalanche Rush", tostring(a), Color3.fromRGB(90, 215, 255), 2.5) end
	end
end)

if player:GetAttribute("DataSaveable") == false then
	popup("Saving is unavailable right now")
end
