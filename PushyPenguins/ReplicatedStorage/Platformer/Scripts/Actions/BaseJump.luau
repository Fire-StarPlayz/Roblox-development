--[[
	BaseJump - One of the two main 'entry point' actions. Selects the type of jump to perform
	based on the character's current state.
--]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Constants = require(ReplicatedStorage.Platformer.Constants)
local MovementConfig = require(ReplicatedStorage.PushyPenguins.Config.MovementConfig)

local Action = {}

function Action.perform(characterController)
	-- The character can't do anything while stunned or recovering
	local action = characterController:getAction()
	if action == "Stun" or action == "Recover" then
		return
	end

	local timeSinceGroundedForSlide = characterController:getTimeSinceGrounded()

	-- Pushy Penguins: jumping out of a belly slide launches forward, keeping slide momentum
	if action == "BellySlide" and timeSinceGroundedForSlide <= Constants.JUMP_COYOTE_TIME then
		local v = characterController.root.AssemblyLinearVelocity
		local speed = Vector3.new(v.X, 0, v.Z).Magnitude
		speed = math.clamp(speed, MovementConfig.SLIDE_JUMP_MIN_SPEED, MovementConfig.SLIDE_JUMP_MAX_SPEED)
		characterController:performAction("LongJump", speed)
		return
	end

	-- If the character just started rolling, put them into a long jump
	local timeSinceLastRoll = characterController:getTimeSinceAction("Roll")

	if timeSinceLastRoll <= Constants.LONG_JUMP_WINDOW then
		characterController:performAction("LongJump")
	else
		local canJump = characterController:isGrounded()
			or characterController:isSwimming()
			or characterController:isClimbing()
		-- Allow the character to still initiate a normal jump right after they've stopped being grounded.
		-- This makes jumping off the edges of platforms feel more responsive.
		local timeSinceGrounded = characterController:getTimeSinceGrounded()
		local canCoyoteJump = timeSinceGrounded <= Constants.JUMP_COYOTE_TIME

		if canJump or canCoyoteJump then
			characterController:performAction("Jump")
		elseif characterController.character:GetAttribute(Constants.CAN_DOUBLE_JUMP_ATTRIBUTE) then
			characterController:performAction("DoubleJump")
		else
			-- No jump available right now: remember the press so it fires on landing
			characterController:bufferJump()
		end
	end
end

return Action
