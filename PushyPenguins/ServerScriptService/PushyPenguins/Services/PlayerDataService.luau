--!strict
--[[
	PlayerDataService (server) - persistent player data with DataStoreService.

	* Key "User_<UserId>" (fixed pattern for automated right-to-be-forgotten); userIds returned
	  from every UpdateAsync.
	* Separate stores for Studio testing ("..._DEV") and live servers.
	* Versioned schema with migrations; missing fields are filled from defaults on load.
	* Session lock (job id + timestamp) so two servers never overwrite each other; a stale lock
	  (> LOCK_STALE seconds) is taken over.
	* Retries with exponential backoff. If loading ultimately fails, the profile is marked
	  NOT SAVEABLE so defaults never overwrite real data; the player is told progress won't save.
	* Autosave every AUTOSAVE seconds, on leave, and on BindToClose.
	* Purchase receipts (processed ids) live in the profile -> no duplicate fulfilment.

	API: get(player) -> data?; update(player, fn(data)) ; onLoaded(fn(player, data)); isSaveable(player)
	     sync(player) pushes a client-safe snapshot (DataSync remote) and attributes.
--]]

local DataStoreService = game:GetService("DataStoreService")
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local ProgressionConfig = require(ReplicatedStorage.PushyPenguins.Config.ProgressionConfig)

local SCHEMA_VERSION = 1
local STORE_NAME = if RunService:IsStudio() then "PushyPenguins_PlayerData_DEV" else "PushyPenguins_PlayerData"
local AUTOSAVE = 120
local LOCK_STALE = 600
local MAX_RETRIES = 5

local PlayerDataService = {}

local store: DataStore? = nil
local profiles: { [Player]: { data: any, saveable: boolean, dirty: boolean } } = {}
local loadedListeners: { (Player, any) -> () } = {}
local syncRemote: RemoteEvent

