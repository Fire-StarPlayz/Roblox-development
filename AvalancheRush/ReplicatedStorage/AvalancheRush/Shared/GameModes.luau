--!strict
--[[
	GameModes (shared) - Milestone 11. One table per mode; the server picks a mode for each race round
	and publishes it as Workspace.RoundMode (replicated, so the Server Authority simulation reads the
	same value on server and client). Practice runs always use Rush rules.
	Fields:
	  boostMul   - multiplier on boost pad speed and duration (Speed Slide)
	  speedMul   - multiplier on the speed caps (MaxSpeed / MaxBoostSpeed) for racers in this round
	  bumpMul    - multiplier on obstacle knockback strength (Mayhem = more playful bounces; the
	               recovery rules - Bumped wobble, protection time - are unchanged, so it stays fair)
	  keepAll    - every optional obstacle is present (Mayhem: fuller obstacle fields)
	  keepMul    - multiplier on the keep chance of precision obstacles (Speed Slide: fewer)
	  periodMul  - multiplier on obstacle cycle times (< 1 = faster moving obstacles)
	  flakeMul   - multiplier on Flow points from snowflakes and rings (Crystal Rush)
	  rankBy     - "time" (finish order) or "flow" (finishers ranked by Flow Score: Crystal Rush)
	  fixedSeed  - always the fallback course layout (Time Trial: comparable records)
	  records    - results go to per-mode personal bests (+ the Time Trial global board)
	  future     - defined but not playable yet (Endless Descent)
]]

local Workspace = game:GetService("Workspace")

local GameModes = {}

local DEFAULTS = { boostMul = 1, speedMul = 1, bumpMul = 1, keepAll = false, keepMul = 1, periodMul = 1, flakeMul = 1, rankBy = "time", fixedSeed = false, records = true, future = false }

GameModes.Modes = {
	Rush = { id = "Rush", name = "Avalanche Rush", blurb = "The classic downhill race." },
	Mayhem = { id = "Mayhem", name = "Penguin Mayhem", blurb = "Every obstacle out, bigger bounces!",
		bumpMul = 1.35, keepAll = true, periodMul = 0.85 },
	Speed = { id = "Speed", name = "Speed Slide", blurb = "Faster slopes, fewer tricky obstacles.",
		speedMul = 1.15, keepMul = 0.6, boostMul = 1.35 },
	Crystal = { id = "Crystal", name = "Crystal Rush", blurb = "Triple snowflake points - best Flow wins!",
		flakeMul = 3, rankBy = "flow" },
	TimeTrial = { id = "TimeTrial", name = "Time Trial", blurb = "Same course every time. Beat your best!",
		fixedSeed = true },
	Endless = { id = "Endless", name = "Endless Descent", blurb = "Coming later: an endless mountain.", future = true },
}
for _, m in GameModes.Modes do
	for k, v in DEFAULTS do
		if (m :: any)[k] == nil then
			(m :: any)[k] = v
		end
	end
end

-- race rounds cycle through this list (Endless is not in it until it exists)
GameModes.ROTATION = { "Rush", "Speed", "Crystal", "Rush", "Mayhem", "TimeTrial" }

function GameModes.currentId(): string
	local id = Workspace:GetAttribute("RoundMode")
	return if type(id) == "string" and GameModes.Modes[id] then id else "Rush"
end
-- M12 private server tweaks (Workspace PS_Interaction / PS_Obstacles, set by PrivateServerService)
local BUMP = { Gentle = 0.6, Bouncy = 1.3 }
local KEEP = { Light = 0.5 }
local tweaked: { [string]: any } = {}
function GameModes.currentKey(): string
	local i = Workspace:GetAttribute("PS_Interaction")
	local o = Workspace:GetAttribute("PS_Obstacles")
	return GameModes.currentId() .. "|" .. tostring(i or "Normal") .. "|" .. tostring(o or "Normal")
end
function GameModes.current(): any
	local base = GameModes.Modes[GameModes.currentId()]
	local i = Workspace:GetAttribute("PS_Interaction")
	local o = Workspace:GetAttribute("PS_Obstacles")
	if (i == nil or i == "Normal") and (o == nil or o == "Normal") then
		return base
	end
	local key = GameModes.currentKey()
	local t = tweaked[key]
	if not t then
		t = table.clone(base)
		t.bumpMul *= (BUMP :: any)[i] or 1
		t.keepMul *= (KEEP :: any)[o] or 1
		if o == "Full" then
			t.keepAll = true
		elseif o == "Light" then
			t.keepAll = false
		end
		tweaked[key] = t
	end
	return t
end
-- rules for one player: round rules only while they are in the race, else Rush
function GameModes.forPlayer(player: Player?): any
	if player and player:GetAttribute("InRace") == true then
		return GameModes.current()
	end
	return GameModes.Modes.Rush
end

-- rules for a mode id, with this server's private-server tweaks when it is the current round's mode
function GameModes.resolve(modeId: string?): any
	if modeId == nil or modeId == GameModes.currentId() then
		return GameModes.current()
	end
	return GameModes.Modes[modeId] or GameModes.Modes.Rush
end

return GameModes
