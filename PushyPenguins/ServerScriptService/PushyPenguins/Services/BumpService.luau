--!strict
--[[
	BumpService (server) - controlled flipper bumps.
	Allowed ONLY: inside a BumpZone (village Bumper Rink) or for racers in a Pushy Race.
	Never on the mountain. Server validates everything:
	  * both players in an allowed context, attacker cooldown, target post-bump protection
	  * range + roughly in front of the attacker (server positions)
	  * no bumping near a checkpoint (safe pads), anti-spam on the same target
	The bump itself is delivered to the TARGET's client (movement is client-authoritative) as a
	Stun knockback through BumpEvent, so it feels identical to obstacle knockback.
--]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local RaceConfig = require(ReplicatedStorage.PushyPenguins.Config.RaceConfig)
local RaceService = require(ServerScriptService.PushyPenguins.Services.RaceService)
local B = RaceConfig.Bump

local remotes = ReplicatedStorage.PushyPenguins.Remotes
local bumpEvent = remotes:FindFirstChild("BumpEvent") :: RemoteEvent

local BumpService = {}
local lastBump: { [Player]: number } = {}
local protectedUntil: { [Player]: number } = {}
local history: { [Player]: { { target: Player, t: number } } } = {}
local bumpListeners: { (Player, Player) -> () } = {}

function BumpService.onBump(fn: (Player, Player) -> ())
	table.insert(bumpListeners, fn)
end

local function rootOf(p: Player): BasePart?
	return p.Character and p.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
end

local function inBumpZone(pos: Vector3): boolean
	for _, zone in CollectionService:GetTagged("BumpZone") do
		if zone:IsA("BasePart") then
			local rel = zone.CFrame:PointToObjectSpace(pos)
			-- 2026-12-18: was rel.Y > -3. The zone's centre is 7 studs above the rink floor, so a
			-- penguin standing on the rink (root ~3.5 below centre) never counted as inside: no bumps.
			if math.abs(rel.X) < zone.Size.X / 2 and math.abs(rel.Z) < zone.Size.Z / 2 and rel.Y > -zone.Size.Y / 2 - 2 and rel.Y < zone.Size.Y / 2 + 4 then
				return true
			end
		end
	end
	return false
end

local function pushyRacer(p: Player): boolean
	return RaceService.getState() == "Racing" and RaceService.isRacing(p) and RaceService.currentMode() == "Pushy"
end

local function nearCheckpoint(pos: Vector3): boolean
	for _, cp in CollectionService:GetTagged("Checkpoint") do
		if (cp :: BasePart).Position.Y > 1000 and ((cp :: BasePart).Position - pos).Magnitude < B.SAFE_RADIUS_FROM_CHECKPOINT then
			return true
		end
	end
	return false
end

-- Can these two players bump each other right now? (context only)
function BumpService.allowed(a: Player, b: Player): boolean
	local ra, rb = rootOf(a), rootOf(b)
	if not ra or not rb then return false end
	if inBumpZone(ra.Position) and inBumpZone(rb.Position) then return true end
	if pushyRacer(a) and pushyRacer(b) and not nearCheckpoint(rb.Position) then return true end
	return false
end

local function tryBump(attacker: Player)
	local now = os.clock()
	if now - (lastBump[attacker] or 0) < B.COOLDOWN then return end
	local ra = rootOf(attacker)
	if not ra then return end
	local facing = Vector3.new(ra.CFrame.LookVector.X, 0, ra.CFrame.LookVector.Z).Unit
	local best: Player? = nil
	local bestScore = math.huge
	for _, other in Players:GetPlayers() do
		if other ~= attacker then
			local rb = rootOf(other)
			if rb then
				local offset = rb.Position - ra.Position
				local flat = Vector3.new(offset.X, 0, offset.Z)
				local dist = flat.Magnitude
				if dist < B.RANGE and math.abs(offset.Y) < 5 and (dist < 2 or flat.Unit:Dot(facing) > 0.2) and dist < bestScore then
					best, bestScore = other, dist
				end
			end
		end
	end
	local target = best
	if not target then return end
	if not BumpService.allowed(attacker, target) then return end
	if now < (protectedUntil[target] or 0) then return end
	-- anti-griefing: max N bumps on the same target per window
	local h = history[attacker] or {}
	history[attacker] = h
	local recent = 0
	for i = #h, 1, -1 do
		if now - h[i].t > B.SAME_TARGET_WINDOW then table.remove(h, i)
		elseif h[i].target == target then recent += 1 end
	end
	if recent >= B.SAME_TARGET_LIMIT then return end
	table.insert(h, { target = target, t = now })

	lastBump[attacker] = now
	protectedUntil[target] = now + B.PROTECTION
	local rb = rootOf(target) :: BasePart
	local dir = Vector3.new(rb.Position.X - ra.Position.X, 0, rb.Position.Z - ra.Position.Z)
	if dir.Magnitude < 0.1 then dir = facing end
	dir = dir.Unit
	bumpEvent:FireClient(target, "Bumped", dir, B.KNOCKBACK, B.HEIGHT, attacker.UserId)
	bumpEvent:FireClient(attacker, "Hit", target.UserId)
	for _, fn in bumpListeners do task.spawn(fn, attacker, target) end
end

function BumpService.start()
	(remotes:FindFirstChild("BumpRequest") :: RemoteEvent).OnServerEvent:Connect(tryBump)
	Players.PlayerRemoving:Connect(function(p)
		lastBump[p] = nil
		protectedUntil[p] = nil
		history[p] = nil
	end)
	-- 2026-12-18: bumper-car contact. In the Bumper Rink, penguins that run into each other
	-- bounce apart (both of them), no button needed. Short protection so one hit = one bounce.
	local CONTACT = 3.6
	local contactUntil: { [Player]: number } = {}
	task.spawn(function()
		while true do
			task.wait(0.1)
			local now = os.clock()
			local inRink: { { p: Player, r: BasePart } } = {}
			for _, p in Players:GetPlayers() do
				local r = rootOf(p)
				if r and inBumpZone(r.Position) then
					table.insert(inRink, { p = p, r = r })
				end
			end
			for i = 1, #inRink do
				for j = i + 1, #inRink do
					local a, b = inRink[i], inRink[j]
					if now >= (contactUntil[a.p] or 0) and now >= (contactUntil[b.p] or 0) then
						local off = b.r.Position - a.r.Position
						local flat = Vector3.new(off.X, 0, off.Z)
						if flat.Magnitude < CONTACT and math.abs(off.Y) < 4 then
							local dir = if flat.Magnitude > 0.1 then flat.Unit else Vector3.xAxis
							-- the faster penguin hits harder; both always get a bounce
							local va = Vector3.new(a.r.AssemblyLinearVelocity.X, 0, a.r.AssemblyLinearVelocity.Z)
							local vb = Vector3.new(b.r.AssemblyLinearVelocity.X, 0, b.r.AssemblyLinearVelocity.Z)
							local closing = math.max(0, (va - vb):Dot(dir))
							local force = math.clamp(18 + closing * 0.8, 18, B.KNOCKBACK + 10)
							contactUntil[a.p] = now + 0.9
							contactUntil[b.p] = now + 0.9
							bumpEvent:FireClient(b.p, "Bumped", dir, force, B.HEIGHT * 0.7, a.p.UserId)
							bumpEvent:FireClient(a.p, "Bumped", -dir, force * 0.8, B.HEIGHT * 0.6, b.p.UserId)
						end
					end
				end
			end
		end
	end)
	Players.PlayerRemoving:Connect(function(p)
		contactUntil[p] = nil
	end)
	-- tell clients when they may show the Bump button (attribute replicated on the player)
	task.spawn(function()
		while true do
			task.wait(0.5)
			for _, p in Players:GetPlayers() do
				local r = rootOf(p)
				local can = r ~= nil and (inBumpZone(r.Position) or pushyRacer(p))
				if p:GetAttribute("CanBump") ~= can then p:SetAttribute("CanBump", can) end
			end
		end
	end)
end

return BumpService
