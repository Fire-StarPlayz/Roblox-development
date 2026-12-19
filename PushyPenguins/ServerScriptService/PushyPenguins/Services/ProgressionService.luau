--!strict
--[[
	ProgressionService (server) - Snowflakes, XP, achievements, collectibles, region unlocks,
	leaderboards. All rewards are granted here, server-side, from validated game events:
	  CheckpointService.onReached  -> first-time checkpoint rewards, saved mountain progress
	  MountainService events       -> region completion, summit (+ fastest-ascent leaderboard)
	  RaceService (later)          -> ProgressionService.raceResult(...)
	Collectibles: parts tagged "Collectible" with a unique CollectibleId; touching one is checked
	server-side (distance + not already owned) and saved, so it can never be claimed twice.
--]]

local CollectionService = game:GetService("CollectionService")
local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")
local ServerStorage = game:GetService("ServerStorage")
local Debris = game:GetService("Debris")

local Services = ServerScriptService.PushyPenguins.Services
local PlayerDataService = require(Services.PlayerDataService)
local CheckpointService = require(Services.CheckpointService)
local MountainService = require(Services.MountainService)
local RaceService = require(Services.RaceService)
local BumpService = require(Services.BumpService)
local ProgressionConfig = require(ReplicatedStorage.PushyPenguins.Config.ProgressionConfig)
local Achievements = require(ReplicatedStorage.PushyPenguins.Config.Achievements)

local remotes = ReplicatedStorage.PushyPenguins.Remotes
local rewardRemote = remotes:FindFirstChild("RewardEvent") :: RemoteEvent

local DEV = RunService:IsStudio()
local function ordered(name: string): OrderedDataStore?
	local ok, s = pcall(function()
		return DataStoreService:GetOrderedDataStore(name .. (if DEV then "_DEV" else ""))
	end)
	return if ok then s else nil
end
local boards = {
	SummitTime = ordered("PP_FastestAscent"),   -- seconds*10, ascending
	RaceWins = ordered("PP_RaceWins"),          -- descending
	Summits = ordered("PP_Summits"),            -- descending
}

local ProgressionService = {}
local summitThisSession: { [Player]: boolean } = {}

local function regionAchievement(index: number): string?
	return ({ "FoothillExplorer", "GlacierGlider", "CrystalCollector", "BlizzardSurvivor", "PeakPerformer" })[index]
end

-- Grant Snowflakes + XP, tell the client why
function ProgressionService.grant(player: Player, reward: { snowflakes: number, xp: number }, reason: string)
	local levelBefore = 0
	local levelAfter = 0
	PlayerDataService.update(player, function(d)
		levelBefore = ProgressionConfig.levelFromXp(d.xp)
		d.snowflakes += reward.snowflakes
		d.xp += reward.xp
		levelAfter = ProgressionConfig.levelFromXp(d.xp)
	end)
	rewardRemote:FireClient(player, "Reward", reward.snowflakes, reason)
	if levelAfter > levelBefore then
		rewardRemote:FireClient(player, "LevelUp", levelAfter)
	end
end

function ProgressionService.unlockCosmetic(player: Player, id: string)
	PlayerDataService.update(player, function(d) d.owned[id] = true end)
end

function ProgressionService.award(player: Player, id: string)
	local def = Achievements.byId[id]
	local data = PlayerDataService.get(player)
	if not def or not data or data.achievements[id] then return end
	PlayerDataService.update(player, function(d)
		d.achievements[id] = os.time()
		if def.unlock then d.owned[def.unlock] = true end
	end)
	rewardRemote:FireClient(player, "Achievement", id)
	if def.reward > 0 then
		ProgressionService.grant(player, { snowflakes = def.reward, xp = def.reward }, def.name)
	end
end

local function setBoard(name: string, player: Player, value: number)
	local board = boards[name]
	if not board then return end
	-- 2026-12-18: OrderedDataStore:SetAsync does NOT accept a userIds argument (it threw
	-- "ParameterNotAllowed", inside a pcall, so every board write silently failed). The key still
	-- uses the User_<id> pattern.
	task.spawn(function()
		local ok, err = pcall(function()
			(board :: OrderedDataStore):SetAsync("User_" .. player.UserId, value)
		end)
		if not ok then warn("[Boards] " .. name .. " write failed: " .. tostring(err)) end
	end)
end

