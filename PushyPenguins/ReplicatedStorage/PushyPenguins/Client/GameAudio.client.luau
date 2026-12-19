--[[
	GameAudio (client) - music and event sounds.

	MUSIC  crossfades by where you are:
	       village / lower mountain -> "Sunspots (underscore)"  (APM Music, warm glockenspiel)
	       above y 420 the music ducks so the wind (AltitudeAtmosphere) takes over
	       race area (sky, y > 1000)   -> "Look At Me Now (b)"    (APM Music, upbeat pop-rock)
	SFX    checkpoint, collectible, race countdown + GO, finish, achievement / level up, summit.
	VOLUME player attributes MusicVolume / SfxVolume (from saved settings) drive two faders;
	       SfxVolume also scales the template's World bus (jump, dash, landing sounds).
	All audio uses the Audio API: AudioPlayer -> AudioFader -> AudioDeviceOutput.
--]]
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundService = game:GetService("SoundService")
local RunService = game:GetService("RunService")

local player = Players.LocalPlayer
local remotes = ReplicatedStorage:WaitForChild("PushyPenguins"):WaitForChild("Remotes")

local IDS = {
	villageMusic = "rbxassetid://9045562236", -- APM: Sunspots underscore (148 s)
	raceMusic = "rbxassetid://9040185984",    -- APM: Look At Me Now (b 60)
	pickup = "rbxassetid://18195448182",       -- Roblox Platformer template: coin pickup
	beep = "rbxassetid://9118777437",          -- Pro Sound Effects: short clean scanner beep
	sting = "rbxassetid://9041792228",         -- APM: "How The Story Goes" 4 s uplifting sting
}
local RACE_Y = 1000
local HIGH_Y = 420

local root = Instance.new("Folder")
root.Name = "PenguinGameAudio"
root.Parent = SoundService

local function wire(a: Instance, b: Instance)
	local w = Instance.new("Wire")
	w.SourceInstance = a
	w.TargetInstance = b
	w.Parent = a
end

local out = Instance.new("AudioDeviceOutput")
out.Parent = root
local musicFader = Instance.new("AudioFader"); musicFader.Name = "MusicFader"; musicFader.Parent = root
local sfxFader = Instance.new("AudioFader"); sfxFader.Name = "SfxFader"; sfxFader.Parent = root
wire(musicFader, out)
wire(sfxFader, out)

local function newPlayer(name: string, id: string, target: Instance, looping: boolean?): AudioPlayer
	local p = Instance.new("AudioPlayer")
	p.Name = name
	p.Asset = id
	p.Looping = looping == true
	p.Parent = root
	wire(p, target)
	return p
end

local village = newPlayer("VillageMusic", IDS.villageMusic, musicFader, true)
local race = newPlayer("RaceMusic", IDS.raceMusic, musicFader, true)
village.Volume = 0
race.Volume = 0

-- one-shot SFX: a few voices per sound so quick repeats overlap instead of cutting off
local pools: { [string]: { AudioPlayer } } = {}
local function sfx(key: string, speed: number?, volume: number?)
	local pool = pools[key]
	if not pool then
		pool = {}
		for i = 1, 3 do table.insert(pool, newPlayer(key .. i, IDS[key], sfxFader)) end
		pools[key] = pool
	end
	local voice = pool[1]
	for _, p in pool do if not p.IsPlaying then voice = p break end end
	voice.PlaybackSpeed = speed or 1
	voice.Volume = volume or 1
	voice.TimePosition = 0
	voice:Play()
end
for _, k in { "pickup", "beep", "sting" } do sfx(k, 1, 0) end -- preload (silent)

---------------------------------------------------------------- volume settings
local function applyVolumes()
	local m = player:GetAttribute("MusicVolume")
	local s = player:GetAttribute("SfxVolume")
	m = if type(m) == "number" then m else 0.5
	s = if type(s) == "number" then s else 0.8
	musicFader.Volume = m * 1.2
	sfxFader.Volume = s * 1.25
	local world = SoundService:FindFirstChild("Audio")
	world = world and world:FindFirstChild("Busses")
	world = world and world:FindFirstChild("World")
	local wf = world and world:FindFirstChildOfClass("AudioFader")
	if wf then wf.Volume = s * 1.25 end
end
player:GetAttributeChangedSignal("MusicVolume"):Connect(applyVolumes)
player:GetAttributeChangedSignal("SfxVolume"):Connect(applyVolumes)
applyVolumes()

---------------------------------------------------------------- music director
local VILLAGE_LEVEL, RACE_LEVEL = 0.55, 0.5
local started = false
RunService.Heartbeat:Connect(function(dt)
	local char = player.Character
	local y = if char and char.PrimaryPart then char.PrimaryPart.Position.Y else 40
	local wantVillage, wantRace = 0, 0
	if y > RACE_Y then
		wantRace = RACE_LEVEL
	elseif y > HIGH_Y then
		wantVillage = VILLAGE_LEVEL * 0.35 -- the wind takes over near the top
	else
		wantVillage = VILLAGE_LEVEL
	end
	local k = math.min(1, dt * 0.8) -- ~1.5 s crossfade
	village.Volume += (wantVillage - village.Volume) * k
	race.Volume += (wantRace - race.Volume) * k
	if not started and village.IsReady then
		started = true
		village:Play()
	end
	if wantRace > 0 and not race.IsPlaying and race.IsReady then race.TimePosition = 0; race:Play() end
	if wantRace == 0 and race.IsPlaying and race.Volume < 0.01 then race:Stop() end
	if wantVillage > 0 and started and not village.IsPlaying then village:Play() end
end)

---------------------------------------------------------------- event sounds
remotes:WaitForChild("CheckpointReached").OnClientEvent:Connect(function(_id, _course, _order, _region, isNew)
	if isNew then sfx("pickup", 0.8, 0.9) end
end)

remotes:WaitForChild("RewardEvent").OnClientEvent:Connect(function(kind)
	if kind == "Collected" then
		sfx("pickup", 1.15, 1)
	elseif kind == "Achievement" or kind == "LevelUp" or kind == "Unlocked" or kind == "PassOwned" then
		sfx("sting", 1, 0.7)
	end
end)

remotes:WaitForChild("MountainEvent").OnClientEvent:Connect(function(kind)
	if kind == "RegionComplete" then
		sfx("pickup", 0.65, 1)
	elseif kind == "Summit" then
		sfx("sting", 1, 1)
	end
end)

local countdownToken = 0
remotes:WaitForChild("RaceState").OnClientEvent:Connect(function(info)
	if type(info) ~= "table" then return end
	if info.state == "Countdown" and type(info.goTime) == "number" and info.racers then
		local me = false
		for _, n in info.racers do
			if n == player.DisplayName or n == player.Name then me = true end
		end
		if not me then return end
		countdownToken += 1
		local token = countdownToken
		for i = 3, 0, -1 do
			local at = info.goTime - i
			task.delay(math.max(0, at - workspace:GetServerTimeNow()), function()
				if token ~= countdownToken then return end
				if i > 0 then sfx("beep", 1, 0.8) else sfx("beep", 1.6, 1) end
			end)
		end
	elseif info.event == "Finished" and info.userId == player.UserId then
		sfx("sting", 1, 1)
	end
end)
