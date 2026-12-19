--[[
	HUDController (RunContext = Client) - mountain HUD: region banner, progress pill, run timer,
	region-complete and summit celebrations. Builds its own UI into PlayerGui.PenguinHUD.
	Also exposes a tiny notification API via the BindableEvent ReplicatedStorage.PushyPenguins.Client.Notify
	(fire with (title, subtitle, color)) so other client systems can show toasts.
--]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local player = Players.LocalPlayer
local remotes = ReplicatedStorage:WaitForChild("PushyPenguins"):WaitForChild("Remotes")
local hud = player:WaitForChild("PlayerGui"):WaitForChild("PenguinHUD")

local NAVY = Color3.fromRGB(22, 36, 72)
local FONT = Enum.Font.FredokaOne

local function corner(parent, r)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, r or 12)
	c.Parent = parent
end

local function label(parent, name, text, size, pos, textSize)
	local l = Instance.new("TextLabel")
	l.Name = name
	l.BackgroundTransparency = 1
	l.Size = size
	l.Position = pos
	l.Font = FONT
	l.Text = text
	l.TextColor3 = Color3.new(1, 1, 1)
	l.TextSize = textSize or 20
	l.TextStrokeTransparency = 0.6
	l.Parent = parent
	return l
end

-- Progress pill (top centre)
local pill = Instance.new("Frame")
pill.Name = "ProgressPill"
pill.AnchorPoint = Vector2.new(0.5, 0)
pill.Position = UDim2.new(0.5, 0, 0, 10)
pill.Size = UDim2.fromOffset(330, 46)
pill.BackgroundColor3 = NAVY
pill.BackgroundTransparency = 0.2
pill.Visible = false
pill.Parent = hud
corner(pill, 23)
local regionLabel = label(pill, "Region", "", UDim2.new(1, -110, 1, 0), UDim2.fromOffset(16, 0), 19)
regionLabel.TextXAlignment = Enum.TextXAlignment.Left
local timerLabel = label(pill, "Timer", "", UDim2.new(0, 90, 1, 0), UDim2.new(1, -100, 0, 0), 19)
timerLabel.TextXAlignment = Enum.TextXAlignment.Right
local bar = Instance.new("Frame")
bar.Name = "Bar"
bar.BackgroundColor3 = Color3.fromRGB(255, 160, 70)
bar.BorderSizePixel = 0
bar.Position = UDim2.new(0, 16, 1, -7)
bar.Size = UDim2.new(0, 0, 0, 3)
bar.Parent = pill
corner(bar, 2)

-- Big centre banner (region intro / complete / summit)
local banner = Instance.new("Frame")
banner.Name = "Banner"
banner.AnchorPoint = Vector2.new(0.5, 0.5)
banner.Position = UDim2.fromScale(0.5, 0.3)
banner.Size = UDim2.fromOffset(520, 110)
banner.BackgroundTransparency = 1
banner.Visible = false
banner.Parent = hud
local bannerTitle = label(banner, "Title", "", UDim2.new(1, 0, 0.62, 0), UDim2.new(), 54)
bannerTitle.TextStrokeTransparency = 0.3
local bannerSub = label(banner, "Subtitle", "", UDim2.new(1, 0, 0.38, 0), UDim2.fromScale(0, 0.62), 24)

