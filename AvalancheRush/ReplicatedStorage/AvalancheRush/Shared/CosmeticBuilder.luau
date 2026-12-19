--!strict
--[[
	CosmeticBuilder (shared) - Milestone 8. COPIED from Pushy Penguins'
	ReplicatedStorage.PushyPenguins.CosmeticBuilder (same rig measurements, same styles, so shared items
	look identical in both games) and extended with the Avalanche Rush styles "helmet" and "title".
	Pieces are Massless / non-colliding / non-queryable / non-touchable: zero gameplay effect.
]]
local Cosmetics = require(script.Parent.Cosmetics)
local CosmeticBuilder = {}

local function piece(parent: Instance, shape: string, size: Vector3, cf: CFrame, color: Color3, material: Enum.Material?): BasePart
	local p: BasePart
	if shape == "Wedge" then p = Instance.new("WedgePart") else p = Instance.new("Part") end
	if shape == "Ball" then (p :: Part).Shape = Enum.PartType.Ball end
	if shape == "Cylinder" then (p :: Part).Shape = Enum.PartType.Cylinder end
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = material or Enum.Material.SmoothPlastic
	p.CanCollide = false; p.CanQuery = false; p.CanTouch = false; p.Massless = true
	p.Anchored = false
	p.TopSurface = Enum.SurfaceType.Smooth; p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

local function facingFrame(character: Model, part: BasePart): CFrame
	local nose = character:FindFirstChild("Nose") :: BasePart?
	local root = character:FindFirstChild("HumanoidRootPart") :: BasePart?
	local look = if root then root.CFrame.LookVector else part.CFrame.LookVector
	if nose then
		local d = nose.Position - part.Position
		d = Vector3.new(d.X, 0, d.Z)
		if d.Magnitude > 0.05 then look = d.Unit end
	end
	return CFrame.lookAt(part.Position, part.Position + look)
end

local G = 0.03
local function bounds(f: CFrame, part: BasePart): (Vector3, Vector3)
	local cf = f:ToObjectSpace(part.CFrame)
	local h = part.Size / 2
	local mn, mx = Vector3.new(math.huge, math.huge, math.huge), Vector3.new(-math.huge, -math.huge, -math.huge)
	for _, sx in { -1, 1 } do for _, sy in { -1, 1 } do for _, sz in { -1, 1 } do
		local p = cf * Vector3.new(h.X * sx, h.Y * sy, h.Z * sz)
		mn = mn:Min(p); mx = mx:Max(p)
	end end end
	return mn, mx
end
local function makeCtx(character: Model, f: CFrame)
	local ctx = {}
	function ctx.b(...: string): (Vector3?, Vector3?)
		local mn, mx
		for _, name in { ... } do
			local p = character:FindFirstChild(name)
			if p and p:IsA("BasePart") then
				local a1, b1 = bounds(f, p)
				mn = if mn then mn:Min(a1) else a1
				mx = if mx then mx:Max(b1) else b1
			end
		end
		return mn, mx
	end
	return ctx
end

local builders: { [string]: (Model, BasePart, CFrame, any, any) -> () } = {}
local V, CF = Vector3.new, CFrame.new

local function headDims(head: BasePart, c: any)
	local hx, hy, hz = head.Size.X / 2, head.Size.Y / 2, head.Size.Z / 2
	local _, fmx = c.b("Face", "LeftEye", "RightEye")
	local faceTop = if fmx then fmx.Y else 0
	local capBottom = math.max(hy - 0.32, faceTop + G)
	local emn = c.b("LeftEye", "RightEye", "Face")
	local eyeFront = if emn then emn.Z else -hz
	return hx, hy, hz, capBottom, eyeFront
end

builders.beanie = function(m, head, f, item, c)
	local hx, hy, hz, bottom = headDims(head, c)
	local h = (hy - bottom) + 0.45
	piece(m, "Part", V(2 * hx + 0.1, h, 2 * hz + 0.1), f * CF(0, bottom + h / 2, 0), item.color, Enum.Material.Fabric)
	piece(m, "Part", V(2 * hx + 0.22, 0.26, 2 * hz + 0.22), f * CF(0, bottom + 0.13, 0), item.color2, Enum.Material.Fabric)
	piece(m, "Ball", V(0.55, 0.55, 0.55), f * CF(0, bottom + h + 0.2, 0), item.color2, Enum.Material.Fabric)
