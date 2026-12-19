--!strict
--[[
	Simulation group "Sliding" (Server Authority) - the Avalanche Rush belly-slide controller.
	Ported from the client-authoritative PenguinSlideController (now disabled, kept for reference).

	Runs on the server AND predicted on the owning client, every 60 Hz step, inside BindToSimulation.
	Rules followed: every changing value is an attribute on the HumanoidRootPart (prefix "Sl"),
	loaded at the start of the step into `st` and written back at the end; time() is the clock;
	input only via InputActions under the Player; no remotes / Destroy / cosmetics here.
	Cosmetics and HUD read the attributes (Client.SlideBridge copies them to the old names).

	Slide mode = Humanoid in the Physics state (PlatformStand has no Simulation Access); orientation
	is written straight to the root CFrame (smoothed). Velocity is read-modify-write as before.
	Obstacle hits are tested here against ObstacleTypes poses at time().
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local AR = ReplicatedStorage:WaitForChild("AvalancheRush")
local Config = require(AR.Config.SlidePhysicsConfig)
local SurfaceDefinitions = require(AR.Config.SurfaceDefinitions)
local SlideStates = require(AR.Shared.SlideStates)
local SlideMath = require(AR.Shared.SlideMath)
local CourseRoute = require(AR.Shared.CourseRoute)
local ObstacleTypes = require(AR.Shared.ObstacleTypes)
local CourseVariation = require(AR.Shared.CourseVariation)
local GameModes = require(AR.Shared.GameModes)
local S = SlideStates.States

-- M11: round-mode rules for this penguin (Rush rules unless its player is in the race)
local function modeOf(c: any): any
	local ch = c.root and c.root.Parent
	return GameModes.forPlayer(if ch then Players:GetPlayerFromCharacter(ch) else nil)
end

local rad = math.rad
local NEVER = -1e6
local ZONE_TAGS = { "SlideStartZone", "FinishZone", "RecoveryPoint", "BoostPad", "SnowPile", "OutOfBounds" }
local ROOT_RADIUS = 1.3

-- Snow Charge meter (2026-12-18): fills while racing, fire it when full for a Snow Rocket boost.
-- Same rules for every penguin (no paid effect). Charge lives on the root as "Charge" (0..1).
local CHARGE_SLIDE = 0.04 -- per second sliding on the snow
local CHARGE_AIR = 0.22 -- per second in the air (jumps and kickers fill it faster)
local CHARGE_PAD = 0.15 -- per boost pad
local CHARGE_LANDING = 0.08 -- per nice landing
local ROCKET_SPEED = 26
local ROCKET_TIME = 1.8

-- Tricks (2026-12-18): press jump again in the air for a trick (spin / flip / cheer). Land it and you
-- get a speed burst + a little Snow Charge; land mid-trick and you wobble. Up to 3 tricks per jump.
local TRICK_TIME = 0.42 -- a flat jump is ~0.55 s in the air: one quick trick fits, ramps fit 2-3
local TRICK_MIN_AIR = 0.1 -- must really be off a ramp / jump (tiny bumps don't count)
local TRICK_GAP = 0.12 -- after a trick finishes, this long before the next can start (no spamming)
-- random trick kinds (client animates them): 1 spin, 2 backflip, 3 barrel roll, 4 flipper wave, 5 star jump
local TRICK_KINDS = 5
-- a press only starts a trick if there's enough air left to land it (short hops: the press does nothing)
local TRICK_LAND = 0.4 -- a trick counts as landed once this much of it is done (the spin whips round on touchdown)
local TRICK_NEED_AIR = TRICK_TIME * TRICK_LAND
local function airLeft(c: any): number
	local pos = c.root.Position
	local hit = Workspace:Raycast(pos, Vector3.new(0, -80, 0), c.rayParams)
	local h = if hit then math.max(0, pos.Y - hit.Position.Y - Config.RideHeight) else 80
	local vy = c.root.AssemblyLinearVelocity.Y
	local g = Workspace.Gravity
	return (vy + math.sqrt(math.max(0, vy * vy + 2 * g * h))) / g
end
local TRICK_NAMES = { "Spin", "Backflip", "Barrel roll", "Flipper wave", "Star jump" }
-- deterministic "random" pick from sim state (client prediction and server agree), never the same twice in a row
local function pickTrick(st, now: number): number
	local seed = (st.SlTrickTotal * 7919 + st.SlTrickN * 104729 + math.floor(st.SlAirStart * 60) * 31 + math.floor(now * 60)) % 1000003
	seed = (seed * 1103515245 + 12345) % 2147483648 -- scramble (LCG step) so picks don't fall into a pattern
	local k = (seed // 65536) % (TRICK_KINDS - 1) + 1 -- 1..4, then skip over the previous kind
	local prev = st.SlTrickPrev
	if prev >= 1 and k >= prev then
		k += 1
	end
	return k
end
local TRICK_SPEED = 12 -- + 5 for each extra trick in the same jump
local TRICK_BOOST = 0.9
local CHARGE_TRICK = 0.08

-- Mystery box power-ups (2026-12-18). The server (MysteryBoxService) hands one out through Player
-- attributes ItemGive ("kind:uses") + ItemGiveAt (sim time); the penguin keeps it on its root and
-- uses it with SlideItem (Q / L1 / ITEM). Speed items never stack with a Snow Rocket (and vice
-- versa): a fired boost must end first (SlFireUntil). Drop / throw items are spawned by the server
-- when it sees UseTok change (UseK = kind).
local ITEM_DASH = { fish = { speed = 22, time = 1.3 }, fish3 = { speed = 16, time = 1.0 } }
local SHIELD_TIME = 6

local group = {}
group.Actions = {} -- actions come from the cloned input templates (see the entry module)

local route: any = nil
-- obstacle cache: constants only (params never change during play)
local obstacles: { [Instance]: { def: any, params: { [string]: any }, base: CFrame, size: Vector3, ball: boolean } } = {}

----------------------------------------------------------------------
-- state load / save (attributes on the root)
----------------------------------------------------------------------
local DEFAULTS: { [string]: any } = {
	SlState = S.LobbyIdle, SlStateT = 0, SlHeading = Vector3.new(0, 0, -1), SlSteer = 0, SlNormal = Vector3.yAxis,
	SlGrounded = false, SlLastGround = NEVER, SlLastSpeed = 0, SlPrevVel = Vector3.zero, SlAirStart = 0,
	SlLandFb = NEVER, SlProgPos = Vector3.zero, SlProgT = 0, SlNudgeT = NEVER, SlJumpHeld = false, SlJumpAt = NEVER,
	SlLastJump = NEVER, SlProtect = 0, SlBoost = 0, SlRecOrder = -1, SlRecPos = Vector3.zero, SlRecLook = Vector3.new(0, 0, -1),
	SlRun = false, SlRunStart = 0, SlLastRun = -1, SlRestartHeld = false, SlFeedback = "", SlEmoteUntil = NEVER,
	SlHint = 0, SlBraking = false, SlCharge = 0, SlBoostHeld = false,
	SlTrick = 0, SlTrickT = NEVER, SlTrickN = 0, SlTrickTotal = 0, SlTrickPrev = 0, SlTrickQ = 0,
	SlItem = "", SlItemN = 0, SlItemAt = 0, SlItemHeld = false, SlUseTok = 0, SlUseK = "", SlFireUntil = 0, SlShield = 0,
	-- M5 race tokens: last race start / last server reset this penguin has acted on
	SlRaceTok = 0, SlResetTok = 0,
}
for _, tag in ZONE_TAGS do
	DEFAULTS["SlZ" .. tag] = 0
end

-- Attribute names on the root are SHORT: an instance's attributes must total <= 1024 bytes.
-- Names read by other scripts (SlideBridge, server bridge) are readable; the rest are codes.
local SHORT: { [string]: string } = {
	SlState = "State", SlSteer = "Steer", SlBraking = "Brake", SlEmoteUntil = "Emote", SlFeedback = "Fb",
	SlRun = "Run", SlRunStart = "RunT0", SlLastRun = "LastRun",
	SlStateT = "a1", SlHeading = "a2", SlNormal = "a3", SlGrounded = "a4", SlLastGround = "a5", SlLastSpeed = "a6",
	SlPrevVel = "a7", SlAirStart = "a8", SlLandFb = "a9", SlProgPos = "b1", SlProgT = "b2", SlNudgeT = "b3",
	SlJumpHeld = "b4", SlJumpAt = "b5", SlLastJump = "b6", SlProtect = "b7", SlBoost = "b8", SlRecOrder = "b9",
	SlRecPos = "c1", SlRecLook = "c2", SlRestartHeld = "c3", SlHint = "c4", SlRaceTok = "d1", SlResetTok = "d2",
	SlCharge = "Charge", SlBoostHeld = "e1",
	SlTrick = "Trick", SlTrickT = "TrickT", SlTrickN = "f1", SlTrickTotal = "TrickN", SlTrickPrev = "f5", SlTrickQ = "f6",
	SlItem = "Item", SlItemN = "ItemN", SlItemAt = "f2", SlItemHeld = "f3", SlUseTok = "UseTok", SlUseK = "UseK",
	SlFireUntil = "f4", SlShield = "Shield",
	SlZSlideStartZone = "z1", SlZFinishZone = "z2", SlZRecoveryPoint = "z3", SlZBoostPad = "z4", SlZSnowPile = "z5", SlZOutOfBounds = "z6",
}
for k in DEFAULTS do
	assert(SHORT[k], "Sliding: no short attribute name for " .. k)
end

local function load(root: BasePart): { [string]: any }
	local st = {}
	for k, d in DEFAULTS do
		local v = root:GetAttribute(SHORT[k])
		if v == nil or typeof(v) ~= typeof(d) then
			v = d
		end
		st[k] = v
	end
	return st
end

local function save(root: BasePart, st: { [string]: any })
	for k in DEFAULTS do
		local name = SHORT[k]
		if root:GetAttribute(name) ~= st[k] then
			root:SetAttribute(name, st[k])
		end
	end
end

----------------------------------------------------------------------
-- helpers
----------------------------------------------------------------------
local function flatHeading(v: Vector3): Vector3
	return SlideMath.safeUnit(Vector3.new(v.X, 0, v.Z), Vector3.new(0, 0, -1))
end

local function getFlow(part: BasePart?, n: Vector3): Vector3?
	if part then
		local attr = part:GetAttribute("Flow")
		if typeof(attr) == "Vector3" and attr.Magnitude > 0 then
			return SlideMath.safeUnit(SlideMath.projectOnPlane(attr, n), attr.Unit)
		end
	end
	local down = SlideMath.downhill(n, 1)
	if down.Magnitude > math.sin(rad(3)) then
		return down.Unit
	end
	return nil
end

local function isHardObstacle(part: BasePart): boolean
	if not part.CanCollide or part:GetAttribute("Surface") ~= nil or part:GetAttribute("Berm") then
		return false
	end
	return true
end

local function zoneId(part: BasePart): number
	local p = part.Position
	return math.floor(p.X + 0.5) * 100003 + math.floor(p.Z + 0.5) * 17 + math.floor(p.Y + 0.5) + 1
end

----------------------------------------------------------------------
-- per-step context (locals only for the duration of one call; never carried between steps)
----------------------------------------------------------------------
type Ctx = {
	st: { [string]: any }, now: number, dt: number, player: Player, humanoid: Humanoid, root: BasePart,
	character: Model, rayParams: RaycastParams, context: Instance, groundPart: BasePart?, surface: any,
}

local function stateTime(c: Ctx): number
	return c.now - c.st.SlStateT
end

local function setState(c: Ctx, newState: string)
	if c.st.SlState ~= newState then
		c.st.SlState = newState
		c.st.SlStateT = c.now
	end
end

local function controlled(c: Ctx): boolean
	return SlideStates.isSlideControlled(c.st.SlState)
end

local function feedback(c: Ctx, text: string, kind: string?)
	-- one-shot HUD message; SlideBridge forwards changes. <= 50 chars so it replicates.
	c.st.SlFeedback = string.sub(string.format("%s|%s|%.2f", text, kind or "info", c.now), 1, 50)
end

local function enterSlideMode(c: Ctx)
	if c.humanoid:GetState() ~= Enum.HumanoidStateType.Physics then
		c.humanoid:ChangeState(Enum.HumanoidStateType.Physics)
	end
end

local function exitSlideMode(c: Ctx)
	c.humanoid:ChangeState(Enum.HumanoidStateType.GettingUp)
	local look = flatHeading(c.st.SlHeading)
	c.root.CFrame = CFrame.lookAt(c.root.Position, c.root.Position + look)
	c.root.AssemblyAngularVelocity = Vector3.zero
end

local function startSlide(c: Ctx, direction: Vector3)
	local st = c.st
	st.SlHeading = flatHeading(direction)
	enterSlideMode(c)
	setState(c, S.StartingSlide)
	st.SlRun = true
	st.SlRunStart = c.now
	st.SlProgPos = c.root.Position
	st.SlProgT = c.now
	st.SlRecOrder = -1
	st.SlLastRun = -1
	st.SlLastSpeed = Config.StartSpeed
	c.root.AssemblyLinearVelocity = st.SlHeading * Config.StartSpeed + Vector3.new(0, 18, 0)
end

local function finishRun(c: Ctx)
	local st = c.st
	if not st.SlRun then
		return
	end
	st.SlRun = false
	st.SlLastRun = c.now - st.SlRunStart
	setState(c, S.Finishing)
	feedback(c, string.format("Finished! %.2fs", st.SlLastRun), "finish")
end

local function relocate(c: Ctx, reason: string)
	local st = c.st
	local position: Vector3, look: Vector3
	if st.SlRecOrder >= 0 then
		position, look = st.SlRecPos, st.SlRecLook
	else
		local zone: BasePart? = nil
		for _, z in CollectionService:GetTagged("SlideStartZone") do
			if z:IsA("BasePart") then
				zone = z
				break
			end
		end
		if not zone then
			return
		end
		position, look = zone.Position + Vector3.new(0, 3, 0), flatHeading(zone.CFrame.LookVector)
	end
	c.root.CFrame = CFrame.lookAt(position, position + look)
	c.root.AssemblyLinearVelocity = look * Config.MinCourseSpeed
	c.root.AssemblyAngularVelocity = Vector3.zero
	st.SlHeading = look
	st.SlProgPos = position
	st.SlProgT = c.now
	st.SlProtect = c.now + Config.RecoveryProtection
	st.SlLastSpeed = Config.MinCourseSpeed
	st.SlHint = 0
	enterSlideMode(c)
	setState(c, S.Recovering)
	feedback(c, if reason == "fall" then "Back on track!" else "Unstuck!", "recover")
end

local function restartToLobby(c: Ctx)
	local st = c.st
	if controlled(c) or c.humanoid:GetState() == Enum.HumanoidStateType.Physics then
		exitSlideMode(c)
	end
	st.SlRun = false
	for _, p in CollectionService:GetTagged("LobbySpawn") do
		if p:IsA("BasePart") then
			local pos = p.Position + Vector3.new(0, 4, 0)
			c.root.CFrame = CFrame.lookAt(pos, pos + flatHeading(p.CFrame.LookVector))
			c.root.AssemblyLinearVelocity = Vector3.zero
			break
		end
	end
	setState(c, S.LobbyIdle)
end

----------------------------------------------------------------------
-- ground probe (3 rays, as before)
----------------------------------------------------------------------
local function probeGround(c: Ctx, up: Vector3): (boolean, Vector3, number, BasePart?, Enum.Material?)
	local reach = Config.RideHeight + Config.SnapDistance + 0.6
	local origin = c.root.Position
	local heading = c.st.SlHeading
	local fwd = SlideMath.safeUnit(SlideMath.projectOnPlane(heading, up), heading) * 1.2
	local normalSum = Vector3.zero
	local hits = 0
	local centreDistance: number? = nil
	local part: BasePart? = nil
	local material: Enum.Material? = nil
	for i, offset in { Vector3.zero, fwd, -fwd } do
		local result = Workspace:Raycast(origin + offset, -up * reach, c.rayParams)
		if result then
			local angle = math.deg(math.acos(math.clamp(result.Normal.Y, -1, 1)))
			if angle <= Config.MaxGroundAngle then
				normalSum += result.Normal
				hits += 1
				local d = (origin + offset - result.Position):Dot(up)
				if i == 1 or centreDistance == nil then
					centreDistance = if i == 1 then d else math.min(centreDistance or d, d)
					if i == 1 or part == nil then
						part = if result.Instance:IsA("BasePart") then result.Instance else nil
						material = result.Material
					end
				end
			end
		end
	end
	if hits == 0 or centreDistance == nil then
		return false, Vector3.yAxis, math.huge, nil, nil
	end
	local d = centreDistance :: number
	return d <= Config.RideHeight + Config.SnapDistance, normalSum.Unit, d, part, material
end

----------------------------------------------------------------------
-- zones (box tests; "inside" memory per tag lives in attributes)
----------------------------------------------------------------------
local function zoneEntered(c: Ctx, tag: string, part: BasePart)
	local st = c.st
	if tag == "SlideStartZone" then
		if not controlled(c) then
			startSlide(c, part.CFrame.LookVector)
		end
	elseif tag == "FinishZone" then
		if st.SlRun then
			finishRun(c)
		end
	elseif tag == "RecoveryPoint" then
		local order = part:GetAttribute("Order")
		local n = if type(order) == "number" then order else 0
		if st.SlRun and n > st.SlRecOrder then
			st.SlRecOrder = n
			local offset = part:GetAttribute("SpawnOffset")
			st.SlRecPos = part.Position + (if typeof(offset) == "Vector3" then offset else Vector3.new(0, 3, 0))
			st.SlRecLook = flatHeading(part.CFrame.LookVector)
		end
	elseif tag == "BoostPad" then
		if controlled(c) and st.SlState ~= S.Finishing then
			local boost = part:GetAttribute("Boost")
			local duration = part:GetAttribute("Duration")
			local boostMul = modeOf(c).boostMul -- M11 Speed Slide: stronger, longer boosts
			local add = (if type(boost) == "number" then boost else Config.BoostPadSpeed) * boostMul
			local dir = SlideMath.safeUnit(SlideMath.projectOnPlane(part.CFrame.LookVector, st.SlNormal), st.SlHeading)
			c.root.AssemblyLinearVelocity += dir * add
			st.SlLastSpeed += add
			st.SlBoost = c.now + (if type(duration) == "number" then duration else Config.BoostDuration) * boostMul
			if st.SlRun then
				st.SlCharge = math.min(1, st.SlCharge + CHARGE_PAD)
			end
			feedback(c, "Boost!", "boost")
		end
	elseif tag == "SnowPile" then
		if controlled(c) and c.now < st.SlShield and st.SlState ~= S.Finishing then
			feedback(c, "Bubble pop!", "shield")
		elseif controlled(c) and c.now >= st.SlProtect and st.SlState ~= S.Finishing then
			local slow = part:GetAttribute("Slow")
			local f = if type(slow) == "number" then slow else Config.SnowPileSlow
			c.root.AssemblyLinearVelocity *= (1 - f)
			st.SlLastSpeed = c.root.AssemblyLinearVelocity.Magnitude
			st.SlProtect = c.now + 0.8
			setState(c, S.Bumped)
			feedback(c, "Poof!", "bump")
		end
	elseif tag == "OutOfBounds" then
		if controlled(c) then
			relocate(c, "fall")
		end
	end
end

local function updateZones(c: Ctx)
	local pos = c.root.Position
	for _, tag in ZONE_TAGS do
		local key = "SlZ" .. tag
		local was = c.st[key]
		local nowInside = 0
		local enteredPart: BasePart? = nil
		for _, inst in CollectionService:GetTagged(tag) do
			-- cheap sphere reject first (the flagship course has hundreds of zones)
			if inst:IsA("BasePart") and (inst.Position - pos).Magnitude < inst.Size.Magnitude * 0.5 + 2 and SlideMath.insideBox(inst.CFrame, inst.Size, pos, 1) then
				nowInside = zoneId(inst)
				if nowInside ~= was then
					enteredPart = inst
				end
				break
			end
		end
		c.st[key] = nowInside
		if enteredPart then
			zoneEntered(c, tag, enteredPart)
		end
	end
end

----------------------------------------------------------------------
-- obstacle hits (poses are pure functions of time)
----------------------------------------------------------------------
local function overlaps(cf: CFrame, size: Vector3, ball: boolean, point: Vector3, radius: number): boolean
	if ball then
		return (point - cf.Position).Magnitude < size.X / 2 + radius
	end
	local rel = cf:PointToObjectSpace(point)
	local half = size / 2
	return math.abs(rel.X) < half.X + radius and math.abs(rel.Y) < half.Y + radius and math.abs(rel.Z) < half.Z + radius
end

local function knockback(c: Ctx, direction: Vector3, strength: number, label: string)
	local st = c.st
	local n = if st.SlGrounded then st.SlNormal else Vector3.yAxis
	local push = SlideMath.safeUnit(SlideMath.projectOnPlane(direction, n), -st.SlHeading)
	local vt = SlideMath.projectOnPlane(c.root.AssemblyLinearVelocity, n)
	local keep = math.max(vt.Magnitude * 0.6, Config.DeflectSpeed)
	local bumpMul = modeOf(c).bumpMul -- M11 Mayhem: bigger playful bounces, same recovery rules
	local newV = SlideMath.safeUnit(vt, st.SlHeading) * keep + push * math.clamp(strength * bumpMul, 0, 60 * bumpMul) + n * 14
	c.root.AssemblyLinearVelocity = newV
	st.SlPrevVel = newV
	st.SlLastSpeed = SlideMath.projectOnPlane(newV, n).Magnitude
	st.SlProtect = c.now + 1.2
	setState(c, S.Bumped)
	feedback(c, label, "bump")
end

local function checkObstacles(c: Ctx)
	local st = c.st
	if c.now < st.SlProtect or c.now < st.SlShield or st.SlState == S.Finishing then
		return -- Bubble Shield: obstacles bounce off the bubble
	end
	local pos = c.root.Position
	for model, o in obstacles do
		local isRoller = o.def == ObstacleTypes.Roller
		if not isRoller and (o.base.Position - pos).Magnitude > 40 then
			continue
		end
		-- M7: this round's seeded configuration (same on server and client)
		local params, present = CourseVariation.obstacle(model, o.params)
		if not present then
			continue
		end
		local cf, active = o.def.pose(params, c.now, o.base, route)
		if active and overlaps(cf, o.size, o.ball, pos, ROOT_RADIUS) then
			local ahead = o.def.pose(params, c.now + 0.05, o.base, route)
			local motion = (ahead.Position - cf.Position) / 0.05
			local away = pos - cf.Position
			local dir = (if away.Magnitude > 0.1 then away.Unit else Vector3.xAxis)
				+ (if motion.Magnitude > 1 then motion.Unit * 0.8 else Vector3.zero)
			knockback(c, dir, o.def.strength, o.def.label)
			return
		end
	end
end

----------------------------------------------------------------------
-- input
----------------------------------------------------------------------
local function getAction(context: Instance?, name: string): InputAction?
	return if context then context:FindFirstChild(name) :: InputAction? else nil
end

local function readSteer(c: Ctx): number
	local steerAction = getAction(c.context, "SlideSteer")
	local s = steerAction and steerAction:GetState()
	local x = if typeof(s) == "Vector2" and s == s then s.X else 0
	local l, r = getAction(c.context, "TouchSteerLeft"), getAction(c.context, "TouchSteerRight")
	if l and l:GetState() == true then
		x -= 1
	end
	if r and r:GetState() == true then
		x += 1
	end
	if x ~= x or math.abs(x) < 0.12 then -- NaN or deadzone
		x = 0
	end
	if RunService:IsStudio() then
		-- Studio-only test hooks (set them on the SERVER Player so both sides agree)
		local fixed = c.player:GetAttribute("TestSteer")
		if type(fixed) == "number" then
			return math.clamp(fixed, -1, 1)
		end
		if c.player:GetAttribute("TestAutopilot") == true and c.groundPart then
			local gp = c.groundPart :: BasePart
			local n = c.st.SlNormal
			local flow = getFlow(gp, n) or c.st.SlHeading
			local right = flow:Cross(n).Unit
			local lateral = (c.root.Position - gp.Position):Dot(right)
			local aim = SlideMath.safeUnit(flow * 18 - right * lateral, flow)
			local off = SlideMath.signedAngle(c.st.SlHeading, aim, n)
			return math.clamp(-off * 3, -1, 1)
		end
	end
	return math.clamp(x, -1, 1)
end

----------------------------------------------------------------------
-- the slide step (same algorithm as M1-M3.1)
----------------------------------------------------------------------
local function doJump(c: Ctx, vtangent: Vector3, n: Vector3)
	local up = (n + Vector3.yAxis).Unit
	c.root.AssemblyLinearVelocity = vtangent + up * Config.JumpVelocity
	c.st.SlLastJump = c.now
	c.st.SlAirStart = c.now
	c.st.SlJumpAt = NEVER
	c.st.SlGrounded = false
	setState(c, S.Airborne)
end

local function stepSlide(c: Ctx)
	local st, root, dt, now = c.st, c.root, c.dt, c.now
	local g = Workspace.Gravity
	local brakeAction = getAction(c.context, "SlideBrake")
	local braking = brakeAction ~= nil and brakeAction:GetState() == true
	st.SlBraking = braking
	enterSlideMode(c)

	-- timed state transitions
	local state = st.SlState
	if state == S.StartingSlide and stateTime(c) >= Config.StartDiveTime then
		setState(c, S.Sliding)
	elseif state == S.Landing and stateTime(c) >= Config.LandingDuration then
		setState(c, S.Sliding)
	elseif state == S.Bumped and stateTime(c) >= Config.BumpDuration then
		setState(c, S.Recovering)
	elseif state == S.Recovering and stateTime(c) >= Config.RecoverDuration then
		setState(c, S.Sliding)
	end
	if st.SlState == S.Sliding and now < st.SlBoost then
		setState(c, S.Boosting)
	elseif st.SlState == S.Boosting and now >= st.SlBoost then
		setState(c, S.Sliding)
	end

	-- Snow Charge fills while racing (not while wobbling or after the finish)
	if st.SlRun and st.SlState ~= S.Finishing and st.SlState ~= S.Bumped and st.SlState ~= S.Recovering then
		-- 2026-12-18 exploit fix: your own hops fill nothing (spamming jump used to fill the meter fast)
		local selfJump = st.SlAirStart == st.SlLastJump
		local rate = if st.SlState == S.Airborne then (if selfJump then 0 else CHARGE_AIR) elseif st.SlState == S.Boosting then 0 else CHARGE_SLIDE
		st.SlCharge = math.min(1, st.SlCharge + rate * dt)
	end

	local jumpGrace = now - st.SlLastJump < 0.25
	local probeUp = if st.SlGrounded then st.SlNormal else Vector3.yAxis
	local hit, n, distance, part, material = probeGround(c, probeUp)
	if jumpGrace or (st.SlState == S.StartingSlide and stateTime(c) < 0.15) then
		hit = false
	end
	if hit then
		c.groundPart = part
	end
	st.SlSteer += (readSteer(c) - st.SlSteer) * SlideMath.alpha(Config.SteerSmoothing, dt)
	local steer = st.SlSteer

	local velocity = root.AssemblyLinearVelocity
	if hit then
		if not st.SlGrounded and st.SlState == S.Airborne then
			setState(c, S.Landing)
			if st.SlTrickN > 0 and now - st.SlTrickT >= TRICK_TIME * TRICK_LAND then
				-- landed the trick(s): speed burst along the heading + a little Snow Charge
				local tricks = st.SlTrickN
				local add = TRICK_SPEED + (tricks - 1) * 5
				velocity += SlideMath.safeUnit(SlideMath.projectOnPlane(st.SlHeading, n), st.SlHeading) * add
				st.SlLastSpeed += add
				st.SlBoost = math.max(st.SlBoost, now + TRICK_BOOST + (tricks - 1) * 0.3)
				if st.SlRun then
					st.SlCharge = math.min(1, st.SlCharge + CHARGE_TRICK * tricks)
				end
				st.SlLandFb = now
				st.SlTrickTotal += 1
				local name = TRICK_NAMES[st.SlTrick] or "Trick"
				feedback(c, if tricks >= 3 then "Triple combo! Hooray!" elseif tricks == 2 then "Double: " .. name .. "!" else name .. "! Hooray!", "trick")
			elseif st.SlTrickN > 0 and now >= st.SlProtect and now >= st.SlShield then
				-- still spinning when the snow arrived: a silly wobble, no boost
				setState(c, S.Bumped)
				st.SlProtect = now + 0.6
				feedback(c, "Wobbly landing!", "bump")
			elseif now - st.SlAirStart >= Config.LandingFeedbackAirtime and now - st.SlLandFb > 1.5
				and st.SlAirStart ~= st.SlLastJump then -- ramps / drops only, not your own hops
				st.SlLandFb = now
				st.SlCharge = math.min(1, st.SlCharge + CHARGE_LANDING)
				feedback(c, "Nice landing!", "land")
			end
		end
		st.SlTrick = 0
		st.SlTrickN = 0
		st.SlGrounded = true
		st.SlLastGround = now
		st.SlGroundDist = distance
		local surface = SurfaceDefinitions.resolve(part, material)
		-- 2026-12-18: when the ground ahead RISES (the new normal tilts back against the heading),
		-- follow it almost at once. Slow smoothing kept velocity on the old plane, so the penguin
		-- drove into the next slanted piece and bounced off it, losing speed and direction.
		local rising = (n - st.SlNormal):Dot(st.SlHeading) < -0.03
		st.SlNormal = SlideMath.safeUnit(st.SlNormal:Lerp(n, SlideMath.alpha(if rising then 45 else Config.NormalSmoothing, dt)), n)
		local normal = st.SlNormal

		local vt = SlideMath.projectOnPlane(velocity, normal)
		local speed = vt.Magnitude

		-- contacts: only real obstacles bonk; surfaces/borders keep momentum (M3.1)
		local lost = st.SlLastSpeed - speed
		local hardHit = false
		local s0 = st.SlState
		if lost > Config.SeamLossTolerance and (s0 == S.Sliding or s0 == S.Boosting or s0 == S.Landing) then
			local before = SlideMath.projectOnPlane(st.SlPrevVel, normal)
			local probe = if before.Magnitude > 1 then Workspace:Spherecast(root.Position, 1.2, before.Unit * 4, c.rayParams) else nil
			hardHit = probe ~= nil and probe.Instance:IsA("BasePart") and isHardObstacle(probe.Instance :: BasePart) and lost > Config.BumpSpeedLoss
			if not hardHit then
				local dir = SlideMath.safeUnit(before, SlideMath.safeUnit(vt, st.SlHeading))
				if probe then
					local wallN = SlideMath.safeUnit(SlideMath.projectOnPlane(probe.Normal, normal), -dir)
					if dir:Dot(wallN) < 0 then
						dir = SlideMath.safeUnit(SlideMath.projectOnPlane(dir, wallN) + wallN * 0.08, dir)
					end
				end
				vt = dir * st.SlLastSpeed
				speed = st.SlLastSpeed
			end
		end
		if hardHit and now >= st.SlProtect and now >= st.SlShield then
			setState(c, S.Bumped)
			st.SlProtect = now + 0.6
			feedback(c, "Bonk!", "bump")
			local before = SlideMath.projectOnPlane(st.SlPrevVel, normal)
			if before.Magnitude > 1 then
				local probe = Workspace:Spherecast(root.Position, 1.2, before.Unit * 4, c.rayParams)
				local flowDir = getFlow(part, normal) or SlideMath.safeUnit(before, st.SlHeading)
				local along = flowDir
				if probe then
					local wallN = SlideMath.safeUnit(SlideMath.projectOnPlane(probe.Normal, normal), -before.Unit)
					along = SlideMath.safeUnit(SlideMath.projectOnPlane(flowDir, wallN) + wallN * 0.35, flowDir)
				end
				st.SlHeading = along
				vt = along * math.max(speed, Config.DeflectSpeed)
				speed = vt.Magnitude
			end
		end

		-- steering
		local heading = SlideMath.safeUnit(SlideMath.projectOnPlane(st.SlHeading, normal), SlideMath.safeUnit(vt, st.SlHeading))
		local turn = SlideMath.turnRate(speed, Config.TurnRateLow, Config.TurnRateHigh, Config.TurnSpeedRef) * surface.slideTurn
		if st.SlState == S.Bumped then
			turn *= 0.35
		end
		heading = SlideMath.rotate(heading, normal, -steer * rad(turn) * dt)

		-- course assist
		local flow = getFlow(part, normal)
		if flow and st.SlRun then
			local off = SlideMath.signedAngle(heading, flow, normal)
			local offDeg = math.abs(math.deg(off))
			local rate = 0
			if offDeg > Config.AutoAlignAngle and math.abs(steer) < 0.5 then
				rate = Config.AutoAlignRate + Config.AssistRate
			elseif offDeg > Config.AssistAngle then
				rate = Config.AssistRate * math.clamp(1 - math.abs(steer) * 1.5, 0, 1)
			end
			if rate > 0 then
				local step = math.min(math.abs(off) - rad(Config.AssistAngle) * 0.5, rad(rate) * dt)
				if step > 0 then
					heading = SlideMath.rotate(heading, normal, math.sign(off) * step)
				end
			end
		end

		-- traction
		if speed > 0.5 then
			local dir = vt / speed
			local k = SlideMath.alpha(Config.Traction * surface.traction, dt)
			vt = SlideMath.safeUnit(dir:Lerp(heading, k), heading) * speed
		else
			vt = heading * speed
		end

		-- soft edges
		if part and part:GetAttribute("SoftEdges") == true then
			local right = part.CFrame.RightVector
			local lateral = (root.Position - part.Position):Dot(right)
			local limit = part.Size.X / 2 - Config.SoftEdgeMargin
			if math.abs(lateral) > limit then
				local outward = right * math.sign(lateral)
				local outSpeed = vt:Dot(outward)
				if outSpeed > 0 then
					local depth = math.clamp((math.abs(lateral) - limit) / Config.SoftEdgeMargin, 0, 1)
					vt -= outward * outSpeed * math.clamp(depth * 0.6 + 0.4, 0, 1)
					local inward = SlideMath.safeUnit(SlideMath.projectOnPlane(heading - outward * 0.5, normal), heading)
					heading = SlideMath.safeUnit(heading:Lerp(inward, SlideMath.alpha(6, dt)), heading)
				end
			end
		end

		-- slope acceleration + deceleration
		vt += SlideMath.downhill(normal, g) * Config.SlopeGravityScale * surface.downhill * dt
		speed = vt.Magnitude
		local decel = surface.slideDecel * Config.SurfaceFrictionScale + Config.Drag * speed * speed + Config.CarveSpeedLoss * math.abs(steer) * speed
		if braking then
			decel += Config.BrakeDecel
		end
		if st.SlState == S.Finishing then
			decel += Config.FinishDecel
		end
		local floor = if st.SlRun and st.SlState ~= S.Finishing then (if braking then Config.BrakeMinSpeed else Config.MinCourseSpeed * 0.5) else 0
		local newSpeed = math.max(speed - decel * dt, math.min(speed, floor))
		local pushDir = flow or heading
		if st.SlRun and st.SlState ~= S.Finishing and not braking and newSpeed < Config.MinCourseSpeed then
			vt = SlideMath.safeUnit(vt, pushDir) * newSpeed + pushDir * Config.AutoPushAccel * dt
			newSpeed = vt.Magnitude
		end
		local cap = (if st.SlState == S.Boosting then Config.MaxBoostSpeed else Config.MaxSpeed) * surface.maxSpeed * modeOf(c).speedMul
		if newSpeed > cap then
			newSpeed = math.max(cap, newSpeed - Config.OverCapDecel * dt)
		end
		vt = SlideMath.safeUnit(vt, heading) * newSpeed

		-- 2026-12-18 step-over: a lip or steep seam just ahead (a face steeper than walkable ground)
		-- whose top is less than 4 studs up lifts the penguin onto it instead of stopping it dead.
		if newSpeed > 8 and st.SlState ~= S.Bumped and st.SlState ~= S.Finishing then
			local fwd = SlideMath.safeUnit(vt, heading)
			local foot = root.Position - normal * (Config.RideHeight - 0.6)
			local look = math.clamp(newSpeed * dt * 2 + 1.6, 1.6, 6)
			local face = Workspace:Raycast(foot, fwd * look, c.rayParams)
			if face and face.Instance:IsA("BasePart") and not isHardObstacle(face.Instance :: BasePart) then
				local faceAngle = math.deg(math.acos(math.clamp(face.Normal.Y, -1, 1)))
				if faceAngle > Config.MaxGroundAngle - 10 then
					local flatFwd = SlideMath.safeUnit(Vector3.new(fwd.X, 0, fwd.Z), fwd)
					local top = Workspace:Raycast(face.Position + flatFwd * 0.6 + Vector3.new(0, 4.5, 0), Vector3.new(0, -6, 0), c.rayParams)
					if top then
						local rise = top.Position.Y - (root.Position.Y - Config.RideHeight)
						local topAngle = math.deg(math.acos(math.clamp(top.Normal.Y, -1, 1)))
						if rise > 0.15 and rise < 4 and topAngle <= Config.MaxGroundAngle then
							root.CFrame = root.CFrame + Vector3.new(0, rise + 0.2, 0)
							distance = Config.RideHeight
						end
					end
				end
			end
		end

		-- hover spring
		local err = Config.RideHeight - distance
		local vn = math.clamp(err * Config.HoverStiffness, -Config.MaxStickVelocity, Config.MaxStickVelocity)
		root.AssemblyLinearVelocity = vt + normal * vn
		st.SlLastSpeed = newSpeed
		st.SlHeading = heading

		-- jump (buffered)
		if now - st.SlJumpAt <= Config.JumpBuffer and now - st.SlLastJump >= Config.JumpCooldown
			and st.SlState ~= S.Bumped and st.SlState ~= S.Finishing then
			doJump(c, vt, normal)
		end
	else
		st.SlGrounded = false
		local s0 = st.SlState
		if s0 == S.Sliding or s0 == S.Boosting or s0 == S.Landing or s0 == S.Recovering then
			setState(c, S.Airborne)
			st.SlAirStart = now
		end
		local horizontal = Vector3.new(velocity.X, 0, velocity.Z)
		local hSpeed = horizontal.Magnitude
		-- 2026-12-18 seam forgiveness: just after leaving the ground WITHOUT jumping, a sudden loss of
		-- speed means the penguin clipped the edge of the next ground piece and bounced. Unless a
		-- real obstacle is in front, give the speed and direction back and hop it over the lip.
		if st.SlRun and now - st.SlLastGround < 0.35 and now - st.SlLastJump > 0.4 and st.SlLastSpeed > 10
			and hSpeed < st.SlLastSpeed - Config.SeamLossTolerance * 2 then
			local dir = SlideMath.safeUnit(Vector3.new(st.SlHeading.X, 0, st.SlHeading.Z), SlideMath.safeUnit(horizontal, Vector3.zAxis))
			local ahead = Workspace:Spherecast(root.Position, 1.2, dir * 4, c.rayParams)
			if not (ahead and ahead.Instance:IsA("BasePart") and isHardObstacle(ahead.Instance :: BasePart)) then
				horizontal = dir * st.SlLastSpeed
				hSpeed = st.SlLastSpeed
				if ahead then
					velocity = Vector3.new(velocity.X, math.max(velocity.Y, 12), velocity.Z)
				end
			end
		end
		local airCap = Config.MaxBoostSpeed * modeOf(c).speedMul
		if hSpeed > airCap then
			horizontal = horizontal.Unit * airCap
			hSpeed = airCap
		end
		-- 2026-12-18 exploit fix: hopping no longer keeps you above top speed. Outside a boost the air
		-- bleeds speed back down to the normal cap like the ground does (ramps still feel fast).
		local normalCap = Config.MaxSpeed * modeOf(c).speedMul
		if now >= st.SlBoost and now >= st.SlFireUntil and hSpeed > normalCap and hSpeed > 2 then
			local newH = math.max(normalCap, hSpeed - Config.OverCapDecel * dt)
			horizontal = horizontal.Unit * newH
			hSpeed = newH
		end
		if hSpeed > 2 then
			local turn = rad(Config.AirMaxTurn) * Config.AirSteerScale * -steer * dt
			horizontal = SlideMath.rotate(horizontal, Vector3.yAxis, turn)
			st.SlHeading = horizontal.Unit
		end
		root.AssemblyLinearVelocity = Vector3.new(horizontal.X, velocity.Y, horizontal.Z)
		st.SlNormal = SlideMath.safeUnit(st.SlNormal:Lerp(Vector3.yAxis, SlideMath.alpha(3, dt)), Vector3.yAxis)
		st.SlLastSpeed = hSpeed
		if now - st.SlLastGround <= Config.CoyoteTime and now - st.SlJumpAt <= Config.JumpBuffer
			and now - st.SlLastJump >= Config.JumpCooldown then
			doJump(c, horizontal, st.SlNormal)
		end
	end

	-- obstacle hazards
	checkObstacles(c)

	-- orientation: belly along the surface, facing the heading (written directly, smoothed)
	local up = st.SlNormal
	local look = SlideMath.safeUnit(SlideMath.projectOnPlane(st.SlHeading, up), flatHeading(st.SlHeading))
	local target = CFrame.lookAt(Vector3.zero, look, up)
	local rot = root.CFrame.Rotation:Lerp(target, SlideMath.alpha(18, dt))
	root.CFrame = CFrame.new(root.Position) * rot
	root.AssemblyAngularVelocity = Vector3.zero

	-- stuck detection by progress
	if not st.SlRun or st.SlState == S.Finishing or (root.Position - st.SlProgPos).Magnitude > 8 then
		st.SlProgPos = root.Position
		st.SlProgT = now
	end
	local stuckFor = now - st.SlProgT
	if stuckFor >= Config.StuckRelocateTime then
		relocate(c, "stuck")
	elseif stuckFor >= Config.StuckNudgeTime and now - st.SlNudgeT > 0.8 then
		st.SlNudgeT = now
		local gp = c.groundPart
		local flow = getFlow(gp, st.SlNormal) or st.SlHeading
		local right = flow:Cross(st.SlNormal).Unit
		local lateral = if gp then (root.Position - gp.Position):Dot(right) else 0
		local side = if math.abs(lateral) > 1 then -math.sign(lateral) else (if math.floor(now) % 2 == 0 then 1 else -1)
		st.SlHeading = SlideMath.safeUnit(flow + right * side * 0.6, flow)
		root.AssemblyLinearVelocity = st.SlHeading * 16 + Vector3.new(0, 12, 0)
	end
	st.SlPrevVel = root.AssemblyLinearVelocity

	-- fell off the course (route height)
	if route then
		local hint = if st.SlHint > 0 then st.SlHint else nil
		local _, lateral, idx, _, height = route:project(root.Position, hint)
		if hint and math.abs(idx - hint) >= 10 then
			_, lateral, idx, _, height = route:project(root.Position)
		end
		st.SlHint = idx
		local halfWidth = route.nodes[idx].w / 2
		if height < -Config.FallBelowRecovery * 0.5 or (height < -12 and math.abs(lateral) > halfWidth + 6) then
			relocate(c, "fall")
		end
	end

	-- finishing: once slow, stand up and celebrate
	if st.SlState == S.Finishing and (st.SlLastSpeed < 5 or stateTime(c) > 3) and st.SlGrounded then
		exitSlideMode(c)
		setState(c, S.Waddling)
		st.SlEmoteUntil = now + 3
	end
end

----------------------------------------------------------------------
-- called by the entry module, every step, for every predicted player
----------------------------------------------------------------------
function group.SimulatePlayer(player: Player, humanoid: Humanoid, root: BasePart, context: Instance, deltaTime: number)
	if humanoid.Health <= 0 then
		return
	end
	local character = root.Parent :: Model
	local rayParams = RaycastParams.new()
	rayParams.FilterType = Enum.RaycastFilterType.Exclude
	rayParams.RespectCanCollide = true
	rayParams.FilterDescendantsInstances = { character }
	local c: Ctx = {
		st = load(root), now = time(), dt = math.min(deltaTime, 1 / 20), player = player, humanoid = humanoid,
		root = root, character = character, rayParams = rayParams, context = context, groundPart = nil, surface = nil,
	}
	local st = c.st

	-- edge-detected presses (previous held state lives in attributes)
	local jump = getAction(context, "SlideJump")
	local jumpHeld = jump ~= nil and jump:GetState() == true
	local pressed = jumpHeld and not st.SlJumpHeld
	if pressed and st.SlState == S.Airborne then
		st.SlTrickQ = c.now -- a mid-air press is held for a moment (a quick double-tap counts)
		st.SlJumpAt = NEVER -- never a buffered jump on landing
	elseif pressed then
		st.SlJumpAt = c.now
	end
	if st.SlState ~= S.Airborne then
		st.SlTrickQ = 0
	elseif st.SlTrickQ > 0 and c.now - st.SlTrickQ > 0.2 then
		st.SlTrickQ = 0 -- too old (e.g. pressed during the gap between tricks): dropped, no spam queue
	end
	-- 2026-12-18: tricks only when launched by a ramp / kicker / drop, never off your own jump
	if st.SlTrickQ > 0 and controlled(c) and c.now - st.SlAirStart >= TRICK_MIN_AIR and st.SlAirStart ~= st.SlLastJump
		and st.SlTrickN < 3 and (st.SlTrickN == 0 or c.now - st.SlTrickT >= TRICK_TIME + TRICK_GAP) then
		st.SlTrickQ = 0
		if airLeft(c) >= TRICK_NEED_AIR then
			-- a random trick; not enough air left to land it = the press just does nothing
			st.SlTrick = pickTrick(st, c.now)
			st.SlTrickPrev = st.SlTrick
			st.SlTrickN += 1
			st.SlTrickT = c.now
		end
	end
	st.SlJumpHeld = jumpHeld
	local restart = getAction(player:FindFirstChild("GameplayGlobalContext"), "SlideRestart")
	local restartHeld = restart ~= nil and restart:GetState() == true
	if restartHeld and not st.SlRestartHeld then
		restartToLobby(c)
	end
	st.SlRestartHeld = restartHeld

	-- Snow Rocket: press boost with a full Snow Charge meter
	local boostAction = getAction(context, "SlideBoost")
	local boostHeld = boostAction ~= nil and boostAction:GetState() == true
	if boostHeld and not st.SlBoostHeld and controlled(c) and st.SlRun and st.SlCharge >= 1 and c.now < st.SlFireUntil then
		feedback(c, "Boost already going!", "info")
	elseif boostHeld and not st.SlBoostHeld and controlled(c) and st.SlRun and st.SlCharge >= 1
		and st.SlState ~= S.Finishing and st.SlState ~= S.Bumped then
		st.SlFireUntil = c.now + ROCKET_TIME
		local n = if st.SlGrounded then st.SlNormal else Vector3.yAxis
		local dir = SlideMath.safeUnit(SlideMath.projectOnPlane(st.SlHeading, n), st.SlHeading)
		c.root.AssemblyLinearVelocity += dir * ROCKET_SPEED
		st.SlLastSpeed += ROCKET_SPEED
		st.SlBoost = c.now + ROCKET_TIME
		st.SlCharge = 0
		feedback(c, "Snow Rocket!", "boost")
	end
	st.SlBoostHeld = boostHeld
	if not st.SlRun and st.SlCharge > 0 then
		st.SlCharge = 0 -- every run starts with an empty meter
	end

	-- Mystery box power-up: receive (server grant, read like an input) and use (Q / L1 / ITEM)
	local giveAt = player:GetAttribute("ItemGiveAt")
	local give = player:GetAttribute("ItemGive")
	-- ItemGiveAt is when the HUD roll lands: the item becomes usable from that moment
	if typeof(giveAt) == "number" and giveAt > st.SlItemAt and type(give) == "string" and c.now >= giveAt and c.now - giveAt < 3 and st.SlRun then
		st.SlItemAt = giveAt
		local kind, uses = string.match(give, "^(%a+%d?):(%d+)$")
		if kind then
			st.SlItem = kind
			st.SlItemN = tonumber(uses) or 1
		end
	end
	local itemAction = getAction(context, "SlideItem")
	local itemHeld = itemAction ~= nil and itemAction:GetState() == true
	if itemHeld and not st.SlItemHeld and st.SlItem ~= "" and st.SlItemN > 0 and controlled(c) and st.SlRun
		and st.SlState ~= S.Finishing and st.SlState ~= S.Bumped then
		local kind = st.SlItem
		local dash = ITEM_DASH[kind]
		local used = true
		if dash then
			if c.now < st.SlFireUntil then
				used = false
				feedback(c, "Boost already going!", "info")
			else
				local n = if st.SlGrounded then st.SlNormal else Vector3.yAxis
				local dir = SlideMath.safeUnit(SlideMath.projectOnPlane(st.SlHeading, n), st.SlHeading)
				c.root.AssemblyLinearVelocity += dir * dash.speed
				st.SlLastSpeed += dash.speed
				st.SlBoost = math.max(st.SlBoost, c.now + dash.time)
				st.SlFireUntil = c.now + dash.time
				feedback(c, "Turbo Fish!", "boost")
			end
		elseif kind == "bubble" then
			st.SlShield = c.now + SHIELD_TIME
			feedback(c, "Bubble Shield!", "item")
		else
			-- snowman (drop behind) / snowball (toss ahead): the server spawns it on UseTok
			feedback(c, if kind == "snowman" then "Snowman drop!" else "Snowball toss!", "item")
		end
		if used then
			st.SlUseTok += 1
			st.SlUseK = kind
			st.SlItemN -= 1
			if st.SlItemN <= 0 then
				st.SlItem = ""
			end
		end
	end
	st.SlItemHeld = itemHeld
	if not st.SlRun and st.SlItem ~= "" then
		st.SlItem = ""
		st.SlItemN = 0
	end

	-- M5 race control (server-written Player attributes, read like inputs):
	--   RaceReset (token): send back to the lobby once per new token (round cleanup, joining a race)
	--   RaceHoldUntil (sim time): frozen on the starting grid until then, then the slide starts for everyone
	local resetTok = player:GetAttribute("RaceReset")
	if typeof(resetTok) == "number" and resetTok > st.SlResetTok then
		st.SlResetTok = resetTok
		restartToLobby(c)
	end
	local holdUntil = player:GetAttribute("RaceHoldUntil")
	local holding = false
	if typeof(holdUntil) == "number" and holdUntil > st.SlRaceTok and not controlled(c) then
		if c.now < holdUntil then
			holding = true
		else
			st.SlRaceTok = holdUntil
			startSlide(c, Vector3.new(0, 0, -1))
			st.SlRunStart = holdUntil -- everyone's clock starts at the same instant
			feedback(c, "GO!", "boost")
		end
	end
	local walk = if holding then 0 else 16
	if humanoid.WalkSpeed ~= walk then
		humanoid.WalkSpeed = walk
	end

	if not holding then
		updateZones(c)
	end
	if controlled(c) then
		stepSlide(c)
	else
		if humanoid:GetState() == Enum.HumanoidStateType.Physics then
			humanoid:ChangeState(Enum.HumanoidStateType.GettingUp)
		end
		local moving = humanoid.MoveDirection.Magnitude > 0.1
		-- stay Waddling briefly after a finish so the celebration plays
		setState(c, if moving or c.now < st.SlEmoteUntil then S.Waddling else S.LobbyIdle)
	end
	save(root, st)
end

----------------------------------------------------------------------
-- one-time setup (outside the simulation)
----------------------------------------------------------------------
local function registerObstacle(model: Instance)
	if not model:IsA("Model") then
		return
	end
	local def = ObstacleTypes[model:GetAttribute("Kind") :: any]
	local base = model:GetAttribute("BaseCFrame")
	local mover = model.PrimaryPart
	if def and typeof(base) == "CFrame" and mover then
		local params = {}
		for k, d in def.defaults do
			local v = model:GetAttribute(k)
			params[k] = if v ~= nil and typeof(v) == typeof(d) then v else d
		end
		obstacles[model] = { def = def, params = params, base = base, size = mover.Size, ball = mover:IsA("Part") and mover.Shape == Enum.PartType.Ball }
	end
end

function group.Start()
	route = CourseRoute.load(Workspace:GetAttribute("CourseId") or "TestCourse")
	for _, m in CollectionService:GetTagged("AR_Obstacle") do
		registerObstacle(m)
	end
	CollectionService:GetInstanceAddedSignal("AR_Obstacle"):Connect(registerObstacle)
	CollectionService:GetInstanceRemovedSignal("AR_Obstacle"):Connect(function(m)
		obstacles[m] = nil
	end)

	if RunService:IsServer() then
		-- server bridge (outside the simulation): replicate state to the names other systems read
		RunService.PostSimulation:Connect(function()
			for _, player in Players:GetPlayers() do
				local character = player.Character
				local root = character and character:FindFirstChild("HumanoidRootPart")
				if not root then
					continue
				end
				local state = root:GetAttribute("State") or S.LobbyIdle
				if character:GetAttribute("ReplicatedSlideState") ~= state then
					character:SetAttribute("ReplicatedSlideState", state)
				end
				local touchMode = if SlideStates.isSlideControlled(state) then Enum.DevTouchMovementMode.Scriptable else Enum.DevTouchMovementMode.UserChoice
				if player.DevTouchMovementMode ~= touchMode then
					player.DevTouchMovementMode = touchMode
				end
			end
		end)
	end
end

return group
