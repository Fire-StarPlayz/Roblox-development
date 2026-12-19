--!strict
--[[
	RaceHUD (client) - Milestone 2: course progress rail, placement and region banners.
	* Rail (right edge): you (cyan), other players (white, server Progress attribute), NPCs (grey).
	* Placement "2nd / 6" counts players + NPCs.
	* Region banner when the server-reported Segment changes; official server time on finish.
]]

local SlideView = require(script.Parent:WaitForChild("SlideView"))
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local AR = ReplicatedStorage:WaitForChild("AvalancheRush")
local SlideStates = require(AR.Shared.SlideStates)
local CourseRoute = require(AR.Shared.CourseRoute)
local RaceRegistry = require(AR.Client.RaceRegistry)
local route = CourseRoute.load(workspace:GetAttribute("CourseId") or "TestCourse")

local player = Players.LocalPlayer
local NAVY = Color3.fromRGB(18, 32, 68)
local ICE = Color3.fromRGB(170, 225, 255)
local CYAN = Color3.fromRGB(60, 220, 255)
local LIME = Color3.fromRGB(150, 255, 90)

local gui = Instance.new("ScreenGui")
gui.Name = "RaceHUD"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.DisplayOrder = 4
gui.Parent = player:WaitForChild("PlayerGui")

local function round(o: GuiObject, r: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, r)
	c.Parent = o
end

-- progress rail ------------------------------------------------------------------
local rail = Instance.new("Frame")
rail.Name = "ProgressRail"
rail.AnchorPoint = Vector2.new(1, 0.5)
rail.Position = UDim2.new(1, -22, 0.5, 0)
rail.Size = UDim2.new(0, 10, 0.42, 0)
rail.BackgroundColor3 = NAVY
rail.BackgroundTransparency = 0.25
rail.Visible = false
rail.Parent = gui
round(rail, 5)
local stroke = Instance.new("UIStroke")
stroke.Color = ICE
stroke.Thickness = 1.5
stroke.Parent = rail
local flag = Instance.new("TextLabel")
flag.Size = UDim2.fromOffset(40, 18)
flag.AnchorPoint = Vector2.new(0.5, 1)
flag.Position = UDim2.new(0.5, 0, 0, -4)
flag.BackgroundTransparency = 1
flag.Font = Enum.Font.FredokaOne
flag.TextScaled = true
flag.TextColor3 = LIME
flag.Text = "FINISH"
flag.Parent = rail

local markers: { [any]: Frame } = {}
local function marker(key: any, color: Color3, size: number): Frame
	local m = markers[key]
	if not m then
		m = Instance.new("Frame")
		m.AnchorPoint = Vector2.new(0.5, 0.5)
		m.Size = UDim2.fromOffset(size, size)
		m.BackgroundColor3 = color
		m.Parent = rail
		round(m, size)
		local s = Instance.new("UIStroke")
		s.Color = NAVY
		s.Thickness = 2
		s.Parent = m
		markers[key] = m
	end
	return m
end

-- placement -----------------------------------------------------------------------
local place = Instance.new("TextLabel")
place.Name = "Placement"
place.AnchorPoint = Vector2.new(0, 0)
place.Position = UDim2.new(0, 16, 0, 58)
place.Size = UDim2.fromOffset(120, 44)
place.BackgroundColor3 = NAVY
place.BackgroundTransparency = 0.15
place.Font = Enum.Font.FredokaOne
place.TextScaled = true
place.TextColor3 = Color3.new(1, 1, 1)
place.Visible = false
place.Parent = gui
round(place, 12)
local pad = Instance.new("UIPadding")
pad.PaddingTop = UDim.new(0, 6)
pad.PaddingBottom = UDim.new(0, 6)
pad.Parent = place

-- region banner -------------------------------------------------------------------
local banner = Instance.new("TextLabel")
banner.Name = "RegionBanner"
banner.AnchorPoint = Vector2.new(0.5, 0)
banner.Position = UDim2.new(0.5, 0, 0, 112)
banner.Size = UDim2.fromOffset(360, 40)
banner.BackgroundTransparency = 1
banner.Font = Enum.Font.FredokaOne
banner.TextScaled = true
banner.TextColor3 = ICE
banner.TextStrokeColor3 = NAVY
banner.TextStrokeTransparency = 0.2
banner.TextTransparency = 1
banner.TextStrokeTransparency = 1
banner.Parent = gui

