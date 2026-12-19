--!strict
--[[
	ProfileService (server) - Milestone 8. Avalanche Rush's side of the SHARED Pushy Penguins profile.
	(Approved by the owner 2026-12-17: Avalanche Rush may write to the shared profile.)

	Same store, key and protocol as Pushy Penguins' PlayerDataService, so the two games never fight:
	  * store "PushyPenguins_PlayerData" live / "PushyPenguins_PlayerData_DEV" in Studio
	    (development data is always separate from production data)
	  * key "User_<UserId>", userIds passed to every UpdateAsync (right-to-be-forgotten)
	  * session lock { job, t }: we never write while another server's lock is fresh (< 600 s);
	    on load we wait and retry (6 x 5 s) so a teleport from Pushy Penguins can release first
	  * load failure -> profile NOT SAVEABLE: we never write defaults over real data
	  * retries with exponential backoff (403 fails fast), autosave 120 s, PlayerRemoving + BindToClose
	What Avalanche Rush writes (and nothing else):
	  snowflakes (+ earned), owned (+ earned ids, never removed), achievements (+ AR_/X_ ids),
	  avalanche = { version, stats..., equipped (AR-only overrides), tutorialDone }
	Pushy Penguins fields are carried through untouched; top-level `version` is Pushy Penguins' and is
	never changed here (Avalanche Rush migrations use avalanche.version).
	Nothing a client sends is trusted: rewards come from server-side run/race results only, and
	teleport data is never read for ownership, balances or achievements.
]]

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local AR = ReplicatedStorage.AvalancheRush
local Cosmetics = require(AR.Shared.Cosmetics)
local Achievements = require(AR.Config.AchievementsConfig)

local STORE_NAME = if RunService:IsStudio() then "PushyPenguins_PlayerData_DEV" else "PushyPenguins_PlayerData"
local AUTOSAVE = 120
local LOCK_STALE = 600
local MAX_RETRIES = 5
local AV_VERSION = 1

local ProfileService = {}
ProfileService.STORE_NAME = STORE_NAME

type Profile = { data: any, saveable: boolean, dirty: boolean }
local store: DataStore? = nil
local profiles: { [Player]: Profile } = {}
local pendingFlakes: { [Player]: number } = {} -- earned before the profile finished loading
local loadedListeners: { (Player, any) -> () } = {}
local remotes: any = nil

-- Pushy Penguins' defaults (PlayerDataService schema v1), so a profile first created here is
-- exactly what Pushy Penguins would have made. Keep in sync with Pushy Penguins.
local function ppDefaults()
	return {
		version = 1,
		snowflakes = 0,
		xp = 0,
		mountain = { highest = 0, regionsDone = {}, summits = 0, bestTime = 0 },
		race = { played = 0, finished = 0, wins = 0, podiums = 0, bestTimes = {} },
		collectibles = {},
		achievements = {},
		owned = { Color_Classic = true },
		equipped = { Color = "Color_Classic" },
		settings = { reducedWeather = false, reducedMotion = false, musicVolume = 0.5, sfxVolume = 0.8, showHints = true },
		stats = { bumps = 0, falls = 0, playSeconds = 0 },
		tutorialDone = false,
		lastDaily = 0,
		receipts = {},
		session = nil,
	}
end
local function avDefaults()
	return {
		version = AV_VERSION, runs = 0, finishes = 0, races = 0, raceFinishes = 0, wins = 0, podiums = 0,
		bestTime = 0, bestFlow = 0, flakes = 0, challenges = 0, challengeDone = {}, courses = {},
		equipped = {}, tutorialDone = false,
		ui = { hudScale = 1, highContrast = false }, -- M9: Avalanche Rush-only display settings
		modes = {}, -- M11: per-mode records, modes[modeId] = { plays, finishes, wins, bestTime, bestFlow, bestDistance }
	}
end

