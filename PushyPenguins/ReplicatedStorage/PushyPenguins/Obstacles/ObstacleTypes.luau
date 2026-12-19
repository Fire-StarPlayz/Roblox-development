--!strict
--[[
	ObstacleTypes - registry of obstacle type modules (ReplicatedStorage.PushyPenguins.Obstacles.Types).
	An obstacle is a Model tagged "Obstacle" with attribute ObstacleType = <type name>, plus the
	type's parameters as attributes (see each type's defaults).
--]]

local Kinematics = require(script.Parent.Kinematics)

local ObstacleTypes = {}
local registry: { [string]: any } = {}

for _, module in script.Parent.Types:GetChildren() do
	if module:IsA("ModuleScript") then
		registry[module.Name] = require(module) :: any
	end
end

function ObstacleTypes.get(name: string): any
	return registry[name]
end

function ObstacleTypes.all(): { [string]: any }
	return registry
end

-- Build runtime state for a model; returns (typeModule, state) or nil + reason
function ObstacleTypes.create(model: Model, isClient: boolean): (any, any)
	local typeName = model:GetAttribute("ObstacleType")
	if type(typeName) ~= "string" then
		return nil, "missing ObstacleType attribute"
	end
	local typeModule = registry[typeName]
	if not typeModule then
		return nil, "unknown ObstacleType " .. typeName
	end
	if not Kinematics.getMover(model) then
		return nil, "no PrimaryPart/Mover"
	end
	local params = Kinematics.readParams(model, typeModule.defaults)
	return typeModule, typeModule.setup(model, params, isClient)
end

return ObstacleTypes