end
builders.earmuffs = function(m, head, f, item, c)
	local hx, hy = head.Size.X / 2, head.Size.Y / 2
	for _, x in { -1, 1 } do
		piece(m, "Cylinder", V(0.28, 0.65, 0.65), f * CF(x * (hx + 0.14 + G), 0, 0), item.color, Enum.Material.Fabric)
		local postH = hy + 0.12 - 0.3
		piece(m, "Part", V(0.1, postH, 0.14), f * CF(x * (hx + 0.05 + G), 0.3 + postH / 2, 0), item.color2)
	end
	piece(m, "Part", V(2 * hx + 0.2 + 2 * G, 0.1, 0.14), f * CF(0, hy + 0.07 + G, 0), item.color2)
end
builders.tophat = function(m, head, f, item, c)
	local hy = head.Size.Y / 2
	local base = hy + G
	piece(m, "Cylinder", V(0.12, 2.1, 2.1), f * CF(0, base + 0.06, 0) * CFrame.Angles(0, 0, math.pi / 2), item.color)
	piece(m, "Cylinder", V(1.2, 1.3, 1.3), f * CF(0, base + 0.12 + 0.6, 0) * CFrame.Angles(0, 0, math.pi / 2), item.color)
	piece(m, "Cylinder", V(0.25, 1.34, 1.34), f * CF(0, base + 0.12 + 0.14, 0) * CFrame.Angles(0, 0, math.pi / 2), item.color2)
end
builders.viking = function(m, head, f, item, c)
	local hx, hy, hz, bottom = headDims(head, c)
	local h = (hy - bottom) + 0.4
	piece(m, "Part", V(2 * hx + 0.1, h, 2 * hz + 0.1), f * CF(0, bottom + h / 2, 0), item.color, Enum.Material.Metal)
	piece(m, "Part", V(2 * hx + 0.2, 0.14, 2 * hz + 0.2), f * CF(0, bottom + 0.07, 0), item.color2, Enum.Material.Metal)
	piece(m, "Part", V(0.2, 0.14, 2 * hz + 0.12), f * CF(0, bottom + h + 0.07, 0), item.color2, Enum.Material.Metal)
	for _, x in { -1, 1 } do
		piece(m, "Wedge", V(0.3, 0.8, 0.45), f * CF(x * (hx + 0.05 + 0.225 + G), hy + 0.25, 0) * CFrame.Angles(0, math.pi / 2 * x, 0), item.color2)
	end
end
builders.crown = function(m, head, f, item, c)
	local hy = head.Size.Y / 2
	local base = f * CF(0, hy + 0.175 + G, 0)
	-- 2026-12-18: optional item fields so crowns look different (same as Pushy Penguins): spikes,
	-- spikeH, peaks (alternating tall/short), mat = "ice" (glass), gem (front jewel colour)
	local mat = if item.mat == "ice" then Enum.Material.Glass else Enum.Material.Neon
	piece(m, "Cylinder", V(0.35, 1.4, 1.4), base * CFrame.Angles(0, 0, math.pi / 2), item.color, mat)
	local n = item.spikes or 5
	local h = item.spikeH or 0.45
	for i = 0, n - 1 do
		local a = i / n * math.pi * 2
		local sh = if item.peaks then (if i % 2 == 0 then h * 1.7 else h * 0.9) else h
		local w = if n > 6 then 0.1 else 0.15
		piece(m, "Wedge", V(w, sh, 0.3), base * CFrame.Angles(0, a, 0) * CF(0, 0.175 + sh / 2, -0.6), item.color2 or item.color, mat)
	end
	if item.gem then
		local g = piece(m, "Part", V(0.28, 0.28, 0.28), base * CF(0, 0, -0.72), item.gem, Enum.Material.Neon)
		g.Shape = Enum.PartType.Ball
	end
end
builders.cap = function(m, head, f, item, c)
	local hx, hy, hz, bottom = headDims(head, c)
	local h = (hy - bottom) + 0.25
	piece(m, "Part", V(2 * hx + 0.1, h, 2 * hz + 0.1), f * CF(0, bottom + h / 2, 0), item.color, Enum.Material.Fabric)
	piece(m, "Part", V(1.5, 0.1, 0.8), f * CF(0, bottom + 0.05, -(hz + 0.05 + 0.4)), item.color2)