-- M9: settings a client may change. Shared keys live in Pushy Penguins' `settings` (same meaning in
-- both games); AR-only keys live in avalanche.ui. Anything else is refused.
local SHARED_SETTINGS = { reducedMotion = "boolean", reducedWeather = "boolean", showHints = "boolean" }
local UI_SETTINGS = { highContrast = "boolean" }
local HUD_SCALES = { [0.85] = true, [1] = true, [1.15] = true, [1.3] = true }
local VOLUMES = { [0] = true, [0.25] = true, [0.5] = true, [0.75] = true, [1] = true } -- M10, shared with Pushy Penguins

local function reconcile(data, template)
	for k, v in template do
		if data[k] == nil then
			data[k] = if type(v) == "table" then table.clone(v) else v
		elseif type(v) == "table" and type(data[k]) == "table" and next(v) ~= nil and #v == 0 then
			reconcile(data[k], v)
		end
	end
end

local AV_MIGRATIONS: { [number]: (any) -> () } = {
	-- [1] = function(av) ... v1 -> v2 ... end,
}
local function migrateAv(av)
	local v = av.version or 1
	while v < AV_VERSION do
		local fn = AV_MIGRATIONS[v]
		if fn then
			fn(av)
		end
		v += 1
	end
	av.version = AV_VERSION
end

local function keyFor(player: Player): string
	return "User_" .. player.UserId
end

local function withRetries<T>(label: string, fn: () -> T): (boolean, T?)
	local delay = 1
	for attempt = 1, MAX_RETRIES do
		local ok, result = pcall(fn)
		if ok then
			return true, result
		end
		warn(string.format("[AvalancheRush] profile %s failed (attempt %d): %s", label, attempt, tostring(result)))
		if string.find(tostring(result), "403") then
			return false, nil
		end
		if attempt < MAX_RETRIES then
			task.wait(delay)
			delay = math.min(delay * 2, 16)
		end
	end
	return false, nil
end

-- effective equipped set in Avalanche Rush: AR overrides on top of the shared (Pushy Penguins) set.
-- An override of false means "nothing in this slot here".
function ProfileService.equipped(player: Player): { [string]: string }
	local profile = profiles[player]
	local out = {}
	if not profile then
		return out
	end
	local d = profile.data
	for _, slot in Cosmetics.slots do
		local o = d.avalanche.equipped[slot]
		local id = if o == false then nil elseif type(o) == "string" then o else d.equipped[slot]
		if id and d.owned[id] and Cosmetics.byId[id] then
			out[slot] = id
		end
	end
	return out
end

local function snapshot(player: Player, data)
	local ach = {}
	for _, a in Achievements do
		if data.achievements[a.id] then
			table.insert(ach, a.id)
		end
	end
	local av = data.avalanche
	return {
		snowflakes = data.snowflakes, owned = data.owned, equipped = ProfileService.equipped(player), achievements = ach,
		stats = { runs = av.runs, finishes = av.finishes, races = av.races, wins = av.wins, podiums = av.podiums, bestTime = av.bestTime,
			bestFlow = av.bestFlow, flakes = av.flakes, challenges = av.challenges },
		saveable = profiles[player] and profiles[player].saveable or false,
		settings = { reducedMotion = data.settings.reducedMotion == true, reducedWeather = data.settings.reducedWeather == true,
			showHints = data.settings.showHints ~= false, hudScale = av.ui.hudScale, highContrast = av.ui.highContrast == true,
			musicVolume = data.settings.musicVolume, sfxVolume = data.settings.sfxVolume },
		tutorialDone = av.tutorialDone == true,
		modes = av.modes,
	}
end

