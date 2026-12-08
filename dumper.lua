--!nonstrict
-- universal roblox dumper v3.2
-- by ren
--
-- single file, executor drop-in. sections in dependency order:
--   CONFIG CFG / PROBE / LAYOUT / THEME
--   EXEC   executor globals, file io, clipboard
--   UTIL   pure helpers (strings, paths, json, bounds)
--   UI     hand-rolled toolkit + collapsible groups
--   STATE  scan state + status/progress/results plumbing
--   SOURCE decompiler tiers + bytecode constant extraction
--   WALK   datamodel collection (tree / nil / registry / gc)
--   DEEP   runtime probes the instance tree cannot see
--   REPORT text / json / tree formatting
--   SCAN   scan + export operations
--   PROBE  live remote capture + require/env probe
--   APP    window (tab builders + chrome) + console handle
--
-- outputs (executor workspace):
--   <gamename>.<today>.txt  the dump; blank filename auto-names, e.g. ugc.12-4-26.txt
--   <game>.json        machine readable dump
--   <game>.probe.txt   runtime probe
--   <game>.tree.txt    full datamodel tree (attrs + tags), also written by save
-- <game>.src/ one .lua (+ .luac) per readable script, instance path mirrored; cleared before each save
--
-- focus: the main scan ranks every script (remote calls, requires, gameplay
--   paths) and reads every one above the floor in a single pass. CFG.usefulOnly
--   off walks everything; usefulCap/candidateCap 0 means no cap. the report caps
--   script bodies at a whole-script boundary and prints the remotes/classes/
--   assets/services/tree sections either way. save writes report + .src + tree.
--
-- source tiers: script.Source -> decompile(script) -> decompile(bytecode) -> bytecode listing -> blocked
-- coverage: GetDescendants + getnilinstances + getgc sweep + getloadedmodules/
--   getrunningscripts/getscripts
-- deep: GC closures, script envs, remote listeners, signal inventory, game globals,
--   hidden props, nested protos, bytecode strings (parse + heuristic sweep)
-- ui: F7 toggles. tabs SCAN / PROBE / TOOLS. collapsible groups. click a row to copy
--   its path, double click to copy its source. header buttons minimize/close.


local Players = game:GetService("Players")
local UIS = game:GetService("UserInputService")
local CollectionService = game:GetService("CollectionService")
local LogService = game:GetService("LogService")
local MarketplaceService = game:GetService("MarketplaceService")

-- some executors fire before the player object exists. bounded so we never hang
local PLR = Players.LocalPlayer
do
	local t0 = os.clock()
	while PLR == nil and os.clock() - t0 < 30 do
		task.wait(0.1)
		PLR = Players.LocalPlayer
	end
end
local PLAYER_NAME = PLR and PLR.Name or "?"
local PLAYER_ID = PLR and tostring(PLR.UserId) or "?"
local PRODUCT_NAME = nil -- display title; game.Name is often the internal "Ugc"

--============================================================================
-- CONFIG
--============================================================================
local CFG = {
	includePlayerGui = true,
	includePlayerScripts = true,
	includeNilInstances = true,
	includeRegistry = true,
	useDecompiler = true,
	bytecodeListing = true, -- readable constant/instruction dump when no decompiler answers
	showBlocked = true,
	dumpBytecode = false,
	extractConstants = true, -- pull string constants out of bytecode
	extractStrings = true,   -- heuristic sweep when the table parse fails
	remotes = true,
	includeBindables = true, -- BindableEvent/BindableFunction in the remote list
	assets = true,
	services = true,
	skipFilter = "",
	includeFilter = "",
	filename = "",
	treeCap = 60000,
	includeTree = true, -- GAME TREE section in the dump and a .tree.txt from save
	saveSources = true, -- <game>.src/ one .lua per readable script whenever save runs
	maxSourceChars = 2000000, -- hard cap on stored source; 0 = unlimited. .src always gets the full string
	reportSourceChars = 200000, -- per-script excerpt cap inside the .txt report only
	maxReportBytes = 12000000,
	clearSources = true, -- wipe the <game>.src folder before writing so re-saves don't mix old dumps
	-- deep probe: reach things the instance tree cannot see
	deepGC = true,
	gcInstances = true,  -- harvest Instances out of GC tables
	deepEnv = false,
	deepConn = true,
	deepHidden = false,
	deepProto = false,
	deepGameEnv = false, -- getrenv globals
	deepSignals = false, -- event inventory on PROBE.paths
	-- focus: the main scan reads only scripts that carry gameplay/remote logic.
	-- uncheck usefulOnly for the old walk-everything behaviour.
	usefulOnly = true,
	usefulCap = 0,        -- 0 keeps every script above usefulMin
	candidateCap = 0,     -- 0 decompiles every script above metaMin
	usefulMin = 3,        -- source score needed to keep
	metaMin = 2,          -- cheap score needed to spend a decompile on it
	followRequires = true, -- pull in modules the kept scripts require
	console = true, -- capture the Roblox developer console for copy/export
	consoleCap = 4000, -- entries held when GetLogHistory is unavailable
}

-- console capture: LogService is the Roblox developer console. the live buffer
-- is the fallback for executors where GetLogHistory is unavailable.
local CON_LOG = { lines = {}, dropped = 0 }
if CFG.console then
	pcall(function()
		LogService.MessageOut:Connect(function(message, messageType)
			if #CON_LOG.lines >= CFG.consoleCap then
				CON_LOG.dropped = CON_LOG.dropped + 1
				return
			end
			CON_LOG.lines[#CON_LOG.lines + 1] = {
				t = os.time() * 1000,
				ts = os.date("%H:%M:%S"),
				kind = tostring(messageType or "MESSAGE"):gsub("Enum.MessageType.", ""),
				msg = tostring(message or ""),
			}
		end)
	end)
end

local PROBE = {
	listenSeconds = 6,
	listenFilter = "",
	captureInvokes = false,
	connInfo = true,
	dumpEnv = true,
	walkDepth = 2,
	maxNodes = 160,
	maxRemotes = 40,
	perRemoteCap = 40,
	maxCapture = 500,
	paths = "ReplicatedStorage",
	requires = "",
	stop = false,
	gcCap = 6000,
	envCap = 120,
	connCap = 60,
	protoCap = 40,
	gcValueCap = 50000,
	gcStringCap = 250,
	envFieldCap = 18,
	globalCap = 300,
	signalCap = 200,
	signalObjects = 600,
	upvalueDepth = 2,
	upvalueCap = 120,
}

local THEME = {
	bg = Color3.fromRGB(18, 18, 22),
	panel = Color3.fromRGB(26, 26, 32),
	panel2 = Color3.fromRGB(34, 34, 42),
	btn = Color3.fromRGB(40, 40, 50),
	hover = Color3.fromRGB(50, 50, 62),
	stroke = Color3.fromRGB(54, 54, 66),
	divider = Color3.fromRGB(42, 42, 52),
	accent = Color3.fromRGB(120, 190, 255),
	text = Color3.fromRGB(232, 232, 238),
	dim = Color3.fromRGB(140, 140, 156),
	ok = Color3.fromRGB(120, 220, 150),
	bad = Color3.fromRGB(240, 120, 120),
	warn = Color3.fromRGB(240, 200, 110),
}

-- window geometry. relative where it matters so the panel stays usable from a
-- small viewport up to 4k without spilling off screen. all sizes in pixels.
local LAYOUT = {
	header = 34,
	tabs = 30,
	status = 26,
	pad = 10,
	rowH = 19,
	minW = 380,
	minH = 340,
	maxW = 860,
	maxH = 840,
	defW = 430,
	defH = 520,
	split = 0.52, -- controls share of the scan tab, rest is results
}

--============================================================================
-- EXEC
--============================================================================
local ENV = (type(getgenv) == "function" and getgenv()) or _G

local EXECUTOR = "unknown"
do
	local ok, name = pcall(function()
		if type(identifyexecutor) == "function" then
			return identifyexecutor()
		end
		if type(getexecutorname) == "function" then
			return getexecutorname()
		end
		return nil
	end)
	if ok and typeof(name) == "string" and #name > 0 then
		EXECUTOR = name
	end
end

