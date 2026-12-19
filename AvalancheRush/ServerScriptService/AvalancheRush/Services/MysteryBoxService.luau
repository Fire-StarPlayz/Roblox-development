--!strict
--[[
	MysteryBoxService (server) - 2026-12-18. Mystery boxes on the course (Workspace.World.<course>.
	MysteryBoxes, tag "MysteryBox"): slide through one during a run to pop it (it comes back after
	RESPAWN seconds) and, if your item slot is empty, get a random power-up. The roll is position
	based (like kart racers): penguins at the back get more speed, the leader gets more defence.
	No paid effect, no paid randomness: boxes are free and only found by playing.

	Items (used with SlideItem = Q / L1 / ITEM touch button; the effect runs in Simulation.Sliding):
	  fish     Turbo Fish     - one dash
	  fish3    Triple Fish    - three smaller dashes
	  bubble   Bubble Shield  - 6 s: obstacles, snow piles and bonks bounce off
	  snowman  Snowman Drop   - leaves a snowman behind you (slows whoever slides into it)
	  snowball Snowball Toss  - lobs a big snowball that lands a little ahead of the penguin in front
	Grant: Player attrs ItemGive = "kind:uses", ItemGiveAt = time(). Use: root attrs UseTok / UseK.
	Hazards are SnowPile zones (Slow 0.3) the sim already understands; they melt after HAZARD_LIFE s.

	Mystery finds: each pop has a small chance (FIND_CHANCE, with a pity guarantee every PITY pops)
	to award a Mystery-only cosmetic (Cosmetics source = "mystery") the player doesn't own yet.
	Ownership goes into the shared profile (owned[id] = true, never removed); everyone in the server
	sees a "found" banner (Remotes.MysteryEvent).
	Private servers: PS_Items = "Off" turns power-ups off (boxes still pop for finds); that is not a
	standard setting, so those rounds don't count for records.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local AR = ReplicatedStorage.AvalancheRush
local Cosmetics = require(AR.Shared.Cosmetics)
local ItemRoll = require(AR.Shared.ItemRoll)
local Profile = require(script.Parent.ProfileService)
local PrivateServer = require(script.Parent.PrivateServerService)

local MysteryBoxService = {}

local RESPAWN = 4
local PICK_RADIUS = 6.5
local HAZARD_LIFE = 14
local FIND_CHANCE = 1 / 40
local PITY = 60

local USES = { fish = 1, fish3 = 3, bubble = 1, snowman = 1, snowball = 1 }
-- weights at the front (p = 0) and at the back (p = 1) of the race, blended by position
local WEIGHTS = {
	{ kind = "fish", front = 25, back = 25 },
	{ kind = "fish3", front = 3, back = 30 },
	{ kind = "bubble", front = 25, back = 12 },
	{ kind = "snowman", front = 30, back = 8 },
	{ kind = "snowball", front = 17, back = 25 },
}

local rng = Random.new()
local popsSinceFind: { [Player]: number } = {}
local rollingUntil: { [Player]: number } = {} -- a roll is playing: no second item until it lands
local hazards = Instance.new("Folder")
hazards.Name = "PowerUpHazards"

local function itemsOn(): boolean
	local ok, s = pcall(PrivateServer.settings)
	return not (ok and s and s.items == "Off")
end

local function roll(player: Player): string
	local place = player:GetAttribute("Placement")
	local count = player:GetAttribute("Racers")
	local p = 0.5
	if type(place) == "number" and type(count) == "number" and count > 1 then
		p = math.clamp((place - 1) / (count - 1), 0, 1)
	end
	local total = 0
	for _, w in WEIGHTS do
		total += w.front + (w.back - w.front) * p
	end
	local r = rng:NextNumber() * total
	for _, w in WEIGHTS do
		r -= w.front + (w.back - w.front) * p
		if r <= 0 then
			return w.kind
		end
	end
	return "fish"
end

local function tryFind(player: Player)
	popsSinceFind[player] = (popsSinceFind[player] or 0) + 1
	if rng:NextNumber() > FIND_CHANCE and popsSinceFind[player] < PITY then
		return
	end
	local data = Profile.get(player)
	if not data then
		return
	end
	local pool = {}
	for _, item in Cosmetics.list do
		if item.source == "mystery" and not data.owned[item.id] then
			table.insert(pool, item)
		end
	end
	if #pool == 0 then
		return
	end
	local item = pool[rng:NextInteger(1, #pool)]
	popsSinceFind[player] = 0
	Profile.update(player, function(d)
		d.owned[item.id] = true
	end)
	;(AR.Remotes.MysteryEvent :: RemoteEvent):FireAllClients("Found", player, item.id)
end

local function groundBelow(pos: Vector3): Vector3
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { Workspace:FindFirstChild("World") :: Instance }
	local hit = Workspace:Raycast(pos + Vector3.new(0, 12, 0), Vector3.new(0, -60, 0), params)
	return if hit then hit.Position else pos
end

local function part(parent: Instance, shape: Enum.PartType, size: Vector3, cf: CFrame, color: Color3, mat: Enum.Material?): Part
	local p = Instance.new("Part")
	p.Shape = shape
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = mat or Enum.Material.Snow
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Parent = parent
	return p
end

-- a SnowPile zone + a snowman (or a slush heap) on top of it
local function spawnHazard(ground: Vector3, facing: Vector3, kind: string, owner: Player?)
	local m = Instance.new("Model")
	m.Name = if kind == "snowman" then "SnowmanHazard" else "SnowballHazard"
	local look = Vector3.new(facing.X, 0, facing.Z)
	look = if look.Magnitude > 0.1 then look.Unit else Vector3.new(0, 0, -1)
	local base = CFrame.lookAt(ground, ground - look)
	local zone = part(m, Enum.PartType.Block, Vector3.new(8, 6, 8), base * CFrame.new(0, 3, 0), Color3.new(1, 1, 1), Enum.Material.SmoothPlastic)
	zone.Name = "Zone"
	zone.Transparency = 1
	zone:SetAttribute("Slow", 0.3)
	local white = Color3.fromRGB(245, 250, 255)
	if kind == "snowman" then
		part(m, Enum.PartType.Ball, Vector3.new(4.2, 4.2, 4.2), base * CFrame.new(0, 1.9, 0), white)
		part(m, Enum.PartType.Ball, Vector3.new(3, 3, 3), base * CFrame.new(0, 4.9, 0), white)
		part(m, Enum.PartType.Ball, Vector3.new(2.1, 2.1, 2.1), base * CFrame.new(0, 7.1, 0), white)
		local nose = part(m, Enum.PartType.Block, Vector3.new(0.35, 0.35, 1.1), base * CFrame.new(0, 7.1, -1.3), Color3.fromRGB(255, 140, 40), Enum.Material.SmoothPlastic)
		nose.Name = "Carrot"
		for _, x in { -0.45, 0.45 } do
			part(m, Enum.PartType.Ball, Vector3.new(0.35, 0.35, 0.35), base * CFrame.new(x, 7.45, -0.95), Color3.fromRGB(30, 30, 35), Enum.Material.SmoothPlastic)
		end
		local hat = part(m, Enum.PartType.Cylinder, Vector3.new(1.3, 1.6, 1.6), base * CFrame.new(0, 8.4, 0) * CFrame.Angles(0, 0, math.pi / 2), Color3.fromRGB(30, 30, 40), Enum.Material.SmoothPlastic)
		hat.Name = "Hat"
	else
		part(m, Enum.PartType.Ball, Vector3.new(7, 3, 7), base * CFrame.new(0, 0.9, 0), Color3.fromRGB(220, 235, 255))
		part(m, Enum.PartType.Ball, Vector3.new(3, 2.4, 3), base * CFrame.new(1.2, 2, 0.6), white)
		part(m, Enum.PartType.Ball, Vector3.new(2.4, 2, 2.4), base * CFrame.new(-1.4, 1.8, -0.8), white)
	end
	m.PrimaryPart = zone
	if owner then
		m:SetAttribute("Owner", owner.UserId)
	end
	m.Parent = hazards
	CollectionService:AddTag(zone, "SnowPile")
	m:SetAttribute("MeltAt", Workspace:GetServerTimeNow() + HAZARD_LIFE)
	task.delay(HAZARD_LIFE, function()
		if m.Parent then
			m:Destroy()
		end
	end)
end

local function headingOf(root: BasePart): Vector3
	local v = root.AssemblyLinearVelocity
	local flat = Vector3.new(v.X, 0, v.Z)
	if flat.Magnitude > 2 then
		return flat.Unit
	end
	local h = root:GetAttribute("a2")
	return if typeof(h) == "Vector3" and h.Magnitude > 0.1 then h.Unit else Vector3.new(0, 0, -1)
end

local function onUse(player: Player, root: BasePart)
	local kind = root:GetAttribute("UseK")
	if kind == "snowman" then
		local h = headingOf(root)
		spawnHazard(groundBelow(root.Position - h * 9), h, "snowman", player)
	elseif kind == "snowball" then
		-- target: the penguin one place ahead (or straight down the hill if you're leading)
		local place = player:GetAttribute("Placement")
		local targetPos: Vector3? = nil
		local targetDir = headingOf(root)
		if type(place) == "number" and place > 1 then
			for _, other in Players:GetPlayers() do
				local r = other.Character and other.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
				if other ~= player and other:GetAttribute("Placement") == place - 1 and r and r:GetAttribute("Run") == true then
					targetDir = headingOf(r)
					targetPos = r.Position + targetDir * math.clamp(r.AssemblyLinearVelocity.Magnitude * 0.9, 25, 70)
				end
			end
		end
		local from = root.Position + Vector3.new(0, 3, 0)
		local to = groundBelow(targetPos or (root.Position + targetDir * 110))
		local ball = part(hazards, Enum.PartType.Ball, Vector3.new(4, 4, 4), CFrame.new(from), Color3.fromRGB(245, 250, 255))
		ball.Name = "TossedSnowball"
		local flight = 0.9
		local t0 = os.clock()
		local conn: RBXScriptConnection
		conn = RunService.Heartbeat:Connect(function()
			local k = math.min((os.clock() - t0) / flight, 1)
			local p = from:Lerp(to + Vector3.new(0, 2, 0), k) + Vector3.new(0, math.sin(k * math.pi) * 28, 0)
			ball.CFrame = CFrame.new(p) * CFrame.Angles(k * 9, k * 4, 0)
			if k >= 1 then
				conn:Disconnect()
				ball:Destroy()
				spawnHazard(to, targetDir, "snowball", player)
			end
		end)
	end
end

local function watchCharacter(player: Player, character: Model)
	local root = character:WaitForChild("HumanoidRootPart", 10) :: BasePart?
	if not root then
		return
	end
	local last = root:GetAttribute("UseTok")
	root:GetAttributeChangedSignal("UseTok"):Connect(function()
		local tok = root:GetAttribute("UseTok")
		if type(tok) == "number" and (type(last) ~= "number" or tok > last) then
			last = tok
			onUse(player, root)
		end
	end)
end

local function step()
	local now = Workspace:GetServerTimeNow()
	local boxes = CollectionService:GetTagged("MysteryBox")
	for _, player in Players:GetPlayers() do
		local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
		if not root or root:GetAttribute("Run") ~= true then
			continue
		end
		local pos = root.Position
		for _, box in boxes do
			if not box:IsA("Model") or not box.PrimaryPart then
				continue
			end
			local hidden = box:GetAttribute("HiddenUntil")
			if type(hidden) == "number" and now < hidden then
				continue
			end
			if (box.PrimaryPart.Position - pos).Magnitude < PICK_RADIUS then
				box:SetAttribute("HiddenUntil", now + RESPAWN)
				box:SetAttribute("PoppedBy", player.UserId)
				local holding = root:GetAttribute("Item")
				if itemsOn() and (holding == nil or holding == "") and time() >= (rollingUntil[player] or 0) then
					-- chosen once, here; usable when the HUD roll lands (ItemGiveAt is in the near future)
					local kind = roll(player)
					local landAt = time() + ItemRoll.DURATION
					rollingUntil[player] = landAt + 0.2
					player:SetAttribute("ItemGive", kind .. ":" .. USES[kind])
					player:SetAttribute("ItemGiveAt", landAt)
				end
				tryFind(player)
				break
			end
		end
	end
end

function MysteryBoxService.start()
	hazards.Parent = Workspace
	local acc = 0
	RunService.Heartbeat:Connect(function(dt)
		acc += dt
		if acc >= 0.05 then
			acc = 0
			step()
		end
	end)
	local function onPlayer(player: Player)
		player.CharacterAdded:Connect(function(character)
			watchCharacter(player, character)
		end)
		if player.Character then
			task.spawn(watchCharacter, player, player.Character)
		end
	end
	Players.PlayerAdded:Connect(onPlayer)
	for _, p in Players:GetPlayers() do
		onPlayer(p)
	end
	Players.PlayerRemoving:Connect(function(p)
		popsSinceFind[p] = nil
		rollingUntil[p] = nil
	end)
end

return MysteryBoxService