---------------------------------------------------------------- mountain
local function onCheckpoint(player: Player, part: BasePart, _isNew: boolean)
	if part:GetAttribute("Course") ~= "Mountain" then return end
	local order = part:GetAttribute("Order") :: number
	local data = PlayerDataService.get(player)
	if not data then return end
	if order > data.mountain.highest then
		PlayerDataService.update(player, function(d) d.mountain.highest = order end)
		if order > 1 then
			ProgressionService.grant(player, ProgressionConfig.Rewards.NewCheckpoint, "New checkpoint")
		end
		if order >= 2 then ProgressionService.award(player, "IceBreaker") end
	end
end

local function onRegionComplete(player: Player, _name: string, index: number)
	local data = PlayerDataService.get(player)
	if not data then return end
	local key = tostring(index)
	if not data.mountain.regionsDone[key] then
		PlayerDataService.update(player, function(d) d.mountain.regionsDone[key] = true end)
		ProgressionService.grant(player, ProgressionConfig.Rewards.RegionFirstComplete, "Region complete")
	end
	local ach = regionAchievement(index)
	if ach then ProgressionService.award(player, ach) end
end

local function onSummit(player: Player, time: number?, _isNew: boolean)
	local data = PlayerDataService.get(player)
	if not data then return end
	local first = data.mountain.summits == 0
	PlayerDataService.update(player, function(d)
		d.mountain.summits += 1
		if time and (d.mountain.bestTime == 0 or time < d.mountain.bestTime) then
			d.mountain.bestTime = time
		end
	end)
	if first then
		ProgressionService.grant(player, ProgressionConfig.Rewards.SummitFirst, "First summit!")
	elseif not summitThisSession[player] then
		ProgressionService.grant(player, ProgressionConfig.Rewards.SummitRepeat, "Summit")
	end
	summitThisSession[player] = true
	ProgressionService.award(player, "KingOfTheMountain")
	if data.mountain.summits >= 3 then ProgressionService.award(player, "MountainExplorer") end
	if time and time < 20 * 60 then ProgressionService.award(player, "ParkourMaster") end
	setBoard("Summits", player, data.mountain.summits)
	if time then setBoard("SummitTime", player, math.floor(data.mountain.bestTime * 10)) end
end

-- Region lift: teleport to the start of any region you have reached before
local function regionStartIds(): { [number]: { id: string, order: number } }
	local result = {}
	for _, p in CollectionService:GetTagged("Checkpoint") do
		if p:GetAttribute("Course") == "Mountain" and p:GetAttribute("RegionStart") then
			result[p:GetAttribute("RegionIndex")] = { id = p:GetAttribute("CheckpointId"), order = p:GetAttribute("Order") }
		end
	end
	return result
end

---------------------------------------------------------------- collectibles
local collectibleTotal = 0
local function onCollectibleTouched(part: BasePart, hit: BasePart)
	local character = hit.Parent
	local player = character and Players:GetPlayerFromCharacter(character)
	if not player then return end
	local id = part:GetAttribute("CollectibleId")
	local data = PlayerDataService.get(player)
	if type(id) ~= "string" or not data or data.collectibles[id] then return end
	local root = (character :: Model):FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root or (root.Position - part.Position).Magnitude > 12 then return end
	PlayerDataService.update(player, function(d) d.collectibles[id] = true end)
	ProgressionService.grant(player, ProgressionConfig.Rewards.Collectible, "Golden Fish")
	rewardRemote:FireClient(player, "Collected", id)
	local count = 0
	for _ in data.collectibles do count += 1 end
	if collectibleTotal > 0 and count >= collectibleTotal then
		ProgressionService.award(player, "GoldenFishCollector")
	end
end

