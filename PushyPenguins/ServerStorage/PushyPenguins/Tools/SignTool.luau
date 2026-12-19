--[[
	SignTool (edit-time) - one consistent, readable sign style for the whole game.

	SignTool.build(spec) -> Model
	  spec = { title = string, subtitle = string?, rows = { string }?, lines = number?,
	           width = number?, doubleSided = boolean?, color = Color3? }
	  * Board sized from the text (title >= 2.2 studs tall, subtitle ~1.2), never smaller than 10 wide.
	  * Posts stand at the board's SIDES, so nothing ever covers the text faces.
	  * SurfaceGui: PixelsPerStud, LightInfluence 0 (readable in shade), padded TextScaled labels
	    with a max size, ClipsDescendants so text can never spill past the board edge.
	SignTool.place(model, position, faceToward, exclude?) -> (ok, info)
	  Stands the sign on the ground at `position`, front face looking at `faceToward` (yaw only),
	  then nudges it (toward faceToward, then sideways) until the board and posts are clear of
	  other parts and terrain.
--]]
local SignTool = {}

local BOARD = Color3.fromRGB(28, 52, 98)
local TRIM = Color3.fromRGB(255, 170, 80)
local POST = Color3.fromRGB(120, 84, 52)
local PPS = 40
local FONT = Enum.Font.FredokaOne

local function part(name, size, cf, color, material, parent)
	local p = Instance.new("Part")
	p.Name = name; p.Size = size; p.CFrame = cf; p.Color = color
	p.Material = material or Enum.Material.SmoothPlastic
	p.Anchored = true
	p.TopSurface = Enum.SurfaceType.Smooth; p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

local function label(parent, text, pos: UDim2, size: UDim2, maxSize: number, color: Color3?)
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Position = pos; l.Size = size
	l.Font = FONT; l.RichText = true; l.TextScaled = true; l.TextWrapped = true
	l.TextColor3 = color or Color3.new(1, 1, 1)
	l.TextStrokeTransparency = 0.55
	l.TextStrokeColor3 = Color3.fromRGB(10, 20, 40)
	l.Text = text
	local c = Instance.new("UITextSizeConstraint"); c.MaxTextSize = maxSize; c.MinTextSize = 8; c.Parent = l
	l.Parent = parent
	return l
end

local function surface(board: BasePart, face: Enum.NormalId, fill: (Frame) -> ())
	local g = Instance.new("SurfaceGui")
	g.Name = "SignGui_" .. face.Name
	g.Face = face
	g.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	g.PixelsPerStud = PPS
	g.LightInfluence = 0
	g.Brightness = 1.15
	g.ClipsDescendants = true
	g.MaxDistance = 400
	local root = Instance.new("Frame")
	root.BackgroundTransparency = 1
	root.Size = UDim2.fromScale(1, 1)
	local pad = Instance.new("UIPadding")
	pad.PaddingLeft = UDim.new(0.04, 0); pad.PaddingRight = UDim.new(0.04, 0)
	pad.PaddingTop = UDim.new(0.08, 0); pad.PaddingBottom = UDim.new(0.08, 0)
	pad.Parent = root
	root.Parent = g
	fill(root)
	g.Parent = board
	return g
end