local bannerToken = 0
local function showBanner(title: string, subtitle: string, color: Color3?, duration: number?)
	bannerToken += 1
	local token = bannerToken
	bannerTitle.Text = title
	bannerTitle.TextColor3 = color or Color3.new(1, 1, 1)
	bannerSub.Text = subtitle
	banner.Visible = true
	banner.Size = UDim2.fromOffset(420, 90)
	bannerTitle.TextTransparency = 1
	bannerSub.TextTransparency = 1
	local info = TweenInfo.new(0.35, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
	TweenService:Create(banner, info, { Size = UDim2.fromOffset(520, 110) }):Play()
	TweenService:Create(bannerTitle, info, { TextTransparency = 0 }):Play()
	TweenService:Create(bannerSub, info, { TextTransparency = 0 }):Play()
	task.delay(duration or 3, function()
		if token ~= bannerToken then return end
		local out = TweenInfo.new(0.5)
		TweenService:Create(bannerTitle, out, { TextTransparency = 1 }):Play()
		TweenService:Create(bannerSub, out, { TextTransparency = 1 }):Play()
		task.wait(0.5)
		if token == bannerToken then banner.Visible = false end
	end)
end

-- Notification API for other client scripts
local notify = script.Parent:FindFirstChild("Notify")
if not notify then
	notify = Instance.new("BindableEvent")
	notify.Name = "Notify"
	notify.Parent = script.Parent
end
notify.Event:Connect(function(title, subtitle, color, duration)
	showBanner(title, subtitle or "", color, duration)
end)

-- Confetti burst on the character (celebrations)
local function confetti(amount: number)
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not root then return end
	local att = Instance.new("Attachment")
	att.Position = Vector3.new(0, 3, 0)
	att.Parent = root
	local e = Instance.new("ParticleEmitter")
	e.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	e.Color = ColorSequence.new({ ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 120, 120)), ColorSequenceKeypoint.new(0.33, Color3.fromRGB(255, 220, 90)), ColorSequenceKeypoint.new(0.66, Color3.fromRGB(120, 220, 255)), ColorSequenceKeypoint.new(1, Color3.fromRGB(190, 130, 255)) })
	e.Size = NumberSequence.new(0.6, 0.2)
	e.Lifetime = NumberRange.new(1.2, 2)
	e.Speed = NumberRange.new(18, 30)
	e.SpreadAngle = Vector2.new(60, 60)
	e.Acceleration = Vector3.new(0, -25, 0)
	e.Rate = 0
	e.Parent = att
	e:Emit(amount)
	task.delay(3, function() att:Destroy() end)
end

-- Mountain state
local runStart: number? = nil
local function formatTime(t: number): string
	return string.format("%d:%02d.%d", t // 60, math.floor(t % 60), math.floor((t * 10) % 10))
end
RunService.Heartbeat:Connect(function()
	if runStart and pill.Visible then
		timerLabel.Text = formatTime(workspace:GetServerTimeNow() - runStart)
	end
end)

local lastRegion: string? = nil
remotes:WaitForChild("CheckpointReached").OnClientEvent:Connect(function(id, course, order, region, isNew)
	if course ~= "Mountain" then
		pill.Visible = false
		runStart = nil -- 2026-12-18: the server cancels the run too
		return
	end
	local part = nil
	for _, d in workspace.World.Mountain.Route:GetChildren() do
		if d:GetAttribute("CheckpointId") == id then part = d break end
	end
	local rOrder = part and part:GetAttribute("RegionOrder") or 0
	local rCount = part and part:GetAttribute("RegionCount") or 1
	local rIndex = part and part:GetAttribute("RegionIndex") or 1
	pill.Visible = true
	regionLabel.Text = string.format("%s  ·  %d/%d", region, rOrder, rCount)
	TweenService:Create(bar, TweenInfo.new(0.4), { Size = UDim2.new((rOrder / rCount) * (1 - 116 / 330), 0, 0, 3) }):Play()
	if region ~= lastRegion then
		lastRegion = region
		showBanner(region, string.format("Region %d of 6", rIndex), nil, 3)
	end
end)

remotes:WaitForChild("MountainEvent").OnClientEvent:Connect(function(kind, a, b)
	if kind == "RunStarted" then
		runStart = a
		pill.Visible = true -- 2026-12-18: the timer shows from the moment the run starts
		timerLabel.Text = "0:00.0"
		timerLabel.TextColor3 = Color3.new(1, 1, 1)
	elseif kind == "RunCancelled" then
		runStart = nil
		timerLabel.Text = "UNTIMED"
		timerLabel.TextColor3 = Color3.fromRGB(170, 180, 200)
		showBanner("Run not timed", tostring(a) .. " - go back through the gate to start a timed climb", Color3.fromRGB(255, 150, 120), 4)
	elseif kind == "RegionComplete" then
		showBanner("Region Complete!", tostring(a), Color3.fromRGB(255, 210, 90), 3.5)
		confetti(60)
	elseif kind == "Summit" then
		local time, first = a, b
		runStart = nil
		local sub = if time then "Ascent time " .. formatTime(time) else "You made it to the top!"
		showBanner(if first then "SUMMIT REACHED!" else "Summit!", sub, Color3.fromRGB(255, 210, 90), 6)
		timerLabel.TextColor3 = Color3.fromRGB(255, 210, 90)
		confetti(150)
		local character = player.Character
		if character then
			character:SetAttribute("emote", "Celebrate")
			task.delay(3, function()
				if character:GetAttribute("emote") == "Celebrate" then character:SetAttribute("emote", nil) end
			end)
		end
	elseif kind == "ReturnedToVillage" then
		pill.Visible = false
		runStart = nil
		lastRegion = nil
		showBanner("Penguin Village", "Welcome back!", nil, 2.5)
	end
end)