local bannerToken = 0
local function showBanner(text: string, color: Color3?)
	bannerToken += 1
	local token = bannerToken
	banner.Text = text
	banner.TextColor3 = color or ICE
	banner.TextTransparency = 0
	banner.TextStrokeTransparency = 0.2
	task.delay(1.8, function()
		if token == bannerToken then
			TweenService:Create(banner, TweenInfo.new(0.5), { TextTransparency = 1, TextStrokeTransparency = 1 }):Play()
		end
	end)
end

player:GetAttributeChangedSignal("Segment"):Connect(function()
	local seg = player:GetAttribute("Segment")
	if typeof(seg) == "string" and seg ~= "" and player:GetAttribute("RaceActive") == true then
		showBanner(string.upper(seg))
	end
end)

local runEvent = AR.Remotes.RunEvent :: RemoteEvent
runEvent.OnClientEvent:Connect(function(kind, t)
	if kind == "Finished" and typeof(t) == "number" then
		showBanner(string.format("OFFICIAL TIME  %.2fs", t), LIME)
	end
end)

local function ordinal(n: number): string
	local suffix = "th"
	if n % 100 < 11 or n % 100 > 13 then
		suffix = ({ "st", "nd", "rd" })[n % 10] or "th"
	end
	return tostring(n) .. suffix
end

local acc = 0
RunService.RenderStepped:Connect(function(dt)
	acc += dt
	if acc < 0.1 then
		return
	end
	acc = 0
	local character = player.Character
	local state = SlideView.state(character)
	local racing = SlideStates.isSlideControlled(state) or (state == "LobbyIdle" and RaceRegistry.myFinishClock ~= nil and #RaceRegistry.npcs > 0)
	rail.Visible = racing
	place.Visible = racing
	if not racing then
		return
	end
	local seen = {}
	-- entries: { key, progress, finishClock, color, size }
	local entries = {}
	local myProgress = player:GetAttribute("Progress")
	if typeof(myProgress) ~= "number" then
		myProgress = 0
	end
	-- against NPCs use the local (lag-free) projection; the server value is the authority for rewards
	if RaceRegistry.myDist and #RaceRegistry.npcs > 0 then
		myProgress = math.clamp(RaceRegistry.myDist / route.finish, 0, 1)
	end
	table.insert(entries, { key = player, p = if RaceRegistry.myFinishClock then 1 else myProgress, f = RaceRegistry.myFinishClock, color = CYAN, size = 16, me = true })
	for _, other in Players:GetPlayers() do
		if other ~= player and other:GetAttribute("RaceActive") == true then
			local p = other:GetAttribute("Progress")
			table.insert(entries, { key = other, p = if typeof(p) == "number" then p else 0, color = Color3.new(1, 1, 1), size = 11 })
		end
	end
	for _, npc in RaceRegistry.npcs do
		table.insert(entries, { key = npc, p = math.clamp(npc.dist / route.finish, 0, 1), f = npc.finishClock, color = Color3.fromRGB(175, 185, 200), size = 9 })
	end
	table.sort(entries, function(a, b)
		if a.f and b.f then
			return a.f < b.f
		elseif a.f or b.f then
			return a.f ~= nil
		end
		return a.p > b.p
	end)
	for i, e in entries do
		seen[e.key] = true
		local m = marker(e.key, e.color, e.size)
		m.Position = UDim2.new(0.5, 0, 1 - math.clamp(e.p, 0, 1), 0)
		m.ZIndex = if e.me then 3 else 2
		if e.me then
			place.Text = ordinal(i) .. " / " .. #entries
			place.TextColor3 = if i == 1 then Color3.fromRGB(255, 220, 90) else Color3.new(1, 1, 1)
		end
	end
	-- official race with other people (M5): show the server placement among real racers
	local officialPlace = player:GetAttribute("Placement")
	local officialRacers = workspace:GetAttribute("RaceRacers")
	if player:GetAttribute("InRace") == true and typeof(officialPlace) == "number" and typeof(officialRacers) == "number" and officialRacers >= 2 then
		place.Text = ordinal(officialPlace) .. " / " .. officialRacers
		place.TextColor3 = if officialPlace == 1 then Color3.fromRGB(255, 220, 90) else Color3.new(1, 1, 1)
	end
	for key, m in markers do
		if not seen[key] then
			m:Destroy()
			markers[key] = nil
		end
	end
end)
