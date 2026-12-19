--!strict
--[[
	CourseVariation (shared) - Milestone 7: seeded per-round variation of the flagship mountain.

	Everything is a pure function of ONE number, Workspace attribute RoundSeed (set by the server's
	RoundVariationService before each race and validated there). Server simulation, client
	simulation, ObstacleClient, FlowService, FlowHUD and NPCs all read it, so every player in a
	round sees the same authoritative configuration, and any round can be replayed by its seed.
	Seed 0 = FALLBACK: the handcrafted layout exactly as built (all obstacles, original timing, trail A,
	all challenges, every branch open, Classic theme).

	What varies (only within prevalidated ranges; geometry never changes):
	  * obstacle timing: Phase shifted anywhere in the cycle, Period x0.92 / x1 / x1.08
	  * snowball patterns: roller lateral mirrored, weave x0.8-1.2; some obstacles left out
	    (keep chance per kind below); spinner direction flipped
	  * ice spike configurations: poppers individually present / absent
	  * collectible locations: each leg's snowflake trail A or its mirrored trail B
	  * optional challenge selection: ChallengeCount of the course's challenges each round
	  * branch availability: side lanes closed by a soft gate (the main lane is never closed)
	  * environmental theme (Lighting preset)
	Randomness uses Random.new(seed-derived) only: deterministic on every machine.
]]

local Workspace = game:GetService("Workspace")
local GameModes = require(script.Parent.GameModes) -- M11: round mode shapes obstacle presence / speed

local V = {}
V.FALLBACK = 0
V.ChallengeCount = 7
V.BranchCloseChance = 0.35
V.KEEP = { Popper = 0.8, Roller = 0.85, Slider = 0.92, Pendulum = 0.92, Spinner = 0.92 }
V.PERIODS = { 0.92, 1, 1.08 }
V.THEMES = { "Classic", "Bright Morning", "Golden Hour", "Snow Haze" }

local function mix(...: number): number
	local h = 1469598
	for _, n in { ... } do
		h = (h * 31 + math.floor(n)) % 2147483647
	end
	return h
end
V.mix = mix

function V.seed(): number
	local s = Workspace:GetAttribute("RoundSeed")
	return if type(s) == "number" then s else 0
end

-- stable obstacle id from its rest pose (replicated attribute, identical on every machine)
local function obstacleKey(model: Instance): (number, number, number)
	local bc = model:GetAttribute("BaseCFrame")
	local p = if typeof(bc) == "CFrame" then bc.Position else Vector3.zero
	return p.X * 4, p.Y * 4, p.Z * 4
end

-- pure: params + present flag for a given seed (used by the cache below and by the validator)
function V.obstacleFor(seed: number, model: Instance, base: { [string]: any }, modeId: string?): ({ [string]: any }, boolean)
	local mode = GameModes.resolve(modeId)
	if seed == 0 then
		if mode.periodMul ~= 1 and type(base.Period) == "number" then
			local p = table.clone(base)
			p.Period = (base.Period :: number) * mode.periodMul
			return p, true
		end
		return base, true
	end
	local x, y, z = obstacleKey(model)
	local r = Random.new(mix(seed, x, y, z))
	local kind = model:GetAttribute("Kind")
	-- fixed draw order, whatever the kind, so the stream never depends on branches
	local keepRoll, periodPick, phaseRoll, flipRoll, weaveRoll = r:NextNumber(), r:NextInteger(1, #V.PERIODS), r:NextNumber(), r:NextNumber(), r:NextNumber()
	local params = table.clone(base)
	local keep = V.KEEP[kind :: any] or 1
	if keep < 1 then
		keep *= mode.keepMul -- only optional kinds (keep < 1) are ever removed
	end
	local on = mode.keepAll or keepRoll < keep
	if model:GetAttribute("FixedVariant") == true then
		return base, true
	end
	if type(params.Period) == "number" then
		params.Period *= V.PERIODS[periodPick] * mode.periodMul
		params.Phase = (if type(params.Phase) == "number" then params.Phase else 0) + phaseRoll * params.Period
	end
	if kind == "Roller" then
		if flipRoll < 0.5 then
			params.Lateral = -(params.Lateral :: number)
		end
		params.Weave = (params.Weave :: number) * (0.8 + 0.4 * weaveRoll)
	elseif kind == "Spinner" and flipRoll < 0.5 then
		params.Direction = -(params.Direction :: number)
	end
	return params, on
end

-- cached per seed ------------------------------------------------------------------------
local cacheSeed = -1
local obsCache: { [Instance]: { params: { [string]: any }, on: boolean } } = {}
local legPick: { [number]: number } = {}
local chosen: { [number]: boolean }? = nil

local cacheMode = ""
local function refresh(): number
	local s = V.seed()
	local m = GameModes.currentKey() -- mode + private-server tweaks
	if s ~= cacheSeed or m ~= cacheMode then
		cacheSeed = s
		cacheMode = m
		table.clear(obsCache)
		table.clear(legPick)
		chosen = nil
	end
	return s
end

-- obstacle params for this round: (params, present). `base` = the model's built params.
function V.obstacle(model: Instance, base: { [string]: any }): ({ [string]: any }, boolean)
	local s = refresh()
	local e = obsCache[model]
	if not e then
		local p, on = V.obstacleFor(s, model, base)
		e = { params = p, on = on }
		obsCache[model] = e
	end
	return e.params, e.on
end

function V.branchClosedFor(seed: number, leg: number): boolean
	if seed == 0 then
		return false
	end
	return Random.new(mix(seed, 17, leg)):NextNumber() < V.BranchCloseChance
end
function V.branchClosed(leg: number): boolean
	return V.branchClosedFor(refresh(), leg)
end

-- snowflake rows { x, y, z, dist, leg, variant }: variant 0 = always, 1 = trail A, 2 = trail B
function V.flakeOn(row: { number }): boolean
	local variant = row[6] or 0
	if variant == 0 then
		return true
	end
	local s = refresh()
	local leg = row[5]
	local pick = legPick[leg]
	if not pick then
		pick = if s == 0 then 1 else Random.new(mix(s, 7, leg)):NextInteger(1, 2)
		legPick[leg] = pick
	end
	return variant == pick
end

-- challenge rows from the course data (leg, kind, branch...). Inactive when not selected this
-- round, or when it needs a side lane that is closed.
function V.challengeOnFor(seed: number, def: any, all: { any }): boolean
	if def.branch and V.branchClosedFor(seed, def.leg) then
		return false
	end
	if seed == 0 or #all <= V.ChallengeCount then
		return true
	end
	local legs = {}
	for _, c in all do
		table.insert(legs, c.leg)
	end
	table.sort(legs)
	local r = Random.new(mix(seed, 13))
	for i = #legs, 2, -1 do
		local j = r:NextInteger(1, i)
		legs[i], legs[j] = legs[j], legs[i]
	end
	return table.find(legs, def.leg) ~= nil and (table.find(legs, def.leg) :: number) <= V.ChallengeCount
end
function V.challengeOn(def: any, all: { any }): boolean
	return V.challengeOnFor(refresh(), def, all)
end

function V.themeFor(seed: number): string
	if seed == 0 then
		return V.THEMES[1]
	end
	return V.THEMES[Random.new(mix(seed, 19)):NextInteger(1, #V.THEMES)]
end
function V.theme(): string
	return V.themeFor(refresh())
end

return V
