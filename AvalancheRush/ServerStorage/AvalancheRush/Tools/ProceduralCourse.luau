--!strict
--[[
	ProceduralCourse (edit-time tool) - Milestone 7: procedural slide segment framework.

	Assembles a CourseBuilder definition from handcrafted SEGMENT templates with a seeded Random.
	Each template rolls its own parameters inside ranges that already meet the course geometry
	standards (width >= 54, turns <= 45 deg over >= 210 studs, always downhill, centre line free).
	Connectors: every segment has an entry/exit (width, pitch, heading); consecutive segments must
	match within CONNECT rules or the next one is re-rolled (up to 8 tries, then a plain Slope - the
	safe fallback segment that connects to anything).

	  local P = require(game.ServerStorage.AvalancheRush.Tools.ProceduralCourse:Clone())
	  local def, connectors = P.generate(seed, legCount)   -- definition only
	  print(P.test({ 11, 22, 33 }))                        -- build + validate + clean up each seed
	Generated courses are built high above the flagship mountain (startY 6000) and removed after the
	test. Nothing here touches the live Great Avalanche.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local P = {}

P.CONNECT = {
	MaxWidthStep = 16, -- studs between consecutive segment widths
	MaxPitchStep = 5, -- degrees between consecutive segment pitches
	MaxHeading = 80, -- |accumulated yaw| so the course never curls back into itself
}

local THEMES = {
	{ surface = "PackedSnow", scenery = "summit" },
	{ surface = "Snow", scenery = "valley" },
	{ surface = "RoughIce", scenery = "glacier" },
	{ surface = "Snow", scenery = "forest" },
}

local function range(r: Random, a: number, b: number): number
	return a + (b - a) * r:NextNumber()
end
local function pick<T>(r: Random, list: { T }): T
	return list[r:NextInteger(1, #list)]
end

-- SEGMENTS: name -> builder(r, turnSign) returning a CourseBuilder leg
P.SEGMENTS = {
	Slope = function(r)
		return { kind = "Slope", length = range(r, 180, 250), yaw = range(r, -12, 12), pitch = -range(r, 10, 13), width = range(r, 60, 68),
			pads = if r:NextNumber() < 0.5 then { { at = 140, lateral = pick(r, { -12, 0, 12 }) } } else nil }
	end,
	Turn = function(r, sign)
		return { kind = "Turn", length = range(r, 210, 250), yaw = sign * range(r, 30, 45), pitch = -range(r, 8, 10), bank = range(r, 10, 15), width = range(r, 56, 62) }
	end,
	Jump = function(r)
		return { kind = "Jump", length = range(r, 170, 200), yaw = 0, pitch = -range(r, 12, 14), width = range(r, 58, 62),
			kickers = { { at = range(r, 60, 90), size = "small" } } }
	end,
	Rollers = function(r)
		local obs = {}
		for i = 1, r:NextInteger(1, 3) do
			table.insert(obs, { at = 20 + i * 30, kind = "Roller", length = 140, lateral = pick(r, { -14, 0, 14 }), Period = range(r, 5.5, 7), Weave = range(r, 4, 14), Phase = range(r, 0, 4) })
		end
		return { kind = "Obstacles", length = range(r, 250, 280), yaw = 0, pitch = -range(r, 11, 13), width = range(r, 68, 72), obstacles = obs }
	end,
	Hazards = function(r)
		local obs = {
			{ at = 50, kind = "Slider", Amplitude = range(r, 13, 15), Period = range(r, 3.3, 3.8) },
			-- >= 45 studs after the mid-leg recovery point (legs > 200 get one at ~half length)
			{ at = 172, kind = "Slider", Amplitude = range(r, 13, 15), Period = range(r, 3.3, 3.8), Phase = 1.7 },
		}
		if r:NextNumber() < 0.5 then
			obs[2] = { at = 80, kind = "Popper", lateral = pick(r, { -12, 12 }), width = 16, Phase = range(r, 0, 3) }
		end
		return { kind = "Hazards", length = range(r, 220, 240), yaw = 0, pitch = -range(r, 9, 11), width = range(r, 56, 60), obstacles = obs }
	end,
	Rings = function(r)
		return { kind = "Rings", length = range(r, 200, 220), yaw = range(r, -15, 15), pitch = -range(r, 11, 13), width = range(r, 56, 58),
			rings = { { at = 50 }, { at = 110, lateral = -10 }, { at = 170, lateral = 10 } } }
	end,
	Split = function(r)
		local side = pick(r, { -1, 1 })
		return { kind = "Split", length = range(r, 240, 260), yaw = 0, pitch = -range(r, 9, 11), width = 76,
			islands = { { at = 40, length = 180, lateral = side * 21, half = 4.5 } }, pads = { { at = 120, lateral = side * 30 } } }
	end,
	Tunnel = function(r)
		return { kind = "Tunnel", length = range(r, 180, 220), yaw = range(r, -20, 20), pitch = -range(r, 9, 11), width = 56, tunnel = pick(r, { "ice", "crystal" }) }
	end,
}
P.ORDER = { "Slope", "Turn", "Jump", "Rollers", "Hazards", "Rings", "Split", "Tunnel" }

local function connects(prev, nxt, heading: number): (boolean, string?)
	if math.abs(nxt.width - prev.width) > P.CONNECT.MaxWidthStep then
		return false, "width"
	end
	if math.abs(nxt.pitch - prev.pitch) > P.CONNECT.MaxPitchStep then
		return false, "pitch"
	end
	if math.abs(heading + nxt.yaw) > P.CONNECT.MaxHeading then
		return false, "heading"
	end
	if prev.kind == nxt.kind and nxt.kind ~= "Slope" and nxt.kind ~= "Turn" then
		return false, "repeat"
	end
	return true, nil
end

function P.generate(seed: number, legCount: number?): (any, { any })
	local r = Random.new(seed)
	local theme = pick(r, THEMES)
	local n = legCount or 10
	local def = {
		id = "Proc_" .. seed, name = "Generated " .. seed, step = 8, scale = 1, startY = 6000, startWidth = 64,
		finishPlaza = 60, village = false, mountains = false, legs = {}, seed = seed,
	}
	local connectors = {}
	local heading = 0
	local prev = { kind = "Start", width = 64, pitch = -10 }
	local rerolls = 0
	for i = 1, n do
		local leg
		if i == 1 then
			leg = P.SEGMENTS.Slope(r)
			leg.yaw = 0
		elseif i == n then
			leg = { kind = "Slope", length = 160, yaw = 0, pitch = -7, width = 60 } -- finish sprint
		else
			for try = 1, 8 do
				local name = pick(r, P.ORDER)
				local sign = if heading > 0 then -1 elseif heading < 0 then 1 else pick(r, { -1, 1 })
				local cand = P.SEGMENTS[name](r, sign)
				if connects(prev, cand, heading) then
					leg = cand
					break
				end
				rerolls += 1
			end
			leg = leg or { kind = "Slope", length = 200, yaw = 0, pitch = prev.pitch, width = prev.width } -- safe fallback segment
		end
		leg.name = string.format("%s %d", leg.kind, i)
		leg.region = "Generated"
		leg.surface = theme.surface
		leg.scenery = theme.scenery
		leg.transition = leg.transition or 32
		leg.bank = leg.bank or 0
		if leg.berms == nil then
			leg.berms = true
		end
		heading += leg.yaw
		table.insert(connectors, { leg = i, kind = leg.kind, entryWidth = prev.width, exitWidth = leg.width, entryPitch = prev.pitch, exitPitch = leg.pitch, heading = heading })
		table.insert(def.legs, leg)
		prev = leg
	end
	def.rerolls = rerolls
	return def, connectors
end

-- Build + validate + clean up each seed. Returns a report string.
function P.test(seeds: { number }, legCount: number?): string
	local tools = game:GetService("ServerStorage").AvalancheRush.Tools -- (script may be a parentless clone)
	local Builder = require(tools.CourseBuilder:Clone()) :: any
	local Validator = require(tools.CourseValidator:Clone()) :: any
	local lines = {}
	for _, seed in seeds do
		local def = P.generate(seed, legCount)
		local kinds = {}
		for _, l in def.legs do
			table.insert(kinds, l.kind)
		end
		local ok, res = pcall(Builder.build, def)
		local model = workspace:FindFirstChild("World") and (workspace :: any).World:FindFirstChild(def.id)
		if ok and model then
			local report = Validator.validate(model)
			table.insert(lines, string.format("seed %d [%s] rerolls=%d parts=%s clashes=%s\n  %s", seed, table.concat(kinds, ","), def.rerolls, tostring(res.parts), tostring(res.clashes), tostring(report)))
		else
			table.insert(lines, string.format("seed %d BUILD FAILED: %s", seed, tostring(res)))
		end
		if model then
			model:Destroy()
		end
		local data = ReplicatedStorage.AvalancheRush.Courses:FindFirstChild(def.id)
		if data then
			data:Destroy()
		end
		task.wait()
	end
	return table.concat(lines, "\n")
end

return P
