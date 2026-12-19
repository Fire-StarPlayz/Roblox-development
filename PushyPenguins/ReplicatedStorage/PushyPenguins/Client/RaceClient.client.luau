--[[
	RaceClient (RunContext = Client) - Penguin Rush UI + Bump input.
	  * queue/intermission status (top banner + the village queue board)
	  * synced 3-2-1-GO countdown from the server's goTime
	  * race HUD: mode, timer, checkpoints, live finish feed, grace timer
	  * results panel with places, times, rewards and personal bests
	  * spectate (cycle racers) for non-racers while a race runs
	  * Bump: InputAction "Bump" (E / ButtonX / on-screen button), shown only when allowed
--]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local player = Players.LocalPlayer
local PP = ReplicatedStorage:WaitForChild("PushyPenguins")
local remotes = PP:WaitForChild("Remotes")
local RaceConfig = require(PP.Config.RaceConfig)
local hud = player:WaitForChild("PlayerGui"):WaitForChild("PenguinHUD")

local NAVY = Color3.fromRGB(22, 36, 72)
local ORANGE = Color3.fromRGB(255, 160, 70)
local FONT = Enum.Font.FredokaOne

local function make(class, props, parent)
	local i = Instance.new(class)
	for k, v in props do (i :: any)[k] = v end
	i.Parent = parent
	return i
end
local function round(p, r) make("UICorner", { CornerRadius = UDim.new(0, r or 12) }, p) end
local function fmtTime(t: number?): string
	if not t then return "--" end
	return string.format("%d:%05.2f", t // 60, t % 60)
end

---------------------------------------------------------------- widgets
local status = make("Frame", { Name = "RaceStatus", AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 78), Size = UDim2.fromOffset(380, 54), BackgroundColor3 = NAVY, BackgroundTransparency = 0.15, Visible = false }, hud)
round(status, 14)
make("UIStroke", { Color = ORANGE, Thickness = 2 }, status)
local statusTitle = make("TextLabel", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 30), Position = UDim2.fromOffset(0, 2), Font = FONT, TextSize = 22, TextColor3 = Color3.new(1, 1, 1), Text = "" }, status)
local statusSub = make("TextLabel", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 20), Position = UDim2.fromOffset(0, 30), Font = Enum.Font.GothamMedium, TextSize = 14, TextColor3 = Color3.fromRGB(200, 215, 240), Text = "" }, status)

local countdown = make("TextLabel", { Name = "Countdown", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.4), Size = UDim2.fromOffset(400, 160), BackgroundTransparency = 1, Font = FONT, TextSize = 120, TextColor3 = Color3.new(1, 1, 1), TextStrokeTransparency = 0.3, Text = "", Visible = false }, hud)

local feed = make("Frame", { Name = "FinishFeed", AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -12, 0, 140), Size = UDim2.fromOffset(240, 220), BackgroundTransparency = 1 }, hud)
make("UIListLayout", { Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder }, feed)

local results = make("Frame", { Name = "RaceResults", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(440, 400), BackgroundColor3 = NAVY, BackgroundTransparency = 0.05, Visible = false, ZIndex = 30 }, hud)
round(results, 18)
make("UIStroke", { Color = ORANGE, Thickness = 2 }, results)
local resultsTitle = make("TextLabel", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 50), Font = FONT, TextSize = 28, TextColor3 = Color3.new(1, 1, 1), Text = "Results", ZIndex = 31 }, results)
local resultsList = make("Frame", { BackgroundTransparency = 1, Position = UDim2.fromOffset(16, 54), Size = UDim2.new(1, -32, 1, -100), ZIndex = 31 }, results)
make("UIListLayout", { Padding = UDim.new(0, 5), SortOrder = Enum.SortOrder.LayoutOrder }, resultsList)
local resultsClose = make("TextButton", { AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -12), Size = UDim2.fromOffset(140, 34), BackgroundColor3 = ORANGE, Font = FONT, TextSize = 18, TextColor3 = Color3.new(1, 1, 1), Text = "Nice!", ZIndex = 31 }, results)
round(resultsClose, 17)
resultsClose.Activated:Connect(function() results.Visible = false end)

