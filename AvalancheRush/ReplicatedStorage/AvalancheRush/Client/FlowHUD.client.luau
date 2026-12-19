--!strict
--[[
	FlowHUD (client, display only) - Milestone 6. Everything scored here comes from the server
	(FlowService via Remotes.FlowEvent + Player attrs Flow / Combo / RunFlakes / Snowflakes).
	  * Snowflake counter (top right), Flow + combo meter and a "?" card explaining the points (left)
	  * Challenge panel (left): name, hint, progress, then a check / cross result (not colour-only)
	  * Popups for rings, close calls, clean landings, challenges, combo end (spaced, never stacked up)
	  * Snowflake pickups: hidden + sparkle instantly on a local swept check (cosmetic prediction),
	    confirmed by the server; all flakes come back at the start of each run. Nearby flakes spin.
	ReducedMotion (Player attr) turns off sparkles, spinning and pop scaling.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local AR = ReplicatedStorage:WaitForChild("AvalancheRush")
local FlowConfig = require(AR.Config.FlowConfig)
local CourseVariation = require(AR.Shared.CourseVariation)
local courseData = require(AR:WaitForChild("Courses"):WaitForChild(workspace:GetAttribute("CourseId") or "GreatAvalanche")) :: any
local player = Players.LocalPlayer

-- M7: only this round's trail (A or B per leg) is shown / collectable
local function flakeOn(id: number): boolean
	local row = courseData.flakes and courseData.flakes[id]
	return row ~= nil and CourseVariation.flakeOn(row)
end

local NAVY = Color3.fromRGB(18, 32, 68)
local ICE = Color3.fromRGB(225, 240, 255)
local CYAN = Color3.fromRGB(60, 220, 255)
local LIME = Color3.fromRGB(150, 255, 90)
local GOLD = Color3.fromRGB(255, 220, 90)
local PINK = Color3.fromRGB(255, 120, 200)
local ORANGE = Color3.fromRGB(255, 160, 60)

local function reduced(): boolean
	return player:GetAttribute("ReducedMotion") == true
end

local gui = Instance.new("ScreenGui")
gui.Name = "FlowHUD"
gui.ResetOnSpawn = false
gui.DisplayOrder = 4
gui.Parent = player:WaitForChild("PlayerGui")

local function corner(parent: Instance, r: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, r)
	c.Parent = parent
end
local function panel(name: string, pos: UDim2, size: UDim2): Frame
	local f = Instance.new("Frame")
	f.Name = name
	f.Position = pos
	f.Size = size
	f.BackgroundColor3 = NAVY
	f.BackgroundTransparency = 0.15
	corner(f, 12)
	f.Parent = gui
	return f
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

local function commas(n: number): string
	local s = tostring(math.floor(n))
	local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	return (out:gsub("^,", ""))
end

-- Snowflake counter (top right, under START)
local flakePanel = panel("Snowflakes", UDim2.new(1, -112, 0, 62), UDim2.fromOffset(100, 34))
local flakeText = label(flakePanel, { Size = UDim2.new(1, -12, 1, -8), Position = UDim2.fromOffset(6, 4), TextColor3 = CYAN, Text = "* 0" })

-- Flow + combo (left, under placement)
local flowPanel = panel("Flow", UDim2.fromOffset(16, 100), UDim2.fromOffset(170, 56))
flowPanel.Visible = false
local flowText = label(flowPanel, { Position = UDim2.fromOffset(10, 4), Size = UDim2.new(1, -40, 0, 28), TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = GOLD, Text = "FLOW 0" })
local comboText = label(flowPanel, { Position = UDim2.fromOffset(10, 32), Size = UDim2.new(1, -20, 0, 18), TextXAlignment = Enum.TextXAlignment.Left, Text = "" })
local help = Instance.new("TextButton")
help.Name = "Help"
help.Position = UDim2.new(1, -30, 0, 6)
help.Size = UDim2.fromOffset(24, 24)
help.BackgroundColor3 = CYAN
help.Font = Enum.Font.FredokaOne
help.TextScaled = true
help.TextColor3 = NAVY
help.Text = "?"
corner(help, 12)
help.Parent = flowPanel

local P = FlowConfig.Points
local card = panel("HowFlowWorks", UDim2.fromOffset(192, 100), UDim2.fromOffset(270, 196))
card.Visible = false
label(card, { Position = UDim2.fromOffset(10, 6), Size = UDim2.new(1, -20, 0, 24), TextColor3 = GOLD, Text = "HOW FLOW WORKS" })
label(card, {
	Position = UDim2.fromOffset(12, 34), Size = UDim2.new(1, -24, 1, -40), TextScaled = false, TextSize = 15, TextWrapped = true,
	TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top,
	Text = string.format("Snowflake +%d   Ring +%d\nClose call +%d   Clean landing +%d\nChallenge +%d\n\nEach success in a row raises your combo: x%.2f per step, up to x%.0f. A bump ends the combo but never takes points away. Flow is just for fun - you never need it to finish.",
		P.Flake, P.Ring, P.NearMiss, P.CleanLanding, P.Challenge, FlowConfig.ComboStep, 1 + FlowConfig.ComboStep * FlowConfig.ComboCap),
})
help.Activated:Connect(function()
	card.Visible = not card.Visible
end)

-- challenge panel (right side, left of the progress bar; clear of the controls card)
local chPanel = panel("Challenge", UDim2.new(1, -296, 0, 108), UDim2.fromOffset(240, 66))
chPanel.Visible = false
local chName = label(chPanel, { Position = UDim2.fromOffset(10, 4), Size = UDim2.new(1, -20, 0, 26), TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = GOLD, Text = "" })
local chInfo = label(chPanel, { Position = UDim2.fromOffset(10, 34), Size = UDim2.new(1, -20, 0, 22), TextXAlignment = Enum.TextXAlignment.Left, Text = "" })
local chStroke = Instance.new("UIStroke")
chStroke.Color = GOLD
chStroke.Thickness = 2
chStroke.Parent = chPanel

-- popups (lower centre)
local popQueue: { { text: string, color: Color3 } } = {}
local lastPop = 0
local function popup(text: string, color: Color3)
	if #popQueue < 3 then
		table.insert(popQueue, { text = text, color = color })
	end
end
local function showPop(item)
	local l = label(gui, { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.64), Size = UDim2.fromOffset(320, 34), TextColor3 = item.color, TextStrokeColor3 = NAVY, TextStrokeTransparency = 0.1, Text = item.text })
	local info = TweenInfo.new(1.1, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	TweenService:Create(l, info, { Position = UDim2.fromScale(0.5, 0.56), TextTransparency = 1, TextStrokeTransparency = 1 }):Play()
	if not reduced() then
		l.Size = UDim2.fromOffset(380, 42)
		TweenService:Create(l, TweenInfo.new(0.2, Enum.EasingStyle.Back), { Size = UDim2.fromOffset(320, 34) }):Play()
	end
	task.delay(1.2, function()
		l:Destroy()
	end)
end

-- run summary (lower centre, after a finish)
local summary = panel("RunSummary", UDim2.new(0.5, -180, 1, -178), UDim2.fromOffset(360, 46))
summary.Visible = false
local summaryText = label(summary, { Position = UDim2.fromOffset(10, 6), Size = UDim2.new(1, -20, 1, -12), TextColor3 = GOLD, Text = "" })

-- snowflake models ---------------------------------------------------------------
local flakeModels: { [number]: Model } = {}
local taken: { [number]: boolean } = {}
local function indexFlake(m: Instance)
	if m:IsA("Model") then
		local id = m:GetAttribute("FlakeId")
		if typeof(id) == "number" then
			flakeModels[id] = m
			local hide = taken[id] or not flakeOn(id)
			for _, p in m:GetChildren() do
				if p:IsA("BasePart") then
					p.Transparency = if hide then 1 else 0
				end
			end
		end
	end
end
local world = workspace:WaitForChild("World")
world.DescendantAdded:Connect(function(d)
	if d:IsA("Model") and d.Parent and d.Parent.Name == "Flakes" then
		task.defer(indexFlake, d)
	end
end)
for _, d in world:GetDescendants() do
	if d:IsA("Model") and d.Parent and d.Parent.Name == "Flakes" then
		indexFlake(d)
	end
end

local sparkPart = Instance.new("Part")
sparkPart.Name = "FlakeSparkle"
sparkPart.Anchored, sparkPart.CanCollide, sparkPart.CanQuery, sparkPart.CanTouch = true, false, false, false
sparkPart.Transparency = 1
sparkPart.Size = Vector3.one
sparkPart.Parent = workspace
local emitter = Instance.new("ParticleEmitter")
emitter.Enabled = false
emitter.Color = ColorSequence.new(CYAN, Color3.new(1, 1, 1))
emitter.LightEmission = 1
emitter.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.6), NumberSequenceKeypoint.new(1, 0) })
emitter.Lifetime = NumberRange.new(0.35, 0.6)
emitter.Speed = NumberRange.new(8, 14)
emitter.SpreadAngle = Vector2.new(180, 180)
emitter.Parent = sparkPart

