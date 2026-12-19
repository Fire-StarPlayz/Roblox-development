--!strict
--[[
	DayNightService (server, cosmetic) - day/night cycle (added 2026-12-18, owner request).
	* One cycle = CYCLE seconds: ~68% day (sun from 7:00 to 17:54), then dusk, a ~4-5 minute night and dawn.
	* Drives Lighting.ClockTime (replicated) in small steps and publishes Workspace attribute NightAmount
	  (0 = full day, 1 = full night). Client.ObstacleVisibility uses it to switch looks:
	  day = solid, darker obstacles with dark outlines and non-glowing rainbow stripes;
	  night = glowing neon course and bright obstacle outlines.
	* RoundVariationService themes keep their tints/haze but no longer set ClockTime while this runs
	  (Workspace attribute DayNightCycle = true).
	* Private servers: the owner can pick Day & night / Always day / Always night (Workspace PS_Time).
	* Gameplay is unaffected (obstacles, hit volumes and timing are identical day and night).
]]

local Lighting = game:GetService("Lighting")
local RunService = game:GetService("RunService")

local DayNightService = {}
DayNightService.CYCLE = 16 * 60 -- seconds for a full day + night
local DAY_SHARE = 0.68
local SUNRISE, SUNSET = 7.0, 17.9 -- clock range covered by the day part
local STEP = 0.25

local function smooth(x: number): number
	x = math.clamp(x, 0, 1)
	return x * x * (3 - 2 * x)
end

-- p in [0,1) -> clock hours
function DayNightService.clockFor(p: number): number
	if p < DAY_SHARE then
		return SUNRISE + (SUNSET - SUNRISE) * (p / DAY_SHARE)
	end
	local nightLen = 24 - (SUNSET - SUNRISE)
	return (SUNSET + nightLen * ((p - DAY_SHARE) / (1 - DAY_SHARE))) % 24
end

-- clock hours -> 0 (day) .. 1 (night); dusk 17.6-18.6, dawn 5.4-6.4
function DayNightService.nightFor(clock: number): number
	if clock >= 12 then
		return smooth((clock - 17.6) / 1.0)
	end
	return 1 - smooth((clock - 5.4) / 1.0)
end

function DayNightService.start()
	workspace:SetAttribute("DayNightCycle", true)
	local offset = 0.08 -- servers start in the morning
	local acc = STEP
	local lastNight = -1
	RunService.Heartbeat:Connect(function(dt)
		acc += dt
		if acc < STEP then
			return
		end
		acc = 0
		-- Studio test hook: Workspace attribute TestClock (hours) pins the time of day
		local pinned = if RunService:IsStudio() then workspace:GetAttribute("TestClock") else nil
		-- private server owner choice (PrivateServerService, Workspace attr PS_Time)
		local ps = workspace:GetAttribute("PS_Time")
		if typeof(pinned) ~= "number" then
			if ps == "Day" then
				pinned = 13.5
			elseif ps == "Night" then
				pinned = 0.5
			end
		end
		local clock = if typeof(pinned) == "number" then pinned else DayNightService.clockFor((time() / DayNightService.CYCLE + offset) % 1)
		Lighting.ClockTime = clock
		local night = math.floor(DayNightService.nightFor(clock) * 50 + 0.5) / 50
		if night ~= lastNight then
			lastNight = night
			workspace:SetAttribute("NightAmount", night)
		end
	end)
end

return DayNightService