---------------------------------------------------------------- races
-- Called by RaceService before results are shown; writes reward/pb onto each entry for the UI
local function onRaceResults(results)
	for _, e in results.entries do
		local player: Player = e.player
		local data = player.Parent and PlayerDataService.get(player)
		if data and not e.left then
			local total = { snowflakes = 0, xp = 0 }
			local function add(r) total.snowflakes += r.snowflakes total.xp += r.xp end
			local key = results.mode .. "_" .. results.difficulty .. (if results.daily then "_Daily" else "")
			PlayerDataService.update(player, function(d)
				d.race.played += 1
				if e.finished then
					d.race.finished += 1
					local pb = d.race.bestTimes[key]
					e.pb = pb
					if e.time and (not pb or e.time < pb) then
						d.race.bestTimes[key] = math.floor(e.time * 100) / 100
						e.newPb = pb ~= nil
					end
					if results.ranked and e.place == 1 then d.race.wins += 1 end
					if results.ranked and e.place and e.place <= 3 then d.race.podiums += 1 end
				end
			end)
			if e.finished then
				add(ProgressionConfig.Rewards.RaceFinish)
				if results.ranked and e.place and ProgressionConfig.Rewards.RacePlace[e.place] then add(ProgressionConfig.Rewards.RacePlace[e.place]) end
				if e.newPb then add(ProgressionConfig.Rewards.RacePersonalBest) end
				ProgressionService.award(player, "FirstRace")
				if e.clean then ProgressionService.award(player, "PerfectRun") end
				if results.ranked and e.place == 1 then
					if e.photoFinish then ProgressionService.award(player, "PhotoFinish") end
					if results.mode == "Slide" then ProgressionService.award(player, "SlideSpecialist") end
					if data.race.wins >= 5 then ProgressionService.award(player, "PenguinChampion") end
					setBoard("RaceWins", player, data.race.wins)
				end
			else
				add(ProgressionConfig.Rewards.RaceDNF)
			end
			if not results.ranked then
				total.snowflakes = math.floor(total.snowflakes / 2)
				total.xp = math.floor(total.xp / 2)
			end
			e.reward = total.snowflakes
			ProgressionService.grant(player, total, "Race")
		end
	end
end

local function onBump(attacker: Player, _target: Player)
	local data = PlayerDataService.get(attacker)
	if not data then return end
	PlayerDataService.update(attacker, function(d) d.stats.bumps += 1 end)
	if data.stats.bumps >= 25 then ProgressionService.award(attacker, "PushyPenguin") end
end

