--[[
	UIScaler (RunContext = Client) - keeps the big panels on-screen on phones / small windows.
	Each named panel gets a UIScale that only SHRINKS it when its natural size would overflow the
	viewport (never enlarges, never below 0.55 so text stays readable).
--]]
local Players = game:GetService("Players")
local player = Players.LocalPlayer
local gui = player:WaitForChild("PlayerGui")
local camera = workspace.CurrentCamera

local PANELS = {
	Boutique = true, AchievementsPanel = true, SettingsPanel = true, LiftPanel = true,
	RaceResults = true, TutorialHint = true,
}
local tracked: { [GuiObject]: UIScale } = {}

local function update(panel: GuiObject, s: UIScale)
	local v = camera.ViewportSize
	local natural = panel.AbsoluteSize / math.max(s.Scale, 0.01)
	if natural.X < 1 or natural.Y < 1 then return end
	s.Scale = math.clamp(math.min(1, (v.X * 0.94) / natural.X, (v.Y * 0.86) / natural.Y), 0.55, 1)
end

local function attach(inst: Instance)
	if PANELS[inst.Name] and inst:IsA("GuiObject") and not tracked[inst] then
		local s = Instance.new("UIScale")
		s.Name = "AutoScale"
		s.Parent = inst
		tracked[inst] = s
		inst:GetPropertyChangedSignal("Visible"):Connect(function()
			if inst.Visible then task.defer(update, inst, s) end
		end)
		inst.AncestryChanged:Connect(function() if not inst:IsDescendantOf(game) then tracked[inst] = nil end end)
		task.defer(update, inst, s)
	end
end

for _, d in gui:GetDescendants() do attach(d) end
gui.DescendantAdded:Connect(attach)
camera:GetPropertyChangedSignal("ViewportSize"):Connect(function()
	for panel, s in tracked do update(panel, s) end
end)
