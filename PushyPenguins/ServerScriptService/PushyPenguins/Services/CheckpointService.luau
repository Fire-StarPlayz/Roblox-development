--!strict
--[[
	CheckpointService (server) - checkpoints, fall detection and respawning.

	Checkpoint parts are tagged "Checkpoint" with attributes:
	  CheckpointId (string, unique)   Course (string, e.g. "Lab", "Mountain")
	  Order (number, 1..n per course) Region (string, display name)
	Parts tagged "KillZone" return a touching penguin to its checkpoint.

	Rules:
	  * A checkpoint activates only if Order <= highest reached + 1 on that course
	    (no skipping ahead / teleport exploits).
	  * Touching an earlier checkpoint makes it the respawn point without lowering
	    the highest recorded progress (revisiting is safe).
	  * Falling below MovementConfig.KILL_Y or touching a KillZone teleports the
	    penguin back instantly (no death screen), momentum cleared.

	Persistence is in-memory for now; PlayerDataService (Milestone 7) will save it.
--]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local MovementConfig = require(ReplicatedStorage.PushyPenguins.Config.MovementConfig)
local remotes = ReplicatedStorage.PushyPenguins.Remotes
local checkpointReached = remotes.CheckpointReached :: RemoteEvent

type CourseProgress = { highest: number, current: string? }
type PlayerState = { courses: { [string]: CourseProgress }, activeCourse: string?, lastTouch: { [string]: number }, lastRespawn: number }

local CheckpointService = {}

local states: { [Player]: PlayerState } = {}
local checkpointsById: { [string]: BasePart } = {}

local TOUCH_DEBOUNCE = 1
local RESPAWN_DEBOUNCE = 0.5

local function getState(player: Player): PlayerState
	local state = states[player]
	if not state then
		state = { courses = {}, activeCourse = nil, lastTouch = {}, lastRespawn = 0 }
		states[player] = state
	end
	return state
end

local function getSpawnCFrame(part: BasePart): CFrame
	-- Stand on top of the pad, facing the pad's look direction
	local top = part.CFrame * CFrame.new(0, part.Size.Y / 2 + 3.5, 0)
	local look = part.CFrame.LookVector
	local flatLook = Vector3.new(look.X, 0, look.Z)
	if flatLook.Magnitude < 1e-3 then
		flatLook = -Vector3.zAxis
	end
	return CFrame.lookAt(top.Position, top.Position + flatLook.Unit)
end

function CheckpointService.getRespawnCFrame(player: Player): CFrame?
	local state = getState(player)
	local course = state.activeCourse
	if not course then
		return nil
	end
	local progress = state.courses[course]
	local part = progress and progress.current and checkpointsById[progress.current]
	if part then
		return getSpawnCFrame(part)
	end
	return nil
end

function CheckpointService.getProgress(player: Player, course: string): CourseProgress?
	return getState(player).courses[course]
end

-- Listeners: fn(player, part, isNew) after a checkpoint is accepted (used by progression/rewards)
local listeners: { (Player, BasePart, boolean) -> () } = {}
function CheckpointService.onReached(fn: (Player, BasePart, boolean) -> ())
	table.insert(listeners, fn)
end

-- 2026-12-18: fn(player) whenever the player is moved off their run by the server (region lift,
-- return to village). MountainService cancels the timed run.
local moveListeners: { (Player) -> () } = {}
function CheckpointService.onMoved(fn: (Player) -> ())
	table.insert(moveListeners, fn)
end
local function emitMoved(player: Player)
	for _, fn in moveListeners do
		task.spawn(fn, player)
	end
end

function CheckpointService.getCheckpoint(id: string): BasePart?
	return checkpointsById[id]
end

-- Restore saved progress (PlayerDataService) without firing rewards
function CheckpointService.restoreProgress(player: Player, course: string, highest: number)
	local state = getState(player)
	local progress = state.courses[course]
	if not progress then
		progress = { highest = 0, current = nil }
		state.courses[course] = progress
	end
	progress.highest = math.max(progress.highest, highest)
end

-- Make a checkpoint the active respawn point and move the player there (region teleports).
-- Only allowed for checkpoints the player has already reached.
function CheckpointService.teleportTo(player: Player, id: string): boolean
	local part = checkpointsById[id]
	if not part then
		return false
	end
	local course, order = part:GetAttribute("Course"), part:GetAttribute("Order")
	local state = getState(player)
	local progress = state.courses[course]
	if not progress or order > progress.highest then
		return false
	end
	progress.current = id
	state.activeCourse = course
	state.lastRespawn = 0
	emitMoved(player)
	CheckpointService.respawnAtCheckpoint(player)
	return true
end

-- Leave any course (e.g. returning to the village): respawn falls back to SpawnLocation
function CheckpointService.clearActive(player: Player)
	getState(player).activeCourse = nil
	emitMoved(player)
end

-- Server-driven placement (race start grid): make a checkpoint current without the order rule
function CheckpointService.forceCheckpoint(player: Player, id: string)
	local part = checkpointsById[id]
	if not part then return end
	local course = part:GetAttribute("Course")
	local state = getState(player)
	state.courses[course] = { highest = part:GetAttribute("Order"), current = id }
	state.activeCourse = course
end

-- Drop all progress for a temporary course (race cleanup)
function CheckpointService.forgetCourse(course: string)
	for _, state in states do
		state.courses[course] = nil
		if state.activeCourse == course then state.activeCourse = nil end
	end
	for id, part in checkpointsById do
		if part:GetAttribute("Course") == course then checkpointsById[id] = nil end
	end
end

local function getActivePart(player: Player): BasePart?
	local state = getState(player)
	local course = state.activeCourse
	local progress = course and state.courses[course]
	return progress and progress.current and checkpointsById[progress.current] or nil
end

-- Teleport a live character back to its checkpoint (fall / kill zone / manual reset)
function CheckpointService.respawnAtCheckpoint(player: Player)
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not (character and root) then
		return
	end
	local state = getState(player)
	if os.clock() - state.lastRespawn < RESPAWN_DEBOUNCE then
		return
	end
	state.lastRespawn = os.clock()

	local target = CheckpointService.getRespawnCFrame(player)
	if not target then
		-- No checkpoint yet: a normal respawn puts the player at a SpawnLocation
		player:LoadCharacter()
		return
	end
	root.AssemblyLinearVelocity = Vector3.zero
	root.AssemblyAngularVelocity = Vector3.zero
	character:PivotTo(target)
	-- Tells the owning client to cancel slides/dashes (see ControlScript)
	character:SetAttribute("respawnCount", (character:GetAttribute("respawnCount") or 0) + 1)
end

local function onCheckpointTouched(part: BasePart, hit: BasePart)
	local character = hit.Parent
	if not character or not character:IsA("Model") then
		return
	end
	local player = Players:GetPlayerFromCharacter(character)
	if not player then
		return
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not humanoid or humanoid.Health <= 0 then
		return
	end

	local id = part:GetAttribute("CheckpointId")
	local course = part:GetAttribute("Course")
	local order = part:GetAttribute("Order")
	if type(id) ~= "string" or type(course) ~= "string" or type(order) ~= "number" then
		return
	end

	local state = getState(player)
	local now = os.clock()
	if now - (state.lastTouch[id] or 0) < TOUCH_DEBOUNCE then
		return
	end
	state.lastTouch[id] = now

	local progress = state.courses[course]
	if not progress then
		progress = { highest = 0, current = nil }
		state.courses[course] = progress
	end

	-- Order validation: can't skip ahead more than one checkpoint
	if order > progress.highest + 1 then
		return
	end

	local isNew = order > progress.highest
	local changedRespawn = progress.current ~= id or state.activeCourse ~= course
	if isNew then
		progress.highest = order
	end
	progress.current = id
	state.activeCourse = course

	if isNew or changedRespawn then
		local region = part:GetAttribute("Region")
		checkpointReached:FireClient(player, id, course, order, if type(region) == "string" then region else course, isNew)
		for _, fn in listeners do
			task.spawn(fn, player, part, isNew)
		end
	elseif course == "Mountain" and order == 1 then
		-- 2026-12-18: walking back through the gate always restarts the timed run (no toast)
		for _, fn in listeners do
			task.spawn(fn, player, part, false)
		end
	end
end

local function registerCheckpoint(part: Instance)
	if not part:IsA("BasePart") then
		return
	end
	local id = part:GetAttribute("CheckpointId")
	if type(id) ~= "string" then
		warn("[CheckpointService] Checkpoint without CheckpointId:", part:GetFullName())
		return
	end
	if checkpointsById[id] and checkpointsById[id] ~= part then
		warn("[CheckpointService] Duplicate CheckpointId:", id)
	end
	checkpointsById[id] = part
	part.Touched:Connect(function(hit)
		onCheckpointTouched(part, hit)
	end)
end

local killZones: { BasePart } = {}
-- true when the root part (or the feet ~2.5 studs below it) is inside a kill zone box;
-- backs up Touched, which can miss a penguin that settles into a zone without a new contact
local function insideKillZone(root: BasePart): boolean
	for _, zone in killZones do
		if zone.Parent then
			local half = zone.Size / 2
			for _, dy in { 0, -2.5 } do
				local l = zone.CFrame:PointToObjectSpace(root.Position + Vector3.new(0, dy, 0))
				if math.abs(l.X) <= half.X and math.abs(l.Y) <= half.Y and math.abs(l.Z) <= half.Z then
					return true
				end
			end
		end
	end
	return false
end

local function registerKillZone(part: Instance)
	if not part:IsA("BasePart") then
		return
	end
	table.insert(killZones, part)
	part.Touched:Connect(function(hit)
		local character = hit.Parent
		local player = character and Players:GetPlayerFromCharacter(character)
		if player then
			CheckpointService.respawnAtCheckpoint(player)
		end
	end)
end

local function onCharacterAdded(player: Player, character: Model)
	local target = CheckpointService.getRespawnCFrame(player)
	if not target then
		return
	end
	local root = character:WaitForChild("HumanoidRootPart", 5)
	if root and character.Parent then
		character:PivotTo(target)
	end
end

function CheckpointService.start()
	for _, part in CollectionService:GetTagged("Checkpoint") do
		registerCheckpoint(part)
	end
	CollectionService:GetInstanceAddedSignal("Checkpoint"):Connect(registerCheckpoint)
	for _, part in CollectionService:GetTagged("KillZone") do
		registerKillZone(part)
	end
	CollectionService:GetInstanceAddedSignal("KillZone"):Connect(registerKillZone)

	local function onPlayerAdded(player: Player)
		player.CharacterAdded:Connect(function(character)
			onCharacterAdded(player, character)
		end)
	end
	Players.PlayerAdded:Connect(onPlayerAdded)
	for _, player in Players:GetPlayers() do
		onPlayerAdded(player)
	end
	Players.PlayerRemoving:Connect(function(player)
		states[player] = nil
	end)

	-- Fall detection: one batched check for all players, 10x per second
	local accumulator = 0
	RunService.Heartbeat:Connect(function(dt)
		accumulator += dt
		if accumulator < 0.1 then
			return
		end
		accumulator = 0
		for _, player in Players:GetPlayers() do
			local character = player.Character
			local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
			if root then
				local y = root.Position.Y
				local fell = y < MovementConfig.KILL_Y or insideKillZone(root)
				if not fell then
					-- Mountain checkpoints carry FallMargin: dropping that far below the active
					-- checkpoint means you fell off the route (onto a lower trail or slope)
					local part = getActivePart(player)
					local margin = part and part:GetAttribute("FallMargin")
					if part and type(margin) == "number" and y < part.Position.Y - margin then
						fell = true
					end
				end
				if fell then
					CheckpointService.respawnAtCheckpoint(player)
				else
					-- 2026-12-18: each checkpoint is a tall box (pad footprint + 2 studs, 14 studs high),
					-- so jumping, sliding or dashing over the pad still counts
					for _, part in checkpointsById do
						if part.Parent and (part.Position - root.Position).Magnitude < 40 then
							local l = part.CFrame:PointToObjectSpace(root.Position)
							local half = part.Size / 2
							if math.abs(l.X) <= half.X + 2 and math.abs(l.Z) <= half.Z + 2 and l.Y >= -half.Y - 1 and l.Y <= half.Y + 14 then
								onCheckpointTouched(part, root)
							end
						end
					end
				end
			end
		end
	end)

	-- Manual "return to checkpoint" request from the client (rate limited by RESPAWN_DEBOUNCE)
	local requestRespawn = remotes.RequestRespawn :: RemoteEvent
	requestRespawn.OnServerEvent:Connect(function(player)
		CheckpointService.respawnAtCheckpoint(player)
	end)
end

return CheckpointService