local function defaults()
	return {
		version = SCHEMA_VERSION,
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

-- Fill any missing keys from defaults (recursively, tables only one level deep where needed)
local function reconcile(data, template)
	for k, v in template do
		if data[k] == nil then
			data[k] = if type(v) == "table" then table.clone(v) else v
		elseif type(v) == "table" and type(data[k]) == "table" and next(v) ~= nil and #v == 0 then
			reconcile(data[k], v)
		end
	end
end

local MIGRATIONS: { [number]: (any) -> () } = {
	-- [1] = function(data) ... upgrade v1 -> v2 ... end,
}

local function migrate(data)
	local v = data.version or 1
	while v < SCHEMA_VERSION do
		local fn = MIGRATIONS[v]
		if fn then fn(data) end
		v += 1
	end
	data.version = SCHEMA_VERSION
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
		warn(string.format("[PlayerData] %s failed (attempt %d): %s", label, attempt, tostring(result)))
		-- permission errors (e.g. Studio API access disabled) won't fix themselves: fail fast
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

-- Client-safe snapshot (no receipts/session)
local function snapshot(data)
	local level, into, needed = ProgressionConfig.levelFromXp(data.xp)
	return {
		snowflakes = data.snowflakes, xp = data.xp, level = level, levelXp = into, levelNeed = needed,
		mountain = data.mountain, race = data.race, collectibles = data.collectibles, achievements = data.achievements,
		owned = data.owned, equipped = data.equipped, settings = data.settings, stats = data.stats,
		tutorialDone = data.tutorialDone,
	}
end

function PlayerDataService.sync(player: Player)
	local profile = profiles[player]
	if not profile then return end
	local data = profile.data
	local level = ProgressionConfig.levelFromXp(data.xp)
	player:SetAttribute("Snowflakes", data.snowflakes)
	player:SetAttribute("Level", level)
	player:SetAttribute("ReducedWeather", data.settings.reducedWeather)
	player:SetAttribute("ReducedMotion", data.settings.reducedMotion)
	player:SetAttribute("MusicVolume", data.settings.musicVolume or 0.5)
	player:SetAttribute("SfxVolume", data.settings.sfxVolume or 0.8)
	player:SetAttribute("TutorialDone", data.tutorialDone)
	syncRemote:FireClient(player, snapshot(data))
end

local pendingSync: { [Player]: boolean } = {}
local function scheduleSync(player: Player)
	if pendingSync[player] then return end
	pendingSync[player] = true
	task.delay(0.25, function()
		pendingSync[player] = nil
		if profiles[player] then PlayerDataService.sync(player) end
	end)
end

function PlayerDataService.get(player: Player): any
	local profile = profiles[player]
	return profile and profile.data
end

function PlayerDataService.isSaveable(player: Player): boolean
	local profile = profiles[player]
	return profile ~= nil and profile.saveable
end

-- Mutate data through here so changes are marked dirty and synced
function PlayerDataService.update(player: Player, fn: (any) -> ())
	local profile = profiles[player]
	if not profile then return false end
	fn(profile.data)
	profile.dirty = true
	scheduleSync(player)
	return true
end

function PlayerDataService.onLoaded(fn: (Player, any) -> ())
	table.insert(loadedListeners, fn)
	for player, profile in profiles do
		task.spawn(fn, player, profile.data)
	end
end

local function save(player: Player, release: boolean)
	local profile = profiles[player]
	if not profile or not profile.saveable or not store then return end
	local data = profile.data
	local userIds = { player.UserId }
	withRetries("save " .. player.UserId, function()
		(store :: DataStore):UpdateAsync(keyFor(player), function(current)
			-- never write over another server's live session
			if current and current.session and current.session.job ~= game.JobId and os.time() - (current.session.t or 0) < LOCK_STALE then
				return nil
			end
			data.session = if release then nil else { job = game.JobId, t = os.time() }
			return data, userIds
		end)
		return true
	end)
	profile.dirty = false
end
PlayerDataService.save = save

local function load(player: Player)
	local data = nil
	local ok = false
	if store then
		for attempt = 1, 6 do
			local locked = false
			ok, data = withRetries("load " .. player.UserId, function()
				local result = nil
				(store :: DataStore):UpdateAsync(keyFor(player), function(current)
					current = current or defaults()
					if current.session and current.session.job ~= game.JobId and os.time() - (current.session.t or 0) < LOCK_STALE and attempt < 6 then
						locked = true
						return nil -- someone else's session: wait and retry
					end
					current.session = { job = game.JobId, t = os.time() }
					result = current
					return current, { player.UserId }
				end)
				return result
			end)
			if not locked then break end
			task.wait(5)
		end
	end
	if not player.Parent then return end
	local saveable = ok and data ~= nil
	if not saveable then
		data = defaults()
		warn("[PlayerData] Using temporary data for", player.Name, "- progress will not be saved this session")
	end
	migrate(data)
	reconcile(data, defaults())
	profiles[player] = { data = data, saveable = saveable, dirty = false }
	player:SetAttribute("DataSaveable", saveable)
	PlayerDataService.sync(player)
	player:SetAttribute("DataLoaded", true)
	-- 2026-12-18 rejoin fix: a RemoteEvent fired before the client listens is queued for the FIRST
	-- script that connects only, so other client scripts (progress HUD, golden fish, lift) missed the
	-- first snapshot and showed 0 Snowflakes / level 1 / solid fish. Re-send a little later too.
	for _, d in { 3, 8 } do
		task.delay(d, function()
			if profiles[player] then PlayerDataService.sync(player) end
		end)
	end
	for _, fn in loadedListeners do
		task.spawn(fn, player, data)
	end
end

function PlayerDataService.start()
	syncRemote = ReplicatedStorage.PushyPenguins.Remotes:FindFirstChild("DataSync") :: RemoteEvent
	local ok, result = pcall(function()
		return DataStoreService:GetDataStore(STORE_NAME)
	end)
	if ok then
		store = result
	else
		warn("[PlayerData] DataStores unavailable (enable Studio API access to test saving):", result)
	end
	Players.PlayerAdded:Connect(load)
	for _, p in Players:GetPlayers() do task.spawn(load, p) end
	Players.PlayerRemoving:Connect(function(player)
		save(player, true)
		profiles[player] = nil
	end)
	task.spawn(function()
		while true do
			task.wait(AUTOSAVE)
			for player, profile in profiles do
				if profile.saveable then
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
		while threads > 0 and os.clock() - t0 < 25 do task.wait() end
	end)
	-- a client script that just started asks for the current snapshot (rate limited)
	local requestSync = ReplicatedStorage.PushyPenguins.Remotes:FindFirstChild("RequestSync") :: RemoteEvent?
	local lastReq: { [Player]: number } = {}
	if requestSync then
		requestSync.OnServerEvent:Connect(function(player)
			if os.clock() - (lastReq[player] or 0) < 1 then return end
			lastReq[player] = os.clock()
			scheduleSync(player)
		end)
	end
	-- client tells us the tutorial is finished
	local tutorialDone = ReplicatedStorage.PushyPenguins.Remotes:FindFirstChild("TutorialDone") :: RemoteEvent
	tutorialDone.OnServerEvent:Connect(function(player)
		PlayerDataService.update(player, function(d) d.tutorialDone = true end)
	end)
	-- settings changes from the client (validated keys/types only)
	local settingsRemote = ReplicatedStorage.PushyPenguins.Remotes:FindFirstChild("UpdateSetting") :: RemoteEvent
	settingsRemote.OnServerEvent:Connect(function(player, key, value)
		local data = PlayerDataService.get(player)
		if not data or type(key) ~= "string" then return end
		local current = data.settings[key]
		if current == nil or typeof(value) ~= typeof(current) then return end
		if type(value) == "number" then value = math.clamp(value, 0, 1) end
		PlayerDataService.update(player, function(d) d.settings[key] = value end)
	end)
end

return PlayerDataService