-- executors disagree on which characters a filename may contain. keep the name
-- in a conservative set, keep exactly one extension, hash nothing out: what you
-- type is what you get, anything rejected is rewritten to the safest equivalent.
local function normalizeOutputName(name)
	name = tostring(name or "")
	name = name:gsub("[%c]", "")
	name = name:gsub('[\\/:*?"<>|]', "_")
	name = name:gsub("[^%w%._%- ]", "_")
	name = name:gsub("^%s+", ""):gsub("%s+$", "")
	name = name:gsub("%.%.", ".")
	name = name:gsub("^%.+", "")
	local ext = name:match("(%.[%w]+)$")
	if not ext then
		name = name .. ".txt"
		ext = ".txt"
	end
	local base = name:sub(1, #name - #ext):gsub("%.$", "")
	if #base == 0 then
		base = "dump"
	end
	if #name > 120 then
		base = base:sub(1, 120 - #ext)
	end
	return base .. ext
end

local function writeFile(name, data)
	if type(writefile) ~= "function" then
		return false, "executor has no writefile"
	end
	local ok, err = pcall(writefile, name, data)
	if not ok then
		return false, tostring(err)
	end
	-- executor reported success; confirm the file actually landed. if it did not,
	-- retry with a single-dot name, which every executor accepts.
	if type(isfile) == "function" then
		local okCheck, exists = pcall(isfile, name)
		if okCheck and exists then
			return true, name
		end
		local base, ext = name:match("^(.-)(%.[%w]+)$")
		local fallback = ((base or "dump"):gsub("%.", "-"):gsub("^_+", "")) .. (ext or ".txt")
		if fallback ~= name then
			local okRetry = pcall(writefile, fallback, data)
			if okRetry then
				local ok2, exists2 = pcall(isfile, fallback)
				if ok2 and exists2 then
					return true, fallback
				end
			end
			return false, "writefile accepted '" .. name .. "' but no file appeared (retry as '" .. fallback .. "' also failed)"
		end
		return false, "writefile accepted '" .. name .. "' but no file appeared"
	end
	return true, name
end

local function makeFolder(name)
	if type(makefolder) ~= "function" then
		return false, "executor has no makefolder"
	end
	local ok, err = pcall(makefolder, name)
	if ok then
		return true
	end
	if type(isfolder) == "function" then
		local okF, exists = pcall(isfolder, name)
		if okF and exists then
			return true
		end
	end
	return false, tostring(err)
end

local function copyText(data)
	if type(setclipboard) ~= "function" then
		return false, "executor has no setclipboard"
	end
	local ok = pcall(setclipboard, data)
	if ok then
		return true, "clipboard"
	end
	return false, "setclipboard failed"
end

--============================================================================
-- UTIL
--============================================================================
local unpackFn = table.unpack or unpack

local function pack(...)
	return { n = select("#", ...), ... }
end

local function safeToString(v)
	local ok, s = pcall(tostring, v)
	if ok then
		return s
	end
	return "[unprintable]"
end

local function safeName(s)
	s = tostring(s or "")
	s = s:gsub("[%c]", " ")
	s = s:gsub('[\\/:*?"<>|]', "_")
	s = s:gsub("%s+", " ")
	s = s:gsub("^%s+", "")
	s = s:gsub("%s+$", "")
	if #s > 120 then
		s = s:sub(1, 120)
	end
	if s == "" then
		s = "dump"
	end
	return s
end

local function splitList(s)
	local out = {}
	for piece in string.gmatch(s or "", "[^,]+") do
		piece = piece:gsub("^%s+", ""):gsub("%s+$", "")
		if piece ~= "" then
			out[#out + 1] = piece
		end
	end
	return out
end

-- boundary-aware prefix: PlayerGui.Foo is under PlayerGui, PlayerGuiOther is not
local function under(path, prefix)
	return path == prefix or path:sub(1, #prefix + 1) == prefix .. "."
end

local SCRIPT_CLASSES = {
	Script = true,
	LocalScript = true,
	ModuleScript = true,
}

local REMOTE_CLASSES = {
	RemoteEvent = true,
	RemoteFunction = true,
	UnreliableRemoteEvent = true,
	BindableEvent = true,
	BindableFunction = true,
}

local UNRELIABLE = {
	UnreliableRemoteEvent = true,
}

local ASSET_PROPS = {
	Decal = { "Texture" },
	Texture = { "Texture" },
	ImageLabel = { "Image" },
	ImageButton = { "Image" },
	Sound = { "SoundId" },
	MeshPart = { "MeshId", "TextureID" },
	SpecialMesh = { "MeshId", "TextureId" },
	ParticleEmitter = { "Texture" },
	Beam = { "Texture" },
	Trail = { "Texture" },
	Sky = { "SkyboxBk", "SkyboxDn", "SkyboxFt", "SkyboxLf", "SkyboxRt", "SkyboxUp" },
	Animation = { "AnimationId" },
	SurfaceAppearance = { "ColorMap", "NormalMap", "RoughnessMap", "MetalnessMap" },
}

local function fullPath(obj)
	local parts = {}
	local seenNodes = {}
	local node = obj
	local guard = 0
	while node and guard < 256 do
		guard = guard + 1
		if seenNodes[node] then
			parts[#parts + 1] = "..."
			break
		end
		seenNodes[node] = true
		local ok, name, cls, parent = pcall(function()
			return node.Name, node.ClassName, node.Parent
		end)
		if not ok then
			table.insert(parts, 1, "?")
			break
		end
		-- the DataModel is not a path segment: paths root at the service
		if cls == "DataModel" then
			break
		end
		if parent == nil then
			table.insert(parts, 1, name)
			break
		end
		table.insert(parts, 1, name)
		node = parent
	end
	return table.concat(parts, ".")
end

local function isCore(path)
	return under(path, "CoreGui") or under(path, "CoreScripts") or under(path, "CorePackages")
		or string.find(path, "PlayerScripts.CoreScripts", 1, true) ~= nil
end

local function attrString(inst, limit)
	local ok, attrs = pcall(function()
		return inst:GetAttributes()
	end)
	if not ok or type(attrs) ~= "table" then
		return ""
	end
	local keys = {}
	for k in pairs(attrs) do
		keys[#keys + 1] = k
	end
	if #keys == 0 then
		return ""
	end
	table.sort(keys, function(a, b)
		return safeToString(a) < safeToString(b)
	end)
	local parts = {}
	for i, k in ipairs(keys) do
		if i > (limit or 8) then
			parts[i] = "..."
			break
		end
		parts[i] = string.format("%s=%s", safeToString(k), safeToString(attrs[k]))
	end
	return table.concat(parts, ", ")
end

local function tagString(inst)
	local ok, tags = pcall(function()
		return CollectionService:GetTags(inst)
	end)
	if not ok or type(tags) ~= "table" or #tags == 0 then
		return ""
	end
	table.sort(tags)
	return table.concat(tags, ", ")
end

local function assetValue(obj)
	for _, prop in ipairs(ASSET_PROPS[obj.ClassName] or {}) do
		local ok, v = pcall(function()
			return obj[prop]
		end)
		if ok and typeof(v) == "string" and v ~= "" then
			local id = string.match(v, "%d+")
			if id then
				return id, prop
			end
		end
	end
	return nil
end


local JSON_ESC = {
	['"'] = '\\"',
	["\\"] = "\\\\",
	["\b"] = "\\b",
	["\f"] = "\\f",
	["\n"] = "\\n",
	["\r"] = "\\r",
	["\t"] = "\\t",
}

local function jsonStr(s)
	s = tostring(s)
	return '"' .. s:gsub('[%c\\"]', function(c)
		return JSON_ESC[c] or string.format("\\u%04x", string.byte(c))
	end) .. '"'
end

local function describeValue(v)
	local tv = typeof(v)
	if tv == "table" then
		local ok, n = pcall(function()
			local c = 0
			for _ in pairs(v) do
				c = c + 1
				if c > 9999 then
					break
				end
			end
			return c
		end)
		return "table (" .. tostring(ok and n or "?") .. " keys)"
	elseif tv == "Instance" then
		return "[Instance " .. safeToString(v.Name) .. "]"
	elseif tv == "string" then
		local s = v
		if #s > 90 then
			s = s:sub(1, 90) .. "..."
		end
		return '"' .. s .. '"'
	elseif tv == "function" then
		return "function"
	end
	return safeToString(v)
end

local function clampNum(v, lo, hi)
	if v < lo then
		return lo
	end
	if v > hi then
		return hi
	end
	return v
end


local function viewportSize()
	local cam = workspace and workspace.CurrentCamera
	local ok, v = pcall(function()
		return cam and cam.ViewportSize or nil
	end)
	if ok and typeof(v) == "Vector2" and v.X >= 320 and v.Y >= 240 then
		return v
	end
	return Vector2.new(1280, 720)
end

local function shortStr(s, n)
	s = tostring(s or "")
	if #s <= n then
		return s
	end
	return s:sub(1, n) .. "..."
end

-- one-line summary of a table keys, bounded. used by deep probes and reports
local function tableKeys(t, cap)
	local keys, out = {}, {}
	pcall(function()
		for k in pairs(t) do
			keys[#keys + 1] = k
		end
	end)
	table.sort(keys, function(a, b)
		return safeToString(a) < safeToString(b)
	end)
	cap = cap or 16
	for i = 1, math.min(#keys, cap) do
		out[i] = safeToString(keys[i])
	end
	local s = table.concat(out, ", ")
	if #keys > cap then
		s = s .. ", ..."
	end
	return s, #keys
end

local function sortedKeys(t)
	local keys = {}
	pcall(function()
		for k in pairs(t) do
			keys[#keys + 1] = k
		end
	end)
	table.sort(keys, function(a2, b2)
		return safeToString(a2) < safeToString(b2)
	end)
	return keys
end

local function stringKind(s)
	if string.find(s, "^https?://") or string.find(s, "^wss?://") then
		return "url"
	end
	if string.find(s, "rbxassetid://") then
		return "asset"
	end
	if string.find(s, "rbxasset://") or string.find(s, "rbxthumb://") then
		return "content"
	end
	if string.find(s, "^[%a_][%w_]*%.[%w_%.]+$") then
		return "modulepath"
	end
	return "text"
end

--============================================================================
-- UI toolkit
--============================================================================
local function create(class, props, parent)
	local o = Instance.new(class)
	for k, v in pairs(props or {}) do
		o[k] = v
	end
	if parent then
		o.Parent = parent
	end
	return o
end

local function connect(obj, name, fn)
	local sig = obj and obj[name]
	if sig and sig.Connect then
		sig:Connect(fn)
	end
end

local function round(obj, r)
	create("UICorner", { CornerRadius = UDim.new(0, r or 6) }, obj)
end

local function stroke(obj, color, th)
	create("UIStroke", {
		Color = color or THEME.stroke,
		Thickness = th or 1,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	}, obj)
end

local function mkLabel(parent, text, height, color, font, textSize)
	return create("TextLabel", {
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, height or 16),
		Font = font or Enum.Font.Gotham,
		Text = text,
		TextSize = textSize or 12,
		TextColor3 = color or THEME.text,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
	}, parent)
end

local function mkButton(parent, text, cb, accent)
	local base = accent and THEME.accent or THEME.btn
	local b = create("TextButton", {
		Size = UDim2.new(1, 0, 0, 28),
		BackgroundColor3 = base,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Font = Enum.Font.GothamBold,
		Text = text,
		TextSize = 12,
		TextColor3 = accent and Color3.fromRGB(16, 16, 20) or THEME.text,
	}, parent)
	round(b, 6)
	if not accent then
		stroke(b)
		connect(b, "MouseEnter", function()
			b.BackgroundColor3 = THEME.hover
		end)
		connect(b, "MouseLeave", function()
			b.BackgroundColor3 = base
		end)
	end
	if cb then
		connect(b, "MouseButton1Click", function()
			cb()
		end)
	end
	return b
end

local function mkCheck(parent, label, default, cb)
	local row = create("Frame", {
		Size = UDim2.new(1, 0, 0, 22),
		BackgroundTransparency = 1,
	}, parent)
	local on = default and true or false

	local box = create("Frame", {
		Size = UDim2.fromOffset(14, 14),
		Position = UDim2.fromOffset(0, 4),
		BackgroundColor3 = on and THEME.accent or THEME.bg,
		BorderSizePixel = 0,
	}, row)
	round(box, 4)
	stroke(box)

	local tick = create("TextLabel", {
		Size = UDim2.fromOffset(14, 14),
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamBold,
		Text = "✓",
		TextSize = 11,
		TextColor3 = Color3.fromRGB(16, 16, 20),
		Visible = on,
	}, box)

	local labelObj = mkLabel(row, label, 16, THEME.dim, Enum.Font.Gotham, 12)
	labelObj.Position = UDim2.fromOffset(22, 2)

	local hit = create("TextButton", {
		Size = UDim2.new(1, 0, 1, 0),
		BackgroundTransparency = 1,
		Text = "",
	}, row)
	connect(hit, "MouseButton1Click", function()
		on = not on
		box.BackgroundColor3 = on and THEME.accent or THEME.bg
		tick.Visible = on
		if cb then
			cb(on)
		end
	end)

	return function()
		return on
	end
end

local function inputRow(parent, label, placeholder, default, onChanged)
	local wrap = create("Frame", {
		Size = UDim2.new(1, 0, 0, 44),
		BackgroundTransparency = 1,
	}, parent)
	mkLabel(wrap, label, 14, THEME.dim, Enum.Font.Gotham, 11)

	local box = create("TextBox", {
		Size = UDim2.new(1, 0, 0, 26),
		Position = UDim2.fromOffset(0, 16),
		BackgroundColor3 = THEME.bg,
		BorderSizePixel = 0,
		ClearTextOnFocus = false,
		Font = Enum.Font.Code,
		PlaceholderText = placeholder or "",
		PlaceholderColor3 = THEME.dim,
		Text = default or "",
		TextSize = 12,
		TextColor3 = THEME.text,
		TextXAlignment = Enum.TextXAlignment.Left,
	}, wrap)
	round(box, 6)
	stroke(box)
	create("UIPadding", {
		PaddingLeft = UDim.new(0, 8),
		PaddingRight = UDim.new(0, 8),
	}, box)

	local changed = box.GetPropertyChangedSignal and box:GetPropertyChangedSignal("Text") or nil
	if changed then
		changed:Connect(function()
			if onChanged then
				onChanged(box.Text)
			end
		end)
	end
	return box
end

local function multiRow(parent, label, placeholder, default, height, onChanged)
	height = height or 54
	local wrap = create("Frame", {
		Size = UDim2.new(1, 0, 0, height + 18),
		BackgroundTransparency = 1,
	}, parent)
	mkLabel(wrap, label, 14, THEME.dim, Enum.Font.Gotham, 11)

	local box = create("TextBox", {
		Size = UDim2.new(1, 0, 0, height),
		Position = UDim2.fromOffset(0, 16),
		BackgroundColor3 = THEME.bg,
		BorderSizePixel = 0,
		ClearTextOnFocus = false,
		Font = Enum.Font.Code,
		MultiLine = true,
		PlaceholderText = placeholder or "",
		PlaceholderColor3 = THEME.dim,
		Text = default or "",
		TextSize = 12,
		TextColor3 = THEME.text,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Top,
		TextWrapped = true,
	}, wrap)
	round(box, 6)
	stroke(box)
	create("UIPadding", {
		PaddingLeft = UDim.new(0, 8),
		PaddingRight = UDim.new(0, 8),
		PaddingTop = UDim.new(0, 5),
	}, box)

	local changed = box.GetPropertyChangedSignal and box:GetPropertyChangedSignal("Text") or nil
	if changed then
		changed:Connect(function()
			if onChanged then
				onChanged(box.Text)
			end
		end)
	end
	return box
end

local function sectionTitle(parent, text)
	local l = mkLabel(parent, text, 18, THEME.accent, Enum.Font.GothamBold, 11)
	l.TextXAlignment = Enum.TextXAlignment.Left
	return l
end

local function note(parent, text, color)
	return create("TextLabel", {
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		Font = Enum.Font.Gotham,
		Text = text,
		TextSize = 11,
		TextWrapped = true,
		TextColor3 = color or THEME.dim,
		TextXAlignment = Enum.TextXAlignment.Left,
	}, parent)
end

-- collapsible group. returns the body frame to fill; header toggles it.
-- AutomaticSize.Y on wrap + body means the parent list reflows on collapse.
local function mkGroup(parent, title, open)
	local wrap = create("Frame", {
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
	}, parent)

	local header = create("TextButton", {
		Size = UDim2.new(1, 0, 0, 24),
		BackgroundTransparency = 1,
		AutoButtonColor = false,
		Text = "",
	}, wrap)
	local chev = create("TextLabel", {
		Size = UDim2.fromOffset(14, 24),
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamBold,
		Text = open and "▾" or "▸",
		TextSize = 11,
		TextColor3 = THEME.dim,
	}, header)
	local lbl = create("TextLabel", {
		Size = UDim2.new(1, -18, 1, 0),
		Position = UDim2.fromOffset(16, 0),
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamBold,
		Text = title,
		TextSize = 11,
		TextColor3 = THEME.accent,
		TextXAlignment = Enum.TextXAlignment.Left,
	}, header)

	local body = create("Frame", {
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		Position = UDim2.fromOffset(0, 24),
		BackgroundTransparency = 1,
		Visible = open,
	}, wrap)
	create("UIListLayout", {
		Padding = UDim.new(0, 3),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, body)
	create("UIPadding", {
		PaddingLeft = UDim.new(0, 2),
		PaddingBottom = UDim.new(0, 5),
	}, body)

	local isOpen = open
	connect(header, "MouseButton1Click", function()
		isOpen = not isOpen
		body.Visible = isOpen
		chev.Text = isOpen and "▾" or "▸"
	end)

	connect(header, "MouseEnter", function()
		lbl.TextColor3 = THEME.text
	end)

	connect(header, "MouseLeave", function()
		lbl.TextColor3 = THEME.accent
	end)

	return body
end

-- defs: { { text = "Scan", cb = fn, accent = true, w = 76 }, ... }
local function btnRow(parent, defs)
	local row = create("Frame", {
		Size = UDim2.new(1, 0, 0, 28),
		BackgroundTransparency = 1,
	}, parent)
	create("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		Padding = UDim.new(0, 5),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, row)

	local made = {}
	for i, d in ipairs(defs) do
		local b = mkButton(row, d.text, d.cb, d.accent)
		b.Size = UDim2.fromOffset(d.w or 80, 28)
		b.LayoutOrder = i
		made[#made + 1] = b
	end
	return made
end

local function makeScroll(parent)
	local sc = create("ScrollingFrame", {
		Size = UDim2.new(1, 0, 1, 0),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollBarThickness = 3,
		ScrollBarImageColor3 = THEME.stroke,
		ScrollingDirection = Enum.ScrollingDirection.Y,
	}, parent)
	create("UIListLayout", {
		Padding = UDim.new(0, 4),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, sc)
	create("UIPadding", {
		PaddingTop = UDim.new(0, 6),
		PaddingBottom = UDim.new(0, 10),
		PaddingLeft = UDim.new(0, 8),
		PaddingRight = UDim.new(0, 12),
	}, sc)
	return sc
end

--============================================================================
-- STATE
--============================================================================
local STATE = {
	busy = false,
	cancel = false,
	last = nil,
	lastName = "",
	scripts = nil,
	remotes = nil,
	assets = nil,
	services = nil,
	meta = nil,
	tree = "",
	treeNodes = 0,
	rows = {},
	classes = {},
	strings = {},
	errors = {},
}

local refs = {}

local function setStatus(text, color)
	if refs.status then
		refs.status.Text = text
		refs.status.TextColor3 = color or THEME.dim
	end
end

local function setProgress(pct)
	if not refs.progress then
		return
	end
	pct = math.clamp(pct, 0, 1)
	refs.progress.Size = UDim2.new(pct, 0, 1, 0)
	refs.progress.BackgroundColor3 = pct >= 1 and THEME.ok or THEME.accent
end

local function clearResults()
	for _, r in ipairs(STATE.rows) do
		r.row:Destroy()
	end
	STATE.rows = {}
	if refs.stats then
		refs.stats.Text = ""
	end
end

local function addResult(path, color, script)
	if not refs.list then
		return
	end
	local row = create("TextButton", {
		Size = UDim2.new(1, 0, 0, LAYOUT.rowH),
		BackgroundTransparency = 1,
		AutoButtonColor = false,
		Text = "",
		LayoutOrder = #STATE.rows + 1,
	}, refs.list)

	local dot = create("Frame", {
		Size = UDim2.fromOffset(6, 6),
		Position = UDim2.fromOffset(2, 6),
		BackgroundColor3 = color or THEME.dim,
		BorderSizePixel = 0,
	}, row)
	round(dot, 3)

	local rowText = path
	if script and script.score then
		rowText = string.format("%2d  %s", script.score, path)
		if script.why and #script.why > 0 then
			rowText = rowText .. "  ·  " .. table.concat(script.why, ", ", 1, math.min(#script.why, 4))
		end
	end

	local label = create("TextLabel", {
		Size = UDim2.new(1, -14, 1, 0),
		Position = UDim2.fromOffset(12, 0),
		BackgroundTransparency = 1,
		Font = Enum.Font.Code,
		Text = rowText,
		TextSize = 11,
		TextColor3 = THEME.dim,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
	}, row)

	connect(row, "MouseEnter", function()
		label.TextColor3 = THEME.text
	end)
	connect(row, "MouseLeave", function()
		label.TextColor3 = THEME.dim
	end)

	local lastClick = 0
	connect(row, "MouseButton1Click", function()
		local now = os.clock()
		if script and script.src and now - lastClick <= 0.4 then
			lastClick = 0
			local ok = copyText(script.src)
			if ok then
				setStatus("copied source: " .. path, THEME.ok)
			else
				setStatus("copy failed (no setclipboard)", THEME.bad)
			end
			return
		end
		lastClick = now
		local ok = copyText(path)
		if ok then
			setStatus("copied path: " .. path, THEME.ok)
		else
			setStatus("copy failed (no setclipboard)", THEME.bad)
		end
	end)

	STATE.rows[#STATE.rows + 1] = { row = row, path = path, script = script }
end

local function filterResults()
	local q = ""
	if refs.search then
		q = string.lower(refs.search.Text)
	end
	local shown = 0
	for _, r in ipairs(STATE.rows) do
		if q == "" or string.find(string.lower(r.path), q, 1, true) then
			r.row.Visible = true
			shown = shown + 1
		else
			r.row.Visible = false
		end
	end
	if refs.stats then
		if q == "" then
			refs.stats.Text = string.format("%d rows - click a row to copy its path, double click for source", #STATE.rows)
		else
			refs.stats.Text = string.format("%d / %d rows match", shown, #STATE.rows)
		end
	end
end

--============================================================================
-- SOURCE
--============================================================================
local DECOMPILER, DECOMPILER_NAME, GETBYTECODE, BYTECODE_LISTING

local function initDecompiler()
	for _, n in ipairs({ "decompile", "decompileScript", "unluac", "luau_decompile" }) do
		local v = ENV[n]
		if type(v) == "function" then
			DECOMPILER, DECOMPILER_NAME = v, n
			break
		end
		if type(v) == "table" and type(v.decompile) == "function" then
			DECOMPILER, DECOMPILER_NAME = v.decompile, n .. ".decompile"
			break
		end
	end
	for _, n in ipairs({ "getbytecode", "getBytecode", "getscriptbytecode" }) do
		if type(ENV[n]) == "function" then
			GETBYTECODE = ENV[n]
			break
		end
	end
end
initDecompiler()


-- returns source, method, bytecode. nil source means nothing usable came back
-- every tier is tried. a decompiler that answers "" for one script does not
-- stop the next tier, and the bytecode it left behind still feeds the listing.
-- returns source, method, bytecode. source first (cheapest and exact), then
-- the decompiler, then bytecode: decompile(bytes) and finally a listing.
-- every tier is tried; a decompiler that answers "" for one script does not
-- stop the next tier.
local function readSource(script)
	local okS, src = pcall(function()
		return script.Source
	end)
	if okS and typeof(src) == "string" and #src > 0 then
		return src, "source", nil
	end

	local dErr
	if CFG.useDecompiler and DECOMPILER then
		local ok, out = pcall(DECOMPILER, script)
		if ok and typeof(out) == "string" and #out > 0 then
			return out, "decompiler", nil
		end
		dErr = ok and "decompile returned empty" or tostring(out)
	else
		dErr = DECOMPILER and "decompiler disabled" or "no decompiler found"
	end

	local bc, bErr
	if GETBYTECODE then
		local okB, bytes = pcall(GETBYTECODE, script)
		if okB and typeof(bytes) == "string" and #bytes > 0 then
			bc = bytes
		else
			bErr = okB and "bytecode empty" or tostring(bytes)
		end
	else
		bErr = "no bytecode api"
	end

	if bc and CFG.useDecompiler and DECOMPILER then
		local okD, out2 = pcall(DECOMPILER, bc)
		if okD and typeof(out2) == "string" and #out2 > 0 then
			return out2, "decompiler(bytecode)", bc
		end
	end

	if bc and CFG.bytecodeListing and BYTECODE_LISTING then
		local okL, listing = pcall(BYTECODE_LISTING, bc)
		if okL and typeof(listing) == "string" and #listing > 0 then
			return listing, "bytecode listing", bc
		end
	end

	local why = {}
	why[#why + 1] = "source denied"
	if dErr then
		why[#why + 1] = dErr
	end
	if bErr then
		why[#why + 1] = bErr
	end
	return nil, "blocked", bc, shortStr(table.concat(why, " · "), 160)
end

-- version header + string table. returns the list and the offset just past the
-- header. a non-Luau or truncated blob returns nil instead of throwing.
local function parseStrings(bc)
	if type(bc) ~= "string" or #bc < 2 then
		return nil, nil
	end
	local result, after
	local ok = pcall(function()
		local pos = 1
		local function u8()
			if pos > #bc then
				error("eof")
			end
			local b = string.byte(bc, pos)
			pos = pos + 1
			return b
		end
		local function varint()
			local r, shift = 0, 0
			while true do
				local b = u8()
				r = r + (b % 128) * (2 ^ shift)
				shift = shift + 7
				if b < 128 then
					return r
				end
				if shift > 35 then
					error("varint")
				end
			end
		end
		local version = u8()
		if version < 1 or version > 8 then
			error("version")
		end
		if version >= 4 then
			u8()
			if u8() ~= 0 then
				error("compressed")
			end
		end
		local count = varint()
		if count > 500000 then
			error("count")
		end
		local out = {}
		for _ = 1, count do
			local len = varint()
			if len > 1000000 or pos + len - 1 > #bc then
				error("len")
			end
			out[#out + 1] = string.sub(bc, pos, pos + len - 1)
			pos = pos + len
		end
		result, after = out, pos
	end)
	if ok and type(result) == "table" then
		return result, after
	end
	return nil, nil
end

-- heuristic: walk the blob for length-prefixed printable runs. no format
-- assumptions, so it survives version drift and a scrambled header.
local function sweepStrings(bc, limit)
	local out, seen = {}, {}
	local n = math.min(#bc, 512 * 1024)
	local i = 1
	while i <= n and #out < (limit or 200) do
		local len = string.byte(bc, i)
		if len >= 4 and len <= 120 and i + len <= n then
			local s = string.sub(bc, i + 1, i + len)
			local nxt = string.byte(bc, i + len + 1) or 0
			if (nxt < 32 or nxt > 126) and not string.find(s, "[%c]") and string.find(s, "%a") and not seen[s] then
				seen[s] = true
				out[#out + 1] = s
			end
		end
		i = i + 1
	end
	return out
end

local function bcStrings(bc)
	if type(bc) ~= "string" or #bc < 8 then
		return nil, nil
	end
	local parsed = parseStrings(bc)
	if parsed and #parsed > 0 then
		local out, seen = {}, {}
		for _, s in ipairs(parsed) do
			if #s >= 3 and #s <= 200 and not seen[s] and not string.find(s, "[%c]") and string.find(s, "[%w_]") then
				seen[s] = true
				out[#out + 1] = s
				if #out >= 200 then
					break
				end
			end
		end
		if #out > 0 then
			return out, "table"
		end
	end
	if CFG.extractStrings then
		local swept = sweepStrings(bc, 200)
		if #swept > 0 then
			return swept, "sweep"
		end
	end
	return nil, nil
end

-- last resort: the constant table plus a hex head. no Lua source comes out of
-- this tier, but every string the script carries does.
local function bytecodeListing(bc)
	if type(bc) ~= "string" or #bc < 8 then
		return nil
	end
	local out = {}
	local function line(text)
		out[#out + 1] = text
	end
	line(string.format("-- bytecode listing: %d bytes", #bc))
	line("-- no decompiler answered. strings first, raw bytes after.")
	local strings = parseStrings(bc)
	if strings and #strings > 0 then
		line("")
		line(string.format("--[ STRING TABLE ] (%d)", #strings))
		local shown = 0
		for _, v in ipairs(strings) do
			if #v > 0 then
				shown = shown + 1
				line(string.format("%4d  %q", shown, shortStr((v:gsub("[%c]", " ")), 160)))
			end
			if shown >= 400 then
				break
			end
		end
	end
	local limit = math.min(#bc, 64 * 1024)
	line("")
	line("--[ HEX ] 16 bytes per line")
	for i = 1, limit, 16 do
		local parts = {}
		for j = i, math.min(i + 15, limit) do
			parts[#parts + 1] = string.format("%02x", string.byte(bc, j))
		end
		line(string.format("%08x  %s", i - 1, table.concat(parts, " ")))
	end
	if #bc > limit then
		line(string.format("-- %d of %d bytes shown", limit, #bc))
	end
	return table.concat(out, "\n")
end

BYTECODE_LISTING = bytecodeListing

--============================================================================
-- WALK
--============================================================================
-- signal property per remote class. getconnections wants the signal, not the box.
local REMOTE_SIGNAL = {
	RemoteEvent = "OnClientEvent",
	UnreliableRemoteEvent = "OnClientEvent",
	BindableEvent = "Event",
	RemoteFunction = "OnClientInvoke",
	BindableFunction = "OnInvoke",
}

local function remoteSignal(entry)
	local prop = REMOTE_SIGNAL[entry.cls]
	if not prop or not entry.obj then
		return nil, prop
	end
	local ok, sig = pcall(function()
		return entry.obj[prop]
	end)
	if ok and sig then
		return sig, prop
	end
	return nil, prop
end


-- derived fields the report and json read back; nothing build-dependent
local function annotate(entry)
	local path = entry.path or ""
	entry.name = string.match(path, "([^%.]+)$") or path
	entry.isModule = entry.cls == "ModuleScript"
	return entry
end

local function collect()
	local scripts, remotes, assets, services = {}, {}, {}, {}
	local seen, pathSeen, classes = {}, {}, {}
	local total = 0

	local skip = string.lower(CFG.skipFilter or "")
	local includes = {}
	for i, piece in ipairs(splitList(CFG.includeFilter)) do
		includes[i] = string.lower(piece)
	end

	local pgPrefix = "Players." .. PLAYER_NAME .. ".PlayerGui"
	local psPrefix = "Players." .. PLAYER_NAME .. ".PlayerScripts"

	local function passFilter(path)
		if isCore(path) then
			return false
		end
		if not CFG.includePlayerGui and under(path, pgPrefix) then
			return false
		end
		if not CFG.includePlayerScripts and under(path, psPrefix) then
			return false
		end
		if skip ~= "" and string.find(string.lower(path), skip, 1, true) then
			return false
		end
		if #includes > 0 then
			local lower = string.lower(path)
			local hit = false
			for _, piece in ipairs(includes) do
				if string.find(lower, piece, 1, true) then
					hit = true
					break
				end
			end
			if not hit then
				return false
			end
		end
		return true
	end

	-- detached and gc-harvested instances have no path, so they carry a prefix
	-- that survives dedupe and sorts next to their attached siblings.
	local function uniquePath(path)
		local count = pathSeen[path]
		if not count then
			pathSeen[path] = 1
			return path
		end
		pathSeen[path] = count + 1
		return path .. " #" .. (count + 1)
	end

	local function addScript(obj, origin)
		if seen[obj] then
			return
		end
		seen[obj] = true
		local okP, parent = pcall(function()
			return obj.Parent
		end)
		local detached = okP and parent == nil
		local path = fullPath(obj)
		if detached then
			path = "(detached) " .. path
		end
		if not detached and not passFilter(path) then
			return
		end
		scripts[#scripts + 1] = annotate({
			obj = obj,
			path = uniquePath(path),
			cls = obj.ClassName,
			origin = origin or "tree",
		})
	end

	local function addRemote(obj, origin)
		if not CFG.remotes or seen[obj] then
			return
		end
		local cls = obj.ClassName
		if (cls == "BindableEvent" or cls == "BindableFunction") and not CFG.includeBindables then
			return
		end
		seen[obj] = true
		local path = fullPath(obj)
		local okP, parent = pcall(function()
			return obj.Parent
		end)
		if okP and parent == nil then
			path = "(detached) " .. path
		elseif isCore(path) then
			return
		end
		remotes[#remotes + 1] = { obj = obj, path = uniquePath(path), cls = cls, origin = origin or "tree" }
	end

	local function addAsset(obj)
		if not CFG.assets then
			return
		end
		local path = fullPath(obj)
		if isCore(path) then
			return
		end
		local id, prop = assetValue(obj)
		if id then
			assets[#assets + 1] = { path = path, cls = obj.ClassName, prop = prop, id = id }
		end
	end

	local function harvest(obj, origin)
		if typeof(obj) ~= "Instance" then
			return
		end
		local cls = obj.ClassName
		classes[cls] = (classes[cls] or 0) + 1
		if SCRIPT_CLASSES[cls] then
			addScript(obj, origin)
		elseif REMOTE_CLASSES[cls] then
			addRemote(obj, origin)
		elseif ASSET_PROPS[cls] then
			addAsset(obj)
		end
	end

	local okDesc, descendants = pcall(function()
		return game:GetDescendants()
	end)
	if okDesc then
		for i, obj in ipairs(descendants) do
			total = total + 1
			harvest(obj, "tree")
			if i % 2000 == 0 then
				task.wait()
			end
		end
	end

	if CFG.includeNilInstances and type(ENV.getnilinstances) == "function" then
		local ok, list = pcall(ENV.getnilinstances)
		if ok and type(list) == "table" then
			for i, obj in ipairs(list) do
				if typeof(obj) == "Instance" then
					total = total + 1
					harvest(obj, "nil")
				end
				if i % 2000 == 0 then
					task.wait()
				end
			end
		end
	end

	if CFG.includeRegistry then
		for _, fnName in ipairs({ "getloadedmodules", "getrunningscripts", "getscripts", "getmodules" }) do
			local fn = ENV[fnName]
			if type(fn) == "function" then
				local ok, list = pcall(fn)
				if ok and type(list) == "table" then
					for _, obj in ipairs(list) do
						if typeof(obj) == "Instance" and SCRIPT_CLASSES[obj.ClassName] then
							harvest(obj, fnName)
						end
					end
				end
			end
		end
		for _, fnName in ipairs({ "getgc", "getreg" }) do
			local fn = ENV[fnName]
			if type(fn) == "function" then
				local ok, list = pcall(fn)
				if ok and type(list) == "table" then
					local n = 0
					for _, v in pairs(list) do
						n = n + 1
						if n > PROBE.gcValueCap then
							break
						end
						if typeof(v) == "Instance" and SCRIPT_CLASSES[v.ClassName] then
							harvest(v, fnName)
						end
						if n % 2000 == 0 then
							task.wait()
						end
					end
				end
			end
		end
	end

	if CFG.gcInstances and type(ENV.getgc) == "function" then
		local okPool, pool = pcall(ENV.getgc)
		if not okPool or type(pool) ~= "table" then
			okPool, pool = pcall(ENV.getgc, true)
		end
		if okPool and type(pool) == "table" then
			local found, n = 0, 0
			for _, v in pairs(pool) do
				n = n + 1
				if n > PROBE.gcValueCap then
					break
				end
				if typeof(v) == "Instance" then
					found = found + 1
					harvest(v, "gc")
				elseif type(v) == "table" then
					local scanned = 0
					for _, vv in pairs(v) do
						scanned = scanned + 1
						if scanned > 12 then
							break
						end
						if typeof(vv) == "Instance" then
							found = found + 1
							harvest(vv, "gc")
						end
					end
				end
				if n % 1000 == 0 then
					task.wait()
				end
			end
			total = total + found
		end
	end

	table.sort(scripts, function(a, b)
		return a.path < b.path
	end)
	table.sort(remotes, function(a, b)
		return a.path < b.path
	end)
	table.sort(assets, function(a, b)
		return a.path < b.path
	end)

	if CFG.services then
		local okKids, kids = pcall(function()
			return game:GetChildren()
		end)
		if okKids then
			for _, child in ipairs(kids) do
				local ok, svc = pcall(game.GetService, game, child.ClassName)
				if ok and svc == child then
					local okC, count = pcall(function()
						return #child:GetChildren()
					end)
					services[#services + 1] = { name = child.ClassName, children = okC and count or 0 }
				end
			end
		end
		table.sort(services, function(a, b)
			return a.name < b.name
		end)
	end

	return scripts, remotes, assets, services, total, classes
end

--============================================================================
-- FOCUS (choose the scripts worth reading when the goal is exploit tooling)
--============================================================================
-- two passes. the cheap one scores path, class and name only, so the decompiler
-- is never paid for a decorative UI script. the source pass adds the evidence
-- that actually matters: remote calls, requires, service lookups, character
-- logic. every point carries a reason string, so a row explains its own rank.

local FOCUS_TOKENS = {
	{ "FireServer", 4, "remote-send" },
	{ "InvokeServer", 4, "remote-invoke" },
	{ "OnClientEvent", 4, "remote-recv" },
	{ "OnClientInvoke", 4, "remote-invoke-recv" },
	{ "GetRemote", 3, "remote-lookup" },
	{ "ReplicatedStorage", 2, "uses-replicated" },
	{ "GetService", 1, "service" },
	{ "WaitForChild", 1, "async-tree" },
	{ "require", 1, "require" },
	{ "GetAttribute", 1, "attr" },
	{ "Humanoid", 1, "character" },
	{ "Character", 1, "character" },
	{ "task.spawn", 1, "async" },
}

-- decorative UI code is the main source of noise in a client dump
local FOCUS_UI = {
	"UDim2", "TextLabel", "TextButton", "ImageLabel", "ScrollingFrame",
	"UIListLayout", "UIPadding", "UICorner", "ScreenGui", "TweenService",
}

-- leaf-name hints, lowercase substrings. capped after summing so a name like
-- PlayerDataClientService cannot run the score away on its own.
local FOCUS_NAME = {
	anticheat = 4,
	controller = 3,
	config = 3,
	settings = 3,
	network = 3,
	remote = 3,
	packet = 3,
	replicator = 3,
	client = 2,
	service = 2,
	core = 2,
	main = 2,
	handler = 2,
	combat = 2,
	weapon = 2,
	inventory = 2,
	economy = 2,
	security = 2,
	admin = 2,
	framework = 2,
	loader = 2,
	boot = 2,
	init = 2,
	net = 2,
	module = 1,
	shared = 1,
	game = 1,
	player = 1,
	data = 1,
}

-- fullPath currently roots at the DataModel name, so scoring strips it. the
-- scoring must not depend on that prefix either way.
local function normPath(path)
	path = tostring(path or "")
	path = path:gsub("^%(detached%) ", "")
	path = path:gsub("^Game%.", "")
	path = path:gsub("^game%.", "")
	return path
end

local function bump(entry, points, reason)
	if points == 0 then
		return
	end
	entry.score = (entry.score or 0) + points
	local why = entry.why
	if not why then
		why = {}
		entry.why = why
	end
	why[#why + 1] = reason
end

local function focusNoise(entry)
	local path = normPath(entry.path)
	if string.find(path, "CoreGui", 1, true)
		or string.find(path, "CoreScripts", 1, true)
		or string.find(path, "CorePackages", 1, true) then
		return "core"
	end
	return nil
end

local function scoreMeta(entry)
	entry.score, entry.why = 0, {}
	local path = normPath(entry.path)
	local leaf = string.match(path, "([^%.]+)$") or path

	if under(path, "ReplicatedStorage") then
		bump(entry, 2, "replicated")
	end
	if under(path, "ReplicatedFirst") then
		bump(entry, 2, "replicatedfirst")
	end
	if string.find(path, "PlayerScripts", 1, true) then
		bump(entry, 3, "player-scripts")
	end
	if string.find(path, "StarterCharacterScripts", 1, true) then
		bump(entry, 2, "character-scripts")
	end
	if under(path, "PlayerGui") or under(path, "StarterGui")
		or string.find(path, "PlayerGui", 1, true)
		or string.find(path, "StarterGui", 1, true) then
		bump(entry, 1, "gui")
	end
	if entry.cls == "ModuleScript" then
		bump(entry, 2, "module")
	end
	if string.find(path, ".Packages.", 1, true)
		or string.find(path, ".Vendor.", 1, true)
		or string.find(path, ".node_modules.", 1, true) then
		bump(entry, -3, "vendor")
	end

	local low = string.lower(leaf)
	local nameScore = 0
	for token, points in pairs(FOCUS_NAME) do
		if string.find(low, token, 1, true) then
			nameScore = nameScore + points
		end
	end
	bump(entry, math.min(nameScore, 6), "name")

	return entry.score
end

local function hitCount(src, token, cap)
	local n, i = 0, 1
	while n < (cap or 8) do
		local at = string.find(src, token, i, true)
		if not at then
			break
		end
		n = n + 1
		i = at + #token
	end
	return n
end

local function scoreSource(entry)
	local src = entry.src
	if not src or #src == 0 then
		return entry.score or 0
	end
	local remote = false
	for _, def in ipairs(FOCUS_TOKENS) do
		local n = hitCount(src, def[1])
		if n > 0 then
			bump(entry, def[2], def[3])
			if def[2] >= 4 then
				remote = true
				if n >= 4 then
					bump(entry, 2, def[3] .. "-hub")
				end
			end
		end
	end

	local ui = 0
	for _, token in ipairs(FOCUS_UI) do
		if string.find(src, token, 1, true) then
			ui = ui + 1
		end
	end
	if ui >= 6 then
		bump(entry, remote and -1 or -4, remote and "ui-heavy" or "ui-only")
	end

	local sharedModule = entry.cls == "ModuleScript"
		and (under(normPath(entry.path), "ReplicatedStorage") or under(normPath(entry.path), "ReplicatedFirst"))
	if #src < 200 then
		if not sharedModule then
			bump(entry, -2, "tiny")
		end
	elseif #src >= 2000 and #src <= 400000 then
		bump(entry, 1, "size")
	end
	return entry.score or 0
end

local function splitSegs(path)
	local segs = {}
	for part in string.gmatch(path or "", "[^%.]+") do
		segs[#segs + 1] = part
	end
	return segs
end

-- text inside the call whose "(" sits at p, nesting and quoted strings
-- respected. returns text, position after the closing ")". nil if unterminated
-- inside a sane bound.
local function scanCall(src, p)
	local depth, quote = 0, nil
	local i, n = p, #src
	while i <= n and i - p <= 400 do
		local c = string.sub(src, i, i)
		if quote then
			if c == "\\" then
				i = i + 1
			elseif c == quote then
				quote = nil
			end
		elseif c == '"' or c == "'" then
			quote = c
		elseif c == "(" then
			depth = depth + 1
		elseif c == ")" then
			depth = depth - 1
			if depth == 0 then
				return string.sub(src, p + 1, i - 1), i + 1
			end
		end
		i = i + 1
	end
	return nil
end

local function requireTargets(src)
	local out = {}
	if not src then
		return out
	end
	local i, guard = 1, 0
	while guard < 200 do
		local at = string.find(src, "require", i, true)
		if not at then
			break
		end
		guard = guard + 1
		local open = string.find(src, "(", at + 7, true)
		if open and open - at <= 16 then
			local expr, after = scanCall(src, open)
			if expr then
				expr = expr:gsub("%s+", "")
				if #expr > 0 and #expr <= 160
					and not string.find(expr, "[%[%]]")
					and string.find(expr, '^[%w_%.:%(%)%"\']+$') then
					out[#out + 1] = expr
				end
				i = after
			else
				i = at + 7
			end
		else
			i = at + 7
		end
	end
	return out
end

-- literal require expressions only. needs no env, no execution, no require().
local function resolveRequireExpr(basePath, expr)
	expr = tostring(expr or ""):gsub("%s+", "")
	expr = expr:gsub("^%(", ""):gsub("%)$", "")
	if expr == "" then
		return nil
	end
	expr = expr:gsub('^game:GetService%("([%w_]+)"%)(.*)$', "%1%2")
	expr = expr:gsub("^game%.GetService%(\"([%w_]+)\"%)(.*)$", "%1%2")
	expr = expr:gsub("^game%.GetService%('([%w_]+)'%)(.*)$", "%1%2")
	expr = expr:gsub("^game%.", "")
	expr = expr:gsub("^workspace%.", "Workspace.")

	local segs
	if string.sub(expr, 1, 6) == "script" then
		segs = splitSegs(basePath)
		local rest = string.sub(expr, 7)
		for part in string.gmatch(rest, "%.([%w_]+)") do
			if part == "Parent" then
				if #segs > 0 then
					segs[#segs] = nil
				end
			elseif part ~= "Name" then
				segs[#segs + 1] = part
			end
		end
	elseif string.find(expr, "^[%w_%.]+$") then
		segs = splitSegs(expr)
	else
		return nil
	end
	if #segs == 0 then
		return nil
	end
	return table.concat(segs, ".")
end

-- games usually hold the service in a local alias (local RS = ...; RS.Foo.Bar),
-- so a require expression often has no resolvable root. index the script set by
-- its trailing 2 and 3 segments and match those, but only when unique.
local function buildSuffixIndex(lookup)
	local by2, by3 = {}, {}
	for path in pairs(lookup) do
		local segs = splitSegs(path)
		if #segs >= 2 then
			local key2 = table.concat(segs, ".", #segs - 1)
			if by2[key2] == nil then
				by2[key2] = path
			elseif by2[key2] ~= path then
				by2[key2] = false
			end
		end
		if #segs >= 3 then
			local key3 = table.concat(segs, ".", #segs - 2)
			if by3[key3] == nil then
				by3[key3] = path
			elseif by3[key3] ~= path then
				by3[key3] = false
			end
		end
	end
	return { by2 = by2, by3 = by3 }
end

local function resolveTarget(expr, basePath, lookup, index)
	local direct = resolveRequireExpr(basePath, expr)
	if direct and lookup[direct] then
		return direct
	end
	if not index then
		return nil
	end
	local segs = splitSegs(expr)
	for n = math.min(#segs, 3), 2, -1 do
		local key = table.concat(segs, ".", #segs - n + 1)
		local hit = (n == 3 and index.by3[key]) or (n == 2 and index.by2[key]) or nil
		if hit then
			return hit
		end
	end
	return nil
end

local function scoreDesc(a, b)
	local sa, sb = a.score or 0, b.score or 0
	if sa == sb then
		return a.path < b.path
	end
	return sa > sb
end

-- cheap pass: drop core noise, score everything else, cap the decompile cost
local function focusCandidates(scripts)
	local kept, dropped = {}, {}
	local function drop(key)
		dropped[key] = (dropped[key] or 0) + 1
	end

	local floor = CFG.usefulOnly and (CFG.metaMin or 0) or -math.huge
	for _, s in ipairs(scripts) do
		local noise = focusNoise(s)
		if noise then
			drop(noise)
		else
			local sc = scoreMeta(s)
			if sc >= floor then
				kept[#kept + 1] = s
			else
				drop("low-score")
			end
		end
	end

	table.sort(kept, scoreDesc)

	local cap = CFG.usefulOnly and (CFG.candidateCap or 0) or 0
	if cap > 0 and #kept > cap then
		for i = #kept, cap + 1, -1 do
			kept[i] = nil
			drop("over-cap")
		end
	end
	return kept, dropped
end

-- source pass: keep by score, then pull in the modules the kept scripts
-- require, because shared config and remote-name tables live there.
local function focusSelect(cands, lookup)
	local ranked = {}
	for _, s in ipairs(cands) do
		ranked[#ranked + 1] = s
	end
	table.sort(ranked, scoreDesc)

	local selected, chosen = {}, {}
	local limit = CFG.usefulOnly and (CFG.usefulCap or 0) or 0

	for _, s in ipairs(ranked) do
		if limit > 0 and #selected >= limit then
			break
		end
		if not CFG.usefulOnly or (s.score or 0) >= CFG.usefulMin then
			chosen[s.path] = true
			selected[#selected + 1] = s
		end
	end

	if CFG.followRequires and lookup then
		setStatus("following requires...", THEME.text)
		local index = buildSuffixIndex(lookup)
		local queue, qi = {}, 1
		for _, s in ipairs(selected) do
			queue[#queue + 1] = s
		end
		while qi <= #queue and (limit == 0 or #selected < limit + 60) do
			local s = queue[qi]
			qi = qi + 1
			for _, expr in ipairs(requireTargets(s.src)) do
				local target = resolveTarget(expr, normPath(s.path), lookup, index)
				local hit = target and lookup[target]
				if hit and not chosen[hit.path] and not focusNoise(hit) then
					chosen[hit.path] = true
					if not hit.src then
						local okR, rsrc, rmethod, rbc = pcall(readSource, hit.obj)
						if okR and rsrc then
							hit.src, hit.method, hit.bc = rsrc, rmethod, rbc
							hit.ms = 0
							hit.attrs = hit.attrs or ""
							hit.tags = hit.tags or ""
						end
					end
					if hit.src then
						if CFG.maxSourceChars > 0 and #hit.src > CFG.maxSourceChars then
							hit.src = string.sub(hit.src, 1, CFG.maxSourceChars)
							hit.truncated = true
						end
						hit.why = hit.why or {}
						hit.why[#hit.why + 1] = "required"
						hit.promoted = true
						selected[#selected + 1] = hit
						queue[#queue + 1] = hit
					end
				end
			end
		end
	end

	table.sort(selected, function(a, b)
		return a.path < b.path
	end)
	return selected
end

--============================================================================
-- DEEP probe (runtime, beyond the instance tree)
--============================================================================
local GINFO = ENV.getinfo or (type(debug) == "table" and debug.getinfo) or nil
local GUP = ENV.getupvalue or (type(debug) == "table" and debug.getupvalue) or nil

local function fnSite(fn)
	if not GINFO then
		return "?", "?"
	end
	local ok, info = pcall(GINFO, fn, "sl")
	if ok and type(info) == "table" then
		return tostring(info.short_src or info.source or "?"), tostring(info.currentline or info.linedefined or "?")
	end
	return "?", "?"
end


--============================================================================
local function deepScan(scripts, remotes)
	local out = {}
	local extras = { strings = {} }
	local seenString = {}
	local function line(s)
		out[#out + 1] = s
	end

	local function descv(v)
		if type(v) == "string" then
			return '"' .. shortStr((v:gsub("[%c]", " ")), 120) .. '"'
		end
		if typeof(v) == "Instance" then
			return "Instance<" .. tostring(v.ClassName) .. "> " .. fullPath(v)
		end
		return describeValue(v)
	end

	local function resolveNode(path)
		local node = game
		for piece in string.gmatch(path, "[^%.]+") do
			local ok, nxt = pcall(function()
				return node:FindFirstChild(piece)
			end)
			if not ok or not nxt then
				return nil
			end
			node = nxt
		end
		return node
	end

	local function upvalueLines(fn, indent, depth, seenFn, seenTbl)
		if not GUP or depth > PROBE.upvalueDepth then
			return
		end
		if seenFn[fn] then
			return
		end
		seenFn[fn] = true
		for u = 1, 32 do
			local okU, nm, uv = pcall(GUP, fn, u)
			if not okU or not nm then
				break
			end
			seenTbl.count = seenTbl.count + 1
			if seenTbl.count > PROBE.upvalueCap then
				return
			end
			line(string.format("%s^ %-18s %s", indent, tostring(nm), descv(uv)))
			if type(uv) == "table" then
				if not seenTbl[uv] then
					seenTbl[uv] = true
					local ks, kn = tableKeys(uv, 10)
					line(string.format("%s  fields(%d): %s", indent, kn, ks))
				end
			elseif typeof(uv) == "function" and depth < PROBE.upvalueDepth then
				upvalueLines(uv, indent .. " ", depth + 1, seenFn, seenTbl)
			end
		end
	end

	if CFG.deepGC then
		line("--[ DEEP: GC CLOSURES ]")
		local pool, seenFn = {}, {}
		for _, name in ipairs({ "getgc", "getreg" }) do
			local fn = ENV[name]
			if type(fn) == "function" then
				local ok, list = pcall(fn)
				if ok and type(list) == "table" then
					for _, v in ipairs(list) do
						if type(v) == "function" then
							pool[#pool + 1] = v
						end
					end
				end
			end
		end
		local groups, order = {}, {}
		local inspected = math.min(#pool, PROBE.gcCap)
		for n = 1, inspected do
			local fn = pool[n]
			if not seenFn[fn] then
				seenFn[fn] = true
				if GINFO then
					local ok, info = pcall(GINFO, fn, "s")
					if ok and type(info) == "table" then
						local src = tostring(info.short_src or info.source or "?")
						local key = src .. ":" .. tostring(info.linedefined or 0)
						local g = groups[key]
						if not g then
							g = { src = src, line = tonumber(info.linedefined) or 0, n = 0, rep = fn }
							groups[key] = g
							order[#order + 1] = key
						end
						g.n = g.n + 1
					end
				end
			end
			if n % 500 == 0 then
				task.wait()
			end
		end
		table.sort(order)
		line(string.format("-- %d closures inspected, %d sites", inspected, #order))
		local sites = 0
		for _, key in ipairs(order) do
			if sites >= 200 then
				line(string.format("-- ... %d more sites", #order - sites))
				break
			end
			sites = sites + 1
			local g = groups[key]
			line(string.format("---- %s:%d | %d closure(s)", g.src, g.line, g.n))
			if sites <= 30 then
				upvalueLines(g.rep, " ", 1, {}, { count = 0 })
			end
		end
		line("")
	end

	if CFG.deepGameEnv and type(ENV.getrenv) == "function" then
		line("--[ DEEP: GAME ENVIRONMENT (getrenv) ]")
		local ok, env = pcall(ENV.getrenv)
		if not ok or type(env) ~= "table" then
			line(" unavailable: " .. safeToString(env))
		else
			local keys = {}
			for k in pairs(env) do
				keys[#keys + 1] = k
			end
			table.sort(keys, function(a, b)
				return safeToString(a) < safeToString(b)
			end)
			line(string.format("-- %d globals", #keys))
			for n = 1, math.min(#keys, PROBE.globalCap) do
				local k = keys[n]
				local okV, v = pcall(function()
					return env[k]
				end)
				if okV then
					local t = typeof(v)
					if t == "Instance" or t == "function" or t == "table" or t == "string" or t == "number" or t == "boolean" then
						line(string.format(" %-24s %s", safeToString(k), descv(v)))
					end
				end
			end
			if #keys > PROBE.globalCap then
				line(string.format(" ... %d more globals", #keys - PROBE.globalCap))
			end
		end
		line("")
	end

	local SIGNAL_NAMES = {
		"Changed", "AttributeChanged", "ChildAdded", "ChildRemoved", "DescendantAdded",
		"DescendantRemoving", "AncestryChanged", "Destroying", "OnClientEvent",
		"OnClientInvoke", "OnServerEvent", "OnServerInvoke", "Event", "OnInvoke",
		"Clicked", "Activated", "MouseButton1Click", "MouseButton2Click", "MouseEnter",
		"MouseLeave", "Triggered", "Touched", "TouchEnded", "InputBegan", "InputChanged",
		"InputEnded", "FocusLost", "FocusReleased", "SelectionChanged", "StateChanged",
		"HealthChanged", "Died", "Jumping", "Landed", "Running", "Play", "Stopped",
		"DidLoop", "Loaded", "Equipped", "Unequipped", "Heartbeat", "Stepped",
		"PreSimulation", "PostSimulation", "RenderStepped",
	}

	if CFG.deepSignals and type(ENV.getconnections) == "function" then
		line("--[ DEEP: SIGNAL INVENTORY ]")
		local objects, nObj = {}, 0
		for _, path in ipairs(splitList(PROBE.paths)) do
			local node = resolveNode(path)
			if node then
				nObj = nObj + 1
				objects[#objects + 1] = node
				local okD, kids = pcall(function()
					return node:GetDescendants()
				end)
				if okD then
					for _, c in ipairs(kids) do
						if nObj >= PROBE.signalObjects then
							break
						end
						nObj = nObj + 1
						objects[#objects + 1] = c
					end
				end
			end
		end
		if nObj == 0 then
			line(" no probe paths resolved")
		end
		local hits = 0
		for n, obj in ipairs(objects) do
			if n % 100 == 0 then
				task.wait()
			end
			if hits >= PROBE.signalCap then
				break
			end
			for _, prop in ipairs(SIGNAL_NAMES) do
				local ok, sig = pcall(function()
					return obj[prop]
				end)
				if ok and typeof(sig) == "RBXScriptSignal" then
					local okC, conns = pcall(ENV.getconnections, sig)
					if okC and type(conns) == "table" and #conns > 0 then
						hits = hits + 1
						line(string.format("---- %s.%s | %d conn(s)", fullPath(obj), prop, #conns))
						for j = 1, math.min(#conns, 6) do
							local c = conns[j]
							local where = "?"
							local okF, f = pcall(function()
								return c.Function
							end)
							if okF and type(f) == "function" then
								where = fnSite(f)
							end
							local okE, en = pcall(function()
								return c.Enabled
							end)
							line(string.format("  [%d] %s | %s", j, where, okE and (en and "on" or "off") or "?"))
						end
						if hits >= PROBE.signalCap then
							break
						end
					end
				end
			end
		end
		line(string.format("-- objects walked: %d | signals with listeners: %d", nObj, hits))
		line("")
	end

	if CFG.deepEnv then
		local getenvfn = ENV.getsenv
		line("--[ DEEP: SCRIPT ENVIRONMENTS ]")
		if type(getenvfn) ~= "function" then
			line(" getsenv unavailable")
		else
			local nScript = 0
			for _, s in ipairs(scripts) do
				if nScript >= PROBE.envCap then
					break
				end
				if s.obj then
					local ok, env = pcall(getenvfn, s.obj)
					if ok and type(env) == "table" then
						nScript = nScript + 1
						line("---- " .. tostring(s.path))
						local keys = {}
						for k in pairs(env) do
							keys[#keys + 1] = k
						end
						table.sort(keys, function(a, b)
							return safeToString(a) < safeToString(b)
						end)
						line(string.format(" env keys: %d", #keys))
						local shown = 0
						for _, k in ipairs(keys) do
							if shown >= 60 then
								line(string.format(" ... %d more keys", #keys - shown))
								break
							end
							local okV, v = pcall(function()
								return env[k]
							end)
							local t = okV and typeof(v) or "?"
							if t == "Instance" or t == "function" or t == "table" or t == "string" then
								shown = shown + 1
								line(string.format(" %-24s %s", safeToString(k), descv(v)))
								if type(v) == "table" then
									local ks, kn = tableKeys(v, 10)
									line(string.format("  fields(%d): %s", kn, ks))
								elseif type(v) == "function" and shown <= 25 then
									upvalueLines(v, "  ", 1, {}, { count = 0 })
								end
							end
						end
					end
				end
				if nScript % 20 == 0 then
					task.wait()
				end
			end
			line(string.format("-- environments dumped: %d", nScript))
		end
		line("")
	end

	if CFG.deepConn and type(ENV.getconnections) == "function" then
		line("--[ DEEP: REMOTE CONNECTIONS ]")
		local n = 0
		for _, r in ipairs(remotes) do
			if n >= PROBE.connCap then
				break
			end
			local sig, prop = remoteSignal(r)
			if sig then
				local ok, conns = pcall(ENV.getconnections, sig)
				if ok and type(conns) == "table" and #conns > 0 then
					n = n + 1
					line(string.format("---- %s | %s | %s | %d listener(s)", r.cls, r.path, tostring(prop), #conns))
					for j = 1, math.min(#conns, 12) do
						local c = conns[j]
						local where = "?"
						local okF, f = pcall(function()
							return c.Function
						end)
						if okF and type(f) == "function" then
							where = fnSite(f)
						end
						local okE, en = pcall(function()
							return c.Enabled
						end)
						line(string.format(" [%d] %s | %s", j, where, okE and (en and "on" or "off") or "?"))
						if j <= 2 and okF and type(f) == "function" then
							upvalueLines(f, "   ", 1, {}, { count = 0 })
						end
					end
					if #conns > 12 then
						line(string.format(" ... %d more listeners", #conns - 12))
					end
				end
			end
		end
		line(string.format("-- remotes with listeners: %d", n))
		line("")
	end

	if CFG.deepHidden then
		line("--[ DEEP: HIDDEN PROPERTIES ]")
		if type(ENV.gethiddenproperty) ~= "function" then
			line(" gethiddenproperty unavailable")
		else
			local n = 0
			for _, path in ipairs(splitList(PROBE.paths)) do
				local node = resolveNode(path)
				if node then
					local ok, t = pcall(ENV.gethiddenproperty, node)
					if ok and type(t) == "table" then
						local ks, kn = tableKeys(t, 40)
						line(string.format("---- %s (%d)", path, kn))
						line(" " .. ks)
						n = n + 1
					end
					local okD, kids = pcall(function()
						return node:GetDescendants()
					end)
					if okD then
						for k = 1, math.min(#kids, 60) do
							local kid = kids[k]
							local okH, ht = pcall(ENV.gethiddenproperty, kid)
							if okH and type(ht) == "table" then
								local ks, kn = tableKeys(ht, 16)
								if kn > 0 then
									line(string.format(" %s | %d hidden: %s", fullPath(kid), kn, ks))
									n = n + 1
								end
							end
							if n >= 120 then
								break
							end
						end
					end
				end
				if n >= 120 then
					break
				end
			end
			line(string.format("-- %d objects with hidden props", n))
		end
		line("")
	end

	if CFG.deepProto then
		line("--[ DEEP: NESTED PROTOS ]")
		local getprotos = ENV.getprotos
		if type(getprotos) ~= "function" then
			line(" getprotos unavailable")
		else
			local n = 0
			for _, s in ipairs(scripts) do
				if n >= PROBE.protoCap then
					line(string.format("-- ... %d more scripts", #scripts - n))
					break
				end
				if s.obj then
					local ok, protos = pcall(getprotos, s.obj)
					if ok and type(protos) == "table" and #protos > 1 then
						n = n + 1
						line(string.format("---- %s | %d protos", s.path, #protos))
						for k = 1, math.min(#protos, 8) do
							local src, ln = fnSite(protos[k])
							line(string.format(" [%d] %s:%s", k, tostring(src), tostring(ln)))
							upvalueLines(protos[k], "   ", 1, {}, { count = 0 })
						end
					end
				end
			end
			line(string.format("-- %d scripts with nested protos", n))
		end
		line("")
	end

	if CFG.extractConstants then
		line("--[ DEEP: BYTECODE STRINGS ]")
		local getbc = GETBYTECODE or ENV.getbytecode or ENV.getscriptbytecode
		if type(getbc) ~= "function" then
			line(" getbytecode unavailable")
		else
			local done = 0
			local urls, modpaths = {}, {}
			for _, s in ipairs(scripts) do
				if done < 400 and s.obj then
					local bc = s.bc
					if not bc then
						local okB, bytes = pcall(getbc, s.obj)
						if okB and typeof(bytes) == "string" and #bytes > 0 then
							bc = bytes
							s.bc = bytes
						end
					end
					if bc then
						local list, how = bcStrings(bc)
						if list then
							s.consts = list
							done = done + 1
							line(string.format("---- %s | %d strings | %s", s.path, #list, tostring(how)))
							for k = 1, math.min(#list, 60) do
								local v = list[k]
								local kind = stringKind(v)
								if not seenString[v] then
									seenString[v] = true
									if #extras.strings < 800 then
										extras.strings[#extras.strings + 1] = v
									end
									if kind == "url" and #urls < 120 then
										urls[#urls + 1] = v
									elseif kind == "modulepath" and #modpaths < 120 then
										modpaths[#modpaths + 1] = v
									end
								end
							end
							line(" " .. table.concat(list, " | "):sub(1, 2000))
						end
					end
				end
			end
			line(string.format("-- %d scripts yielded constants", done))
			if #urls > 0 then
				line("-- urls")
				for k = 1, math.min(#urls, 40) do
					line(" " .. urls[k])
				end
			end
			if #modpaths > 0 then
				line("-- require paths")
				for k = 1, math.min(#modpaths, 40) do
					line(" " .. modpaths[k])
				end
			end
		end
		line("")
	end

	return table.concat(out, "\n"), extras
end

-- REPORT
--============================================================================
local function scriptSection(s)
	local head = {
		"--[" .. s.path .. "]",
		"-- Script path: " .. s.path,
		string.format("-- Decompile time: %.2f ms", tonumber(s.ms) or 0),
		"-- Class: " .. tostring(s.cls) .. "   |   Method: " .. tostring(s.method or "blocked") .. "   |   Origin: " .. tostring(s.origin or "tree"),
	}
	if s.attrs and s.attrs ~= "" then
		head[#head + 1] = "-- Attributes: { " .. s.attrs .. " }"
	end
	if s.tags and s.tags ~= "" then
		head[#head + 1] = "-- Tags: { " .. s.tags .. " }"
	end
	if s.consts and #s.consts > 0 then
		local shown = {}
		for i = 1, math.min(#s.consts, 24) do
			shown[i] = s.consts[i]
		end
		head[#head + 1] = "-- Constants: " .. table.concat(shown, ", ") .. (#s.consts > 24 and " ..." or "")
	end
	if s.bc then
		head[#head + 1] = string.format("-- Bytecode: %d bytes", #s.bc)
	end
	head[#head + 1] = ""
	local body = s.src
	if body and CFG.reportSourceChars and CFG.reportSourceChars > 0 and #body > CFG.reportSourceChars then
		body = string.sub(body, 1, CFG.reportSourceChars)
			.. "\n\n-- [source excerpt capped at " .. tostring(CFG.reportSourceChars)
			.. " chars - the .src file holds the whole thing]"
	end
	if s.truncated then
		head[#head + 1] = "-- Note: source hit the " .. tostring(CFG.maxSourceChars) .. " char hard cap and was cut"
	end
	head[#head + 1] = body or ("-- [[ blocked ]] source not reachable from the client\n-- class: " .. tostring(s.cls))
	head[#head + 1] = ""
	return table.concat(head, "\n")
end




local function buildReport(scripts, remotes, assets, services, meta)
	meta = meta or {}
	local out = { "-- GAME DUMP --", "" }
	out[#out + 1] = "-- Game: " .. safeToString(game.Name)
	out[#out + 1] = "-- PlaceId: " .. tostring(game.PlaceId)
	out[#out + 1] = "-- JobId: " .. tostring(game.JobId)
	out[#out + 1] = "-- Player: " .. PLAYER_NAME .. " (@" .. PLAYER_ID .. ")"
	out[#out + 1] = "-- Executor: " .. EXECUTOR
	out[#out + 1] = "-- Decompiler: " .. tostring(DECOMPILER_NAME or "none (source only)")
	out[#out + 1] = "-- Dumped: " .. os.date("%Y-%m-%d %H:%M:%S")
	out[#out + 1] = string.format("-- Instances walked: %d | scripts: %d | readable: %d | blocked: %d", tonumber(meta.instances) or 0, #scripts, tonumber(meta.okCount) or 0, tonumber(meta.blocked) or 0)
	out[#out + 1] = string.format("-- Time: %.2fs%s", tonumber(meta.elapsed) or 0, meta.cancelled and " (cancelled)" or "")
	if meta.focus then
		out[#out + 1] = string.format("-- Focus: %s | kept %d of %d | read %d | skipped %d",
			tostring(meta.focus.mode or "?"), tonumber(meta.focus.selected) or 0, tonumber(meta.focus.found) or 0,
			tonumber(meta.focus.read) or 0, tonumber(meta.focus.skipped) or 0)
		local dropped = meta.focus.dropped or {}
		local partsF = {}
		for _, key in ipairs(sortedKeys(dropped)) do
			partsF[#partsF + 1] = tostring(key) .. " " .. tostring(dropped[key])
		end
		if #partsF > 0 then
			out[#out + 1] = "-- Focus dropped: " .. table.concat(partsF, " · ")
		end
	end
	out[#out + 1] = "-- Flags: nil=" .. tostring(CFG.includeNilInstances) .. " gc=" .. tostring(CFG.gcInstances)
		.. " env=" .. tostring(CFG.deepEnv) .. " conn=" .. tostring(CFG.deepConn)
		.. " renv=" .. tostring(CFG.deepGameEnv) .. " signals=" .. tostring(CFG.deepSignals)
		.. " hidden=" .. tostring(CFG.deepHidden) .. " protos=" .. tostring(CFG.deepProto)
	out[#out + 1] = ""

	local function section(title)
		out[#out + 1] = "--[ " .. title .. " ]"
		out[#out + 1] = ""
	end

	section("SCRIPTS (" .. #scripts .. ")")
	local scriptFirst = #out + 1
	for _, s in ipairs(scripts) do
		out[#out + 1] = scriptSection(s)
	end
	local scriptLast = #out

	local classList = {}
	for name, count in pairs(meta.classes or {}) do
		classList[#classList + 1] = { name = name, n = count }
	end
	table.sort(classList, function(a, b)
		if a.n == b.n then
			return a.name < b.name
		end
		return a.n > b.n
	end)
	section("INSTANCE CLASSES (" .. #classList .. ")")
	for i = 1, math.min(#classList, 60) do
		out[#out + 1] = string.format("%-34s %d", classList[i].name, classList[i].n)
	end
	if #classList > 60 then
		out[#out + 1] = string.format("... %d more classes", #classList - 60)
	end
	out[#out + 1] = ""

	if meta.tree and #meta.tree > 0 then
		section("GAME TREE (" .. tostring(meta.treeNodes or 0) .. " nodes)")
		local treeCapBytes = math.floor(CFG.maxReportBytes * 0.3)
		if #meta.tree > treeCapBytes then
			out[#out + 1] = string.sub(meta.tree, 1, treeCapBytes)
			out[#out + 1] = string.format("-- [tree section capped at %d bytes - the .tree.txt file is complete]", treeCapBytes)
		else
			out[#out + 1] = meta.tree
		end
		out[#out + 1] = ""
	end

	if meta.strings and #meta.strings > 0 then
		section("BYTECODE STRINGS (" .. #meta.strings .. ")")
		for i = 1, math.min(#meta.strings, 200) do
			out[#out + 1] = string.format("[%s] %s", stringKind(meta.strings[i]), meta.strings[i])
		end
		if #meta.strings > 200 then
			out[#out + 1] = string.format("... %d more strings", #meta.strings - 200)
		end
		out[#out + 1] = ""
	end

	if CFG.remotes then
		section("REMOTES (" .. #remotes .. ")")
		local shownRemotes = 0
		for _, r in ipairs(remotes) do
			if shownRemotes >= 5000 then
				break
			end
			shownRemotes = shownRemotes + 1
			out[#out + 1] = string.format("%s | %s | %s", tostring(r.cls), r.path, tostring(r.origin or "tree"))
		end
		if #remotes > shownRemotes then
			out[#out + 1] = string.format("... %d more remotes (copy remotes or the json carry all)", #remotes - shownRemotes)
		end
		out[#out + 1] = ""
	end

	if CFG.assets then
		section("ASSETS (" .. #assets .. ")")
		local shownAssets = 0
		for _, a in ipairs(assets) do
			if shownAssets >= 2000 then
				break
			end
			shownAssets = shownAssets + 1
			out[#out + 1] = string.format("%s | %s | %s = %s", tostring(a.cls), a.path, tostring(a.prop), tostring(a.id))
		end
		if #assets > shownAssets then
			out[#out + 1] = string.format("... %d more assets", #assets - shownAssets)
		end
		out[#out + 1] = ""
	end

	if CFG.services then
		section("SERVICES (" .. #services .. ")")
		for _, s in ipairs(services) do
			out[#out + 1] = string.format("%s (%d children)", tostring(s.name), tonumber(s.children) or 0)
		end
		out[#out + 1] = ""
	end

	if CFG.remotes and #remotes > 0 then
		local byOrigin = {}
		for _, r in ipairs(remotes) do
			local key = tostring(r.origin or "tree")
			byOrigin[key] = (byOrigin[key] or 0) + 1
		end
		local parts = {}
		for _, key in ipairs(sortedKeys(byOrigin)) do
			parts[#parts + 1] = tostring(key) .. " " .. tostring(byOrigin[key])
		end
		table.sort(parts)
		out[#out + 1] = "-- origin: " .. table.concat(parts, " · ")
		out[#out + 1] = ""
	end

	local errors = meta.errors or {}
	local blockedParts = {}
	for key, n in pairs(errors) do
		blockedParts[#blockedParts + 1] = string.format("%s x%d", tostring(key), tonumber(n) or 0)
	end
	if #blockedParts > 0 then
		table.sort(blockedParts)
		section("BLOCKED REASONS")
		for i = 1, math.min(#blockedParts, 24) do
			out[#out + 1] = "  " .. blockedParts[i]
		end
		if #blockedParts > 24 then
			out[#out + 1] = string.format("... %d more reasons", #blockedParts - 24)
		end
		out[#out + 1] = ""
	end


	if meta.deep and #meta.deep > 0 then
		local deepCapBytes = math.floor(CFG.maxReportBytes * 0.25)
		if #meta.deep > deepCapBytes then
			out[#out + 1] = string.sub(meta.deep, 1, deepCapBytes)
			out[#out + 1] = string.format("-- [deep section capped at %d bytes]", deepCapBytes)
		else
			out[#out + 1] = meta.deep
		end
	end

	-- scripts fill whatever the header and the structured sections leave over.
	-- whole blocks only: a cut in the middle of a script body is worse than a
	-- script that was never printed, and the section after it is not lost.
	local headText = table.concat(out, "\n", 1, scriptFirst - 1)
	local bodyText = scriptLast < #out and table.concat(out, "\n", scriptLast + 1) or ""
	local totalScripts = math.max(0, scriptLast - scriptFirst + 1)
	local budget = CFG.maxReportBytes - #headText - #bodyText - 2048

	local parts, used, kept = {}, 0, 0
	if budget > 0 then
		for i = scriptFirst, scriptLast do
			local block = out[i]
			if used + #block > budget then
				break
			end
			used = used + #block + 1
			parts[#parts + 1] = block
			kept = kept + 1
		end
	end
	if kept < totalScripts then
		parts[#parts + 1] = string.format(
			"-- [report cap: %d of %d scripts printed. the .src folder and the .json carry every kept script]",
			kept, totalScripts)
	end

	return table.concat({ headText, table.concat(parts, "\n"), bodyText }, "\n")
end

local function buildJSON(scripts, remotes, assets, services, meta)
	meta = meta or {}
	local function obj(fields)
		return "{ " .. table.concat(fields, ", ") .. " }"
	end
	local function arr(items)
		return "[ " .. table.concat(items, ", ") .. " ]"
	end
	local function num(v)
		return string.format("%d", tonumber(v) or 0)
	end

	local scriptArr = {}
	for _, s in ipairs(scripts) do
		local fields = {
			'"path": ' .. jsonStr(s.path),
			'"class": ' .. jsonStr(s.cls),
			'"method": ' .. jsonStr(s.method or "blocked"),
			'"origin": ' .. jsonStr(s.origin or "tree"),
			'"ms": ' .. string.format("%.2f", tonumber(s.ms) or 0),
		}
		if s.enabled ~= nil then
			fields[#fields + 1] = '"enabled": ' .. tostring(s.enabled and "true" or "false")
		end
		if s.runContext then
			fields[#fields + 1] = '"runContext": ' .. jsonStr(s.runContext)
		end
		if s.error then
			fields[#fields + 1] = '"error": ' .. jsonStr(s.error)
		end
		if s.attrs and s.attrs ~= "" then
			fields[#fields + 1] = '"attributes": ' .. jsonStr(s.attrs)
		end
		if s.tags and s.tags ~= "" then
			fields[#fields + 1] = '"tags": ' .. jsonStr(s.tags)
		end
		if s.bc then
			fields[#fields + 1] = '"bytecodeBytes": ' .. tostring(#s.bc)
		end
		if s.consts then
			local cs = {}
			for k, v in ipairs(s.consts) do
				cs[k] = jsonStr(v)
			end
			fields[#fields + 1] = '"constants": ' .. arr(cs)
		end
		if s.src then
			fields[#fields + 1] = '"source": ' .. jsonStr(s.src)
		end
		scriptArr[#scriptArr + 1] = obj(fields)
	end

	local remoteArr = {}
	for _, r in ipairs(remotes) do
		remoteArr[#remoteArr + 1] = obj({ '"class": ' .. jsonStr(r.cls), '"path": ' .. jsonStr(r.path), '"origin": ' .. jsonStr(r.origin or "tree") })
	end

	local assetArr = {}
	for _, a in ipairs(assets) do
		assetArr[#assetArr + 1] = obj({ '"class": ' .. jsonStr(a.cls), '"path": ' .. jsonStr(a.path), '"property": ' .. jsonStr(a.prop), '"id": ' .. jsonStr(a.id) })
	end

	local serviceArr = {}
	for _, s in ipairs(services) do
		serviceArr[#serviceArr + 1] = obj({ '"name": ' .. jsonStr(s.name), '"children": ' .. num(s.children) })
	end

	local classArr = {}
	for name, count in pairs(meta.classes or {}) do
		classArr[#classArr + 1] = obj({ '"name": ' .. jsonStr(name), '"count": ' .. num(count) })
	end

	local stringArr = {}
	for _, v in ipairs(meta.strings or {}) do
		stringArr[#stringArr + 1] = obj({ '"kind": ' .. jsonStr(stringKind(v)), '"value": ' .. jsonStr(v) })
	end

	local errArr = {}
	for reason, count in pairs(meta.errors or {}) do
		errArr[#errArr + 1] = obj({ '"reason": ' .. jsonStr(reason), '"count": ' .. num(count) })
	end

	local root = obj({
		'"game": ' .. jsonStr(game.Name),
		'"placeId": ' .. num(game.PlaceId),
		'"jobId": ' .. jsonStr(game.JobId),
		'"player": ' .. jsonStr(PLAYER_NAME),
		'"executor": ' .. jsonStr(EXECUTOR),
		'"decompiler": ' .. jsonStr(DECOMPILER_NAME or "none"),
		'"dumped": ' .. jsonStr(os.date("%Y-%m-%d %H:%M:%S")),
		'"instances": ' .. num(meta.instances),
		'"readable": ' .. num(meta.okCount),
		'"blocked": ' .. num(meta.blocked),
		'"cancelled": ' .. tostring(meta.cancelled and "true" or "false"),
		'"elapsed": ' .. string.format("%.2f", tonumber(meta.elapsed) or 0),
		'"scripts": ' .. arr(scriptArr),
		'"remotes": ' .. arr(remoteArr),
		'"assets": ' .. arr(assetArr),
		'"services": ' .. arr(serviceArr),
		'"tree": ' .. jsonStr(meta.tree or ""),
		'"treeNodes": ' .. num(meta.treeNodes),
		'"classes": ' .. arr(classArr),
		'"strings": ' .. arr(stringArr),
		'"blockedReasons": ' .. arr(errArr),
		'"focus": ' .. (meta.focus and obj({
			'"mode": ' .. jsonStr(meta.focus.mode or ""),
			'"selected": ' .. num(meta.focus.selected),
			'"found": ' .. num(meta.focus.found),
			'"read": ' .. num(meta.focus.read),
			'"readable": ' .. num(meta.focus.readable),
			'"blocked": ' .. num(meta.focus.blocked),
			'"skipped": ' .. num(meta.focus.skipped),
		}) or "null"),
		'"deep": ' .. jsonStr(meta.deep or ""),
	})
	return root
end

local function treeHeader()
	return {
		"-- DATAMODEL TREE --",
		"-- Game: " .. safeToString(game.Name),
		"-- PlaceId: " .. tostring(game.PlaceId),
		"-- Player: " .. PLAYER_NAME,
		"-- Dumped: " .. os.date("%Y-%m-%d %H:%M:%S"),
		"",
	}
end

local function dumpTreeText(withHeader)
	local lines = withHeader and treeHeader() or {}
	local count = 0
	local function walk(node, depth)
		if count >= CFG.treeCap then
			return
		end
		count = count + 1
		local pad = string.rep("  ", math.min(depth, 24))
		local attrs = attrString(node, 12)
		local tags = tagString(node)
		local extra = ""
		if attrs ~= "" then
			extra = extra .. " { " .. attrs .. " }"
		end
		if tags ~= "" then
			extra = extra .. " [tags: " .. tags .. "]"
		end
		if SCRIPT_CLASSES[node.ClassName] then
			local okE, en = pcall(function()
				return node.Enabled
			end)
			if okE and not en then
				extra = extra .. " (disabled)"
			end
		end
		lines[#lines + 1] = string.format("%s%s [%s]%s", pad, safeToString(node.Name), tostring(node.ClassName), extra)
		local ok, kids = pcall(function()
			return node:GetChildren()
		end)
		if ok then
			for _, child in ipairs(kids) do
				walk(child, depth + 1)
				if count >= CFG.treeCap then
					break
				end
			end
		end
		if count % 2000 == 0 then
			task.wait()
		end
	end
	walk(game, 0)
	if count >= CFG.treeCap then
		lines[#lines + 1] = "-- [tree capped at " .. tostring(CFG.treeCap) .. " nodes]"
	end
	return table.concat(lines, "\n"), count
end

local function displayGameName()
	if typeof(PRODUCT_NAME) == "string" and PRODUCT_NAME:match("%S") then
		return PRODUCT_NAME
	end
	return safeToString(game.Name)
end

local function gameFileStem()
	local stem = string.lower(displayGameName()):gsub("[^%w]+", "."):gsub("^%.+", ""):gsub("%.$", "")
	return stem ~= "" and stem or "dump"
end

-- blank means auto: <gamename>.<month>-<day>-<yy>.txt, e.g. ugc.12-4-26.txt
local function resolveName()
	local name = CFG.filename
	if name == nil or name == "" then
		name = gameFileStem() .. "." .. os.date("%m-%d-%y"):gsub("^0", ""):gsub("-0", "-") .. ".txt"
	end
	return normalizeOutputName(name)
end

local function baseName()
	return gameFileStem()
end

local function fetchProductName()
	if PRODUCT_NAME or not MarketplaceService or not game.PlaceId or game.PlaceId == 0 then
		return
	end
	local ok, info = pcall(function()
		return MarketplaceService:GetProductInfo(game.PlaceId)
	end)
	if ok and type(info) == "table" and typeof(info.Name) == "string" and info.Name:match("%S") then
		PRODUCT_NAME = info.Name
		pcall(function()
			if refs.filenameInput then
				refs.filenameInput.PlaceholderText = resolveName()
			end
			if refs.filenameNote then
				refs.filenameNote.Text = "blank auto-names as <gamename>.<today>.txt, e.g. " .. resolveName()
			end
		end)
	end
end
task.spawn(fetchProductName)

-- one file per readable script, folder chain mirrors the instance path.
-- blocked scripts are only in the report; a listing goes to .txt so globs stay clean.
local function writeSources(folder, scripts)
	local written, failed, skipped = 0, 0, 0
	local total = math.max(1, #scripts)
	local made, seen = {}, {}

	local okMk, errMk = makeFolder(folder)
	if not okMk then
		return 0, 0, #scripts, tostring(errMk)
	end
	made[folder] = true

	-- stale files from a previous run would linger and read as current dump.
	-- only inside this folder; anything that does not match the root is skipped.
	if CFG.clearSources and type(listfiles) == "function" then
		local okL, items = pcall(listfiles, folder)
		if okL and type(items) == "table" then
			local rootN = (tostring(folder):gsub("\\", "/"):gsub("/+$", ""))
			for _, item in ipairs(items) do
				local p = (tostring(item):gsub("\\", "/"))
				if p:sub(1, #rootN) ~= rootN then
					p = rootN .. "/" .. p:gsub("^/", "")
				end
				if p:sub(1, #rootN) == rootN and p ~= rootN and type(delfile) == "function" then
					pcall(delfile, p)
				end
			end
		end
	end

	local function ensure(dir)
		if made[dir] == nil then
			local ok = makeFolder(dir)
			made[dir] = ok and true or false
		end
		return made[dir]
	end

	for i, s in ipairs(scripts) do
		if STATE.cancel then
			break
		end
		if s.src and #s.src > 0 and not seen[s.path] then
			seen[s.path] = true
			local segs = {}
			for part in string.gmatch(tostring(s.path), "[^.]+") do
				segs[#segs + 1] = string.sub(safeName(part), 1, 48)
			end
			if #segs == 0 then
				segs[1] = "script"
			end
			-- deep instance paths run past filesystem limits; fold the tail into one folder
			if #segs > 7 then
				local tail = table.concat(segs, "__", 8)
				for j = #segs, 8, -1 do
					segs[j] = nil
				end
				segs[7] = string.sub(tail, 1, 48)
			end
			local dir, chainOk = folder, true
			for j = 1, #segs - 1 do
				dir = dir .. "/" .. segs[j]
				if not ensure(dir) then
					chainOk = false
					break
				end
			end
			if chainOk then
				local leaf = segs[#segs]
				local key = string.lower(dir .. "/" .. leaf)
				local n = made[key]
				if n then
					made[key] = n + 1
					leaf = leaf .. "~" .. tostring(n + 1)
				else
					made[key] = 1
				end
				local ext = s.method == "bytecode listing" and ".txt" or ".lua"
				local okW = writeFile(dir .. "/" .. leaf .. ext, s.src)
				if okW then
					written = written + 1
					if CFG.dumpBytecode and s.bc then
						writeFile(dir .. "/" .. leaf .. ".luac", s.bc)
					end
				else
					failed = failed + 1
				end
			else
				failed = failed + 1
			end
		else
			skipped = skipped + 1
		end
		if i % 10 == 0 then
			setProgress(0.1 + 0.8 * (i / total))
			setStatus(string.format("writing sources %d / %d", i, #scripts), THEME.text)
			task.wait()
		end
	end
	return written, failed, skipped
end

--============================================================================
-- SCAN
--============================================================================
local MAX_ROWS = 600

local function setBusy(isBusy, label)
	STATE.busy = isBusy
	if refs.bScan then
		refs.bScan.Text = isBusy and (label or "Scanning...") or "Scan"
		refs.bScan.BackgroundColor3 = isBusy and THEME.btn or THEME.accent
		refs.bScan.TextColor3 = isBusy and THEME.text or Color3.fromRGB(16, 16, 20)
	end
	if refs.bCancel then
		refs.bCancel.TextTransparency = isBusy and 0 or 0.55
	end
end

local function scanBody()
	-- executors can load a decompiler after we start; re-probe each scan
	initDecompiler()
	clearResults()
	setProgress(0)
	setStatus("walking the datamodel...", THEME.text)

	local t0 = os.clock()
	local scripts, remotes, assets, services, instances, classes = collect()

	local lookup = {}
	for _, s in ipairs(scripts) do
		lookup[normPath(s.path)] = s
	end

	local candidates, dropBy = focusCandidates(scripts)
	local found = #scripts
	local nCand = #candidates

	setStatus(string.format("%d instances · %d scripts · %d candidates", instances, found, nCand), THEME.text)
	setProgress(0.04)

	local okCount, blocked = 0, 0
	local errors = {}
	local totalCand = math.max(1, nCand)
	local shown = 0
	local processed = 0
	local cancelled = false

	for i, s in ipairs(candidates) do
		if STATE.cancel then
			cancelled = true
			break
		end
		local t = os.clock()
		local src, method, bc, err = readSource(s.obj)
		s.src, s.method, s.bc = src, method, bc
		s.ms = (os.clock() - t) * 1000
		s.attrs = attrString(s.obj, 10)
		s.tags = tagString(s.obj)
		s.error = err
		if s.src and CFG.maxSourceChars > 0 and #s.src > CFG.maxSourceChars then
			s.src = string.sub(s.src, 1, CFG.maxSourceChars)
			s.truncated = true
		end
		processed = i
		if s.src then
			okCount = okCount + 1
			scoreSource(s)
		else
			blocked = blocked + 1
			local key = tostring(method or "blocked")
			if err then
				key = key .. ": " .. shortStr(tostring(err), 60)
			end
			errors[key] = (errors[key] or 0) + 1
		end

		if i % 4 == 0 or i == nCand then
			setProgress(0.04 + 0.66 * (i / totalCand))
			setStatus(string.format("reading %d / %d · %s", i, nCand, normPath(s.path):sub(1, 44)), THEME.text)
			task.wait()
		end
	end

	if cancelled then
		for j = #candidates, processed + 1, -1 do
			candidates[j] = nil
		end
	end

	setStatus("ranking scripts...", THEME.text)
	setProgress(0.71)
	task.wait()

	local selected = focusSelect(candidates, lookup)
	local kept = #selected
	local skipped = math.max(0, found - kept)
	local mode = CFG.usefulOnly and "useful" or "full"

	for _, s in ipairs(selected) do
		if shown < MAX_ROWS then
			addResult(s.path, s.src and THEME.ok or THEME.bad, s)
			shown = shown + 1
		end
	end

	local treeText, treeNodes = "", 0
	if CFG.includeTree then
		setStatus("walking the tree...", THEME.text)
		setProgress(0.83)
		task.wait()
		local okT, text, nodes = pcall(dumpTreeText, false)
		if okT and type(text) == "string" then
			treeText, treeNodes = text, tonumber(nodes) or 0
		else
			local key = "tree walk: " .. shortStr(tostring(text), 60)
			errors[key] = (errors[key] or 0) + 1
		end
	end

	local deepText, extras = "", nil
	local wantDeep = CFG.deepGC or CFG.deepEnv or CFG.deepConn or CFG.deepHidden or CFG.deepProto
		or CFG.deepGameEnv or CFG.deepSignals or CFG.extractConstants
	if wantDeep then
		setStatus("deep probing runtime...", THEME.text)
		setProgress(0.86)
		task.wait()
		local okD, text, ex = pcall(deepScan, selected, remotes)
		if okD then
			deepText = text or ""
			extras = ex
		else
			deepText = "-- [deep probe failed] " .. safeToString(text):sub(1, 200) .. "\n"
		end
	end

	local elapsed = os.clock() - t0

	if kept > MAX_ROWS and not cancelled then
		addResult(string.format("... and %d more (use the filter)", kept - MAX_ROWS), THEME.warn)
	end

	local focus = {
		mode = mode,
		selected = kept,
		found = found,
		candidates = nCand,
		read = okCount + blocked,
		readable = okCount,
		blocked = blocked,
		skipped = skipped,
		dropped = dropBy,
	}

	local meta = {
		instances = instances,
		tree = treeText,
		treeNodes = treeNodes,
		okCount = okCount,
		blocked = blocked,
		elapsed = elapsed,
		cancelled = cancelled,
		deep = deepText,
		classes = classes or {},
		errors = errors,
		strings = extras and extras.strings or {},
		focus = focus,
	}

	STATE.meta = meta
	STATE.scripts = selected
	STATE.remotes = remotes
	STATE.assets = assets
	STATE.services = services
	STATE.classes = classes or {}
	STATE.tree = treeText
	STATE.treeNodes = treeNodes
	STATE.strings = meta.strings
	STATE.errors = errors
	STATE.last = buildReport(selected, remotes, assets, services, meta)
	STATE.lastName = resolveName()

	setProgress(1)
	if cancelled then
		setStatus(string.format("cancelled at %d / %d - %d readable so far", processed, nCand, okCount), THEME.warn)
	elseif okCount == 0 and blocked > 0 then
		local top, topN = nil, 0
		for key, count in pairs(errors) do
			if (tonumber(count) or 0) > topN then
				top, topN = tostring(key), tonumber(count) or 0
			end
		end
		setStatus(string.format("0 readable · %s x%d - see BLOCKED REASONS", shortStr(top or "no source path", 70), topN), THEME.bad)
	else
		setStatus(string.format("%d/%d kept · %d readable · %d blocked · %d assets · %d tree · %.1fs", kept, found, okCount, blocked, #assets, treeNodes, elapsed), blocked > 0 and THEME.warn or THEME.ok)
	end
	filterResults()
end

local function doScan()
	if STATE.busy then
		setStatus("already scanning", THEME.warn)
		return
	end
	STATE.cancel = false
	setBusy(true, "Scanning...")
	setStatus("scanning...", THEME.text)
	task.spawn(function()
		local ok, err = xpcall(scanBody, debug.traceback)
		if not ok then
			setStatus("scan failed: " .. safeToString(err):sub(1, 160), THEME.bad)
		end
		setBusy(false)
		setProgress(0)
	end)
end

local function doSave()
	if not STATE.last then
		setStatus("nothing to save, scan first", THEME.warn)
		return
	end
	if STATE.busy then
		setStatus("busy, let the scan finish", THEME.warn)
		return
	end
	setBusy(true, "Saving...")
	local ok, err = xpcall(function()
		local okW, info = writeFile(STATE.lastName, STATE.last)
		if okW then
			print(string.format("[dumper] wrote %s (%d bytes)", tostring(info), #STATE.last))
		else
			print(string.format("[dumper] report not written: %s", tostring(info)))
		end
		local parts
		if okW then
			parts = string.format("saved -> %s (%d KB)", tostring(info), math.floor(#STATE.last / 1024))
		else
			-- a report over the executor's write limit must not cost the source folder
			parts = "report not written (" .. safeToString(info):sub(1, 60) .. ")"
		end
		if CFG.saveSources and STATE.scripts and #STATE.scripts > 0 then
			local srcWritten, srcFailed, srcSkipped, dirErr = writeSources(baseName() .. ".src", STATE.scripts)
			if dirErr then
				parts = parts .. " (sources failed: " .. safeToString(dirErr):sub(1, 60) .. ")"
			elseif srcWritten > 0 then
				parts = parts .. string.format(" + %d sources (%d blocked", srcWritten, srcSkipped)
				if srcFailed > 0 then
					parts = parts .. string.format(", %d failed", srcFailed)
				end
				parts = parts .. ")"
			end
		end
		if CFG.includeTree and STATE.tree and #STATE.tree > 0 then
			local header = treeHeader()
			header[#header + 1] = STATE.tree
			local okT, infoT = writeFile(baseName() .. ".tree.txt", table.concat(header, "\n"))
			if okT then
				parts = parts .. string.format(" + %s (%d nodes)", tostring(infoT), tonumber(STATE.treeNodes) or 0)
			else
				parts = parts .. " (tree failed: " .. safeToString(infoT):sub(1, 60) .. ")"
			end
		end
		setStatus(parts, okW and THEME.ok or THEME.warn)
	end, debug.traceback)
	if not ok then
		setStatus("save failed: " .. safeToString(err):sub(1, 140), THEME.bad)
	end
	setBusy(false)
end


local function doCopy()
	if not STATE.last then
		setStatus("nothing to copy, scan first", THEME.warn)
		return
	end
	local ok = copyText(STATE.last)
	if ok then
		setStatus(string.format("copied report (%d KB)", math.floor(#STATE.last / 1024)), THEME.ok)
	else
		setStatus("copy failed (no setclipboard)", THEME.bad)
	end
end

local function doJSON()
	if not STATE.scripts then
		setStatus("nothing scanned yet", THEME.bad)
		return
	end
	local text = buildJSON(STATE.scripts, STATE.remotes or {}, STATE.assets or {}, STATE.services or {}, STATE.meta or {})
	local name = baseName() .. ".json"
	local ok, info = writeFile(name, text)
	if ok then
		setStatus("json saved -> " .. tostring(info) .. " (" .. #text .. " bytes)", THEME.ok)
	else
		setStatus("json failed: " .. tostring(info), THEME.bad)
	end
end

local function doFiles()
	if not STATE.scripts then
		setStatus("nothing scanned yet", THEME.bad)
		return
	end
	if STATE.busy then
		setStatus("busy, let the scan finish", THEME.warn)
		return
	end
	STATE.cancel = false
	setBusy(true, "Writing...")
	local ok, err = xpcall(function()
		local folder = baseName() .. ".src"
		local written, failed, skipped, dirErr = writeSources(folder, STATE.scripts)
		if dirErr then
			setStatus("folder failed: " .. safeToString(dirErr):sub(1, 120), THEME.bad)
			return
		end
		if written > 0 then
			setStatus(string.format("wrote %d sources to %s/ (%d blocked, %d failed)", written, folder, skipped, failed), failed > 0 and THEME.warn or THEME.ok)
		elseif failed > 0 then
			setStatus(string.format("0 sources written, %d failed - check writefile subfolder support", failed), THEME.bad)
		else
			setStatus("no readable sources - scan with the decompiler enabled", THEME.bad)
		end
	end, debug.traceback)
	if not ok then
		setStatus("source dump failed: " .. safeToString(err):sub(1, 140), THEME.bad)
	end
	setBusy(false)
end


local function doTree()
	if STATE.busy then
		setStatus("busy", THEME.warn)
		return
	end
	setBusy(true, "Walking...")
	setStatus("walking the full tree...", THEME.text)
	local ok, err = xpcall(function()
		local text, count = dumpTreeText(true)
		local name = baseName() .. ".tree.txt"
		local okW, info = writeFile(name, text)
		if okW then
			setStatus(string.format("tree saved -> %s (%d nodes, %d bytes)", tostring(info), count, #text), THEME.ok)
		else
			setStatus("tree failed: " .. tostring(info), THEME.bad)
		end
	end, debug.traceback)
	if not ok then
		setStatus("tree failed: " .. safeToString(err):sub(1, 140), THEME.bad)
	end
	setBusy(false)
end

local function copyList(list, header, lineFn)
	if not list or #list == 0 then
		setStatus("nothing scanned yet, or that list is empty", THEME.bad)
		return
	end
	local lines = { header, "" }
	for _, item in ipairs(list) do
		lines[#lines + 1] = lineFn(item)
	end
	local text = table.concat(lines, "\n")
	local ok = copyText(text)
	if ok then
		setStatus(string.format("copied %d lines", #list), THEME.ok)
	else
		setStatus("copy failed (no setclipboard)", THEME.bad)
	end
end

--============================================================================
-- CONSOLE (Roblox developer console: copy or export)
--============================================================================
-- GetLogHistory is the console snapshot and the primary source; the live
-- MessageOut buffer is the fallback when the executor doesn't expose it.
local function consoleEntries()
	local ok, history = pcall(function()
		return LogService:GetLogHistory()
	end)
	if ok and type(history) == "table" and #history > 0 then
		local out = {}
		for _, e in ipairs(history) do
			if type(e) == "table" then
				out[#out + 1] = {
					t = tonumber(e.timestamp),
					kind = tostring(e.messageType or "MESSAGE"):gsub("Enum.MessageType.", ""),
					msg = tostring(e.message or ""),
				}
			end
		end
		if #out > 0 then
			return out, "history"
		end
	end
	return CON_LOG.lines, "live"
end

local function consoleText()
	local entries, origin = consoleEntries()
	local out = {}
	local function line(s)
		out[#out + 1] = s
	end
	line("-- ROBLOX CONSOLE --")
	line("")
	line("-- Game: " .. displayGameName() .. " (internal: " .. tostring(game.Name) .. ")")
	line("-- PlaceId: " .. tostring(game.PlaceId))
	line("-- JobId: " .. tostring(game.JobId))
	line("-- Player: " .. PLAYER_NAME .. " (@" .. PLAYER_ID .. ")")
	line("-- Executor: " .. EXECUTOR)
	line("-- Exported: " .. os.date("%Y-%m-%d %H:%M:%S"))
	local total = #entries
	local first = math.max(1, total - CFG.consoleCap + 1)
	line(string.format("-- Entries: %d (%s)%s", math.min(total, CFG.consoleCap), origin,
		first > 1 and (" - " .. (first - 1) .. " older dropped") or ""))
	line("")
	for i = first, total do
		local e = entries[i]
		local stamp = e.ts
		if not stamp and e.t then
			stamp = os.date("%H:%M:%S", math.floor(e.t / 1000))
		end
		local msg = tostring(e.msg or ""):gsub("\r\n", "\n"):gsub("\n", "\n    ")
		line(string.format("[%s] [%s] %s", tostring(stamp or "--:--:--"), tostring(e.kind or "MESSAGE"), msg))
	end
	return table.concat(out, "\n")
end

local function doConsoleCopy()
	local text = consoleText()
	local ok = copyText(text)
	if ok then
		setStatus("console copied (" .. #text .. " bytes)", THEME.ok)
	else
		setStatus("copy failed (no setclipboard)", THEME.bad)
	end
end

local function doConsoleSave()
	local text = consoleText()
	local name = baseName() .. ".console.txt"
	local okW, info = writeFile(name, text)
	if okW then
		print(string.format("[dumper] console -> %s (%d bytes)", tostring(info), #text))
		setStatus("console saved -> " .. tostring(info), THEME.ok)
	else
		setStatus("console save failed: " .. safeToString(info):sub(1, 80), THEME.bad)
	end
end

local function doConsoleClear()
	CON_LOG.lines = {}
	CON_LOG.dropped = 0
	local okClr = pcall(function()
		LogService:ClearOutput()
	end)
	setStatus(okClr and "console cleared" or "buffer cleared (executor can't clear the console)", okClr and THEME.ok or THEME.warn)
end

--============================================================================
-- PROBE (live capture + require/env)
--============================================================================
local SMART_CAP = 1200

local function smartToString(v, seen, depth)
	seen = seen or {}
	depth = depth or 0
	local tv = typeof(v)

	if tv == "table" then
		if seen[v] or depth > 3 then
			return "{...}"
		end
		seen[v] = true
		local keys = {}
		for k in pairs(v) do
			keys[#keys + 1] = k
		end
		table.sort(keys, function(a, b)
			return safeToString(a) < safeToString(b)
		end)
		local out = {}
		local budget = SMART_CAP
		for _, k in ipairs(keys) do
			local ok, piece = pcall(function()
				return safeToString(k) .. "=" .. smartToString(v[k], seen, depth + 1)
			end)
			if not ok then
				piece = safeToString(k) .. "=[err]"
			end
			if #piece > budget then
				out[#out + 1] = "..."
				break
			end
			budget = budget - #piece
			out[#out + 1] = piece
		end
		return "{" .. table.concat(out, ", ") .. "}"
	elseif tv == "Instance" then
		local ok, name = pcall(function()
			return v:GetFullName()
		end)
		return "[Instance " .. (ok and name or safeToString(v)) .. "]"
	elseif tv == "string" then
		if #v > 200 then
			return '"' .. v:sub(1, 200) .. '..."'
		end
		return '"' .. v .. '"'
	elseif tv == "buffer" then
		local ok, n = pcall(function()
			return buffer.len(v)
		end)
		return "[buffer " .. tostring(ok and n or "?") .. "B]"
	end
	return safeToString(v)
end

local function resolvePath(str)
	local node = game
	local walked = ""
	for seg in string.gmatch(str, "[^.]+") do
		walked = walked .. "." .. seg
		node = node and node:FindFirstChild(seg)
		if not node then
			return nil, walked
		end
	end
	return node
end

local function walkProbe(root, maxDepth, budget, lines)
	local count = 0
	local queue = { { node = root, depth = 0 } }
	while #queue > 0 and count < budget do
		local item = table.remove(queue, 1)
		local node, d = item.node, item.depth
		count = count + 1

		local line = string.rep("  ", d) .. fullPath(node) .. "  [" .. node.ClassName .. "]"
		local attrs = attrString(node, 12)
		if attrs ~= "" then
			line = line .. "  attrs{" .. attrs .. "}"
		end
		local tags = tagString(node)
		if tags ~= "" then
			line = line .. "  tags{" .. tags .. "}"
		end
		lines[#lines + 1] = line

		local okChildren, children = pcall(function()
			return node:GetChildren()
		end)
		if okChildren then
			for _, c in ipairs(children) do
				queue[#queue + 1] = { node = c, depth = d + 1 }
			end
		end
	end
	lines[#lines + 1] = string.format("  (walked %d nodes)", count)
end

local ENV_PROBES = {
	"getgenv", "gethui", "protectgui", "protect_gui", "cloneref",
	"identifyexecutor", "getexecutorname", "getexecutorversion",
	"mousemoverel", "getmouselocation", "mouse1click", "mouse1press", "mouse1release",
	"loadstring", "getrawmetatable", "setreadonly", "hookmetamethod", "newcclosure",
	"readfile", "writefile", "appendfile", "isfile", "isfolder", "makefolder", "delfile",
	"getconnections", "getnamecallmethod", "getinfo", "firesignal",
	"decompile", "getbytecode", "getscriptbytecode", "getscriptclosure", "getsenv",
	"getloadedmodules", "getrunningscripts", "getscripts", "getmodules",
	"getnilinstances", "getinstances", "getcustomasset",
	"getgc", "getreg", "getupvalue", "getprotos", "gethiddenproperty", "getproperties",
	"request", "http_request", "httpget",
	"setclipboard", "getclipboard", "setfpscap",
	"queue_on_teleport", "saveinstance", "getfunctionhash",
	"sethiddenproperty", "getrenderproperty", "setrenderproperty", "isrenderobj",
	"checkcaller", "getcallingscript",
}

local function envProbe(lines)
	lines[#lines + 1] = "-- executor environment"
	for _, name in ipairs(ENV_PROBES) do
		local v = ENV[name]
		local t = typeof(v)
		lines[#lines + 1] = string.format("  %-22s %s", name, t == "nil" and "MISSING" or describeValue(v))
	end
	local okVim = pcall(function()
		return game:GetService("VirtualInputManager")
	end)
	lines[#lines + 1] = string.format("  %-22s %s", "VirtualInputManager", okVim and "ok" or "MISSING")
	lines[#lines + 1] = ""
end

local function discoverRemotes(filter)
	local found, seen = {}, {}
	local needle = string.lower(filter or "")
	local cap = PROBE.maxRemotes

	local function keep(cls)
		if cls == "RemoteEvent" or cls == "UnreliableRemoteEvent" then
			return true
		end
		return cls == "RemoteFunction" and PROBE.captureInvokes
	end

	local function add(obj)
		if seen[obj] then
			return
		end
		seen[obj] = true
		local path = fullPath(obj)
		if path == "" or isCore(path) then
			return
		end
		if needle ~= "" and not string.find(string.lower(path), needle, 1, true) then
			return
		end
		found[#found + 1] = { obj = obj, path = path, cls = obj.ClassName }
	end

	for _, obj in ipairs(game:GetDescendants()) do
		if #found >= cap then
			break
		end
		if keep(obj.ClassName) then
			add(obj)
		end
	end

	if #found < cap and type(ENV.getnilinstances) == "function" then
		local ok, list = pcall(ENV.getnilinstances)
		if ok and type(list) == "table" then
			for _, obj in ipairs(list) do
				if #found >= cap then
					break
				end
				if typeof(obj) == "Instance" and keep(obj.ClassName) then
					add(obj)
				end
			end
		end
	end

	table.sort(found, function(a, b)
		return a.path < b.path
	end)
	return found
end

local function envDumpLines(node, path, value, lines)
	if type(ENV.getsenv) ~= "function" then
		lines[#lines + 1] = " env: getsenv unavailable"
		return
	end
	local ok, env = pcall(ENV.getsenv, node)
	if not ok or type(env) ~= "table" then
		lines[#lines + 1] = " env: getsenv failed (" .. safeToString(env) .. ")"
		return
	end
	local keys = {}
	for k in pairs(env) do
		keys[#keys + 1] = k
	end
	table.sort(keys, function(a, b)
		return safeToString(a) < safeToString(b)
	end)
	lines[#lines + 1] = " env: " .. path .. " (" .. #keys .. " keys)"
	local max = math.min(#keys, 120)
	for i = 1, max do
		local k = keys[i]
		local v = env[k]
		lines[#lines + 1] = string.format(" %-26s %s", safeToString(k), describeValue(v))
		if type(v) == "function" and GUP then
			for u = 1, 16 do
				local okU, name, uv = pcall(GUP, v, u)
				if not okU or not name then
					break
				end
				lines[#lines + 1] = string.format(" ^ %-18s %s", tostring(name), describeValue(uv))
				if typeof(uv) == "Instance" then
					lines[#lines + 1] = " ^ ref " .. fullPath(uv)
				end
			end
		elseif type(v) == "table" then
			local ks, kn = tableKeys(v, 12)
			lines[#lines + 1] = string.format(" fields(%d): %s", kn, ks)
		end
	end
	if #keys > max then
		lines[#lines + 1] = string.format(" ... %d more keys", #keys - max)
	end
	if type(value) == "table" and value ~= env then
		local ks, kn = tableKeys(value, 24)
		lines[#lines + 1] = " exports(" .. tostring(kn) .. "): " .. ks
	end
	if PROBE.dumpEnv and type(value) == "table" then
		local hops = 0
		for k, v in pairs(value) do
			if type(v) == "function" and hops < 8 then
				hops = hops + 1
				lines[#lines + 1] = " module fn " .. safeToString(k)
				for u = 1, 8 do
					local okU, name, uv = pcall(GUP, v, u)
					if not okU or not name then
						break
					end
					lines[#lines + 1] = string.format(" ^ %-16s %s", tostring(name), describeValue(uv))
				end
			end
		end
	end
	lines[#lines + 1] = ""
end

local function connectionInfo(entry)
	if type(ENV.getconnections) ~= "function" then
		return nil
	end
	local sig, prop = remoteSignal(entry)
	if not sig then
		return nil
	end
	local ok, conns = pcall(ENV.getconnections, sig)
	if not ok or type(conns) ~= "table" or #conns == 0 then
		return nil
	end
	local out = { string.format("%s | connections=%d", tostring(prop), #conns) }
	local capped = math.min(#conns, 10)
	for i = 1, capped do
		local c = conns[i]
		local desc = "?"
		local okF, f = pcall(function()
			return c.Function
		end)
		if okF and type(f) == "function" then
			local src, ln = fnSite(f)
			desc = src .. ":" .. ln
		end
		local okE, en = pcall(function()
			return c.Enabled
		end)
		out[#out + 1] = string.format(" conn %d: %s%s", i, desc, okE and (en and " [on]" or " [off]") or "")
	end
	if #conns > capped then
		out[#out + 1] = string.format(" ... %d more", #conns - capped)
	end
	return table.concat(out, "\n")
end

local function buildProbeHeader()
	return {
		"-- RUNTIME PROBE --",
		"",
		"-- Game: " .. safeToString(game.Name),
		"-- PlaceId: " .. tostring(game.PlaceId),
		"-- JobId: " .. tostring(game.JobId),
		"-- Player: " .. PLAYER_NAME .. " (@" .. PLAYER_ID .. ")",
		"-- Executor: " .. EXECUTOR,
		"-- Dumped: " .. os.date("%Y-%m-%d %H:%M:%S"),
		"",
	}
end

local probeBusy = false

local function probeBody()
	local lines = buildProbeHeader()

	envProbe(lines)

	lines[#lines + 1] = "-- path walks (depth " .. tostring(PROBE.walkDepth) .. ", cap " .. tostring(PROBE.maxNodes) .. ")"
	for _, path in ipairs(splitList(PROBE.paths)) do
		if PROBE.stop then
			break
		end
		local node, walked = resolvePath(path)
		if node then
			lines[#lines + 1] = "walk: " .. path
			walkProbe(node, PROBE.walkDepth, PROBE.maxNodes, lines)
		else
			lines[#lines + 1] = "MISSING: " .. path .. "  (failed at " .. tostring(walked) .. ")"
		end
		lines[#lines + 1] = ""
	end

	local targets = discoverRemotes(PROBE.listenFilter)
	local captureLines = {}
	local conns = {}
	local invokes = {}
	local captured = 0
	local perPath = {}

	local function record(path, args)
		if PROBE.stop or captured >= PROBE.maxCapture then
			return
		end
		local count = (perPath[path] or 0) + 1
		perPath[path] = count
		if count > PROBE.perRemoteCap then
			return
		end
		captured = captured + 1

		local parts = {}
		for i = 1, args.n do
			local ok, str = pcall(smartToString, args[i])
			parts[i] = ok and str or "[unprintable]"
		end
		captureLines[#captureLines + 1] = string.format("[%s] #%d args={%s}", path, count, table.concat(parts, ", "))
	end

	lines[#lines + 1] = string.format("-- remote capture (%ds, read-only)", PROBE.listenSeconds)

	for _, entry in ipairs(targets) do
		local path = entry.path

		if entry.cls ~= "RemoteFunction" then
			local okHook, errHook = pcall(function()
				conns[#conns + 1] = entry.obj.OnClientEvent:Connect(function(...)
					record(path, pack(...))
				end)
			end)
			if not okHook then
				captureLines[#captureLines + 1] = "[hook failed] " .. path .. ": " .. tostring(errHook)
			end
		elseif PROBE.captureInvokes then
			local orig = entry.obj.OnClientInvoke
			invokes[#invokes + 1] = { obj = entry.obj, orig = orig }
			local okSet = pcall(function()
				entry.obj.OnClientInvoke = function(...)
					local args = pack(...)
					record(path .. " [invoke]", args)
					if type(orig) == "function" then
						local result = pack(pcall(orig, unpackFn(args, 1, args.n)))
						if result[1] then
							return unpackFn(result, 2, result.n)
						end
					end
					return nil
				end
			end)
			if not okSet then
				captureLines[#captureLines + 1] = "[invoke hook failed] " .. path
			end
		end
	end

	captureLines[#captureLines + 1] = string.format("hooked %d remotes (cap %d msgs, %d per remote):", #conns, PROBE.maxCapture, PROBE.perRemoteCap)
	for _, entry in ipairs(targets) do
		captureLines[#captureLines + 1] = "  " .. entry.path
	end

	setStatus(string.format("listening on %d remotes (%ds)...", #conns, PROBE.listenSeconds), THEME.text)
	local ticks = math.max(1, math.ceil(PROBE.listenSeconds / 0.25))
	for _ = 1, ticks do
		if PROBE.stop then
			break
		end
		task.wait(0.25)
	end

	for _, c in ipairs(conns) do
		pcall(function()
			c:Disconnect()
		end)
	end
	for _, rec in ipairs(invokes) do
		pcall(function()
			rec.obj.OnClientInvoke = rec.orig
		end)
	end

	for _, line in ipairs(captureLines) do
		lines[#lines + 1] = line
	end
	lines[#lines + 1] = string.format("captured %d messages", captured)
	lines[#lines + 1] = ""

	if PROBE.connInfo then
		lines[#lines + 1] = "-- remote listener inventory (getconnections)"
		for _, entry in ipairs(targets) do
			if entry.cls ~= "RemoteFunction" then
				local summary = connectionInfo(entry)
				lines[#lines + 1] = "  " .. entry.path .. (summary and ("  " .. summary:gsub("\n", "\n  ")) or "  (getconnections unavailable)")
			end
		end
		lines[#lines + 1] = ""
	end

	lines[#lines + 1] = "-- require probe (this executes the module bodies)"
	for _, path in ipairs(splitList(PROBE.requires)) do
		local node = resolvePath(path)
		if not node then
			lines[#lines + 1] = "  MISSING: " .. path
		elseif node.ClassName ~= "ModuleScript" then
			lines[#lines + 1] = "  NOT A MODULE: " .. path .. " [" .. node.ClassName .. "]"
		else
			local okReq, out = pcall(require, node)
			if okReq then
				lines[#lines + 1] = "  OK: " .. path .. "  (returns " .. typeof(out) .. ")"
				if PROBE.dumpEnv then
					envDumpLines(node, path, out, lines)
				end
			else
				lines[#lines + 1] = "  FAIL: " .. path .. "  (" .. safeToString(out) .. ")"
			end
		end
	end
	lines[#lines + 1] = ""

	lines[#lines + 1] = "-- screen gui inventory"
	local pui = resolvePath("Players." .. PLAYER_NAME .. ".PlayerGui")
	if pui then
		for _, sg in ipairs(pui:GetChildren()) do
			if sg:IsA("ScreenGui") then
				local okTree, total = pcall(function()
					return #sg:GetDescendants()
				end)
				local okOn, enabled = pcall(function()
					return sg.Enabled
				end)
				local okOrder, order = pcall(function()
					return sg.DisplayOrder
				end)
				local okInset, inset = pcall(function()
					return sg.IgnoreGuiInset
				end)
				lines[#lines + 1] = string.format(
					"  %s  enabled=%s order=%s inset=%s descendants=%s",
					fullPath(sg),
					tostring(okOn and enabled or "?"),
					tostring(okOrder and order or "?"),
					tostring(okInset and inset or "?"),
					tostring(okTree and total or "?")
				)
			end
		end
	else
		lines[#lines + 1] = "  PlayerGui not found"
	end
	lines[#lines + 1] = ""

	local text = table.concat(lines, "\n")
	local name = baseName() .. ".probe.txt"
	local okW, info = writeFile(name, text)
	if okW then
		setStatus("probe saved -> " .. tostring(info) .. " (" .. #text .. " bytes)", THEME.ok)
	else
		setStatus("probe failed to save: " .. tostring(info), THEME.bad)
	end

	local head = math.min(#lines, 80)
	for i = 1, head do
		print("[RC-PROBE]", lines[i])
	end
	if #lines > head then
		print(string.format("[RC-PROBE] ... %d more lines in %s", #lines - head, name))
	end
end

local function runProbe()
	if probeBusy then
		setStatus("probe already running", THEME.warn)
		return
	end
	probeBusy = true
	PROBE.stop = false
	setStatus("probing (read-only)...", THEME.text)
	task.spawn(function()
		local okRun, err = xpcall(probeBody, debug.traceback)
		if not okRun then
			setStatus("probe error: " .. safeToString(err):sub(1, 140), THEME.bad)
		end
		probeBusy = false
	end)
end

local function presetDefaults()
	local paths = table.concat({
		"ReplicatedStorage",
		"Players." .. PLAYER_NAME .. ".PlayerGui",
		"Players." .. PLAYER_NAME .. ".PlayerScripts",
		"Workspace",
		"Workspace.CurrentCamera",
	}, ", ")
	local requires = table.concat({
		"ReplicatedStorage.Packages",
		"ReplicatedStorage.Shared",
		"ReplicatedStorage.Modules",
		"ReplicatedStorage.Client",
		"ReplicatedStorage.Source",
	}, ", ")

	PROBE.paths = paths
	PROBE.requires = requires
	PROBE.listenFilter = ""

	if refs.probePaths then
		refs.probePaths.Text = paths
	end
	if refs.probeRequires then
		refs.probeRequires.Text = requires
	end
	if refs.probeFilter then
		refs.probeFilter.Text = ""
	end
	setStatus("probe defaults filled: core paths, empty listen filter", THEME.ok)
end

--============================================================================
-- APP (window)
--============================================================================
local TABS = {}
local TAB_BUTTONS = {}

local function selectTab(name)
	for tabName, frame in pairs(TABS) do
		frame.Visible = tabName == name
	end
	for tabName, btn in pairs(TAB_BUTTONS) do
		local active = tabName == name
		btn.BackgroundTransparency = active and 0 or 1
		btn.BackgroundColor3 = THEME.panel2
		btn.TextColor3 = active and THEME.accent or THEME.dim
	end
end

	local function buildScanTab(content)
		local scanTab = create("Frame", {
			Size = UDim2.new(1, 0, 1, 0),
			BackgroundTransparency = 1,
			Visible = false,
		}, content)

		local controls = create("ScrollingFrame", {
			Size = UDim2.new(1, 0, LAYOUT.split, -3),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			CanvasSize = UDim2.new(),
			AutomaticCanvasSize = Enum.AutomaticSize.Y,
			ScrollBarThickness = 3,
			ScrollBarImageColor3 = THEME.stroke,
			ScrollingDirection = Enum.ScrollingDirection.Y,
		}, scanTab)
		create("UIListLayout", { Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder }, controls)
		create("UIPadding", {
			PaddingTop = UDim.new(0, 6),
			PaddingLeft = UDim.new(0, 8),
			PaddingRight = UDim.new(0, 14),
			PaddingBottom = UDim.new(0, 8),
		}, controls)

		note(controls, string.format("%s · place %s · %s", safeToString(game.Name), tostring(game.PlaceId), EXECUTOR))

		local gCoverage = mkGroup(controls, "COVERAGE", true)
		mkCheck(gCoverage, "PlayerGui scripts", CFG.includePlayerGui, function(v) CFG.includePlayerGui = v end)
		mkCheck(gCoverage, "PlayerScripts", CFG.includePlayerScripts, function(v) CFG.includePlayerScripts = v end)
		mkCheck(gCoverage, "Detached instances (getnilinstances)", CFG.includeNilInstances, function(v) CFG.includeNilInstances = v end)
		mkCheck(gCoverage, "Executor module registry", CFG.includeRegistry, function(v) CFG.includeRegistry = v end)
		mkCheck(gCoverage, "Bindables in remote list", CFG.includeBindables, function(v) CFG.includeBindables = v end)

		local gDeep = mkGroup(controls, "DEEP PROBE", false)
		note(gDeep, "reads the runtime, not just the tree. capped + pcall-guarded.")
		mkCheck(gDeep, "GC closures (live functions by script)", CFG.deepGC, function(v) CFG.deepGC = v end)
		mkCheck(gDeep, "GC instance sweep (getgc tables)", CFG.gcInstances, function(v) CFG.gcInstances = v end)
		mkCheck(gDeep, "Remote listeners (getconnections)", CFG.deepConn, function(v) CFG.deepConn = v end)
		mkCheck(gDeep, "Signal inventory (events on probe paths)", CFG.deepSignals, function(v) CFG.deepSignals = v end)
		mkCheck(gDeep, "Script environments (verbose)", CFG.deepEnv, function(v) CFG.deepEnv = v end)
		mkCheck(gDeep, "Game globals (getrenv)", CFG.deepGameEnv, function(v) CFG.deepGameEnv = v end)
		mkCheck(gDeep, "Hidden properties", CFG.deepHidden, function(v) CFG.deepHidden = v end)
		mkCheck(gDeep, "Nested protos (functions in functions)", CFG.deepProto, function(v) CFG.deepProto = v end)
		mkCheck(gDeep, "Bytecode string sweep", CFG.extractStrings, function(v) CFG.extractStrings = v end)

		local gSource = mkGroup(controls, "SOURCE", true)
		mkCheck(gSource, "Use executor decompiler", CFG.useDecompiler, function(v) CFG.useDecompiler = v end)
		mkCheck(gSource, "Keep blocked scripts", CFG.showBlocked, function(v) CFG.showBlocked = v end)
		mkCheck(gSource, "Save bytecode with files", CFG.dumpBytecode, function(v) CFG.dumpBytecode = v end)
		mkCheck(gSource, "Write source folder on save", CFG.saveSources, function(v) CFG.saveSources = v end)
		mkCheck(gSource, "Bytecode listing when no decompiler", CFG.bytecodeListing, function(v) CFG.bytecodeListing = v end)

		local gFocus = mkGroup(controls, "FOCUS", true)
		note(gFocus, "default on, no cap: every script that carries gameplay or remote logic, in one pass.")
		mkCheck(gFocus, "Useful scripts only", CFG.usefulOnly, function(v) CFG.usefulOnly = v end)
		mkCheck(gFocus, "Pull in required modules", CFG.followRequires, function(v) CFG.followRequires = v end)
		inputRow(gFocus, "keep at most (0 = all)", "0", tostring(CFG.usefulCap), function(t)
			CFG.usefulCap = math.clamp(math.floor(tonumber(t) or 0), 0, 5000)
		end)
		inputRow(gFocus, "scan at most (0 = all)", "0", tostring(CFG.candidateCap), function(t)
			CFG.candidateCap = math.clamp(math.floor(tonumber(t) or 0), 0, 10000)
		end)
		note(gFocus, "meta floor " .. tostring(CFG.metaMin) .. " · source floor " .. tostring(CFG.usefulMin) .. " (config: metaMin / usefulMin)")

		local gData = mkGroup(controls, "DATA SECTIONS", false)
		mkCheck(gData, "Remotes", CFG.remotes, function(v) CFG.remotes = v end)
		mkCheck(gData, "Assets", CFG.assets, function(v) CFG.assets = v end)
		mkCheck(gData, "Services", CFG.services, function(v) CFG.services = v end)
		mkCheck(gData, "Game tree", CFG.includeTree, function(v) CFG.includeTree = v end)

		local gFilters = mkGroup(controls, "FILTERS", true)
		note(gFilters, "script paths only. skip wins over include. comma separated.")
		inputRow(gFilters, "skip paths containing", "e.g. Admin, AntiCheat", CFG.skipFilter, function(t) CFG.skipFilter = t end)
		inputRow(gFilters, "only paths containing any", "e.g. Shared, Modules", CFG.includeFilter, function(t) CFG.includeFilter = t end)

		local gOutput = mkGroup(controls, "OUTPUT", true)
		refs.filenameInput = inputRow(gOutput, "filename (blank = auto)", resolveName(), CFG.filename, function(t) CFG.filename = t end)
		refs.filenameNote = note(gOutput, "blank auto-names as <gamename>.<today>.txt, e.g. " .. resolveName())
		note(gOutput, string.format("report cap %d KB · excerpt %d KB per script in the .txt (full source in .src)", math.floor(CFG.maxReportBytes / 1024), math.floor(CFG.reportSourceChars / 1024)))

		local scanBtns = btnRow(controls, {
			{ text = "Scan", cb = doScan, accent = true, w = 104 },
			{ text = "Stop", cb = function()
				if STATE.busy then
					STATE.cancel = true
					setStatus("stopping...", THEME.warn)
				end
			end, w = 64 },
			{ text = "Save", cb = doSave, w = 64 },
		})
		refs.bScan = scanBtns[1]
		refs.bCancel = scanBtns[2]

		btnRow(controls, {
			{ text = "Copy", cb = doCopy, w = 72 },
			{ text = "JSON", cb = doJSON, w = 72 },
			{ text = "Sources", cb = doFiles, w = 72 },
		})

		note(controls, "F7 toggles this window. click a row to copy its path, double click for its source.")

		local resultsWrap = create("Frame", {
			Size = UDim2.new(1, 0, 1 - LAYOUT.split, -3),
			Position = UDim2.new(0, 0, LAYOUT.split, 3),
			BackgroundTransparency = 1,
		}, scanTab)

		local resultsTitle = sectionTitle(resultsWrap, "RESULTS")
		resultsTitle.Position = UDim2.fromOffset(8, 0)
		resultsTitle.Size = UDim2.new(1, -16, 0, 16)

		local search = create("TextBox", {
			Size = UDim2.new(1, -16, 0, 24),
			Position = UDim2.fromOffset(8, 16),
			BackgroundColor3 = THEME.bg,
			BorderSizePixel = 0,
			ClearTextOnFocus = false,
			Font = Enum.Font.Code,
			PlaceholderText = "search paths",
			PlaceholderColor3 = THEME.dim,
			Text = "",
			TextSize = 12,
			TextColor3 = THEME.text,
			TextXAlignment = Enum.TextXAlignment.Left,
		}, resultsWrap)
		round(search, 6)
		stroke(search)
		create("UIPadding", { PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8) }, search)
		local searchSig = search.GetPropertyChangedSignal and search:GetPropertyChangedSignal("Text") or nil
		if searchSig then
			searchSig:Connect(filterResults)
		end

		local stats = mkLabel(resultsWrap, "", 13, THEME.dim, Enum.Font.Gotham, 11)
		stats.Position = UDim2.fromOffset(8, 42)
		stats.Size = UDim2.new(1, -16, 0, 13)
		refs.stats = stats
		refs.search = search

		local listWrap = create("ScrollingFrame", {
			Size = UDim2.new(1, -16, 1, -60),
			Position = UDim2.fromOffset(8, 58),
			BackgroundColor3 = THEME.panel,
			BorderSizePixel = 0,
			CanvasSize = UDim2.new(),
			AutomaticCanvasSize = Enum.AutomaticSize.Y,
			ScrollBarThickness = 3,
			ScrollBarImageColor3 = THEME.stroke,
			ScrollingDirection = Enum.ScrollingDirection.Y,
		}, resultsWrap)
		round(listWrap, 6)
		stroke(listWrap)
		create("UIListLayout", { Padding = UDim.new(0, 0), SortOrder = Enum.SortOrder.LayoutOrder }, listWrap)
		create("UIPadding", {
			PaddingTop = UDim.new(0, 3),
			PaddingBottom = UDim.new(0, 3),
			PaddingLeft = UDim.new(0, 3),
			PaddingRight = UDim.new(0, 8),
		}, listWrap)
		refs.list = listWrap

		TABS.scan = scanTab
	end

local function buildProbeTab(content)
	local probeTab = makeScroll(content)
	probeTab.Visible = false
	TABS.probe = probeTab

	note(probeTab, "read-only discovery. capture hooks remotes for a bounded window, then disconnects. nothing is fired.")

	local gTargets = mkGroup(probeTab, "TARGETS", true)
	local pathsBox = multiRow(gTargets, "paths to walk", "ReplicatedStorage, Players.You.PlayerGui", PROBE.paths, 46, function(t) PROBE.paths = t end)
	local requiresBox = multiRow(gTargets, "module paths to require", "ReplicatedStorage.Shared.Modules.Foo", PROBE.requires, 46, function(t) PROBE.requires = t end)
	refs.probePaths = pathsBox
	refs.probeRequires = requiresBox

	local gCapture = mkGroup(probeTab, "CAPTURE", true)
	local filterBox = inputRow(gCapture, "remote filter (blank = all)", "e.g. Event", PROBE.listenFilter, function(t) PROBE.listenFilter = t end)
	refs.probeFilter = filterBox
	inputRow(gCapture, "listen seconds", "6", tostring(PROBE.listenSeconds), function(t)
		PROBE.listenSeconds = math.clamp(math.floor(tonumber(t) or 6), 1, 60)
	end)
	inputRow(gCapture, "messages per remote", "40", tostring(PROBE.perRemoteCap), function(t)
		PROBE.perRemoteCap = math.clamp(math.floor(tonumber(t) or 40), 1, 500)
	end)
	inputRow(gCapture, "messages total", "500", tostring(PROBE.maxCapture), function(t)
		PROBE.maxCapture = math.clamp(math.floor(tonumber(t) or 500), 1, 5000)
	end)
	mkCheck(gCapture, "Capture RemoteFunction invokes (restores)", PROBE.captureInvokes, function(v) PROBE.captureInvokes = v end)
	mkCheck(gCapture, "Listener inventory (getconnections)", PROBE.connInfo, function(v) PROBE.connInfo = v end)
	mkCheck(gCapture, "Env + upvalues for required modules", PROBE.dumpEnv, function(v) PROBE.dumpEnv = v end)

	local gWalk = mkGroup(probeTab, "WALK LIMITS", false)
	inputRow(gWalk, "walk depth", "2", tostring(PROBE.walkDepth), function(t)
		PROBE.walkDepth = math.clamp(math.floor(tonumber(t) or 2), 1, 8)
	end)
	inputRow(gWalk, "nodes per path", "160", tostring(PROBE.maxNodes), function(t)
		PROBE.maxNodes = math.clamp(math.floor(tonumber(t) or 160), 10, 5000)
	end)
	inputRow(gWalk, "remotes hooked (cap)", "40", tostring(PROBE.maxRemotes), function(t)
		PROBE.maxRemotes = math.clamp(math.floor(tonumber(t) or 40), 1, 200)
	end)

	local gRun = mkGroup(probeTab, "RUN", true)
	btnRow(gRun, {
		{ text = "Probe", cb = runProbe, accent = true, w = 90 },
		{ text = "Stop", cb = function()
			if probeBusy then
				PROBE.stop = true
				setStatus("stopping probe...", THEME.warn)
			end
		end, w = 70 },
		{ text = "Defaults", cb = presetDefaults, w = 90 },
	})
	note(gRun, "writes <game>.probe.txt and prints the first 80 lines to the console.")
end

local function buildToolsTab(content)
	local toolsTab = makeScroll(content)
	toolsTab.Visible = false
	TABS.tools = toolsTab

	note(toolsTab, "files land in the executor workspace. scan first - these operate on the last scan.")

	local gModel = mkGroup(toolsTab, "DATAMODEL", true)
	btnRow(gModel, {
		{ text = "Tree dump (.txt)", cb = doTree, accent = true, w = 126 },
		{ text = "JSON dump (.json)", cb = doJSON, w = 120 },
	})
	note(gModel, "tree dump walks everything with attributes and tags, capped at " .. tostring(CFG.treeCap) .. " nodes.")

	local gClip = mkGroup(toolsTab, "CLIPBOARD", true)
	btnRow(gClip, {
		{ text = "Copy remotes", cb = function()
			copyList(STATE.remotes, "-- REMOTES --", function(r) return string.format("%s | %s", r.cls, r.path) end)
		end, w = 104 },
		{ text = "Copy assets", cb = function()
			copyList(STATE.assets, "-- ASSETS --", function(a) return string.format("%s | %s | %s = %s", a.cls, a.path, a.prop, a.id) end)
		end, w = 96 },
		{ text = "Copy services", cb = function()
			copyList(STATE.services, "-- SERVICES --", function(s) return string.format("%s (%d children)", s.name, s.children) end)
		end, w = 104 },
	})
	btnRow(gClip, {
		{ text = "Copy strings", cb = function()
			copyList(STATE.strings, "-- STRINGS --", function(s) return s end)
		end, w = 96 },
		{ text = "Copy classes", cb = function()
			local list = {}
			for k, v in pairs(STATE.classes or {}) do
				list[#list + 1] = { name = k, n = v }
			end
			table.sort(list, function(a, b) return a.n > b.n end)
			copyList(list, "-- CLASSES --", function(c) return string.format("%-30s %d", c.name, c.n) end)
		end, w = 96 },
		{ text = "Copy env report", cb = function()
			local out = buildProbeHeader()
			envProbe(out)
			local ok = copyText(table.concat(out, "\n"))
			if ok then
				setStatus(#out .. " lines copied", THEME.ok)
			else
				setStatus("copy failed (no setclipboard)", THEME.bad)
			end
		end, w = 118 },
	})
	btnRow(gClip, {
		{ text = "Copy source", cb = doCopy, w = 104 },
	})

	local gConsole = mkGroup(toolsTab, "CONSOLE", true)
	btnRow(gConsole, {
		{ text = "Copy console", cb = doConsoleCopy, w = 112 },
		{ text = "Save console", cb = doConsoleSave, w = 108 },
		{ text = "Clear", cb = doConsoleClear, w = 60 },
	})
	note(gConsole, "LogService history when available, live capture otherwise. save -> <game>.console.txt")

	local gInfo = mkGroup(toolsTab, "INFO", true)
	note(gInfo, string.format("executor: %s · decompiler: %s", EXECUTOR, DECOMPILER_NAME or "none (source only)"))
	note(gInfo, string.format("place %s · job %s · player %s", tostring(game.PlaceId), tostring(game.JobId), PLAYER_NAME))
	note(gInfo, "drag the header to move, the corner to resize, the title-bar - to collapse.")
end

local function buildChrome(root, header, tabBar, content, statusWrap)
	local dragging, dragStart, startPos
	local resizing, resizeStart, startSize
	local minimized = false
	local normalSize = root.Size

	local function onSignal(obj, name, fn)
		local sig = obj and obj[name]
		if sig and sig.Connect then
			sig:Connect(fn)
		end
	end

	local function clampPos(x, y)
		local size = root.AbsoluteSize
		local vp = viewportSize()
		return UDim2.fromOffset(
			clampNum(x, 0, math.max(0, vp.X - size.X)),
			clampNum(y, 0, math.max(0, vp.Y - size.Y))
		)
	end

	onSignal(header, "InputBegan", function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			dragging = true
			dragStart = input.Position
			startPos = root.Position
		end
	end)

	onSignal(UIS, "InputChanged", function(input)
		if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
			root.Position = clampPos(
				startPos.X.Offset + (input.Position.X - dragStart.X),
				startPos.Y.Offset + (input.Position.Y - dragStart.Y)
			)
		end
		if resizing and input.UserInputType == Enum.UserInputType.MouseMovement then
			local w = clampNum(startSize.X.Offset + (input.Position.X - resizeStart.X), LAYOUT.minW, LAYOUT.maxW)
			local h = clampNum(startSize.Y.Offset + (input.Position.Y - resizeStart.Y), LAYOUT.minH, LAYOUT.maxH)
			root.Size = UDim2.fromOffset(w, h)
		end
	end)

	onSignal(UIS, "InputEnded", function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			dragging = false
			resizing = false
		end
	end)

	local function setMinimized(state)
		if minimized == state then
			return
		end
		if state then
			normalSize = root.Size
			local w = root.AbsoluteSize.X
			root.Size = UDim2.fromOffset(w > 0 and w or root.Size.X.Offset, LAYOUT.header)
		else
			root.Size = normalSize
		end
		minimized = state
		tabBar.Visible = not minimized
		content.Visible = not minimized
		statusWrap.Visible = not minimized
		if refs.grabber then
			refs.grabber.Visible = not minimized
		end
		if refs.minBtn then
			refs.minBtn.Text = minimized and "+" or "-"
		end
	end

	onSignal(refs.minBtn, "MouseButton1Click", function()
		setMinimized(not minimized)
	end)

	local grabber = create("TextButton", {
		Name = "Resize",
		Text = "",
		Size = UDim2.fromOffset(14, 14),
		Position = UDim2.new(1, -14, 1, -14),
		BackgroundTransparency = 1,
		TextTransparency = 1,
		BorderSizePixel = 0,
	}, root)
	refs.grabber = grabber
	onSignal(grabber, "InputBegan", function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			resizing = true
			resizeStart = input.Position
			startSize = root.Size
		end
	end)

	onSignal(UIS, "InputBegan", function(input, processed)
		if processed then
			return
		end
		if input.KeyCode == Enum.KeyCode.F7 then
			root.Enabled = not root.Enabled
		end
	end)

	return { setMinimized = setMinimized, grabber = grabber }
end

local function build()
	local vp = viewportSize()
	local w = clampNum(vp.X * 0.30, math.min(LAYOUT.minW, vp.X - 24), math.min(LAYOUT.defW, math.max(LAYOUT.minW, vp.X - 24)))
	local h = clampNum(vp.Y * 0.62, math.min(LAYOUT.minH, vp.Y - 48), math.min(LAYOUT.defH, math.max(LAYOUT.minH, vp.Y - 48)))
	-- parent to CoreGui (gethui) when available: PlayerGui GUIs lose input while
	-- the esc menu is open, CoreGui GUIs stay interactable above it
	local guiParent = nil
	if type(gethui) == "function" then
		local okH, hui = pcall(gethui)
		if okH and hui then
			guiParent = hui
		end
	end
	if not guiParent then
		local okC, core = pcall(function()
			return cloneref(game:GetService("CoreGui"))
		end)
		if not okC then
			okC, core = pcall(function()
				return game:GetService("CoreGui")
			end)
		end
		if okC and core then
			guiParent = core
		end
	end
	guiParent = guiParent or (PLR and PLR.PlayerGui)

	local root = create("ScreenGui", {
		Name = "RobloxDumper",
		IgnoreGuiInset = true,
		ResetOnSpawn = false,
		DisplayOrder = 2147483647,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	}, guiParent)
	local main = create("Frame", {
		Name = "Window",
		Size = UDim2.fromOffset(w, h),
		Position = UDim2.fromOffset(math.max(8, (vp.X - w) / 2), 16),
		BackgroundColor3 = THEME.bg,
		BorderSizePixel = 0,
		Active = true,
	}, root)
	round(main, 8)
	stroke(main, THEME.stroke)

	local header = create("Frame", {
		Name = "Header",
		Size = UDim2.new(1, 0, 0, LAYOUT.header),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
	}, main)
	local title = mkLabel(header, "ROBLOX DUMPER", LAYOUT.header, THEME.text, Enum.Font.GothamBold, 13)
	refs.title = title
	local minBtn = create("TextButton", {
		Name = "Minimize",
		Text = "-",
		Size = UDim2.fromOffset(24, 20),
		Position = UDim2.new(1, -60, 0, 7),
		BackgroundColor3 = THEME.btn,
		BackgroundTransparency = 0,
		BorderSizePixel = 0,
		TextColor3 = THEME.dim,
		TextSize = 14,
		Font = Enum.Font.GothamBold,
	}, header)
	round(minBtn, 5)
	refs.minBtn = minBtn
	local closeBtn = create("TextButton", {
		Name = "Close",
		Text = "x",
		Size = UDim2.fromOffset(24, 20),
		Position = UDim2.new(1, -32, 0, 7),
		BackgroundColor3 = THEME.btn,
		BackgroundTransparency = 0,
		BorderSizePixel = 0,
		TextColor3 = THEME.bad,
		TextSize = 14,
		Font = Enum.Font.GothamBold,
	}, header)
	round(closeBtn, 5)
	refs.closeBtn = closeBtn
	connect(closeBtn, "MouseButton1Click", function()
		root.Enabled = false
	end)

	local tabBar = create("Frame", {
		Name = "Tabs",
		Size = UDim2.new(1, 0, 0, LAYOUT.tabs),
		Position = UDim2.fromOffset(0, LAYOUT.header),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
	}, main)
	create("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		Padding = UDim.new(0, 3),
		SortOrder = Enum.SortOrder.LayoutOrder,
		VerticalAlignment = Enum.VerticalAlignment.Center,
	}, tabBar)
	create("UIPadding", {
		PaddingLeft = UDim.new(0, 8),
		PaddingRight = UDim.new(0, 8),
	}, tabBar)
	for i, name in ipairs({ "SCAN", "PROBE", "TOOLS" }) do
		local key = string.lower(name)
		local btn = create("TextButton", {
			Name = name,
			Text = name,
			Size = UDim2.new(0.25, -3, 1, -4),
			LayoutOrder = i,
			BackgroundColor3 = THEME.panel2,
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			TextColor3 = THEME.dim,
			TextSize = 11,
			Font = Enum.Font.GothamBold,
		}, tabBar)
		round(btn, 5)
		TAB_BUTTONS[key] = btn
		connect(btn, "MouseButton1Click", function()
			selectTab(key)
		end)
	end

	local statusWrap = create("Frame", {
		Name = "Status",
		Size = UDim2.new(1, 0, 0, LAYOUT.status),
		Position = UDim2.new(0, 0, 1, -LAYOUT.status),
		BackgroundColor3 = THEME.panel,
		BorderSizePixel = 0,
	}, main)
	local status = mkLabel(statusWrap, "ready", 12, THEME.dim, Enum.Font.Code, 11)
	status.Position = UDim2.fromOffset(8, 2)
	status.Size = UDim2.new(1, -16, 0, 12)
	refs.status = status
	local progress = create("Frame", {
		Name = "Progress",
		Size = UDim2.new(0, 0, 0, 2),
		Position = UDim2.new(0, 8, 0, LAYOUT.status - 5),
		BackgroundColor3 = THEME.accent,
		BorderSizePixel = 0,
	}, statusWrap)
	refs.progress = progress
	refs.statusWrap = statusWrap
	refs.tabBar = tabBar

	local content = create("Frame", {
		Name = "Content",
		Size = UDim2.new(1, 0, 1, -(LAYOUT.header + LAYOUT.tabs + LAYOUT.status)),
		Position = UDim2.fromOffset(0, LAYOUT.header + LAYOUT.tabs),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
	}, main)
	refs.content = content
	create("UIPadding", {
		PaddingLeft = UDim.new(0, LAYOUT.pad),
		PaddingRight = UDim.new(0, LAYOUT.pad),
	}, content)

	buildScanTab(content)
	buildProbeTab(content)
	buildToolsTab(content)
	buildChrome(main, header, tabBar, content, statusWrap)
	selectTab("scan")
	setStatus(string.format("ready - %s · %s", EXECUTOR, tostring(game.Name)), THEME.ok)
	setProgress(0)
	refs.gui = root
	refs.main = main
	return root
end

local api = {
	scan = doScan,
	save = doSave,
	tree = doTree,
	json = doJSON,
	files = doFiles,
	probe = runProbe,
	preset = presetDefaults,
	toggle = function()
		if refs.gui then
			refs.gui.Enabled = not refs.gui.Enabled
		end
	end,
	status = setStatus,
}

if type(ENV.Dumper) == "table" and type(ENV.Dumper.destroy) == "function" then
	pcall(ENV.Dumper.destroy)
end
api.destroy = function()
	if refs.gui then
		pcall(function()
			refs.gui:Destroy()
		end)
	end
	refs.gui = nil
	if ENV.Dumper == api then
		ENV.Dumper = nil
	end
end
ENV.Dumper = api

local okBuild, errBuild = pcall(build)
if not okBuild then
	local msg = "[DUMPER] build failed: " .. tostring(errBuild)
	if type(warn) == "function" then
		warn(msg)
	end
	print(msg)
	api.lastError = tostring(errBuild)
end

return api