function ProfileService.sync(player: Player)
	local profile = profiles[player]
	if not profile then
		return
	end
	local d = profile.data
	player:SetAttribute("Snowflakes", d.snowflakes)
	player:SetAttribute("ReducedMotion", d.settings and d.settings.reducedMotion == true)
	player:SetAttribute("ReducedWeather", d.settings and d.settings.reducedWeather == true)
	player:SetAttribute("MusicVolume", if type(d.settings.musicVolume) == "number" then d.settings.musicVolume else 0.5)
	player:SetAttribute("SfxVolume", if type(d.settings.sfxVolume) == "number" then d.settings.sfxVolume else 0.8)
	;(remotes.ProfileSync :: RemoteEvent):FireClient(player, snapshot(player, d))
end

local pendingSync: { [Player]: boolean } = {}
local function scheduleSync(player: Player)
	if pendingSync[player] then
		return
	end
	pendingSync[player] = true
	task.delay(0.25, function()
		pendingSync[player] = nil
		if profiles[player] then
			ProfileService.sync(player)
		end
	end)
end

function ProfileService.get(player: Player): any
	local p = profiles[player]
	return p and p.data
end
function ProfileService.isSaveable(player: Player): boolean
	local p = profiles[player]
	return p ~= nil and p.saveable
end
function ProfileService.update(player: Player, fn: (any) -> ()): boolean
	local p = profiles[player]
	if not p then
		return false
	end
	fn(p.data)
	p.dirty = true
	scheduleSync(player)
	return true
end
function ProfileService.onLoaded(fn: (Player, any) -> ())
	table.insert(loadedListeners, fn)
	for player, p in profiles do
		task.spawn(fn, player, p.data)
	end
end

-- returns true only when this server's copy was actually written (M12: receipts rely on it)
local function save(player: Player, release: boolean): boolean
	local p = profiles[player]
	if not p or not p.saveable or not store then
		return false
	end
	local data = p.data
	local userIds = { player.UserId }
	local wrote = false
	local ok = withRetries("save " .. player.UserId, function()
		wrote = false
		(store :: DataStore):UpdateAsync(keyFor(player), function(current)
			if current and current.session and current.session.job ~= game.JobId and os.time() - (current.session.t or 0) < LOCK_STALE then
				wrote = false
				return nil -- another server owns this profile now: never overwrite it
			end
			data.session = if release then nil else { job = game.JobId, t = os.time() }
			wrote = true
			return data, userIds
		end)
		return true
	end)
	if ok and wrote then
		p.dirty = false
	end
	return ok and wrote
end
ProfileService.save = save

---------------------------------------------------------------- rewards
function ProfileService.addSnowflakes(player: Player, n: number)
	if n <= 0 then
		return
	end
	if not ProfileService.update(player, function(d)
		d.snowflakes += n
	end) then
		pendingFlakes[player] = (pendingFlakes[player] or 0) + n
		player:SetAttribute("Snowflakes", (player:GetAttribute("Snowflakes") or 0) + n)
	end
end

local function checkAchievements(player: Player)
	local d = ProfileService.get(player)
	if not d then
		return
	end
	for _, a in Achievements do
		if not d.achievements[a.id] and a.check(d.avalanche, d) then
			local unlocked = {}
			ProfileService.update(player, function(x)
				x.achievements[a.id] = true
				x.snowflakes += a.snowflakes or 0
				for _, item in Cosmetics.list do
					if item.unlock == a.id and not x.owned[item.id] then
						x.owned[item.id] = true
						table.insert(unlocked, item.name)
					end
				end
			end)
			;(remotes.RewardEvent :: RemoteEvent):FireClient(player, "Achievement", { name = a.name, desc = a.desc, snowflakes = a.snowflakes or 0, items = unlocked })
		end
	end
end
ProfileService.checkAchievements = checkAchievements

