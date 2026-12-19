--!strict
--[[
	NpcSliders (client) - NPC penguins that slide the course with you so a quiet server still
	feels busy. Fully client-side (no network cost): each client simulates its own pack.
	* Speed model mirrors the player's slope physics (gravity along the route, drag, cap) with
	  per-NPC skill, plus gentle rubber-banding toward the local player so they stay nearby.
	* Lateral wandering, avoidance of the local player, a hop over the kicker, finish + stop.
	* NPCs are clearly NPCs: they are not in the player list, use penguin names and a grey tag.
	Publishes progress to RaceRegistry for the race HUD.
]]

local SlideView = require(script.Parent:WaitForChild("SlideView"))
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local AR = ReplicatedStorage:WaitForChild("AvalancheRush")
local CourseRoute = require(AR.Shared.CourseRoute)
local CourseVariation = require(AR.Shared.CourseVariation)
local Config = require(AR.Config.SlidePhysicsConfig)
local RaceRegistry = require(AR.Client.RaceRegistry)
local template = AR:WaitForChild("Assets"):WaitForChild("NpcPenguin") :: Model
local Cosmetics = require(AR.Shared.Cosmetics)
local CosmeticBuilder = require(AR.Shared.CosmeticBuilder)

-- 2026-12-18: NPCs wear a few random EVERYDAY cosmetics for personality. Only cheap Snowflake shop
-- items (price <= 700): never prestige shop items, achievement rewards, Robux pack items or Mystery
-- Box finds, so rare things stay special.
local NPC_MAX_PRICE = 700
local npcPool: { [string]: { any } } = {}
for _, item in Cosmetics.list do
	if item.source == "shop" and (item.price or math.huge) <= NPC_MAX_PRICE and item.slot ~= "Title" then
		npcPool[item.slot] = npcPool[item.slot] or {}
		table.insert(npcPool[item.slot], item)
	end
end
-- how likely each slot is to be picked (hats and glasses read best on a sliding penguin)
local SLOT_WEIGHTS = { { "Hat", 5 }, { "Face", 3 }, { "Color", 3 }, { "Neck", 2 }, { "Back", 2 }, { "Trail", 1 } }
local DARK = Color3.fromRGB(17, 17, 17)

