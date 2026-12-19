--!strict
--[[
	RaceFlowHUD (client) - Milestone 5. Shows the server round loop (RaceService):
	  * a status line (waiting / next race in N / race in progress / finish closes in N)
	  * the big 3-2-1-GO countdown for racers (synced to Workspace RaceGoAt, server time)
	  * a RACE ON / PRACTICE toggle (Remotes.RaceRequest Queue / Unqueue)
	  * the results board (Remotes.RaceResults), 10 s
	  * M11: the round's mode (Workspace.RoundMode) as a banner before the race, mode name on the
	    results, your personal bests for that mode, and the Time Trial world top 5
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local AR = ReplicatedStorage:WaitForChild("AvalancheRush")
local RaceConfig = require(AR.Config.RaceConfig)
local GameModes = require(AR.Shared.GameModes)
local player = Players.LocalPlayer

local NAVY = Color3.fromRGB(18, 32, 68)
local ICE = Color3.fromRGB(225, 240, 255)
local CYAN = Color3.fromRGB(60, 220, 255)
local LIME = Color3.fromRGB(150, 255, 90)
local GOLD = Color3.fromRGB(255, 220, 90)
local PINK = Color3.fromRGB(255, 120, 200)

local gui = Instance.new("ScreenGui")
gui.Name = "RaceFlowHUD"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = false
gui.DisplayOrder = 5
gui.Parent = player:WaitForChild("PlayerGui")

local function corner(parent: Instance, r: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, r)
	c.Parent = parent
end

local function label(props): TextLabel
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Font = Enum.Font.FredokaOne
	l.TextColor3 = ICE
	l.TextScaled = true
	for k, v in props do
		(l :: any)[k] = v
	end
	return l
end

-- status line (bottom centre, above the speedometer)
local status = label({ Name = "Status", AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -96), Size = UDim2.fromOffset(460, 26), TextStrokeColor3 = NAVY, TextStrokeTransparency = 0.25, Text = "" })
status.Parent = gui

-- M11 mode banner (top centre, under the timer) before and at the start of a race
local banner = Instance.new("Frame")
banner.Name = "ModeBanner"
banner.AnchorPoint = Vector2.new(0.5, 0)
banner.Position = UDim2.new(0.5, 0, 0, 132)
banner.Size = UDim2.fromOffset(420, 62)
banner.BackgroundColor3 = NAVY
banner.BackgroundTransparency = 0.15
banner.Visible = false
corner(banner, 12)
banner.Parent = gui
local bannerTitle = label({ Name = "ModeName", Position = UDim2.fromOffset(10, 4), Size = UDim2.new(1, -20, 0, 30), TextColor3 = GOLD, Text = "" })
bannerTitle.Parent = banner
local bannerBlurb = label({ Name = "ModeBlurb", Position = UDim2.fromOffset(10, 34), Size = UDim2.new(1, -20, 0, 22), Text = "" })
bannerBlurb.Parent = banner

-- big countdown
local big = label({ Name = "Countdown", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.32), Size = UDim2.fromOffset(240, 140), TextStrokeColor3 = NAVY, TextStrokeTransparency = 0, TextColor3 = GOLD, Text = "", Visible = false })
big.Parent = gui

-- race / practice toggle (top right, under START)
local toggle = Instance.new("TextButton")
toggle.Name = "RaceToggle"
toggle.AnchorPoint = Vector2.new(1, 1)
toggle.Position = UDim2.new(1, -12, 1, -12)
toggle.Size = UDim2.fromOffset(150, 34)
toggle.BackgroundColor3 = NAVY
toggle.BackgroundTransparency = 0.1
toggle.Font = Enum.Font.FredokaOne
toggle.TextScaled = true
toggle.TextColor3 = LIME
toggle.Text = "RACING: ON"
corner(toggle, 10)
local pad = Instance.new("UIPadding")
pad.PaddingLeft, pad.PaddingRight, pad.PaddingTop, pad.PaddingBottom = UDim.new(0, 8), UDim.new(0, 8), UDim.new(0, 5), UDim.new(0, 5)
pad.Parent = toggle
local stroke = Instance.new("UIStroke")
stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
stroke.Color = CYAN
stroke.Thickness = 2
stroke.Parent = toggle
toggle.Parent = gui