local function takeFlake(id: number, sparkle: boolean)
	if taken[id] then
		return
	end
	taken[id] = true
	local m = flakeModels[id]
	if m then
		if sparkle and not reduced() then
			sparkPart.Position = m:GetPivot().Position
			emitter:Emit(14)
		end
		for _, p in m:GetChildren() do
			if p:IsA("BasePart") then
				p.Transparency = 1
			end
		end
	end
end
local function resetFlakes()
	table.clear(taken)
	for id, m in flakeModels do
		local on = flakeOn(id)
		for _, p in m:GetChildren() do
			if p:IsA("BasePart") then
				p.Transparency = if on then 0 else 1
			end
		end
	end
end
-- 2026-12-18: a new round re-shows this round's trail and hides the last round's. Deferred +
-- repeated: CourseVariation may read the new seed after this handler runs, which left the old
-- trail's snowflakes visible.
local function reindexFlakes()
	table.clear(taken)
	for id, m in flakeModels do
		if m.Parent then
			indexFlake(m)
		else
			flakeModels[id] = nil
		end
	end
end
workspace:GetAttributeChangedSignal("RoundSeed"):Connect(function()
	task.defer(reindexFlakes)
	task.delay(0.5, reindexFlakes)
end)
workspace:GetAttributeChangedSignal("RaceState"):Connect(function()
	local s = workspace:GetAttribute("RaceState")
	if s == "LoadingPlayers" or s == "Cleanup" then
		task.defer(reindexFlakes)
	end
end)

