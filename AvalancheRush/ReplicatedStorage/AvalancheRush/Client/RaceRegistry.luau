--!strict
-- Client-side shared race state (NPC sliders publish here; RaceHUD reads it).
export type NpcEntry = { name: string, color: Color3, dist: number, finishClock: number? }
local RaceRegistry = {
	npcs = {} :: { NpcEntry },
	myFinishClock = nil :: number?,
	myDist = nil :: number?,
}
return RaceRegistry
