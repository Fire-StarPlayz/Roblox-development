--!strict
--[[
	MovementConfig - Central tuning for Pushy Penguins movement.
	All values are shared by client (prediction/feel) and server (plausibility checks).
	Cosmetics and purchases must NEVER modify these values.

	Measured (Milestone 1 lab, see DevDocs): walk 22 st/s, jump apex ~7.5 st,
	double jump +8 st, belly slide cap 70 st/s.
--]]

local MovementConfig = {
	-- Ground
	WALK_SPEED = 22,
	JUMP_HEIGHT = 7.5,

	-- Jump assists
	JUMP_BUFFER_TIME = 0.15, -- jump pressed this long before landing still fires on landing

	-- Belly slide
	SLIDE_ENTRY_BONUS = 12, -- added to current horizontal speed when the slide starts
	SLIDE_MIN_ENTRY_SPEED = 26, -- slide always starts at least this fast
	SLIDE_MAX_SPEED = 70,
	SLIDE_END_SPEED = 11, -- slide ends below this speed
	SLIDE_MIN_TIME = 0.35, -- slide cannot end from slowing down before this
	SLIDE_TURN_RATE = math.rad(150), -- rad/s steering while sliding (walking turns instantly)
	SLIDE_SLOPE_GRAVITY = 0.85, -- fraction of gravity converted to downhill acceleration
	SLIDE_UPHILL_GRAVITY = 0.3, -- fraction of gravity slowing you going uphill (gentler, keeps kickers fun)
	SLIDE_MAX_AIR_TIME = 1.25, -- slide converts to normal falling after this long airborne
	SLIDE_COOLDOWN = 0.3,
	SLIDE_FORCE_FACTOR = 2500, -- * assembly mass
	SLIDE_BONK_SPEED = 34, -- hitting a wall faster than this wobbles the penguin (Stun)

	-- Slide jump (jump out of a belly slide keeps momentum)
	SLIDE_JUMP_MIN_SPEED = 32,
	SLIDE_JUMP_MAX_SPEED = 58,

	-- Respawn / fall
	KILL_Y = -60, -- below this Y the penguin is returned to its checkpoint
}

return MovementConfig