function SignTool.build(spec): Model
	local model = Instance.new("Model")
	model.Name = "Sign_" .. (spec.title:gsub("<[^>]+>", ""):gsub("[^%w]", ""))
	local rows = spec.rows
	local titleH = 2.4
	local subH = if spec.subtitle then 1.3 * (spec.lines or 1) else 0
	local rowH = 1.7
	local height = titleH + subH + (if rows then #rows * rowH else 0) + 1.2
	local longest = #spec.title:gsub("<[^>]+>", "")
	local width = spec.width or math.max(spec.minWidth or 10, longest * 1.25 + 2)
	if rows then
		for _, r in rows do width = math.max(width, #r:gsub("<[^>]+>", "") * 0.85 + 3) end
	end
	if spec.subtitle then width = math.max(width, math.min(26, #spec.subtitle * 0.62 / (spec.lines or 1) + 2)) end
	local boardY = 2.6 + height / 2 -- bottom edge 2.6 studs above ground: eye level for a penguin
	local board = part("Board", Vector3.new(width, height, 0.5), CFrame.new(0, boardY, 0), spec.color or BOARD, Enum.Material.SmoothPlastic, model)
	part("TrimTop", Vector3.new(width + 0.3, 0.3, 0.6), CFrame.new(0, boardY + height / 2 + 0.15, 0), TRIM, Enum.Material.SmoothPlastic, model)
	part("TrimBottom", Vector3.new(width + 0.3, 0.3, 0.6), CFrame.new(0, boardY - height / 2 - 0.15, 0), TRIM, Enum.Material.SmoothPlastic, model)
	local postH = boardY + height / 2 + 0.6
	for _, s in { -1, 1 } do
		part("Post", Vector3.new(0.6, postH + 2, 0.6), CFrame.new(s * (width / 2 + 0.45), postH / 2 - 1, 0), POST, Enum.Material.Wood, model)
	end
	local function fill(root: Frame)
		local total = titleH + subH + (if rows then #rows * rowH else 0)
		local y = 0
		label(root, "<b>" .. spec.title .. "</b>", UDim2.fromScale(0, y / total), UDim2.fromScale(1, titleH / total), 90)
		y += titleH
		if spec.subtitle then
			label(root, spec.subtitle, UDim2.fromScale(0, y / total), UDim2.fromScale(1, subH / total), 46, Color3.fromRGB(210, 225, 250))
			y += subH
		end
		if rows then
			for _, r in rows do
				local l = label(root, r, UDim2.fromScale(0, y / total), UDim2.fromScale(1, rowH / total), 56)
				l.TextXAlignment = Enum.TextXAlignment.Left
				y += rowH
			end
		end
	end
	surface(board, Enum.NormalId.Front, fill)
	if spec.doubleSided ~= false and not rows then surface(board, Enum.NormalId.Back, fill) end
	model.WorldPivot = CFrame.new()
	model:SetAttribute("SignTool", true)
	return model
end

local function groundAt(pos: Vector3, exclude: { Instance }): number?
	local rp = RaycastParams.new()
	rp.FilterType = Enum.RaycastFilterType.Exclude
	rp.FilterDescendantsInstances = exclude
	rp.IgnoreWater = true
	local hit = workspace:Raycast(pos + Vector3.new(0, 60, 0), Vector3.new(0, -200, 0), rp)
	return hit and hit.Position.Y
end

-- true if the sign's board/posts (above the first 1.2 studs) overlap other parts or terrain
local function blocked(model: Model, exclude: { Instance }): (boolean, string?)
	local op = OverlapParams.new()
	op.FilterType = Enum.RaycastFilterType.Exclude
	op.FilterDescendantsInstances = exclude
	for _, p in model:GetChildren() do
		if p:IsA("BasePart") then
			local size = p.Size + Vector3.new(0.3, 0, 1.0) -- keep ~0.5 stud of air in front of each face
			local cf = p.CFrame
			if p.Name == "Post" then
				size = Vector3.new(p.Size.X + 0.2, p.Size.Y - 3.2, p.Size.Z + 0.2)
				cf = cf * CFrame.new(0, 1.6, 0)
			end
			for _, h in workspace:GetPartBoundsInBox(cf, size, op) do
				if h.Transparency < 0.85 and (h.CanCollide or h.Transparency < 0.3) then return true, h:GetFullName() end
			end
			if p.Name == "Board" then
				local region = Region3.new(p.Position - size / 2, p.Position + size / 2):ExpandToGrid(4)
				local mats, occ = workspace.Terrain:ReadVoxels(region, 4)
				local s = mats.Size
				for x = 1, s.X do for y = 1, s.Y do for z = 1, s.Z do
					if mats[x][y][z] ~= Enum.Material.Air and mats[x][y][z] ~= Enum.Material.Water and occ[x][y][z] > 0.5 then return true, "Terrain" end
				end end end
			end
		end
	end
	return false
end
SignTool.blocked = blocked

-- footprint of the sign hangs over a gameplay surface (Step) or a checkpoint?
local function overRoute(model: Model, ex: { Instance }): boolean
	local rp = RaycastParams.new()
	rp.FilterType = Enum.RaycastFilterType.Exclude
	rp.FilterDescendantsInstances = ex
	local board = model:FindFirstChild("Board") :: BasePart
	for k = -2, 2 do
		local o = board.CFrame * CFrame.new(k * (board.Size.X / 2 + 0.5) / 2, 0, 0)
		local hit = workspace:Raycast(o.Position, Vector3.new(0, -60, 0), rp)
		if hit and (hit.Instance:GetAttribute("Step") ~= nil or hit.Instance.Name:find("Checkpoint")) then return true end
	end
	return false
end

local function extendPosts(model: Model, extra: number)
	if extra <= 0.05 then return end
	for _, p in model:GetChildren() do
		if p.Name == "Post" then
			p.Size += Vector3.new(0, extra, 0)
			p.CFrame *= CFrame.new(0, -extra / 2, 0)
		end
	end
end

-- opts: { baseY = number?, tolerance = number? (default 4), maxPost = number? (default 40),
--         avoidRoute = boolean? }
-- With baseY the sign stands at that height: real ground within +-tolerance is used; over a
-- drop the posts are lengthened down to the ground below (up to maxPost); higher ground is skipped.
function SignTool.place(model: Model, position: Vector3, faceToward: Vector3, exclude: { Instance }?, opts: any?): (boolean, string)
	opts = opts or {}
	local ex = { model }
	for _, e in exclude or {} do table.insert(ex, e) end
	local flat = Vector3.new(faceToward.X - position.X, 0, faceToward.Z - position.Z)
	local look = if flat.Magnitude > 0.1 then flat.Unit else Vector3.new(0, 0, -1)
	local side = Vector3.new(-look.Z, 0, look.X)
	local tries = { Vector3.zero }
	for k = 1, (opts.searchSteps or 8) do
		table.insert(tries, look * 3 * k)
		table.insert(tries, side * 3 * k)
		table.insert(tries, -side * 3 * k)
		table.insert(tries, (side - look) * 2.2 * k)
		table.insert(tries, (-side - look) * 2.2 * k)
	end
	local last = ""
	for _, off in tries do
		local p = position + off
		local y = groundAt(p, ex)
		local extra = 0
		if opts.baseY then
			local tol = opts.tolerance or 4
			if y and y > opts.baseY + tol then
				y = nil -- rock/wall in the way
			elseif not y or y < opts.baseY - tol then
				local drop = if y then opts.baseY - y else math.huge
				if drop <= (opts.maxPost or 40) then extra = drop; y = opts.baseY else y = nil end
			end
		end
		if y then
			local base = Vector3.new(p.X, y, p.Z)
			local l2 = Vector3.new(faceToward.X - base.X, 0, faceToward.Z - base.Z)
			l2 = if l2.Magnitude > 0.1 then l2.Unit else look
			model:PivotTo(CFrame.lookAt(base, base + l2))
			local b, why = blocked(model, ex)
			if not b and opts.avoidRoute and overRoute(model, ex) then b, why = true, "route surface below" end
			if not b and opts.reject then
				local r = opts.reject(model)
				if r then b, why = true, r end
			end
			if not b then
				extendPosts(model, extra)
				return true, string.format("placed (offset %.0f%s)", off.Magnitude, if extra > 0 then string.format(", posts +%.0f", extra) else "")
			end
			last = why or ""
		end
	end
	return false, "still blocked by " .. last
end

return SignTool
