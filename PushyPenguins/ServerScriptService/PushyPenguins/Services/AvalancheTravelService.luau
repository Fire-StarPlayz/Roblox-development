--!strict
--[[
	AvalancheTravelService (server) - portal from the village to Pushy Penguins: Avalanche Rush
	(place 114245263790365, same experience). Added 2026-12-18 with the owner's approval.
	* A big, calm portal straight ahead of the village spawn: 24-stud ice arch with a soft glowing face,
	  a tall pale beacon beam, a glowing floor ring, drifting sparkles and a large sign. No flashing.
	  Matches the return portal in Avalanche Rush.
	* Walk into the glow or use the prompt. The profile is saved first (both places share it; Avalanche
	  Rush waits for this server's session lock to be released before loading). Nothing is sent in
	  teleport data - Avalanche Rush reads ownership and balances from the saved profile only.
	* Studio can't teleport: shows a message instead.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")
local TeleportService = game:GetService("TeleportService")

local PlayerDataService = require(ServerScriptService.PushyPenguins.Services.PlayerDataService)

local AvalancheTravelService = {}
AvalancheTravelService.AVALANCHE_RUSH_PLACE_ID = 114245263790365
local PORTAL_POS = Vector3.new(-120, 40, 195) -- open ground 63 studs in front of VillageSpawn

local busy: { [Player]: boolean } = {}
local touchedAt: { [Player]: number } = {}

local function notify(player: Player, text: string)
	local remote = ReplicatedStorage.PushyPenguins.Remotes:FindFirstChild("RewardEvent") :: RemoteEvent?
	if remote then
		remote:FireClient(player, "Travel", text)
	end
end

function AvalancheTravelService.travel(player: Player)
	if busy[player] then
		return
	end
	busy[player] = true
	notify(player, "Travelling to Avalanche Rush...")
	pcall(PlayerDataService.save, player, false)
	if RunService:IsStudio() then
		notify(player, "Travel only works in the live game (Studio can't teleport).")
		busy[player] = nil
		return
	end
	local ok, err = pcall(function()
		TeleportService:TeleportAsync(AvalancheTravelService.AVALANCHE_RUSH_PLACE_ID, { player })
	end)
	if not ok then
		warn("[AvalancheTravel] teleport failed", err)
		notify(player, "Couldn't travel right now - please try again.")
		busy[player] = nil
	end
end

local function buildPortal()
	local parent = workspace:FindFirstChild("World") and workspace.World:FindFirstChild("Village") or workspace
	local old = parent:FindFirstChild("AvalanchePortal")
	if old then
		old:Destroy()
	end
	local spawn = parent:FindFirstChild("VillageSpawn") :: BasePart?
	local faceTo = if spawn then Vector3.new(spawn.Position.X, PORTAL_POS.Y, spawn.Position.Z) else PORTAL_POS - Vector3.new(0, 0, 10)
	local base = CFrame.lookAt(PORTAL_POS, faceTo)
	local model = Instance.new("Model")
	model.Name = "AvalanchePortal"
	local ICE = Color3.fromRGB(200, 240, 255)
	local CYAN = Color3.fromRGB(90, 215, 255)
	local PINK = Color3.fromRGB(255, 150, 210)
	local NAVY = Color3.fromRGB(28, 44, 88)
	local function part(name: string, size: Vector3, cf: CFrame, color: Color3, mat: Enum.Material, shape: Enum.PartType?): Part
		local p = Instance.new("Part")
		if shape then
			p.Shape = shape
		end
		p.Name, p.Size, p.CFrame, p.Color, p.Material, p.Anchored = name, size, cf, color, mat, true
		p.TopSurface, p.BottomSurface = Enum.SurfaceType.Smooth, Enum.SurfaceType.Smooth
		p.Parent = model
		return p
	end
	local W, H = 24, 26
	for _, x in { -W / 2, W / 2 } do
		part("Pillar", Vector3.new(4, H, 4), base * CFrame.new(x, H / 2, 0), ICE, Enum.Material.Glacier)
		part("Cap", Vector3.new(5, 2, 5), base * CFrame.new(x, H + 1, 0), PINK, Enum.Material.SmoothPlastic)
		part("Base", Vector3.new(6, 2, 6), base * CFrame.new(x, 1, 0), NAVY, Enum.Material.SmoothPlastic)
	end
	part("Lintel", Vector3.new(W + 6, 4, 4), base * CFrame.new(0, H + 2, 0), NAVY, Enum.Material.SmoothPlastic)
	part("Crest", Vector3.new(W + 2, 6, 3), base * CFrame.new(0, H + 7, 0), ICE, Enum.Material.Glacier)
	local glow = part("Glow", Vector3.new(W - 4, H - 2, 0.6), base * CFrame.new(0, (H - 2) / 2 + 1, 0), CYAN, Enum.Material.Neon)
	glow.Transparency, glow.CanCollide, glow.CanQuery = 0.55, false, false
	local light = Instance.new("PointLight")
	light.Color, light.Range, light.Brightness, light.Shadows = CYAN, 30, 1.2, false
	light.Parent = glow
	local ring = part("FloorRing", Vector3.new(0.4, 30, 30), base * CFrame.new(0, 0.25, -10) * CFrame.Angles(0, 0, math.rad(90)), CYAN, Enum.Material.Neon, Enum.PartType.Cylinder)
	ring.Transparency, ring.CanCollide, ring.CanQuery, ring.CastShadow = 0.6, false, false, false
	local beam = part("Beacon", Vector3.new(160, 6, 6), base * CFrame.new(0, 80, 6) * CFrame.Angles(0, 0, math.rad(90)), CYAN, Enum.Material.Neon, Enum.PartType.Cylinder)
	beam.Transparency, beam.CanCollide, beam.CanQuery, beam.CanTouch, beam.CastShadow = 0.78, false, false, false, false
	local sparkle = Instance.new("ParticleEmitter")
	sparkle.Color = ColorSequence.new(ICE, CYAN)
	sparkle.LightEmission = 0.6
	sparkle.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(0.2, 0.5), NumberSequenceKeypoint.new(1, 0) })
	sparkle.Transparency = NumberSequence.new(0.2, 1)
	sparkle.Lifetime = NumberRange.new(2.5, 4)
	sparkle.Rate = 14
	sparkle.Speed = NumberRange.new(2, 4)
	sparkle.SpreadAngle = Vector2.new(20, 20)
	sparkle.EmissionDirection = Enum.NormalId.Top
	sparkle.Parent = glow
	local sign = Instance.new("BillboardGui")
	-- 2026-12-18: big neon sign sized in STUDS (was 360x96 pixels, so it looked tiny)
	sign.Size, sign.StudsOffset, sign.MaxDistance, sign.LightInfluence = UDim2.fromScale(44, 12), Vector3.new(0, H / 2 + 26, 0), 900, 0
	sign.Brightness = 2.2
	local bg = Instance.new("Frame")
	bg.Size, bg.BackgroundColor3, bg.BackgroundTransparency = UDim2.fromScale(1, 1), NAVY, 0.15
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, 16)
	c.Parent = bg
	local s = Instance.new("UIStroke")
	s.Color, s.Thickness = CYAN, 8
	s.Parent = bg
	local sg = Instance.new("UIGradient")
	sg.Color = ColorSequence.new({ ColorSequenceKeypoint.new(0, CYAN), ColorSequenceKeypoint.new(0.5, Color3.fromRGB(255, 120, 220)), ColorSequenceKeypoint.new(1, CYAN) })
	sg.Parent = s
	local bgg = Instance.new("UIGradient")
	bgg.Rotation = 90
	bgg.Color = ColorSequence.new(Color3.fromRGB(40, 60, 140), Color3.fromRGB(10, 18, 50))
	bgg.Parent = bg
	bg.Parent = sign
	local title = Instance.new("TextLabel")
	title.BackgroundTransparency, title.Position, title.Size = 1, UDim2.fromScale(0.05, 0.06), UDim2.fromScale(0.9, 0.56)
	title.Font, title.TextScaled, title.TextColor3, title.Text = Enum.Font.FredokaOne, true, Color3.new(1, 1, 1), "AVALANCHE RUSH"
	local tg = Instance.new("UIGradient")
	tg.Rotation = 90
	tg.Color = ColorSequence.new(Color3.fromRGB(255, 240, 140), Color3.fromRGB(255, 140, 40))
	tg.Parent = title
	local ts = Instance.new("UIStroke")
	ts.Color, ts.Thickness = Color3.fromRGB(120, 40, 10), 4
	ts.Parent = title
	title.Parent = bg
	local sub = Instance.new("TextLabel")
	sub.BackgroundTransparency, sub.Position, sub.Size = 1, UDim2.fromScale(0.05, 0.6), UDim2.fromScale(0.9, 0.32)
	sub.Font, sub.TextScaled, sub.TextColor3, sub.Text = Enum.Font.FredokaOne, true, ICE, "Downhill belly-slide races - walk in!"
	sub.Parent = bg
	sign.Parent = glow
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "AvalanchePrompt"
	prompt.ActionText, prompt.ObjectText, prompt.HoldDuration, prompt.MaxActivationDistance = "Travel", "Avalanche Rush", 0.4, 14
	prompt.RequiresLineOfSight = false
	prompt.Parent = glow
	prompt.Triggered:Connect(AvalancheTravelService.travel)
	glow.CanTouch = true
	glow.Touched:Connect(function(hit)
		local player = Players:GetPlayerFromCharacter(hit.Parent)
		if player and os.clock() - (touchedAt[player] or 0) > 4 then
			touchedAt[player] = os.clock()
			AvalancheTravelService.travel(player)
		end
	end)
	model.Parent = parent
end

function AvalancheTravelService.start()
	buildPortal()
	TeleportService.TeleportInitFailed:Connect(function(player, result, message)
		if busy[player] then
			warn("[AvalancheTravel] TeleportInitFailed", player.Name, result, message)
			busy[player] = nil
			notify(player, "Couldn't travel right now - please try again.")
		end
	end)
	Players.PlayerRemoving:Connect(function(p)
		busy[p] = nil
		touchedAt[p] = nil
	end)
end

return AvalancheTravelService