local function dressNpc(model: Model)
	local want = math.random(1, 3)
	local slots = table.clone(SLOT_WEIGHTS)
	for _ = 1, want do
		local total = 0
		for _, s in slots do
			total += s[2]
		end
		if total <= 0 then
			break
		end
		local r = math.random() * total
		local pickIndex = #slots
		for i, s in slots do
			r -= s[2]
			if r <= 0 then
				pickIndex = i
				break
			end
		end
		local slot = slots[pickIndex][1]
		table.remove(slots, pickIndex)
		local pool = npcPool[slot]
		if pool and #pool > 0 then
			local item = pool[math.random(#pool)]
			if slot == "Color" then
				for _, p in model:GetChildren() do
					if p:IsA("BasePart") and p.Name ~= "HumanoidRootPart" and p.Color == DARK and not p.Name:find("Eye") then
						p.Color = if p.Name:find("Arm") and item.color2 then item.color2 else item.color
					end
				end
			else
				local ok, acc = pcall(CosmeticBuilder.buildAccessory, model, item.id)
				if ok and acc then
					for _, d in acc:GetDescendants() do
						if d:IsA("BasePart") then
							d.CanCollide = false
							d.CanQuery = false
							d.CanTouch = false
							d.Massless = true
						end
					end
					acc.Parent = model
					if slot == "Neck" then
						local scarf = model:FindFirstChild("Scarf") :: BasePart?
						if scarf then
							scarf.Transparency = 1 -- the bought scarf / bow tie replaces the plain band
						end
					end
				end
			end
		end
	end
end

local player = Players.LocalPlayer
local NPC_COUNT = 5
local NAMES = { "Pebble", "Frosty", "Waddles", "Sleet", "Flurry", "Tux", "Biscuit", "Glacier", "Puffin", "Nugget", "Icicle", "Mochi" }
local COLORS = { Color3.fromRGB(255, 120, 200), Color3.fromRGB(60, 220, 255), Color3.fromRGB(255, 160, 60), Color3.fromRGB(150, 255, 90), Color3.fromRGB(190, 140, 255), Color3.fromRGB(255, 90, 90), Color3.fromRGB(255, 230, 90) }
local G = workspace.Gravity * Config.SlopeGravityScale
local RIDE = 1.25

local route = CourseRoute.load(workspace:GetAttribute("CourseId") or "TestCourse")
local STAND_HEIGHT = 2.35 -- root height above the snow when standing (feet are 2.3 below the root)
local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Exclude
rayParams.RespectCanCollide = true

-- distances along the route where kickers sit (segment kind "Jump": kicker 48 studs in)
local hops: { number } = {}
if route.hops then
	hops = table.clone(route.hops)
else
	local segStart: { [number]: number } = {}
	for _, node in route.nodes do
		if segStart[node.seg] == nil then
			segStart[node.seg] = node.dist
		end
	end
	for i, s in route.segments do
		if s.kind == "Jump" and segStart[i] then
			table.insert(hops, segStart[i] + 50)
		end
	end
end

type Npc = {
	model: Model, root: BasePart, entry: any, lShoulder: Motor6D?, rShoulder: Motor6D?,
	dist: number, lat: number, latVel: number, targetLat: number, retarget: number, speed: number,
	skill: number, offset: number, delay: number, hitCd: number, h: number, vy: number, nextHop: number, phase: number, finished: boolean, stopT: number,
	groundY: number?, groundAt: number?, celebT: number?,
}

local folder = Instance.new("Folder")
folder.Name = "NpcSliders"
folder.Parent = workspace
rayParams.FilterDescendantsInstances = { folder }
local npcs: { Npc } = {}
local runClock = 0
local active = false
local myDist, myLat, myHint = 0, 0, nil :: number?

local function makeNpc(i: number, name: string, color: Color3): Npc
	local model = template:Clone()
	model.Name = name
	local scarf = model:FindFirstChild("Scarf") :: BasePart?
	if scarf then
		scarf.Color = color
	end
	dressNpc(model)
	local tag = Instance.new("BillboardGui")
	tag.Size = UDim2.fromOffset(120, 22)
	tag.StudsOffsetWorldSpace = Vector3.new(0, 3.2, 0)
	tag.MaxDistance = 110
	tag.LightInfluence = 0
	local text = Instance.new("TextLabel")
	text.Size = UDim2.fromScale(1, 1)
	text.BackgroundTransparency = 1
	text.Font = Enum.Font.FredokaOne
	text.TextScaled = true
	text.TextColor3 = Color3.fromRGB(225, 232, 240)
	text.TextStrokeTransparency = 0.4
	text.Text = name
	text.Parent = tag
	local root = model.PrimaryPart :: BasePart
	tag.Adornee = root
	tag.Parent = model
	local torso = model:FindFirstChild("Torso")
	local entry = { name = name, color = color, dist = 0, finishClock = nil }
	return {
		model = model, root = root, entry = entry,
		lShoulder = torso and torso:FindFirstChild("Left Shoulder") :: Motor6D?,
		rShoulder = torso and torso:FindFirstChild("Right Shoulder") :: Motor6D?,
		dist = 0, lat = 0, latVel = 0, targetLat = 0, retarget = 0, speed = 0, skill = 1, offset = 0, delay = 0, hitCd = 0,
		h = 0, vy = 0, nextHop = 1, phase = math.random() * 6, finished = false, stopT = 0,
	}
end

local function shuffle<T>(t: { T }): { T }
	for i = #t, 2, -1 do
		local j = math.random(i)
		t[i], t[j] = t[j], t[i]
	end
	return t
end

local function clearPack()
	for _, npc in npcs do
		npc.model:Destroy()
	end
	table.clear(npcs)
	table.clear(RaceRegistry.npcs)
	RaceRegistry.myFinishClock = nil
end

local function spawnPack()
	clearPack()
	local names = shuffle(table.clone(NAMES))
	local colors = shuffle(table.clone(COLORS))
	-- official races: fewer NPCs the more real racers there are (they only fill the pack)
	local count = NPC_COUNT
	if player:GetAttribute("InRace") == true then
		count = math.clamp(6 - (workspace:GetAttribute("RaceRacers") or 1), 0, NPC_COUNT)
		if workspace:GetAttribute("RoundMode") == "TimeTrial" or workspace:GetAttribute("PS_Npcs") == false then
			count = 0 -- M11: Time Trial is a solo, non-contact run against the clock
		end
	end
	for i = 1, count do
		local npc = makeNpc(i, names[i], colors[(i - 1) % #colors + 1])
		npc.lat = (i - (NPC_COUNT + 1) / 2) * 5
		npc.targetLat = npc.lat
		npc.dist = -2 - math.random() * 6
		npc.delay = 0.1 + math.random() * 0.9
		npc.skill = 0.9 + math.random() * 0.16
		npc.offset = (math.random() * 2 - 1) * 35
		npc.speed = Config.StartSpeed * (0.85 + math.random() * 0.2)
		npc.model.Parent = folder
		table.insert(npcs, npc)
		table.insert(RaceRegistry.npcs, npc.entry)
	end
	runClock = 0
	active = true
end

local function stepNpc(npc: Npc, dt: number, now: number)
	if runClock < npc.delay then
		npc.speed = Config.StartSpeed * 0.3
	end
	local pos, forward, up, right, width = route:sample(math.max(npc.dist, 0))
	if npc.finished then
		-- brake hard past the line (about a second), then celebrate standing up
		npc.speed = math.max(0, npc.speed - math.max(Config.FinishDecel, npc.speed * 1.6) * dt)
		npc.stopT += dt
		if npc.stopT > 1.4 then
			npc.speed = 0
		end
	else
		-- slope physics like the player's controller
		local accel = G * -forward.Y - Config.Drag * npc.speed * npc.speed
		if npc.speed < Config.MinCourseSpeed then
			accel += Config.AutoPushAccel
		end
		-- rubber band toward the local player (keeps the pack around you): behind = extra push
		-- and a higher cap, ahead = lower cap. Each NPC aims at its own offset around you.
		local gap = npc.dist - (myDist + npc.offset)
		local band = math.clamp(-gap / 120, -0.45, 0.32)
		if npc.dist > route.finish * 0.85 then
			band = 0 -- final stretch is a real race
		end
		accel += math.max(band, 0) * 70
		local cap = Config.MaxSpeed * (npc.skill + band)
		npc.speed = math.min(npc.speed + accel * dt, cap)
		npc.speed = math.max(npc.speed, 8)
	end
	npc.dist += npc.speed * dt
	-- lateral wander inside the slide, steering away from the local player
	npc.retarget -= dt
	local half = width / 2 - 5
	if npc.retarget <= 0 then
		npc.retarget = 1.2 + math.random() * 2
		npc.targetLat = (math.random() * 2 - 1) * half * 0.7
	end
	if active and math.abs(npc.dist - myDist) < 6 and math.abs(npc.lat - myLat) < 4 then
		npc.targetLat = npc.lat + (if npc.lat >= myLat then 6 else -6)
	end
	-- steer around solids on the slide (lane dividers, trees, snowbanks) listed in the course data
	for _, isl in route.islands do
		if npc.dist > isl.from - 30 and npc.dist < isl.to then
			local clear = isl.half + 4
			local side = if npc.lat >= isl.lat then 1 else -1
			if math.abs(npc.targetLat - isl.lat) < clear or math.sign(npc.targetLat - isl.lat) ~= side then
				npc.targetLat = isl.lat + side * (clear + 1)
			end
			if npc.dist > isl.from - 4 and math.abs(npc.lat - isl.lat) < clear then
				npc.lat = isl.lat + side * clear
			end
		end
	end
	-- M7: stay out of side lanes this round has gated shut (main lane side of the divider)
	for _, b in route.branches or {} do
		if npc.dist > b.from - 50 and npc.dist < b.to and CourseVariation.branchClosed(b.leg) then
			local sg = if b.lat >= 0 then 1 else -1
			if npc.targetLat * sg > math.abs(b.lat) - 8 then
				npc.targetLat = sg * (math.abs(b.lat) - 10)
			end
		end
	end
	npc.targetLat = math.clamp(npc.targetLat, -half, half)
	local desired = math.clamp((npc.targetLat - npc.lat) * 1.6, -14, 14)
	npc.latVel += (desired - npc.latVel) * math.min(1, dt * 4)
	npc.lat = math.clamp(npc.lat + npc.latVel * dt, -half, half)
	-- hop over kickers
	local hopAt = hops[npc.nextHop]
	if hopAt and npc.dist >= hopAt then
		npc.nextHop += 1
		npc.vy = 30 + math.random() * 8
	end
	if npc.h > 0 or npc.vy > 0 then
		npc.vy -= workspace.Gravity * dt
		npc.h += npc.vy * dt
		if npc.h <= 0 then
			npc.h, npc.vy = 0, 0
		end
	end
	if not npc.finished and npc.dist >= route.finish then
		npc.finished = true
		npc.stopT = 0
		npc.h, npc.vy = 0, 0
		npc.entry.finishClock = now
	end
	npc.entry.dist = npc.dist
	-- pose: belly down, head forward (stand up once stopped after the finish)
	local heading = (forward + right * (npc.latVel / math.max(npc.speed, 10)) * 0.8).Unit
	local base = pos + right * npc.lat + up * (RIDE + npc.h)
	-- obstacles (ObstacleClient publishes live hazard volumes): look ahead + dodge, or get bonked
	local hazards = (RaceRegistry :: any).hazards
	local overlaps = (RaceRegistry :: any).hazardOverlaps
	if hazards and overlaps and not npc.finished then
		npc.hitCd -= dt
		local probe = base + forward * (8 + npc.speed * 0.25)
		for _, h in hazards do
			if h.active or h.ball then
				if npc.hitCd <= 0 and h.active and overlaps(h, base, 1.2) then
					npc.hitCd = 1.2
					npc.speed *= 0.55
					npc.vy = 16
					local away = (base - h.cf.Position):Dot(right)
					npc.latVel = (if away >= 0 then 1 else -1) * 16
				elseif math.random() < npc.skill - 0.55 and overlaps(h, probe, 3) then
					-- skilled NPCs usually see it coming
					local side = (probe - h.cf.Position):Dot(right)
					npc.targetLat = npc.lat + (if side >= 0 then 9 else -9)
					npc.retarget = 0.8
				end
			end
		end
	end
	local cf
	local celebrating = npc.finished and npc.speed < 3
	if celebrating then
		-- stand on the actual snow (raycast, so they never hover past the end of the route)
		local at = pos + right * npc.lat
		if not npc.groundY or npc.groundAt ~= math.floor(npc.dist) then
			npc.groundAt = math.floor(npc.dist)
			local hit = workspace:Raycast(at + Vector3.new(0, 12, 0), Vector3.new(0, -40, 0), rayParams)
			npc.groundY = if hit then hit.Position.Y else at.Y
		end
		npc.celebT = (npc.celebT or 0) + dt
		-- happy hops in place: a 0.75 s hop arc, ~2.2 studs high, small pause between hops
		local cyc = (npc.celebT + npc.phase) % 0.95
		local hop = if cyc < 0.75 then math.sin(math.pi * cyc / 0.75) * 2.2 else 0
		local flat = Vector3.new(forward.X, 0, forward.Z).Unit
		local standAt = Vector3.new(at.X, npc.groundY + STAND_HEIGHT + hop, at.Z)
		cf = CFrame.lookAt(standAt, standAt - flat) -- turn back to face the slope (and the racers still coming)
	else
		local sideways = heading:Cross(up).Unit
		local roll = math.sin(now * 3 + npc.phase) * 0.06 - npc.latVel * 0.012
		cf = CFrame.fromMatrix(base, sideways, heading) * CFrame.Angles(0, roll, 0)
	end
	npc.root.CFrame = cf
	-- flippers: tucked + flapping a little while sliding; big wing flaps when celebrating
	local flapL, flapR
	if celebrating then
		local f = math.rad(120) + math.sin(now * 22 + npc.phase) * math.rad(45)
		flapL, flapR = -f, f
	else
		local flap = math.sin(now * 9 + npc.phase) * 0.25
		flapL, flapR = -0.5 + flap, 0.5 - flap
	end
	if npc.lShoulder then
		npc.lShoulder.Transform = CFrame.Angles(0, 0, flapL)
	end
	if npc.rShoulder then
		npc.rShoulder.Transform = CFrame.Angles(0, 0, flapR)
	end
end

local lastState = ""
RunService.RenderStepped:Connect(function(dt)
	dt = math.min(dt, 0.1)
	local character = player.Character
	local state = SlideView.state(character)
	if state ~= lastState then
		if state == "StartingSlide" then
			spawnPack()
			myHint = nil
		elseif state == "LobbyIdle" and lastState ~= "Waddling" and lastState ~= "" then
			-- back in the lobby (restart): the old pack is done
			active = false
			clearPack()
		end
		lastState = state :: string
	end
	if #npcs == 0 then
		return
	end
	runClock += dt
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if root then
		local d, lat, idx = route:project(root.Position, myHint)
		if myHint and math.abs(idx - myHint) >= 10 then
			d, lat, idx = route:project(root.Position)
		end
		myHint = idx
		myDist, myLat = d, lat
		RaceRegistry.myDist = d
		if d >= route.finish and not RaceRegistry.myFinishClock then
			RaceRegistry.myFinishClock = os.clock()
		end
	end
	local now = os.clock()
	for _, npc in npcs do
		stepNpc(npc, dt, now)
	end
end)
