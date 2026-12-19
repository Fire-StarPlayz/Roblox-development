--!strict
--[[
	ObstacleDefinitions - difficulty standards and the segment library catalogue.

	Standards come from MEASURED penguin movement (Milestone 1 lab):
	  single jump: apex 7.6 studs, ~13 studs across at walk speed (12 = max, 10 = comfortable)
	  double jump: +8 studs height, ~16+ studs across
	  step-up without jumping: 1 stud
	maxGap/maxRise = largest edge-to-edge gap / height difference between consecutive route
	surfaces. minWindow = shortest acceptable timing window (seconds) for moving/cycling obstacles.
	maxMoverSpeed = fastest a ridable platform may move (studs/s).

	Segments: every prefab in ServerStorage.PushyPenguins.ObstacleTemplates is listed here.
	A segment has Entry/Exit attachments (connectors, facing travel direction), route surfaces
	with a numeric "Step" attribute, and attributes copied from this table.
--]]

export type Standard = { maxGap: number, maxRise: number, minPlatform: number, minWindow: number, maxMoverSpeed: number, doubleJump: boolean }
export type SegmentInfo = {
	difficulty: string,
	mechanics: { string },
	hazards: { string },
	raceCompatible: boolean,
	checkpointCompatible: boolean,
	theme: string,
	estimatedTime: number,
	description: string,
}

local ObstacleDefinitions = {}

ObstacleDefinitions.DifficultyOrder = { "Beginner", "Easy", "Intermediate", "Advanced", "Expert" }

ObstacleDefinitions.Standards = {
	Beginner = { maxGap = 8, maxRise = 3, minPlatform = 8, minWindow = 2.0, maxMoverSpeed = 8, doubleJump = false },
	Easy = { maxGap = 10, maxRise = 4, minPlatform = 7, minWindow = 1.5, maxMoverSpeed = 12, doubleJump = false },
	Intermediate = { maxGap = 12, maxRise = 5, minPlatform = 6, minWindow = 1.0, maxMoverSpeed = 16, doubleJump = false },
	Advanced = { maxGap = 16, maxRise = 11, minPlatform = 5, minWindow = 0.6, maxMoverSpeed = 20, doubleJump = true },
	Expert = { maxGap = 18, maxRise = 13, minPlatform = 4, minWindow = 0.4, maxMoverSpeed = 24, doubleJump = true },
} :: { [string]: Standard }

