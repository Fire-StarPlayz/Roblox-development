--!strict
--[[
	LeaderboardService (server) - Milestone 11: Time Trial global board.
	Time Trial always uses the fixed (fallback) layout, so times are comparable between servers.
	OrderedDataStore "AR_TimeTrial_<course>" ("_DEV" suffix in Studio, kept apart from live data),
	key tostring(UserId), value = best official time in milliseconds (lower is better; UpdateAsync only
	ever lowers it). Times come from the server's own race clock, never from a client.
	Remotes.LeaderboardRequest (RemoteFunction): returns { top = {{rank,name,time}}, mine = time? },
	cached for 60 s; rate limited per player. All data store calls are pcall'd - a failure just
	means an empty board.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local DataStoreService = game:GetService("DataStoreService")
local UserService = game:GetService("UserService")

local AR = ReplicatedStorage.AvalancheRush
local LeaderboardService = {}

local COURSE = "GreatAvalanche"
local STORE = "AR_TimeTrial_" .. COURSE .. (if RunService:IsStudio() then "_DEV" else "")
LeaderboardService.STORE = STORE

local store: OrderedDataStore? = nil
local cache: { top: { any }, at: number } = { top = {}, at = -1e9 }
local mine: { [number]: number } = {} -- userId -> best ms (as last read/written this session)
local lastAsk: { [Player]: number } = {}
local names: { [number]: string } = {}

local function nameFor(ids: { number })
	local missing = {}
	for _, id in ids do
		if not names[id] then
			table.insert(missing, id)
		end
	end
	if #missing > 0 then
		local ok, infos = pcall(function()
			return UserService:GetUserInfosByUserIdsAsync(missing)
		 end)
		if ok and type(infos) == "table" then
			for _, info in infos do
				names[info.Id] = info.DisplayName
			end
		end
	end
end

local function refresh()
	if not store then
		return
	end
	local ok, pages = pcall(function()
		return (store :: OrderedDataStore):GetSortedAsync(true, 10, 1)
	end)
	if not ok then
		warn("[AvalancheRush] Time Trial board read failed:", pages)
		return
	end
	local rows = (pages :: DataStorePages):GetCurrentPage()
	local ids = {}
	for _, row in rows do
		table.insert(ids, tonumber(row.key) or 0)
	end
	nameFor(ids)
	local top = {}
	for i, row in rows do
		local id = tonumber(row.key) or 0
		table.insert(top, { rank = i, name = names[id] or ("Penguin " .. tostring(id)), time = row.value / 1000, userId = id })
	end
	cache = { top = top, at = os.clock() }
end

-- official race time in seconds from RaceService (server clock). Returns true if it is a new board best.
function LeaderboardService.submitTimeTrial(player: Player, seconds: number): boolean
	if not store or seconds <= 0 or seconds ~= seconds then
		return false
	end
	local ms = math.floor(seconds * 1000 + 0.5)
	local improved = false
	local ok, err = pcall(function()
		(store :: OrderedDataStore):UpdateAsync(tostring(player.UserId), function(old)
			if type(old) == "number" and old > 0 and old <= ms then
				mine[player.UserId] = old
				return nil -- keep the better time, write nothing
			end
			improved = true
			mine[player.UserId] = ms
			return ms
		end)
	end)
	if not ok then
		warn("[AvalancheRush] Time Trial board write failed:", err)
		return false
	end
	if improved then
		cache.at = -1e9 -- re-read on the next request
	end
	return improved
end

function LeaderboardService.start()
	local ok, result = pcall(function()
		return DataStoreService:GetOrderedDataStore(STORE)
	end)
	if ok then
		store = result
	else
		warn("[AvalancheRush] Time Trial board unavailable:", result)
	end
	local remote = AR.Remotes:FindFirstChild("LeaderboardRequest") :: RemoteFunction?
	if not remote then
		local rf = Instance.new("RemoteFunction")
		rf.Name = "LeaderboardRequest"
		rf.Parent = AR.Remotes
		remote = rf
	end
	(remote :: RemoteFunction).OnServerInvoke = function(player: Player)
		local now = os.clock()
		if now - (lastAsk[player] or 0) < 2 then
			return { top = cache.top, mine = if mine[player.UserId] then mine[player.UserId] / 1000 else nil }
		end
		lastAsk[player] = now
		if now - cache.at > 60 then
			refresh()
		end
		if mine[player.UserId] == nil and store then
			local okGet, v = pcall(function()
				return (store :: OrderedDataStore):GetAsync(tostring(player.UserId))
			end)
			if okGet and type(v) == "number" then
				mine[player.UserId] = v
			end
		end
		return { top = cache.top, mine = if mine[player.UserId] then mine[player.UserId] / 1000 else nil }
	end
	Players.PlayerRemoving:Connect(function(p)
		lastAsk[p] = nil
	end)
end

return LeaderboardService