-- server-computed results only (FlowService / RaceService)
function ProfileService.recordRun(player: Player, info: { finished: boolean, time: number?, flow: number, flakes: number, challenges: number, done: { string }, course: string })
	if not ProfileService.update(player, function(d)
		local av = d.avalanche
		av.runs += 1
		av.flakes += info.flakes
		av.challenges += info.challenges
		av.bestFlow = math.max(av.bestFlow, info.flow)
		for _, name in info.done do
			av.challengeDone[name] = true
		end
		if info.finished and info.time then
			av.finishes += 1
			av.courses[info.course] = true
			if av.bestTime <= 0 or info.time < av.bestTime then
				av.bestTime = info.time
			end
		end
	end) then
		return
	end
	checkAchievements(player)
end

function ProfileService.recordRace(player: Player, place: number, racers: number, finished: boolean)
	if not ProfileService.update(player, function(d)
		local av = d.avalanche
		av.races += 1
		if finished then
			av.raceFinishes += 1
			if racers >= 2 and place <= 3 then
				av.podiums += 1
			end
			if racers >= 2 and place == 1 then
				av.wins += 1
			end
		end
	end) then
		return
	end
	checkAchievements(player)
end

-- M11: per-mode personal records. Returns which records this result beat (for the results screen).
-- info.time = official race time (s), info.flow = Flow Score, info.distance = studs (Endless Descent, later).
local MODE_IDS = { Rush = true, Mayhem = true, Speed = true, Crystal = true, TimeTrial = true, Endless = true }
function ProfileService.recordModeResult(player: Player, modeId: string, info: { finished: boolean, place: number, racers: number, time: number?, flow: number, distance: number? }): { [string]: boolean }
	local beat = {}
	if not MODE_IDS[modeId] then
		return beat
	end
	ProfileService.update(player, function(d)
		local modes = d.avalanche.modes
		local r = modes[modeId]
		if type(r) ~= "table" then
			r = { plays = 0, finishes = 0, wins = 0, bestTime = 0, bestFlow = 0, bestDistance = 0 }
			modes[modeId] = r
		end
		r.plays += 1
		if info.flow > r.bestFlow then
			beat.flow = r.bestFlow > 0
			r.bestFlow = info.flow
		end
		if info.distance and info.distance > r.bestDistance then
			beat.distance = r.bestDistance > 0
			r.bestDistance = info.distance
		end
		if info.finished then
			r.finishes += 1
			if info.racers >= 2 and info.place == 1 then
				r.wins += 1
			end
			if info.time and (r.bestTime <= 0 or info.time < r.bestTime) then
				beat.time = true
				beat.firstTime = r.bestTime <= 0
				r.bestTime = info.time
			end
		end
	end)
	return beat
end

function ProfileService.modeRecord(player: Player, modeId: string): any
	local d = ProfileService.get(player)
	return d and d.avalanche.modes[modeId]
end

---------------------------------------------------------------- load
local function load(player: Player)
	local data = nil
	local ok = false
	if store then
		for attempt = 1, 6 do
			local locked = false
			ok, data = withRetries("load " .. player.UserId, function()
				local result = nil
				(store :: DataStore):UpdateAsync(keyFor(player), function(current)
					current = current or ppDefaults()
					if current.session and current.session.job ~= game.JobId and os.time() - (current.session.t or 0) < LOCK_STALE and attempt < 6 then
						locked = true
						return nil -- Pushy Penguins (or another server) still holds it: wait for its release
					end
					current.session = { job = game.JobId, t = os.time() }
					result = current
					return current, { player.UserId }
				end)
				return result
			end)
			if not locked then
				break
			end
			task.wait(5)
		end
	end
	if not player.Parent then
		return
	end
	local saveable = ok and data ~= nil
	if not saveable then
		data = ppDefaults()
		warn("[AvalancheRush] using temporary profile for", player.Name, "- progress will not be saved this session")
	end
	reconcile(data, ppDefaults())
	if type(data.avalanche) ~= "table" then
		data.avalanche = avDefaults()
	end
	migrateAv(data.avalanche)
	reconcile(data.avalanche, avDefaults())
	data.snowflakes += pendingFlakes[player] or 0
	pendingFlakes[player] = nil
	profiles[player] = { data = data, saveable = saveable, dirty = false }
	player:SetAttribute("DataSaveable", saveable)
	ProfileService.sync(player)
	player:SetAttribute("DataLoaded", true)
	for _, fn in loadedListeners do
		task.spawn(fn, player, data)
	end
	checkAchievements(player)