end
builders.party = function(m, head, f, item, c)
	local hy = head.Size.Y / 2
	local base = f * CF(0.15, hy + 0.15 + G, 0) * CFrame.Angles(0, 0, -0.25)
	for i = 0, 3 do
		local s = 1.1 - i * 0.26
		piece(m, "Cylinder", V(0.35, s, s), base * CF(0, 0.175 + i * 0.33, 0) * CFrame.Angles(0, 0, math.pi / 2), if i % 2 == 0 then item.color else item.color2)
	end
	piece(m, "Ball", V(0.35, 0.35, 0.35), base * CF(0, 1.55, 0), item.color2)
end
builders.goggles = function(m, head, f, item, c)
	local hx, _, hz, _, eyeFront = headDims(head, c)
	local y, lensX, lensR = 0.08, 0.45, 0.24
	local lensZ = eyeFront - 0.075 - G
	for _, x in { -1, 1 } do
		local lens = piece(m, "Cylinder", V(0.15, 2 * lensR, 2 * lensR), f * CF(x * lensX, y, lensZ) * CFrame.Angles(0, math.pi / 2, 0), item.color, Enum.Material.Glass)
		lens.Transparency = 0.2
		local inner, outer = lensX + lensR - 0.02, hx + 0.08 + G
		piece(m, "Part", V(outer - inner, 0.16, 0.08), f * CF(x * (inner + outer) / 2, y, lensZ), item.color2)
		local zLen = (-lensZ) + hz + G
		piece(m, "Part", V(0.08, 0.16, zLen), f * CF(x * (hx + 0.04 + G), y, lensZ + zLen / 2), item.color2)
	end
	piece(m, "Part", V(2 * hx + 0.16 + 2 * G, 0.16, 0.08), f * CF(0, y, hz + 0.04 + G), item.color2)
	piece(m, "Part", V(2 * (lensX - lensR) + 0.04, 0.08, 0.08), f * CF(0, y + 0.06, lensZ), item.color2)
end
builders.shades = function(m, head, f, item, c)
	local hx, _, hz, _, eyeFront = headDims(head, c)
	local y, lensX = 0.06, 0.45
	local lensZ = eyeFront - 0.03 - G
	for _, x in { -1, 1 } do
		piece(m, "Part", V(0.5, 0.3, 0.06), f * CF(x * lensX, y, lensZ), item.color, Enum.Material.Glass)
		local inner, outer = lensX + 0.25, hx + 0.03 + G
		piece(m, "Part", V(outer - inner + 0.03, 0.06, 0.06), f * CF(x * (inner + outer) / 2, y + 0.1, lensZ), item.color)
		local zLen = (-lensZ) - hz * 0.2
		piece(m, "Part", V(0.06, 0.06, zLen), f * CF(x * (hx + 0.03 + G), y + 0.1, lensZ + zLen / 2), item.color)
	end
	piece(m, "Part", V(0.42, 0.06, 0.06), f * CF(0, y + 0.08, lensZ), item.color)
end
-- AR: rounded winter helmet with a racing stripe and a goggle strap line
builders.helmet = function(m, head, f, item, c)
	local hx, hy, hz, bottom = headDims(head, c)
	local h = (hy - bottom) + 0.35
	piece(m, "Part", V(2 * hx + 0.14, h, 2 * hz + 0.14), f * CF(0, bottom + h / 2, 0), item.color)
	piece(m, "Ball", V(2 * hx + 0.1, 0.7, 2 * hz + 0.1), f * CF(0, bottom + h, 0), item.color)
	piece(m, "Part", V(0.36, h + 0.38, 2 * hz + 0.2), f * CF(0, bottom + h / 2 + 0.12, 0), item.color2)
	piece(m, "Part", V(2 * hx + 0.2, 0.12, 2 * hz + 0.2), f * CF(0, bottom + 0.06, 0), item.color2)
end

local function torsoDims(torso: Model | BasePart, c: any)
	local _, tmx = c.b("Torso")
	local top = if tmx then tmx.Y else (torso :: BasePart).Size.Y / 2
	local fmn = c.b("Torso", "Belly", "Face")
	local front = if fmn then fmn.Z else -(torso :: BasePart).Size.Z / 2
	local _, bmx = c.b("Torso", "Left Arm", "Right Arm")
	local back = if bmx then bmx.Z else (torso :: BasePart).Size.Z / 2
	return top, front, back