---------------------------------------------------------------- start
function ProgressionService.start()
	RaceService.onResults(onRaceResults)
	BumpService.onBump(onBump)
	CheckpointService.onReached(onCheckpoint)
	MountainService.on("RegionComplete", onRegionComplete)
	MountainService.on("Summit", onSummit)

	PlayerDataService.onLoaded(function(player, data)
		-- restore saved mountain progress so region lifts and checkpoint order work
		CheckpointService.restoreProgress(player, "Mountain", data.mountain.highest)
		ProgressionService.award(player, "FirstWaddle")
		-- 2026-12-18: boards were only written when a NEW record happened, so records players already
		-- had never showed ("Be the first!" forever). Write every player's saved records on join.
		if PlayerDataService.isSaveable(player) then
			if (data.mountain.summits or 0) > 0 then setBoard("Summits", player, data.mountain.summits) end
			if (data.mountain.bestTime or 0) > 0 then setBoard("SummitTime", player, math.floor(data.mountain.bestTime * 10)) end
			if (data.race.wins or 0) > 0 then setBoard("RaceWins", player, data.race.wins) end
		end
		-- daily first-play bonus (UTC day)
		local today = os.time() // 86400
		if data.lastDaily ~= today then
			PlayerDataService.update(player, function(d) d.lastDaily = today end)
			ProgressionService.grant(player, ProgressionConfig.Rewards.DailyFirstPlay, "Daily snowflakes")
		end
	end)

	for _, p in CollectionService:GetTagged("Collectible") do
		collectibleTotal += 1
		p.Touched:Connect(function(hit) onCollectibleTouched(p, hit) end)
	end
	workspace:SetAttribute("CollectibleTotal", collectibleTotal)

	local lift = remotes:FindFirstChild("RegionTeleport") :: RemoteEvent
	lift.OnServerEvent:Connect(function(player, index)
		if type(index) ~= "number" then return end
		local data = PlayerDataService.get(player)
		local start = regionStartIds()[index]
		if not data or not start or data.mountain.highest < start.order then return end
		CheckpointService.restoreProgress(player, "Mountain", data.mountain.highest)
		CheckpointService.teleportTo(player, start.id)
	end)

	Players.PlayerRemoving:Connect(function(player) summitThisSession[player] = nil end)

	-- Snowflake Lodge hot cocoa: the penguin holds a steaming mug for a while (looks only) + one-time achievement
	local mugTemplate = ServerStorage:FindFirstChild("PushyPenguins") and ServerStorage.PushyPenguins:FindFirstChild("CocoaMug")
	local function giveCocoa(player: Player)
		local char = player.Character
		local arm = char and (char:FindFirstChild("RightArm") or char:FindFirstChild("Right Arm") or char:FindFirstChild("RightHand")) :: BasePart?
		if not char or not arm or not mugTemplate then return end
		local old = char:FindFirstChild("CocoaMug")
		if old then old:Destroy() end
		local mug = mugTemplate:Clone()
		local handle = mug.PrimaryPart :: BasePart
		-- cup's long axis (X) points up; mug sits at the flipper tip, in front of the belly
		mug:PivotTo(CFrame.new((arm.CFrame * CFrame.new(-0.35, -0.85, -0.6)).Position) * (char:GetPivot().Rotation * CFrame.Angles(0, 0, math.rad(90))))
		for _, p in mug:GetDescendants() do
			if p:IsA("BasePart") then p.Anchored = false p.CanCollide = false p.CanQuery = false p.CanTouch = false p.Massless = true end
		end
		local weld = Instance.new("WeldConstraint")
		weld.Part0 = arm weld.Part1 = handle weld.Parent = handle
		mug.Parent = char
		Debris:AddItem(mug, 30)
		ProgressionService.award(player, "CozyCocoa")
	end
	local function hookCocoa(prompt: Instance)
		if prompt:IsA("ProximityPrompt") then
			prompt.Triggered:Connect(giveCocoa)
		end
	end
	for _, prompt in CollectionService:GetTagged("CocoaPrompt") do hookCocoa(prompt) end
	CollectionService:GetInstanceAddedSignal("CocoaPrompt"):Connect(hookCocoa)

	-- leaderboard displays (village boards), refreshed every 2 minutes
	task.spawn(function()
		local specs = {
			{ board = "SummitTime", part = "SummitBoard", title = "Fastest Ascent", ascending = true, fmt = function(v) return string.format("%d:%02d", (v // 10) // 60, (v // 10) % 60) end },
			{ board = "RaceWins", part = "RaceBoard", title = "Penguin Rush Wins", ascending = false, fmt = tostring },
			{ board = "Summits", part = "AchievementBoard", title = "Summit Climbs", ascending = false, fmt = tostring },
		}
		local firstPass = true
		task.wait(10)
		while true do
			for _, spec in specs do
				local store = boards[spec.board]
				local display = workspace:FindFirstChild(spec.part, true)
				if display and display:IsA("BasePart") then
					local lines = {}
					if store then
						local ok, pages = pcall(function() return (store :: OrderedDataStore):GetSortedAsync(spec.ascending, 10) end)
						if ok and pages then
							for rank, entry in pages:GetCurrentPage() do
								local userId = tonumber(string.match(entry.key, "%d+")) or 0
								local okName, name = pcall(function() return Players:GetNameFromUserIdAsync(userId) end)
								table.insert(lines, string.format("%d. %s  %s", rank, if okName then name else "Penguin", spec.fmt(entry.value)))
							end
						end
					end
					if #lines == 0 then table.insert(lines, "<i>Be the first!</i>") end
					local gui = display:FindFirstChild("BoardGui") or Instance.new("SurfaceGui")
					gui.Name = "BoardGui"
					gui.Face = Enum.NormalId.Front
					gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
					gui.PixelsPerStud = 40
					gui.LightInfluence = 0 -- readable under the roof's shadow
					gui.ClipsDescendants = true
					-- big title on top (~1.8 studs tall), the ranking below it; both inset from the edges
					-- and auto-fitted so no letter ever touches or leaves the board
					local function boardLabel(name: string, pos: UDim2, size: UDim2, maxSize: number)
						local l = gui:FindFirstChild(name) or Instance.new("TextLabel")
						l.Name = name
						l.AnchorPoint = Vector2.new(0.5, 0)
						l.Position = pos
						l.Size = size
						l.BackgroundTransparency = 1
						l.TextColor3 = Color3.new(1, 1, 1)
						l.TextStrokeTransparency = 0.6
						l.Font = Enum.Font.FredokaOne
						l.RichText = true
						l.TextScaled = true
						l.TextWrapped = true
						local c = l:FindFirstChildOfClass("UITextSizeConstraint") or Instance.new("UITextSizeConstraint")
						c.MaxTextSize = maxSize
						c.Parent = l
						l.Parent = gui
						return l
					end
					local title = boardLabel("Title", UDim2.fromScale(0.5, 0.05), UDim2.fromScale(0.92, 0.2), 80)
					title.Text = "<b>" .. spec.title .. "</b>"
					title.TextColor3 = Color3.fromRGB(255, 215, 120)
					local label = boardLabel("Text", UDim2.fromScale(0.5, 0.28), UDim2.fromScale(0.9, 0.67), 44)
					label.TextYAlignment = Enum.TextYAlignment.Top
					label.Text = table.concat(lines, "\n")
					gui.Parent = display
				end
			end
			-- first refresh soon after the server starts (players' records are written on join),
			-- then every 2 minutes
			task.wait(if firstPass then 20 else 120)
			firstPass = false
		end
	end)
end

return ProgressionService
