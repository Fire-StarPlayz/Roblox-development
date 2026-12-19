--!strict
--[[
	Achievements - definitions (server awards them in ProgressionService; UI lists them).
	Every achievement is earned through play only. reward = Snowflakes; unlock = cosmetic id or title.
--]]

export type Achievement = { id: string, name: string, description: string, reward: number, unlock: string?, hidden: boolean? }

local list: { Achievement } = {
	{ id = "FirstWaddle", name = "First Waddle", description = "Arrive in Penguin Village.", reward = 10 },
	{ id = "IceBreaker", name = "Ice Breaker", description = "Reach your first mountain checkpoint.", reward = 15 },
	{ id = "FoothillExplorer", name = "Foothill Explorer", description = "Complete the Snowy Foothills.", reward = 40, unlock = "Hat_Beanie" },
	{ id = "GlacierGlider", name = "Glacier Glider", description = "Complete Glacier Falls.", reward = 50, unlock = "Scarf_Ice" },
	{ id = "CrystalCollector", name = "Crystal Caver", description = "Complete the Crystal Caverns.", reward = 60, unlock = "Trail_Crystal" },
	{ id = "BlizzardSurvivor", name = "Blizzard Survivor", description = "Complete Blizzard Ridge.", reward = 70, unlock = "Goggles_Snow" },
	{ id = "PeakPerformer", name = "Peak Performer", description = "Complete the Frozen Peak.", reward = 80 },
	{ id = "KingOfTheMountain", name = "King of the Mountain", description = "Reach the Summit.", reward = 150, unlock = "Hat_SummitCrown" },
	{ id = "ParkourMaster", name = "Parkour Master", description = "Climb from the gate to the Summit in under 20 minutes.", reward = 200, unlock = "Trail_Aurora" },
	{ id = "MountainExplorer", name = "Mountain Explorer", description = "Reach the Summit 3 times.", reward = 100 },
	{ id = "GoldenFishCollector", name = "Golden Fish Collector", description = "Find all the Golden Fish on the mountain.", reward = 250, unlock = "Backpack_Fish" },
	{ id = "FirstRace", name = "First Race", description = "Finish a Penguin Rush race.", reward = 20 },
	{ id = "PhotoFinish", name = "Photo Finish", description = "Win a race by less than half a second.", reward = 60 },
	{ id = "PenguinChampion", name = "Penguin Champion", description = "Win 5 Penguin Rush races.", reward = 120, unlock = "Hat_ChampionCap" },
	{ id = "SlideSpecialist", name = "Slide Specialist", description = "Win a Slide Race.", reward = 60, unlock = "Trail_SlideSparkle" },
	{ id = "PerfectRun", name = "Perfect Run", description = "Finish a race without falling once.", reward = 50 },
	{ id = "PushyPenguin", name = "Pushy Penguin", description = "Bump 25 penguins (Bumper Rink or Pushy Race).", reward = 40, unlock = "BowTie_Red" },
	{ id = "Collector", name = "Fashion Flock", description = "Own 10 cosmetics.", reward = 50 },
	{ id = "CozyCocoa", name = "Cozy Cocoa", description = "Warm up with hot cocoa in the Snowflake Lodge.", reward = 15 },
}

local byId: { [string]: Achievement } = {}
for _, a in list do
	byId[a.id] = a
end

return { list = list, byId = byId }