end

builders.scarf = function(m, torso, f, item, c)
	local top = torsoDims(torso, c)
	local _, hmx = c.b("Head")
	local fmn = c.b("Face", "Head")
	local nmn = c.b("Nose")
	local innerX = (if hmx then hmx.X else 0.86) + G
	local innerBack = (if hmx then hmx.Z else 0.86) + G
	local innerFront = (if fmn then fmn.Z else -1.05) - G
	local outer = 0.16
	local h = 0.3
	if nmn then h = math.clamp(nmn.Y - G - top, 0.12, 0.3) end
	local y = top + h / 2
	local zMid = (innerFront + innerBack) / 2
	local depth = innerBack - innerFront
	piece(m, "Part", V(outer, h, depth + 2 * outer), f * CF(innerX + outer / 2, y, zMid), item.color, Enum.Material.Fabric)
	piece(m, "Part", V(outer, h, depth + 2 * outer), f * CF(-innerX - outer / 2, y, zMid), item.color, Enum.Material.Fabric)
	piece(m, "Part", V(2 * innerX + 2 * outer, h, outer), f * CF(0, y, innerFront - outer / 2), item.color, Enum.Material.Fabric)
	piece(m, "Part", V(2 * innerX + 2 * outer, h, outer), f * CF(0, y, innerBack + outer / 2), item.color, Enum.Material.Fabric)
	local _, front = torsoDims(torso, c)
	local tailZ = math.min(front, innerFront - outer) - 0.06 - G
	piece(m, "Part", V(0.45, 1.0, 0.12), f * CF(0.45, top - 0.4, tailZ), item.color, Enum.Material.Fabric)
	piece(m, "Part", V(0.45, 0.15, 0.14), f * CF(0.45, top - 0.95, tailZ), item.color2, Enum.Material.Fabric)
end
builders.bowtie = function(m, torso, f, item, c)
	local top, front = torsoDims(torso, c)
	local at = f * CF(0, top - 0.22, front - 0.07 - G)
	for _, x in { -1, 1 } do
		piece(m, "Part", V(0.38, 0.3, 0.12), at * CF(x * 0.24, 0, 0) * CFrame.Angles(0, 0, 0.35 * x), item.color)
	end
	piece(m, "Part", V(0.16, 0.16, 0.16), at * CF(0, 0, -0.02), item.color)
end
builders.backpack = function(m, torso, f, item, c)
	local _, _, back = torsoDims(torso, c)
	local z0 = back + G + 0.02
	piece(m, "Part", V(1.4, 1.6, 0.8), f * CF(0, 0.1, z0 + 0.4), item.color, Enum.Material.Fabric)
	piece(m, "Part", V(1.0, 0.6, 0.3), f * CF(0, -0.3, z0 + 0.8 + 0.13), item.color2, Enum.Material.Fabric)
	piece(m, "Part", V(1.44, 0.12, 0.84), f * CF(0, 0.75, z0 + 0.4), item.color2, Enum.Material.Fabric)
end
builders.fishpack = function(m, torso, f, item, c)
	local _, _, back = torsoDims(torso, c)
	local z0 = back + G + 0.02
	piece(m, "Ball", V(0.9, 0.9, 0.9), f * CF(0, 0.25, z0 + 0.45), item.color, Enum.Material.Neon)
	piece(m, "Wedge", V(0.2, 0.6, 0.5), f * CF(0, 0.25 - 0.45 - 0.28, z0 + 0.45) * CFrame.Angles(math.pi, 0, 0), item.color, Enum.Material.Neon)
end
builders.cape = function(m, torso, f, item, c)
	local top, _, back = torsoDims(torso, c)
	local hinge = f * CF(0, top - 0.06, back + G + 0.06) * CFrame.Angles(-0.14, 0, 0)
	local cape = piece(m, "Part", V(1.9, 2.4, 0.1), hinge * CF(0, -1.2, 0), item.color, Enum.Material.Neon)
	cape.Transparency = 0.15
	piece(m, "Part", V(1.9, 0.4, 0.12), hinge * CF(0, -2.2, 0), item.color2, Enum.Material.Neon)