-- spectate bar
local spec = make("Frame", { Name = "Spectate", AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -120), Size = UDim2.fromOffset(320, 44), BackgroundColor3 = NAVY, BackgroundTransparency = 0.15, Visible = false }, hud)
round(spec, 14)
local specPrev = make("TextButton", { Size = UDim2.fromOffset(44, 44), BackgroundTransparency = 1, Font = FONT, TextSize = 24, TextColor3 = Color3.new(1, 1, 1), Text = "<" }, spec)
local specNext = make("TextButton", { AnchorPoint = Vector2.new(1, 0), Position = UDim2.fromScale(1, 0), Size = UDim2.fromOffset(44, 44), BackgroundTransparency = 1, Font = FONT, TextSize = 24, TextColor3 = Color3.new(1, 1, 1), Text = ">" }, spec)
local specLabel = make("TextButton", { Position = UDim2.fromOffset(44, 0), Size = UDim2.new(1, -88, 1, 0), BackgroundTransparency = 1, Font = FONT, TextSize = 17, TextColor3 = Color3.new(1, 1, 1), Text = "Watch the race" }, spec)

-- bump button (touch) + input action
local bumpButton = make("ImageButton", { Name = "BumpButton", AnchorPoint = Vector2.new(1, 1), Position = UDim2.new(1, -150, 1, -150), Size = UDim2.fromOffset(78, 78), BackgroundColor3 = Color3.fromRGB(230, 90, 80), BackgroundTransparency = 0.1, Visible = false }, hud)
round(bumpButton, 39)
make("TextLabel", { BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), Font = FONT, TextSize = 18, TextColor3 = Color3.new(1, 1, 1), Text = "BUMP" }, bumpButton)
local bumpContext = PP:WaitForChild("BumpContext")
local bumpAction = bumpContext:WaitForChild("Bump")
bumpAction:WaitForChild("Touch").UIButton = bumpButton
local lastBumpPress = 0
bumpAction.Pressed:Connect(function()
	if os.clock() - lastBumpPress < RaceConfig.Bump.COOLDOWN then return end
	lastBumpPress = os.clock()
	remotes.BumpRequest:FireServer()
	local character = player.Character
	if character then character:SetAttribute("emote", "Bump") task.delay(0.4, function() if character:GetAttribute("emote") == "Bump" then character:SetAttribute("emote", nil) end end) end
	TweenService:Create(bumpButton, TweenInfo.new(RaceConfig.Bump.COOLDOWN), { BackgroundTransparency = 0.1 }):Play()
	bumpButton.BackgroundTransparency = 0.6
end)
local function refreshBump()
	local can = player:GetAttribute("CanBump") == true
	bumpContext.Enabled = can
	bumpButton.Visible = can
end
player:GetAttributeChangedSignal("CanBump"):Connect(refreshBump)
refreshBump()

---------------------------------------------------------------- state
local current: any = {}
local myRace = false
local racersByName: { string } = {}
local specIndex = 0

local function queueBoardText(text: string)
	local board = workspace:FindFirstChild("QueueBoard", true)
	local label = board and board:FindFirstChild("QueueGui") and board.QueueGui:FindFirstChild("Text")
	if label then label.Text = text end
end

local function inQueueZone(): boolean
	local zone = workspace:FindFirstChild("QueueZone", true)
	local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
	if not zone or not root then return false end
	local rel = zone.CFrame:PointToObjectSpace(root.Position)
	return math.abs(rel.X) < zone.Size.X / 2 and math.abs(rel.Z) < zone.Size.Z / 2 and rel.Y > -2 and rel.Y < 12
end

