--!strict
--[[
	SlidePhysicsConfig - every tunable number of the downhill belly-slide controller.
	Units: studs, seconds, studs/s. Workspace.Gravity = 160 (same as Pushy Penguins).
	Values marked (measured) were checked in a Studio playtest; see DevDocs.
--]]

local Config = {
	-- Downhill acceleration: a = g * sin(slope) * SlopeGravityScale * surface.accel
	SlopeGravityScale = 0.9,
	-- Air/snow drag (quadratic): a = -Drag * v^2. Sets a natural terminal speed on long slopes.
	Drag = 0.0065,
	SurfaceFrictionScale = 0.6, -- multiplier on SurfaceDefinitions.slideDecel while on a downhill run
	BoostPadSpeed = 18, -- default speed added by a BoostPad (attribute Boost overrides)
	BoostDuration = 1.4,
	SnowPileSlow = 0.3, -- fraction of speed lost passing through a soft snow pile

	MinCourseSpeed = 20, -- anti-stall: below this on a course, gently push along the course flow
	AutoPushAccel = 16,
	MaxSpeed = 78, -- normal cap (soft: excess bleeds off at OverCapDecel)
	MaxBoostSpeed = 100,
	OverCapDecel = 40,
	StartSpeed = 26, -- speed given when the slide starts at the gate

	-- Steering (degrees of heading change per second). Faster = slightly less turn rate.
	TurnRateLow = 120,
	TurnRateHigh = 78,
	TurnSpeedRef = 70, -- speed at which TurnRateHigh applies
	SteerSmoothing = 10, -- how fast steering input ramps (1/s)
	CarveSpeedLoss = 0.06, -- fraction of speed per second lost while turning at full lock
	-- Traction: how quickly velocity direction follows the heading (1/s). Surface multiplies this.
	Traction = 7,
	-- Course assist: with little steering input, heading eases toward the course flow so
	-- casual players follow curves (bobsled feel). Never overrides active steering.
	AssistAngle = 12, -- degrees off the flow before assist starts
	AssistRate = 60, -- deg/s at zero input (measured: 40 was too weak for the 84-radius banked turn at ~78 st/s)
	AutoAlignRate = 25, -- deg/s heading drift back toward course flow when facing > AutoAlignAngle away
	AutoAlignAngle = 75,

	BrakeDecel = 42,
	BrakeMinSpeed = 6, -- braking never fully stops you on a course

	JumpVelocity = 44, -- up-velocity added on jump (apex ~6 studs at g=160)
	JumpCooldown = 0.35,
	JumpBuffer = 0.15, -- press shortly before landing still jumps
	CoyoteTime = 0.15,
	AirSteerScale = 0.45,
	AirMaxTurn = 60, -- deg/s

	-- Ground following
	RideHeight = 1.55, -- root centre above ground (root half-height 1.3 + 0.25 hover)
	SnapDistance = 1.6, -- extra distance below RideHeight that still counts as grounded
	HoverStiffness = 18,
	MaxStickVelocity = 30,
	MaxGroundAngle = 55, -- steeper than this = wall
	NormalSmoothing = 14,

	-- Collisions & recovery
	BumpSpeedLoss = 24, -- sudden loss of this much speed in one step = Bumped (hard obstacles only)
	-- per-step speed loss above this counts as a contact; surface contacts get the speed back
	SeamLossTolerance = 2,
	BumpDuration = 0.55,
	RecoverDuration = 0.35,
	LandingDuration = 0.18,
	StuckSpeed = 5,
	StuckNudgeTime = 1.0, -- seconds slow before reorient + push
	StuckRelocateTime = 3.5, -- seconds slow before moving to last recovery point
	RecoveryProtection = 1.5,
	SoftEdgeMargin = 3.5, -- studs from a SoftEdges piece's edge where outward speed is cancelled
	DeflectSpeed = 16, -- minimum speed kept after bumping a solid obstacle (slides along it)
	LandingFeedbackAirtime = 0.55, -- seconds of no-bump after a relocation
	FallBelowRecovery = 60, -- studs below the last recovery point = out of bounds

	-- Starting / finishing
	StartDiveTime = 0.35,
	FinishDecel = 30,
}

return table.freeze(Config)
