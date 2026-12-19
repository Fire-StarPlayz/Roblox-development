--[[
	Bootstrap - starts all Pushy Penguins server services in a fixed order.
	Add new services to SERVICE_ORDER; each module exposes start().
--]]

local Players = game:GetService("Players")

local services = script.Parent.Services

local SERVICE_ORDER = {
	"PlayerDataService",
	"CheckpointService",
	"MountainService",
	"RaceService",
	"BumpService",
	"ProgressionService",
	"CosmeticService",
	"AvalancheTravelService", -- portal to Pushy Penguins: Avalanche Rush (added 2026-12-18)
}

Players.RespawnTime = 1.5

for _, name in SERVICE_ORDER do
	local module = services:FindFirstChild(name)
	if not module then
		warn("[Bootstrap] Missing service", name)
		continue
	end
	local ok, err = pcall(function()
		require(module).start()
	end)
	if not ok then
		warn("[Bootstrap] Failed to start", name, err)
	end
end