local function setSpectating(on: boolean)
	local camera = workspace.CurrentCamera
	if not on then
		specIndex = 0
		specLabel.Text = "Watch the race"
		remotes.RaceSpectate:FireServer(nil)
		if player.Character then camera.CameraSubject = player.Character:FindFirstChildOfClass("Humanoid") end
		return
	end
	local list = {}
	for _, p in Players:GetPlayers() do
		if table.find(racersByName, p.DisplayName) and p ~= player then table.insert(list, p) end
	end
	if #list == 0 then setSpectating(false) return end
	specIndex = (specIndex - 1) % #list + 1
	local target = list[specIndex]
	remotes.RaceSpectate:FireServer(target.UserId)
	specLabel.Text = "Watching " .. target.DisplayName .. "  (tap to stop)"
	task.spawn(function()
		local humanoid = nil
		for _ = 1, 30 do
			humanoid = target.Character and target.Character:FindFirstChildOfClass("Humanoid")
			if humanoid then break end
			task.wait(0.1)
		end
		if humanoid and specIndex > 0 then camera.CameraSubject = humanoid end
	end)
end
specNext.Activated:Connect(function() specIndex += 1 setSpectating(true) end)
specPrev.Activated:Connect(function() specIndex -= 1 if specIndex < 1 then specIndex = 99 end setSpectating(true) end)
specLabel.Activated:Connect(function() if specIndex > 0 then setSpectating(false) else specIndex = 1 setSpectating(true) end end)

local function addFeed(text: string, color: Color3)
	local l = make("TextLabel", { BackgroundColor3 = NAVY, BackgroundTransparency = 0.2, Size = UDim2.new(1, 0, 0, 26), Font = FONT, TextSize = 16, TextColor3 = color, Text = text, LayoutOrder = #feed:GetChildren() }, feed)
	round(l, 8)
	task.delay(12, function() l:Destroy() end)
end

local function showResults(info)
	for _, c in resultsList:GetChildren() do if c:IsA("Frame") then c:Destroy() end end
	local modeName = RaceConfig.Modes[info.mode] and RaceConfig.Modes[info.mode].name or "Race"
	resultsTitle.Text = modeName .. " · " .. tostring(info.difficulty) .. (if info.daily then " · Daily" else "")
	for i, e in info.results do
		if i > 8 then break end
		local mine = e.userId == player.UserId
		local r = make("Frame", { BackgroundColor3 = if mine then Color3.fromRGB(70, 100, 160) else Color3.fromRGB(40, 60, 110), Size = UDim2.new(1, 0, 0, 30), LayoutOrder = i, ZIndex = 31 }, resultsList)
		round(r, 8)
		local medal = ({ "🥇", "🥈", "🥉" })[e.place or 0] or (if e.place then tostring(e.place) .. "." else "DNF")
		make("TextLabel", { BackgroundTransparency = 1, Position = UDim2.fromOffset(8, 0), Size = UDim2.new(0.55, 0, 1, 0), Font = FONT, TextSize = 16, TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = Color3.new(1, 1, 1), Text = medal .. "  " .. e.name, ZIndex = 32 }, r)
		make("TextLabel", { BackgroundTransparency = 1, Position = UDim2.new(0.55, 0, 0, 0), Size = UDim2.new(0.25, 0, 1, 0), Font = FONT, TextSize = 15, TextColor3 = Color3.fromRGB(220, 230, 255), Text = fmtTime(e.time) .. (if e.newPb then " PB!" else ""), ZIndex = 32 }, r)
		make("TextLabel", { BackgroundTransparency = 1, Position = UDim2.new(0.8, 0, 0, 0), Size = UDim2.new(0.2, -8, 1, 0), Font = FONT, TextSize = 15, TextXAlignment = Enum.TextXAlignment.Right, TextColor3 = Color3.fromRGB(255, 220, 130), Text = if e.reward then "❄ " .. e.reward else "", ZIndex = 32 }, r)
	end
	if not info.ranked then
		make("TextLabel", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 22), LayoutOrder = 99, Font = Enum.Font.GothamMedium, TextSize = 13, TextColor3 = Color3.fromRGB(200, 215, 240), Text = "Solo practice: race with 2+ penguins for full rewards and wins.", ZIndex = 31 }, resultsList)
	end
	results.Visible = true
end