local request = AR.Remotes:WaitForChild("RaceRequest") :: RemoteEvent
toggle.Activated:Connect(function()
	request:FireServer(if player:GetAttribute("RaceQueued") == false then "Queue" else "Unqueue")
end)

-- results board
local board = Instance.new("Frame")
board.Name = "Results"
board.AnchorPoint = Vector2.new(0.5, 0.5)
board.Position = UDim2.fromScale(0.5, 0.48)
board.Size = UDim2.fromOffset(440, 370)
board.BackgroundColor3 = NAVY
board.BackgroundTransparency = 0.08
board.Visible = false
corner(board, 16)
local bstroke = stroke:Clone()
bstroke.Parent = board
board.Parent = gui
local boardTitle = label({ Name = "Title", Position = UDim2.fromOffset(48, 10), Size = UDim2.new(1, -96, 0, 34), TextColor3 = GOLD, Text = "RACE RESULTS" })
boardTitle.Parent = board
-- close button (2026-12-18)
local closeBtn = Instance.new("TextButton")
closeBtn.Name = "Close"
closeBtn.AnchorPoint = Vector2.new(1, 0)
closeBtn.Position = UDim2.new(1, -10, 0, 10)
closeBtn.Size = UDim2.fromOffset(34, 34)
closeBtn.BackgroundColor3 = PINK
closeBtn.Font = Enum.Font.FredokaOne
closeBtn.TextScaled = true
closeBtn.TextColor3 = Color3.new(1, 1, 1)
closeBtn.Text = "X"
corner(closeBtn, 17)
closeBtn.ZIndex = 3
closeBtn.Parent = board
closeBtn.Activated:Connect(function()
	board.Visible = false
end)

-- spectate bar (2026-12-18): after you finish, watch the racers still going until the results
local spec = Instance.new("Frame")
spec.Name = "Spectate"
spec.AnchorPoint = Vector2.new(0.5, 1)
spec.Position = UDim2.new(0.5, 0, 1, -130)
spec.Size = UDim2.fromOffset(380, 46)
spec.BackgroundColor3 = NAVY
spec.BackgroundTransparency = 0.12
spec.Visible = false
corner(spec, 12)
spec.Parent = gui
local specName = label({ Name = "Name", Position = UDim2.fromOffset(52, 4), Size = UDim2.new(1, -104, 1, -8), Text = "" })
specName.Parent = spec
local function arrow(txt: string, x: number, ax: number): TextButton
	local b = Instance.new("TextButton")
	b.AnchorPoint = Vector2.new(ax, 0.5)
	b.Position = UDim2.new(x, if ax == 0 then 6 else -6, 0.5, 0)
	b.Size = UDim2.fromOffset(38, 34)
	b.BackgroundColor3 = CYAN
	b.Font = Enum.Font.FredokaOne
	b.TextScaled = true
	b.TextColor3 = NAVY
	b.Text = txt
	corner(b, 10)
	b.Parent = spec
	return b
end
local specPrev = arrow("<", 0, 0)
local specNext = arrow(">", 1, 1)
local specIndex = 1
local spectating: Player? = nil
local function specTargets(): { Player }
	local list = {}
	for _, p in Players:GetPlayers() do
		if p ~= player and p:GetAttribute("InRace") == true and p:GetAttribute("RaceFinished") ~= true then
			local ch = p.Character
			if ch and ch:FindFirstChildOfClass("Humanoid") then
				table.insert(list, p)
			end
		end
	end
	table.sort(list, function(a, b)
		return a.UserId < b.UserId
	end)
	return list
end
specPrev.Activated:Connect(function()
	specIndex -= 1
end)
specNext.Activated:Connect(function()
	specIndex += 1
end)
local function updateSpectate()
	local state = workspace:GetAttribute("RaceState")
	local want = player:GetAttribute("RaceFinished") == true and (state == "Racing" or state == "Finishing")
	local targets = if want then specTargets() else {}
	local camera = workspace.CurrentCamera
	if #targets == 0 then
		spec.Visible = false
		if spectating then
			spectating = nil
			local own = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
			if own then
				camera.CameraSubject = own
			end
		end
		return
	end
	specIndex = (specIndex - 1) % #targets + 1
	local target = targets[specIndex]
	local hum = target.Character and target.Character:FindFirstChildOfClass("Humanoid")
	if camera.CameraType ~= Enum.CameraType.Scriptable and hum and camera.CameraSubject ~= hum then
		camera.CameraSubject = hum
	end
	spectating = target
	specName.Text = "SPECTATING  " .. target.DisplayName
	spec.Visible = true
