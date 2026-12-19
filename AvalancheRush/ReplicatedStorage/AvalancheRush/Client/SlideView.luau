--!strict
--[[
	SlideView (client helper, Server Authority). Reads a penguin's slide state straight from the
	simulation's attributes on its HumanoidRootPart (State, Steer, Brake, Emote).
	Never copy these onto the character from the client: under Server Authority the predicted
	character is reset to the server's copy on every correction, so client-written character
	attributes flicker to nil (M4 bug: NPCs missed run starts, HUD showed lobby hints mid-run).
]]
local SlideView = {}

local function root(character: Model?): BasePart?
	return character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
end

local localPlayer = game:GetService("Players").LocalPlayer

function SlideView.state(character: Model?): string
	local r = root(character)
	local s = r and r:GetAttribute("State")
	-- other players: the server bridge's character attribute is the reliable copy (2026-12-18)
	if character and (typeof(s) ~= "string" or (localPlayer and character ~= localPlayer.Character)) then
		local rep = character:GetAttribute("ReplicatedSlideState")
		if typeof(rep) == "string" then
			s = rep
		end
	end
	return if typeof(s) == "string" then s else "LobbyIdle"
end

function SlideView.steer(character: Model?): number
	local r = root(character)
	local v = r and r:GetAttribute("Steer")
	return if typeof(v) == "number" then v else 0
end

function SlideView.braking(character: Model?): boolean
	local r = root(character)
	return r ~= nil and r:GetAttribute("Brake") == true
end

-- "Celebrate" while the finish celebration runs, else any emote attribute set by the server
function SlideView.emote(character: Model?): string?
	local r = root(character)
	local untilT = r and r:GetAttribute("Emote")
	if typeof(untilT) == "number" and time() < untilT then
		return "Celebrate"
	end
	local e = character and character:GetAttribute("emote")
	return if typeof(e) == "string" and e ~= "Celebrate" then e else nil
end

return SlideView
