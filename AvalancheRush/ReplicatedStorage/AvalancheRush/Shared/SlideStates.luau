--!strict
-- Movement state machine names, shared by client controller, animation and server validation.
local SlideStates = {
	LobbyIdle = "LobbyIdle",
	Waddling = "Waddling",
	StartingSlide = "StartingSlide",
	Sliding = "Sliding",
	Airborne = "Airborne",
	Landing = "Landing",
	Boosting = "Boosting",
	Bumped = "Bumped",
	Recovering = "Recovering",
	Finishing = "Finishing",
	Spectating = "Spectating",
}

-- States in which the belly-slide controller owns the character
local SLIDE_CONTROLLED = {
	StartingSlide = true, Sliding = true, Airborne = true, Landing = true, Boosting = true,
	Bumped = true, Recovering = true, Finishing = true,
}

local M = {}
M.States = table.freeze(SlideStates)
function M.isValid(name: any): boolean
	return type(name) == "string" and SlideStates[name] ~= nil
end
function M.isSlideControlled(name: string): boolean
	return SLIDE_CONTROLLED[name] == true
end
return M