end
local rows = Instance.new("Frame")
rows.BackgroundTransparency = 1
rows.Position = UDim2.fromOffset(16, 52)
rows.Size = UDim2.new(1, -32, 1, -64)
rows.Parent = board
local layout = Instance.new("UIListLayout")
layout.Padding = UDim.new(0, 4)
layout.SortOrder = Enum.SortOrder.LayoutOrder
layout.Parent = rows

local function fmt(t: number): string
	return string.format("%d:%05.2f", math.floor(t / 60), t % 60)
end

local function ordinal(n: number): string
	local suffix = "th"
	if n % 100 < 11 or n % 100 > 13 then
		suffix = ({ "st", "nd", "rd" })[n % 10] or "th"
	end
	return tostring(n) .. suffix
end

local boardToken = 0
;(AR.Remotes:WaitForChild("RaceResults") :: RemoteEvent).OnClientEvent:Connect(function(_raceNumber, list, modeId)
	if typeof(list) ~= "table" then
		return
	end
	local mode = GameModes.Modes[if type(modeId) == "string" then modeId else "Rush"] or GameModes.Modes.Rush
	boardTitle.Text = string.upper(mode.name) .. " RESULTS"
	for _, c in rows:GetChildren() do
		if c:IsA("TextLabel") then
			c:Destroy()
		end
	end
	local shown = 0
	for _, e in list do
		local mine = e.userId == player.UserId
		if shown < 8 or mine then
			shown += 1
			local right = if typeof(e.time) == "number" then fmt(e.time) else string.format("%s (%d%%)", tostring(e.status), math.floor((e.progress or 0) * 100))
			label({
				LayoutOrder = e.place, Size = UDim2.new(1, 0, 0, 28), TextXAlignment = Enum.TextXAlignment.Left,
				TextColor3 = if mine then CYAN elseif e.place == 1 then GOLD else ICE,
				Text = string.format("%s  %s  -  %s   Flow %d", ordinal(e.place), tostring(e.name), right, tonumber(e.flow) or 0),
			}).Parent = rows
		end
		-- M6: your run summary (Flow Score, Snowflakes collected, challenges completed)
		if mine then
			local course = AR:FindFirstChild("Courses")
			local data = course and course:FindFirstChild(workspace:GetAttribute("CourseId") or "GreatAvalanche")
			local total = if data then #((require(data :: any) :: any).challenges or {}) else 0
			label({
				LayoutOrder = 1000, Size = UDim2.new(1, 0, 0, 28), TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = GOLD,
				Text = string.format("YOUR RUN:  Flow %d   * %d snowflakes   %d/%d challenges", tonumber(e.flow) or 0, tonumber(e.flakes) or 0, tonumber(e.challenges) or 0, total),
			}).Parent = rows
			-- M11: personal bests for this mode
			local pb = string.format("%s BEST:  %s   Flow %d", string.upper(mode.name), if typeof(e.pbTime) == "number" then fmt(e.pbTime) else "--", tonumber(e.pbFlow) or 0)
			if e.unranked then
				pb = "UNRANKED: custom private server rules - records not changed"
			elseif e.newBestTime then
				pb ..= "   NEW BEST TIME!"
			elseif e.newBestFlow then
				pb ..= "   NEW BEST FLOW!"
			end
			label({ LayoutOrder = 1001, Size = UDim2.new(1, 0, 0, 26), TextXAlignment = Enum.TextXAlignment.Left,
				TextColor3 = if e.newBestTime or e.newBestFlow then LIME else ICE, Text = pb }).Parent = rows
		end
	end
	local lines = 0
	for _, c in rows:GetChildren() do
		if c:IsA("TextLabel") then
			lines += 1
		end
	end
	-- M11: Time Trial world top 5 (server-cached OrderedDataStore board)
	if mode.id == "TimeTrial" then
		local rf = AR.Remotes:FindFirstChild("LeaderboardRequest") :: RemoteFunction?
		local ok, data = false, nil
		if rf then
			ok, data = pcall(function()
				return (rf :: RemoteFunction):InvokeServer()
			end)
		end
		local top = if ok and typeof(data) == "table" and typeof(data.top) == "table" then data.top else {}
		label({ LayoutOrder = 1100, Size = UDim2.new(1, 0, 0, 26), TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = GOLD,
			Text = if #top > 0 then "WORLD TIME TRIAL TOP 5" else "WORLD TIME TRIAL: no times yet" }).Parent = rows
		lines += 1
		for i = 1, math.min(5, #top) do
			local r = top[i]
			label({ LayoutOrder = 1100 + i, Size = UDim2.new(1, 0, 0, 24), TextXAlignment = Enum.TextXAlignment.Left,
				TextColor3 = if r.userId == player.UserId then CYAN else ICE,
				Text = string.format("%d.  %s  -  %s", r.rank, tostring(r.name), fmt(tonumber(r.time) or 0)) }).Parent = rows
			lines += 1
		end
	end
	board.Size = UDim2.fromOffset(440, math.max(200, 64 + lines * 31))
	board.Visible = true
	boardToken += 1
	local token = boardToken
	task.delay(RaceConfig.Results, function()
		if token == boardToken then
			board.Visible = false
		end
	end)
end)

local function minPlayers(): number
	return if RunService:IsStudio() then RaceConfig.StudioMinPlayers else RaceConfig.MinPlayers
end

local lastShown = ""
RunService.RenderStepped:Connect(function()
	updateSpectate()
	local now = workspace:GetServerTimeNow()
	local state = workspace:GetAttribute("RaceState") or "WaitingForPlayers"
	local ends = workspace:GetAttribute("RaceStateEnds")
	local left = if typeof(ends) == "number" then math.max(0, math.ceil(ends - now)) else 0
	local inRace = player:GetAttribute("InRace") == true
	local queuedMe = player:GetAttribute("RaceQueued") ~= false
	toggle.Text = if queuedMe then "RACING: ON" else "PRACTICE ONLY"
	toggle.TextColor3 = if queuedMe then LIME else PINK
	local racers = workspace:GetAttribute("RaceRacers") or 0
	local text = ""
	if state == "WaitingForPlayers" then
		local n = 0
		for _, p in Players:GetPlayers() do
			if p:GetAttribute("RaceQueued") ~= false then
				n += 1
			end
		end
		text = string.format("Waiting for racers (%d/%d) - practise through the gate!", n, minPlayers())
	elseif state == "Intermission" then
		text = string.format("Next race in %ds", left) .. (if queuedMe then " - you're in!" else " - turn RACING on to join")
	elseif state == "LoadingPlayers" or state == "StartingCountdown" then
		text = if inRace then "Get ready!" else "A race is starting..."
	elseif state == "Racing" then
		text = if inRace then "" else string.format("Race in progress (%d racing) - practise or wait for the next one", racers)
	elseif state == "Finishing" then
		text = string.format("Finish closes in %ds", left)
	elseif state == "Results" or state == "Cleanup" then
		text = ""
	end
	status.Text = text
	-- M11 mode banner: intermission, loading, countdown and the first seconds of the race
	local mode = GameModes.current()
	local goAtB = workspace:GetAttribute("RaceGoAt")
	local showBanner = state == "Intermission" or state == "LoadingPlayers" or state == "StartingCountdown"
		or (state == "Racing" and typeof(goAtB) == "number" and now - goAtB < 4)
	banner.Visible = showBanner
	if showBanner then
		bannerTitle.Text = (if state == "Intermission" then "NEXT: " else "") .. string.upper(mode.name)
		bannerBlurb.Text = mode.blurb
	end
	-- big countdown for racers
	local goAt = workspace:GetAttribute("RaceGoAt")
	local shown = ""
	if inRace and typeof(goAt) == "number" then
		local dt = goAt - now
		if dt > 0 and dt <= RaceConfig.Countdown then
			shown = tostring(math.ceil(dt))
		elseif dt <= 0 and dt > -0.9 then
			shown = "GO!"
		end
	end
	big.Visible = shown ~= ""
	if shown ~= lastShown then
		lastShown = shown
		if shown ~= "" then
			big.Text = shown
			big.TextColor3 = if shown == "GO!" then LIME else GOLD
			big.Size = UDim2.fromOffset(300, 175)
			TweenService:Create(big, TweenInfo.new(0.35, Enum.EasingStyle.Back), { Size = UDim2.fromOffset(240, 140) }):Play()
		end
	end
end)
