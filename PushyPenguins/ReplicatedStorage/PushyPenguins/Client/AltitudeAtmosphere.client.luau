--[[
	AltitudeAtmosphere (RunContext = Client) - the higher you climb, the windier it feels.

	* Ambient wind loop (AudioPlayer -> AudioDeviceOutput, 2D): silent in the village, swells from
	  QUIET_Y to LOUD_Y, louder still while a wind zone is pushing you (character attribute inWind).
	* Gust whoosh when a wind zone starts pushing you (cooldown).
	* Blowing snow streaks around the camera, density by altitude; drifts with a slowly turning
	  "mountain wind" heading. Halved (and slower) with the Reduced Weather setting.
	Visual / audio only - gameplay wind comes from wind zones (EnvironmentEffects).
--]]
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")

local player = Players.LocalPlayer
local camera = workspace.CurrentCamera

local QUIET_Y, LOUD_Y = 300, 560
local AMBIENT_ID = "rbxassetid://9125742262" -- ProSoundEffects: airy constant windy whoosh (loop)
local GUST_ID = "rbxassetid://6438066124"    -- extended wind gust

local folder = Instance.new("Folder")
folder.Name = "PenguinAtmosphere"
folder.Parent = SoundService
local output = Instance.new("AudioDeviceOutput")
output.Parent = folder

local function player2D(name: string, asset: string, looping: boolean): AudioPlayer
	local p = Instance.new("AudioPlayer")
	p.Name = name
	p.Asset = asset
	p.Looping = looping
	p.Volume = 0
	p.Parent = folder
	local w = Instance.new("Wire")
	w.SourceInstance = p
	w.TargetInstance = output
	w.Parent = p
	return p
end

local ambient = player2D("AmbientWind", AMBIENT_ID, true)
local gust = player2D("Gust", GUST_ID, false)
ambient:Play()

-- blowing snow around the camera
local holder = Instance.new("Part")
holder.Name = "SnowStreakHolder"
holder.Anchored = true; holder.CanCollide = false; holder.CanQuery = false; holder.CanTouch = false
holder.Transparency = 1
holder.Size = Vector3.new(70, 30, 70)
holder.Parent = camera
local streaks = Instance.new("ParticleEmitter")
streaks.Texture = "rbxasset://textures/particles/sparkles_main.dds"
streaks.Color = ColorSequence.new(Color3.fromRGB(245, 250, 255))
streaks.LightEmission = 0.3
streaks.Size = NumberSequence.new(0.18, 0.08)
streaks.Squash = NumberSequence.new(-1.5)
streaks.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.2, 0.25), NumberSequenceKeypoint.new(1, 1) })
streaks.Lifetime = NumberRange.new(1.2, 2)
streaks.Speed = NumberRange.new(30, 45)
streaks.SpreadAngle = Vector2.new(8, 8)
streaks.EmissionDirection = Enum.NormalId.Front
streaks.Shape = Enum.ParticleEmitterShape.Box
streaks.ShapeStyle = Enum.ParticleEmitterShapeStyle.Volume
streaks.Rate = 0
streaks.Parent = holder

local volume = 0
local wasInWind = false
local lastGust = 0

RunService.RenderStepped:Connect(function(dt)
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	local y = if root then root.Position.Y else camera.CFrame.Position.Y
	local alt = math.clamp((y - QUIET_Y) / (LOUD_Y - QUIET_Y), 0, 1)
	local inWind = character ~= nil and character:GetAttribute("inWind") == true
	local reduced = player:GetAttribute("ReducedWeather") == true

	-- audio
	local target = alt * 0.45 + (if inWind then 0.35 else 0)
	volume += (target - volume) * math.min(1, dt * 2)
	ambient.Volume = volume
	if inWind and not wasInWind and os.clock() - lastGust > 2.5 then
		lastGust = os.clock()
		gust.Volume = 0.5
		gust.TimePosition = 0
		gust:Play()
	end
	wasInWind = inWind
	-- the gust clip is long: fade it out ~2.5s after it starts
	if gust.IsPlaying and os.clock() - lastGust > 2.5 then
		gust.Volume = math.max(0, gust.Volume - dt * 0.6)
		if gust.Volume <= 0.01 then gust:Stop() end
	end

	-- snow streaks: heading turns slowly (one lap every ~3 minutes)
	local heading = os.clock() * (2 * math.pi / 180)
	local dir = Vector3.new(math.cos(heading), -0.15, math.sin(heading))
	local at = camera.CFrame.Position - dir * 25
	holder.CFrame = CFrame.lookAt(at, at + dir)
	streaks.Rate = alt * alt * (if reduced then 40 else 110)
	streaks.Speed = if reduced then NumberRange.new(18, 26) else NumberRange.new(30, 45)
end)
