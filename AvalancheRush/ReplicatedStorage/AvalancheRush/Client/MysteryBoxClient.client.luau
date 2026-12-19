--[[
	MysteryBoxClient (RunContext Client) - 2026-12-18. Visual side of mystery boxes:
	  * boxes (tag "MysteryBox") spin and bob locally; when the server pops one (attr HiddenUntil,
	    server clock) it bursts into confetti and stays hidden until it respawns
	  * "found" banner for Mystery-only cosmetics (Remotes.MysteryEvent "Found", player, itemId)
	Purely cosmetic: pickups, items and finds are decided by the server (MysteryBoxService).
]]

local CollectionService = game:GetService("CollectionService")
local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local AR = ReplicatedStorage:WaitForChild("AvalancheRush")
local Cosmetics = require(AR.Shared.Cosmetics)
local player = Players.LocalPlayer

local boxes = {}
local function add(m)
	if not m:IsA("Model") or boxes[m] then
		return
	end
	local core = m:WaitForChild("Core", 5)
	if not core then
		return
	end
	local base = core.CFrame
	local parts, guis = {}, {}
	for _, p in m:GetDescendants() do
		if p:IsA("BasePart") then
			table.insert(parts, { p, base:ToObjectSpace(p.CFrame) })
		elseif p:IsA("SurfaceGui") then
			table.insert(guis, p)
		end
	end
	boxes[m] = { parts = parts, guis = guis, base = base, phase = math.random() * 6, hidden = false, color = core.Color, shownAt = 0 }
end
CollectionService:GetInstanceAddedSignal("MysteryBox"):Connect(function(m)
	task.spawn(add, m)
end)
CollectionService:GetInstanceRemovedSignal("MysteryBox"):Connect(function(m)
	boxes[m] = nil
end)
for _, m in CollectionService:GetTagged("MysteryBox") do
	task.spawn(add, m)
end

local function burst(pos, color)
	local p = Instance.new("Part")
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Transparency = 1
	p.Size = Vector3.new(1, 1, 1)
	p.CFrame = CFrame.new(pos)
	p.Parent = Workspace
	local e = Instance.new("ParticleEmitter")
	e.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	e.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, color),
		ColorSequenceKeypoint.new(0.5, Color3.fromRGB(255, 255, 255)),
		ColorSequenceKeypoint.new(1, Color3.fromRGB(255, 215, 90)),
	})
	e.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1.2), NumberSequenceKeypoint.new(1, 0) })
	e.Lifetime = NumberRange.new(0.5, 0.9)
	e.Speed = NumberRange.new(14, 26)
	e.SpreadAngle = Vector2.new(180, 180)
	e.Acceleration = Vector3.new(0, -30, 0)
	e.LightEmission = 0.6
	e.Rate = 0
	e.Parent = p
	e:Emit(40)
	Debris:AddItem(p, 1.5)
end

RunService.RenderStepped:Connect(function()
	local camPos = Workspace.CurrentCamera.CFrame.Position
	local now = Workspace:GetServerTimeNow()
	local t = os.clock()
	for m, b in boxes do
		if not m.Parent then
			boxes[m] = nil
			continue
		end
		if (b.base.Position - camPos).Magnitude > 320 then
			continue
		end
		local hiddenUntil = m:GetAttribute("HiddenUntil")
		local hidden = type(hiddenUntil) == "number" and now < hiddenUntil
		if hidden ~= b.hidden then
			b.hidden = hidden
			if hidden then
				burst(b.base.Position, b.color)
			else
				b.shownAt = t
			end
			for _, e in b.parts do
				e[1].LocalTransparencyModifier = if hidden then 1 else 0
			end
			for _, g in b.guis do
				g.Enabled = not hidden
			end
		end
		if not hidden then
			-- pop back in from the ground, then spin + bob
			local rise = math.clamp((t - b.shownAt) / 0.35, 0, 1)
			local cf = b.base * CFrame.new(0, math.sin(t * 2.2 + b.phase) * 0.5 - (1 - rise) * 3, 0) * CFrame.Angles(0, t * 1.6 + b.phase, math.sin(t * 1.3 + b.phase) * 0.12)
			for _, e in b.parts do
				e[1].CFrame = cf * e[2]
			end
		end
	end
end)

---------------------------------------------------------------- mystery find banner
local gui = Instance.new("ScreenGui")
gui.Name = "MysteryFindHUD"
gui.ResetOnSpawn = false
gui.DisplayOrder = 20
gui.Parent = player:WaitForChild("PlayerGui")
local banner = Instance.new("Frame")
banner.AnchorPoint = Vector2.new(0.5, 0)
banner.Position = UDim2.new(0.5, 0, 0, 104)
banner.Size = UDim2.fromOffset(460, 70)
banner.BackgroundColor3 = Color3.fromRGB(22, 36, 72)
banner.Visible = false
banner.Parent = gui
local c = Instance.new("UICorner")
c.CornerRadius = UDim.new(0, 18)
c.Parent = banner
local s = Instance.new("UIStroke")
s.Thickness = 3
s.Color = Color3.fromRGB(255, 255, 255)
s.Parent = banner
local sg = Instance.new("UIGradient")
sg.Color = ColorSequence.new({
	ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 120, 200)),
	ColorSequenceKeypoint.new(0.5, Color3.fromRGB(255, 215, 90)),
	ColorSequenceKeypoint.new(1, Color3.fromRGB(90, 220, 255)),
})
sg.Parent = s
local swatch = Instance.new("Frame")
swatch.Position = UDim2.fromOffset(12, 11)
swatch.Size = UDim2.fromOffset(48, 48)
swatch.Parent = banner
local sc = Instance.new("UICorner")
sc.CornerRadius = UDim.new(1, 0)
sc.Parent = swatch
local swGrad = Instance.new("UIGradient")
swGrad.Rotation = 45
swGrad.Parent = swatch
local function text(y, h, font)
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Position = UDim2.fromOffset(72, y)
	l.Size = UDim2.new(1, -84, 0, h)
	l.Font = font
	l.TextScaled = true
	l.TextXAlignment = Enum.TextXAlignment.Left
	l.TextColor3 = Color3.fromRGB(255, 255, 255)
	l.Parent = banner
	return l
end
local title = text(8, 28, Enum.Font.FredokaOne)
local sub = text(38, 22, Enum.Font.GothamMedium)
local scale = Instance.new("UIScale")
scale.Parent = banner
local token = 0
;(AR.Remotes:WaitForChild("MysteryEvent") :: RemoteEvent).OnClientEvent:Connect(function(kind, who, itemId)
	if kind ~= "Found" then
		return
	end
	local item = Cosmetics.byId[itemId]
	if not item then
		return
	end
	local mine = who == player
	title.Text = if mine then "MYSTERY FIND!  " .. item.name else (if typeof(who) == "Instance" then who.DisplayName else "Someone") .. " found a Mystery item!"
	title.TextColor3 = Color3.fromRGB(255, 225, 120)
	sub.Text = if mine then "Only found in Mystery Boxes - it's in your Locker" else item.name .. " - only found in Mystery Boxes"
	swatch.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
	swGrad.Color = ColorSequence.new(item.color, item.color2 or item.color)
	banner.Visible = true
	scale.Scale = 0.6
	TweenService:Create(scale, TweenInfo.new(0.3, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
	token += 1
	local my = token
	task.delay(if mine then 5 else 3.5, function()
		if my == token then
			banner.Visible = false
		end
	end)
end)
RunService.RenderStepped:Connect(function()
	if banner.Visible then
		sg.Rotation = (os.clock() * 90) % 360
	end
end)