ObstacleDefinitions.Segments = {
	SnowySteppingStones = { difficulty = "Beginner", mechanics = { "jump" }, hazards = {}, raceCompatible = true, checkpointCompatible = true, theme = "Foothills", estimatedTime = 6, description = "Wide snowy stones with small gaps." },
	BalanceBeams = { difficulty = "Easy", mechanics = { "balance" }, hazards = {}, raceCompatible = true, checkpointCompatible = true, theme = "Foothills", estimatedTime = 7, description = "Zig-zag wooden beams over a drop." },
	TimedGates = { difficulty = "Easy", mechanics = { "timing" }, hazards = { "gate" }, raceCompatible = true, checkpointCompatible = true, theme = "Lodge", estimatedTime = 7, description = "Wooden gates lift and drop on a fixed rhythm." },
	MovingIcePlatforms = { difficulty = "Easy", mechanics = { "jump", "timing", "riding" }, hazards = {}, raceCompatible = true, checkpointCompatible = true, theme = "Glacier", estimatedTime = 8, description = "Two ice floes slide side to side across the path." },
	FloatingGlacierBlocks = { difficulty = "Easy", mechanics = { "jump" }, hazards = {}, raceCompatible = true, checkpointCompatible = true, theme = "Glacier", estimatedTime = 7, description = "Bobbing glacier blocks." },
	RotatingIceDisks = { difficulty = "Easy", mechanics = { "jump", "riding" }, hazards = {}, raceCompatible = true, checkpointCompatible = true, theme = "Glacier", estimatedTime = 8, description = "Two slowly spinning ice disks." },
	SlideSprint = { difficulty = "Easy", mechanics = { "slide", "jump" }, hazards = {}, raceCompatible = true, checkpointCompatible = true, theme = "Glacier", estimatedTime = 5, description = "Downhill ice run into a small launch gap." },
	TiltingIce = { difficulty = "Intermediate", mechanics = { "jump", "balance" }, hazards = {}, raceCompatible = true, checkpointCompatible = true, theme = "Glacier", estimatedTime = 8, description = "See-saw ice platforms." },
	AlternatingPlatforms = { difficulty = "Intermediate", mechanics = { "jump", "timing" }, hazards = {}, raceCompatible = true, checkpointCompatible = true, theme = "Crystal", estimatedTime = 9, description = "Two sets of crystal pads take turns existing." },
	DisappearingPath = { difficulty = "Intermediate", mechanics = { "timing", "speed" }, hazards = {}, raceCompatible = true, checkpointCompatible = true, theme = "Crystal", estimatedTime = 7, description = "A rolling wave of vanishing crystal tiles - keep moving!" },
	SnowballSlalom = { difficulty = "Intermediate", mechanics = { "timing" }, hazards = { "snowball" }, raceCompatible = true, checkpointCompatible = true, theme = "Blizzard", estimatedTime = 8, description = "Rolling snowballs cross the path in two lanes." },
	SwingingSnowballs = { difficulty = "Intermediate", mechanics = { "timing", "balance" }, hazards = { "snowball" }, raceCompatible = true, checkpointCompatible = true, theme = "Blizzard", estimatedTime = 9, description = "Giant snowballs swing across a narrow bridge." },
	RotatingBeams = { difficulty = "Intermediate", mechanics = { "jump", "timing" }, hazards = { "beam" }, raceCompatible = true, checkpointCompatible = true, theme = "Lodge", estimatedTime = 8, description = "A low log sweeper - hop over it." },
	IcicleCorridor = { difficulty = "Intermediate", mechanics = { "timing" }, hazards = { "icicle" }, raceCompatible = true, checkpointCompatible = true, theme = "Crystal", estimatedTime = 9, description = "Icicles shake, then drop. Watch the floor markers." },
	WindBridge = { difficulty = "Advanced", mechanics = { "timing", "balance" }, hazards = { "wind" }, raceCompatible = true, checkpointCompatible = true, theme = "Blizzard", estimatedTime = 10, description = "Narrow bridge with predictable side gusts." },
	RotatingLogs = { difficulty = "Advanced", mechanics = { "balance" }, hazards = {}, raceCompatible = true, checkpointCompatible = true, theme = "Lodge", estimatedTime = 9, description = "Spinning logs push you sideways." },
	GaleSteps = { difficulty = "Advanced", mechanics = { "jump", "timing" }, hazards = { "wind" }, raceCompatible = true, checkpointCompatible = true, theme = "Peak", estimatedTime = 12, description = "Small pads, crosswinds from alternating sides. Hide behind the ice walls." },
	UpdraftLeap = { difficulty = "Advanced", mechanics = { "jump", "updraft" }, hazards = { "wind" }, raceCompatible = false, checkpointCompatible = true, theme = "Peak", estimatedTime = 12, description = "Snow vents launch you up to floating ledges; the second vent gusts." },
	CrumbleRun = { difficulty = "Advanced", mechanics = { "speed", "jump" }, hazards = { "wind" }, raceCompatible = true, checkpointCompatible = true, theme = "Peak", estimatedTime = 9, description = "Cracked ice breaks a moment after you land, into a pulsing headwind." },
	WeathervaneSpin = { difficulty = "Expert", mechanics = { "jump", "timing" }, hazards = { "wind" }, raceCompatible = true, checkpointCompatible = true, theme = "Peak", estimatedTime = 12, description = "A wind that sweeps around like a clock hand. The arrow shows where it blows." },
} :: { [string]: SegmentInfo }

function ObstacleDefinitions.getStandard(difficulty: string): Standard
	return ObstacleDefinitions.Standards[difficulty] or ObstacleDefinitions.Standards.Intermediate
end

return ObstacleDefinitions