-- server events --------------------------------------------------------------------
local chToken = 0
local function setChallenge(name: string?, info: string?, stroke: Color3?)
	chPanel.Visible = name ~= nil
	chName.Text = name or ""
	chInfo.Text = info or ""
	chStroke.Color = stroke or GOLD
end
local current: { [string]: any }? = nil
;(AR.Remotes:WaitForChild("FlowEvent") :: RemoteEvent).OnClientEvent:Connect(function(kind: string, data: any)
	data = if typeof(data) == "table" then data else {}
	if kind == "RunStart" then
		resetFlakes()
		summary.Visible = false
		setChallenge(nil)
	elseif kind == "Flake" then
		takeFlake(data.id, true)
	elseif kind == "Ring" or kind == "NearMiss" or kind == "CleanLanding" then
		popup(string.format("%s  +%d", data.label, data.points), if kind == "NearMiss" then PINK elseif kind == "Ring" then ORANGE else LIME)
	elseif kind == "ComboEnd" then
		popup(string.format("Combo ended (%d)", data.combo), ICE)
	elseif kind == "ChallengeStart" then
		chToken += 1
		current = data
		local info = data.hint
		if (data.kind == "Rings" or data.kind == "Flakes") and typeof(data.target) == "number" then
			info = string.format("%s  0/%d", data.hint, data.target)
		end
		setChallenge("CHALLENGE: " .. string.upper(data.name), info)
	elseif kind == "ChallengeProgress" then
		if data.failed then
			chInfo.Text = "x  Bumped - keep sliding!"
			chStroke.Color = PINK
		elseif current and typeof(data.count) == "number" then
			chInfo.Text = string.format("%s  %d/%d", current.hint, data.count, data.target)
		end
	elseif kind == "Challenge" or kind == "ChallengeFailed" then
		local ok = kind == "Challenge"
		setChallenge("CHALLENGE: " .. string.upper(data.name or ""), if ok then string.format("COMPLETE!  +%d  +%d snowflakes", data.points or 0, data.snowflakes or 0) else "x  Missed this time", if ok then LIME else PINK)
		if ok then
			popup(string.format("%s  +%d", data.label, data.points), LIME)
		end
		chToken += 1
		local token = chToken
		task.delay(2.5, function()
			if token == chToken then
				setChallenge(nil)
			end
		end)
	elseif kind == "Summary" then
		summaryText.Text = string.format("FLOW %s   *%d snowflakes   %d/%d challenges", commas(data.flow or 0), data.flakes or 0, data.challenges or 0, data.total or 0)
		summary.Visible = true
		task.delay(8, function()
			summary.Visible = false
		end)
	elseif kind == "Placement" then
		popup(string.format("Podium bonus  +%d snowflakes", data.snowflakes or 0), GOLD)
	end
end)

