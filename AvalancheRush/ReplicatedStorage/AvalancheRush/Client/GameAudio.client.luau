--!strict
--[[
	GameAudio (client) - Milestone 10 audio framework. Audio API only:
	  AudioPlayer -> AudioFader (Music / Sfx / Wind) -> AudioDeviceOutput.
	Sounds (all Roblox-licensed library audio, free to use in Roblox experiences):
	  music  : the same two APM tracks Pushy Penguins uses (lobby "Sunspots", run/race "Look At Me Now")
	  pickup : Roblox Platformer template coin pickup (Pushy Penguins uses it too)
	  beep, sting : Pro Sound Effects beep / APM sting (Pushy Penguins)
	  whoosh, rise, impact, puff, wind : Pro Sound Effects (whoosh by, rising whoosh, snow impact,
	           snowball hit, spiraling wind loop)
	Events: slide feedback (boost / bump / landing / finish / recover), jumps (Airborne), FlowEvent
	(flakes with a pitch that climbs with the combo, rings, near misses, clean landings, challenges),
	RewardEvent (achievements), race countdown beeps + GO (Workspace RaceState / RaceGoAt).
	Wind loop volume and pitch follow your speed while sliding.
	Volumes: Player attributes MusicVolume / SfxVolume (profile settings, shared with Pushy Penguins).
	Add a sound: put its id in IDS and call sfx(key, pitch, volume).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local Workspace = game:GetService("Workspace")

local AR = ReplicatedStorage:WaitForChild("AvalancheRush")
local Client = AR:WaitForChild("Client")
local SlideView = require(Client:WaitForChild("SlideView"))
local SlideStates = require(AR.Shared.SlideStates)
local remotes = AR:WaitForChild("Remotes")
local player = Players.LocalPlayer

local IDS = {
	lobbyMusic = "rbxassetid://9045562236", -- APM: Sunspots (underscore)
	runMusic = "rbxassetid://9040185984", -- APM: Look At Me Now (b)
	pickup = "rbxassetid://18195448182", -- Roblox Platformer template: coin pickup
	beep = "rbxassetid://9118777437", -- Pro Sound Effects: short scanner beep
	sting = "rbxassetid://9041792228", -- APM: 4 s uplifting sting
	whoosh = "rbxassetid://9126229255", -- Pro Sound Effects: whoosh by, fast airy
	rise = "rbxassetid://9125807267", -- Pro Sound Effects: rising whoosh burst
	impact = "rbxassetid://9119316414", -- Pro Sound Effects: snow impact
	puff = "rbxassetid://9119310194", -- Pro Sound Effects: snowball hit, thuddy
	wind = "rbxassetid://9119462099", -- Pro Sound Effects: spiraling wind (loop)
}

local root = Instance.new("Folder")
root.Name = "AvalancheRushAudio"
root.Parent = SoundService

local function wire(a: Instance, b: Instance)
	local w = Instance.new("Wire")
	w.SourceInstance = a
	w.TargetInstance = b
	w.Parent = a
end
local out = Instance.new("AudioDeviceOutput")
out.Parent = root
local function fader(name: string): AudioFader
	local f = Instance.new("AudioFader")
	f.Name = name
	f.Parent = root
	wire(f, out)
	return f
end
local musicFader = fader("MusicFader")
local sfxFader = fader("SfxFader")
local windFader = fader("WindFader")

local function newPlayer(name: string, id: string, target: Instance, looping: boolean?): AudioPlayer
	local p = Instance.new("AudioPlayer")
	p.Name = name
	p.Asset = id
	p.Looping = looping == true
	p.Parent = root
	wire(p, target)
	return p
end

local lobby = newPlayer("LobbyMusic", IDS.lobbyMusic, musicFader, true)
local run = newPlayer("RunMusic", IDS.runMusic, musicFader, true)
local wind = newPlayer("Wind", IDS.wind, windFader, true)
lobby.Volume, run.Volume, wind.Volume = 0, 0, 0

local powerCues: (BasePart?) -> ()
local pools: { [string]: { AudioPlayer } } = {}
local function sfx(key: string, speed: number?, volume: number?)
	local pool = pools[key]
	if not pool then
		pool = {}
		for i = 1, 3 do
			table.insert(pool, newPlayer(key .. i, IDS[key], sfxFader))
		end
		pools[key] = pool
	end
	local voice = pool[1]
	for _, p in pool do
		if not p.IsPlaying then
			voice = p
			break
		end
	end
	voice.PlaybackSpeed = speed or 1
	voice.Volume = volume or 1
	voice.TimePosition = 0
	voice:Play()
end
for _, k in { "pickup", "beep", "sting", "whoosh", "rise", "impact", "puff" } do
	sfx(k, 1, 0) -- preload silently
end

local function applyVolumes()
	local m = player:GetAttribute("MusicVolume")
	local s = player:GetAttribute("SfxVolume")
	m = if type(m) == "number" then m else 0.5
	s = if type(s) == "number" then s else 0.8
	musicFader.Volume = m * 1.2
	sfxFader.Volume = s * 1.25
	windFader.Volume = s * 1.0
end
player:GetAttributeChangedSignal("MusicVolume"):Connect(applyVolumes)
player:GetAttributeChangedSignal("SfxVolume"):Connect(applyVolumes)
applyVolumes()

---------------------------------------------------------------- 2026-12-18: charge + power-up cues
-- Every state players need to know has its own sound:
--   Snow Charge filling : soft rising tick at 1/3 and 2/3
--   Snow Charge FULL    : bright two-note "ready" chime (rocket can be used)
--   Snow Rocket fired   : deep thump + big low rush (charge emptied from full)
--   boost pad           : lighter airy rush (in slide feedback below)
--   power-up ready      : the roll's landing ding (mystery box section)
--   power-up used       : one sound per item (fish dash, triple fish, bubble shield, snowman, snowball)
local lastCharge, lastItemKind, lastUses = 0, "", 0
local ITEM_USE: { [string]: () -> () } = {
	fish = function()
		sfx("rise", 1.45, 0.75)
		sfx("whoosh", 0.95, 0.6)
	end,
	fish3 = function()
		sfx("rise", 1.3 + lastUses * 0.12, 0.75)
		sfx("whoosh", 1.05, 0.55)
	end,
	bubble = function()
		sfx("puff", 1.9, 0.6)
		sfx("rise", 1.7, 0.5)
		task.delay(0.1, sfx, "pickup", 2.0, 0.45)
	end,
	snowman = function()
		sfx("impact", 0.75, 0.8)
		sfx("puff", 0.9, 0.6)
	end,
	snowball = function()
		sfx("whoosh", 1.9, 0.7)
		task.delay(0.05, sfx, "puff", 1.25, 0.45)
	end,
}
powerCues = function(r: BasePart?)
	if not r or r:GetAttribute("Run") ~= true then
		lastCharge, lastItemKind, lastUses = 0, "", 0
		return
	end
	local c = r:GetAttribute("Charge")
	c = if type(c) == "number" then c else 0
	if c >= 1 and lastCharge < 1 then
		sfx("beep", 1.5, 0.55)
		task.delay(0.11, sfx, "beep", 2.0, 0.6)
		task.delay(0.05, sfx, "rise", 1.6, 0.35)
	elseif lastCharge >= 0.95 and c < 0.5 then
		sfx("impact", 0.6, 0.7)
		sfx("rise", 0.8, 0.95)
		sfx("whoosh", 0.7, 0.6)
	else
		for _, mark in { 1 / 3, 2 / 3 } do
			if c >= mark and lastCharge < mark and c - lastCharge < 0.3 then
				sfx("beep", 1.1 + mark * 0.4, 0.18)
			end
		end
	end
	lastCharge = c
	local item = r:GetAttribute("Item")
	item = if type(item) == "string" then item else ""
	local uses = r:GetAttribute("ItemN")
	uses = if type(uses) == "number" then uses else 0
	local used = lastItemKind ~= "" and (item == "" or (item == lastItemKind and uses < lastUses))
	if used then
		local fn = ITEM_USE[lastItemKind]
		if fn then
			fn()
		else
			sfx("whoosh", 1.35, 0.6)
		end
	end
	lastItemKind, lastUses = item, uses
end

---------------------------------------------------------------- music + wind director
local LOBBY_LEVEL, RUN_LEVEL = 0.5, 0.42
local lastState = "LobbyIdle"
local flakeCombo = 0
RunService.Heartbeat:Connect(function(dt)
	local character = player.Character
	local state = SlideView.state(character)
	local sliding = SlideStates.isSlideControlled(state)
	local running = player:GetAttribute("RunActive") == true or player:GetAttribute("InRace") == true
	local wantLobby = if running then 0 else LOBBY_LEVEL
	local wantRun = if running then RUN_LEVEL else 0
	local k = math.min(1, dt * 0.8)
	lobby.Volume += (wantLobby - lobby.Volume) * k
	run.Volume += (wantRun - run.Volume) * k
	if wantLobby > 0 and not lobby.IsPlaying and lobby.IsReady then
		lobby:Play()
	end
	if wantRun > 0 and not run.IsPlaying and run.IsReady then
		run.TimePosition = 0
		run:Play()
	end
	if wantRun == 0 and run.IsPlaying and run.Volume < 0.01 then
		run:Stop()
	end
	if wantLobby == 0 and lobby.IsPlaying and lobby.Volume < 0.01 then
		lobby:Stop() -- AudioPlayer has no Pause; the lobby track restarts from the top next time
	end

	-- wind rush: grows with speed while sliding
	local speed = 0
	local r = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if r then
		speed = r.AssemblyLinearVelocity.Magnitude
	end
	local wantWind = if sliding then math.clamp((speed - 25) / 75, 0, 1) * 0.55 else 0
	wind.Volume += (wantWind - wind.Volume) * math.min(1, dt * 3)
	wind.PlaybackSpeed = 0.85 + math.clamp(speed / 120, 0, 0.4)
	if wind.Volume > 0.01 and not wind.IsPlaying and wind.IsReady then
		wind:Play()
	elseif wind.Volume <= 0.01 and wind.IsPlaying then
		wind:Stop()
	end

	-- jump whoosh on take-off (kicker or button)
	if state == "Airborne" and lastState ~= "Airborne" then
		sfx("whoosh", 1.25, 0.45)
	end
	lastState = state
	powerCues(r)
end)

---------------------------------------------------------------- slide feedback
local lastFbAt: { [string]: number } = {}
player:GetAttributeChangedSignal("SlideFeedback"):Connect(function()
	local v = player:GetAttribute("SlideFeedback")
	if type(v) ~= "string" then
		return
	end
	local _, kind = string.match(v, "^(.-)|(.-)|")
	-- the sim runs on the client (prediction) and the server; a correction can re-send the same
	-- message with a slightly different timestamp. Same kind again within a moment = one sound.
	if kind then
		local now = os.clock()
		local window = if kind == "finish" then 6 else 0.35
		if now - (lastFbAt[kind] or -99) < window then
			return
		end
		lastFbAt[kind] = now
	end
	if kind == "boost" then
		-- "boost" covers pads, the Snow Rocket, Turbo Fish and GO. Rocket and fish have their own
		-- sounds in powerCues, so only pads (and GO) play the lighter pad rush here.
		if not (string.find(v, "Rocket") or string.find(v, "Fish")) then
			sfx("rise", 1.2, 0.6)
			sfx("whoosh", 1.15, 0.45)
		end
	elseif kind == "bump" then
		sfx("impact", 1.05, 0.85)
	elseif kind == "land" then
		sfx("puff", 1.3, 0.45)
	elseif kind == "finish" then
		-- the big sting is ONLY for crossing the finish line (2026-12-18: it was also used for
		-- placement, challenges, achievements and other players' mystery finds, so it went off twice
		-- at the finish and at random moments mid-race)
		sfx("sting", 1, 0.9)
	elseif kind == "recover" then
		sfx("whoosh", 0.8, 0.4)
	elseif kind == "trick" then
		sfx("rise", 1.15, 0.8)
		sfx("pickup", 1.25, 0.55)
	elseif kind == "item" then
		-- per-item use sounds play from powerCues (they know which item it was)
	elseif kind == "shield" then
		sfx("puff", 1.5, 0.6)
	end
end)

-- mystery box: power-up roll + mystery finds (2026-12-18)
-- the roll ticks on every step of the same seeded sequence the HUD shows, then dings on landing
local ItemRoll = require(AR.Shared.ItemRoll)
local rollToken = 0
player:GetAttributeChangedSignal("ItemGiveAt"):Connect(function()
	local at = player:GetAttribute("ItemGiveAt")
	local give = player:GetAttribute("ItemGive")
	if type(at) ~= "number" or type(give) ~= "string" then
		return
	end
	rollToken += 1
	local token = rollToken
	sfx("pickup", 0.8, 0.6) -- box pop
	local seq = ItemRoll.sequence(at, string.match(give, "^(%a+%d?):") or "")
	for i, step in seq do
		task.delay(step.t, function()
			if token ~= rollToken then
				return
			end
			if i < #seq then
				sfx("beep", 1.7 + (i % 2) * 0.15, 0.18)
			else
				sfx("pickup", 1.6, 0.9) -- ding: your item is ready
			end
		end)
	end
end)
;(remotes:WaitForChild("MysteryEvent") :: RemoteEvent).OnClientEvent:Connect(function(kind, who)
	if kind == "Found" then
		if who == player then -- your own find: sparkly chime (other players' finds: banner only)
			sfx("rise", 1.3, 0.7)
			task.delay(0.15, sfx, "pickup", 1.8, 0.8)
			task.delay(0.3, sfx, "pickup", 2.1, 0.7)
		end
	end
end)

---------------------------------------------------------------- flow events
;(remotes:WaitForChild("FlowEvent") :: RemoteEvent).OnClientEvent:Connect(function(kind)
	if kind == "Flake" then
		local combo = player:GetAttribute("Combo")
		flakeCombo = if type(combo) == "number" then combo else flakeCombo + 1
		sfx("pickup", 1 + math.min(flakeCombo, 8) * 0.05, 0.7)
	elseif kind == "Ring" then
		sfx("pickup", 1.45, 0.8)
		sfx("whoosh", 1.5, 0.35)
	elseif kind == "NearMiss" then
		sfx("whoosh", 1.7, 0.55)
	elseif kind == "CleanLanding" then
		sfx("pickup", 0.9, 0.6)
	elseif kind == "Challenge" then
		sfx("pickup", 1.3, 0.7)
		task.delay(0.12, sfx, "pickup", 1.6, 0.7)
	elseif kind == "ChallengeFailed" then
		sfx("puff", 0.7, 0.5)
	elseif kind == "ComboEnd" or kind == "RunStart" then
		flakeCombo = 0
	elseif kind == "Placement" then
		-- arrives right after the finish sting: a soft coin jingle instead of a second sting
		task.delay(0.8, sfx, "pickup", 1.4, 0.5)
	end
end)

;(remotes:WaitForChild("RewardEvent") :: RemoteEvent).OnClientEvent:Connect(function(kind)
	if kind == "Achievement" then
		task.delay(0.6, sfx, "rise", 1.2, 0.6)
		task.delay(0.75, sfx, "pickup", 1.5, 0.6)
	end
end)

---------------------------------------------------------------- race countdown
local countdownToken = 0
-- RaceGoAt (server clock) is set when racers are loaded, before the 3-2-1; beeps are scheduled
-- once per GO time for players in the race
local scheduledFor: number? = nil
local function onRaceState()
	local goAt = Workspace:GetAttribute("RaceGoAt")
	if type(goAt) ~= "number" or player:GetAttribute("InRace") ~= true or scheduledFor == goAt then
		return
	end
	if goAt - Workspace:GetServerTimeNow() < 0 then
		return
	end
	scheduledFor = goAt
	countdownToken += 1
	local token = countdownToken
	for i = 3, 0, -1 do
		local at = goAt - i
		task.delay(math.max(0, at - Workspace:GetServerTimeNow()), function()
			if token ~= countdownToken or player:GetAttribute("InRace") ~= true then
				return
			end
			if i > 0 then
				sfx("beep", 1, 0.8)
			else
				sfx("beep", 1.6, 1)
			end
		end)
	end
end
Workspace:GetAttributeChangedSignal("RaceGoAt"):Connect(onRaceState)
player:GetAttributeChangedSignal("InRace"):Connect(onRaceState)
