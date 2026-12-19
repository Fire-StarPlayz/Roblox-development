--!strict
--[[
	UISettings (client module) - Milestone 9. One place for display / accessibility settings.
	Source of truth: the server profile (Remotes.ProfileSync snapshot.settings). Changes are applied
	locally at once (optimistic) and sent to Remotes.SettingsRequest, which validates and saves.
	Applies:
	  hudScale      - every Avalanche Rush ScreenGui gets a UIScale = auto(viewport) * hudScale,
	                  so phones get a smaller HUD and large screens / "Large text" a bigger one
	  highContrast  - HUD panels become opaque, text gets a solid outline
	  reducedMotion - Player attribute ReducedMotion (camera FOV kick / sway, popups, tweens)
	  reducedWeather- Player attribute ReducedWeather + caps the atmosphere haze locally (Snow Haze)
	  showHints     - Player attribute ShowHints (controls card / tutorial prompts)
	Shared settings (reducedMotion, reducedWeather, showHints) are the same ones Pushy Penguins uses.
]]

local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local AR = ReplicatedStorage:WaitForChild("AvalancheRush")
local remotes = AR:WaitForChild("Remotes")
local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

local UISettings = {}
UISettings.HUD_SCALES = { 0.85, 1, 1.15, 1.3 }
UISettings.HUD_SCALE_NAMES = { [0.85] = "Small", [1] = "Normal", [1.15] = "Large", [1.3] = "Extra large" }

local values: { [string]: any } = { reducedMotion = false, reducedWeather = false, showHints = true, hudScale = 1, highContrast = false, musicVolume = 0.5, sfxVolume = 0.8 }
UISettings.VOLUMES = { 0, 0.25, 0.5, 0.75, 1 }
local listeners: { () -> () } = {}
local SCALED = { SlideHUD = true, FlowHUD = true, RaceFlowHUD = true, RaceHUD = true, LockerHUD = true, SettingsHUD = true, TutorialHUD = true, PrivateServerHUD = true }
local NAVY = Color3.fromRGB(18, 32, 68)

function UISettings.get(key: string): any
	return values[key]
end

function UISettings.autoScale(): number
	local vp = Workspace.CurrentCamera and Workspace.CurrentCamera.ViewportSize or Vector2.new(1280, 720)
	return math.clamp(math.min(vp.X / 1100, vp.Y / 620), 0.62, 1.1)
end

local function scaleGui(g: Instance)
	if not g:IsA("ScreenGui") or not SCALED[g.Name] then
		return
	end
	local s = g:FindFirstChild("ARScale") :: UIScale?
	if not s then
		local n = Instance.new("UIScale")
		n.Name = "ARScale"
		n.Parent = g
		s = n
	end
	(s :: UIScale).Scale = UISettings.autoScale() * (values.hudScale or 1)
end

local contrastMemo: { [Instance]: { any } } = {}
local function contrastGui(g: Instance)
	if not g:IsA("ScreenGui") or not SCALED[g.Name] then
		return
	end
	for _, d in g:GetDescendants() do
		if d:IsA("Frame") and d.BackgroundColor3 == NAVY then
			if values.highContrast then
				if not contrastMemo[d] then
					contrastMemo[d] = { d.BackgroundTransparency }
				end
				d.BackgroundTransparency = 0
			elseif contrastMemo[d] then
				d.BackgroundTransparency = contrastMemo[d][1]
				contrastMemo[d] = nil
			end
		elseif d:IsA("TextLabel") then
			if values.highContrast then
				if not contrastMemo[d] then
					contrastMemo[d] = { d.TextStrokeTransparency }
				end
				if d.TextTransparency < 1 then
					d.TextStrokeTransparency = 0
					d.TextStrokeColor3 = NAVY
				end
			elseif contrastMemo[d] then
				d.TextStrokeTransparency = contrastMemo[d][1]
				contrastMemo[d] = nil
			end
		end
	end
end

local HAZE_CAP = { Density = 0.3, Haze = 1.2 }
local function weather()
	local atm = Lighting:FindFirstChildOfClass("Atmosphere")
	if atm and values.reducedWeather then
		if atm.Density > HAZE_CAP.Density then
			atm.Density = HAZE_CAP.Density
		end
		if atm.Haze > HAZE_CAP.Haze then
			atm.Haze = HAZE_CAP.Haze
		end
	end
	for _, e in game:GetService("CollectionService"):GetTagged("AR_Weather") do
		if e:IsA("ParticleEmitter") then
			e.Enabled = not values.reducedWeather
		end
	end
end

local function applyAll()
	player:SetAttribute("ReducedMotion", values.reducedMotion == true)
	player:SetAttribute("ReducedWeather", values.reducedWeather == true)
	player:SetAttribute("ShowHints", values.showHints ~= false)
	player:SetAttribute("HighContrast", values.highContrast == true)
	player:SetAttribute("MusicVolume", values.musicVolume)
	player:SetAttribute("SfxVolume", values.sfxVolume)
	for _, g in playerGui:GetChildren() do
		scaleGui(g)
		contrastGui(g)
	end
	weather()
	for _, fn in listeners do
		task.spawn(fn)
	end
end
UISettings.refresh = applyAll

function UISettings.onChanged(fn: () -> ())
	table.insert(listeners, fn)
end

function UISettings.set(key: string, value: any)
	values[key] = value
	applyAll()
	task.spawn(function()
		(remotes:WaitForChild("SettingsRequest") :: RemoteFunction):InvokeServer(key, value)
	end)
end

local started = false
function UISettings.start()
	if started then
		return
	end
	started = true
	;(remotes:WaitForChild("ProfileSync") :: RemoteEvent).OnClientEvent:Connect(function(s)
		if typeof(s) == "table" and typeof(s.settings) == "table" then
			for k in values do
				if s.settings[k] ~= nil then
					values[k] = s.settings[k]
				end
			end
			UISettings.tutorialDone = s.tutorialDone == true
			UISettings.loaded = true
			applyAll()
		end
	end)
	playerGui.ChildAdded:Connect(function(g)
		task.defer(function()
			scaleGui(g)
			contrastGui(g)
		end)
	end)
	local function hookCamera()
		local cam = Workspace.CurrentCamera
		if cam then
			cam:GetPropertyChangedSignal("ViewportSize"):Connect(function()
				for _, g in playerGui:GetChildren() do
					scaleGui(g)
				end
			end)
		end
	end
	hookCamera()
	Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(hookCamera)
	-- the server re-applies round themes (Snow Haze etc.): keep the cap while reducedWeather is on
	Lighting.DescendantAdded:Connect(function()
		task.defer(weather)
	end)
	local atm = Lighting:FindFirstChildOfClass("Atmosphere")
	if atm then
		atm.Changed:Connect(function()
			if values.reducedWeather then
				task.defer(weather)
			end
		end)
	end
	applyAll()
	-- ask for a snapshot in case another script already took the queued first sync; retry while loading
	task.spawn(function()
		local rf = remotes:WaitForChild("SettingsRequest") :: RemoteFunction
		for _ = 1, 40 do
			if UISettings.loaded then
				return
			end
			pcall(function()
				rf:InvokeServer("sync", true)
			end)
			task.wait(1.5)
		end
	end)
end

return UISettings