end
builders.trail = function(m, torso, f, item, c)
	-- 2026-12-18: mid-back (was at the bottom of the torso, so waddling looked like a butt trail)
	local holder = piece(m, "Part", V(0.2, 0.2, 0.2), f * CF(0, torso.Size.Y * 0.08, torso.Size.Z * 0.5), item.color)
	holder.Transparency = 1
	local a0 = Instance.new("Attachment"); a0.Position = V(-0.7, 0, 0); a0.Parent = holder
	local a1 = Instance.new("Attachment"); a1.Position = V(0.7, 0, 0); a1.Parent = holder
	local t = Instance.new("Trail")
	t.Attachment0 = a0; t.Attachment1 = a1
	t.Color = ColorSequence.new(item.color, item.color2 or item.color)
	t.Transparency = NumberSequence.new(0.2, 1)
	t.Lifetime = 0.55
	t.LightEmission = 0.6
	t.FaceCamera = true
	t.MinLength = 0.2
	t.Parent = holder
end
-- AR: title line above the head (a BillboardGui on an invisible holder; no physical piece)
builders.title = function(m, head, f, item, c)
	local holder = piece(m, "Part", V(0.2, 0.2, 0.2), f * CF(0, head.Size.Y / 2 + 0.5, 0), item.color)
	holder.Transparency = 1
	local gui = Instance.new("BillboardGui")
	gui.Name = "TitlePlate"
	gui.Size = UDim2.fromOffset(160, 22)
	gui.StudsOffset = Vector3.new(0, 2.6, 0)
	gui.MaxDistance = 80
	gui.LightInfluence = 0
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Size = UDim2.fromScale(1, 1)
	l.Font = Enum.Font.FredokaOne
	l.TextScaled = true
	l.TextColor3 = item.color
	l.TextStrokeTransparency = 0.3
	l.TextStrokeColor3 = Color3.fromRGB(18, 32, 68)
	l.Text = item.name
	l.Parent = gui
	gui.Parent = holder
end

local HEAD_SLOTS = { Hat = true, Face = true, Title = true }
CosmeticBuilder.HEAD_SLOTS = HEAD_SLOTS

function CosmeticBuilder.buildAccessory(character: Model, itemId: string): Model?
	local item = Cosmetics.byId[itemId]
	if not item or item.slot == "Color" then return nil end
	local anchor = character:FindFirstChild(if HEAD_SLOTS[item.slot] then "Head" else "Torso") :: BasePart?
	local builder = builders[item.style]
	if not anchor or not builder then return nil end
	local model = Instance.new("Model")
	model.Name = item.slot
	local frame = facingFrame(character, anchor)
	local it = table.clone(item)
	it.color2 = it.color2 or it.color:Lerp(Color3.new(1, 1, 1), 0.35)
	builder(model, anchor, frame, it, makeCtx(character, frame))
	if item.fx == "sparkle" then
		-- Mystery Box finds shimmer: soft sparkles in the item's two colours on its biggest piece
		local biggest: BasePart? = nil
		for _, p in model:GetDescendants() do
			if p:IsA("BasePart") and (not biggest or p.Size.Magnitude > biggest.Size.Magnitude) then
				biggest = p
			end
		end
		local host: Instance? = biggest or model:FindFirstChildWhichIsA("Attachment", true)
		if host then
			local e = Instance.new("ParticleEmitter")
			e.Name = "MysterySparkle"
			e.Texture = "rbxasset://textures/particles/sparkles_main.dds"
			e.Color = ColorSequence.new(it.color, it.color2)
			e.LightEmission = 1
			e.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.35), NumberSequenceKeypoint.new(1, 0) })
			e.Transparency = NumberSequence.new(0.1)
			e.Lifetime = NumberRange.new(0.6, 1.1)
			e.Speed = NumberRange.new(0.5, 1.5)
			e.SpreadAngle = Vector2.new(180, 180)
			e.Rate = if item.slot == "Trail" then 18 else 7
			e.Parent = host
		end
	end
	for _, p in model:GetDescendants() do
		if p:IsA("BasePart") then
			local w = Instance.new("WeldConstraint")
			w.Part0 = anchor; w.Part1 = p; w.Parent = p
		end
	end
	return model
end

return CosmeticBuilder