-- per frame ------------------------------------------------------------------------
local prevPos: Vector3? = nil
local spin = 0
RunService.RenderStepped:Connect(function(dt)
	local now = os.clock()
	if #popQueue > 0 and now - lastPop > 0.4 then
		lastPop = now
		showPop(table.remove(popQueue, 1))
	end
	flakeText.Text = "* " .. commas(player:GetAttribute("Snowflakes") or 0)
	local running = player:GetAttribute("RunActive") == true
	flowPanel.Visible = running or summary.Visible
	if not running then
		card.Visible = card.Visible and flowPanel.Visible
	end
	flowText.Text = "FLOW " .. commas(player:GetAttribute("Flow") or 0)
	local combo = player:GetAttribute("Combo") or 0
	comboText.Text = if combo >= 2 then string.format("COMBO %d   x%.2f", combo, 1 + FlowConfig.ComboStep * math.min(combo, FlowConfig.ComboCap)) else ""
	comboText.TextColor3 = if combo >= FlowConfig.ComboCap then ORANGE else ICE
	-- local pickup prediction + spinning nearby flakes
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root then
		return
	end
	local pos = root.Position
	local prev = prevPos or pos
	prevPos = pos
	if (pos - prev).Magnitude > 60 then
		prev = pos
	end
	spin += dt * 2
	local ab = pos - prev
	local len2 = ab:Dot(ab)
	for id, m in flakeModels do
		if taken[id] or not m.Parent or not flakeOn(id) then
			continue
		end
		local c = m:GetPivot().Position
		local far = (c - pos).Magnitude
		if far > 160 then
			continue
		end
		if running and far < 30 then
			local t = if len2 > 0 then math.clamp((c - prev):Dot(ab) / len2, 0, 1) else 0
			if (c - (prev + ab * t)).Magnitude <= FlowConfig.FlakeRadius then
				takeFlake(id, true)
				continue
			end
		end
		if not reduced() then
			m:PivotTo(m:GetPivot() * CFrame.Angles(0, 0, dt * 2))
		end
	end
end)