end

local lastSettings: { [Player]: number } = {}
local function onSettings(player: Player, key: any, value: any): boolean
	local now = os.clock()
	if now - (lastSettings[player] or 0) < 0.15 or type(key) ~= "string" then
		return false
	end
	lastSettings[player] = now
	if key == "sync" then
		-- a client script that connected late asks for a fresh snapshot (queued remote events only
		-- reach the first listener)
		if profiles[player] then
			scheduleSync(player)
		end
		return profiles[player] ~= nil
	elseif key == "tutorialDone" then
		return ProfileService.update(player, function(d)
			d.avalanche.tutorialDone = value == true
		end)
	elseif key == "musicVolume" or key == "sfxVolume" then
		if type(value) ~= "number" or not VOLUMES[value] then
			return false
		end
		return ProfileService.update(player, function(d)
			d.settings[key] = value
		end)
	elseif key == "hudScale" then
		if type(value) ~= "number" or not HUD_SCALES[value] then
			return false
		end
		return ProfileService.update(player, function(d)
			d.avalanche.ui.hudScale = value
		end)
	elseif SHARED_SETTINGS[key] and type(value) == SHARED_SETTINGS[key] then
		return ProfileService.update(player, function(d)
			d.settings[key] = value
		end)
	elseif UI_SETTINGS[key] and type(value) == UI_SETTINGS[key] then
		return ProfileService.update(player, function(d)
			d.avalanche.ui[key] = value
		end)
	end
	return false
end

function ProfileService.start()
	remotes = AR.Remotes
	local settingsRemote = remotes.SettingsRequest :: RemoteFunction
	settingsRemote.OnServerInvoke = onSettings
	Players.PlayerRemoving:Connect(function(p)
		lastSettings[p] = nil
	end)
	if RunService:IsStudio() then
		-- Studio-only debug handle (command-line requires get a separate module copy):
		-- ServerStorage.AR_ProfileDebug:Invoke(userId) -> JSON of the live profile + effective equipped
		local dbg = Instance.new("BindableFunction")
		dbg.Name = "AR_ProfileDebug"
		dbg.OnInvoke = function(userId: number)
			local pl = Players:GetPlayerByUserId(userId)
			local d = pl and ProfileService.get(pl)
			if not d then
				return nil
			end
			return game:GetService("HttpService"):JSONEncode({ data = d, saveable = ProfileService.isSaveable(pl :: Player), equipped = ProfileService.equipped(pl :: Player), store = STORE_NAME })
		end
		dbg.Parent = game:GetService("ServerStorage")
	end
	local ok, result = pcall(function()
		return DataStoreService:GetDataStore(STORE_NAME)
	end)
	if ok then
		store = result
	else
		warn("[AvalancheRush] DataStores unavailable (enable Studio API access to test saving):", result)
	end
	Players.PlayerAdded:Connect(load)
	for _, p in Players:GetPlayers() do
		task.spawn(load, p)
	end
	Players.PlayerRemoving:Connect(function(player)
		save(player, true)
		profiles[player] = nil
		pendingFlakes[player] = nil
	end)
	task.spawn(function()
		while true do
			task.wait(AUTOSAVE)
			for player, p in profiles do
				if p.saveable then
					task.spawn(save, player, false)
				end
			end
		end
	end)
	game:BindToClose(function()
		local threads = 0
		for player in profiles do
			threads += 1
			task.spawn(function()
				save(player, true)
				threads -= 1
			end)
		end
		local t0 = os.clock()
		while threads > 0 and os.clock() - t0 < 25 do
			task.wait()
		end
	end)
end

return ProfileService
