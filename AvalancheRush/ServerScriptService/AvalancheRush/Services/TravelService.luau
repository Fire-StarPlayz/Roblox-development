--!strict
--[[
	TravelService (server) - Milestone 8. Avalanche Rush -> Pushy Penguins travel (TeleportService).
	  * Portal arch next to the lobby spawn (ProximityPrompt) + Remotes.TravelRequest (HUD button).
	  * Before leaving: the shared profile is saved (flush). The session lock is released by
	    PlayerRemoving right after the teleport; Pushy Penguins' loader waits/retries for that release,
	    so the two servers never write at the same time.
	  * No teleport data is sent or trusted: Pushy Penguins reads everything from the profile.
	  * Failures (Studio, outage, place unavailable): the player stays here, gets a message, can retry;
	    nothing was released, so nothing needs undoing.
	The matching Pushy Penguins -> Avalanche Rush portal lives in the Pushy Penguins place
	(AvalancheTravelService, added 2026-12-18 with the owner's approval).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TeleportService = game:GetService("TeleportService")
local CollectionService = game:GetService("CollectionService")

local AR = ReplicatedStorage.AvalancheRush
local Profile = require(script.Parent.ProfileService)

local TravelService = {}
TravelService.PUSHY_PENGUINS_PLACE_ID = 116939846053022
local busy: { [Player]: boolean } = {}

local function notify(player: Player, text: string)
	(AR.Remotes.RewardEvent :: RemoteEvent):FireClient(player, "Travel", { text = text })
end

function TravelService.travel(player: Player)
	if busy[player] or player:GetAttribute("InRace") == true then
		if player:GetAttribute("InRace") == true then
			notify(player, "Finish the race first!")
		end
		return
	end
	busy[player] = true
	notify(player, "Travelling to Pushy Penguins...")
	Profile.save(player, false)
	if RunService:IsStudio() then
		notify(player, "Travel only works in the live game (Studio can't teleport).")
		busy[player] = nil
		return
	end
	local ok, err = pcall(function()
		TeleportService:TeleportAsync(TravelService.PUSHY_PENGUINS_PLACE_ID, { player })
	end)
	if not ok then
		warn("[AvalancheRush] teleport failed", err)
		notify(player, "Couldn't travel right now - please try again.")
		busy[player] = nil
	end
end

-- Big, calm portal (M13 polish): 24-stud arch with a soft glowing face, a tall pale beacon beam visible
-- from up the slope, a glowing floor ring, gentle drifting sparkles and a large sign. No flashing.
-- Walk into the glow or use the prompt. Placed on the left edge of the start platform, facing the spawn.
local function buildPortal()
	local spawnPad = CollectionService:GetTagged("LobbySpawn")[1] :: BasePart?
	if not spawnPad then
		return
	end
	local old = workspace:FindFirstChild("TravelPortal")
	if old then
		old:Destroy()
	end
	local floorY = spawnPad.Position.Y + spawnPad.Size.Y / 2
	local at = Vector3.new(spawnPad.Position.X - 40, floorY, spawnPad.Position.Z + 4)
	local base = CFrame.lookAt(at, Vector3.new(spawnPad.Position.X, floorY, at.Z)) -- faces the spawn
	local model = Instance.new("Model")
	model.Name = "TravelPortal"
	model.ModelStreamingMode = Enum.ModelStreamingMode.Persistent -- always visible, even far up the slope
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
	sign.Size, sign.StudsOffset, sign.MaxDistance, sign.LightInfluence = UDim2.fromOffset(360, 96), Vector3.new(0, H / 2 + 22, 0), 600, 0
	local bg = Instance.new("Frame")
	bg.Size, bg.BackgroundColor3, bg.BackgroundTransparency = UDim2.fromScale(1, 1), NAVY, 0.15
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, 16)
	c.Parent = bg
	local s = Instance.new("UIStroke")
	s.Color, s.Thickness = CYAN, 3
	s.Parent = bg
	bg.Parent = sign
	local title = Instance.new("TextLabel")
	title.BackgroundTransparency, title.Position, title.Size = 1, UDim2.fromScale(0.05, 0.06), UDim2.fromScale(0.9, 0.56)
	title.Font, title.TextScaled, title.TextColor3, title.Text = Enum.Font.FredokaOne, true, Color3.fromRGB(255, 225, 120), "PUSHY PENGUINS"
	title.Parent = bg
	local sub = Instance.new("TextLabel")
	sub.BackgroundTransparency, sub.Position, sub.Size = 1, UDim2.fromScale(0.05, 0.6), UDim2.fromScale(0.9, 0.32)
	sub.Font, sub.TextScaled, sub.TextColor3, sub.Text = Enum.Font.FredokaOne, true, ICE, "Walk in to travel - your cosmetics come with you!"
	sub.Parent = bg
	sign.Parent = glow
	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText, prompt.ObjectText, prompt.HoldDuration, prompt.MaxActivationDistance = "Travel", "Pushy Penguins", 0.4, 14
	prompt.RequiresLineOfSight = false
	prompt.Parent = glow
	prompt.Triggered:Connect(TravelService.travel)
	glow.CanTouch = true
	local touchedAt: { [Player]: number } = {}
	glow.Touched:Connect(function(hit)
		local player = Players:GetPlayerFromCharacter(hit.Parent)
		if player and os.clock() - (touchedAt[player] or 0) > 4 then
			touchedAt[player] = os.clock()
			TravelService.travel(player)
		end
	end)
	model.Parent = workspace
end

function TravelService.start()
	buildPortal()
	local travelRemote = AR.Remotes.TravelRequest :: RemoteEvent
	travelRemote.OnServerEvent:Connect(function(player)
		TravelService.travel(player)
	end)
	TeleportService.TeleportInitFailed:Connect(function(player, result, message)
		warn("[AvalancheRush] TeleportInitFailed", player.Name, result, message)
		busy[player] = nil
		notify(player, "Couldn't travel right now - please try again.")
	end)
	Players.PlayerRemoving:Connect(function(p)
		busy[p] = nil
	end)
end

return TravelService