remotes:WaitForChild("RaceState").OnClientEvent:Connect(function(info)
	if info.event == "Finished" then
		local ordinal = ({ "1st", "2nd", "3rd" })[info.place] or (tostring(info.place) .. "th")
		addFeed(string.format("%s  %s  %s", ordinal, info.name, fmtTime(info.time)), if info.userId == player.UserId then Color3.fromRGB(255, 220, 120) else Color3.new(1, 1, 1))
		if info.userId == player.UserId then
			countdown.Text = ordinal .. "!"
			countdown.Visible = true
			task.delay(2, function() if current.state == "Racing" then countdown.Visible = false end end)
			if player.Character then player.Character:SetAttribute("emote", "Celebrate") end
		end
		return
	elseif info.event == "Grace" then
		current.graceEndsAt = info.endsAt
		return
	end
	local prev = current.state
	current = info
	local s = info.state
	if s == "Countdown" then
		racersByName = info.racers or {}
		myRace = table.find(racersByName, player.DisplayName) ~= nil
	end
	if s == "Results" and info.results then
		showResults(info)
	end
	if s == "Cleanup" or s == "WaitingForPlayers" then
		if prev == "Racing" or prev == "Results" or prev == "Cleanup" then
			myRace = false
			if specIndex > 0 then setSpectating(false) end
		end
	end
end)

-- per-frame text (timers derived from server timestamps)
RunService.RenderStepped:Connect(function()
	local s = current.state
	local now = workspace:GetServerTimeNow()
	local modeName = current.mode and RaceConfig.Modes[current.mode] and RaceConfig.Modes[current.mode].name or "Penguin Rush"
	local show, title, sub = false, "", ""
	local queued = inQueueZone()
	if s == "WaitingForPlayers" then
		queueBoardText(string.format("<b>PENGUIN RUSH</b>\n%d/%d penguins in the ring", current.queued or 0, current.needed or 2))
		if queued then
			show = true
			title = "Waiting for penguins…"
			sub = if current.soloIn then string.format("Solo practice starts in %d s", math.ceil(current.soloIn)) else "Need 2 to race"
		end
	elseif s == "Intermission" then
		local left = math.max(0, math.ceil((current.endsAt or now) - now))
		queueBoardText(string.format("<b>%s</b>\nStarts in %d s · %d ready", modeName, left, current.queued or 0))
		if queued then
			show = true
			title = string.format("%s in %d", modeName, left)
			sub = (RaceConfig.Modes[current.mode] and RaceConfig.Modes[current.mode].description or "") .. "  ·  " .. tostring(current.difficulty) .. (if current.daily then "  ·  Daily Course" else "")
		end
	elseif s == "GeneratingCourse" or s == "LoadingPlayers" then
		queueBoardText("<b>" .. modeName .. "</b>\nBuilding the course…")
		if myRace or queued then show, title, sub = true, "Building the course…", modeName end
	elseif s == "Countdown" then
		queueBoardText("<b>" .. modeName .. "</b>\nRace in progress")
		if myRace then
			local left = (current.goTime or now) - now
			countdown.Visible = true
			countdown.Text = if left > 0 then tostring(math.ceil(left)) else "GO!"
			show, title, sub = true, modeName, if current.fallback then "Backup course" else (RaceConfig.Modes[current.mode].description)
		end
	elseif s == "Racing" then
		queueBoardText("<b>" .. modeName .. "</b>\nRace in progress · next round soon")
		local t = now - (current.goTime or now)
		if myRace then
			if t < 1 then countdown.Text = "GO!" countdown.Visible = true elseif countdown.Text == "GO!" then countdown.Visible = false end
			show = true
			title = modeName .. "  " .. fmtTime(t)
			sub = if current.graceEndsAt then string.format("Finish within %d s!", math.max(0, math.ceil(current.graceEndsAt - now))) else "Reach the finish arch!"
		else
			spec.Visible = #racersByName > 0
		end
	elseif s == "Results" then
		queueBoardText("<b>PENGUIN RUSH</b>\nResults! Next race soon")
		countdown.Visible = false
	end
	if s ~= "Racing" then spec.Visible = false current.graceEndsAt = if s == "Results" then nil else current.graceEndsAt end
	if s ~= "Countdown" and s ~= "Racing" then countdown.Visible = countdown.Visible and false end
	status.Visible = show
	statusTitle.Text = title
	statusSub.Text = sub
end)
